import CoreGraphics
import DwarfshellCore
import Foundation
import Observation

/// The sites of one project, where they are kept.
struct ProjectWeb {
    let places: Places
    let project: String

    func rules() async throws -> WebRules { try await places.web(in: project) }
}

/// The sites a project may use, and what the user changes in them. Apart from its view, which only shows it.
@MainActor @Observable
final class SitesWork {
    /// Nil until they have been read once.
    var rules: WebRules?
    /// The name the user is writing.
    var new = ""
    private(set) var problem: String?
    private(set) var busy = false
    /// A site the user asked for, which the list of dangerous sites knows: it waits for a second yes.
    var doubtful: String?

    /// In silence, and without touching what the user is writing.
    func reload(_ web: ProjectWeb) async {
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

    func add(_ web: ProjectWeb) {
        guard let h = typed() else { return }
        guard rules?.sites.contains(where: { $0.host == h }) != true else { new = ""; return }
        run {
            let r = try await web.places.add(h, in: web.project)
            switch r.refused {
            case .list: self.doubtful = h
            case .user: throw ChatError("You have blocked this site: unblock it first")
            case nil: break
            }
            return r
        }
    }

    /// The user knows the site, whatever the list says.
    func addAnyway(_ host: String, _ web: ProjectWeb) { run { try await web.places.add(host, trust: true, in: web.project) } }

    func block(_ web: ProjectWeb) {
        guard let h = typed() else { return }
        run { try await web.places.block(h, true, in: web.project) }
    }

    func unblock(_ host: String, _ web: ProjectWeb) { run { try await web.places.block(host, false, in: web.project) } }

    /// Without a level the site leaves the list.
    func set(_ host: String, _ level: Site.Level?, subsites: Bool? = nil, _ web: ProjectWeb) {
        run {
            _ = try await web.places.setSite(host, level, subsites: subsites, in: web.project)
            return try await web.rules()
        }
    }

    /// One change at a time. `finished` is for who waits for the end.
    @ObservationIgnored private(set) var finished: Task<Void, Never>?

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
final class SitePacksWork {
    private(set) var working: SitePack?
    private(set) var notes: [SitePack: String] = [:]
    @ObservationIgnored private(set) var finished: Task<Void, Never>?

    /// Adds what is missing of a pack to the `sites` of the project.
    func add(_ p: SitePack, to sites: SitesWork, _ web: ProjectWeb) { work(p, sites, web) { try await web.places.workshop.add(p, in: web.project) } }
    func remove(_ p: SitePack, from sites: SitesWork, _ web: ProjectWeb) { work(p, sites, web) { (try await web.places.workshop.remove(p, in: web.project), []) } }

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
final class VisitedSites {
    private(set) var web: [WebAccess] = []
    private(set) var problem: String?

    /// Until the task ends. `pause` is asked each time: the list changes faster while the agent works.
    func watch(_ project: String, in places: Places, pause: @MainActor () -> Duration) async {
        web = []; problem = nil
        while !Task.isCancelled {
            await read(project, in: places)
            try? await Task.sleep(for: pause())
        }
    }

    func read(_ project: String, in places: Places) async {
        do {
            // The same list again must not draw the panel again.
            let new = try await places.accesses(in: project)
            if new != web { web = new }
            if problem != nil { problem = nil }
        }
        catch { problem = String(localized: "The list of visited sites cannot be read right now") }
    }
}

/// The page the agent's browser shows, as a picture taken again every two seconds.
@MainActor @Observable
final class BrowserMirrorWork {
    private(set) var picture: BrowserPicture?
    private(set) var image: CGImage?

    func watch(_ project: String, in workshop: Workshop) async {
        while !Task.isCancelled {
            take(await workshop.browserPicture(in: project))
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// The same picture again, or none because the browser is busy, changes nothing.
    func take(_ new: BrowserPicture?) {
        if let new, new != picture { image = new.image.cgImage; picture = new }
    }
}
