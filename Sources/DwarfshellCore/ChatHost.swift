import Foundation

/// What the engine asks about a project, each time it needs it: whoever keeps the
/// projects answers, and the engine remembers nothing of it. So what the user changes
/// while a chat is open counts from the next command.
@MainActor public protocol ChatHost: AnyObject {
    /// Whether every command of a project needs a yes, or only what crosses its borders.
    func confirmsEverything(in project: String) -> Bool
    /// The folder of a light project, whose commands run on the Mac. Nil for the others.
    func lightFolder(of project: String) -> String?
    /// The keys the user gave to a project. Asked before every command: when it
    /// throws, the command does not run.
    func keys(of project: String) async throws -> [KeyGrant]
    /// Whether a project surely has no browser for the agent, and how to add it after a yes.
    func lacksBrowser(in project: String) async -> Bool
    func addBrowser(to project: String) async throws
    /// The services of a project, and what the user or the services have changed in one of them.
    func doors(of project: String) -> [Door]
    func changeDoor(_ door: Door.ID, of project: String, _ change: (inout Door) -> Void)
}

/// A host made of answers given one by one, for the checks and the tests, which have
/// no projects of their own. It starts as an engine without a host: every command
/// asks, no project is light, there are no keys and no services, and the browser is there.
@MainActor public final class ScriptedHost: ChatHost {
    public var confirmsEverything: @MainActor (String) -> Bool = { _ in true }
    public var lightFolder: @MainActor (String) -> String? = { _ in nil }
    public var keys: @Sendable (String) async throws -> [KeyGrant] = { _ in [] }
    public var lacksBrowser: @MainActor (String) async -> Bool = { _ in false }
    public var addBrowser: @MainActor (String) async throws -> Void = { _ in }
    public var doors: @MainActor (String) -> [Door] = { _ in [] }
    public var changeDoor: @MainActor (_ project: String, _ door: Door.ID, _ change: (inout Door) -> Void) -> Void = { _, _, _ in }
    public init() {}

    public func confirmsEverything(in project: String) -> Bool { confirmsEverything(project) }
    public func lightFolder(of project: String) -> String? { lightFolder(project) }
    public func keys(of project: String) async throws -> [KeyGrant] { try await keys(project) }
    public func lacksBrowser(in project: String) async -> Bool { await lacksBrowser(project) }
    public func addBrowser(to project: String) async throws { try await addBrowser(project) }
    public func doors(of project: String) -> [Door] { doors(project) }
    public func changeDoor(_ door: Door.ID, of project: String, _ change: (inout Door) -> Void) { changeDoor(project, door, change) }
}
