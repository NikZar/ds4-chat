import DS4Link
import Foundation
import Observation
import os

/// How a proposed command ended. The app decides this itself: exit codes alone
/// cannot tell a stopped command from one that finished.
public struct CommandRecord: Codable, Sendable, Equatable {
    public enum Outcome: String, Codable, Sendable { case finished, refused, stopped, timedOut, notRun }
    public var callID: String
    public var command: String
    public var outcome: Outcome
    public var exitCode: Int?
    public var startedAt: Date?
    public var seconds: Double?
    /// Ties the command to the guardian's log.
    public var runID: String?
    /// Sites the app was still asking about when the command ended.
    public var unanswered: [String]?
    /// Set when it was about a session. Then `command` is what was started, or the call in words.
    public var session: SessionUse?
    /// Set when it was an action of a service. Then `command` says it in words.
    public var door: DoorUse?
    /// It did not start because the user wrote a correction first.
    public var skippedForCorrection: Bool?

    /// It did not get to its end, or ended with an error.
    public var failed: Bool { outcome != .finished || exitCode != 0 }
}

/// Told apart because an update may follow by itself.
public struct OutdatedEnvironment: LocalizedError {
    public var errorDescription: String? { String(localized: "The isolated environment needs an update") }
}

/// Told apart from the rest because creating a VM downloads a lot.
public struct MissingVM: LocalizedError {
    let name: String
    public var errorDescription: String? { String(localized: "The virtual machine \(name) does not exist yet") }
}

public struct CommandResult: Sendable, Equatable {
    public var outcome: CommandRecord.Outcome
    public var exitCode: Int?
    public var output: String
    /// False when a stop was asked for but nothing confirmed it.
    public var stopConfirmed = true
    public init(outcome: CommandRecord.Outcome, exitCode: Int? = nil, output: String, stopConfirmed: Bool = true) {
        self.outcome = outcome; self.exitCode = exitCode; self.output = output; self.stopConfirmed = stopConfirmed
    }
}

/// One approved command.
public struct CommandJob: Sendable {
    public var id = UUID().uuidString.lowercased()
    public var command: String
    public var project: String
    /// Bytes of output to keep.
    public var limit: Int
    public var keys: [KeyGrant] = []
    /// Whether the agent's browser is on, for the guardian: the workshop's word would not do.
    public var browserIsOn = false
    /// What the command finds in place of a key. New every time, and worthless.
    func placeholder(_ k: ProjectKey) -> String { "ds4key_\(k.name)_\(id.replacing("-", with: ""))" }
    public init(_ command: String, in project: String, limit: Int) {
        self.command = command; self.project = project; self.limit = limit
    }
}

public protocol CommandRunner: Sendable {
    /// Throws, with a message for the user, unless the project's workshop can
    /// run a command right now. Never starts anything.
    func check(_ project: String) async throws
    /// Cancelling the task stops the command. Without a question, sites that
    /// are not allowed yet are simply refused.
    func run(_ job: CommandJob, question: SiteQuestion?) async -> CommandResult
    /// Copies the project's files, so that a request can be undone.
    func snapshot(_ project: String) async throws -> String
    func restore(_ id: String, in project: String) async throws -> String
    /// The files now, against a copy.
    func changes(since snapshot: String, in project: String) async throws -> FileChanges
    /// A program that stays on. It asks nothing about sites and gets no keys: nobody may be there to answer.
    func startSession(_ job: CommandJob, onOutput: @escaping @Sendable (Data) -> Void) async throws -> any SessionProcess
    /// Writes a new file in the folder "received" of the project, never over another one, and says where.
    func receive(_ data: Data, name: String, kind: String, in project: String) async throws -> String
    /// What the project may reach right now, for the model to know.
    func web(in project: String) async throws -> WebRules
}

extension CommandRunner {
    public func web(in _: String) async throws -> WebRules { WebRules() }
    public func receive(_: Data, name _: String, kind _: String, in _: String) async throws -> String { throw ChatError("Copying into the project failed. \("")") }
    public func startSession(_: CommandJob, onOutput _: @escaping @Sendable (Data) -> Void) async throws -> any SessionProcess { throw ChatError("Programs that stay on cannot run here") }
}

