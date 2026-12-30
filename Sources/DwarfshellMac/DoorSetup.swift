import AppKit
import DwarfshellCore
import Observation

/// Opens, signs in and closes the doors of the projects, for the "Doors" tab.
@MainActor @Observable
final class DoorSetup {
    enum Step: Equatable { case idle, connecting, needsAccess(Door, challenge: String?), signingIn(Door) }
    private(set) var step = Step.idle
    var problem: String?
    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private let project: String
    @ObservationIgnored private var work: Task<Void, Never>?
    private var keeper: DoorKeeper { model.doorKeeper }

    init(_ model: AppModel, _ project: String) { self.model = model; self.project = project }

    private func run(_ job: @escaping @MainActor () async throws -> Void) {
        work?.cancel()
        problem = nil
        work = Task {
            do { try await job() } catch {
                guard !Task.isCancelled else { return }
                problem = error.localizedDescription
                if case .signingIn(let d) = step { step = .needsAccess(d, challenge: nil) } else if step == .connecting { step = .idle }
            }
        }
    }

    func add(_ title: String, _ address: String, done: @escaping () -> Void) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Door.address(from: address) else { problem = String(localized: "Write an https address, or the one of an app on this Mac, like http://127.0.0.1:3845/mcp"); return }
        let all = model.settings(project).doors
        guard !all.contains(where: { $0.url == url }) else { problem = String(localized: "This service is already here"); return }
        let door = Door(id: Door.id(for: name, avoiding: all.map(\.id)), title: String(name.prefix(40)), url: url)
        run { [self] in
            step = .connecting
            try await checkWeb()
            do { try await connect(door) } catch DoorProblem.needsAccess(let c) { step = .needsAccess(door, challenge: c) }
            done()
        }
    }

    /// What the agent reads in a service must not leave without a question.
    private func checkWeb() async throws {
        guard !model.isLight(project) else { return }
        guard let mode = try? await model.places.web(in: project).mode else { throw ChatError("The environment of the project must be ready first") }
        guard mode != .open else { throw ChatError("This project has the open web: what the agent reads in a service could leave without a question. Choose a safer web in the “Sites” tab first") }
    }

    private func connect(_ door: Door) async throws {
        var door = door
        door.take(try await keeper.actions(of: door, in: project))
        try Task.checkCancellation()
        guard !door.actions.isEmpty else { throw ChatError("The service offers no actions that the app can use") }
        door.needsAccess = false
        // The choices made meanwhile are kept.
        model.change(project) { s in
            if let i = s.doors.firstIndex(where: { $0.id == door.id }) {
                s.doors[i].access = door.access; s.doors[i].needsAccess = false; s.doors[i].take(door.actions)
            } else { s.doors.append(door) }
        }
        step = .idle
    }

    func askAccess(_ d: Door) { problem = nil; step = .needsAccess(d, challenge: nil) }

    func signIn(_ d: Door, challenge: String?) {
        let page = "<!doctype html><meta charset=utf-8><title>Dwarfshell</title><body style=\"font:17px -apple-system;text-align:center;margin-top:20vh\"><p>\(String(localized: "You can close this page and go back to Dwarfshell."))</p>"
        run { [self] in
            step = .signingIn(d)
            var d = d
            d.access = .login
            try await keeper.signIn(to: d, in: project, challenge: challenge, page: page) { u in
                // The address comes from the service: only a web page, never something that another app would open.
                guard ["http", "https"].contains(u.scheme?.lowercased()) else { return }
                _ = await MainActor.run { NSWorkspace.shared.open(u) }
            }
            NSApp.activate()
            try await connect(d)
        }
    }

    func use(_ token: String, _ d: Door) {
        run { [self] in
            step = .signingIn(d)
            var d = d
            d.access = .token
            try await keeper.use(token: token, for: d, in: project)
            do { try await connect(d) } catch DoorProblem.needsAccess { throw ChatError("The service does not accept this token") }
        }
    }

    func cancel() {
        work?.cancel()
        // A door that has not opened leaves nothing behind.
        if case .needsAccess(let d, _) = step { drop(d) }
        if case .signingIn(let d) = step { drop(d) }
        step = .idle; problem = nil
    }

    private func drop(_ d: Door) {
        guard !model.settings(project).doors.contains(where: { $0.id == d.id }) else { return }
        Task { [keeper, project] in try? await keeper.forget(d.id, in: project) }
    }

    func refresh(_ d: Door) {
        run { [self] in
            step = .connecting
            do { try await connect(d) } catch DoorProblem.needsAccess(let c) { step = .needsAccess(d, challenge: c) }
        }
    }

    func remove(_ d: Door) {
        run { [self] in
            try await keeper.forget(d.id, in: project)
            model.change(project) { $0.doors.removeAll { $0.id == d.id } }
        }
    }
}
