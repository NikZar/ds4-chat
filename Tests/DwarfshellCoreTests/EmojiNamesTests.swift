import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct EmojiNamesTests {
    @Test func findsInTheLanguageOfTheAppAndInEnglish() {
        let it = EmojiNames(language: "it")
        #expect(it.find("cane").prefix(3).contains("🐶") || it.find("cane").contains("🐕"))
        #expect(it.find("PIZZA").first == "🍕" && it.find("bici").contains("🚲") && it.find("dog").contains("🐶"))
        #expect(it.find("caffe") == it.find("caffè") && !it.find("cuore").isEmpty)
        #expect(it.find("bandiera italia").first == "🇮🇹")
        #expect(it.find("").isEmpty && it.find("  ").isEmpty && it.find("zzzz").isEmpty)
        #expect(it.find("x🚀") == ["🚀"] && it.find("👨‍👩‍👧") == ["👨‍👩‍👧"])
        for l in ["en", "es", "fr", "de"] { #expect(EmojiNames(language: l).find("pizza").first == "🍕", "\(l)") }
    }

    /// macOS may move its names one day.
    @Test func worksWithoutTheNamesOfMacOS() {
        let e = EmojiNames(language: "it", folder: URL(filePath: "/nowhere"))
        #expect(e.find("rocket").first == "🚀" && e.find("heart").contains("❤️") && !e.find("dog").isEmpty)
        #expect(e.find("1").allSatisfy { $0.first!.isEmoji })
    }
}