/// Runs commands in the workshop of one project, inside the VM. There is no
/// path that runs a proposed command on the Mac.
public struct Workshop: CommandRunner {
    /// Every virtual machine of the app starts with "dwarfshell-" and ends with what runs
    /// inside: "dwarfshell-macos" is kept for the macOS one.
    public static let vmName = "dwarfshell-linux"
    /// Where Lima may be. It can appear while the app is open.
    let places: [String]
    public var limactl: String { places.first { FileManager.default.isExecutableFile(atPath: $0) } ?? places[0] }
    public var hasLima: Bool { FileManager.default.isExecutableFile(atPath: limactl) }
    public let vm: String
    public let scripts: URL
    let timeout: Duration

    public init(limactl: String = "/opt/homebrew/bin/limactl", vm: String = Workshop.vmName,
                scripts: URL, timeout: Duration = .seconds(120)) {
        self.init(places: [limactl], vm: vm, scripts: scripts, timeout: timeout)
    }

    public init(places: [String], vm: String = Workshop.vmName, scripts: URL, timeout: Duration = .seconds(120)) {
        self.places = places; self.vm = vm; self.scripts = scripts; self.timeout = timeout
    }

    /// How long one command may wait for answers about sites.
    static let patience = Duration.seconds(900)

    public static func isValidName(_ s: String) -> Bool { s.wholeMatch(of: #/[a-z0-9][a-z0-9\-]{0,39}/#) != nil }

    /// A valid name made from any title: it becomes the folder, the environment
    /// and the branch of the project.
    public static func slug(for title: String, avoiding taken: some Collection<String> = []) -> String {
        let latin = title.applyingTransform(.toLatin, reverse: false)?.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil) ?? ""
        func cut(_ s: String, _ n: Int) -> String { String(s.prefix(n)).trimmingCharacters(in: ["-"]) }
        let words = latin.lowercased().replacing("ß", with: "ss").split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let whole = cut(words.joined(separator: "-"), 40), base = whole.isEmpty ? "project" : whole
        if !taken.contains(base) { return base }
        var n = 2
        while taken.contains("\(cut(base, 35))-\(n)") { n += 1 }
        return "\(cut(base, 35))-\(n)"
    }

    var inVM: [String] { ["shell", "--start=false", "--workdir", "/", vm] }

    /// Never starts the VM.
    public func vmState() async -> VMState {
        guard FileManager.default.isExecutableFile(atPath: limactl) else { return .noLima }
        let list = await Subprocess(limactl, ["list", "--format", "{{.Name}} {{.Status}} {{len .Config.Mounts}}"]).finish(within: .seconds(15))
        let row = list.output.split(separator: "\n").map { $0.split(separator: " ") }.first { $0.first.map(String.init) == vm }
        guard list.status == 0 else { return .noAnswer }
        guard let row, row.count == 3 else { return .missing }
        return row[1] != "Running" ? .off : row[2] == "0" ? .on : .exposed
    }

    /// Only for a VM that is on.
    func health(of project: String) async -> ProjectHealth {
        guard Self.isValidName(project), let r = try? await look(at: project) else { return .noAnswer }
        return ProjectHealth(status: r.status)
    }

    public func check(_ project: String) async throws { _ = try await folder(of: project) }

    /// Throws unless the VM is on and can be trusted.
    private func checkVM(_ project: String) async throws {
        guard Self.isValidName(project), Self.isValidName(vm) else { throw ChatError("Invalid project or VM name") }
        switch await vmState() {
        case .on: return
        case .noLima: throw ChatError("Lima is not installed")
        case .noAnswer: throw ChatError("Lima does not answer")
        case .missing: throw MissingVM(name: vm)
        case .off: throw ChatError("The virtual machine \(vm) is off")
        case .exposed: throw ChatError("The virtual machine \(vm) can read folders of the Mac: it will not be used")
        }
    }

    private func look(at project: String) async throws -> (status: Int, output: String) {
        let script = try Data(contentsOf: scripts.appending(path: "check.sh"))
        let r = await Subprocess(limactl, inVM + ["bash", "-s", project, try version()], input: script).finish(within: .seconds(20))
        return (r.status, r.output)
    }

    /// The project's folder in the VM.
    func folder(of project: String) async throws -> String {
        try await checkVM(project)
        let r = try await look(at: project)
        switch ProjectHealth(status: r.status) {
        case .ready:
            let dir = r.output.split(separator: "\n").last.map(String.init) ?? ""
            guard dir.hasPrefix("/"), dir.hasSuffix("/projects/\(project)") else { throw ChatError("Unexpected answer from the virtual machine") }
            return dir
        case .networkOpen: throw ChatError("The rules that isolate the network are not active")
        case .notPrepared: throw ChatError("The environment of the project \(project) has not been prepared yet")
        case .stopped: throw ChatError("The workshop of the project \(project) is off")
        case .outdated: throw OutdatedEnvironment()
        case .noGuardian: throw ChatError("The site control is not ready for the project \(project)")
        case .noAnswer: throw ChatError("The virtual machine \(vm) does not answer")
        }
    }

    /// The command travels on stdin and becomes text only for the Bash inside
    /// the workshop. A named systemd unit lets us stop everything it started.
    static func arguments(dir: String, unit: String, seconds: Int, environment: [String] = []) -> [String] {
        inside(dir) + ["systemd-run", "--quiet", "--pipe", "--wait", "--collect", "--unit=\(unit)",
                       "--uid=workshop", "--gid=workshop", "--working-directory=/project",
                       "-p", "RuntimeMaxSec=\(seconds)", "-p", "TimeoutStopSec=2"] + environment.map { "--setenv=" + $0 } + [
                       "bash", "-c", #"c=$(cat); exec bash -lc "$c" </dev/null 2>&1"#]
    }

    static func inside(_ dir: String) -> [String] {
        ["/snap/bin/workshop", "-p", dir, "exec", "--uid", "0", "--gid", "0", "agent", "--"]
    }

    public func run(_ command: String, in project: String, limit: Int, question: SiteQuestion? = nil) async -> CommandResult {
        await run(CommandJob(command, in: project, limit: limit), question: question)
    }

    public func run(_ job: CommandJob, question: SiteQuestion?) async -> CommandResult {
        let project = job.project
        let dir: String
        do { dir = try await folder(of: project) } catch {
            return CommandResult(outcome: .notRun, output: error.localizedDescription)
        }
        guard !Task.isCancelled else { return CommandResult(outcome: .stopped, output: "") }
        var listener: Listener?
        if question != nil || !job.keys.isEmpty {
            listener = try? Listener(self, job, question ?? { _ in .no })
            guard await listener?.ready() == true else {
                listener?.close()
                return CommandResult(outcome: Task.isCancelled ? .stopped : .notRun, output: String(localized: "The site control does not answer"))
            }
        }
        defer { listener?.close() }
        guard !Task.isCancelled else { return CommandResult(outcome: .stopped, output: "") }
        let unit = "ds4-" + job.id
        let clock = ContinuousClock()
        var spent = Duration.zero, waited = Duration.zero, before = clock.now
        // The limit inside the VM only matters if this app dies.
        let p = Subprocess(limactl, inVM + Self.arguments(dir: dir, unit: unit, seconds: Int((timeout + Self.patience) / .seconds(1)) + 30,
                                                                     environment: job.keys.map { "\($0.key.name)=\(job.placeholder($0.key))" }),
                           input: Data(job.command.utf8), limit: job.limit)
        var reason: CommandRecord.Outcome?
        while !p.ended, reason == nil {
            if Task.isCancelled { reason = .stopped }
            else if spent > timeout || waited > Self.patience { reason = .timedOut }
            else { try? await Task.sleep(for: .milliseconds(40)) }
            let now = clock.now
            if listener?.isAsking == true { waited += now - before } else { spent += now - before }
            before = now
        }
        guard let reason else {
            let r = await p.finish(within: .seconds(2))
            return CommandResult(outcome: .finished, exitCode: r.status, output: r.output)
        }
        // Detached, because a cancelled task cannot wait.
        return await Task.detached {
            let confirmed = await stop(unit, dir, p)
            return CommandResult(outcome: reason, output: await p.finish(within: .zero).output, stopConfirmed: confirmed)
        }.value
    }

    func stop(_ unit: String, _ dir: String, _ p: Subprocess) async -> Bool {
        // The unit may not exist yet, so insist until the command is gone.
        for _ in 0..<8 where !p.ended {
            _ = await Subprocess(limactl, inVM + Self.inside(dir) + ["systemctl", "stop", unit]).finish(within: .seconds(6))
            for _ in 0..<10 where !p.ended { try? await Task.sleep(for: .milliseconds(50)) }
        }
        return p.ended
    }

    /// Creates or starts whatever is missing. Only a button calls this.
    public func prepare(_ project: String, progress: @escaping @Sendable (String) -> Void) async throws {
        let p = Subprocess("/bin/bash", [scripts.appending(path: "prepare-environment.sh").path, vm, project],
                           limit: 20_000, environment: ["LIMACTL": limactl]) { line in
            if line.hasPrefix("==> ") { progress(ScriptText.shown(String(line.dropFirst(4)))) }
        }
        let r = await p.finish(within: .seconds(1800))
        guard r.status == 0 else {
            let last = r.output.split(separator: "\n").last { !$0.isEmpty }.map(String.init) ?? ""
            throw ChatError("Preparation failed. \(ScriptText.shown(last))")
        }
        try await check(project)
    }

    /// Creates or starts the VM alone, before any project exists. Only a button calls this.
    public func prepareVM(progress: @escaping @Sendable (String) -> Void) async throws {
        let p = Subprocess("/bin/bash", [scripts.appending(path: "prepare-environment.sh").path, vm],
                           limit: 20_000, environment: ["LIMACTL": limactl]) { line in
            if line.hasPrefix("==> ") { progress(ScriptText.shown(String(line.dropFirst(4)))) }
        }
        let r = await p.finish(within: .seconds(1800))
        guard r.status == 0, await vmState() == .on else {
            let last = r.output.split(separator: "\n").last { !$0.isEmpty }.map(String.init) ?? ""
            throw ChatError("Preparation failed. \(ScriptText.shown(last))")
        }
    }

    /// Deletes everything the VM has of a project, for good. Never starts the VM.
    /// Safe to repeat after a failure. Without a VM there is nothing to delete.
    public func delete(_ project: String) async throws {
        do { try await checkVM(project) } catch is MissingVM { return }
        let script = try Data(contentsOf: scripts.appending(path: "delete-project.sh"))
        let r = await Subprocess(limactl, inVM + ["bash", "-s", project], input: script).finish(within: .seconds(300))
        guard r.status == 0 else {
            let last = r.output.split(separator: "\n").last.map(String.init) ?? ""
            throw ChatError("The project was not deleted completely. \(ScriptText.shown(Self.visible(String(last.prefix(200)))))")
        }
    }

    /// Bytes to text, keeping the start and the end of a long output.
    static func clip(head: Data, tail: Data, omitted: Int) -> String {
        guard omitted > 0 else { return String(decoding: head + tail, as: UTF8.self) }
        return String(decoding: head, as: UTF8.self) + "\n[... \(omitted) bytes omitted ...]\n" + String(decoding: tail, as: UTF8.self)
    }

    /// Shows characters that could make a command look different from what it is.
    public static func visible(_ s: String) -> String { VisibleText.of(s) }
}

/// A child process whose output is bounded in memory however much it writes.
final class Subprocess: @unchecked Sendable {
    private let lock = NSLock()
    private let process = Process()
    private let limit: Int
    private var head = Data(), tail = Data(), total = 0
    private var line = Data()
    private var closed = false, exited = false, status = 0
    private let stdin = Pipe()
    private let counts: Bool
    /// How many programs of this app are inside a VM now.
    private static let inside = OSAllocatedUnfairLock(initialState: 0)
    static var isInsideVM: Bool { inside.withLock { $0 > 0 } }

    init(_ executable: String, _ arguments: [String], input: Data = Data(), limit: Int = 100_000,
         environment: [String: String] = [:], onlyThatEnvironment: Bool = false, folder: String = "/",
         keepsInputOpen: Bool = false, isLong: Bool = false, onLine: (@Sendable (String) -> Void)? = nil, onData: (@Sendable (Data) -> Void)? = nil) {
        self.limit = max(limit, 300)
        // A session stays inside for hours: who waits for quiet stops it first.
        counts = arguments.first == "shell" && !isLong
        let output = Pipe()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = URL(filePath: folder)
        process.environment = onlyThatEnvironment ? environment : ProcessInfo.processInfo.environment.merging(environment) { $1 }
        process.standardInput = stdin
        process.standardOutput = output
        process.standardError = output
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil }
            guard let self else { h.readabilityHandler = nil; return }
            onData?(d)
            for l in self.receive(d, lines: onLine != nil) { onLine?(l) }
        }
        process.terminationHandler = { [weak self, counts] p in
            if counts { Self.inside.withLock { $0 -= 1 } }
            self?.lock.withLock { self?.exited = true; self?.status = Int(p.terminationStatus) }
        }
        if counts { Self.inside.withLock { $0 += 1 } }
        do { try process.run() } catch {
            if counts { Self.inside.withLock { $0 -= 1 } }
            lock.withLock { exited = true; closed = true; status = 127; head = Data(error.localizedDescription.utf8) }
            return
        }
        let w = stdin.fileHandleForWriting
        _ = fcntl(w.fileDescriptor, F_SETNOSIGPIPE, 1)
        DispatchQueue.global().async { try? w.write(contentsOf: input); if !keepsInputOpen { try? w.close() } }
    }

