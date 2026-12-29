import Foundation

/// What the Mac remembers about a project. It never enters the workshop, so
/// the agent cannot change it.
public struct ProjectSettings: Codable, Sendable, Equatable {
    /// Otherwise the app asks only when something crosses the project's borders.
    public var confirmsEverything = false
    public init() {}

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        confirmsEverything = try c.decodeIfPresent(Bool.self, forKey: .confirmsEverything) ?? false
    }
}
