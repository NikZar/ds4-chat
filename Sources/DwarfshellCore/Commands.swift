import Foundation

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

/// How long a command has been running, apart from the time it spent waiting for the
/// user's answer about a site. The same for a workshop and for a fenced folder.
enum CommandClock {
    /// How long one command may wait for answers about sites.
    static let patience = Duration.seconds(900)

    /// Returns when the command has ended by itself, with nil, or when it must be ended:
    /// stopped by the user, or out of its time.
    static func watch(_ p: Subprocess, timeout: Duration, every step: Duration, isAsking: () -> Bool) async -> CommandRecord.Outcome? {
        let clock = ContinuousClock()
        var spent = Duration.zero, waited = Duration.zero, before = clock.now
        var reason: CommandRecord.Outcome?
        while !p.ended, reason == nil {
            if Task.isCancelled { reason = .stopped }
            else if spent > timeout || waited > patience { reason = .timedOut }
            else { try? await Task.sleep(for: step) }
            let now = clock.now
            if isAsking() { waited += now - before } else { spent += now - before }
            before = now
        }
        return reason
    }
}
