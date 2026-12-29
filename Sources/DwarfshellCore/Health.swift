import Foundation
import Observation

/// What the box of the projects looks like from the Mac.
public enum VMState: String, Equatable, Sendable {
    case noLima, noAnswer, missing, off, on
    /// It can read folders of the Mac, so the app never uses it.
    case exposed
}

/// Why a project can or cannot run commands right now.
public enum ProjectHealth: String, Equatable, Sendable {
    case ready, networkOpen, notPrepared, stopped, outdated, noGuardian, noAnswer

    /// The exit codes of check.sh.
    init(status: Int) {
        self = switch status {
        case 0: .ready
        case 21: .networkOpen
        case 22: .notPrepared
        case 23: .stopped
        case 24: .noGuardian
        case 25: .outdated
        default: .noAnswer
        }
    }

    /// Something broke. The others are ordinary: the Mac restarted, or an update is waiting.
    public var isFault: Bool { self == .networkOpen || self == .noGuardian || self == .noAnswer }
}

/// The last look at everything the projects need. It never starts or repairs anything.
@MainActor @Observable
public final class HealthMonitor {
    /// Nil until the first look.
    public private(set) var vm: VMState?
    public private(set) var projects: [String: ProjectHealth] = [:]
    @ObservationIgnored private let workshop: Workshop
    private var checking: Task<Void, Never>?
    public var isChecking: Bool { checking != nil }

    public init(_ w: Workshop) { workshop = w }

    /// Who asks meanwhile gets the same answer.
    public func check(_ names: [String]) async {
        if let checking { return await checking.value }
        let t = Task { [workshop] in
            let state = await workshop.vmState()
            var found: [String: ProjectHealth] = [:]
            // A few at a time: each one enters the VM.
            var rest = names[...]
            while state == .on, !rest.isEmpty {
                let some = rest.prefix(4)
                rest = rest.dropFirst(4)
                await withTaskGroup(of: (String, ProjectHealth).self) { g in
                    for p in some { g.addTask { (p, await workshop.health(of: p)) } }
                    for await (p, h) in g { found[p] = h }
                }
            }
            vm = state
            projects = found
        }
        checking = t
        await t.value
        checking = nil
    }

    /// True when the network rules are active, false when they are not, nil when nobody could tell.
    public var isolates: Bool? {
        if projects.values.contains(.networkOpen) { return false }
        return projects.values.contains { $0 != .noAnswer } ? true : nil
    }

    /// `needed` when there are projects: without them, a missing part is only something not done yet.
    public func faults(needed: Bool) -> Int {
        guard let vm else { return 0 }
        let box = switch vm {
        case .exposed: 1
        case .noLima, .noAnswer, .missing: needed ? 1 : 0
        case .off, .on: 0
        }
        // The network is one for all.
        return box + (isolates == false ? 1 : 0) + projects.values.filter { $0.isFault && $0 != .networkOpen }.count
    }
}

/// A summary to ask for help with. In English, and only from values that cannot
/// carry names, paths or texts of the user.
public enum HealthSummary {
    public static func text(app: String, system: OperatingSystemVersion, setup s: SetupStatus, server: ServerController.State,
                            vm: VMState?, projects: [ProjectHealth], phones: Int) -> String {
        func gb(_ n: Int) -> String { "\(n / SetupStatus.gib) GB" }
        let engine = switch s.engine { case .missing: "missing"; case .source: "not built"; case .ready: "installed" }
        let running = switch server {
        case .stopped: "off"; case .starting: "loading"; case .ready(let context): "ready, context \(context)"
        case .stopping: "closing"; case .failed: "failed"
        }
        let counts = Dictionary(grouping: projects) { $0.rawValue }.map { "\($0.value.count) \($0.key)" }.sorted()
        return """
            Dwarfshell \(app), macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)
            Memory: \(gb(s.memory)), free disk: \(gb(s.freeDisk))
            ds4: \(engine)
            Model: \(s.model > 0 ? gb(s.model) : "missing"), \(running)
            Lima: \(s.hasLima ? "installed" : "missing")
            Virtual machine: \(vm?.rawValue ?? "not checked")
            Projects: \(counts.isEmpty ? "none checked" : counts.joined(separator: ", "))
            Paired iPhones: \(phones)
            """
    }
}
