import Foundation
import Observation

/// A program that stays on, in the place where the project runs.
public protocol SessionProcess: AnyObject, Sendable {
    var ended: Bool { get }
    /// Nil until it has ended by itself.
    var exitCode: Int? { get }
    /// Where it can listen, on this Mac only. Nil in a workshop, which has ports of its own.
    var port: UInt16? { get }
    /// Ends it with everything it started. False when nothing confirms it.
    func stop() async -> Bool
    /// Called about once a second while it is on. False when it must not stay on.
    func tend() -> Bool
}

extension SessionProcess {
    public var port: UInt16? { nil }
    public func tend() -> Bool { true }
}

/// What a session has written: the latest part, and how much of it the model has read.
final class SessionLog: @unchecked Sendable {
    static let kept = 200_000
    private let lock = NSLock()
    private var data = Data(), total = 0, readTo = 0, last = Date()

    var isNew: Bool { lock.withLock { total > readTo } }
    var bytes: Int { lock.withLock { total } }
    var lastActivity: Date { lock.withLock { last } }
    func touch() { lock.withLock { last = Date() } }

    func append(_ d: Data) {
        guard !d.isEmpty else { return }
        lock.withLock {
            data.append(d); total += d.count; last = Date()
            // Not at every line: moving the rest costs.
            if data.count > Self.kept * 2 { data = Data(data.suffix(Self.kept)) }
        }
    }

    /// What came since the last time. Of a long one, the end: that is where a server says how it is.
    func readNew(limit: Int) -> String {
        lock.withLock {
            let new = total - readTo, shown = data.suffix(min(new, limit))
            readTo = total; last = Date()
            return (new > shown.count ? "[... \(new - shown.count) earlier bytes omitted ...]\n" : "") + Self.plain(shown)
        }
    }

    func latest(_ limit: Int) -> String { lock.withLock { Self.plain(data.suffix(limit)) } }

    /// Without the codes that colour a terminal or move its cursor.
    static func plain(_ d: Data) -> String {
        String(decoding: d, as: UTF8.self)
            .replacing(#/\u{1B}(\[[0-?]*[ -\/]*[@-~]|\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\)|[@-Z\\-_])/#, with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
    }
}

/// The programs that stay on between one request and the next. They belong to a
/// project, not to a chat, and none outlives the app.
@MainActor @Observable
public final class Sessions {
    public struct Session: Identifiable, Sendable, Equatable {
        public enum End: Sendable, Equatable { case finished(Int), byUser, byAgent, idle, byApp }
        public let id: String
        public let project: String, name: String, command: String
        public let startedAt: Date
        public let port: UInt16?
        /// Nil while it is on.
        public internal(set) var end: End?
        public var isOn: Bool { end == nil }
    }

    /// Told to the model, which can do something about it.
    struct Refusal: Error { let text: String }

    public static let mostPerProject = 3, most = 8
    /// Without output and without being used.
    public static let patience: TimeInterval = 2 * 3600

    /// Oldest first. The ended ones stay until another takes their name, a few for each project.
    public private(set) var all: [Session] = []
    @ObservationIgnored private var processes: [String: any SessionProcess] = [:]
    @ObservationIgnored private var logs: [String: SessionLog] = [:]
    @ObservationIgnored private var stopping: [String: Task<Bool, Never>] = [:]
    @ObservationIgnored private var starting: [String: Int] = [:]
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private let runner: (any CommandRunner)?
    @ObservationIgnored var now: () -> Date = { Date() }

    init(_ runner: (any CommandRunner)?) { self.runner = runner }

    public func on(_ project: String) -> [Session] { all.filter { $0.project == project && $0.isOn } }
    public func of(_ project: String) -> [Session] { all.filter { $0.project == project } }
    private func find(_ name: String, _ project: String) -> Session? { all.last { $0.project == project && $0.name == name } }

    /// The latest output, for the window: plain text, never obeyed.
    public func output(_ id: String) -> String { logs[id]?.latest(60_000) ?? "" }
    /// Grows with the output.
    public func written(_ id: String) -> Int { logs[id]?.bytes ?? 0 }

    // MARK: For the agent

