import CryptoKit
import Foundation

/// One line of the guardian's log. Written in the VM, out of the agent's reach.
public struct WebAccess: Codable, Sendable, Equatable {
    public var t: Double
    public var host: String
    public var method: String
    public var path: String
    public var outcome: String
    public var status: Int?
    public var command: String?
    public var date: Date { Date(timeIntervalSince1970: t) }
    public var allowed: Bool { outcome == "allowed" }
}

/// What the agent did in one project: its commands, each with the web accesses
/// it made, and the accesses that belong to no command.
public struct ActivityEntry: Identifiable, Sendable, Equatable {
    public var id: String
    public var date: Date?
    public var chat: String?
    public var record: CommandRecord?
    /// What the command answered, as the model read it. Not kept here: it is the text of the message in the chat.
    public var result: String?
    public var web: [WebAccess]
    public var blocked: Bool { web.contains { !$0.allowed } || record?.outcome == .refused }

    public static func entries(project: String, conversations: [Conversation], web: [WebAccess]) -> [ActivityEntry] {
        var byCommand = Dictionary(grouping: web) { $0.command ?? "" }
        var out: [ActivityEntry] = []
        for c in conversations where c.project == project {
            for m in c.messages {
                guard let r = m.record else { continue }
                out.append(ActivityEntry(id: m.id.uuidString, date: r.startedAt ?? c.updatedAt, chat: c.title, record: r, result: m.text,
                                         web: r.runID.flatMap { byCommand.removeValue(forKey: $0) } ?? []))
            }
        }
        // Left by processes in the background, deleted chats or checks.
        for (i, a) in byCommand.values.joined().enumerated() {
            out.append(ActivityEntry(id: "web \(i) \(a.t)", date: a.date, web: [a]))
        }
        return out.sorted { ($0.date ?? .distantPast, $0.id) > ($1.date ?? .distantPast, $1.id) }
    }

    /// How many commands of a project the app stopped for their time after a moment: news for the panel, unlike a command
    /// that ends with an error, which is the agent's daily bread. The latest messages are read first, and no further back than needed.
    public static func stoppedForTime(in conversations: [Conversation], project: String, since: Date) -> Int {
        var n = 0
        for c in conversations where c.project == project && c.updatedAt >= since {
            for m in c.messages.reversed() {
                guard let r = m.record, let start = r.startedAt else { continue }
                if start.addingTimeInterval(r.seconds ?? 0) < since { break }
                if r.outcome == .timedOut { n += 1 }
            }
        }
        return n
    }
}

extension Workshop {
    /// The files that prepare a project, in the order prepare-environment.sh uses.
    static let versionedFiles = ["guardian.py", "control.py", "start-guardian.sh", "prepare-vm.sh", "prepare-project.sh"]

    /// Changes whenever an update must reach the VM.
    func version() throws -> String {
        var h = SHA256()
        for f in Self.versionedFiles { h.update(data: try Data(contentsOf: scripts.appending(path: f))) }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public func accesses(in project: String) async throws -> [WebAccess] {
        struct Answer: Decodable { var entries: [WebAccess] }
        guard let a = try? JSONDecoder().decode(Answer.self, from: Data(try await tell(project, .log, limit: 4 << 20).utf8)) else {
            throw Problem("The access log cannot be read")
        }
        return a.entries
    }
}
