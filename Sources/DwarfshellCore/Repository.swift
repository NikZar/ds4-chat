import DS4Link
import Foundation

/// A project's link to a Git repository. Only the Mac knows the address and
/// the user's access; the workshop gets the code and nothing else.
public struct RepositoryLink: Codable, Sendable, Equatable {
    public var url: String
    /// Set once the code is in the project.
    public var branch: String?
    public var base: String?
    /// The last commit the user has sent, on its own branch.
    public var sent: String?
    public init(url: String) { self.url = url }
}

public struct ChangedFile: Identifiable, Sendable, Equatable {
    public var path: String
    public var added: Int?
    public var removed: Int?
    public var id: String { path }
    public var shown: String { VisibleText.of(path) }

    /// Files that can make other computers run something, or change how Git behaves.
    public var needsCare: Bool {
        let p = path.lowercased(), name = p.split(separator: "/").last ?? ""
        return p.hasPrefix(".github/") || p.hasPrefix(".circleci/") || p.hasPrefix(".husky/") || [".gitmodules", ".gitattributes", ".gitlab-ci.yml", "jenkinsfile", "azure-pipelines.yml", "bitbucket-pipelines.yml"].contains(String(name))
    }
}

/// What the user looks at, and exactly what is sent if they agree.
public struct Changes: Sendable, Equatable {
    public var tree: String
    public var parent: String
    public var files: [ChangedFile]
    public var patch: String
    /// The patch was too long to show whole.
    public var isPartial = false
}

/// Git runs on the Mac only in a bare copy that the agent never writes. What
/// comes out of the workshop is a bundle, checked by Git as from any stranger.
public struct Repository: Sendable {
    let workshop: Workshop
    let folder: URL
    let protocols: String

    public init(workshop: Workshop, folder: URL, protocols: String = "https:ssh") {
        self.workshop = workshop; self.folder = folder; self.protocols = protocols
    }

