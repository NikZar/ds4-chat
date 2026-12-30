import Foundation

/// A reply that is still arriving. What is only half written would show the
/// signs of Markdown for a moment, and then move the text when they take effect.
public enum LiveMarkdown {
    public static func settled(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        // Inside a block of code everything is shown as it is.
        let fences = lines.indices.filter { lines[$0].trimmingCharacters(in: .whitespaces).hasPrefix("```") }
        if fences.count % 2 == 1 {
            // Its language is still being written.
            if fences.last == lines.count - 1 { lines.removeLast() }
            return lines.joined(separator: "\n")
        }
        if let s = lines.last, !isRow(s) { lines[lines.count - 1] = closed(s) }
        let last = (lines.last ?? "").trimmingCharacters(in: .whitespaces)
        // A sign that may become a list, a title, a quote, a line or some code; and a row of a table, shown when it is whole.
        if last.hasPrefix("|") || last.wholeMatch(of: /[-+*]{1,3}|\d{1,3}[.)]?|#{1,6}|>|`{1,3}/) != nil { lines.removeLast() }
        // The first row is a table only when the line below it says so.
        if let row = lines.lastIndex(where: { !$0.isEmpty }), isRow(lines[row]), row == 0 || !isRow(lines[row - 1]) { lines.removeSubrange(row...) }
        return lines.joined(separator: "\n")
    }

    private static func isRow(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).hasPrefix("|") }

    /// Closes what is open at the end of a line, or leaves it out when there is nothing inside yet.
    private static func closed(_ line: String) -> String {
        // A link shows its words. The address comes later.
        var s = line.replacing(/\[([^\[\]]+)\]\([^)\s]*$/) { String($0.1) }.replacing(/!?\[([^\[\]]*)$/) { String($0.1) }
        // The first half of a sign, not the second.
        if s.contains(/\S.*\s\*$/) { s.removeLast() }
        func close(_ sign: String) {
            while s.last?.isWhitespace == true { s.removeLast() }
            if s.hasSuffix(sign) { s.removeLast(sign.count) } else { s += sign }
        }
        if s.count(where: { $0 == "`" }) % 2 == 1 { close("`"); return s }
        let words = s.replacing(/`[^`]*`/, with: "")
        guard words.matches(of: /\*\*/).count % 2 == 1 else { return s }
        // Half of the closing sign.
        if s.hasSuffix("*"), !s.hasSuffix("**") { s.removeLast() }
        close("**")
        return s
    }
}
