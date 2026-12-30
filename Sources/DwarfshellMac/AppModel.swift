import AppKit
import DwarfshellCore
import Observation
import UniformTypeIdentifiers

enum Appearance: String, CaseIterable {
    case system, light, dark
    /// Up to version 0.1 the choice was saved in Italian.
    init(saved s: String?) { self = Self(rawValue: s ?? "") ?? ["Chiaro": .light, "Scuro": .dark][s ?? ""] ?? .system }
    var label: LocalizedStringResource {
        switch self {
        case .system: "Same as Mac"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
    var native: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor @Observable
final class AppModel {
    let engine: ChatEngine
    let setup: WorkshopSetup
    /// The browser of the agent, project by project.
    let browser: BrowserSetup
    let workshop: Workshop
    /// Talks to the services of the projects, and keeps their tokens.
    let doorKeeper = DoorKeeper()
    let light: LightMode
    /// The two together: each project goes to its own.
    let places: Places
    let repository: Repository
    let space: SpaceMonitor
    let health: HealthMonitor
    /// The settings take the place of the chats while a page is open.
    private(set) var settingsPage: SettingsPage? { didSet { markSeen() } }
    @ObservationIgnored private var lastSettingsPage = SettingsPage.look
    let remote: RemoteHost
    /// Nil without a developer account: see build.sh.
    let cloud = CloudNotices()
    var notifiesPhones: Bool { didSet { defaults.set(notifiesPhones, forKey: "notifiesPhones") } }
    private(set) var repositoryProblems: [String: String] = [:]
    /// The first steps take the place of the whole window.
    private(set) var welcomePage: WelcomePage? { didSet { markSeen() } }
    /// The first steps of a new Mac, not those opened again from the Help menu: the window follows them.
    private(set) var welcomeIsFirst = false
    private(set) var setupStatus = SetupStatus()
    private var showsChat: Bool { settingsPage == nil && welcomePage == nil }
    /// Set when the user wants a project as soon as the first steps end.
    var namesFirstProject = false
    var selection: UUID? { didSet { defaults.set(selection?.uuidString, forKey: "openChat"); settingsPage = nil; if welcomePage != nil { endWelcome() } } }
    /// Chats that got an answer while the user was looking elsewhere.
    private(set) var unread: Set<UUID> { didSet { defaults.set(unread.map(\.uuidString), forKey: "unread") } }
    var draft = ""
    /// The request whose recap is in the panel. Nil means the latest.
    var recapShown: Message.ID?
    /// The panel on the right, with everything about the project of the chat.
    var showsPanel = UserDefaults.standard.object(forKey: "showsActivity") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsPanel, forKey: "showsActivity") }
    }
    private var panelSection = ProjectSection(rawValue: UserDefaults.standard.string(forKey: "panelSection") ?? "") ?? .activity {
        didSet { UserDefaults.standard.set(panelSection.rawValue, forKey: "panelSection") }
    }
    /// The one to show first among the programs.
    var shownProgram: Sessions.Session.ID?
    /// Projects whose browser is in a window of its own.
    var detachedBrowsers: Set<String> = []
    /// Counts the texts that replies put in the message box, which then takes the keyboard.
    private(set) var proposals = 0
    @ObservationIgnored private var pictures: [String: PlainPNG] = [:]
    @ObservationIgnored private var filesWorks: [String: FilesWork] = [:]
    @ObservationIgnored private var repositoryWorks: [String: RepositoryWork] = [:]
    @ObservationIgnored private var doorSetups: [String: DoorSetup] = [:]
    let dictation = Dictation()
    let downloader = ModelDownloader()
    let lima: LimaInstaller
    /// The project whose chats fill the sidebar.
    var openProject: String? { didSet { defaults.set(openProject, forKey: "openProject") } }
    var attachments: [Attachment] = []

    var folder: String { didSet { defaults.set(folder, forKey: "folder") } }
    var context: Int { didSet { defaults.set(context, forKey: "context") } }
    var mtp: Bool { didSet { defaults.set(mtp, forKey: "mtp") } }
    /// What ds4 changes in how it runs the model, for every chat. Like the context, it holds from the next start of the model.
    var tuning: ModelTuning { didSet { defaults.set(try? JSONEncoder().encode(tuning), forKey: "modelTuning") } }
    /// The model that each file turned out to be, once ds4 has loaded it: needed before the next start.
    private var knownModels: [String: String] { didSet { defaults.set(knownModels, forKey: "knownModels") } }
    /// "Apply" was pressed while the agent worked: the model restarts when it has finished.
    private(set) var appliesAtRest = false
    @ObservationIgnored private var applying: Task<Void, Never>?
    /// How new chats start. The empty chat on screen follows, unless it has a level of its own.
    var newEffort: Effort {
        didSet {
            defaults.set(newEffort.rawValue, forKey: "effort")
            if let current, current.messages.isEmpty, current.effort == oldValue { engine.setEffort(newEffort, for: current.id) }
        }
    }

    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance"); NSApp.appearance = appearance.native } }
    var newProject: ProjectStart { didSet { defaults.set(try? JSONEncoder().encode(newProject), forKey: "newProject") } }
    var commandsPerRequest: Int { didSet { defaults.set(commandsPerRequest, forKey: "commandsPerRequest"); engine.commandsPerRequest = commandsPerRequest } }

