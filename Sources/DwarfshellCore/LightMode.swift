import Foundation

/// Runs commands on the Mac itself, each inside a `Fence`, in a folder the user
/// chose. Nothing to download, and a thinner wall than the VM: macOS keeps the
/// command in, not another computer.
public final class LightMode: ProjectPlace, @unchecked Sendable {
    private let lock = NSLock()
    private var folders: [String: String] = [:]
    private var filter: LightFilter?
    /// The ports of the sessions that are on, by project and session.
    private var ports: [String: [String: UInt16]] = [:]
    /// So that a session started again has the same address, if it can.
    private var lastPorts: [String: UInt16] = [:]
    /// Held during the test: a second command waits for its end.
    private let trial = NSLock()
    private var isTried: Bool?
    private var roots: String?
    private let support: URL, caches: URL, timeout: Duration, tag: String
    let sites: LightSites
    private let copies: LightCopies
    private let makeFilter: @Sendable (LightSites) -> LightFilter?
    /// How long one command may wait for answers about sites.
    static let patience = Duration.seconds(900)

    /// `support` is for what must last and `caches` for what programs keep between commands.
    /// The second has no spaces in its path: some old tools stumble on them.
    public convenience init(support: URL, caches: URL, timeout: Duration = .seconds(120)) {
        self.init(support: support, caches: caches, timeout: timeout) { LightFilter($0) }
    }

    init(support: URL, caches: URL, timeout: Duration, filter: @escaping @Sendable (LightSites) -> LightFilter?) {
        self.support = support; self.caches = caches; self.timeout = timeout; makeFilter = filter
        sites = LightSites(folder: support)
        copies = LightCopies(folder: support.appending(path: "copies"))
        // Two copies of the app with different data must not end each other's commands.
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in support.path.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        tag = "dwarfshell.fence." + String(h, radix: 16)
    }

    // MARK: Projects

    public func set(_ folder: String?, for project: String) { lock.withLock { folders[project] = folder } }
    public func folder(of project: String) -> String? { lock.withLock { folders[project] } }
    public func needsVM(_: String) -> Bool { false }

    private func mark(_ project: String) -> String { "\(tag).\(project)" }

    /// The folder, unless it has gone or has become something else.
    private func place(_ project: String) throws -> String {
        guard Workshop.isValidName(project), let f = folder(of: project) else { throw ChatError("Invalid project or VM name") }
        guard let now = RealPath.of(URL(filePath: f)) else { throw ChatError("The folder of the project is not there any more, or macOS does not let Dwarfshell read it: \(f)") }
        guard now == f else { throw ChatError("The folder of the project has become a link to another one: it will not be used") }
        return f
    }

    public func check(_ project: String) async throws {
        _ = try place(project)
        let ok = await Task.detached { [self] in isSafe() }.value
        guard ok else { throw ChatError("The fence of macOS did not pass its test, so light projects cannot run commands") }
    }

    /// Once for each launch of the app.
    private func isSafe() -> Bool { trial.withLock {
        if let isTried { return isTried }
        // What a closed or broken app may have left.
        endEverything()
        try? FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Two tries: a Mac that has just started can be slow.
        let ok = Fence.test(in: caches) || Fence.test(in: caches)
        // Next to the caches of the projects, not inside any of them.
        let file = caches.appending(path: "roots.pem")
        if let r = Tools.roots, (try? r.write(to: file, options: .atomic)) != nil { roots = RealPath.of(file) }
        isTried = ok
        return ok
    } }

    /// At the launch of the app, once the projects are known, so that the first command does not wait.
    public func begin() { Task.detached { [self] in if !lock.withLock({ folders.isEmpty }) { _ = isSafe() } } }

