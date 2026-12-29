import Testing
@testable import DwarfshellCore

@Suite struct VoiceTests {
    @Test func theGuessIsReplacedAndTheRestStays() {
        var h = Heard()
        h.take("Create a", final: false); h.take("Create a page.", final: true); h.take(" Then", final: false)
        #expect(h.text == "Create a page. Then")
        #expect(h.settled == "Create a page.")
    }

    @Test func itGoesAfterWhatWasWritten() {
        var h = Heard(); h.take(" hello ", final: true)
        #expect(h.added(to: "") == "hello")
        #expect(h.added(to: "Before") == "Before hello")
        #expect(h.added(to: "Line\n") == "Line\nhello")
        #expect(Heard().added(to: "Before ") == "Before ")
    }
}