    var notifiesQuestions: Bool { didSet { defaults.set(notifiesQuestions, forKey: "notifiesQuestions") } }
    var notifiesEnd: Bool { didSet { defaults.set(notifiesEnd, forKey: "notifiesEnd") } }
    /// Off until the user wants it.
    var allowsPhones: Bool { didSet { defaults.set(allowsPhones, forKey: "allowsPhones"); applyRemote() } }
    var staysAwake: Bool { didSet { defaults.set(staysAwake, forKey: "staysAwake"); applyRemote() } }
    @ObservationIgnored var awake: (any NSObjectProtocol)?
    /// A chat has nothing more to do.
    @ObservationIgnored var onFinished: ((UUID) -> Void)?
    @ObservationIgnored var onFinishedForPhones: ((UUID) -> Void)?
    /// Minutes without use before the model leaves the memory. 0: never.
    var unloadAfter: Double { didSet { defaults.set(unloadAfter, forKey: "unloadAfter"); idle.limit = Self.limit(unloadAfter); idle.used() } }
    /// The model left the memory by itself, and comes back by itself.
    private(set) var isResting = false
    @ObservationIgnored private var idle: IdleTimer
    @ObservationIgnored private var leaving: Task<Void, Never>?

    private var addedProjects: [String] { didSet { defaults.set(addedProjects, forKey: "projects") } }

    private var projectSettings: [String: ProjectSettings] {
        didSet { defaults.set(try? JSONEncoder().encode(projectSettings), forKey: "projectSettings") }
    }

    @ObservationIgnored private let defaults = UserDefaults.standard
    #if SHOTS
    // The pictures of the documentation are made with data of their own: see Shots.swift.
    @ObservationIgnored private let support = Shots.work.appending(path: "data")
    @ObservationIgnored private let caches = Shots.work.appending(path: "caches")
    #else
    @ObservationIgnored private let support = URL.applicationSupportDirectory.appending(path: "Dwarfshell")
    @ObservationIgnored private let caches = URL.cachesDirectory.appending(path: "Dwarfshell/Light")
    #endif

