import Foundation

/// Just the block structure; inline styles are left to AttributedString.
public enum MarkdownBlock: Equatable, Sendable {
    case paragraph(String)
    case heading(Int, String)
    case item(marker: String, indent: Int, String)
    case quote(String)
    case code(language: String, String)
    case table([[String]])
    case rule

    public static func parse(_ text: String) -> [MarkdownBlock] {
        var out: [MarkdownBlock] = [], para: [String] = []
        func flush() {
            if !para.isEmpty { out.append(.paragraph(para.joined(separator: "\n"))); para = [] }
        }
        let lines = text.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i], t = line.trimmingCharacters(in: .whitespaces)
            i += 1
            if t.hasPrefix("```") {
                flush()
                let fence = String(t.prefix { $0 == "`" })
                var code: [String] = []
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces) != fence {
                    code.append(lines[i]); i += 1
                }
                i += 1
                out.append(.code(language: String(t.dropFirst(fence.count)), code.joined(separator: "\n")))
            } else if t.isEmpty {
                flush()
            } else if t == "---" || t == "***" {
                flush(); out.append(.rule)
            } else if t.hasPrefix("#"), let m = t.wholeMatch(of: #/(#{1,6})\s+(.+)/#) {
                flush(); out.append(.heading(m.1.count, String(m.2)))
            } else if t.hasPrefix("|"), i < lines.count, isSeparator(lines[i]) {
                flush()
                var rows = [cells(t)]
                i += 1
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    rows.append(cells(lines[i])); i += 1
                }
                out.append(.table(rows))
            } else if let f = t.unicodeScalars.first, "-*+0123456789".unicodeScalars.contains(f), let m = t.wholeMatch(of: #/([-*+]|\d{1,3}[.)])\s+(.+)/#) {
                flush()
                let indent = line.prefix { $0 == " " }.count / 2
                out.append(.item(marker: "-*+".contains(m.1) ? "•" : String(m.1), indent: indent, String(m.2)))
            } else if t.hasPrefix(">") {
                flush()
                let q = t.dropFirst().trimmingCharacters(in: .whitespaces)
                if case .quote(let old) = out.last { out[out.count - 1] = .quote(old + "\n" + q) }
                else { out.append(.quote(q)) }
            } else {
                para.append(line)
            }
        }
        flush()
        return out
    }

    private static func isSeparator(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("|") && t.contains("-") && t.allSatisfy { "|-: ".contains($0) }
    }

    private static func cells(_ s: String) -> [String] {
        var t = s.trimmingCharacters(in: .whitespaces)[...]
        if t.hasPrefix("|") { t = t.dropFirst() }
        if t.hasSuffix("|") { t = t.dropLast() }
        return t.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
