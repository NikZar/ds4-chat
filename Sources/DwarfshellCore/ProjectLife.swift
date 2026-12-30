import Foundation
import Observation

/// Who gives a new isolated project the web it starts with.
public protocol ProjectStartPlace: Sendable {
    func closePackages(in project: String) async throws
    func setWeb(_ mode: WebMode, in project: String) async throws -> WebMode
    func add(_ pack: SitePack, in project: String) async throws -> (WebRules, refused: [String])
}

extension Workshop: ProjectStartPlace {}

/// A project from when it is created to when it is deleted: its name, its starting
/// values, the code it begins with, and everything that must go when it goes.
/// What the window shows of a project is not here: it asks, and is told.
@MainActor @Observable
public final class ProjectLife {
    @ObservationIgnored private let engine: ChatEngine
    @ObservationIgnored private let store: ProjectStore
    @ObservationIgnored private let places: Places
    @ObservationIgnored private let web: any ProjectStartPlace
    @ObservationIgnored private let setup: WorkshopSetup
    @ObservationIgnored private let browser: BrowserSetup
    @ObservationIgnored private let repository: Repository
    @ObservationIgnored private let doorKeeper: DoorKeeper
    @ObservationIgnored private let keys: KeyStore

    /// What the guardian says about each project's web.
    public private(set) var webModes: [String: WebMode] = [:]
    /// Projects whose code is on its way.
    public private(set) var downloading: Set<String> = []
    /// Why the code of a project did not arrive.
    public private(set) var repositoryProblems: [String: String] = [:]
    @ObservationIgnored private var starting: [String: Task<Void, Error>] = [:]
    /// The project is about to go: whoever shows something of it lets it go first.
    @ObservationIgnored public var onDelete: ((String) -> Void)?
    /// What makes the last created project ready. Tests wait for it.
    @ObservationIgnored private(set) var preparation: Task<Void, Never>?

    public init(engine: ChatEngine, store: ProjectStore, places: Places, web: (any ProjectStartPlace)? = nil, setup: WorkshopSetup,
                browser: BrowserSetup, repository: Repository, doorKeeper: DoorKeeper, keys: KeyStore = KeyStore()) {
        self.engine = engine; self.store = store; self.places = places; self.web = web ?? places.workshop; self.setup = setup
        self.browser = browser; self.repository = repository; self.doorKeeper = doorKeeper; self.keys = keys
    }

    /// The projects that exist: the ones the user added, and the ones that only have chats.
    public var names: Set<String> { Set(store.added + engine.conversations.compactMap(\.project)) }

    /// Avoids also the projects whose chats are gone.
    public func slug(for title: String) -> String { ProjectName.slug(for: title, avoiding: names.union(store.all.keys)) }

    // MARK: Beginning

    /// A new project, with what new projects start with, then made ready where it lives.
    /// With a `folder` it is a light one, which starts by asking for everything.
    /// `look` gives it the name the user reads, and its icon. Returns the name it has on the disk.
    public func create(_ title: String, start: ProjectStart, repository url: String? = nil, folder: String? = nil,
                       look: (inout ProjectSettings) -> Void) -> String {
        let name = slug(for: title)
        if let folder { store.addLight(name, folder: folder) } else {
            store.change(name) { $0.take(start) }
            store.add(name)
        }
        store.change(name, look)
        if start.pins { store.pin(name, true) }
        if let url { store.change(name) { $0.repository = RepositoryLink(url: url) } }
        preparation = Task {
            await setup.prepareNew(name)
            guard await setup.isReady(afterPreparing: name) else { return }
            try? await applyStart(name)
            guard let url else { return }
            downloading.insert(name)
            await download(url, project: name)
            downloading.remove(name)
        }
        return name
    }

