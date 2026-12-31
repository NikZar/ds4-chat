import Testing
@testable import DS4Link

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

    @Test func theMessageGrowsWithTheVoice() {
        var d = Dictated(after: "Hello."), h = Heard()
        h.take("Make a", final: false)
        #expect(d.text(h, draft: "Hello.") == "Hello. Make a")
        h.take("Make a page.", final: true)
        #expect(d.text(h, draft: "Hello. Make a") == "Hello. Make a page.")
    }

    @Test func whatIsTypedMeanwhileStays() {
        var d = Dictated(after: ""), h = Heard()
        h.take("Make a page.", final: true)
        #expect(d.text(h, draft: "") == "Make a page.")
        h.take(" With", final: false)
        #expect(d.text(h, draft: "Make two pages.") == "Make two pages. With")
        h.take(" With a menu.", final: true)
        #expect(d.text(h, draft: "Make two pages. With") == "Make two pages. With a menu.")
    }

    @Test func typingBeforeTheWordsAreSettledRepeatsNothing() {
        var d = Dictated(after: ""), h = Heard()
        h.take("Make a page", final: false)
        #expect(d.text(h, draft: "") == "Make a page")
        h.take("Make a page with a menu", final: false)
        #expect(d.text(h, draft: "Please make a page") == "Please make a page with a menu")
        h.take("Make a page with a menu.", final: true)
        #expect(d.text(h, draft: "Please make a page with a menu") == "Please make a page with a menu.")
    }

    @Test func aLanguageHasItsCountry() {
        #expect(["en", "es", "fr", "it", "de"].map(Voice.locale) == ["en_US", "es_ES", "fr_FR", "it_IT", "de_DE"])
    }
}
