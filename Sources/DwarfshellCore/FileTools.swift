import DS4Link
import Foundation

/// What a call asks of a file of the project: to read a part of it, to replace one
/// passage with another, or to make a new one. The app does the counting and the
/// matching itself; the file is read and written where the commands of the project
/// run, by a fixed script, so that the fence or the workshop decides what can be reached.
public struct FileUse: Sendable, Equatable {
    public enum Action: String, Sendable { case read = "read_file", edit = "edit_file", write = "write_file", search = "search_files" }
    public var action: Action
    public var path: String
    /// For a read: the first line, from 1, and how many.
    public var from = 1, lines = FilePage.usual
    /// For an edit.
    public var old = "", new = ""
    /// For a new file.
    public var content = ""
    /// For a search: the text to look for, as it is written. The path is then where to look, a folder or a file.
    public var query = ""

    static let names = Set([Action.read, .edit, .write].map(\.rawValue))
    /// The tool that only some chats have: a search of a text in the files.
    public static let searchName = Action.search.rawValue

    /// Nil when the call cannot be carried out as it is.
    init?(name: String, values o: [String: Any]) {
        guard let a = Action(rawValue: name), let p = o["path"] as? String ?? (a == .search ? "." : nil) else { return nil }
        let path = p.trimmingCharacters(in: .whitespaces)
        guard !path.isEmpty, path.utf8.count <= 1024, !path.contains("\0"), !path.contains(where: \.isNewline), path == VisibleText.of(path) else { return nil }
        action = a; self.path = path
        func number(_ v: Any?) -> Int? { (v as? Int) ?? (v as? String).flatMap { Int($0) } }
        switch a {
        case .read:
            if let n = number(o["from"]) { from = max(n, 1) }
            if let n = number(o["lines"]) { lines = min(max(n, 1), FilePage.most) }
        case .edit:
            guard let old = o["old"] as? String, let new = o["new"] as? String, !old.isEmpty, !old.contains("\0"), !new.contains("\0") else { return nil }
            self.old = old; self.new = new
        case .write:
            guard let c = o["content"] as? String, !c.contains("\0") else { return nil }
            content = c
        case .search:
            guard let q = o["query"] as? String, !q.isEmpty, q.utf8.count <= 400, !q.contains("\0"), !q.contains(where: \.isNewline) else { return nil }
            query = q
        }
    }

    /// For the user, in the question and among the steps: what it does, and with an edit or a new file the lines that go and those that come.
    public var shown: String {
        func marked(_ sign: String, _ text: String) -> String {
            FilePage.lines(of: text).map { sign + " " + $0 }.joined(separator: "\n")
        }
        switch action {
        case .read: return "\(action.rawValue) \(path)" + (from > 1 ? " from line \(from)" : "")
        case .edit: return "\(action.rawValue) \(path)\n" + marked("-", old) + "\n" + marked("+", new)
        case .write: return "\(action.rawValue) \(path)" + (content.isEmpty ? "" : "\n" + marked("+", content))
        case .search: return "\(action.rawValue) \(query)" + (path == "." ? "" : " in \(path)")
        }
    }
}

extension ToolCall {
    /// What it asks of a file. Nil when it is another tool or a call that cannot be carried out.
    public var file: FileUse? {
        guard FileUse.names.contains(name) || name == FileUse.searchName, let o = try? JSONSerialization.jsonObject(with: Data(arguments.utf8)) as? [String: Any] else { return nil }
        return FileUse(name: name, values: o)
    }
}

/// The programs that touch the file, where the commands of the project run. The path and
/// the content travel in base64, whose letters mean nothing to a shell: no text of the
/// model is ever read as a command. They are not among the files of the environment.
public enum FileScript {
    static let open = "@@dwarfshell-file@@", close = "@@end@@"
    /// A file larger than this is not read: its text would not fit in a few replies anyway.
    public static let mostRead = 512 * 1024
    /// A file larger than this is not written by these tools: it travels inside the text of a command.
    public static let mostWritten = 80 * 1024
    public enum Exit: Int { case missing = 90, notAFile = 91, tooLarge = 92, exists = 93, notWritten = 94, badPath = 97 }

    private static func path(_ p: String) -> String {
        "p=$(printf %s '\(Data(p.utf8).base64EncodedString())' | base64 -d) || exit \(Exit.badPath.rawValue)\n"
    }

    /// Prints the bytes of the file in base64, between two marks.
    public static func read(_ p: String) -> String {
        path(p) + """
            [ -e "$p" ] || exit \(Exit.missing.rawValue)
            [ -f "$p" ] || exit \(Exit.notAFile.rawValue)
            n=$(wc -c < "$p") || exit \(Exit.missing.rawValue)
            [ "$n" -le \(mostRead) ] || { echo "$n"; exit \(Exit.tooLarge.rawValue); }
            echo '\(open)'; base64 < "$p" || exit \(Exit.missing.rawValue); echo; echo '\(close)'
            """
    }

    /// Writes the file. A new one must not be there yet, and gets its folders.
    public static func write(_ p: String, _ content: Data, new: Bool) -> String {
        path(p) + (new ? """
            if [ -e "$p" ] || [ -L "$p" ]; then exit \(Exit.exists.rawValue); fi
            mkdir -p "$(dirname "$p")" || exit \(Exit.notWritten.rawValue)

            """ : "") + """
            printf %s '\(content.base64EncodedString())' | base64 -d > "$p" || exit \(Exit.notWritten.rawValue)
            """
    }

