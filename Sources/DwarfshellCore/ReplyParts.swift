import Foundation

/// What a reply is made of: its text, and the few things the model may ask the app
/// to draw. The model writes them, perhaps led by a page it has read, so each is one
/// of a short list, with plain values, and whatever else it writes stays text.
public enum ReplyPart: Equatable, Sendable {
    public enum NoteKind: String, Sendable { case info, warning, done }

    public struct PlanStep: Equatable, Sendable {
        public enum State: String, Sendable { case done, doing, todo }
        public let state: State
        public let text: String
    }

    public enum ChartKind: String, Sendable { case bar, line }
    public struct ChartPoint: Equatable, Sendable {
        public let label: String
        public let value: Double
    }

    case text(String)
    /// An address of the web to set apart. The words are the model's; the site is read from the address.
    case link(URL, title: String)
    /// A few numbers, which the app draws by itself.
    case chart(title: String, ChartKind, unit: String, [ChartPoint])
    /// What the agent means to do, step by step, and how far it is. Words only.
    case plan(String, [PlanStep])
    /// A picture among the files of the project. Never an address: the app must not fetch what the model names.
    case image(path: String, caption: String)
    case file(path: String)
    /// A session of the project, by its name.
    case program(name: String)
    case note(NoteKind, String)
    /// Messages the user may want to send next. A label is the whole message.
    case choices([String])

    /// A block of code in this language is a request to draw.
    public static let language = "show"
    static let longestPath = 300, longestCaption = 200, longestNote = 600, longestChoice = 200, mostChoices = 4, longestStep = 160, mostSteps = 12, longestAddress = 500, longestLabel = 40, mostPoints = 24

