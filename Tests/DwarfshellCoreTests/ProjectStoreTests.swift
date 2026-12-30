import Foundation
import Testing
@testable import DwarfshellCore

@Suite @MainActor struct ProjectStoreTests {
    private let name = "dwarfshell-tests-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: name)! }
    private let folder = FileManager.default.temporaryDirectory.appending(path: "store \(UUID().uuidString)")
    private func light() -> LightMode { LightMode(support: folder.appending(path: "s"), caches: folder.appending(path: "c")) }
    private func forget() { defaults.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }

    /// The preferences of who already uses the app, as version 0.9 left them.
    @Test func readsWhatIsAlreadySaved() throws {
        defer { forget() }
        defaults.set(try Pinned.data("saved/settings.json"), forKey: "projectSettings")
        defaults.set(["site", "notes", "gone"], forKey: "projects")
        defaults.set(["notes", "site"], forKey: "pinned")
        let l = light(), s = ProjectStore(defaults: defaults, light: l)
        #expect(s.added == ["site", "notes", "gone"] && s.pinned == ["notes", "site"])
        #expect(s.title("site") == "Il sito È" && s.title("gone") == "gone" && s.settings("gone") == ProjectSettings())
        #expect(s.isLight("notes") && !s.isLight("site") && s.lightFolders() == ["/Users/someone/Notes": "notes"] && s.lightFolders(except: "notes").isEmpty)
        // The place of the light projects learns their folders from here, and from nowhere else.
        #expect(l.folder(of: "notes") == "/Users/someone/Notes" && l.folder(of: "site") == nil)
    }

    @Test func whatChangesIsKeptAndToldToTheLightProjects() {
        defer { forget() }
        let l = light(), s = ProjectStore(defaults: defaults, light: l)
        s.change("a") { $0.title = "A"; $0.confirmsEverything = true }
        s.add("a"); s.add("a")
        s.addLight("b", folder: "/tmp/b")
        #expect(s.added == ["a", "b"] && s.settings("b") == .light("/tmp/b") && l.folder(of: "b") == "/tmp/b")
        // The user has moved the folder.
        s.change("b") { $0.lightFolder = "/tmp/elsewhere" }
        #expect(l.folder(of: "b") == "/tmp/elsewhere")
        s.pin("a", true); s.pin("b", true); s.pin("b", at: 0); s.pin("c", droppedAt: 9)
        #expect(s.pinned == ["b", "a", "c"])

        let again = ProjectStore(defaults: defaults, light: light())
        #expect(again.added == ["a", "b"] && again.all == s.all && again.pinned == ["b", "a", "c"] && again.settings("a").title == "A")

        s.forget("b")
        #expect(s.added == ["a"] && s.all["b"] == nil && s.pinned == ["a", "c"] && l.folder(of: "b") == nil)
        #expect(ProjectStore(defaults: defaults).all.keys.sorted() == ["a"])
    }

    @Test func aDoorChangesOnlyWhenItIsDifferent() {
        defer { forget() }
        let s = ProjectStore(defaults: defaults)
        var door = Door(id: "figma", title: "Figma", url: URL(string: "https://mcp.figma.com/mcp")!)
        door.needsAccess = true
        s.change("p") { $0.doors = [door] }
        let saved = defaults.data(forKey: "projectSettings")
        s.changeDoor("figma", of: "p") { $0.needsAccess = true }
        s.changeDoor("other", of: "p") { $0.needsAccess = false }
        #expect(defaults.data(forKey: "projectSettings") == saved)
        s.changeDoor("figma", of: "p") { $0.needsAccess = false; $0.scope = "files:read" }
        #expect(s.settings("p").doors.first?.needsAccess == false && s.settings("p").doors.first?.scope == "files:read")
    }

    /// Versions before 0.9 kept a date in each pinned project, and no list.
    @Test func olderPinnedProjectsKeepTheirOrder() throws {
        defer { forget() }
        var first = ProjectSettings(), second = ProjectSettings()
        first.favoriteSince = Date(timeIntervalSinceReferenceDate: 100); second.favoriteSince = Date(timeIntervalSinceReferenceDate: 200)
        defaults.set(try JSONEncoder().encode(["z": first, "a": second, "plain": ProjectSettings()]), forKey: "projectSettings")
        #expect(ProjectStore(defaults: defaults).pinned == ["z", "a"])
    }
}
