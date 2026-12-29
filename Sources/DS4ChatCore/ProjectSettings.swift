import Foundation

/// What the Mac remembers about a project. It never enters the workshop, so
/// the agent cannot change it.
public struct ProjectSettings: Codable, Sendable, Equatable {
    /// Otherwise the app asks only when something crosses the project's borders.
    public var confirmsEverything = false
    /// Only to read what versions before 0.9 saved: the app now keeps the pinned projects in a list.
    public var favoriteSince: Date?
    /// What the user calls it. Without one, its slug is shown.
    public var title: String?
    public var emoji: String?
    public var color: String?
    public var repository: RepositoryLink?
    /// Names and sites only: the values are in the Keychain.
    public var keys: [ProjectKey] = []
    /// The project must lose its access to the package sites before its first
    /// command. True until the guardian has done it.
    public var closesPackages = false
    public init() {}

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        confirmsEverything = try c.decodeIfPresent(Bool.self, forKey: .confirmsEverything) ?? false
        closesPackages = try c.decodeIfPresent(Bool.self, forKey: .closesPackages) ?? false
        favoriteSince = try c.decodeIfPresent(Date.self, forKey: .favoriteSince)
        repository = try c.decodeIfPresent(RepositoryLink.self, forKey: .repository)
        keys = try c.decodeIfPresent([ProjectKey].self, forKey: .keys) ?? []
        title = try c.decodeIfPresent(String.self, forKey: .title)
        color = try c.decodeIfPresent(String.self, forKey: .color)
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji)
    }
}
