import CryptoKit
import Foundation

/// One line of the guardian's log. Written in the VM, out of the agent's reach.
public struct WebAccess: Decodable, Sendable, Equatable {
    public var t: Double
    public var host: String
    public var method: String
    public var path: String
    public var esito: String
    public var status: Int?
    public var comando: String?
    public var date: Date { Date(timeIntervalSince1970: t) }
    public var allowed: Bool { esito == "consentito" }
}

/// What the agent did in one project: its commands, each with the web accesses
/// it made, and the accesses that belong to no command.
public struct ActivityEntry: Identifiable, Sendable, Equatable {
    public var id: String
    public var date: Date?
    public var chat: String?
    public var record: CommandRecord?
    public var web: [WebAccess]
    public var blocked: Bool { web.contains { !$0.allowed } || record?.outcome == .refused }

    public static func entries(project: String, conversations: [Conversation], web: [WebAccess]) -> [ActivityEntry] {
        var byCommand = Dictionary(grouping: web) { $0.comando ?? "" }
        var out: [ActivityEntry] = []
        for c in conversations where c.project == project {
            for m in c.messages {
                guard let r = m.record else { continue }
                out.append(ActivityEntry(id: m.id.uuidString, date: r.startedAt ?? c.updatedAt, chat: c.title, record: r,
                                         web: r.runID.flatMap { byCommand.removeValue(forKey: $0) } ?? []))
            }
        }
        // Left by processes in the background, deleted chats or checks.
        for (i, a) in byCommand.values.joined().enumerated() {
            out.append(ActivityEntry(id: "web \(i) \(a.t)", date: a.date, web: [a]))
        }
        return out.sorted { ($0.date ?? .distantPast, $0.id) > ($1.date ?? .distantPast, $1.id) }
    }
}

extension Workshop {
    /// The files that prepare a project, in the order prepara-ambiente.sh uses.
    static let versionedFiles = ["guardiano.py", "controllo.py", "avvia-guardiano.sh", "prepara-vm.sh", "prepara-progetto.sh"]

    /// Changes whenever an update must reach the VM.
    func version() throws -> String {
        var h = SHA256()
        for f in Self.versionedFiles { h.update(data: try Data(contentsOf: scripts.appending(path: f))) }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public func accesses(in project: String) async throws -> [WebAccess] {
        struct Answer: Decodable { var voci: [WebAccess] }
        guard let a = try? JSONDecoder().decode(Answer.self, from: Data(try await tell(project, ["op": "registro"], limit: 4 << 20).utf8)) else {
            throw ChatError("Il registro degli accessi non è leggibile")
        }
        return a.voci
    }
}