    /// `growing` is a reply still on its way: a request not yet closed is not shown as code for a moment.
    /// `root` is the folder of a light project, which the model knows by its whole path.
    public static func parts(_ text: String, growing: Bool = false, root: String? = nil) -> [ReplyPart] {
        var out: [ReplyPart] = [], plain: [String] = []
        func flush() {
            let t = plain.joined(separator: "\n")
            if !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.append(.text(t)) }
            plain = []
        }
        let lines = text.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("```") else { plain.append(lines[i]); i += 1; continue }
            // The same blocks as MarkdownBlock: one ends at a line that is its fence alone.
            let fence = String(t.prefix { $0 == "`" })
            let end = lines[(i + 1)...].firstIndex { $0.trimmingCharacters(in: .whitespaces) == fence }
            let isRequest = fence == "```" && t.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased() == language
            if isRequest, let end, let p = request(Array(lines[(i + 1)..<end]), root: root) {
                flush(); out.append(p)
            } else if isRequest, end == nil, growing {
                break
            } else {
                plain.append(contentsOf: lines[i...(end ?? lines.count - 1)])
            }
            i = (end ?? lines.count - 1) + 1
        }
        flush()
        return out
    }

    /// The last plan in a text, if it has one.
    public static func plan(in text: String) -> ReplyPart? {
        guard text.contains("```" + language) else { return nil }
        return parts(text).last { if case .plan = $0 { true } else { false } }
    }

    /// A text that says nothing but a plan: what the agent writes again before each command.
    public static func isOnlyPlan(_ text: String) -> Bool {
        guard text.contains("```" + language) else { return false }
        let all = parts(text)
        return !all.isEmpty && all.allSatisfy { if case .plan = $0 { true } else { false } }
    }

    /// Where the plans of a chat are drawn. The agent writes its plan again as it goes on: each request shows
    /// only the latest, once, above its first steps, so that it stays in its place while the steps grow under it.
    public struct Plans: Equatable, Sendable {
        /// By the steps they stand above.
        public var above: [String: ReplyPart] = [:]
        /// Replies whose own plan is not drawn: a later one replaced it, or it is above the steps.
        public var hidden: Set<UUID> = []
        /// The steps of the last request, which the agent may be at work on.
        public var current: String?
    }

    public static func plans(in parts: [ChatPart]) -> Plans {
        var out = Plans(), first: String?, latest: ReplyPart?, replies: [UUID] = []
        func close() {
            if let first, let latest { out.above[first] = latest; out.hidden.formUnion(replies) } else { out.hidden.formUnion(replies.dropLast()) }
            out.current = first
            first = nil; latest = nil; replies = []
        }
        for p in parts {
            switch p {
            case .user: close()
            case .steps(let s, _):
                if first == nil { first = p.id }
                if let l = s.last(where: { $0.plan != nil })?.plan { latest = l }
            case .reply(let m): if let l = plan(in: m.text) { latest = l; replies.append(m.id) }
            case .summary: break
            }
        }
        close()
        return out
    }

    /// Nil for anything but the exact forms: it is then shown as the code it is.
    static func request(_ lines: [String], root: String? = nil) -> ReplyPart? {
        let lines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if lines.first?.lowercased().hasPrefix("chart:") == true { return chart(lines) }
        // A model sometimes writes the key once, alone, and a choice on each line under it.
        if let head = lines.first?.trimmingCharacters(in: .whitespaces).lowercased(), head == "choice:" || head == "choices:" {
            let all = lines.dropFirst().map { l -> String? in
                var t = l.trimmingCharacters(in: .whitespaces)[...]
                if t.hasPrefix("- ") || t.hasPrefix("* ") { t = t.dropFirst(2) }
                return words(String(t), longestChoice)
            }
            return (1...mostChoices).contains(all.count) && !all.contains(nil) && Set(all).count == all.count ? .choices(all.compactMap(\.self)) : nil
        }
        var pairs: [(key: String, value: String)] = []
        for l in lines where !l.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let colon = l.firstIndex(of: ":") else { return nil }
            var v = l[l.index(after: colon)...].trimmingCharacters(in: .whitespaces)[...]
            // A model often puts a value between quotes.
            for (a, b) in [("\"", "\""), ("'", "'"), ("`", "`"), ("“", "”")] where v.count >= 2 && v.hasPrefix(a) && v.hasSuffix(b) {
                v = v.dropFirst().dropLast(); break
            }
            pairs.append((l[..<colon].trimmingCharacters(in: .whitespaces).lowercased(), v.trimmingCharacters(in: .whitespaces)))
        }
        // A plan keeps the order of its lines: a sentence, if any, and then the steps.
        if pairs.contains(where: { PlanStep.State(rawValue: $0.key) != nil }) {
            let title = pairs[0].key == "plan" ? words(pairs[0].value, longestCaption) : ""
            let steps = pairs.dropFirst(pairs[0].key == "plan" ? 1 : 0).map { p in PlanStep.State(rawValue: p.key).flatMap { s in words(p.value, longestStep).map { PlanStep(state: s, text: $0) } } }
            guard let title, (1...mostSteps).contains(steps.count), !steps.contains(nil) else { return nil }
            return .plan(title, steps.compactMap(\.self))
        }
        // The two lines of a form may come in either order.
        let keys = pairs.map(\.key), sorted = keys.sorted()
        func raw(_ k: String) -> String { pairs.first { $0.key == k }?.value ?? "" }
        func value(_ k: String, _ longest: Int) -> String? { words(raw(k), longest) }
        switch sorted {
        case ["image"], ["caption", "image"]:
            guard let p = path(raw("image"), root: root) else { return nil }
            if keys.count == 2 { return value("caption", longestCaption).map { .image(path: p, caption: $0) } }
            return .image(path: p, caption: "")
        case ["file"]: return path(raw("file"), root: root).map { .file(path: $0) }
        case ["program"]: return value("program", 60).map { .program(name: $0) }
        case ["link"], ["link", "title"]:
            guard let u = address(raw("link"), local: root != nil) else { return nil }
            if keys.count == 2 { return value("title", longestCaption).map { .link(u, title: $0) } }
            return .link(u, title: "")
        case ["note"], ["kind", "note"]:
            guard let t = value("note", longestNote) else { return nil }
            if keys.count == 2 { return NoteKind(rawValue: raw("kind").lowercased()).map { .note($0, t) } }
            return .note(.info, t)
        default:
            guard !keys.isEmpty, keys.count <= mostChoices, keys.allSatisfy({ $0 == "choice" }) else { return nil }
            let all = pairs.compactMap { words($0.value, longestChoice) }
            return all.count == keys.count && Set(all).count == all.count ? .choices(all) : nil
        }
    }

    /// An address the user may open in their own browser. Plain letters only, so that its site reads as it is, and
    /// no name before the site, which would read as one. An address of this Mac only where the user's browser reaches it.
    public static func address(_ s: String, local: Bool) -> URL? {
        guard s.count <= longestAddress, s.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 127 }), let u = URL(string: s), let c = URLComponents(string: s),
              let scheme = c.scheme?.lowercased(), let host = c.host?.lowercased(), !host.isEmpty, c.user == nil, c.password == nil else { return nil }
        let isLocal = host == "localhost" || host.hasSuffix(".localhost") || host == "::1" || host == "[::1]" || host == "127.0.0.1"
        return (isLocal ? local && scheme == "http" : scheme == "https" && host.contains(".")) ? u : nil
    }

    /// A link the model wrote inside its text: the words are its own, and so is where they lead. What is shown
    /// always has the address, so the words cannot stand for another place; an address that a card would not
    /// open is not a link here either, only text. An address of this Mac never opens from the text: the text does not
    /// know whether your browser reaches it, as a card of a light project does.
    public static func written(_ words: String, to target: URL) -> (shown: String, opens: URL?) {
        let whole = target.absoluteString, opens = address(whole, local: false)
        let said = words.trimmingCharacters(in: .whitespaces)
        if said == whole || said + "/" == whole { return (words, opens) }
        return ("\(words) (\(whole.count > 90 ? whole.prefix(89) + "…" : whole))", opens)
    }

    /// "chart:" and a title, perhaps "kind:" and "unit:", then a line for each number: its label, a colon, the number.
    static func chart(_ lines: [String]) -> ReplyPart? {
        var kind = ChartKind.bar, unit = "", points: [ChartPoint] = [], inHead = true
        let title = lines[0].dropFirst(6).trimmingCharacters(in: .whitespaces)
        guard title.isEmpty || words(title, longestCaption) != nil else { return nil }
        for l in lines.dropFirst() {
            // The label may hold a colon: the number is after the last one.
            guard let colon = l.lastIndex(of: ":") else { return nil }
            let key = l[..<colon].trimmingCharacters(in: .whitespaces), v = l[l.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if inHead, key.lowercased() == "kind" { guard let k = ChartKind(rawValue: v.lowercased()) else { return nil }; kind = k; continue }
            if inHead, key.lowercased() == "unit" { guard let u = words(v, 12) else { return nil }; unit = u; continue }
            inHead = false
            guard let label = words(key, longestLabel), let n = Double(v), n.isFinite, abs(n) < 1e15 else { return nil }
            points.append(ChartPoint(label: label, value: n))
        }
        // A label names one point.
        guard (2...mostPoints).contains(points.count), Set(points.map(\.label)).count == points.count else { return nil }
        return .chart(title: title, kind, unit: unit, points)
    }

    /// Words to show as they are. Not those that could hide or turn around what is written.
    static func words(_ s: String, _ longest: Int) -> String? {
        guard !s.isEmpty, s.count <= longest, s.unicodeScalars.allSatisfy({ c in
            // The joiner is what holds an emoji together.
            c.value == 0x200D || ![.control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned].contains(c.properties.generalCategory)
        }) else { return nil }
        return s
    }

    /// A path from the folder of the project, which cannot go up or start elsewhere.
    static func path(_ s: String, root: String? = nil) -> String? {
        var p = s[...]
        if let root, p.hasPrefix(root + "/") { p = p.dropFirst(root.count + 1) } else if root == nil, p.hasPrefix("/project/") { p = p.dropFirst(9) }
        while p.hasPrefix("./") { p = p.dropFirst(2) }
        guard let w = words(String(p), longestPath), !w.hasPrefix("/"), !w.hasPrefix("~"), !w.hasSuffix("/"),
              w.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return nil }
        return w
    }
}