    /// Nil when it can be used, otherwise what is wrong with it.
    public static func problem(with url: String) -> String? {
        if url.wholeMatch(of: #/git@[A-Za-z0-9][A-Za-z0-9.\-]*:[A-Za-z0-9._~\/\-]+/#) != nil { return nil }
        guard let u = URLComponents(string: url), let s = u.scheme?.lowercased(), ["https", "ssh"].contains(s), u.host?.isEmpty == false, u.path.count > 1,
              !url.contains(where: { $0.isWhitespace || $0.isNewline }) else { return String(localized: "Use an address like https://github.com/name/project") }
        if u.password != nil || (s == "https" && u.user != nil) { return String(localized: "Remove the user name and password from the address: the app uses the sign-in already saved on the Mac") }
        return nil
    }

    public static func branch(for project: String) -> String { "ds4/" + project }

    /// Where to open a pull request, for GitHub.
    public static func page(for link: RepositoryLink, project: String) -> URL? {
        guard let b = link.branch, let m = link.url.firstMatch(of: #/github\.com[:\/]([A-Za-z0-9_.\-]+)\/([A-Za-z0-9_.\-]+?)(\.git)?\/?$/#) else { return nil }
        return URL(string: "https://github.com/\(m.1)/\(m.2)/compare/\(b)...\(branch(for: project))?expand=1")
    }

    private func mirror(_ project: String) -> URL { folder.appending(path: project + ".git") }

    private func git(_ arguments: [String], input: Data = Data(), protocols: String = "", limit: Int = 200_000, seconds: Int = 60) async throws -> String {
        let r = await Subprocess("/usr/bin/git", arguments, input: input, limit: limit, environment: [
            "GIT_TERMINAL_PROMPT": "0", "GIT_ALLOW_PROTOCOL": protocols, "GIT_SSH_COMMAND": "ssh -oBatchMode=yes", "LC_ALL": "C",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
        ]).finish(within: .seconds(seconds))
        guard r.status == 0 else {
            let why = r.output.split(separator: "\n").first { $0.contains("rejected") } ?? r.output.split(separator: "\n").last { $0.contains("fatal:") || $0.contains("error:") } ?? Substring(String(localized: "not responding"))
            throw ChatError("Git: \(VisibleText.of(String(why.prefix(300))))")
        }
        return r.output
    }

    private func line(_ arguments: [String]) async throws -> String { try await git(arguments).trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Downloads with the user's own access, then puts the code in an empty project.
    public func start(_ link: RepositoryLink, project: String) async throws -> RepositoryLink {
        _ = try await workshop.folder(of: project)
        let m = mirror(project), t = try TemporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // A copy left by an attempt that failed. Nothing in it is unique.
        let fresh = folder.appending(path: ".\(project)-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: fresh) }
        _ = try await git(["clone", "--quiet", "--bare", "--single-branch", "--no-tags", "--", link.url, fresh.path], protocols: protocols, seconds: 900)
        var link = link
        let b = try await line(["-C", fresh.path, "symbolic-ref", "--short", "HEAD"])
        guard b.wholeMatch(of: #/[A-Za-z0-9_][A-Za-z0-9._\/\-]*/#) != nil else { throw ChatError("The main branch has a name that cannot be used") }
        guard let base = try? await line(["-C", fresh.path, "rev-parse", "--verify", "HEAD^{commit}"]) else { throw ChatError("The repository is empty") }
        let bundle = t.url.appending(path: "in.bundle"), out = t.url.appending(path: "out")
        _ = try await git(["-C", fresh.path, "bundle", "create", "--quiet", bundle.path, "refs/heads/\(b)"], seconds: 600)
        let size = (try FileManager.default.attributesOfItem(atPath: bundle.path)[.size] as? Int) ?? 0
        guard size <= Workshop.transferLimit else { throw ChatError("The repository is larger than 1 GB") }
        let unpack = #"""
            set -e; shopt -s dotglob nullglob; cd /project
            for f in ./*; do case $f in ./.workshop|./.workshop.lock) ;; *) exit 18 ;; esac; done
            t=$(mktemp -d ./.ds4-import.XXXXXX); trap 'rm -rf -- "$t"' EXIT
            cat > "$t/in.bundle"
            git clone -q -b "$1" "$t/in.bundle" "$t/r"
            [ ! -e "$t/r/.workshop" ] && [ ! -e "$t/r/.workshop.lock" ] || exit 19
            cd "$t/r"; git remote remove origin
            printf '%s\n' /.workshop /.workshop.lock '/.ds4-*' >> .git/info/exclude
            git config user.name 'DS4 Agent'; git config user.email agent@ds4.invalid
            cd /project; for f in "$t/r"/*; do mv -T -- "$f" "./${f##*/}"; done
            """#
        let r = try await workshop.transfer(workshop.limactl, workshop.script(unpack, project, [b]), input: bundle, output: out, limit: 1 << 20)
        switch r.status {
        case 0: break
        case 18: throw ChatError("The project already contains files: a repository needs an empty project")
        case 19: throw ChatError("The repository contains a .workshop folder, reserved for the isolated environment")
        default: throw ChatError("The code cannot be put into the project. \(r.message)")
        }
        try? FileManager.default.removeItem(at: m)
        try FileManager.default.moveItem(at: fresh, to: m)
        link.branch = b; link.base = base; link.sent = nil
        return link
    }

    /// Forgets the Mac's copy of the code. The repository itself is not touched.
    public func forget(_ project: String) throws {
        guard ProjectName.isValid(project) else { throw ChatError("Invalid project or VM name") }
        if FileManager.default.fileExists(atPath: mirror(project).path) { try FileManager.default.removeItem(at: mirror(project)) }
    }

    /// Brings out the files as they are now, committed or not.
    public func changes(_ link: RepositoryLink, project: String) async throws -> Changes {
        guard let base = link.base else { throw ChatError("The code is not in the project yet") }
        let m = mirror(project).path, t = try TemporaryFolder(), bundle = t.url.appending(path: "out.bundle")
        let pack = #"""
            set -e; cd /project; d=$(mktemp -d /tmp/ds4-index.XXXXXX); trap 'rm -rf "$d"' EXIT; export GIT_INDEX_FILE=$d/index
            printf '%s\n' /.workshop /.workshop.lock '/.ds4-*' > "$d/excluded"
            git -c core.excludesFile="$d/excluded" -c advice.addEmbeddedRepo=false add -A
            export GIT_AUTHOR_NAME=ds4 GIT_AUTHOR_EMAIL=agent@ds4.invalid GIT_COMMITTER_NAME=ds4 GIT_COMMITTER_EMAIL=agent@ds4.invalid
            c=$(git commit-tree "$(git write-tree)" -m ds4 </dev/null)
            git update-ref refs/ds4/outgoing "$c"
            old=; if git cat-file -e "$1^{commit}" 2>/dev/null; then old="^$1"; fi
            git bundle create -q - refs/ds4/outgoing $old
            """#
        let r = try await workshop.transfer(workshop.limactl, workshop.script(pack, project, [base]), output: bundle, limit: Workshop.transferLimit)
        guard r.status == 0 else { throw ChatError("The changes cannot be read. \(r.message)") }
        _ = try await git(["-C", m, "-c", "fetch.fsckObjects=true", "-c", "gc.auto=0", "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--no-recurse-submodules",
                           bundle.path, "+refs/ds4/outgoing:refs/ds4/incoming"], protocols: "file", seconds: 300)
        let tree = try await line(["-C", m, "rev-parse", "--verify", "refs/ds4/incoming^{tree}"]), parent = link.sent ?? base
        let diff = ["-C", m, "diff", "--no-ext-diff", "--no-textconv", "--no-renames", "--no-color"]
        let stats = try await git(diff + ["--numstat", "-z", parent, tree, "--"], limit: 4 << 20)
        let files = stats.split(separator: "\0").compactMap { row -> ChangedFile? in
            let p = row.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard p.count == 3 else { return nil }
            return ChangedFile(path: String(p[2]), added: Int(p[0]), removed: Int(p[1]))
        }
        let patch = try await git(diff + [parent, tree, "--"], limit: 400_000)
        return Changes(tree: tree, parent: parent, files: files, patch: VisibleText.of(patch), isPartial: patch.utf8.count > 400_000)
    }

    /// Sends what was looked at, as one commit by the user, to the project's
    /// own branch. Only a button calls this.
    public func send(_ c: Changes, message: String, _ link: RepositoryLink, project: String) async throws -> RepositoryLink {
        guard c.parent == link.sent ?? link.base, !c.files.isEmpty else { throw ChatError("The changes must be read again before sending them") }
        let m = mirror(project).path, name = "refs/heads/" + Self.branch(for: project)
        let commit = try await git(["-C", m, "commit-tree", c.tree, "-p", c.parent, "-F", "-"], input: Data(message.utf8))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard commit.wholeMatch(of: #/[0-9a-f]{40,64}/#) != nil else { throw ChatError("Git: set your Git name and email on the Mac") }
        // Refused if someone else has written to that branch. It may also be
        // gone, as after a pull request: then it is made again.
        let there = try await git(["-C", m, "ls-remote", "--", link.url, name], protocols: protocols)
        let expected = there.contains(name) ? link.sent ?? "" : ""
        do { _ = try await git(["-C", m, "push", "--quiet", "--force-with-lease=\(name):\(expected)", "--", link.url, "\(commit):\(name)"], protocols: protocols, seconds: 300) }
        catch let e as ChatError where e.localizedDescription.contains("rejected") {
            throw ChatError("Not sent: the branch “\(Self.branch(for: project))” already has other work, or the repository does not allow it")
        }
        var link = link
        link.sent = commit
        _ = try? await git(["-C", m, "update-ref", "refs/ds4/sent", commit])
        return link
    }
}
