import Foundation
import Testing
@testable import DwarfshellCore

/// Stands in for the guardian of the VM: remembers what it was asked, and fails when told to.
private final class StartPlace: ProjectStartPlace, @unchecked Sendable {
    private let lock = NSLock()
    private var said: [String] = [], broken: Set<String> = [], held = false
    var asked: [String] { lock.withLock { said } }
    func fail(_ what: String...) { lock.withLock { broken = Set(what) } }
    func hold(_ on: Bool) { lock.withLock { held = on } }

    private func note(_ what: String) async throws {
        lock.withLock { said.append(what) }
        while lock.withLock({ held }) { try await Task.sleep(for: .milliseconds(5)) }
        if lock.withLock({ broken.contains(what.split(separator: " ")[0].description) }) { throw Problem("no \(what)") }
    }

    func closePackages(in project: String) async throws { try await note("packages \(project)") }
    func setWeb(_ mode: WebMode, in project: String) async throws -> WebMode { try await note("web \(mode.rawValue) \(project)"); return mode }
    func add(_ pack: SitePack, in project: String) async throws -> (WebRules, refused: [String]) {
        try await note("pack \(pack.rawValue) \(project)")
        return (WebRules(mode: .chosen, sites: []), [])
    }
}

@Suite @MainActor struct ProjectLifeTests {
    private let root = URL(filePath: RealPath.of(FileManager.default.temporaryDirectory)!).appending(path: "project life \(UUID().uuidString)")
    private let kept = TestDefaults()
    /// No key of the app is read: these are asked of a keychain name of their own, which holds none.
    private let suite = "dwarfshell-tests-\(UUID().uuidString)"
    private let web = StartPlace()

    private func parts() throws -> (life: ProjectLife, store: ProjectStore, engine: ChatEngine, light: LightMode) {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let light = LightMode(support: root.appending(path: "light"), caches: root.appending(path: "caches"))
        // No VM here: what a test asks of it fails, and nothing is created.
        let workshop = Workshop(limactl: "/nowhere/limactl", scripts: URL(filePath: "/"))
        let places = Places(workshop: workshop, light: light)
        let store = ProjectStore(defaults: kept.defaults, light: light)
        let engine = ChatEngine(store: try ConversationStore(folder: root.appending(path: "chats")), runner: places)
        let life = ProjectLife(engine: engine, store: store, places: places, web: web, setup: WorkshopSetup(places), browser: BrowserSetup(workshop),
                               repository: Repository(workshop: workshop, folder: root.appending(path: "repositories")), doorKeeper: DoorKeeper(),
                               keys: KeyStore(service: suite))
        return (life, store, engine, light)
    }

    private func clean() {
        kept.forget()
        try? FileManager.default.removeItem(at: root)
    }

    private var careful: ProjectStart {
        var s = ProjectStart()
        s.confirmsEverything = true; s.allowsPackages = false; s.readsWeb = true; s.packs = [.design]
        return s
    }

    @Test(.timeLimit(.minutes(1))) func aNewProjectTakesWhatNewProjectsStartWith() async throws {
        defer { clean() }
        let (life, store, _, _) = try parts()
        let name = life.create("My  Site", start: careful) { $0.title = "My Site"; $0.emoji = "🌱" }
        #expect(name == "my-site" && life.names == ["my-site"] && store.pinned == ["my-site"] && !store.isLight(name))
        let s = store.settings(name)
        #expect(s.title == "My Site" && s.emoji == "🌱" && s.confirmsEverything && s.closesPackages && s.startsReading && s.startingPacks == [.design])
        // Another with the same title gets a name of its own, and what the user chose for the new ones.
        var plain = ProjectStart()
        plain.pins = false
        let second = life.create("My Site", start: plain, repository: "https://example.com/a.git") { $0.title = "My Site" }
        #expect(second != name && life.names == [name, second] && store.pinned == [name])
        #expect(!store.settings(second).closesPackages && store.settings(second).repository?.url == "https://example.com/a.git")
        // Without the VM the project is not ready: nothing is asked of its web, and no code is fetched.
        await life.preparation?.value
        #expect(web.asked.isEmpty && life.downloading.isEmpty && life.repositoryProblems.isEmpty)
    }

    @Test(.timeLimit(.minutes(1))) func theStartingValuesAreGivenOnce() async throws {
        defer { clean() }
        let (life, store, _, _) = try parts()
        store.change("site") { $0.take(careful) }
        try await life.applyStart("site")
        #expect(web.asked == ["packages site", "web read site", "pack design site"] && life.webModes["site"] == .read)
        let s = store.settings("site")
        #expect(!s.closesPackages && !s.startsReading && s.startingPacks.isEmpty && s.confirmsEverything)
        try await life.applyStart("site")
        #expect(web.asked.count == 3)
    }

