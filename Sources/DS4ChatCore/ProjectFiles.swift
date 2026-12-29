import Foundation

/// One item at the top of a project's folder.
public struct ProjectItem: Identifiable, Hashable, Sendable {
    /// The exact bytes of the name, which may not be valid text.
    public let id: Data
    public let isFolder: Bool
    public let size: Int
    public var name: String { Workshop.visible(String(decoding: id, as: UTF8.self)) }
}

public struct NameConflict: LocalizedError, Equatable {
    public let names: [String]
    public var errorDescription: String? { "Nel progetto c'è già: \(names.joined(separator: ", "))" }
}

/// Files are copied, never shared: the workshop must not see any Mac folder.
extension Workshop {
    public static let transferLimit = 1 << 30
    private static let reserved: Set<String> = [".workshop", ".workshop.lock"]

    private func script(_ s: String, _ project: String, _ arguments: [String] = []) async throws -> [String] {
        ["shell", "--start=false", "--workdir", "/", vm, "/snap/bin/workshop", "-p", try await folder(of: project),
         "exec", "agent", "--", "timeout", "600", "bash", "-c", s, "ds4"] + arguments
    }

    public func files(in project: String) async throws -> [ProjectItem] {
        let t = try TemporaryFolder()
        let out = t.url.appending(path: "list")
        let find = #"cd /project && find . -mindepth 1 -maxdepth 1 \( -type f -o -type d \) ! -name '.ds4-import.*' -printf '%y %s %f\0'"#
        let r = try await transfer(limactl, script(find, project), output: out, limit: 4 << 20)
        guard r.status == 0 else { throw ChatError("Non riesco a leggere i file del progetto") }
        return try Data(contentsOf: out).split(separator: 0).compactMap { row in
            let p = row.split(separator: 32, maxSplits: 2, omittingEmptySubsequences: false)
            guard p.count == 3, !p[2].isEmpty, !Self.reserved.contains(String(decoding: p[2], as: UTF8.self)) else { return nil }
            return ProjectItem(id: Data(p[2]), isFolder: p[0] == Data("d".utf8), size: Int(String(decoding: p[1], as: UTF8.self)) ?? 0)
        }
        .sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }

    /// Copies files and folders from the Mac. Unpacking happens inside the
    /// workshop, so links placed there by the agent cannot lead out of it.
    /// Throws NameConflict, having changed nothing, unless `replacing`.
    public func add(_ urls: [URL], to project: String, replacing: Bool) async throws {
        let names = urls.map(\.lastPathComponent)
        guard !urls.isEmpty else { return }
        guard Set(names).count == names.count else { throw ChatError("Hai scelto due elementi con lo stesso nome") }
        if let n = names.first(where: { Self.reserved.contains($0) || $0.hasPrefix(".ds4-import.") }) {
            throw ChatError("«\(n)» è un nome riservato all'ambiente isolato")
        }
        let t = try TemporaryFolder()
        let archive = t.url.appending(path: "in.tar"), out = t.url.appending(path: "out")
        // "./" also keeps names that start with "-" or "@" from being options.
        let arguments = ["-c", "-f", "-", "--no-xattrs", "--no-acls", "--no-fflags", "--no-mac-metadata", "--exclude", ".DS_Store"] +
            urls.flatMap { ["-C", $0.deletingLastPathComponent().path, "./" + $0.lastPathComponent] }
        let packed = try await transfer("/usr/bin/tar", arguments, output: archive, limit: Self.transferLimit)
        if packed.message.contains("Operation not permitted") || packed.message.contains("Permission denied") {
            throw ChatError("macOS non permette a DS4 Chat di leggere questi file. Puoi consentirlo in Impostazioni di Sistema, Privacy e sicurezza, File e cartelle")
        }
        guard packed.status == 0 else { throw ChatError("Non riesco a leggere i file scelti. \(packed.message)") }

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
            throw NameConflict(names: try Data(contentsOf: out).split(separator: 0).map { Self.visible(String(decoding: $0, as: UTF8.self)) })
        }
        guard r.status == 0 else { throw ChatError("Copia nel progetto non riuscita. \(r.message)") }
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
        guard r.status == 0 else { throw ChatError("Copia dal progetto non riuscita. \(r.message)") }
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        let skipped = try await Task.detached { try Untar.extract(archive, to: staging) }.value
        var saved: [URL] = []
        for u in try FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil).sorted(by: { $0.path < $1.path }) {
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
    private func transfer(_ program: String, _ arguments: [String], input: URL? = nil, output: URL, limit: Int) async throws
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
            else if size(output) > limit || size(errors) > 4 << 20 { problem = ChatError("Troppi dati: il massimo per volta è 1 GB") }
            else if clock.now > end { problem = ChatError("La copia richiede troppo tempo") }
            else { try? await Task.sleep(for: .milliseconds(30)) }
        }
        if p.isRunning { p.terminate(); p.waitUntilExit() }
        if problem == nil, size(output) > limit { problem = ChatError("Troppi dati: il massimo per volta è 1 GB") }
        if let problem { throw problem }
        let text = String(decoding: (try? Data(contentsOf: errors)) ?? Data(), as: UTF8.self)
        return (Int(p.terminationStatus), Self.visible(String((text.split(separator: "\n").last ?? "").prefix(300))))
    }
}

private final class TemporaryFolder {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "ds4chat-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    deinit { try? FileManager.default.removeItem(at: url) }
}

/// Reads the archives GNU tar writes, and nothing more. A general tool would
/// also follow links, absolute paths and compression chosen by the agent.
enum Untar {
    /// Returns how many entries were left out.
    static func extract(_ archive: URL, to root: URL) throws -> Int {
        let bad = ChatError("L'archivio ricevuto dal progetto non è valido")
        let f = try FileHandle(forReadingFrom: archive)
        defer { try? f.close() }
        func read(_ n: Int) throws -> Data {
            if n == 0 { return Data() }
            guard let d = try f.read(upToCount: n), d.count == n else { throw bad }
            return d
        }
        var long: Data?, skipped = 0, entries = 0
        // Like a download, so that macOS warns before running it.
        let mark = "0081;\(String(Int(Date().timeIntervalSince1970), radix: 16));DS4 Chat;"
        while true {
            let h = try read(512)
            if h.allSatisfy({ $0 == 0 }) { break }
            entries += 1
            guard entries <= 200_000 else { throw ChatError("Troppi file: il massimo per volta è 200.000") }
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
            guard let target = try place(name, in: root), isFile || isFolder else {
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
    private static func place(_ name: Data, in root: URL) throws -> URL? {
        guard name.first != UInt8(ascii: "/") else { return nil }
        let parts = String(decoding: name, as: UTF8.self).split(separator: "/").filter { $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        return parts.reduce(root) { $0.appending(path: Workshop.visible(String($1))) }
    }

    private static func octal(_ d: Data) -> Int? {
        let s = String(decoding: d.prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        guard s.allSatisfy({ ("0"..."7").contains($0) }) else { return nil }
        return s.isEmpty ? 0 : Int(s, radix: 8)
    }
}
