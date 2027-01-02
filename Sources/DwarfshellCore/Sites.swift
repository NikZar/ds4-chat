import DS4Link
import Foundation

/// How far a project reaches into the web. The guardian keeps it.
public enum WebMode: String, Sendable, CaseIterable {
    /// The sites on the list. For the others the app asks.
    case chosen
    /// Every public site, only to read.
    case read
    /// Every public site, to send too.
    case open
}

public struct WebRules: Sendable, Equatable {
    public var mode: WebMode
    public var sites: [Site]
    /// Blocked by the user, for every project.
    public var blocked: [String] = []
    /// How many names the public list of dangerous sites has, and its age.
    public var dangerous = 0
    public var updated: Date?
    /// Why a site was not added.
    public var refused: Refusal?
    public enum Refusal: String, Sendable { case user = "blocked by the user", list = "on the list of dangerous sites" }
    public init(mode: WebMode = .chosen, sites: [Site] = []) { self.mode = mode; self.sites = sites }
}

/// What a project may do on one site. The guardian in the VM enforces it.
public struct Site: Identifiable, Sendable, Equatable {
    public enum Level: String, Sendable, CaseIterable { case read, send }
    public var host: String
    public var level: Level
    /// Whether its subsites can be read too. Nil where that makes no sense:
    /// package sites, and services where anybody can open a subsite.
    public var subsites: Bool?
    public var id: String { host }
    public init(host: String, level: Level, subsites: Bool? = nil) { self.host = host; self.level = level; self.subsites = subsites }

    /// What the guardian lets every new project read: DEFAULT in guardian.py.
    static let packages = ["ports.ubuntu.com", "archive.ubuntu.com", "security.ubuntu.com",
                           "pypi.org", "files.pythonhosted.org", "registry.npmjs.org"]

    /// The host in what the user typed or pasted, or nil if it cannot be a public site.
    public static func host(from s: String) -> String? { SiteName.from(s) }
}

/// A running command wants something that its project may not do yet.
public struct SiteRequest: Identifiable, Sendable, Equatable {
    /// `page` lasts until the agent's browser goes off, and is only for what opens in it.
    public enum Answer: String, Sendable { case no, once, page, always, block }
    public var project: String
    public var host: String
    public var level: Site.Level
    public var method: String
    public var path: String
    /// The full name of the site when a page of the agent's browser asks. Then
    /// `host` is all that a yes covers, which to read is the whole site.
    public var page: String?
    public var id: String { "\(project) \(level.rawValue) \(host)" }
    public init(project: String, host: String, level: Site.Level, method: String, path: String, page: String? = nil) {
        self.project = project; self.host = host; self.level = level; self.method = method; self.path = path; self.page = page
    }
}

/// Nil when the question went away without an answer.
public typealias SiteQuestion = @Sendable (SiteRequest) async -> SiteRequest.Answer?

extension Workshop {
    private static let control = ["sudo", "python3", "/usr/local/lib/ds4-proxy/control.py"]

    public func web(in project: String) async throws -> WebRules { try await guardian(project, .list) }
    public func sites(in project: String) async throws -> [Site] { try await web(in: project).sites }

    public func block(_ host: String, _ on: Bool, in project: String) async throws -> WebRules {
        try await guardian(project, .block(host: host, on: on))
    }

    /// `trust` adds a site although the public list calls it dangerous.
    public func add(_ host: String, trust: Bool = false, in project: String) async throws -> WebRules {
        try await guardian(project, .set(host: host, level: .read, trust: trust))
    }

    public func setWeb(_ mode: WebMode, in project: String) async throws -> WebMode {
        let now = try await guardian(project, .web(mode)).mode
        guard now == mode else { throw Problem("The site control does not answer") }
        return now
    }

    /// A nil level removes the site. Without a word about the subsites, they stay as they are.
    public func setSite(_ host: String, _ level: Site.Level?, subsites: Bool? = nil, in project: String) async throws -> [Site] {
        try await guardian(project, .set(host: host, level: level, subsites: subsites)).sites
    }

    /// From now on the project asks for the package sites too.
    public func closePackages(in project: String) async throws {
        var left: [Site] = []
        for h in Site.packages { left = try await setSite(h, nil, in: project) }
        guard !left.contains(where: { Site.packages.contains($0.host) }) else { throw Problem("The package sites cannot be removed") }
    }

    /// The browser has gone off: the pages the user opened in it close.
    func closePages(of project: String) async { _ = try? await tell(project, .closed) }

    @discardableResult
    func answer(_ r: SiteRequest, _ a: SiteRequest.Answer) async throws -> [Site] {
        try await guardian(r.project, .answer(r, a)).sites
    }

    private func guardian(_ project: String, _ request: GuardianRequest) async throws -> WebRules {
        guard let r = GuardianReply(try await tell(project, request)) else { throw Problem("The site control does not answer") }
        return r.rules
    }

    func tell(_ project: String, _ request: GuardianRequest, limit: Int = 100_000) async throws -> String {
        let r = await Subprocess(limactl, inVM + Self.control, input: try request.line(for: project), limit: limit).finish(within: .seconds(20))
        guard r.status == 0 else { throw Problem("The site control does not answer") }
        return r.output
    }

    /// Hears what the guardian asks while one command runs. Closing it ends
    /// every "once" and refuses what is still waiting.
    final class Listener: @unchecked Sendable {
        private let lock = NSLock()
        private let workshop: Workshop, project: String, question: SiteQuestion
        private var process: Subprocess?
        private var tasks: [String: Task<Void, Never>] = [:]
        private var isReady = false, isClosed = false

        init(_ w: Workshop, _ job: CommandJob, _ question: @escaping SiteQuestion) throws {
            workshop = w; project = job.project; self.question = question
            let keys = job.keys.map { GuardianRequest.Key(host: $0.key.host, placeholder: job.placeholder($0.key), value: $0.value, header: $0.key.header) }
            let input = try GuardianRequest.listen(command: job.id, browser: job.browserIsOn, keys: keys).line(for: job.project)
            let p = Subprocess(w.limactl, w.inVM + Workshop.control, input: input, keepsInputOpen: true) { [weak self] in self?.receive($0) }
            lock.withLock { process = p }
        }

        /// The clock of the command stands still while the user decides.
        var isAsking: Bool { lock.withLock { !tasks.isEmpty } }

        func ready() async -> Bool {
            for _ in 0..<400 {
                let (ok, p) = lock.withLock { (isReady, process) }
                if ok { return true }
                if p?.ended == true { return false }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return false
        }

        func close() {
            let (all, p) = lock.withLock { isClosed = true; defer { tasks = [:] }; return (Array(tasks.values), process) }
            all.forEach { $0.cancel() }
            p?.closeInput()
        }

        private func receive(_ line: String) {
            guard let e = GuardianEvent(line) else { return }
            if e.isReady { lock.withLock { isReady = true }; return }
            guard let host = e.host, Site.host(from: host) == host, let level = e.level else { return }
            let r = SiteRequest(project: project, host: host, level: level, method: e.method, path: e.path,
                                page: e.page.flatMap { Site.host(from: $0) == $0 ? $0 : nil })
            lock.withLock {
                if e.isExpired { tasks.removeValue(forKey: r.id)?.cancel(); return }
                guard !isClosed, tasks[r.id] == nil else { return }
                tasks[r.id] = Task { [workshop, question] in
                    if let a = await question(r), !Task.isCancelled { _ = try? await workshop.answer(r, a) }
                    _ = self.lock.withLock { self.tasks.removeValue(forKey: r.id) }
                }
            }
        }
    }
}
