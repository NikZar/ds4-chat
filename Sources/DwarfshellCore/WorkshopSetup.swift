import Foundation
import Observation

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
