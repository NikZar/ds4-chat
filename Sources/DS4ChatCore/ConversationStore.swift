import Foundation

/// One private JSON file per conversation.
public struct ConversationStore: Sendable {
    let folder: URL

    public init(folder: URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    private func url(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).json") }

    public func save(_ c: Conversation) throws {
        try JSONEncoder().encode(c).write(to: url(c.id), options: .atomic)
    }

    public func delete(_ id: UUID) throws {
        try FileManager.default.removeItem(at: url(id))
    }

    /// Unreadable files are left alone and reported.
    public func load() throws -> (conversations: [Conversation], unreadable: [String]) {
        var out: [Conversation] = [], bad: [String] = []
        for f in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where f.pathExtension == "json" {
            if let c = try? JSONDecoder().decode(Conversation.self, from: Data(contentsOf: f)) {
                out.append(c)
            } else {
                bad.append(f.lastPathComponent)
            }
        }
        return (out.sorted { $0.updatedAt > $1.updatedAt }, bad)
    }
}
