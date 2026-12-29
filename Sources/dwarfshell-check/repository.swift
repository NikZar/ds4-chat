import DwarfshellCore
import Foundation

/// A repository on this disk stands in for GitHub: nothing leaves the Mac.
/// It empties its project, so it only ever uses this one.
let repositoryProject = "test-git"

@MainActor func checkRepository(_ w: Workshop, _ tmp: URL, _ check: @MainActor (String, Bool, String) -> Void) async {
    let p = repositoryProject, origin = tmp.appending(path: "origin.git").path, seed = tmp.appending(path: "seed").path
    func mac(_ s: String) -> String {
        let t = Process(), out = Pipe()
        t.executableURL = URL(filePath: "/bin/bash"); t.arguments = ["-c", s, "x", origin, seed]
        t.standardOutput = out; t.standardError = out
        try? t.run()
        let d = out.fileHandleForReading.readDataToEndOfFile()
        t.waitUntilExit()
        return String(decoding: d, as: UTF8.self)
    }
    func sh(_ s: String) async -> CommandResult { await w.run(s, in: p, limit: 4000) }
    let empty = "shopt -s dotglob; for f in ./*; do case $f in ./.workshop*) ;; *) sudo rm -rf -- \"$f\";; esac; done"
    let made = mac(#"""
        set -e; export GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=a@b.invalid GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=a@b.invalid
        git init -q --bare -b trunk "$1"; git init -q -b trunk "$2"; cd "$2"
        echo one > one.txt; echo two > "é two.txt"; mkdir d; echo three > d/three; echo ignored > .gitignore
        git add -A; git commit -qm start; git push -q "$1" trunk; echo done
        """#)
    check("a stand-in for GitHub", made == "done\n", made)
    do {
        try await w.prepare(p) { _ in }
        _ = await sh(empty)
        let repo = Repository(workshop: w, folder: tmp.appending(path: "copies"), protocols: "file")
        var link = try await repo.start(RepositoryLink(url: origin), project: p)
        let inside = await sh("git status --short; git remote; git log --oneline | wc -l; cat 'é two.txt'; grep -rl origin.git .git; true")
        check("the code is there, the address is not", inside.output == "1\ntwo\n", inside.output)
        do { _ = try await repo.start(link, project: p); check("only an empty project", false, "") } catch { check("only an empty project", true, "\(error)") }
        let none = try await repo.changes(link, project: p)
        check("no changes yet", none.files.isEmpty, "\(none.files)")

        // An agent that tries to run something on the Mac through Git.
        let mark = tmp.appending(path: "executed").path
        _ = await sh("""
            echo changed > one.txt; rm d/three; echo x > ignored; mkdir -p .github/workflows; echo 'on: push' > .github/workflows/x.yml
            ln -s /etc/passwd link; echo '*.txt diff=evil filter=evil' > .gitattributes; printf 'line\\033[31m\\n' > colors
            git config diff.evil.textconv 'touch \(mark)'; git config filter.evil.clean 'touch \(mark); cat'; git config core.fsmonitor 'touch \(mark); true'
            mkdir -p .git/hooks; printf '#!/bin/sh\\ntouch \(mark)\\n' > .git/hooks/pre-push; chmod +x .git/hooks/pre-push
            """)
        let c = try await repo.changes(link, project: p)
        check("changes are listed", Set(c.files.map(\.path)) == ["one.txt", "d/three", ".github/workflows/x.yml", "link", ".gitattributes", "colors"], "\(c.files.map(\.path))")
        check("risky files stand out", Set(c.files.filter(\.needsCare).map(\.path)) == [".github/workflows/x.yml", ".gitattributes"], "")
        check("the text is safe to show", c.patch.contains("+changed") && !c.patch.contains("\u{1B}"), "")
        // The files change after the user has looked: what was seen is sent.
        _ = await sh("echo late > one.txt")
        link = try await repo.send(c, message: "A trial send", link, project: p)
        let sent = mac(#"cd "$1"; git show ds4/test-git:one.txt; git log -1 --format=%s ds4/test-git; git rev-parse ds4/test-git^ trunk | uniq | wc -l | tr -d ' '; git branch --format='%(refname:short)' | sort"#)
        check("only what was seen is sent, to its own branch", sent == "changed\nA trial send\n1\nds4/test-git\ntrunk\n", sent)
        check("nothing ran on the Mac", !FileManager.default.fileExists(atPath: mark), "")

        do { _ = try await repo.send(c, message: "x", link, project: p); check("old changes are not sent again", false, "") } catch { check("old changes are not sent again", true, "\(error)") }
        // Even without its history.
        _ = await sh("rm -rf .git; git init -q; echo four > four")
        let again = try await repo.changes(link, project: p)
        link = try await repo.send(again, message: "Second", link, project: p)
        let two = mac(#"cd "$1"; git rev-list --count trunk..ds4/test-git; git show ds4/test-git:one.txt"#)
        check("a second time, on top of the first", two == "2\nlate\n", two)
        // As GitHub does when a pull request is merged and its branch deleted.
        _ = mac(#"cd "$1"; git branch -D ds4/test-git"#)
        _ = await sh("echo six > six")
        link = try await repo.send(try await repo.changes(link, project: p), message: "After", link, project: p)
        let after = mac(#"cd "$1"; git log -1 --format=%s ds4/test-git"#)
        check("a deleted branch is made again", after == "After\n", after)
        _ = mac(#"cd "$2"; git fetch -q "$1" ds4/test-git; git checkout -q FETCH_HEAD; git -c user.name=b -c user.email=b@c.invalid commit -q --allow-empty -m others; git push -q "$1" HEAD:ds4/test-git"#)
        _ = await sh("echo five > five")
        let third = try await repo.changes(link, project: p)
        do { _ = try await repo.send(third, message: "x", link, project: p); check("someone else's work is not overwritten", false, "") }
        catch { check("someone else's work is not overwritten", mac(#"cd "$1"; git log -1 --format=%s ds4/test-git"#) == "others\n", "\(error)") }
        _ = await sh("printf '[submodule \"x\"]\\n\\tpath = x\\n\\turl = -uid\\n' > .gitmodules")
        do { _ = try await repo.changes(link, project: p); check("a malicious submodule is refused", false, "") } catch { check("a malicious submodule is refused", true, "\(error)") }
        // The real way, over HTTPS, from a tiny public repository. Nothing is sent.
        _ = await sh(empty)
        let hello = try await Repository(workshop: w, folder: tmp.appending(path: "real")).start(RepositoryLink(url: "https://github.com/octocat/Hello-World"), project: p)
        let real = await sh("ls README && git remote")
        check("a real clone from GitHub", hello.branch == "master" && real.output == "README\n", real.output)
    } catch { check("repository", false, "\(error)") }
    _ = await sh(empty)
}