    init() {
        defaults.register(defaults: ["context": 32_768, "mtp": true, "newAllowsPackages": true, "commandsPerRequest": 25, "unloadAfter": 5, "notifiesQuestions": true, "notifiesEnd": true, "notifiesPhones": true])
        folder = defaults.string(forKey: "folder") ?? Self.findFolder() ?? ""
        context = defaults.integer(forKey: "context")
        mtp = defaults.bool(forKey: "mtp")
        tuning = defaults.data(forKey: "modelTuning").flatMap { try? JSONDecoder().decode(ModelTuning.self, from: $0) } ?? ModelTuning()
        knownModels = defaults.dictionary(forKey: "knownModels") as? [String: String] ?? [:]
        newEffort = Effort(rawValue: defaults.string(forKey: "effort") ?? "") ?? .low
        appearance = Appearance(saved: defaults.string(forKey: "appearance"))
        if let d = defaults.data(forKey: "newProject"), let s = try? JSONDecoder().decode(ProjectStart.self, from: d) { newProject = s } else {
            // Up to version 0.15 there were only these two.
            var s = ProjectStart()
            s.confirmsEverything = defaults.bool(forKey: "newConfirmsEverything")
            s.allowsPackages = defaults.bool(forKey: "newAllowsPackages")
            newProject = s
        }
        commandsPerRequest = max(1, defaults.integer(forKey: "commandsPerRequest"))
        notifiesQuestions = defaults.bool(forKey: "notifiesQuestions")
        notifiesEnd = defaults.bool(forKey: "notifiesEnd")
        allowsPhones = defaults.bool(forKey: "allowsPhones")
        notifiesPhones = defaults.bool(forKey: "notifiesPhones")
        staysAwake = defaults.bool(forKey: "staysAwake")
        remote = RemoteHost(folder: support)
        let minutes = defaults.double(forKey: "unloadAfter")
        unloadAfter = minutes
        idle = IdleTimer(limit: Self.limit(minutes))
        addedProjects = defaults.stringArray(forKey: "projects") ?? []
        let settings = defaults.data(forKey: "projectSettings").flatMap { try? JSONDecoder().decode([String: ProjectSettings].self, from: $0) } ?? [:]
        projectSettings = settings
        pinned = defaults.stringArray(forKey: "pinned")
            ?? settings.compactMap { p, s in s.favoriteSince.map { (p, $0) } }.sorted { $0.1 < $1.1 }.map(\.0)
        unread = Set((defaults.stringArray(forKey: "unread") ?? []).compactMap(UUID.init))
        lima = LimaInstaller(support: support)
        workshop = Workshop(places: LimaInstaller.places(in: support), scripts: Bundle.main.resourceURL!.appending(path: "workshop"))
        light = LightMode(support: support.appending(path: "Light"), caches: caches)
        for (p, s) in settings { light.set(s.lightFolder, for: p) }
        places = Places(workshop: workshop, light: light)
        setup = WorkshopSetup(places)
        browser = BrowserSetup(workshop)
        space = SpaceMonitor(workshop)
        health = HealthMonitor(workshop)
        repository = Repository(workshop: workshop, folder: support.appending(path: "Repositories"))
        do {
            engine = ChatEngine(store: try ConversationStore(folder: support.appending(path: "Conversations")), runner: places)
        } catch {
            fatalError("Cannot create the conversations folder: \(error)")
        }
        engine.commandsPerRequest = commandsPerRequest
        engine.confirmsEverything = { [weak self] in self?.settings($0).confirmsEverything ?? true }
        engine.lightFolder = { [weak self] in self?.settings($0).lightFolder }
        engine.lacksBrowser = { [weak self] in await self?.browser.isMissing($0) ?? false }
        engine.addBrowser = { [weak self] in try await self?.browser.install(in: $0) }
        engine.doorKeeper = doorKeeper
        engine.doors = { [weak self] in self?.settings($0).doors ?? [] }
        engine.changeDoor = { [weak self] project, door, f in
            guard let self, var d = self.settings(project).doors.first(where: { $0.id == door }) else { return }
            let old = d
            f(&d)
            if d != old { self.change(project) { s in if let i = s.doors.firstIndex(where: { $0.id == door }) { s.doors[i] = d } } }
        }
        engine.keys = { [weak self] project in
            guard let self else { return [] }
            try await self.applyStart(project)
            let wanted = await self.settings(project).keys
            // macOS may ask the user, which must not block the window.
            return try await Task.detached { try wanted.map { KeyGrant(key: $0, value: try KeyStore().value(project: project, name: $0.name)) } }.value
        }
        unread.formIntersection(engine.conversations.map(\.id))
        let pump = engine.server.onReady
        engine.server.onReady = { [weak self] in self?.learnModel(); pump?() }
        engine.onAnswer = { [weak self] id in
            guard let self else { return }
            if !self.engine.queue.contains(where: { $0.conversation == id }) { self.onFinished?(id); self.onFinishedForPhones?(id) }
            guard !(NSApp.isActive && self.selection == id && self.showsChat) else { return }
            self.unread.insert(id)
        }
        downloader.onDone = { [weak self] in
            guard let self else { return }
            self.readSetup()
            if self.setupStatus.canChat { self.start() }
        }
        // As the user left it. An empty chat is not kept: a new one takes its place.
        let lastChat = defaults.string(forKey: "openChat").flatMap(UUID.init), lastProject = defaults.string(forKey: "openProject")
        if let lastProject, projects.contains(lastProject) { openProject = lastProject }
        if let c = engine.conversation(lastChat), !c.messages.isEmpty { selection = c.id } else { newChat() }
        // Who already has chats knows the app: the Help menu shows the first steps again.
        let isNew = defaults.object(forKey: "welcomed") == nil ? listed.isEmpty : !defaults.bool(forKey: "welcomed")
        if isNew { welcomeIsFirst = true; welcomePage = .why } else if engineFolder == nil || lacksModel { welcomePage = .engine }
    }

    /// Look for a ds4 checkout next to any folder that contains the app, then where the first steps put it.
    private static func findFolder() -> String? {
        var u = Bundle.main.bundleURL
        while u.path != "/" {
            u.deleteLastPathComponent()
            let f = u.appending(path: "ds4")
            if isUseful(f) { return f.path }
        }
        let f = stack.appending(path: "ds4")
        return isUseful(f) ? f.path : nil
    }

    private static func hasServer(_ f: URL) -> Bool { FileManager.default.isExecutableFile(atPath: f.appending(path: "ds4-server").path) }

    /// Next to the ds4 that comes with the app, another one is worth it only for its model.
    private static func isUseful(_ f: URL) -> Bool { hasServer(f) && (included == nil || SetupStatus.modelBytes(in: f) > 0) }

    /// The ds4 inside the app. Nil if the app was built without it.
    static let included: URL? = {
        let f = Bundle.main.resourceURL!.appending(path: "ds4")
        return hasServer(f) ? f : nil
    }()

    /// A folder that the user chose wins, as long as ds4 is there.
    var usesIncluded: Bool { Self.included != nil && (folder.isEmpty || !Self.hasServer(URL(filePath: folder))) }
    var engineFolder: URL? { usesIncluded ? Self.included : folder.isEmpty ? nil : URL(filePath: folder) }
    /// Where the model is, or will be. The app itself cannot hold it: an update replaces the app.
    var modelFolder: URL {
        usesIncluded ? support.appending(path: "Model") : folder.isEmpty ? Self.stack.appending(path: "ds4") : URL(filePath: folder)
    }
    private var lacksModel: Bool { usesIncluded && SetupStatus.modelBytes(in: modelFolder) == 0 }

    func useIncluded() { folder = ""; readSetup(); restart() }

    /// Where the first steps put ds4: next to the code of the app, or in the folder that the guide names.
    static let stack: URL = {
        var u = Bundle.main.bundleURL
        while u.path != "/" {
            u.deleteLastPathComponent()
            if FileManager.default.fileExists(atPath: u.appending(path: "Sources/DwarfshellMac").path) { return u.deletingLastPathComponent() }
        }
        return URL.homeDirectory.appending(path: "ds4-stack")
    }()

