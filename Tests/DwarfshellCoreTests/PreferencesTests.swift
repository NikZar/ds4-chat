import Foundation
import Testing
@testable import DwarfshellCore
@testable import DwarfshellMac

@Suite @MainActor struct PreferencesTests {
    private let name = "dwarfshell-tests-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: name)! }
    private func forget() { defaults.removePersistentDomain(forName: name) }

    @Test func aNewMacStartsWithTheUsualValues() {
        defer { forget() }
        let p = Preferences(defaults: defaults, folder: "/somewhere/ds4")
        #expect(p.folder == "/somewhere/ds4" && !p.hasChosenFolder && p.context == 32_768 && p.mtp && p.tuning == ModelTuning() && p.unloadAfter == 5)
        #expect(p.newEffort == .low && p.newProject == ProjectStart() && p.commandsPerRequest == 25 && p.appearance == .system)
        #expect(p.notifiesQuestions && p.notifiesEnd && p.notifiesPhones && !p.allowsPhones && !p.staysAwake)
        #expect(p.openChat == nil && p.openProject == nil && p.unread.isEmpty && p.showsPanel && p.panelSection.isEmpty && p.welcomed == nil)
        // What the app found by itself is not a choice of the user.
        #expect(defaults.object(forKey: "folder") == nil && Preferences(defaults: defaults, folder: nil).folder.isEmpty)
    }

    @Test func whatTheUserChoosesIsThereAtTheNextStart() {
        defer { forget() }
        let p = Preferences(defaults: defaults, folder: nil), chat = UUID(), other = UUID()
        p.folder = "/chosen"; p.context = 65_536; p.mtp = false; p.tuning.power = 60; p.knownModels = ["file 1": "deepseek-v4-flash"]; p.unloadAfter = 0
        p.newEffort = .max; p.newProject.readsWeb = true; p.newProject.packs = [.design]; p.commandsPerRequest = 40; p.appearance = .dark
        p.notifiesQuestions = false; p.notifiesEnd = false; p.allowsPhones = true; p.notifiesPhones = false; p.staysAwake = true
        p.openChat = chat; p.openProject = "site"; p.unread = [chat, other]; p.showsPanel = false; p.panelSection = "files"; p.welcomed = true

        let q = Preferences(defaults: defaults, folder: "/found")
        #expect(q.folder == "/chosen" && q.hasChosenFolder && q.context == 65_536 && !q.mtp && q.tuning.power == 60 && q.knownModels == ["file 1": "deepseek-v4-flash"] && q.unloadAfter == 0)
        #expect(q.newEffort == .max && q.newProject.readsWeb && q.newProject.packs == [.design] && q.commandsPerRequest == 40 && q.appearance == .dark)
        #expect(!q.notifiesQuestions && !q.notifiesEnd && q.allowsPhones && !q.notifiesPhones && q.staysAwake)
        #expect(q.openChat == chat && q.openProject == "site" && q.unread == [chat, other] && !q.showsPanel && q.panelSection == "files" && q.welcomed == true)
        q.openChat = nil; q.openProject = nil
        let r = Preferences(defaults: defaults, folder: nil)
        #expect(r.openChat == nil && r.openProject == nil)
    }

    /// The names and the forms of the versions before, which nobody writes any more.
    @Test func olderPreferencesStillRead() {
        defer { forget() }
        let d = defaults
        // Up to 0.15: how new projects start, in two values.
        d.set(true, forKey: "newConfirmsEverything"); d.set(false, forKey: "newAllowsPackages")
        // Up to 0.1: light or dark, in Italian.
        d.set("Scuro", forKey: "appearance")
        d.set(0, forKey: "commandsPerRequest")
        d.set(false, forKey: "showsActivity")
        d.set(["not an id", UUID().uuidString], forKey: "unread")
        let p = Preferences(defaults: d, folder: nil)
        #expect(p.newProject.confirmsEverything && !p.newProject.allowsPackages && !p.newProject.readsWeb && p.newProject.pins)
        #expect(p.appearance == .dark && p.commandsPerRequest == 1 && !p.showsPanel && p.unread.count == 1)
    }
}