    /// The most lines a search gives back, and the most bytes of each.
    public static let mostFound = 60, longestFound = 240

    /// Prints the lines that hold the text, each as path:number:line, without the files of Git and those that are not text.
    public static func search(_ query: String, in p: String) -> String {
        path(p) + """
            q=$(printf %s '\(Data(query.utf8).base64EncodedString())' | base64 -d) || exit \(Exit.badPath.rawValue)
            [ -e "$p" ] || exit \(Exit.missing.rawValue)
            grep -rnIF --exclude-dir=.git --exclude-dir=__pycache__ --exclude-dir=node_modules -e "$q" -- "$p" 2>/dev/null | cut -c1-\(longestFound) | head -n \(mostFound + 1)
            exit 0
            """
    }

    /// The bytes between the marks, whatever else was printed around them.
    public static func bytes(in output: String) -> Data? {
        guard let a = output.range(of: open + "\n"), let b = output.range(of: "\n" + close, range: a.upperBound..<output.endIndex) else { return nil }
        return Data(base64Encoded: String(output[a.upperBound..<b.lowerBound]), options: .ignoreUnknownCharacters)
    }
}

/// A part of a file as the model reads it: each line after its number and a tab.
public enum FilePage {
    public static let usual = 120, most = 400
    static let longestLine = 2000

    /// To Swift the line end of Windows is one character, which is not "\n".
    static func lines(of text: String) -> [Substring] {
        var l = text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }
        if l.last == "" { l.removeLast() }
        return l
    }

    /// `room` is how many bytes the result may take: a page ends earlier than asked rather than lose its middle.
    public static func text(_ text: String, path: String, from: Int, lines wanted: Int, room: Int) -> String {
        let all = lines(of: text)
        guard !all.isEmpty else { return "\(path) is empty." }
        guard from <= all.count else { return "\(path) has only \(all.count) lines." }
        var out = "", last = from - 1
        for n in from...min(all.count, from + wanted - 1) {
            var line = String(all[n - 1])
            if line.utf8.count > longestLine { line = String(decoding: Data(line.utf8).prefix(longestLine), as: UTF8.self) + " [... this line goes on, \(line.utf8.count) bytes in all]" }
            let row = "\(n)\t\(line)\n"
            if n > from, out.utf8.count + row.utf8.count > room - 160 { break }
            out += row; last = n
        }
        let head = "\(path), lines \(from)-\(last) of \(all.count):\n"
        let foot = last < all.count ? "[There is more. To go on: \(FileUse.Action.read.rawValue) with \"from\": \(last + 1).]" : "[This is the end of the file.]"
        return head + VisibleText.of(out) + foot
    }
}

/// Replaces one passage of a text, which must be there exactly once.
public enum FileEdit {
    public enum Outcome: Equatable, Sendable {
        /// The new text, and the lines of it that changed.
        case done(String, lines: ClosedRange<Int>)
        /// Why not, for the model.
        case refused(String)
    }

    public static func apply(_ text: String, old: String, new: String) -> Outcome {
        guard old != new else { return .refused("\"old\" and \"new\" are the same text: nothing to change.") }
        var old = old, new = new
        var found = text.ranges(of: old)
        // A file with the line ends of Windows, and a passage written without them.
        if found.isEmpty, text.contains("\r\n"), !old.contains("\r\n") {
            old = old.replacing("\n", with: "\r\n"); new = new.replacing("\r\n", with: "\n").replacing("\n", with: "\r\n")
            found = text.ranges(of: old)
        }
        // A passage copied from a read with its line numbers: they are not in the file.
        if found.isEmpty {
            func bare(_ s: String) -> String? {
                let l = FilePage.lines(of: s)
                guard !l.isEmpty, l.allSatisfy({ $0.wholeMatch(of: /\d+\t.*/) != nil }) else { return nil }
                return l.map { String($0[$0.index(after: $0.firstIndex(of: "\t")!)...]) }.joined(separator: "\n") + (s.hasSuffix("\n") ? "\n" : "")
            }
            if let plain = bare(old), !text.ranges(of: plain).isEmpty {
                old = plain; new = bare(new) ?? new
                found = text.ranges(of: old)
            }
        }
        func line(_ i: String.Index) -> Int { text[..<i].utf8.reduce(1) { $0 + ($1 == 10 ? 1 : 0) } }
        if found.count > 1 {
            let places = found.prefix(8).map { String(line($0.lowerBound)) }.joined(separator: ", ")
            return .refused("\"old\" is in the file \(found.count) times, at lines \(places). It must be there only once: add the lines before or after it, copied exactly, until it is.")
        }
        guard let r = found.first else {
            // Where it may have meant: a line of the file that reads like the first line of the passage.
            let first = FilePage.lines(of: old).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
            let near = FilePage.lines(of: text).enumerated().filter { $0.element.trimmingCharacters(in: .whitespaces) == first }.prefix(5).map { String($0.offset + 1) }
            let hint = near.isEmpty ? "Read the file again and copy the lines exactly, with their spaces." :
                "Its first line looks like line \(near.joined(separator: ", ")) of the file, but what follows is different, or the spaces are. Read from there and copy the lines exactly."
            return .refused("\"old\" is not in the file as you wrote it. Nothing was changed. \(hint)")
        }
        let start = line(r.lowerBound), changed = text.replacingCharacters(in: r, with: new)
        let count = max(FilePage.lines(of: new).count, 1)
        return .done(changed, lines: start...(start + count - 1))
    }
}