extension LightFiles {
    /// The bytes of one file of a light project. Nil if it is not a plain file inside the project, or too large.
    public static func read(_ root: String, _ path: String, limit: Int) -> Data? {
        guard ReplyPart.path(path) == path else { return nil }
        // Without waiting: the agent may have put there something that never answers, such as a pipe.
        let fd = open(root + "/" + path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        // What was opened is what is checked and read, whatever takes its place meanwhile.
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var s = stat(), name = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_size <= limit, fcntl(fd, F_GETPATH, &name) == 0,
              String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self).hasPrefix(root + "/") else { return nil }
        let d = (try? file.read(upToCount: limit + 1)) ?? Data()
        return d.count <= limit ? d : nil
    }
}

extension Workshop {
    /// The bytes of one file of an isolated project. Nil if it is not a plain file inside the project, or too large,
    /// or the workshop is off: it is not started for this.
    public func read(_ path: String, in project: String, limit: Int) async -> Data? {
        guard ReplyPart.path(path) == path, let t = try? TemporaryFolder() else { return nil }
        let out = t.url.appending(path: "out")
        guard let arguments = try? await script(AgentScript.readFile, project, [path, "\(limit)"]),
              let r = try? await transfer(limactl, arguments, output: out, limit: limit), r.status == 0 else { return nil }
        return try? Data(contentsOf: out)
    }
}