    func closeInput() { try? stdin.fileHandleForWriting.close() }

    var ended: Bool { lock.withLock { exited } }
    var exitCode: Int? { lock.withLock { exited ? status : nil } }
    var outputSoFar: String { lock.withLock { Workshop.clip(head: head, tail: tail, omitted: total - head.count - tail.count) } }

    private func receive(_ d: Data, lines: Bool) -> [String] {
        lock.withLock {
            if d.isEmpty { closed = true; return [] }
            total += d.count
            let room = limit * 2 / 3 - head.count
            if room > 0 { head.append(d.prefix(room)) }
            tail.append(d.dropFirst(max(room, 0)))
            if tail.count > limit / 3 { tail = Data(tail.suffix(limit / 3)) }
            guard lines else { return [] }
            line.append(d)
            guard let end = line.lastIndex(of: 10) else { return [] }
            let text = String(decoding: line[line.startIndex..<end], as: UTF8.self)
            line = Data(line[(end + 1)...])
            return text.components(separatedBy: "\n")
        }
    }

    /// Waits for the end, then kills. Works in a cancelled task too.
    func finish(within d: Duration) async -> (status: Int, output: String) {
        await Task.detached { [self] in
            let clock = ContinuousClock(), end = clock.now + d
            while !ended, clock.now < end { try? await Task.sleep(for: .milliseconds(15)) }
            if !ended { process.terminate() }
            for _ in 0..<40 where !ended { try? await Task.sleep(for: .milliseconds(50)) }
            if !ended { kill(process.processIdentifier, SIGKILL) }
            // A background ssh may keep the pipe open, so do not wait for long.
            for _ in 0..<40 where !lock.withLock({ closed }) { try? await Task.sleep(for: .milliseconds(15)) }
            return lock.withLock {
                (exited ? status : -1, Workshop.clip(head: head, tail: tail, omitted: total - head.count - tail.count))
            }
        }.value
    }
}

