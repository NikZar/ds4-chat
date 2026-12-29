import Foundation
import Testing
@testable import DS4ChatCore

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
}
