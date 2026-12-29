import Foundation

/// What the Mac leaves in the user's private iCloud, so that Apple can tell an
/// iPhone whose app is closed. Nothing of the chat is in it: only which of the
/// two it is, and the random number the chat already has. It grants nothing:
/// an answer always goes through the direct connection.
public enum Notice: String, CaseIterable, Sendable {
    /// Also the names of the record types in CloudKit.
    case question = "Question", end = "End"

    public static func record(chat: UUID) -> String { "\(chat.uuidString)_\(UUID().uuidString)" }
    public static func chat(record: String) -> UUID? { record.split(separator: "_").first.flatMap { UUID(uuidString: String($0)) } }

    /// The phone hears by itself while it is connected.
    public static func isNeeded(paired: Set<UUID>, connected: Set<UUID>) -> Bool { !paired.subtracting(connected).isEmpty }
}
