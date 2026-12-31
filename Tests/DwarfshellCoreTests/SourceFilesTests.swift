import Foundation
import Testing
@testable import DwarfshellCore

/// The documentation and the app name files and sentences that live elsewhere:
/// a file that moves, or a sentence that a script no longer says, would leave them
/// pointing at nothing without anybody noticing.
@Suite struct SourceFilesTests {
    private static func files(under folder: String) -> [String] {
        let root = Pinned.root.appending(path: folder)
        let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        var out: [String] = []
        while let f = e?.nextObject() as? URL {
            // In a second working copy ".git" is a file: skipping what is inside a file skips the folder that comes next.
            if [".build", "build", ".git", "DerivedData"].contains(f.lastPathComponent) { if f.hasDirectoryPath { e?.skipDescendants() }; continue }
            out.append(String(f.path.dropFirst(Pinned.root.path.count + 1)))
        }
        return out
    }

    /// The first column of the table in docs/development/source-files.md.
    @Test func theFilesTheDocumentationNamesExist() throws {
        let page = try String(contentsOf: Pinned.root.appending(path: "docs/development/source-files.md"), encoding: .utf8)
        let all = Self.files(under: "")
        var names: [String] = []
        for line in page.split(separator: "\n") where line.hasPrefix("| `") {
            let column = line.dropFirst(2).split(separator: " | ", maxSplits: 1).first ?? ""
            names += column.matches(of: #/`([^`]+)`/#).map { String($0.1) }
        }
        #expect(names.count > 80)
        for n in names {
            let name = n.hasSuffix("/") ? String(n.dropLast()) : n
            let found: Bool = if name.contains("*") {
                // "workshop/prepare-*.sh": at least one file of that form.
                all.contains { $0.wholeMatch(of: try! Regex(NSRegularExpression.escapedPattern(for: name).replacingOccurrences(of: "\\*", with: "[^/]*"))) != nil }
            } else if name.contains("/") {
                all.contains(name)
            } else {
                // A name alone: at the root, or the only file of that name.
                all.contains(name) || all.contains { $0.hasSuffix("/" + name) }
            }
            #expect(found, "docs/development/source-files.md names \(n), which is not there")
        }
    }

    /// `ScriptText` gives the user's language to what the scripts say in English, sentence by
    /// sentence. One that no script says any longer would be a translation that nobody sees,
    /// and the new wording would reach the user in English.
    @Test func theScriptsStillSayWhatTheAppTranslates() throws {
        let source = try String(contentsOf: Pinned.root.appending(path: "Sources/DwarfshellCore/ScriptText.swift"), encoding: .utf8)
        var scripts = ""
        // The filter of the light projects is on the Mac, and refuses with the words of the guardian.
        for f in Self.files(under: "workshop") + ["Sources/DwarfshellCore/LightFilter.swift"] {
            scripts += (try? String(contentsOf: Pinned.root.appending(path: f), encoding: .utf8)) ?? ""
        }
        let whole = source.matches(of: #/case "([^"]+)":/#).map { String($0.1) }
        let starts = source.matches(of: #/(?:hasPrefix|hasSuffix)\("([^"]+)"\)|^\s+\("([^"]+)", \{/#.anchorsMatchLineEndings()).map { String($0.1 ?? $0.2 ?? "") }
        #expect(whole.count > 35 && starts.count >= 7)
        for s in whole + starts {
            let said = scripts.contains(s.trimmingCharacters(in: .whitespaces))
            #expect(said, "No script in workshop/ says: \(s)")
        }
    }
}
