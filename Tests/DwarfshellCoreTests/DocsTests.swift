import Foundation
import Testing

@Suite struct DocsTests {
    private static let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardized

    /// The README and every page of `docs`.
    private static var pages: [URL] {
        let docs = FileManager.default.enumerator(at: root.appending(path: "docs"), includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return [root.appending(path: "README.md")] + docs.filter { $0.pathExtension == "md" }
    }

    /// The name GitHub gives to a heading, to link to it.
    private static func anchor(_ heading: String) -> String {
        String(heading.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "_" }.map { $0 == " " ? "-" : $0 })
    }

    private static func anchors(_ page: URL) -> Set<String> {
        var out: Set<String> = [], fenced = false
        for line in ((try? String(contentsOf: page, encoding: .utf8)) ?? "").split(separator: "\n") {
            if line.hasPrefix("```") { fenced.toggle() }
            if !fenced, line.hasPrefix("#") { out.insert(anchor(line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces))) }
        }
        return out
    }

    /// A link or a picture that leads nowhere is found here, not by who reads.
    @Test func everyLinkAndPictureLeadsSomewhere() throws {
        #expect(Self.pages.count > 20)
        var broken: [String] = []
        for page in Self.pages {
            let text = try String(contentsOf: page, encoding: .utf8)
            let targets = text.matches(of: #/\]\(([^)\s]+)\)/#).map { String($0.1) } + text.matches(of: #/(?:src|srcset)="([^"]+)"/#).map { String($0.1) }
            for t in targets where !t.contains("://") && !t.hasPrefix("mailto:") {
                let parts = t.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                let file = parts[0].isEmpty ? page : page.deletingLastPathComponent().appending(path: parts[0].removingPercentEncoding ?? parts[0]).standardized
                if !FileManager.default.fileExists(atPath: file.path) { broken.append("\(page.lastPathComponent): \(t)") }
                else if parts.count == 2, file.pathExtension == "md", !Self.anchors(file).contains(parts[1]) { broken.append("\(page.lastPathComponent): \(t)") }
            }
        }
        #expect(broken.isEmpty, "\(broken)")
    }
}
