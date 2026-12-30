import DS4Link
import Foundation

/// One file or folder of a project.
public struct ProjectItem: Identifiable, Hashable, Sendable {
    /// Its path from the project's folder, in the exact bytes, which may not be valid text.
    public let id: Data
    public let isFolder: Bool
    public let size: Int
    public init(id: Data, isFolder: Bool, size: Int) { self.id = id; self.isFolder = isFolder; self.size = size }
    public var name: String { VisibleText.of(String(decoding: id.split(separator: 47).last ?? Data(), as: UTF8.self)) }

    public func isInside(_ folder: Data) -> Bool { id.count > folder.count + 1 && id.starts(with: folder + [47]) }
    static func path(_ name: Data, in folder: Data) -> Data { folder.isEmpty ? name : folder + [47] + name }
    static func sorted(_ all: [ProjectItem]) -> [ProjectItem] {
        all.map { ($0, $0.name.lowercased()) }.sorted { ($0.0.isFolder ? 0 : 1, $0.1) < ($1.0.isFolder ? 0 : 1, $1.1) }.map(\.0)
    }
}

/// What is in some folders of a project. The project's own folder is the empty path;
/// those that are not there any more are missing.
public typealias ProjectTree = [Data: [ProjectItem]]

/// The files of a light project, as the Finder would show them.
public enum LightFiles {
    public static func list(_ root: String, _ folders: [Data]) -> ProjectTree {
        var out = ProjectTree()
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        for f in folders {
            let u = f.isEmpty ? URL(filePath: root) : URL(filePath: root).appending(path: String(decoding: f, as: UTF8.self))
            // A link that took the place of a folder could lead out of the project.
            guard let real = RealPath.of(u), f.isEmpty || real.hasPrefix(root + "/"),
                  let all = try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: Array(keys)) else { continue }
            out[f] = ProjectItem.sorted(all.filter { $0.lastPathComponent != ".DS_Store" }.map {
                let v = try? $0.resourceValues(forKeys: keys)
                return ProjectItem(id: ProjectItem.path(Data($0.lastPathComponent.utf8), in: f), isFolder: v?.isDirectory == true && v?.isSymbolicLink != true, size: v?.fileSize ?? 0)
            })
        }
        return out
    }
}

public struct NameConflict: LocalizedError, Equatable {
    public let names: [String]
    public var errorDescription: String? { String(localized: "Already in the project: \(names.joined(separator: ", "))") }
}

/// Files are copied, never shared: the workshop must not see any Mac folder.
extension LightMode {
    public func files(in project: String, folders: [Data]) async throws -> ProjectTree {
        guard let f = folder(of: project) else { throw ChatError("The project files cannot be read") }
        // Reading a folder can wait for a disk.
        let t = await Task.detached { LightFiles.list(f, folders) }.value
        guard !folders.contains(Data()) || t[Data()] != nil else { throw ChatError("The project files cannot be read") }
        return t
    }

    public func read(_ path: String, in project: String, limit: Int) async -> Data? {
        guard let f = folder(of: project) else { return nil }
        return LightFiles.read(f, path, limit: limit)
    }
}

extension Workshop {
    public static let transferLimit = 1 << 30
    private static let reserved: Set<String> = [".workshop", ".workshop.lock"]

    func script(_ s: String, _ project: String, _ arguments: [String] = []) async throws -> [String] {
        ["shell", "--start=false", "--workdir", "/", vm, "/snap/bin/workshop", "-p", try await folder(of: project),
         "exec", "agent", "--", "timeout", "600", "bash", "-c", s, "ds4"] + arguments
    }

    public func files(in project: String) async throws -> [ProjectItem] { try await files(in: project, folders: [Data()])[Data()] ?? [] }

