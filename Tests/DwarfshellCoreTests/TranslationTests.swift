import Foundation
import Testing

/// A text without a translation would appear in English to everybody.
@Suite struct TranslationTests {
    struct Catalog: Decodable {
        struct Entry: Decodable { var extractionState: String?; var localizations: [String: Text]? }
        struct Text: Decodable {
            struct Unit: Decodable { let state: String; let value: String }
            struct Variations: Decodable { let plural: [String: Text]? }
            var stringUnit: Unit?; var variations: Variations?
            var units: [Unit] { [stringUnit].compactMap(\.self) + (variations?.plural?.values.flatMap(\.units) ?? []) }
        }
        let strings: [String: Entry]
        init(_ name: String) throws {
            let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..")
            self = try JSONDecoder().decode(Self.self, from: Data(contentsOf: folder.appending(path: name)))
        }
        var languages: Set<String> { Set(["en"]).union(strings.values.flatMap { ($0.localizations ?? [:]).keys }) }
    }

    /// What is filled in at run time, in the order of the arguments.
    static func arguments(_ s: String) -> [String] {
        var next = 0
        return s.replacing("%%", with: "").matches(of: /%(?:([0-9]+)\$)?(@|lld|d)/).map { m -> (Int, String) in
            next += 1
            return (m.1.flatMap { Int($0) } ?? next, String(m.2))
        }.sorted { $0.0 < $1.0 }.map(\.1)
    }

    @Test(arguments: ["translations", "iphone"], ["Localizable.xcstrings", "InfoPlist.xcstrings"])
    func everyTextIsInEveryLanguage(_ folder: String, _ name: String) throws {
        let c = try Catalog("\(folder)/\(name)")
        #expect(c.languages.isSuperset(of: ["en", "es", "it", "fr", "de"]))
        for (key, e) in c.strings {
            #expect(e.extractionState != "stale", "No longer used: \(key)")
            for l in c.languages {
                // English is the source: there it is the key itself, unless it has plurals.
                if l == "en", e.localizations?[l] == nil { continue }
                let units = e.localizations?[l]?.units ?? []
                #expect(!units.isEmpty && units.allSatisfy { $0.state == "translated" && !$0.value.isEmpty }, "\(l) is missing: \(key)")
            }
        }
    }

    @Test(arguments: ["translations", "iphone"])
    func translationsKeepArgumentsAndPlurals(_ folder: String) throws {
        let c = try Catalog("\(folder)/Localizable.xcstrings")
        for (key, e) in c.strings {
            let plural = e.localizations?["en"]?.variations != nil
            for (l, t) in e.localizations ?? [:] {
                #expect((t.variations != nil) == plural, "\(l), plural: \(key)")
                if let p = t.variations?.plural { #expect(p["one"] != nil && p["other"] != nil, "\(l): \(key)") }
                for u in t.units {
                    // "One more" can leave the number out.
                    let a = Self.arguments(u.value), all = Self.arguments(key)
                    #expect(a == all || (plural && u.value == t.variations?.plural?["one"]?.stringUnit?.value && all == ["lld"] && a.isEmpty), "\(l): \(key)")
                }
            }
        }
    }
}
