import Foundation
import Observation

/// What the queue of the recaps needs of whoever has the model and the chats.
@MainActor protocol RecapWriter: AnyObject {
    /// Writes one recap with the model. Throws when it is stopped, and when the model cannot write it.
    func write(_ job: ChatEngine.RecapJob) async throws -> Recap
    func keep(_ recap: Recap, of job: ChatEngine.RecapJob)
    /// False while the model is not in memory: what fails for that is not a failure, and its turn will come again.
    var hasModel: Bool { get }
    /// A recap has ended, one way or the other: something else may start.
    func recapEnded()
}

/// The recaps the window has asked for. They are work for the window alone, so they are
/// written one at a time, when nothing else needs the model, and give way at once to a
/// message of the user: the one that was being written starts again later.
@MainActor @Observable
final class RecapQueue {
    private(set) var jobs: [ChatEngine.RecapJob] = []
    /// The one being written now. The others wait.
    private(set) var writing: Message.ID?
    private(set) var problems: [Message.ID: String] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored weak var writer: (any RecapWriter)?

    func contains(_ request: Message.ID) -> Bool { jobs.contains { $0.id == request } }

    func add(_ job: ChatEngine.RecapJob) {
        problems[job.id] = nil
        jobs.append(job)
    }

    func cancel(_ request: Message.ID) {
        jobs.removeAll { $0.id == request }
        problems[request] = nil
        if writing == request { task?.cancel() }
    }

    /// The app is closing: nothing waits any more, and what was being written stops.
    func clear() {
        jobs = []
        task?.cancel()
    }

    /// The user comes first: the recap being written stops here. Returns its work, for who must wait for it to end.
    func giveWay() -> Task<Void, Never>? {
        task?.cancel()
        return task
    }

    func wait() async { await task?.value }

    /// Writes the first that waits, unless one is being written.
    func writeNext() {
        guard task == nil, let job = jobs.first, let writer else { return }
        writing = job.id
        task = Task {
            do {
                let recap = try await writer.write(job)
                self.jobs.removeAll { $0.id == job.id }
                writer.keep(recap, of: job)
            } catch {
                // Stopped for a message, or because the model is leaving the memory: its turn will come again.
                if !Task.isCancelled, writer.hasModel {
                    self.jobs.removeAll { $0.id == job.id }
                    self.problems[job.id] = error.localizedDescription
                }
            }
            self.writing = nil
            self.task = nil
            writer.recapEnded()
        }
    }
}