    /// Gives a new project its starting values. Tried when it is ready, and again
    /// before any command: until the package sites are closed, nothing runs.
    public func applyStart(_ project: String) async throws {
        if let t = starting[project] { return try await t.value }
        let s = store.settings(project)
        guard s.closesPackages || s.startsReading || !s.startingPacks.isEmpty else { return }
        let t = Task {
            if s.closesPackages {
                try await web.closePackages(in: project)
                store.change(project) { $0.closesPackages = false }
            }
            if s.startsReading {
                guard let m = try? await web.setWeb(.read, in: project) else { return }
                webModes[project] = m
                store.change(project) { $0.startsReading = false }
            }
            for p in s.startingPacks {
                guard (try? await web.add(p, in: project)) != nil else { return }
                store.change(project) { $0.startingPacks.removeAll { $0 == p } }
            }
        }
        starting[project] = t
        defer { starting[project] = nil }
        try await t.value
    }

    public func readWebMode(_ project: String) async {
        try? await applyStart(project)
        if let m = try? await places.web(in: project).mode { webModes[project] = m }
    }

    /// The user's choice comes after the starting one, and replaces it.
    public func setWebMode(_ m: WebMode, _ project: String) async throws {
        _ = try? await starting[project]?.value
        if store.settings(project).startsReading { store.change(project) { $0.startsReading = false } }
        webModes[project] = try await web.setWeb(m, in: project)
    }

    public func download(_ url: String, project: String) async {
        repositoryProblems[project] = nil
        do {
            let link = try await repository.start(RepositoryLink(url: url), project: project)
            store.change(project) { $0.repository = link }
        } catch { repositoryProblems[project] = error.localizedDescription }
    }

    // MARK: End

    /// Everything the app and the VM have of a project. The VM comes first: if it
    /// fails, the project is still there and the user can try again.
    /// Returns the chats that went with it.
    @discardableResult
    public func delete(_ project: String) async throws -> [UUID] {
        guard engine.isAtRest else { throw ChatError("The agent is working: wait for it to finish, or stop it") }
        guard !downloading.contains(project) else { throw ChatError("The code is still being downloaded: try again when it has finished") }
        guard !browser.isAdding(project) else { throw ChatError("The browser is being added: try again when it has finished") }
        onDelete?(project)
        await engine.settle()
        guard await engine.sessions.stopAll(in: { $0 == project }) else { throw ChatError("A program of the project does not stop") }
        try await setup.delete(project)
        engine.sessions.forget(project: project)
        browser.forget(project)
        try repository.forget(project)
        for d in store.settings(project).doors { try await doorKeeper.forget(d.id, in: project) }
        for k in store.settings(project).keys { try keys.remove(project: project, name: k.name) }
        let chats = engine.conversations.filter { $0.project == project }.map(\.id)
        for c in chats { engine.delete(c) }
        store.forget(project)
        repositoryProblems[project] = nil
        return chats
    }
}

/// The engine asks the projects through their life: what it answers is what the store holds now.
extension ProjectLife: ChatHost {
    public func confirmsEverything(in project: String) -> Bool { store.settings(project).confirmsEverything }
    public func lightFolder(of project: String) -> String? { store.settings(project).lightFolder }
    public func lacksBrowser(in project: String) async -> Bool { await browser.isMissing(project) }
    public func addBrowser(to project: String) async throws { try await browser.install(in: project) }
    public func doors(of project: String) -> [Door] { store.settings(project).doors }
    public func changeDoor(_ door: Door.ID, of project: String, _ change: (inout Door) -> Void) { store.changeDoor(door, of: project, change) }

    /// Before every command: it also puts the first rules of a new project in place, and until then nothing runs.
    public func keys(of project: String) async throws -> [KeyGrant] {
        try await applyStart(project)
        let wanted = store.settings(project).keys, keys = keys
        // macOS may ask the user, which must not block the window.
        return try await Task.detached { try wanted.map { KeyGrant(key: $0, value: try keys.value(project: project, name: $0.name)) } }.value
    }
}