/// What the window shows about the current project's workshop.
@MainActor @Observable
public final class WorkshopSetup {
    public enum State: Equatable, Sendable { case unknown, ready, missingVM(String), off(String), queued, preparing(String), deleting }
    private var states: [String: State] = [:]
    /// Prepared a moment ago: the window says so once.
    public private(set) var fresh: Set<String> = []
    @ObservationIgnored private var waiting: [String] = []
    @ObservationIgnored private let workshop: any ProjectPlace

    public init(_ w: any ProjectPlace) { workshop = w }

    public func state(_ project: String) -> State { states[project] ?? .unknown }
    /// The VM is being changed: nobody may start it or look for a project in it.
    private var isHeld = false
    public var isPreparing: Bool { isHeld || vm.isWorking || states.keys.contains(where: isBusy) }
    /// The VM prepared alone, from the first steps.
    public enum VMStep: Equatable, Sendable {
        case idle, working(String), failed(String)
        public var isWorking: Bool { if case .working = self { true } else { false } }
    }
    public private(set) var vm = VMStep.idle
    public func seen(_ project: String) { fresh.remove(project) }

    private func isBusy(_ project: String) -> Bool {
        switch state(project) {
        case .queued, .preparing, .deleting: true
        case .unknown, .ready, .missingVM, .off: false
        }
    }

