import Foundation
import Observation

/// The sites of one project, where they are kept.
public struct ProjectWeb: Sendable {
    public let places: Places
    public let project: String

    public init(places: Places, project: String) { self.places = places; self.project = project }
    public func rules() async throws -> WebRules { try await places.web(in: project) }
}

/// The sites a project may use, and what the user changes in them. Apart from its view, which only shows it.
@MainActor @Observable
public final class SitesWork {
    public init() {}

    /// Nil until they have been read once.
    public var rules: WebRules?
    /// The name the user is writing.
    public var new = ""
    public private(set) var problem: String?
    public private(set) var busy = false
    /// A site the user asked for, which the list of dangerous sites knows: it waits for a second yes.
    public var doubtful: String?

    /// In silence, and without touching what the user is writing.
    public func reload(_ web: ProjectWeb) async {
        do {
            let new = try await web.rules()
            if !busy, new != rules { rules = new }
            if rules != nil { problem = nil }
        } catch { if rules == nil, !Task.isCancelled { problem = error.localizedDescription } }
    }

    private func typed() -> String? {
        let h = Site.host(from: new)
        if h == nil { problem = String(localized: "Write a name like example.com") }
        return h
    }

    public func add(_ web: ProjectWeb) {
        guard let h = typed() else { return }
        guard rules?.sites.contains(where: { $0.host == h }) != true else { new = ""; return }
        run {
            let r = try await web.places.add(h, in: web.project)
            switch r.refused {
            case .list: self.doubtful = h
            case .user: throw Problem("You have blocked this site: unblock it first")
            case nil: break
            }
            return r
        }
    }

    /// The user knows the site, whatever the list says.
    public func addAnyway(_ host: String, _ web: ProjectWeb) { run { try await web.places.add(host, trust: true, in: web.project) } }

    public func block(_ web: ProjectWeb) {
        guard let h = typed() else { return }
        run { try await web.places.block(h, true, in: web.project) }
    }

    public func unblock(_ host: String, _ web: ProjectWeb) { run { try await web.places.block(host, false, in: web.project) } }

    /// Without a level the site leaves the list.
    public func set(_ host: String, _ level: Site.Level?, subsites: Bool? = nil, _ web: ProjectWeb) {
        run {
            _ = try await web.places.setSite(host, level, subsites: subsites, in: web.project)
            return try await web.rules()
        }
    }

    /// One change at a time. `finished` is for who waits for the end.
    @ObservationIgnored public private(set) var finished: Task<Void, Never>?

    private func run(_ job: @escaping @MainActor () async throws -> WebRules) {
        guard !busy else { return }
        busy = true; problem = nil
        finished = Task {
            do { rules = try await job(); new = "" } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}

/// Adding and removing sites by theme, while their window is open.
@MainActor @Observable
public final class SitePacksWork {
    public init() {}

    public private(set) var working: SitePack?
    public private(set) var notes: [SitePack: String] = [:]
    @ObservationIgnored public private(set) var finished: Task<Void, Never>?

    /// Adds what is missing of a pack to the `sites` of the project.
    public func add(_ p: SitePack, to sites: SitesWork, _ web: ProjectWeb) { work(p, sites, web) { try await web.places.workshop.add(p, in: web.project) } }
    public func remove(_ p: SitePack, from sites: SitesWork, _ web: ProjectWeb) { work(p, sites, web) { (try await web.places.workshop.remove(p, in: web.project), []) } }

    private func work(_ p: SitePack, _ sites: SitesWork, _ web: ProjectWeb, _ job: @escaping @MainActor () async throws -> (WebRules, [String])) {
        working = p; notes[p] = nil
        finished = Task {
            do {
                let (r, refused) = try await job()
                sites.rules = r
                if !refused.isEmpty { notes[p] = String(localized: "Not added, because they are blocked: \(refused.joined(separator: ", "))") }
            } catch {
                notes[p] = error.localizedDescription
                if let r = try? await web.places.workshop.web(in: web.project) { sites.rules = r }
            }
            working = nil
        }
    }
}

/// The sites a project went to, read again and again while the panel shows them.
@MainActor @Observable
public final class VisitedSites {
    public init() {}

    public private(set) var web: [WebAccess] = []
    public private(set) var problem: String?
    /// The latest access that came after the first reading of a project: what was there before is the past, not news.
    public private(set) var fresh: WebAccess?
    @ObservationIgnored private var project: String?
    /// The time of the latest access already seen, by the clock of the log. Nil until the first reading.
    @ObservationIgnored private var seen: Double?
    /// Nobody asked for the list for a while: what it holds at the next reading is the past again.
    @ObservationIgnored private var rested = false
    /// Accesses that were refused after the user last looked, and not by a choice of the user: news for the panel.
    public private(set) var refusedUnseen = 0
    /// Up to when the user has looked, by the clock of the log. Nil until the first reading, whose accesses are the past.
    @ObservationIgnored private var lookedTo: Double?
    /// Refused by the user's own answer or list, or a part of a page from another site: nothing to tell them.
    static let expected: Set<String> = ["blocked by the user", "denied", "part of a page"]

    /// The user has the accesses in front of them: "Activity" or "Firewall" is open.
    public func looked() {
        if let latest = web.map(\.t).max() { lookedTo = max(lookedTo ?? 0, latest) }
        if refusedUnseen != 0 { refusedUnseen = 0 }
    }

    /// Until the task ends. `pause` is asked each time: the list changes faster while the agent works.
    /// `wanted` too: while nobody looks at the list and nothing can change it, it is not read.
    public func watch(_ project: String, in places: Places, wanted: @MainActor () -> Bool = { true }, pause: @MainActor () -> Duration) async {
        // The same project again keeps its list: the watch only starts anew.
        if project != self.project { web = []; problem = nil; fresh = nil; seen = nil; lookedTo = nil; refusedUnseen = 0; self.project = project }
        while !Task.isCancelled {
            if wanted() {
                if rested { seen = nil; rested = false }
                await read(project, in: places)
            } else { rested = true }
            try? await Task.sleep(for: pause())
        }
    }

    public func read(_ project: String, in places: Places) async {
        do {
            // The same list again must not draw the panel again.
            let new = try await places.accesses(in: project)
            guard project == self.project || self.project == nil else { return }
            take(new)
            if problem != nil { problem = nil }
        }
        // A reading that was stopped to start anew has not failed.
        catch { if !Task.isCancelled { problem = String(localized: "The list of visited sites cannot be read right now") } }
    }

    func take(_ new: [WebAccess]) {
        if new != web { web = new }
        let latest = new.max { $0.t < $1.t }
        if let seen, let latest, latest.t > seen { fresh = latest }
        seen = max(seen ?? 0, latest?.t ?? 0)
        let from = lookedTo ?? latest?.t ?? 0
        if lookedTo == nil { lookedTo = from }
        let unseen = new.count { !$0.allowed && $0.t > from && !Self.expected.contains($0.outcome) }
        if unseen != refusedUnseen { refusedUnseen = unseen }
    }
}
