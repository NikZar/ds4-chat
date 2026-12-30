import DS4Link
import Foundation
import Observation
import os

/// Told apart because an update may follow by itself.
public struct OutdatedEnvironment: LocalizedError {
    public var errorDescription: String? { String(localized: "The isolated environment needs an update") }
}

/// Told apart from the rest because creating a VM downloads a lot.
public struct MissingVM: LocalizedError {
    let name: String
    public var errorDescription: String? { String(localized: "The virtual machine \(name) does not exist yet") }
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
        guard ProjectName.isValid(project), let r = try? await look(at: project) else { return .noAnswer }
        return ProjectHealth(status: r.status)
    }

    public func check(_ project: String) async throws { _ = try await folder(of: project) }

    /// Throws unless the VM is on and can be trusted.
    private func checkVM(_ project: String) async throws {
        guard ProjectName.isValid(project), ProjectName.isValid(vm) else { throw ChatError("Invalid project or VM name") }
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
        // The limit inside the VM only matters if this app dies.
        let p = Subprocess(limactl, inVM + Self.arguments(dir: dir, unit: unit, seconds: Int((timeout + CommandClock.patience) / .seconds(1)) + 30,
                                                                     environment: job.keys.map { "\($0.key.name)=\(job.placeholder($0.key))" }),
                           input: Data(job.command.utf8), limit: job.limit)
        let reason = await CommandClock.watch(p, timeout: timeout, every: .milliseconds(40)) { listener?.isAsking == true }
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
            throw ChatError("The project was not deleted completely. \(ScriptText.shown(VisibleText.of(String(last.prefix(200)))))")
        }
    }

    /// Bytes to text, keeping the start and the end of a long output.
    static func clip(head: Data, tail: Data, omitted: Int) -> String {
        guard omitted > 0 else { return String(decoding: head + tail, as: UTF8.self) }
        return String(decoding: head, as: UTF8.self) + "\n[... \(omitted) bytes omitted ...]\n" + String(decoding: tail, as: UTF8.self)
    }
}

