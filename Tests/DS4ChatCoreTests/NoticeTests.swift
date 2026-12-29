@testable import DS4Chat
import DS4Link
import Foundation
import Testing

struct NoticeTests {
    @Test func aNoticeSaysOnlyWhichChat() {
        let chat = UUID()
        #expect(Notice.chat(record: Notice.record(chat: chat)) == chat)
        #expect(Notice.record(chat: chat) != Notice.record(chat: chat))
        for bad in ["", "_", "x_y"] { #expect(Notice.chat(record: bad) == nil) }
    }

    @Test func onlyPhonesThatAreNotConnectedNeedIt() {
        let a = UUID(), b = UUID()
        #expect(!Notice.isNeeded(paired: [], connected: []))
        #expect(!Notice.isNeeded(paired: [a], connected: [a]))
        #expect(Notice.isNeeded(paired: [a], connected: []))
        #expect(Notice.isNeeded(paired: [a, b], connected: [a]))
    }

    @Test func thePreferencesComeFromTheOldNameOnce() throws {
        let old = "test.old.\(UUID())", new = "test.new.\(UUID())"
        let d = try #require(UserDefaults(suiteName: new))
        defer { d.removePersistentDomain(forName: new); d.removePersistentDomain(forName: old) }
        d.setPersistentDomain(["projects": ["a"], "context": 5], forName: old)
        d.set(7, forKey: "context")
        FormerName.bringPreferences(from: old, to: d)
        #expect(d.stringArray(forKey: "projects") == ["a"])
        #expect(d.integer(forKey: "context") == 7)
        d.removeObject(forKey: "projects")
        FormerName.bringPreferences(from: old, to: d)
        #expect(d.object(forKey: "projects") == nil)
    }
}