    public func refresh(_ project: String) async {
        if isHeld && workshop.needsVM(project) || isBusy(project) { return }
        let new: State
        do { try await workshop.check(project); new = .ready } catch {
            // The project was ready before the app changed: no click needed.
            if error is OutdatedEnvironment { prepare(project); return }
            new = Self.problem(error)
        }
        if isHeld && workshop.needsVM(project) || isBusy(project) { return }
        states[project] = new
    }

    /// Runs something that may restart the VM, then brings back the projects
    /// that were ready. New preparations wait for the end.
    public func hold(_ change: () async throws -> Void) async throws {
        guard !isPreparing else { throw ChatError("An environment is being prepared: try again when it is ready") }
        isHeld = true
        let ready = states.filter { $0.value == .ready && workshop.needsVM($0.key) }.keys.sorted()
        // Their windows say that commands and files must wait.
        for p in ready { states[p] = .preparing(String(localized: "Changing the space of the projects")) }
        var problem: Error?
        do { try await change() } catch { problem = error }
        isHeld = false
        for p in ready { states[p] = nil }
        for p in ready { await prepareNew(p) }
        if !isPreparing { next() }
        if let problem { throw problem }
    }

    private static func problem(_ e: Error) -> State {
        e is MissingVM ? .missingVM(e.localizedDescription) : .off(e.localizedDescription)
    }

