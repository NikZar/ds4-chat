import Foundation
import Testing

@Suite struct VersionTests {
    private func file(_ name: String) throws -> String {
        try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../" + name).standardized, encoding: .utf8)
    }

    @Test func theChangelogTellsAboutThisVersion() throws {
        let v = try file("VERSION").trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(v.wholeMatch(of: #/[0-9]+\.[0-9]+\.[0-9]+/#) != nil)
        let latest = try file("CHANGELOG.md").firstMatch(of: #/## \[([0-9.]+)\] - [0-9]{4}-[0-9]{2}-[0-9]{2}/#)
        #expect(latest.map { String($0.1) } == v)
    }
}
