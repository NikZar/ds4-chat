import Foundation

/// Where a project works and what stands around it, as the panel says it in one line and in a drawing.
/// Only what the app already knows: building it asks nothing of the VM or of the guardian.
public struct IsolationStatus: Equatable, Sendable {
    /// The place of the project. `checking` is not `ready`: until the app has looked, nothing is green.
    public enum Place: Equatable, Sendable {
        case ready, checking, waiting, preparing(String), off(String), missingVM(String), deleting
    }
    public enum Tone: Equatable, Sendable { case good, busy, attention, unknown }

    public var isLight: Bool
    public var place: Place
    /// How far the project reaches into the web. Nil for a light project, and until the guardian has answered.
    public var web: WebMode?
    /// Programs that stay on, without the browser.
    public var programs: Int
    public var browserIsOn: Bool
    public var keys: Int
    public var doors: Int
    /// Doors that need the user to sign in again.
    public var doorsWaiting: Int
    /// Saved versions, when they were counted.
    public var versions: Int?
    /// How full the fullest part of the VM is, from 0 to 1, when it was measured.
    public var fullest: Double?
    /// Other isolated projects, in the same VM.
    public var others: Int

    /// `vmIsOn` is what the last measure of the space said, nil if there was none. When it says off
    /// while the project looked ready, one of the two is old: the project is not shown as ready.
    public init(isLight: Bool, setup: WorkshopSetup.State, vmIsOn: Bool? = nil, web: WebMode? = nil, programs: Int = 0, browserIsOn: Bool = false,
                keys: Int = 0, doors: Int = 0, doorsWaiting: Int = 0, versions: Int? = nil, fullest: Double? = nil, others: Int = 0) {
        self.isLight = isLight
        switch setup {
        case .unknown: place = .checking
        case .ready: place = !isLight && vmIsOn == false ? .checking : .ready
        case .queued: place = .waiting
        case .preparing(let step): place = .preparing(step)
        case .off(let why): place = .off(why)
        case .missingVM(let why): place = .missingVM(why)
        case .deleting: place = .deleting
        }
        let isUp = place == .ready
        self.web = isLight || !isUp ? nil : web
        // A program belongs to the app, not to the place: it is counted as long as the app holds it.
        self.programs = programs
        self.browserIsOn = !isLight && browserIsOn
        self.keys = isLight ? 0 : keys
        self.doors = doors
        self.doorsWaiting = min(doorsWaiting, doors)
        self.versions = isUp ? versions : nil
        self.fullest = isLight || !isUp ? nil : fullest
        self.others = isLight ? 0 : others
    }

    /// Commands can run.
    public var isUp: Bool { place == .ready }
    public var tone: Tone {
        switch place {
        case .ready: .good
        case .checking: .unknown
        case .waiting, .preparing, .deleting: .busy
        case .off, .missingVM: .attention
        }
    }
    /// Something is on inside the place of the project.
    public var hasSomethingOn: Bool { programs > 0 || browserIsOn }
    /// Nothing holds data back: the way out is drawn open.
    public var isOpenToTheWeb: Bool { web == .open }
    /// The VM is nearly full.
    public var isNearlyFull: Bool { (fullest ?? 0) > Space.high }
}

/// What happens now in the place of a project, for its drawing: where the work is, not what it says.
/// From what the engine already holds, and only for the project the agent is working in.
public struct IsolationLive: Equatable, Sendable {
    public enum Work: Equatable, Sendable {
        /// The model reads, reasons, writes or sums up: it runs on the Mac, in the app.
        case model
        /// The app waits for the user's yes to a command.
        case asking
        /// A command runs in the place of the project.
        case command
        /// The agent starts, reads or stops a program that stays on.
        case program
        /// An action of a service goes out from the app, not from the place.
        case door
        /// The files are copied out before the first command of a request, or put back.
        case saving, restoring
    }
    public var work: Work?
    /// The site a command of this project waits for, until the user answers.
    public var asked: String?

    public init(work: Work? = nil, asked: String? = nil) { (self.work, self.asked) = (work, asked) }

    /// `working` is the project of the chat the agent is in, if any.
    public init(project: String, working: String?, activity: ChatEngine.Activity, proposal: ChatEngine.Proposal?, siteRequests: [SiteRequest]) {
        asked = siteRequests.first { $0.project == project }?.host
        guard working == project else { work = nil; return }
        // The proposal says something only while the app asks about it or runs it.
        let about = proposal?.project == project ? proposal : nil
        work = switch activity {
        case .idle: nil
        case .reading, .thinking, .answering, .compacting: .model
        case .confirming: .asking
        case .running: about?.door != nil ? .door : about?.session != nil && about?.addsBrowser != true ? .program : .command
        case .saving: .saving
        case .restoring: .restoring
        }
    }

    public var isQuiet: Bool { work == nil && asked == nil }
}
