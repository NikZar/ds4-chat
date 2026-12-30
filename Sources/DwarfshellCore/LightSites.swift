import Foundation

/// The sites of the light projects, and the log of what they reached. On the Mac,
/// in the app's own folder, which no fence lets a command read or write.
final class LightSites: @unchecked Sendable {
    private struct Saved: Codable { var projects: [String: [String]] = [:]; var blocked: [String] = [] }
    private let lock = NSLock()
    private let folder: URL
    private var saved: Saved

    init(folder: URL) {
        self.folder = folder
        saved = (try? JSONDecoder().decode(Saved.self, from: Data(contentsOf: folder.appending(path: "sites.json")))) ?? Saved()
    }

    private func change(_ f: (inout Saved) -> Void) throws {
        try lock.withLock {
            var new = saved
            f(&new)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(new).write(to: folder.appending(path: "sites.json"), options: .atomic)
            saved = new
        }
    }

    /// The filter does not open encrypted connections, so it cannot tell reading
    /// from sending: a site is allowed for both, or not at all.
    func rules(_ project: String) -> WebRules {
        lock.withLock {
            var r = WebRules(mode: .chosen, sites: (saved.projects[project] ?? []).sorted().map { Site(host: $0, level: .send) })
            r.blocked = saved.blocked.sorted()
            return r
        }
    }

    func isBlocked(_ host: String) -> Bool { lock.withLock { saved.blocked.contains { host == $0 || host.hasSuffix("." + $0) } } }
    func isAllowed(_ host: String, _ project: String) -> Bool { !isBlocked(host) && lock.withLock { saved.projects[project]?.contains(host) == true } }

    func set(_ host: String, _ on: Bool, _ project: String) throws {
        try change { s in
            s.projects[project, default: []].removeAll { $0 == host }
            if on { s.projects[project, default: []].append(host) }
        }
    }
    func block(_ host: String, _ on: Bool) throws {
        try change { s in s.blocked.removeAll { $0 == host }; if on { s.blocked.append(host) } }
    }
    func forget(_ project: String) throws {
        try change { $0.projects[project] = nil }
        for u in [log(project), log(project).appendingPathExtension("1")] where FileManager.default.fileExists(atPath: u.path) { try FileManager.default.removeItem(at: u) }
    }

    // MARK: Log

    private func log(_ project: String) -> URL { folder.appending(path: "log/\(project).jsonl") }

    func note(_ a: WebAccess, _ project: String) {
        guard let line = try? JSONEncoder().encode(a) else { return }
        lock.withLock {
            let u = log(project), fm = FileManager.default
            try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if let size = try? fm.attributesOfItem(atPath: u.path)[.size] as? Int, size > 5 << 20 {
                let old = u.appendingPathExtension("1")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: u, to: old)
            }
            if !fm.fileExists(atPath: u.path) { fm.createFile(atPath: u.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
            guard let h = try? FileHandle(forWritingTo: u) else { return }
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: line + Data("\n".utf8))
        }
    }

    func accesses(_ project: String, most: Int = 400) -> [WebAccess] {
        lock.withLock {
            guard let d = try? Data(contentsOf: log(project)) else { return [] }
            return d.split(separator: 10).suffix(most).compactMap { try? JSONDecoder().decode(WebAccess.self, from: $0) }
        }
    }
}
