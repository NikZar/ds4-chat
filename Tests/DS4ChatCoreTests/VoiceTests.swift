import Testing
@testable import DS4ChatCore

@Suite struct VoiceTests {
    @Test func theGuessIsReplacedAndTheRestStays() {
        var h = Heard()
        h.take("Crea una", final: false); h.take("Crea una pagina.", final: true); h.take(" Poi", final: false)
        #expect(h.text == "Crea una pagina. Poi")
        #expect(h.settled == "Crea una pagina.")
    }

    @Test func itGoesAfterWhatWasWritten() {
        var h = Heard(); h.take(" ciao ", final: true)
        #expect(h.added(to: "") == "ciao")
        #expect(h.added(to: "Prima") == "Prima ciao")
        #expect(h.added(to: "Riga\n") == "Riga\nciao")
        #expect(Heard().added(to: "Prima ") == "Prima ")
    }
}