    public func files(in project: String, folders: [Data]) async throws -> ProjectTree {
        let t = try TemporaryFolder()
        let asked = t.url.appending(path: "folders"), out = t.url.appending(path: "list")
        try Data(folders.flatMap { "./".utf8 + $0 + [0] }).write(to: asked)
        // "d" and a folder, then "i", its kind, size and name for each item in it.
        let find = #"""
            cd /project || exit 1
            while IFS= read -r -d '' d; do
              [ -d "$d" ] && [ ! -L "$d" ] || continue
              printf 'd\0%s\0' "$d"
              find "$d" -mindepth 1 -maxdepth 1 \( -type f -o -type d \) ! -name '.ds4-import.*' -printf 'i\0%y %s %f\0' 2>/dev/null
            done; exit 0
            """#
        let r = try await transfer(limactl, script(find, project), input: asked, output: out, limit: 32 << 20)
        guard r.status == 0 else { throw ChatError("The project files cannot be read") }
        var tree = ProjectTree(), now: Data?
        let parts = try Data(contentsOf: out).split(separator: 0, omittingEmptySubsequences: false)
        for (kind, value) in zip(parts, parts.dropFirst()).enumerated().filter({ $0.offset % 2 == 0 }).map(\.element) {
            if kind == Data("d".utf8) { now = Data(value.dropFirst(2)); tree[now!] = []; continue }
            let p = value.split(separator: 32, maxSplits: 2, omittingEmptySubsequences: false)
            guard let f = now, p.count == 3, !p[2].isEmpty, !(f.isEmpty && Self.reserved.contains(String(decoding: p[2], as: UTF8.self))) else { continue }
            tree[f]!.append(ProjectItem(id: ProjectItem.path(Data(p[2]), in: f), isFolder: p[0] == Data("d".utf8), size: Int(String(decoding: p[1], as: UTF8.self)) ?? 0))
        }
        return tree.mapValues(ProjectItem.sorted)
    }

    /// Copies files and folders from the Mac. Unpacking happens inside the
    /// workshop, so links placed there by the agent cannot lead out of it.
    /// Throws NameConflict, having changed nothing, unless `replacing`.
    public func add(_ urls: [URL], to project: String, replacing: Bool) async throws {
        let names = urls.map(\.lastPathComponent)
        guard !urls.isEmpty else { return }
        guard Set(names).count == names.count else { throw ChatError("You chose two items with the same name") }
        if let n = names.first(where: { Self.reserved.contains($0) || $0.hasPrefix(".ds4-import.") }) {
            throw ChatError("“\(n)” is a name reserved for the isolated environment")
        }
        let t = try TemporaryFolder()
        let archive = t.url.appending(path: "in.tar"), out = t.url.appending(path: "out")
        // "./" also keeps names that start with "-" or "@" from being options.
        let arguments = ["-c", "-f", "-", "--no-xattrs", "--no-acls", "--no-fflags", "--no-mac-metadata", "--exclude", ".DS_Store"] +
            urls.flatMap { ["-C", $0.deletingLastPathComponent().path, "./" + $0.lastPathComponent] }
        let packed = try await transfer("/usr/bin/tar", arguments, output: archive, limit: Self.transferLimit)
        if packed.message.contains("Operation not permitted") || packed.message.contains("Permission denied") {
            throw ChatError("macOS does not let Dwarfshell read these files. You can allow it in System Settings, Privacy & Security, Files & Folders")
        }
        guard packed.status == 0 else { throw ChatError("The chosen files cannot be read. \(packed.message)") }

        // macOS often stores "è" as two characters. Linux compares names byte by
        // byte, so the agent would not find the file by typing its name.
        let unpack = #"""
            set -e; shopt -s dotglob nullglob; cd /project
            t=$(mktemp -d ./.ds4-import.XXXXXX); trap 'rm -rf -- "$t"' EXIT
            tar -x -f - -C "$t" --no-same-owner --warning=no-unknown-keyword
            python3 -I -c '
            import os, sys, unicodedata
            for d, folders, files in os.walk(sys.argv[1], topdown=False):
                for n in folders + files:
                    m = os.path.join(d, unicodedata.normalize("NFC", n))
                    if not os.path.lexists(m): os.rename(os.path.join(d, n), m)
            ' "$t"
            clash=
            for f in "$t"/*; do n=${f##*/}; if [ -e "./$n" ] || [ -L "./$n" ]; then clash=1; [ "$1" = 1 ] || printf '%s\0' "$n"; fi; done
            if [ -n "$clash" ] && [ "$1" != 1 ]; then exit 17; fi
            for f in "$t"/*; do n=${f##*/}; rm -rf -- "./$n"; mv -T -- "$f" "./$n"; done
            """#
        let r = try await transfer(limactl, script(unpack, project, [replacing ? "1" : "0"]), input: archive, output: out, limit: 4 << 20)
        if r.status == 17 {
            throw NameConflict(names: try Data(contentsOf: out).split(separator: 0).map { VisibleText.of(String(decoding: $0, as: UTF8.self)) })
        }
        guard r.status == 0 else { throw ChatError("Copying into the project failed. \(r.message)") }
    }

    /// Run where the agent runs, so that a link left there by the agent leads nowhere it could not go by itself.
    static let receiving = #"""
        set -eu; [ -d received ] || mkdir received
        n=1; while [ -e "received/$1-$n.$2" ] || [ -L "received/$1-$n.$2" ]; do n=$((n + 1)); [ $n -lt 10000 ] || exit 1; done
        cat > "received/$1-$n.$2" || { rm -f "received/$1-$n.$2"; exit 1; }
        echo "$n"
        """#

    /// The path that the script has chosen.
    static func received(_ name: String, _ kind: String, status: Int, _ output: String) throws -> String {
        guard status == 0, let n = Int(output.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw ChatError("Copying into the project failed. \(VisibleText.of(String(output.prefix(300))))")
        }
        return "received/\(name)-\(n).\(kind)"
    }

    public func receive(_ data: Data, name: String, kind: String, in project: String) async throws -> String {
        let t = try TemporaryFolder(), file = t.url.appending(path: "in"), out = t.url.appending(path: "out")
        try data.write(to: file)
        let r = try await transfer(limactl, script("cd /project; " + Self.receiving, project, [name, kind]), input: file, output: out, limit: 4096)
        return try Self.received(name, kind, status: r.status, r.status == 0 ? String(decoding: Data(contentsOf: out), as: UTF8.self) : r.message)
    }

    /// Copies items to a Mac folder without replacing anything there. The agent
    /// may have made them, so only plain files and folders come through.
    public func save(_ items: [ProjectItem], from project: String, to folder: URL) async throws -> (saved: [URL], skipped: Int) {
        guard !items.isEmpty else { return ([], 0) }
        let t = try TemporaryFolder()
        let list = t.url.appending(path: "names"), archive = t.url.appending(path: "out.tar"), staging = t.url.appending(path: "files")
        try Data(items.flatMap { Data("./".utf8) + $0.id + [0] }).write(to: list)
        let pack = "cd /project && exec tar -c -f - --format=gnu --hard-dereference --null --verbatim-files-from --files-from=-"
        let r = try await transfer(limactl, script(pack, project), input: list, output: archive, limit: Self.transferLimit)
        guard r.status == 0 else { throw ChatError("Copying from the project failed. \(r.message)") }
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        let skipped = try await Task.detached { try Untar.extract(archive, to: staging) }.value
        var saved: [URL] = []
        // One that is deep in the project comes alone, without the folders around it.
        for i in items.sorted(by: { $0.name < $1.name }) {
            guard let u = Untar.place(i.id, in: staging), (try? FileManager.default.attributesOfItem(atPath: u.path)) != nil else { continue }
            let to = Self.freeName(u.lastPathComponent, in: folder)
            try FileManager.default.moveItem(at: u, to: to)
            saved.append(to)
        }
        return (saved, skipped)
    }

    static func freeName(_ name: String, in folder: URL) -> URL {
        let plain = folder.appending(path: name)
        let base = plain.deletingPathExtension().lastPathComponent, ext = plain.pathExtension
        var u = plain, n = 2
        // attributesOfItem does not follow links, so a broken link counts too.
        while (try? FileManager.default.attributesOfItem(atPath: u.path)) != nil {
            u = folder.appending(path: ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return u
    }

    /// Runs a program between two files. Stops it when the output grows too
    /// much, when it takes ten minutes, or when the task is cancelled.
    func transfer(_ program: String, _ arguments: [String], input: URL? = nil, output: URL, limit: Int) async throws
        -> (status: Int, message: String)
    {
        FileManager.default.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let errors = output.appendingPathExtension("err")
        FileManager.default.createFile(atPath: errors.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let p = Process()
        p.executableURL = URL(filePath: program)
        p.arguments = arguments
        p.currentDirectoryURL = URL(filePath: "/")
        p.standardInput = try input.map { try FileHandle(forReadingFrom: $0) } ?? FileHandle.nullDevice
        p.standardOutput = try FileHandle(forWritingTo: output)
        p.standardError = try FileHandle(forWritingTo: errors)
        func size(_ u: URL) -> Int { (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0 }
        try p.run()
        let clock = ContinuousClock(), end = clock.now + .seconds(600)
        var problem: Error?
        while p.isRunning, problem == nil {
            if Task.isCancelled { problem = CancellationError() }
            else if size(output) > limit || size(errors) > 4 << 20 { problem = ChatError("Too much data: the maximum at a time is 1 GB") }
            else if clock.now > end { problem = ChatError("Copying is taking too long") }
            else { try? await Task.sleep(for: .milliseconds(30)) }
        }
        if p.isRunning { p.terminate(); p.waitUntilExit() }
        if problem == nil, size(output) > limit { problem = ChatError("Too much data: the maximum at a time is 1 GB") }
        if let problem { throw problem }
        let text = String(decoding: (try? Data(contentsOf: errors)) ?? Data(), as: UTF8.self)
        return (Int(p.terminationStatus), VisibleText.of(String((text.split(separator: "\n").last ?? "").prefix(300))))
    }
}

final class TemporaryFolder {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "dwarfshell-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    deinit { try? FileManager.default.removeItem(at: url) }
}

/// Reads the archives GNU tar writes, and nothing more. A general tool would
/// also follow links, absolute paths and compression chosen by the agent.
enum Untar {
    /// Returns how many entries were left out.
    static func extract(_ archive: URL, to root: URL) throws -> Int {
        let bad = ChatError("The archive received from the project is not valid")
        let f = try FileHandle(forReadingFrom: archive)
        defer { try? f.close() }
        func read(_ n: Int) throws -> Data {
            if n == 0 { return Data() }
            guard let d = try f.read(upToCount: n), d.count == n else { throw bad }
            return d
        }
        var long: Data?, skipped = 0, entries = 0
        // Like a download, so that macOS warns before running it.
        let mark = "0081;\(String(Int(Date().timeIntervalSince1970), radix: 16));Dwarfshell;"
        while true {
            let h = try read(512)
            if h.allSatisfy({ $0 == 0 }) { break }
            entries += 1
            guard entries <= 200_000 else { throw ChatError("Too many files: the maximum at a time is 200,000") }
            let sum = h.enumerated().reduce(0) { $0 + ((148..<156).contains($1.offset) ? 32 : Int($1.element)) }
            guard octal(h[148..<156]) == sum, let size = octal(h[124..<136]), let mode = octal(h[100..<108]) else { throw bad }
            let padding = (512 - size % 512) % 512
            let kind = h[156]
            if kind == UInt8(ascii: "L") {
                guard size <= 64 * 1024 else { throw bad }
                long = try read(size).prefix { $0 != 0 }
                _ = try read(padding)
                continue
            }
            if kind == UInt8(ascii: "K") { _ = try read(size + padding); continue }
            let name: Data = long ?? h[0..<100].prefix { $0 != 0 }
            long = nil
            let isFile = kind == UInt8(ascii: "0") || kind == 0, isFolder = kind == UInt8(ascii: "5")
            guard let target = place(name, in: root), isFile || isFolder else {
                if !isFolder || size > 0 { skipped += 1 }
                try f.seek(toOffset: try f.offset() + UInt64(size + padding))
                continue
            }
            if isFolder {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            // O_EXCL: names that differ only in case are the same file here.
            let fd = open(target.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode & 0o100 != 0 ? 0o755 : 0o644)
            guard fd >= 0 else {
                skipped += 1
                try f.seek(toOffset: try f.offset() + UInt64(size + padding))
                continue
            }
            let out = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var left = size
            while left > 0 { let n = min(left, 1 << 20); try out.write(contentsOf: read(n)); left -= n }
            guard fsetxattr(fd, "com.apple.quarantine", mark, mark.utf8.count, 0, 0) == 0 else { throw bad }
            try out.close()
            _ = try read(padding)
        }
        // An app is a folder, and macOS looks at the mark on the folder.
        for case let u as URL in FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey]) ?? .init()
        where try u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
            guard setxattr(u.path, "com.apple.quarantine", mark, mark.utf8.count, 0, XATTR_NOFOLLOW) == 0 else { throw bad }
        }
        return skipped
    }

    /// Nil for the root itself and for any path that would leave it.
    static func place(_ name: Data, in root: URL) -> URL? {
        guard name.first != UInt8(ascii: "/") else { return nil }
        let parts = String(decoding: name, as: UTF8.self).split(separator: "/").filter { $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        return parts.reduce(root) { $0.appending(path: VisibleText.of(String($1))) }
    }

    private static func octal(_ d: Data) -> Int? {
        let s = String(decoding: d.prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        guard s.allSatisfy({ ("0"..."7").contains($0) }) else { return nil }
        return s.isEmpty ? 0 : Int(s, radix: 8)
    }
}
