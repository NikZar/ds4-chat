import Foundation

/// What the Mac remembers about a project. It never enters the workshop, so
/// the agent cannot change it.
public struct ProjectSettings: Codable, Sendable, Equatable {
    /// Otherwise the app asks only when something crosses the project's borders.
    public var confirmsEverything = false
    /// Favourites stay on top of the sidebar, oldest first.
    public var favoriteSince: Date?
    public var emoji: String?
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
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji)
    }
}
