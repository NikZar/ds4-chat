import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct DefaultsTests {
    /// The app takes away what the guardian gives, so the two lists must match.
    @Test func packageSitesMatchTheGuardian() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../workshop/guardian.py").standardized
        let text = try String(contentsOf: file, encoding: .utf8)
        let list = try #require(text.firstMatch(of: #/(?s)DEFAULT = \[(.*?)\]/#)).1
        #expect(list.matches(of: #/"([^"]+)"/#).map { String($0.1) } == Site.packages)
    }

    @Test func oldSettingsStayAsTheyWere() throws {
        let old = try JSONDecoder().decode(ProjectSettings.self, from: Data(#"{"confirmsEverything":true}"#.utf8))
        #expect(old.confirmsEverything && !old.closesPackages)
        var new = ProjectSettings(); new.closesPackages = true; new.title = "Sito È"; new.color = "blue"; new.emoji = "🎨"
        #expect(try JSONDecoder().decode(ProjectSettings.self, from: JSONEncoder().encode(new)) == new)
    }

    @Test func newProjectsTakeTheirStartingValues() throws {
        // Something saved by an older version, and a pack that no longer exists.
        var start = try JSONDecoder().decode(ProjectStart.self, from: Data(#"{"allowsPackages":false,"packs":["design","gone"]}"#.utf8))
        #expect(start.packs == [.design] && start.pins && !start.readsWeb && !start.confirmsEverything)
        start.readsWeb = true
        #expect(try JSONDecoder().decode(ProjectStart.self, from: JSONEncoder().encode(start)) == start)

        var project = ProjectSettings(); project.title = "Mine"
        project.take(start)
        #expect(project.closesPackages && project.startsReading && project.startingPacks == [.design] && project.title == "Mine")
        #expect(try JSONDecoder().decode(ProjectSettings.self, from: JSONEncoder().encode(project)) == project)

        var usual = ProjectSettings(); usual.take(ProjectStart())
        #expect(usual == ProjectSettings())
    }
}