    /// Whether it could start now, so that the user is not asked in vain.
    func check(_ name: String, _ project: String) throws {
        if find(name, project)?.isOn == true { throw Refusal(text: "a session called \"\(name)\" is already on. Read it, or stop it first to start it again") }
        guard on(project).count + (starting[project] ?? 0) < Self.mostPerProject else {
            throw Refusal(text: "this project already has \(Self.mostPerProject) sessions on: \(on(project).map(\.name).joined(separator: ", ")). Stop one first")
        }
        guard processes.count + starting.values.reduce(0, +) < Self.most else { throw Refusal(text: "too many sessions are on in the app. The user can stop some in the other projects") }
    }

    /// Starts a program and waits a moment, so that one that fails at once is seen at once.
    func start(_ name: String, _ job: CommandJob) async throws -> (text: String, exit: Int?) {
        let project = job.project
        guard let runner else { throw Refusal(text: "this chat has no workshop") }
        try check(name, project)
        starting[project, default: 0] += 1
        defer { starting[project]! -= 1 }
        let log = SessionLog(), p = try await runner.startSession(job) { log.append($0) }
        all.removeAll { $0.project == project && $0.name == name }
        let old = all.filter { $0.project == project && !$0.isOn }
        for s in old.dropLast(4) { forget(s.id) }
        all.append(Session(id: job.id, project: project, name: name, command: job.command, startedAt: Date(), port: p.port))
        processes[job.id] = p; logs[job.id] = log
        for l in logs.keys where !all.contains(where: { $0.id == l }) { logs[l] = nil }
        look()
        // Until it is quiet for a moment, or ten seconds.
        let clock = ContinuousClock(), begin = clock.now
        var seen = 0, since = begin
        while !p.ended, !Task.isCancelled, clock.now - begin < .seconds(10) {
            try? await Task.sleep(for: .milliseconds(100))
            if log.bytes != seen { seen = log.bytes; since = clock.now }
            if clock.now - since > .milliseconds(seen > 0 ? 1500 : 4000) { break }
        }
        if Task.isCancelled { _ = await stop(job.id, .byUser); throw CancellationError() }
        await settle(job.id)
        return report(job.id, limit: job.limit)
    }

    /// Waits a little when there is nothing new.
    func read(_ name: String, in project: String, limit: Int) async throws -> (text: String, exit: Int?) {
        guard let s = find(name, project), let log = logs[s.id] else { throw Refusal(text: missing(name, project)) }
        for _ in 0..<50 where !log.isNew && s.isOn && processes[s.id]?.ended == false && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        await settle(s.id)
        return report(s.id, limit: limit)
    }

    func stop(_ name: String, in project: String, limit: Int) async throws -> (text: String, exit: Int?, confirmed: Bool) {
        guard let s = find(name, project) else { throw Refusal(text: missing(name, project)) }
        let ok = s.isOn ? await stop(s.id, .byAgent) : true, r = report(s.id, limit: limit)
        return (r.text, r.exit, ok)
    }

    private func missing(_ name: String, _ project: String) -> String {
        let l = on(project).map { "\"\($0.name)\"" }
        return "there is no session called \"\(name)\". " + (l.isEmpty ? "None is on." : "On now: \(l.joined(separator: ", ")).")
    }

    private func report(_ id: String, limit: Int) -> (text: String, exit: Int?) {
        guard let s = all.first(where: { $0.id == id }) else { return ("The session has ended.", nil) }
        let new = logs[id]?.readNew(limit: max(limit, 300)) ?? ""
        var code: Int?
        if case .finished(let c) = s.end { code = c }
        return ("The session \"\(s.name)\" \(s.state).\nnew output:\n" + (new.isEmpty ? "(none)" : new), code)
    }

    // MARK: Ending

    @discardableResult
    public func stop(_ id: String, _ why: Session.End = .byUser) async -> Bool {
        if let t = stopping[id] { return await t.value }
        guard let p = processes[id] else { return true }
        // Detached, because a cancelled task cannot wait.
        let t = Task.detached { await p.stop() }
        stopping[id] = t
        let ok = await t.value
        stopping[id] = nil
        // Not confirmed: it stays on the list, where the user can try again.
        if ok { finish(id, why) }
        return ok
    }

    /// Before anything that a program on would spoil. True when all have ended.
    @discardableResult
    public func stopAll(in projects: ((String) -> Bool)? = nil, _ why: Session.End = .byApp) async -> Bool {
        let ids = all.filter { $0.isOn && projects?($0.project) != false }.map(\.id)
        let tasks = ids.map { id in Task { await self.stop(id, why) } }
        var ok = true
        for t in tasks { ok = await t.value && ok }
        return ok
    }