    @Test(.timeLimit(.minutes(1))) func whatFailsAtTheStartIsTriedAgain() async throws {
        defer { clean() }
        let (life, store, _, _) = try parts()
        store.change("site") { $0.take(careful) }
        // Until the package sites are closed, whoever asks is told: no command may run.
        web.fail("packages")
        await #expect(throws: (any Error).self) { try await life.applyStart("site") }
        #expect(web.asked == ["packages site"] && store.settings("site").closesPackages && store.settings("site").startsReading)
        // The web that cannot be opened to reading stops the rest, without an error: it is only less than the user wanted.
        web.fail("web")
        try await life.applyStart("site")
        #expect(web.asked == ["packages site", "packages site", "web read site"])
        #expect(!store.settings("site").closesPackages && store.settings("site").startsReading && store.settings("site").startingPacks == [.design] && life.webModes["site"] == nil)
        web.fail("pack")
        try await life.applyStart("site")
        #expect(!store.settings("site").startsReading && store.settings("site").startingPacks == [.design])
        web.fail()
        try await life.applyStart("site")
        #expect(store.settings("site").startingPacks.isEmpty && web.asked.suffix(2) == ["pack design site", "pack design site"])
    }

    @Test(.timeLimit(.minutes(1))) func twoWhoAskTogetherStartOnce() async throws {
        defer { clean() }
        let (life, store, _, _) = try parts()
        store.change("site") { $0.closesPackages = true }
        web.hold(true)
        async let first: Void = life.applyStart("site")
        async let second: Void = life.applyStart("site")
        while web.asked.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(50))
        web.hold(false)
        _ = try await (first, second)
        #expect(web.asked == ["packages site"])
    }

    @Test(.timeLimit(.minutes(1))) func theWebTheUserChoosesReplacesTheStartingOne() async throws {
        defer { clean() }
        let (life, store, _, _) = try parts()
        store.change("site") { $0.startsReading = true }
        try await life.setWebMode(.chosen, "site")
        #expect(web.asked == ["web chosen site"] && life.webModes["site"] == .chosen && !store.settings("site").startsReading)
        web.fail("web")
        await #expect(throws: (any Error).self) { try await life.setWebMode(.open, "site") }
        #expect(life.webModes["site"] == .chosen)
    }

    /// What the engine asks is answered with what the store holds at that moment.
    @Test(.timeLimit(.minutes(1))) func theEngineIsAnsweredWithWhatTheProjectsAreNow() async throws {
        defer { clean() }
        let (life, store, engine, _) = try parts()
        let host: any ChatHost = life
        engine.host = life
        #expect(!host.confirmsEverything(in: "site") && host.lightFolder(of: "site") == nil && host.doors(of: "site").isEmpty)
        store.change("site") { $0.confirmsEverything = true; $0.doors = [Door(id: "a", title: "A", url: URL(string: "https://a.example")!)] }
        store.addLight("notes", folder: "/Users/someone/notes")
        #expect(host.confirmsEverything(in: "site") && host.lightFolder(of: "notes") == "/Users/someone/notes" && host.doors(of: "site").map(\.id) == ["a"])
        host.changeDoor("a", of: "site") { $0.needsAccess = true }
        #expect(store.settings("site").doors.first?.needsAccess == true)
        // A chat that takes a light project knows it from here.
        let chat = engine.newConversation(effort: .low)
        engine.setProject("notes", for: chat)
        #expect(engine.conversation(chat)?.isLight == true)

        // The keys are asked before every command: the starting values come first, and when they fail nothing may run.
        store.change("site") { $0.closesPackages = true }
        web.fail("packages")
        await #expect(throws: (any Error).self) { _ = try await host.keys(of: "site") }
        web.fail()
        #expect(try await host.keys(of: "site").isEmpty && !store.settings("site").closesPackages && web.asked == ["packages site", "packages site"])
    }

    @Test(.timeLimit(.minutes(1))) func aLightProjectStartsByAskingAndLeavesItsFolderWhenItGoes() async throws {
        defer { clean() }
        let (life, store, engine, light) = try parts()
        let folder = root.appending(path: "notes")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: folder.appending(path: "a.txt"))
        var start = careful
        start.confirmsEverything = false
        let name = life.create("Notes", start: start, folder: folder.path) { $0.title = "Notes" }
        // What new projects start with is for the isolated ones.
        var expected = ProjectSettings.light(folder.path)
        expected.title = "Notes"
        #expect(store.settings(name) == expected && store.isLight(name) && light.folder(of: name) == folder.path && store.pinned == [name])
        await life.preparation?.value
        #expect(web.asked.isEmpty)

        let chat = engine.newConversation(effort: .low), other = engine.newConversation(effort: .low)
        engine.setProject(name, for: chat)
        var told: [String] = []
        life.onDelete = { told.append($0) }
        let gone = try await life.delete(name)
        #expect(gone == [chat] && told == [name] && engine.conversation(chat) == nil && engine.conversation(other) != nil)
        #expect(life.names.isEmpty && store.all.isEmpty && store.pinned.isEmpty && light.folder(of: name) == nil)
        #expect(FileManager.default.contents(atPath: folder.appending(path: "a.txt").path) == Data("mine".utf8))
    }
}
