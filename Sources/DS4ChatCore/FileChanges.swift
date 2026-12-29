import Foundation

public struct FileChange: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable { case added = "nuovo", changed = "modificato", removed = "tolto" }
    public var path: String
    public var tipo: Kind
    public var bytes: Int
    public var id: String { path }
    public init(path: String, tipo: Kind, bytes: Int) { self.path = path; self.tipo = tipo; self.bytes = bytes }
    public var name: String { Workshop.visible(path.split(separator: "/").last.map(String.init) ?? path) }
    public var folder: String { Workshop.visible(path.split(separator: "/").dropLast().joined(separator: "/")) }
}

/// What one request did to the files: the project now against the copy made
/// before it. Worked out in the VM, not told by the agent.
public struct FileChanges: Codable, Sendable, Equatable {
    public var cambi: [FileChange]
    /// Changed too, but not listed: caches, installed packages, or too many.
    public var altri: Int
    /// The user has gone back to a copy older than these changes.
    public var undone: Bool?
    public init(cambi: [FileChange], altri: Int) { self.cambi = cambi; self.altri = altri }

    /// Several requests, oldest first, as if they had been one.
    static func together(_ all: [FileChanges]) -> FileChanges {
        var found: [String: FileChange] = [:], order: [String] = []
        for c in all where c.undone != true {
            for var f in c.cambi {
                order.removeAll { $0 == f.path }
                switch (found[f.path]?.tipo, f.tipo) {
                case (.added, .removed): found[f.path] = nil; continue
                case (.added, _): f.tipo = .added
                case (.removed, .added), (.changed, .added): f.tipo = .changed
                default: break
                }
                found[f.path] = f
                order.append(f.path)
            }
        }
        // Latest first.
        return FileChanges(cambi: order.reversed().compactMap { found[$0] }, altri: all.filter { $0.undone != true }.map(\.altri).max() ?? 0)
    }
}

extension Workshop {
    public func changes(since snapshot: String, in project: String) async throws -> FileChanges {
        try await copies(FileChanges.self, "cambi", project, [snapshot])
    }
}

/// The panel's figures, for one chat or for the whole project.
public struct ActivitySummary: Sendable, Equatable {
    public struct Host: Identifiable, Sendable, Equatable {
        public var host: String
        public var reads = 0, sends = 0, blocked = 0
        public var id: String { host }
    }
    public var entries: [ActivityEntry]
    public var hosts: [Host]
    public var files: FileChanges

    public var commands: Int { entries.count { $0.record != nil } }
    public var failed: Int { entries.count { e in e.record.map { $0.outcome != .finished || $0.exitCode != 0 } ?? false } }
    public var seconds: Double { entries.reduce(0) { $0 + ($1.record?.seconds ?? 0) } }
    public var accesses: Int { hosts.reduce(0) { $0 + $1.reads + $1.sends } }
    public var blocked: Int { hosts.reduce(0) { $0 + $1.blocked } }

    /// Accesses that belong to no command count only for the whole project.
    public init(project: String, chat: UUID?, conversations: [Conversation], web: [WebAccess]) {
        let mine = conversations.filter { $0.project == project && (chat == nil || $0.id == chat) }
        entries = ActivityEntry.entries(project: project, conversations: mine, web: web).filter { chat == nil || $0.record != nil }
        var found: [String: Host] = [:]
        for a in entries.flatMap(\.web) {
            var h = found[a.host] ?? Host(host: a.host)
            if !a.allowed { h.blocked += 1 } else if ["GET", "HEAD"].contains(a.method) { h.reads += 1 } else { h.sends += 1 }
            found[a.host] = h
        }
        // What needs a look comes first.
        hosts = found.values.sorted { ($0.blocked, $0.sends, $0.reads, $1.host) > ($1.blocked, $1.sends, $1.reads, $0.host) }
        let requests = mine.flatMap(\.messages).filter { $0.changes != nil }.sorted { ($0.snapshot ?? "") < ($1.snapshot ?? "") }
        files = .together(requests.compactMap(\.changes))
    }
}