    /// Folders of the project's own programs. Not among the user's files.
    private func home(_ project: String) throws -> String {
        let h = caches.appending(path: project)
        try FileManager.default.createDirectory(at: h.appending(path: "tmp"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let real = RealPath.of(h) else { throw ChatError("The caches of the project cannot be created") }
        return real
    }

    /// Also when the app closes. Never on the main thread.
    public func endEverything() {
        for p in lock.withLock({ Array(folders.keys) }) { Fence.end(mark(p)) }
    }

    // MARK: Commands

    public func run(_ job: CommandJob, question: SiteQuestion?) async -> CommandResult {
        let folder: String, home: String, exit: LightFilter
        do {
            try await check(job.project)
            folder = try place(job.project)
            home = try self.home(job.project)
            exit = try door()
        } catch { return CommandResult(outcome: .notRun, output: error.localizedDescription) }
        guard !Task.isCancelled else { return CommandResult(outcome: .stopped, output: "") }
        let session = exit.begin(job.project, run: job.id, question: question)
        let fence = Fence(folder: folder, home: home, port: exit.port, roots: trial.withLock { roots }, projectMark: mark(job.project), runMark: "\(tag).run.\(job.id)", reaches: open(job.project))
        let p = await Task.detached { fence.start(job.command, proxy: session.proxy(exit.port), limit: job.limit) }.value
        let clock = ContinuousClock()
        var spent = Duration.zero, waited = Duration.zero, before = clock.now
        var reason: CommandRecord.Outcome?
        while !p.ended, reason == nil {
            if Task.isCancelled { reason = .stopped }
            else if spent > timeout || waited > Self.patience { reason = .timedOut }
            else { try? await Task.sleep(for: .milliseconds(30)) }
            let now = clock.now
            if session.isAsking { waited += now - before } else { spent += now - before }
            before = now
        }
        // Detached, because a cancelled task cannot wait. A command that has finished
        // leaves nothing behind either.
        return await Task.detached { [reason] in
            exit.end(session)
            let isOver = Fence.end(fence.runMark)
            let r = await p.finish(within: .seconds(2))
            let refused = session.blocked.map { "Blocked by Dwarfshell: \($0.host) (\($0.why)). Only the user can allow a site, in the app. Do not look for a way around it.\n" }.joined()
            let text = r.output + (refused.isEmpty || r.output.isEmpty || r.output.hasSuffix("\n") ? "" : "\n") + refused
            return CommandResult(outcome: reason ?? .finished, exitCode: reason == nil ? r.status : nil, output: text, stopConfirmed: isOver && p.ended)
        }.value
    }

    public func receive(_ data: Data, name: String, kind: String, in project: String) async throws -> String {
        try await check(project)
        let folder = try place(project), home = try home(project), exit = try door()
        let fence = Fence(folder: folder, home: home, port: exit.port, roots: trial.withLock { roots }, projectMark: mark(project), runMark: "\(tag).run.\(UUID().uuidString.lowercased())")
        // Detached, because a cancelled task cannot wait.
        let r = await Task.detached {
            let r = await fence.feed(Workshop.receiving, [name, kind], data).finish(within: .seconds(30))
            Fence.end(fence.runMark)
            return r
        }.value
        return try Workshop.received(name, kind, status: r.status, r.output)
    }

    private func open(_ project: String) -> [UInt16] { lock.withLock { (ports[project] ?? [:]).values.sorted() } }

    public func startSession(_ job: CommandJob, onOutput: @escaping @Sendable (Data) -> Void) async throws -> any SessionProcess {
        try await check(job.project)
        let folder = try place(job.project), home = try home(job.project), exit = try door(), project = job.project
        let key = project + " " + job.command
        guard let port = PortGuard.take(preferring: lock.withLock { lastPorts[key] }) else { throw ChatError("There is no free port for the program") }
        try Task.checkCancellation()
        let session = exit.begin(project, run: job.id, question: nil)
        let fence = Fence(folder: folder, home: home, port: exit.port, roots: trial.withLock { roots }, projectMark: mark(project), runMark: "\(tag).run.\(job.id)", listens: port.port, reaches: open(project))
        lock.withLock { ports[project, default: [:]][job.id] = port.port; lastPorts[key] = port.port }
        let p = await Task.detached { fence.startSession(job.command, proxy: session.proxy(exit.port), onOutput: onOutput) }.value
        return LightSession(p, port) { [weak self] in
            exit.end(session)
            let ok = Fence.end(fence.runMark)
            p.closeInput()
            for _ in 0..<100 where !p.ended { usleep(20_000) }
            if let self { self.lock.withLock { self.ports[project]?[job.id] = nil } }
            port.close()
            return ok && p.ended
        }
    }

    private final class LightSession: SessionProcess {
        private let p: Subprocess, held: PortGuard, end: @Sendable () -> Bool
        init(_ p: Subprocess, _ held: PortGuard, _ end: @escaping @Sendable () -> Bool) { self.p = p; self.held = held; self.end = end }
        var ended: Bool { p.ended }
        var exitCode: Int? { p.exitCode }
        var port: UInt16? { held.port }
        func stop() async -> Bool { await Task.detached { [end] in end() }.value }
        func tend() -> Bool { held.keep() }
    }

    /// The filter starts with the first command that needs it.
    private func door() throws -> LightFilter {
        try lock.withLock {
            if let filter { return filter }
            guard let f = makeFilter(sites) else { throw ChatError("The site control does not answer") }
            filter = f
            return f
        }
    }

    // MARK: Versions

    /// Nothing may write while the files are copied.
    private func still(_ project: String) async throws -> String {
        let f = try place(project), m = mark(project)
        guard await Task.detached(operation: { Fence.end(m) }).value else { throw ChatError("A program of the project does not stop") }
        return f
    }

    /// What is on only waits: a copy is made before every request, and sessions outlive those.
    public func snapshot(_ project: String) async throws -> String {
        let f = try place(project), m = mark(project), copies = copies
        return try await Task.detached { try await Fence.paused(m) { try await copies.create(project, f) } }.value
    }
    public func restore(_ id: String, in project: String) async throws -> String { try await copies.restore(project, still(project), id) }
    public func changes(since id: String, in project: String) async throws -> FileChanges { try await copies.changes(project, place(project), since: id) }
    public func snapshots(of project: String) async throws -> [Snapshot] { await copies.snapshots(project) }

    // MARK: Sites

    public func web(in project: String) async throws -> WebRules { sites.rules(project) }
    public func add(_ host: String, trust _: Bool, in project: String) async throws -> WebRules {
        if sites.isBlocked(host) { var r = sites.rules(project); r.refused = .user; return r }
        try sites.set(host, true, project)
        return sites.rules(project)
    }
    public func block(_ host: String, _ on: Bool, in project: String) async throws -> WebRules { try sites.block(host, on); return sites.rules(project) }
    public func setSite(_ host: String, _ level: Site.Level?, subsites _: Bool?, in project: String) async throws -> [Site] {
        try sites.set(host, level != nil, project)
        return sites.rules(project).sites
    }
    public func accesses(in project: String) async throws -> [WebAccess] { sites.accesses(project) }

    // MARK: Beginning and end

    public func prepare(_ project: String, progress _: @escaping @Sendable (String) -> Void) async throws { try await check(project) }

    /// The user's folder stays as it is: only what the app keeps about it goes.
    public func delete(_ project: String) async throws {
        guard Workshop.isValidName(project) else { throw ChatError("Invalid project or VM name") }
        let m = mark(project)
        guard await Task.detached(operation: { Fence.end(m) }).value else { throw ChatError("A program of the project does not stop") }
        try await copies.forget(project)
        try sites.forget(project)
        let h = caches.appending(path: project).path
        LightCopies.remove(h)
        guard !LightCopies.exists(h) else { throw ChatError("The caches of the project cannot be deleted") }
    }
}