    /// The chat on screen is read, if the app is in front.
    func markSeen() {
        guard showsChat, let selection, unread.contains(selection), NSApp?.isActive == true else { return }
        unread.remove(selection)
    }

    // MARK: First steps

    func openWelcome(_ page: WelcomePage = .why) {
        dictation.stop()
        settingsPage = nil
        welcomePage = page
    }

    func endWelcome(namingProject: Bool = false) {
        defaults.set(true, forKey: "welcomed")
        welcomePage = nil
        welcomeIsFirst = false
        namesFirstProject = namingProject
        if notifiesQuestions || notifiesEnd { Task { await Notifier.askPermission() } }
    }

    /// Looks again at what is installed. The model starts by itself as soon as it can.
    func checkSetup() {
        let had = setupStatus.canChat
        lookAtSetup()
        if !had, setupStatus.canChat, !isResting { start() }
    }

    /// Takes a ds4 that has just appeared, unless the current one works.
    private func adoptFolder() {
        // With a ds4 of its own the app does not look for others after a choice.
        if Self.included != nil, defaults.object(forKey: "folder") != nil { return }
        if !FileManager.default.isExecutableFile(atPath: folder + "/ds4-server"), let f = Self.findFolder() { folder = f }
    }

    private func readSetup() {
        let s = SetupStatus.read(folder: engineFolder ?? modelFolder, model: modelFolder, limactl: workshop.limactl)
        if s != setupStatus { setupStatus = s }
    }

    /// Looks at the files, and starts nothing.
    func lookAtSetup() { adoptFolder(); readSetup() }

    /// Then the projects that waited for Lima look again.
    func installLima() async {
        await lima.install()
        await checkHealth()
        if setupStatus.hasLima { for p in isolatedProjects { await setup.refresh(p) } }
    }

    /// From the first steps: Lima if it is missing, then the virtual machine, with no project yet.
    func prepareVM() async {
        if !setupStatus.hasLima {
            guard LimaInstaller.isSupported else { return }
            await lima.install()
            lookAtSetup()
            guard setupStatus.hasLima else { return }
        }
        let w = workshop
        setup.prepareVM { try await w.prepareVM(progress: $0) }
    }

    func hasVM() async -> Bool { let s = await workshop.vmState(); return s == .on || s == .off }

    func checkHealth() async { lookAtSetup(); await health.check(isolatedProjects) }

    /// What stops something from working. What rests, or was never set up, is not counted.
    var faults: Int {
        var n = health.faults(needed: !isolatedProjects.isEmpty)
        if !setupStatus.canChat { n += downloader.isBusy ? 0 : 1 } else if case .failed = engine.server.state { n += 1 }
        if case .failed = remote.status { n += 1 }
        return n
    }

    var healthSummary: String {
        HealthSummary.text(app: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?", system: ProcessInfo.processInfo.operatingSystemVersion,
                           setup: setupStatus, server: engine.server.state, vm: health.vm, projects: Array(health.projects.values), phones: remote.phones.count)
    }

    /// During the first steps something may still be missing: it is not an error yet.
    func launch() {
        light.begin()
        if welcomePage != nil { adoptFolder() }
        readSetup()
        if welcomePage == nil || setupStatus.canChat { start() }
    }

    // MARK: Settings

    /// Without a page, the last one the user saw.
    func openSettings(_ page: SettingsPage? = nil) {
        if settingsPage == nil { dictation.stop() }
        if welcomePage != nil { endWelcome() }
        lastSettingsPage = page ?? lastSettingsPage
        settingsPage = lastSettingsPage
    }

    /// Back to the chat and the project of before: they never changed.
    func closeSettings() { settingsPage = nil }

    var iconState: IconState {
        IconState(server: engine.server.state, activity: engine.activity, waiting: engine.waitsForUser, unread: !unread.isEmpty)
    }

    // MARK: Model

    func start() {
        isResting = false
        idle.used()
        guard let config else { openWelcome(.engine); return }
        engine.server.start(config)
    }

    /// What the model would start with now.
    private var config: ServerConfig? {
        guard let engineFolder, !lacksModel else { return nil }
        return ServerConfig(folder: modelFolder, engine: engineFolder, context: context, mtp: mtp,
                            cache: support.appending(path: "Cache"), tuning: tuning.arguments(for: modelName))
    }

    /// The file of the model, to remember which model it is.
    private var modelKey: String {
        let f = modelFolder.appending(path: "ds4flash.gguf").resolvingSymlinksInPath()
        return "\(f.path) \(ModelTuning.bytes(f.path) ?? 0)"
    }

    /// As ds4 names it. Nil until it has been loaded once.
    var modelName: String? { knownModels[modelKey] }

    /// ds4 has loaded it and said which model it is.
    func learnModel() {
        guard case .ready = engine.server.state, let name = engine.server.model, knownModels[modelKey] != name else { return }
        knownModels[modelKey] = name
    }

    /// The settings of the model differ from those it runs with.
    var needsApply: Bool {
        guard let now = engine.server.config, engine.server.state != .stopped || isResting else { return false }
        return config.map { $0 != now } ?? false
    }

