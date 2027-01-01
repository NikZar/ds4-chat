import Foundation

/// One reply of the model, put together from the pieces the server sends. It only
/// reads: what the window shows meanwhile, and when, is for the engine.
struct ReplyReader {
    /// What the last piece added to.
    enum Piece { case thought, text, other }

    private(set) var reasoning = "", content = "", finish = ""
    /// The thought went round in circles, and reading stopped there.
    private(set) var looped = false
    private var parts: [Int: ToolCall] = [:]
    var stats = TurnStats()
    private var loops = LoopDetector()
    /// Whether a thought that repeats itself ends the reading. Not at the last attempt: then it is taken as it comes.
    let escapesLoops: Bool

    init(escapesLoops: Bool) { self.escapesLoops = escapesLoops }

    mutating func take(_ e: ChatEvent) -> Piece {
        switch e {
        case .reasoning(let s):
            reasoning += s
            if escapesLoops, loops.append(s) { looped = true }
            return .thought
        case .content(let s):
            content += s
            return .text
        // A call arrives in pieces too, each for the call with its number.
        case .toolCall(let i, let callID, let name, let arguments):
            var c = parts[i] ?? ToolCall(id: "", name: "", arguments: "")
            c.id += callID; c.name += name; c.arguments += arguments
            parts[i] = c
        case .finish(let s): finish = s
        case .usage(let p, let cached, let n):
            stats.promptTokens = p
            stats.cachedTokens = cached
            stats.completionTokens = n
        }
        return .other
    }

    /// Nothing to show yet.
    var isEmpty: Bool { reasoning.isEmpty && content.isEmpty }

    /// The calls the model asked for, in its order. One cut short by the token limit must not reach the user.
    var calls: [ToolCall] { finish == "tool_calls" ? parts.sorted { $0.key < $1.key }.map(\.value) : [] }

    /// It ended by itself with nothing for the user and nothing to do: a thought at most. Seen
    /// with tokens counted and never sent, perhaps a call ds4-server could not read. It is not the end of the work.
    var cameOutEmpty: Bool {
        !looped && finish != "length" && calls.isEmpty && content.allSatisfy(\.isWhitespace)
    }

    /// How long the window may wait before it shows what has arrived. The model leaves little of the
    /// graphics memory: when it runs out, macOS throws frames away, so the fewer the better. Seven a second
    /// are enough to follow a reply, two for a thought. A long text takes longer to lay out.
    var pause: Duration { .milliseconds(content.isEmpty ? 500 : min(140 + content.utf8.count / 100, 300)) }

    /// How long the first word took, and how fast the others came.
    mutating func time(first: Duration, rest: Duration) {
        stats.firstTokenSeconds = first / .seconds(1)
        let t = rest / .seconds(1)
        if t > 0 { stats.tokensPerSecond = Double(stats.completionTokens) / t }
    }
}
