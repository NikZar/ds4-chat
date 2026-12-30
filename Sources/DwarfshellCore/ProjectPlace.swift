import Foundation

/// Where the commands of a project run: a workshop in the VM, or a fenced folder
/// of the Mac. What both can do, for the app to ask without knowing which.
public protocol ProjectPlace: CommandRunner {
    /// `trust` adds a site although the public list calls it dangerous.
    func add(_ host: String, trust: Bool, in project: String) async throws -> WebRules
    func block(_ host: String, _ on: Bool, in project: String) async throws -> WebRules
    /// A nil level removes the site.
    func setSite(_ host: String, _ level: Site.Level?, subsites: Bool?, in project: String) async throws -> [Site]
    func accesses(in project: String) async throws -> [WebAccess]
    /// Newest first.
    func snapshots(of project: String) async throws -> [Snapshot]
    func prepare(_ project: String, progress: @escaping @Sendable (String) -> Void) async throws
    /// Everything the app has of a project, for good.
    func delete(_ project: String) async throws
    /// Whether it stops working while the VM restarts.
    func needsVM(_ project: String) -> Bool
}

extension Workshop: ProjectPlace {
    public func needsVM(_: String) -> Bool { true }
}

/// Sends each project to its own place.
public struct Places: ProjectPlace {
    public let workshop: Workshop
    public let light: LightMode
    public init(workshop: Workshop, light: LightMode) { self.workshop = workshop; self.light = light }

    public func isLight(_ project: String) -> Bool { light.folder(of: project) != nil }
    private func of(_ project: String) -> any ProjectPlace { isLight(project) ? light : workshop }

    public func check(_ p: String) async throws { try await of(p).check(p) }
    public func run(_ job: CommandJob, question: SiteQuestion?) async -> CommandResult { await of(job.project).run(job, question: question) }
    public func startSession(_ job: CommandJob, onOutput: @escaping @Sendable (Data) -> Void) async throws -> any SessionProcess { try await of(job.project).startSession(job, onOutput: onOutput) }
    public func receive(_ d: Data, name: String, kind: String, in p: String) async throws -> String { try await of(p).receive(d, name: name, kind: kind, in: p) }
    public func snapshot(_ p: String) async throws -> String { try await of(p).snapshot(p) }
    public func restore(_ id: String, in p: String) async throws -> String { try await of(p).restore(id, in: p) }
    public func changes(since s: String, in p: String) async throws -> FileChanges { try await of(p).changes(since: s, in: p) }
    public func web(in p: String) async throws -> WebRules { try await of(p).web(in: p) }
    public func add(_ host: String, trust: Bool = false, in p: String) async throws -> WebRules { try await of(p).add(host, trust: trust, in: p) }
    public func block(_ host: String, _ on: Bool, in p: String) async throws -> WebRules { try await of(p).block(host, on, in: p) }
    public func setSite(_ host: String, _ level: Site.Level?, subsites: Bool? = nil, in p: String) async throws -> [Site] { try await of(p).setSite(host, level, subsites: subsites, in: p) }
    public func accesses(in p: String) async throws -> [WebAccess] { try await of(p).accesses(in: p) }
    public func snapshots(of p: String) async throws -> [Snapshot] { try await of(p).snapshots(of: p) }
    public func prepare(_ p: String, progress: @escaping @Sendable (String) -> Void) async throws { try await of(p).prepare(p, progress: progress) }
    public func delete(_ p: String) async throws { try await of(p).delete(p) }
    public func needsVM(_ p: String) -> Bool { !isLight(p) }
}