    /// Those that have ended, of a project that goes.
    public func forget(project: String) { for s in all where s.project == project && !s.isOn { forget(s.id) } }
    private func forget(_ id: String) { all.removeAll { $0.id == id }; logs[id] = nil }

    private func finish(_ id: String, _ why: Session.End) {
        processes[id] = nil
        if let i = all.firstIndex(where: { $0.id == id }), all[i].end == nil { all[i].end = why }
    }

    /// Notes the end of a program that has ended by itself.
    private func settle(_ id: String) async {
        guard let p = processes[id], p.ended, stopping[id] == nil else { return }
        let code = p.exitCode ?? -1
        // What it left behind goes too.
        _ = await Task.detached { await p.stop() }.value
        finish(id, .finished(code))
    }

    /// The project is being used: its sessions are not idle.
    func use(_ project: String) { for s in on(project) { logs[s.id]?.touch() } }

    private func look() {
        guard watch == nil else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, await self.round() else { return }
            }
        }
    }

    /// False when there is nothing left to look after.
    func round() async -> Bool {
        for (id, p) in processes {
            if p.ended { await settle(id) }
            else if let l = logs[id], now().timeIntervalSince(l.lastActivity) > Self.patience { await stop(id, .idle) }
            else if !p.tend() { await stop(id, .byApp) }
        }
        if processes.isEmpty { watch = nil; return false }
        return true
    }

    // MARK: Telling the model

    private static let noteStart = "[Sessions of this project now:"

    func note(_ project: String) -> String {
        let l = on(project).map { s in
            let c = s.command.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return "\"\(s.name)\" (\(c.count > 120 ? c.prefix(119) + "…" : c))" + (s.port.map { ", on http://127.0.0.1:\($0)" } ?? "")
        }
        return Self.noteStart + " " + (l.isEmpty ? "none is on" : l.joined(separator: "; ")) + ".]"
    }

    /// Nil when the model knows already. They may end between two messages.
    func news(_ project: String, for messages: some BidirectionalCollection<Message>) -> String? {
        let now = note(project)
        for m in messages.reversed() {
            if let old = m.note?.components(separatedBy: "\n\n").last(where: { $0.hasPrefix(Self.noteStart) }) { return old == now ? nil : now }
            if m.record?.session != nil { return now }
        }
        return on(project).isEmpty ? nil : now
    }
}

extension Sessions.Session {
    /// In English, for the model.
    var state: String {
        switch end {
        case nil: "is on" + (port.map { ". Its port is \($0), only on this Mac: http://127.0.0.1:\($0)" } ?? "")
        case .finished(let c): "has ended by itself, with exit code \(c)"
        case .byUser: "was stopped by the user"
        case .byAgent: "has been stopped"
        case .idle: "was stopped by the app, after a long time without activity"
        case .byApp: "was stopped by the app"
        }
    }
}

/// How a session gets its command and learns that the app has gone. The command
/// comes first, up to a zero; then the input stays open as long as the app wants
/// the program on. When it closes, also because the app has crashed, all ends.
enum SessionShell {
    static func script(_ bash: String) -> String {
        "exec 3<&0; IFS= read -r -d '' c <&3 || exit 1; (cat <&3; kill -KILL 0) >/dev/null 2>&1 & exec 3<&-; \(bash) -c \"$c\" </dev/null 2>&1 & wait $!"
    }
    static func input(_ command: String) -> Data { Data(command.utf8) + [0] }
}

// MARK: In a workshop

extension Workshop {
    /// Its unit has the name of the commands' ones, so what stops those stops it too.
    public func startSession(_ job: CommandJob, onOutput: @escaping @Sendable (Data) -> Void) async throws -> any SessionProcess {
        let dir = try await folder(of: job.project), unit = "ds4-" + job.id
        if AgentBrowser.isIt(job.command) { try await refreshBrowser(dir) }
        try Task.checkCancellation()
        let p = Subprocess(limactl, inVM + Self.inside(dir) + [
            "systemd-run", "--quiet", "--pipe", "--wait", "--collect", "--unit=\(unit)", "--uid=workshop", "--gid=workshop", "--working-directory=/project",
            // Only matters if nothing else ends it.
            "-p", "RuntimeMaxSec=86400", "-p", "TimeoutStopSec=2", "bash", "-c", SessionShell.script("bash -l"),
        ], input: SessionShell.input(job.command), limit: 300, keepsInputOpen: true, isLong: true, onData: onOutput)
        let isBrowser = AgentBrowser.isIt(job.command)
        return WorkshopSession(p) { await self.stop(unit, dir, p) } after: { if isBrowser { await closePages(of: job.project) } }
    }

