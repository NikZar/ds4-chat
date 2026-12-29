@testable import DwarfshellMac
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
}
