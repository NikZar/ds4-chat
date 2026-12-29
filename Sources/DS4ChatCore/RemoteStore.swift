import DS4Link
import Foundation

/// A phone the user has paired. The Mac has only its public keys.
public struct PairedPhone: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    var key: Data
    var sessionKey: Data
    var approvalKey: Data
    public var added = Date()
    public var lastSeen: Date?
}

/// One line for everything a phone did. No text of chats or commands.
public struct RemoteEvent: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable { case paired, connected, asked, stopped, allowedCommand, allowedSite, refused, rejected, removed, changedConfirmations, changedWeb, addedSite, removedSite }
    public var id = UUID()
    public var date = Date()
    public var phone: String
    public var kind: Kind
    /// The project, or the site.
    public var detail: String?
}

/// Private files next to the chats, readable only by the user.
struct RemoteStore {
    struct Phones: Codable { var mac = UUID(); var phones: [PairedPhone] = [] }
    static let events = 200
    let folder: URL
    private var phonesFile: URL { folder.appending(path: "phones.json") }
    private var logFile: URL { folder.appending(path: "phones-log.json") }

    /// Nil when there is a file that cannot be read: it must not be replaced.
    func phones() -> Phones? {
        guard FileManager.default.fileExists(atPath: phonesFile.path) else { return Phones() }
        return (try? Data(contentsOf: phonesFile)).flatMap { try? JSONDecoder().decode(Phones.self, from: $0) }
    }
    func save(_ p: Phones) throws { try write(JSONEncoder().encode(p), phonesFile) }
    func log() -> [RemoteEvent] { (try? Data(contentsOf: logFile)).flatMap { try? JSONDecoder().decode([RemoteEvent].self, from: $0) } ?? [] }
    func save(_ l: [RemoteEvent]) { try? write(JSONEncoder().encode(l), logFile) }

    /// Private from the first byte, then moved into place.
    private func write(_ d: Data, _ u: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let new = folder.appending(path: ".\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: new.path, contents: d, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        guard rename(new.path, u.path) == 0 else { try? FileManager.default.removeItem(at: new); throw CocoaError(.fileWriteUnknown) }
    }
}
