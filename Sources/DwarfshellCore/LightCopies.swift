import DS4Link
import Foundation

/// Copies of the light projects, in the app's own folder, where no command can
/// reach them. On the same disk macOS shares what is equal, so a copy takes
/// room only as the files change.
actor LightCopies {
    private let folder: URL
    static let keep = 20, mostFiles = 200_000, mostOnAnotherDisk = 1 << 30
    /// Rebuilt by tools: counted, not listed. As in copies.py.
    private static let noise: Set<Substring> = [".git", "node_modules", ".venv", "venv", "__pycache__", ".cache", ".npm", ".next", ".pytest_cache", ".build", "DerivedData"]

    init(folder: URL) { self.folder = folder }

    /// What a file was when it was copied. Its last change is told by the system and
    /// cannot be set, so an equal one means an equal file, without reading it.
    struct Entry: Codable, Equatable {
        var mode: UInt16, size: Int64, node: UInt64, changed: Int64
        var isFolder: Bool { mode & S_IFMT == S_IFDIR }
        /// Neither a file, nor a folder, nor a link: nothing to keep.
        var isOther: Bool { ![S_IFDIR, S_IFREG, S_IFLNK].contains(mode & S_IFMT) }
    }

    // MARK: The operations

    func create(_ project: String, _ source: String) throws -> String {
        let now = try Self.look(source), ids = list(project)
        if let last = ids.last, let old = entries(project, last), try Self.compare(source, now, copy(project, last), old, first: true).isEmpty { return last }
        let here = folder.appending(path: project), fm = FileManager.default
        try fm.createDirectory(at: here, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let ms = max(Int(Date().timeIntervalSince1970 * 1000), ids.last.flatMap { Int($0.prefix(13)) }.map { $0 + 1 } ?? 0)
        let id = "\(ms)-\(String(format: "%016lx", UInt64.random(in: 0...UInt64.max)))", new = here.appending(path: ".new." + id)
        do {
            try fm.createDirectory(at: new, withIntermediateDirectories: false)
            try Self.clone(source, new.path + "/files", bytes: now.values.reduce(0) { $0 + ($1.isFolder ? 0 : $1.size) })
            let e = PropertyListEncoder(); e.outputFormat = .binary
            try e.encode(now).write(to: new.appending(path: "entries"))
            try fm.moveItem(at: new, to: here.appending(path: id))
        } catch { Self.remove(new.path); throw error }
        for old in list(project).dropLast(Self.keep) { Self.remove(here.appending(path: old).path) }
        return id
    }

    /// How many there are, without reading what they hold.
    func count(_ project: String) -> Int { list(project).count }

    func snapshots(_ project: String) -> [Snapshot] {
        list(project).reversed().map { id in Snapshot(id: id, bytes: Int(entries(project, id)?.values.reduce(0) { $0 + ($1.isFolder ? 0 : $1.size) } ?? 0)) }
    }

    func changes(_ project: String, _ source: String, since id: String) throws -> FileChanges {
        guard list(project).contains(id), let old = entries(project, id) else { throw Problem("This copy no longer exists") }
        let now = try Self.look(source)
        var listed: [FileChange] = [], others = 0
        for path in try Self.compare(source, now, copy(project, id), old).sorted() {
            // Folders come and go with their files.
            if (now[path] ?? old[path])!.isFolder, now[path] == nil || old[path] == nil || old[path]!.isFolder { continue }
            if path == ".DS_Store" || path.hasSuffix("/.DS_Store") { continue }
            if listed.count >= 300 || path.split(separator: "/").contains(where: Self.noise.contains) { others += 1; continue }
            listed.append(FileChange(path: String(path.prefix(1000)), kind: old[path] == nil ? .added : now[path] == nil ? .removed : .changed, bytes: Int((now[path] ?? old[path])!.size)))
        }
        return FileChanges(listed: listed, others: others)
    }

    /// Puts the files back. Returns the copy made just before, to undo this too.
    func restore(_ project: String, _ source: String, _ id: String) throws -> String {
        guard list(project).contains(id), let old = entries(project, id) else { throw Problem("This copy no longer exists") }
        // Kept aside first: making the new copy may delete the oldest one.
        let aside = folder.appending(path: project + "/.restore." + UUID().uuidString)
        defer { Self.remove(aside.path) }
        try Self.clone(copy(project, id), aside.path, bytes: old.values.reduce(0) { $0 + ($1.isFolder ? 0 : $1.size) })
        let before = try create(project, source)
        let differ = Set(try Self.compare(source, Self.look(source), aside.path, old).map { String($0.split(separator: "/", maxSplits: 1)[0]) })
        guard !differ.isEmpty else { return before }
        // Next to the files, so that the last step is only a change of names. Nothing
        // is written through a path of the project, where a folder could be a link.
        let fm = FileManager.default, work = source + "/.dwarfshell-restore-" + UUID().uuidString
        try fm.createDirectory(atPath: work + "/old", withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(atPath: work + "/new", withIntermediateDirectories: false)
        var moved: [(from: String, to: String)] = []
        do {
            for n in differ where Self.exists(aside.path + "/" + n) { try Self.clone(aside.path + "/" + n, work + "/new/" + n, bytes: 0) }
            for n in differ {
                for (from, to) in [(source + "/" + n, work + "/old/" + n), (work + "/new/" + n, source + "/" + n)] where Self.exists(from) {
                    guard rename(from, to) == 0 else { throw Problem("Some files cannot be put back: \(String(cString: strerror(errno)))") }
                    moved.append((from, to))
                }
            }
        } catch {
            for m in moved.reversed() { _ = rename(m.to, m.from) }
            Self.remove(work)
            throw error
        }
        Self.remove(work)
        return before
    }

    func forget(_ project: String) throws {
        let here = folder.appending(path: project)
        Self.remove(here.path)
        guard !Self.exists(here.path) else { throw Problem("The saved versions cannot be deleted") }
    }

    // MARK: Pieces

    private func copy(_ project: String, _ id: String) -> String { folder.appending(path: "\(project)/\(id)/files").path }
    private func list(_ project: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.appending(path: project).path)) ?? []).filter { $0.wholeMatch(of: #/\d{13}-[0-9a-f]{16}/#) != nil }.sorted()
    }
    private func entries(_ project: String, _ id: String) -> [String: Entry]? {
        (try? Data(contentsOf: folder.appending(path: "\(project)/\(id)/entries"))).flatMap { try? PropertyListDecoder().decode([String: Entry].self, from: $0) }
    }

    static func exists(_ p: String) -> Bool { var s = stat(); return lstat(p, &s) == 0 }

    /// Everything in a folder, without following links nor entering other disks.
    static func look(_ root: String) throws -> [String: Entry] {
        guard let c = strdup(root) else { throw Problem("The project files cannot be read") }
        defer { free(c) }
        var paths: [UnsafeMutablePointer<CChar>?] = [c, nil], out: [String: Entry] = [:]
        guard let f = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { throw Problem("The project files cannot be read") }
        defer { fts_close(f) }
        let skip = root.utf8.count + 1
        while let e = fts_read(f)?.pointee {
            guard e.fts_level > 0 else {
                if Int32(e.fts_info) == FTS_DNR || Int32(e.fts_info) == FTS_NS { throw Problem("The project files cannot be read") }
                continue
            }
            if Int32(e.fts_info) == FTS_DP { continue }
            let path = String(String(cString: e.fts_path).utf8.dropFirst(skip)) ?? ""
            if e.fts_level == 1, path.hasPrefix(".dwarfshell-restore-") { fts_set(f, fts_children(f, 0), 0); continue }
            guard let s = e.fts_statp?.pointee, ![FTS_NS, FTS_ERR].contains(Int32(e.fts_info)) else { throw Problem("Some files of the project cannot be read: \(VisibleText.of(path))") }
            out[path] = Entry(mode: s.st_mode, size: s.st_size, node: s.st_ino, changed: Int64(s.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(s.st_ctimespec.tv_nsec))
            guard out.count <= mostFiles else { throw Problem("The project has too many files") }
        }
        return out
    }

    /// The paths that differ between the project and a copy of it.
    private static func compare(_ source: String, _ now: [String: Entry], _ copy: String, _ old: [String: Entry], first: Bool = false) throws -> [String] {
        var out: [String] = []
        for (p, n) in now where !n.isOther {
            guard let o = old[p] else { out.append(p); if first { return out }; continue }
            if n == o { continue }
            if n.mode == o.mode, n.isFolder || n.size == o.size && same(source + "/" + p, copy + "/" + p, link: n.mode & S_IFMT == S_IFLNK) { continue }
            out.append(p)
            if first { return out }
        }
        for (p, o) in old where !o.isOther && now[p] == nil { out.append(p); if first { return out } }
        return out
    }

    private static func same(_ a: String, _ b: String, link: Bool) -> Bool {
        if link {
            func target(_ p: String) -> [UInt8]? { var t = [UInt8](repeating: 0, count: Int(MAXPATHLEN)); let n = readlink(p, &t, t.count); return n < 0 ? nil : Array(t[0..<n]) }
            return target(a).map { $0 == target(b) } ?? false
        }
        let x = Darwin.open(a, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC), y = Darwin.open(b, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        defer { if x >= 0 { close(x) }; if y >= 0 { close(y) } }
        guard x >= 0, y >= 0 else { return false }
        var m = [UInt8](repeating: 0, count: 1 << 18), n = m
        while true {
            let i = read(x, &m, m.count), j = read(y, &n, n.count)
            guard i == j, i >= 0 else { return false }
            if i == 0 { return true }
            guard memcmp(m, n, i) == 0 else { return false }
        }
    }

    private static func clone(_ from: String, _ to: String, bytes: Int64) throws {
        if clonefile(from, to, UInt32(CLONE_NOFOLLOW)) == 0 { return }
        let why = errno
        guard why == EXDEV || why == ENOTSUP else { throw Problem("The files cannot be copied: \(String(cString: strerror(why)))") }
        // Another disk: every byte is copied.
        guard bytes <= mostOnAnotherDisk else { throw Problem("The project is larger than 1 GB and is on another disk") }
        guard copyfile(from, to, nil, copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW)) == 0 else { throw Problem("The files cannot be copied: \(String(cString: strerror(errno)))") }
    }

    /// Also what the project had made read-only. Never through links.
    static func remove(_ path: String) {
        if (try? FileManager.default.removeItem(atPath: path)) != nil || !exists(path) { return }
        // From the top: a closed folder must open before what is in it can be seen.
        func open(_ p: String) {
            var s = stat()
            guard lstat(p, &s) == 0, s.st_mode & S_IFMT == S_IFDIR else { return }
            lchflags(p, 0)
            lchmod(p, 0o700)
            for n in (try? FileManager.default.contentsOfDirectory(atPath: p)) ?? [] { open(p + "/" + n) }
        }
        open(path)
        try? FileManager.default.removeItem(atPath: path)
    }
}