    private final class WorkshopSession: SessionProcess {
        private let p: Subprocess, end: @Sendable () async -> Bool, after: @Sendable () async -> Void
        init(_ p: Subprocess, _ end: @escaping @Sendable () async -> Bool, after: @escaping @Sendable () async -> Void) { self.p = p; self.end = end; self.after = after }
        var ended: Bool { p.ended }
        var exitCode: Int? { p.exitCode }
        func stop() async -> Bool {
            let ok = p.ended ? true : await end()
            p.closeInput()
            if ok { await after() }
            return ok
        }
    }
}

// MARK: On the Mac

/// A port for one session. The app takes it first on every address but those of
/// this Mac alone. macOS cannot tell a fenced program "only from this Mac", and
/// many servers open to the whole network by themselves: here they cannot.
final class PortGuard: @unchecked Sendable {
    let port: UInt16
    private let lock = NSLock()
    private var held: [String: Int32] = [:]
    private var misses = 0

    private init(port: UInt16, held: [String: Int32]) { self.port = port; self.held = held }

    static func take(preferring p: UInt16? = nil) -> PortGuard? {
        // Below the ports macOS gives out by itself.
        for candidate in [p].compactMap(\.self) + (0..<60).map({ _ in UInt16.random(in: 20_000...48_000) }) {
            guard isFree(candidate), let a = hold("0.0.0.0", candidate) else { continue }
            guard let b = hold("::", candidate) else { Darwin.close(a); continue }
            let g = PortGuard(port: candidate, held: ["0.0.0.0": a, "::": b])
            if g.refresh() { return g }
        }
        return nil
    }
    deinit { close() }

    /// The Mac may join another network. False when an address could not be taken.
    @discardableResult
    func refresh() -> Bool {
        let now = Self.addresses()
        return lock.withLock {
            guard !held.isEmpty else { return false }
            var ok = true
            for a in now where held[a] == nil { if let fd = Self.hold(a, port) { held[a] = fd } else { ok = false } }
            for (a, fd) in held where a != "0.0.0.0" && a != "::" && !now.contains(a) { Darwin.close(fd); held[a] = nil }
            return ok
        }
    }

    /// A new address may need a moment before it can be taken. After five seconds, it cannot.
    func keep() -> Bool { misses = refresh() ? 0 : misses + 1; return misses < 5 }

    func close() { lock.withLock { for fd in held.values { Darwin.close(fd) }; held = [:] } }

    /// Every address of this Mac that others may reach.
    static func addresses() -> Set<String> {
        var first: UnsafeMutablePointer<ifaddrs>?, all: Set<String> = []
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        for i in sequence(first: first, next: { $0?.pointee.ifa_next }) {
            guard let a = i?.pointee.ifa_addr, [AF_INET, AF_INET6].contains(Int32(a.pointee.sa_family)) else { continue }
            var b = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(a, socklen_t(a.pointee.sa_len), &b, socklen_t(b.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let s = String(decoding: b.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if !s.hasPrefix("127."), s != "::1", !s.hasPrefix("fe80::1%lo") { all.insert(s) }
        }
        return all
    }

    /// Nobody is on it, not even only for this Mac.
    private static func isFree(_ p: UInt16) -> Bool {
        for a in ["127.0.0.1", "::1"] {
            guard let fd = hold(a, p, shares: false) else { return false }
            Darwin.close(fd)
        }
        return true
    }

    /// Taken, but not listening: who tries to connect is refused.
    private static func hold(_ address: String, _ port: UInt16, shares: Bool = true) -> Int32? {
        var hints = addrinfo(), found: UnsafeMutablePointer<addrinfo>?
        hints.ai_flags = AI_NUMERICHOST | AI_NUMERICSERV; hints.ai_socktype = SOCK_STREAM
        guard getaddrinfo(address, "\(port)", &hints, &found) == 0, let i = found?.pointee else { return nil }
        defer { freeaddrinfo(found) }
        let fd = socket(i.ai_family, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var on: Int32 = 1
        if shares { setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size)) }
        if i.ai_family == AF_INET6 { setsockopt(fd, Int32(IPPROTO_IPV6), IPV6_V6ONLY, &on, socklen_t(MemoryLayout<Int32>.size)) }
        guard bind(fd, i.ai_addr, i.ai_addrlen) == 0 else { Darwin.close(fd); return nil }
        return fd
    }
}