    /// For a project the user has just created: no second click, unless the VM
    /// itself is missing.
    public func prepareNew(_ project: String) async {
        await refresh(project)
        if workshop.needsVM(project), case .off = state(project) { prepare(project) }
    }

    /// Waits for a preparation in progress. True when the project is ready.
    public func isReady(afterPreparing project: String) async -> Bool {
        while isBusy(project) { try? await Task.sleep(for: .milliseconds(200)) }
        return state(project) == .ready
    }

    /// While this lasts, nothing can prepare the project again.
    public func delete(_ project: String) async throws {
        guard !isPreparing else { throw ChatError("An environment is being prepared: try again when it is ready") }
        states[project] = .deleting
        defer { states[project] = nil; next() }
        try await workshop.delete(project)
    }

    /// Creates the VM too, if there is none. One at a time: the others wait for their turn.
    public func prepare(_ project: String) {
        if isBusy(project) { return }
        guard !isPreparing else {
            states[project] = .queued
            waiting.append(project)
            return
        }
        start(project)
    }

    /// The VM without a project. Projects asked for meanwhile wait for their turn.
    public func prepareVM(_ make: @escaping @Sendable (@escaping @Sendable (String) -> Void) async throws -> Void) {
        guard !isPreparing else { return }
        vm = .working(String(localized: "Preparing the virtual machine"))
        Task {
            do {
                try await make { s in Task { @MainActor in if self.vm.isWorking { self.vm = .working(s) } } }
                vm = .idle
                // A project that was waiting for the VM can now be prepared with one click.
                for (p, s) in states { if case .missingVM = s { states[p] = nil; await refresh(p) } }
            } catch { vm = .failed(error.localizedDescription) }
            next()
        }
    }

    private func start(_ project: String) {
        states[project] = .preparing(String(localized: "Preparing the isolated environment"))
        Task {
            do {
                try await workshop.prepare(project) { s in
                    Task { @MainActor in if case .preparing = self.state(project) { self.states[project] = .preparing(s) } }
                }
                states[project] = .ready
                fresh.insert(project)
            } catch { states[project] = Self.problem(error) }
            next()
        }
    }

    private func next() { if !waiting.isEmpty { start(waiting.removeFirst()) } }
}