    /// Never stops the agent: the model restarts with the new settings as soon as nothing is under way.
    func apply() {
        guard applying == nil else { return }
        applying = Task {
            while !Task.isCancelled, !(engine.isAtRest && engine.recaps.isEmpty && engine.activity == .idle) {
                appliesAtRest = true
                try? await Task.sleep(for: .milliseconds(300))
            }
            appliesAtRest = false; applying = nil
            guard !Task.isCancelled else { return }
            await engine.server.stop()
            start()
        }
    }

    func cancelApply() { applying?.cancel(); applying = nil; appliesAtRest = false }

    /// At once, stopping what is under way: for when the model does not answer.
    func restart() {
        cancelApply()
        engine.stop()
        Task { await engine.server.stop(); start() }
    }

    func chooseSteeringFile() {
        let p = NSOpenPanel()
        p.canChooseDirectories = false
        p.allowsMultipleSelection = false
        p.message = String(localized: "Choose a file of directions (.f32) made for the model you use")
        if p.runModal() == .OK, let u = p.url { tuning.steeringFile = u.path }
    }

    private static func limit(_ minutes: Double) -> Duration? { minutes > 0 ? .seconds(minutes * 60) : nil }

    /// Frees the memory when nobody uses the app. Runs as long as the app does.
    func watchIdle() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: min(.seconds(15), (Self.limit(unloadAfter) ?? .seconds(60)) / 4), tolerance: .seconds(2))
            let busy = engine.activity != .idle || !engine.queue.isEmpty || !engine.recaps.isEmpty || dictation.state != .idle
            guard case .ready = engine.server.state, idle.isOver(busy: busy) else { continue }
            isResting = true
            leaving = Task { await engine.server.stop() }
        }
    }

    /// The user is here: if the model was resting, it comes back.
    func used() {
        idle.used()
        guard isResting else { return }
        isResting = false
        Task {
            await leaving?.value
            // Something else may have been asked in the meantime.
            if engine.server.state == .stopped { start() }
        }
    }

    /// Asked for by the user, so it also brings the model back.
    func recap(_ request: Message.ID, in chat: UUID) {
        used()
        engine.recap(request, in: chat)
    }

    func unload() {
        isResting = false
        engine.stop()
        Task { await engine.server.stop() }
    }

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.message = String(localized: "Choose the folder that contains ds4-server")
        guard p.runModal() == .OK, let u = p.url else { return }
        folder = u.path
        readSetup()
        if welcomePage == nil || setupStatus.canChat { restart() }
    }

    // MARK: Chats

    var current: Conversation? { engine.conversation(selection) }

    /// Reuse an empty chat instead of piling them up.
    func newChat() {
        if let c = engine.conversations.first(where: \.messages.isEmpty),
           !engine.queue.contains(where: { $0.conversation == c.id }) {
            engine.delete(c.id)
        }
        selection = engine.newConversation(effort: newEffort)
        if let openProject { setProject(openProject) }
    }

    func newChat(in project: String) {
        openProject = project
        newChat()
    }

    func delete(_ id: UUID) {
        engine.delete(id)
        unread.remove(id)
        if selection == id { newChat() }
    }

    /// Only for the open chat: how the new ones start is in the settings.
    func setEffort(_ e: Effort) {
        if let selection { engine.setEffort(e, for: selection) }
    }

    var projects: [String] { Set(addedProjects + engine.conversations.compactMap(\.project)).sorted { title($0).localizedStandardCompare(title($1)) == .orderedAscending } }

    func isLight(_ project: String) -> Bool { settings(project).lightFolder != nil }
    /// The ones that need the VM.
    var isolatedProjects: [String] { projects.filter { !isLight($0) } }

    /// Checks a folder for a light project. The `project` that already has one may keep it.
    func checkFolder(_ u: URL, for project: String? = nil) throws -> LightFolder {
        try LightFolder(u, kept: [Bundle.main.bundleURL, support, modelFolder] + (engineFolder.map { [$0] } ?? []),
                        others: Dictionary(projectSettings.compactMap { p, s in p == project ? nil : s.lightFolder.map { ($0, p) } }) { a, _ in a })
    }

    /// Nil when the user changes their mind.
    func askFolder(from start: URL? = nil) -> URL? {
        let p = NSOpenPanel()
        if let start { p.directoryURL = start }
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        p.message = String(localized: "The agent will be able to read, change and delete everything in this folder")
        p.prompt = String(localized: "Choose")
        return p.runModal() == .OK ? p.url : nil
    }

    /// When the user has moved it in the Finder.
    func changeFolder(of project: String) {
        guard engine.isAtRest, let old = settings(project).lightFolder, let u = askFolder() else { return }
        do {
            let new = try checkFolder(u, for: project).path
            // They are fenced in the old folder.
            Task { await engine.sessions.stopAll(in: { $0 == project }) }
            change(project) { $0.lightFolder = new }
            light.set(new, for: project)
            engine.moveFolder(of: project, from: old, to: new)
            Task { await setup.refresh(project) }
        } catch let e as LightFolderProblem { engine.alert = [e.title { look($0).title }, e.why, e.advice].joined(separator: "\n\n") }
        catch { engine.alert = error.localizedDescription }
    }

    /// On top of the sidebar, in the order the user gave them.
    private(set) var pinned: [String] { didSet { defaults.set(pinned, forKey: "pinned") } }

    func pin(_ project: String, _ on: Bool) {
        pinned.removeAll { $0 == project }
        if on { pinned.append(project) }
    }
    func pin(_ project: String, at i: Int) { pinned.move(project, to: i) }
    /// Also one that is not pinned yet.
    func pin(_ project: String, droppedAt i: Int) { pinned.place(project, at: i) }

    func showAllChats() { openProject = nil; closeSettings() }

    /// Goes straight to the latest chat of the project.
    func open(_ project: String) {
        openProject = project
        if let c = engine.conversations.filter({ $0.project == project && !$0.messages.isEmpty }).max(by: { $0.updatedAt < $1.updatedAt }) {
            selection = c.id
        } else { newChat() }
    }

    /// Shows a chat wherever it is.
    func show(_ id: UUID) {
        guard let c = engine.conversation(id) else { return }
        if openProject != nil, openProject != c.project { openProject = c.project }
        selection = id
    }

    /// The chats in the sidebar, latest first. One without messages is "Nuova chat".
    var listed: [Conversation] {
        engine.conversations.filter { !$0.messages.isEmpty && (openProject == nil || $0.project == openProject) }.sorted { $0.updatedAt > $1.updatedAt }
    }

    func step(_ by: Int) {
        closeSettings()
        let l = listed
        guard let i = l.firstIndex(where: { $0.id == selection }) else { selection = l.first?.id; return }
        if l.indices.contains(i + by) { selection = l[i + by].id }
    }

    func settings(_ project: String) -> ProjectSettings { projectSettings[project] ?? ProjectSettings() }
    func look(_ project: String) -> ProjectLook { settings(project).look(project) }
    func title(_ project: String) -> String { settings(project).title ?? project }
    /// Two projects with the same name would be hard to tell apart.
    func isTaken(_ title: String, except project: String? = nil) -> Bool {
        projects.contains { $0 != project && self.title($0).localizedCaseInsensitiveCompare(title) == .orderedSame }
    }
    /// What the sidebar is changing the look of.
    var customizing: ChosenProject?
    /// What the user has asked to delete, before the confirmation.
    var deletingProject: ChosenProject?
    /// Avoids also the projects whose chats are gone.
    func slug(for title: String) -> String { ProjectName.slug(for: title, avoiding: Set(projects).union(projectSettings.keys)) }
    func change(_ project: String, _ f: (inout ProjectSettings) -> Void) { f(&projectSettings[project, default: ProjectSettings()]) }

    func answer(_ r: SiteRequest, _ a: SiteRequest.Answer) {
        // It may have gone away while the user was clicking.
        guard engine.siteRequests.contains(r) else { return }
        let chat = engine.conversations.first { $0.id == engine.proposal?.conversation }
        change(r.project) { $0.learn(r, a, message: chat?.messages.last(where: \.isRequest)?.id) }
        engine.answer(r.id, a)
    }

    /// What the guardian says about each project's web.
    private(set) var webModes: [String: WebMode] = [:]

    func readWebMode(_ project: String) async {
        try? await applyStart(project)
        if let m = try? await places.web(in: project).mode { webModes[project] = m }
    }

    func setWebMode(_ m: WebMode, _ project: String) async {
        guard m != .open || settings(project).doors.isEmpty else {
            engine.alert = String(localized: "This project has doors: with the open web, what the agent reads in a service could leave without a question. Close the doors first, or choose a safer web.")
            return
        }
        // The user's choice comes after the starting one, and replaces it.
        _ = try? await starting[project]?.value
        if settings(project).startsReading { change(project) { $0.startsReading = false } }
        do { webModes[project] = try await workshop.setWeb(m, in: project) } catch {
            engine.alert = error.localizedDescription
            await readWebMode(project)
        }
    }

    @ObservationIgnored private var starting: [String: Task<Void, Error>] = [:]

    /// Gives a new project its starting values. Tried when it is ready, and again
    /// before any command: until the package sites are closed, nothing runs.
    private func applyStart(_ project: String) async throws {
        if let t = starting[project] { return try await t.value }
        let s = settings(project)
        guard s.closesPackages || s.startsReading || !s.startingPacks.isEmpty else { return }
        let t = Task {
            if s.closesPackages {
                try await workshop.closePackages(in: project)
                change(project) { $0.closesPackages = false }
            }
            if s.startsReading {
                guard let m = try? await workshop.setWeb(.read, in: project) else { return }
                webModes[project] = m
                change(project) { $0.startsReading = false }
            }
            for p in s.startingPacks {
                guard (try? await workshop.add(p, in: project)) != nil else { return }
                change(project) { $0.startingPacks.removeAll { $0 == p } }
            }
        }
        starting[project] = t
        defer { starting[project] = nil }
        try await t.value
    }

    // MARK: The panel of the project

    /// A light project does not have them all: there the panel falls back, and remembers the choice for the others.
    func section(of project: String) -> ProjectSection {
        ProjectSection.groups(isLight: isLight(project)).joined().contains(panelSection) ? panelSection : .activity
    }

    /// Opens the panel, if it is closed.
    func show(_ s: ProjectSection, program: Sessions.Session.ID? = nil) {
        if let program { shownProgram = program }
        panelSection = s
        showsPanel = true
    }

    func filesWork(_ project: String) -> FilesWork {
        if let w = filesWorks[project] { return w }
        let w = FilesWork(workshop, project) { [weak self] in self?.settings(project).lightFolder }
        filesWorks[project] = w
        return w
    }
    // MARK: What a reply asks to show

    /// A file named in a reply: in the panel, with its folders open, chosen.
    func reveal(_ path: String, in project: String) {
        show(.files)
        filesWork(project).reveal(path)
    }

    /// A session named in a reply. Nil if the project never had one of that name.
    func program(_ name: String, in project: String) -> Sessions.Session? {
        engine.sessions.on(project).last { $0.name == name } ?? engine.sessions.of(project).last { $0.name == name }
    }

    /// A reply proposed it. It goes after what the user was writing, and only they send it.
    func propose(_ text: String) {
        draft = [draft.trimmingCharacters(in: .whitespacesAndNewlines), text].filter { !$0.isEmpty }.joined(separator: "\n")
        proposals += 1
    }

    /// A picture among the files of a project, read again each time: the agent may have changed it.
    /// Only the plain kind of PNG, which the app reads by itself: the file is the agent's.
    func picture(_ path: String, in project: String) async -> PlainPNG? {
        let key = project + "\u{0}" + path, folder = settings(project).lightFolder, workshop = workshop
        let image = await Task.detached { () -> PlainPNG? in
            let limit = 9 << 20
            let data = if let folder { LightFiles.read(folder, path, limit: limit) } else { await workshop.read(path, in: project, limit: limit) }
            return data.flatMap { PlainPNG($0) }
        }.value
        // Each can be 16 MB once read. Those on screen are read again when needed.
        if pictures.count >= 8, pictures[key] == nil { pictures.removeAll() }
        pictures[key] = image
        return image
    }
    /// The one read last, to show meanwhile.
    func knownPicture(_ path: String, in project: String) -> PlainPNG? { pictures[project + "\u{0}" + path] }

    func repositoryWork(_ project: String) -> RepositoryWork {
        if let w = repositoryWorks[project] { return w }
        let w = RepositoryWork(self, project)
        repositoryWorks[project] = w
        return w
    }
    /// A sign-in goes on in the browser of the user, whatever the panel shows meanwhile.
    func doorSetup(_ project: String) -> DoorSetup {
        if let s = doorSetups[project] { return s }
        let s = DoorSetup(self, project)
        doorSetups[project] = s
        return s
    }

    func setKey(_ k: ProjectKey, value: String, project: String) throws {
        try KeyStore().set(value, project: project, name: k.name)
        change(project) { $0.keys = ($0.keys.filter { $0.name != k.name } + [k]).sorted { $0.name < $1.name } }
    }

    func removeKey(_ k: ProjectKey, project: String) throws {
        try KeyStore().remove(project: project, name: k.name)
        change(project) { $0.keys.removeAll { $0.name == k.name } }
    }

    func restore(_ snapshot: String, project: String) {
        guard let c = current?.project == project ? selection : engine.conversations.first(where: { $0.project == project })?.id else { return }
        engine.restore(snapshot, project: project, from: c)
    }

    func setProject(_ name: String?) {
        guard let selection else { return }
        if let name {
            guard ProjectName.isValid(name) else { return }
            if !projects.contains(name) {
                change(name) { $0.take(newProject) }
            }
            if !addedProjects.contains(name) { addedProjects.append(name) }
        }
        engine.setProject(name, for: selection)
        if openProject != nil, openProject != name { openProject = name }
    }

    /// `opens` when the user is not already choosing a project for a new chat.
    /// With a `folder` it is a light one.
    func createProject(_ look: ProjectLook, repository url: String? = nil, folder: LightFolder? = nil, opens: Bool = false) {
        guard !look.cleanTitle.isEmpty else { return }
        // A chat that has started keeps its project.
        if current?.messages.isEmpty != true { newChat() }
        let name = slug(for: look.cleanTitle)
        if let folder {
            projectSettings[name] = .light(folder.path)
            light.set(folder.path, for: name)
            addedProjects.append(name)
        }
        setProject(name)
        change(name) { $0.take(look) }
        if newProject.pins { pin(name, true) }
        if opens { openProject = name }
        if let url { change(name) { $0.repository = RepositoryLink(url: url) } }
        Task {
            await setup.prepareNew(name)
            guard await setup.isReady(afterPreparing: name) else { return }
            try? await applyStart(name)
            guard let url else { return }
            downloading.insert(name)
            await download(url, project: name)
            downloading.remove(name)
        }
    }

    /// Everything the app and the VM have of a project. The VM comes first: if it
    /// fails, the project is still there and the user can try again.
    func deleteProject(_ project: String) async throws {
        guard engine.isAtRest else { throw ChatError("The agent is working: wait for it to finish, or stop it") }
        guard !downloading.contains(project) else { throw ChatError("The code is still being downloaded: try again when it has finished") }
        guard !browser.isAdding(project) else { throw ChatError("The browser is being added: try again when it has finished") }
        filesWorks.removeValue(forKey: project)?.cancel()
        doorSetups.removeValue(forKey: project)?.cancel()
        repositoryWorks[project] = nil
        await engine.settle()
        guard await engine.sessions.stopAll(in: { $0 == project }) else { throw ChatError("A program of the project does not stop") }
        try await setup.delete(project)
        engine.sessions.forget(project: project)
        browser.forget(project)
        try repository.forget(project)
        for d in settings(project).doors { try await doorKeeper.forget(d.id, in: project) }
        for k in settings(project).keys { try KeyStore().remove(project: project, name: k.name) }
        for c in engine.conversations where c.project == project { engine.delete(c.id); unread.remove(c.id) }
        addedProjects.removeAll { $0 == project }
        projectSettings[project] = nil
        light.set(nil, for: project)
        pin(project, false)
        repositoryProblems[project] = nil
        if openProject == project { openProject = nil }
        if current == nil { newChat() }
    }

    /// May restart the VM, so nothing may be at work in any project.
    func resizeSpace(to new: SpaceSize) async throws {
        guard engine.isAtRest else { throw ChatError("The agent is working: wait for it to finish, or stop it") }
        guard downloading.isEmpty else { throw ChatError("The code is still being downloaded: try again when it has finished") }
        guard !browser.isAdding else { throw ChatError("The browser is being added: try again when it has finished") }
        await engine.settle()
        guard await engine.sessions.stopAll(in: { !self.isLight($0) }) else { throw ChatError("A program of the project does not stop") }
        guard await Workshop.isQuiet(), engine.isAtRest else { throw ChatError("A project is being used: try again when it has finished") }
        defer { Task { await space.measure() } }
        try await setup.hold { try await space.resize(to: new) }
    }

    /// Bytes of the model in the ds4 folder, or 0.
    var modelBytes: Int { SetupStatus.modelBytes(in: URL(filePath: folder)) }

    /// Projects whose code is on its way.
    private(set) var downloading: Set<String> = []

    func download(_ url: String, project: String) async {
        repositoryProblems[project] = nil
        do {
            let link = try await repository.start(RepositoryLink(url: url), project: project)
            change(project) { $0.repository = link }
        } catch { repositoryProblems[project] = error.localizedDescription }
    }

    /// While the agent works on this chat it reads the message before its next step; `later`, when it has finished.
    func send(later: Bool = false) {
        guard let selection else { return }
        dictation.cancel()
        engine.send(draft, attachments: attachments, to: selection, later: later)
        draft = ""
        attachments = []
    }

    /// Something is written that could go with a no.
    var hasDraft: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty }

    /// A no to what the agent asks, with what is written as what to do instead.
    func declineAndCorrect(_ p: ChatEngine.Proposal) {
        guard hasDraft, p.conversation == selection else { return }
        dictation.cancel()
        engine.refuse(p.id, correcting: draft, attachments: attachments)
        draft = ""
        attachments = []
    }

    func editQueued(_ id: UUID) {
        guard let q = engine.unqueue(id) else { return }
        draft = [q.text, draft].filter { !$0.isEmpty }.joined(separator: "\n")
        attachments = q.attachments + attachments
    }

    // MARK: Attachments

    func chooseFiles() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        if p.runModal() == .OK { attach(p.urls) }
    }

    func attach(_ urls: [URL]) {
        for u in urls {
            do { attachments.append(try load(u)) }
            catch { engine.alert = "\(u.lastPathComponent): \(error.localizedDescription)" }
        }
    }

    private func load(_ u: URL) throws -> Attachment {
        let name = u.lastPathComponent
        if UTType(filenameExtension: u.pathExtension)?.conforms(to: .image) == true {
            guard let i = NSImage(contentsOf: u), let a = Self.encode(i, name: name)
            else { throw ChatError("the image cannot be read") }
            return a
        }
        // ds4-agent also bounds what a single read can add to the context.
        let limit = min(128 * 1024, context * 3 / 2)
        let size = try u.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= limit else {
            throw ChatError("the file is \(size / 1024) KB; with this context the maximum is \(limit / 1024) KB")
        }
        guard let s = String(data: try Data(contentsOf: u), encoding: .utf8), !s.contains("\0")
        else { throw ChatError("it is neither a UTF-8 text file nor an image") }
        return Attachment(name: name, text: s)
    }

    /// The encoder reads 28 pixel squares: 1120 pixels cost at most 1600 tokens.
    private static func encode(_ image: NSImage, name: String) -> Attachment? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scale = min(1, 1120 / Double(max(cg.width, cg.height)))
        let w = max(1, Int(Double(cg.width) * scale)), h = max(1, Int(Double(cg.height) * scale))
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.setFillColor(.white)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .high
        c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let out = c.makeImage(),
              let data = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) else { return nil }
        return Attachment(name: name, image: data, mime: "image/png", tokens: (w / 28 + 1) * (h / 28 + 1))
    }
}
