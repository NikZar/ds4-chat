import Foundation
import Testing
@testable import DwarfshellMac

@Suite struct CreditsTests {
    /// The page "Info" of the settings must not lose a project or a link of CREDITS.md.
    @Test func everyProjectReachesTheSettings() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../CREDITS.md").standardized
        let text = try String(contentsOf: file, encoding: .utf8)
        let groups = CreditGroup.groups(CreditLine.read(text))
        let headings = groups.compactMap { $0.heading.map { String($0.characters) } }
        #expect(headings == ["Inside the app", "Installed separately, not included"])
        let items = groups.filter { $0.heading != nil }.flatMap(\.items)
        #expect(items.count == text.split(separator: "\n").count { $0.hasPrefix("- ") })
        #expect(items.allSatisfy { $0.runs.contains { $0.link != nil } })
        #expect(groups.first?.heading == nil && groups.last?.heading == nil)
    }
}

@MainActor @Suite struct SettingsPagesTests {
    /// A page out of the groups could not be opened from the sidebar.
    @Test func everyPageIsInOneGroupAndInfoIsLast() {
        let pages = SettingsGroup.allCases.flatMap(\.pages)
        #expect(pages == SettingsPage.allCases)
        #expect(pages.last == .info)
    }
}
