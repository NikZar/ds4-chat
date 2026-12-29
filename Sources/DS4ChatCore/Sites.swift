import Foundation

/// What a project may do on one site. The guardian in the VM enforces it.
public struct Site: Identifiable, Sendable, Equatable {
    public enum Level: String, Sendable, CaseIterable { case read = "leggi", send = "invia" }
    public var host: String
    public var level: Level
    public var id: String { host }
    public init(host: String, level: Level) { self.host = host; self.level = level }

    /// What the guardian lets every new project read: DEFAULT in guardiano.py.
    static let packages = ["ports.ubuntu.com", "archive.ubuntu.com", "security.ubuntu.com",
                           "pypi.org", "files.pythonhosted.org", "registry.npmjs.org"]

    /// The host in what the user typed or pasted, or nil if it cannot be a public site.
    public static func host(from s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let h = URL(string: t.contains("://") ? t : "https://" + t)?.host()?.lowercased(),
              h.count <= 253, h.wholeMatch(of: #/([a-z0-9_]([a-z0-9_\-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9\-]*[a-z0-9]/#) != nil else { return nil }
        return h
    }
}

/// A running command wants something that its project may not do yet.
public struct SiteRequest: Identifiable, Sendable, Equatable {
    public enum Answer: String, Sendable { case no, once = "ora", always = "sempre" }
    public var project: String
    public var host: String
    public var level: Site.Level
    public var method: String
    public var path: String
    public var id: String { "\(project) \(level.rawValue) \(host)" }
}

/// Nil when the question went away without an answer.
public typealias SiteQuestion = @Sendable (SiteRequest) async -> SiteRequest.Answer?

extension Workshop {
    private static let control = ["sudo", "python3", "/usr/local/lib/ds4-proxy/controllo.py"]

    public func sites(in project: String) async throws -> [Site] { try await guardian(project, ["op": "elenco"]) }

    /// A nil level removes the site.
    public func setSite(_ host: String, _ level: Site.Level?, in project: String) async throws -> [Site] {
        try await guardian(project, ["op": "imposta", "host": host, "level": level?.rawValue as Any? ?? NSNull()])
    }

    /// From now on the project asks for the package sites too.
    public func closePackages(in project: String) async throws {
        var left: [Site] = []
        for h in Site.packages { left = try await setSite(h, nil, in: project) }
        guard !left.contains(where: { Site.packages.contains($0.host) }) else { throw ChatError("Non riesco a togliere i siti dei pacchetti") }
    }

    @discardableResult
    func answer(_ r: SiteRequest, _ a: SiteRequest.Answer) async throws -> [Site] {
        try await guardian(r.project, ["op": "rispondi", "host": r.host, "level": r.level.rawValue, "choice": a.rawValue])
    }

    private func guardian(_ project: String, _ request: [String: Any]) async throws -> [Site] {
        guard let o = Self.object(try await tell(project, request)), let all = o["siti"] as? [String: String] else {
            throw ChatError("Il controllo dei siti non risponde")
        }
        return all.compactMap { h, l in Site.Level(rawValue: l).map { Site(host: h, level: $0) } }.sorted { $0.host < $1.host }
    }

    func tell(_ project: String, _ request: [String: Any], limit: Int = 100_000) async throws -> String {
        let r = await Subprocess(limactl, inVM + Self.control, input: try Self.line(project, request), limit: limit).finish(within: .seconds(20))
        guard r.status == 0 else { throw ChatError("Il controllo dei siti non risponde") }
        return r.output
    }

    private static func line(_ project: String, _ request: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: request.merging(["project": project]) { a, _ in a }) + Data("\n".utf8)
    }

    private static func object(_ s: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]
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
            let input = try Workshop.line(job.project, [
                "op": "ascolta", "comando": job.id,
                "chiavi": job.keys.map { ["host": $0.key.host, "segnaposto": job.placeholder($0.key), "valore": $0.value] },
            ])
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
            guard let o = Workshop.object(line) else { return }
            if o["pronto"] != nil { lock.withLock { isReady = true }; return }
            guard let host = (o["host"] ?? o["expired"]) as? String, Site.host(from: host) == host,
                  let level = (o["level"] as? String).flatMap(Site.Level.init) else { return }
            let r = SiteRequest(project: project, host: host, level: level, method: o["method"] as? String ?? "", path: o["path"] as? String ?? "")
            lock.withLock {
                if o["expired"] != nil { tasks.removeValue(forKey: r.id)?.cancel(); return }
                guard !isClosed, tasks[r.id] == nil else { return }
                tasks[r.id] = Task { [workshop, question] in
                    if let a = await question(r), !Task.isCancelled { _ = try? await workshop.answer(r, a) }
                    _ = self.lock.withLock { self.tasks.removeValue(forKey: r.id) }
                }
            }
        }
    }
}
