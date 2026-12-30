import Foundation
import Testing
@testable import DwarfshellCore

/// The joints between the parts, which the app and `dwarfshell-check` share.
@Suite @MainActor struct AppPartsTests {
    @Test func theEngineAsksTheProjectsOfTheSameParts() throws {
        let tmp = FileManager.default.temporaryDirectory.appending(path: "parts-\(UUID().uuidString)"), suite = "dwarfshell-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: tmp) }
        let parts = try AppParts(support: tmp.appending(path: "support"), caches: tmp.appending(path: "caches"), limactl: ["/nowhere/limactl"],
                                 scripts: tmp, defaults: defaults, keys: KeyStore(service: "Dwarfshell tests"))
        #expect(parts.engine.host === parts.projectLife && parts.engine.doorKeeper === parts.doorKeeper)
        #expect(FileManager.default.fileExists(atPath: tmp.appending(path: "support/Conversations").path))

        // What the store learns, the engine and the places know at once: they are the same objects.
        #expect(parts.engine.lightFolder("site") == nil)
        parts.projectStore.addLight("site", folder: tmp.path)
        #expect(parts.engine.lightFolder("site") == tmp.path && parts.light.folder(of: "site") == tmp.path)
        #expect(parts.projectLife.confirmsEverything(in: "site") && parts.projectLife.names.contains("site"))
        parts.projectStore.change("site") { $0.doors = [Door(id: "notes", title: "Notes", url: URL(string: "http://127.0.0.1:1/mcp")!)] }
        #expect(parts.projectLife.doors(of: "site").map(\.id) == ["notes"])

        // The settings are in the place that was given, not in those of the app.
        #expect(ProjectStore(defaults: defaults).isLight("site"))
    }
}
