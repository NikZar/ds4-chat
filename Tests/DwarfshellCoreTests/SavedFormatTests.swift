import Foundation
import Testing
@testable import DwarfshellCore
@testable import DwarfshellMac

/// What is already on a user's disk must still open: a chat and the settings of the
/// projects as version 0.9 wrote them, with every field in use, and the names of
/// the preferences. The older formats have their own tests, each beside its feature.
@Suite struct SavedFormatTests {
    /// The same JSON, whatever the order of the keys and the spaces.
    private func says(_ a: Data, _ b: Data) throws -> Bool {
        let x = try JSONSerialization.jsonObject(with: a) as? NSDictionary, y = try JSONSerialization.jsonObject(with: b) as? NSDictionary
        return x != nil && x == y
    }

    static func chat() throws -> Conversation { try JSONDecoder().decode(Conversation.self, from: Pinned.data("saved/chat.json")) }

    @Test func aChatSavedTodayStillOpens() throws {
        let saved = try Pinned.data("saved/chat.json"), c = try Self.chat()
        // Nothing is lost or renamed on the way: written again, it says the same.
        #expect(try says(JSONEncoder().encode(c), saved))
        #expect(c.title == "A page with a chart" && c.project == "site" && c.effort == .high && c.messages.count == 20)
        #expect(c.compaction?.tailStart == 7 && c.doorTools?.map(\.name) == ["figma__get_file"])
        let records = c.messages.compactMap(\.record)
        #expect(records.map(\.outcome) == [.stopped, .timedOut, .finished, .finished, .finished, .finished, .refused, .notRun])
        #expect(records.compactMap(\.session?.action) == [.read, .stop, .start])
        #expect(c.messages[7].changes?.listed.map(\.kind) == [.changed, .added, .removed] && c.messages[7].attachments.map(\.kind) == [.text, .image])
    }

    /// A field that the fixture leaves out could stop being read without a test noticing.
    @Test func theSavedChatUsesEveryField() throws {
        let c = try Self.chat(), records = c.messages.compactMap(\.record)
        #expect(Pinned.unset([c]) == [])
        #expect(Pinned.unset(c.messages) == [])
        #expect(Pinned.unset(records) == [])
        #expect(Pinned.unset(c.messages.flatMap(\.attachments)) == [])
        #expect(Pinned.unset(records.compactMap(\.session)) == [])
        #expect(Pinned.unset(c.messages.compactMap(\.changes)) == [])
        // The files carried over are written only in an experiment: no chat of the app has them yet.
        #expect(Pinned.unset(c.compaction.map { [$0] } ?? []) == ["files"])
    }

    @Test func projectSettingsSavedTodayStillOpen() throws {
        let saved = try Pinned.data("saved/settings.json")
        let all = try JSONDecoder().decode([String: ProjectSettings].self, from: saved)
        #expect(try says(JSONEncoder().encode(all), saved))
        let site = try #require(all["site"]), notes = try #require(all["notes"])
        #expect(notes == .light("/Users/someone/Notes"))
        #expect(site.title == "Il sito È" && site.keys.map(\.name) == ["SALES_API_KEY"] && site.startingPacks == [.programming, .design])
        #expect(site.doors.first?.actions.map(\.isShown) == [true, false] && site.doors.first?.access == .login)
        #expect(site.habits["example.org"]?.times == 3 && site.repository?.sent == "7b2e4d8")
        // Between the two, every field is in use.
        #expect(Pinned.unset([site, notes]) == [])
        #expect(Pinned.unset(site.doors) == [] && Pinned.unset(site.doors.flatMap(\.actions)) == [] && Pinned.unset(site.repository.map { [$0] } ?? []) == [])
    }

    /// The preferences of who already uses the app are under these names: `defaults read`
    /// shows them. A name that changes is a preference that goes back to its starting value.
    @Test func thePreferencesKeepTheirNames() throws {
        var found: Set<String> = []
        for (app, folder) in [("mac", "Sources/DwarfshellMac"), ("mac", "Sources/DwarfshellCore"), ("iphone", "iphone/App")] {
            for f in try FileManager.default.contentsOfDirectory(at: Pinned.root.appending(path: folder), includingPropertiesForKeys: nil) where f.pathExtension == "swift" {
                let text = try String(contentsOf: f, encoding: .utf8)
                for m in text.matches(of: #/(?:forKey: |AppStorage\()"([^"]+)"/#) { found.insert("\(app) \(m.1)") }
            }
        }
        try Pinned.check(found.sorted().joined(separator: "\n") + "\n", "preferences.txt")
    }

    /// Up to version 0.1 the choice of light or dark was saved in Italian.
    @Test func theAppearanceSavedByOlderVersionsStillReads() {
        #expect(Appearance(saved: "Chiaro") == .light && Appearance(saved: "Scuro") == .dark)
        #expect(Appearance(saved: "light") == .light && Appearance(saved: "dark") == .dark && Appearance(saved: "system") == .system)
        #expect(Appearance(saved: nil) == .system && Appearance(saved: "something else") == .system)
    }
}
