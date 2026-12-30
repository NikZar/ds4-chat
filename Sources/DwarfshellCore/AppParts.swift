import Foundation

/// The parts of the app that work without a window, joined as they must be: the two
/// places where a project can live, the projects, the engine of the chats. The app
/// and `dwarfshell-check` both start from here, so that a check with the real model
/// goes through the same joints as the app.
@MainActor
public struct AppParts {
    public let workshop: Workshop
    public let light: LightMode
    /// The two together: each project goes to its own.
    public let places: Places
    /// The projects, their settings and the pinned ones, as they are kept.
    public let projectStore: ProjectStore
    public let setup: WorkshopSetup
    /// The browser of the agent, project by project.
    public let browser: BrowserSetup
    public let repository: Repository
    /// Talks to the services of the projects, and keeps their tokens.
    public let doorKeeper: DoorKeeper
    public let engine: ChatEngine
    /// A project from when it is created to when it is deleted. It also answers the engine about the projects.
    public let projectLife: ProjectLife

    /// `support` is where the app keeps what must last, `caches` where the programs of the light projects keep
    /// what they can make again. `limactl` lists where Lima may be, `scripts` is the folder of the files that
    /// go into the VM, and `defaults` holds the settings of the projects.
    public init(support: URL, caches: URL, limactl: [String], scripts: URL, defaults: UserDefaults = .standard,
                doorKeeper: DoorKeeper = DoorKeeper(), keys: KeyStore = KeyStore()) throws {
        workshop = Workshop(places: limactl, scripts: scripts)
        light = LightMode(support: support.appending(path: "Light"), caches: caches)
        projectStore = ProjectStore(defaults: defaults, light: light)
        places = Places(workshop: workshop, light: light)
        setup = WorkshopSetup(places)
        browser = BrowserSetup(workshop)
        repository = Repository(workshop: workshop, folder: support.appending(path: "Repositories"))
        self.doorKeeper = doorKeeper
        engine = ChatEngine(store: try ConversationStore(folder: support.appending(path: "Conversations")), runner: places)
        projectLife = ProjectLife(engine: engine, store: projectStore, places: places, setup: setup, browser: browser, repository: repository,
                                  doorKeeper: doorKeeper, keys: keys)
        engine.host = projectLife
        engine.doorKeeper = doorKeeper
    }
}
