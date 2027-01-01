import Foundation

/// What fills the context. The total comes from the model; how it splits is
/// estimated from the length of the texts and fitted to that total.
public struct ContextUse: Sendable, Equatable {
    public enum Kind: CaseIterable, Sendable { case instructions, summary, user, attachments, notes, replies, reasoning, commands, results }
    public struct Part: Sendable, Equatable { public let kind: Kind, tokens: Int }

    /// The largest first, without the empty ones.
    public let parts: [Part]
    public let used: Int, size: Int
    /// Kept for asking the model to summarize.
    public let reserved: Int
    public var free: Int { max(size - used - reserved, 0) }

    public init(_ c: Conversation, size: Int) {
        let used = c.contextUsed
        self.used = used
        self.size = size
        reserved = max(min(size - Compactor.threshold(size), size - used), 0)
        let guess = Self.estimate(c), sum = guess.values.reduce(0, +)
        guard sum > 0, used > 0 else { parts = []; return }
        var fitted = Kind.allCases.map { k in Part(kind: k, tokens: (guess[k] ?? 0) * used / sum) }.sorted { $0.tokens > $1.tokens }
        // What rounding has left out.
        fitted[0] = Part(kind: fitted[0].kind, tokens: fitted[0].tokens + used - fitted.reduce(0) { $0 + $1.tokens })
        parts = fitted.filter { $0.tokens > 0 }
    }

    /// Counts what `wireMessages` sends.
    static func estimate(_ c: Conversation) -> [Kind: Int] {
        var n: [Kind: Int] = [:]
        func add(_ k: Kind, _ tokens: Int) { n[k, default: 0] += tokens }
        add(.instructions, Tokens.estimate(c.systemPrompt))
        if c.project != nil, let d = try? JSONSerialization.data(withJSONObject: ToolCall.schemas(light: c.isLight == true, sessions: c.hasSessions == true, files: c.hasFileTools == true, doors: c.doorTools ?? [])) { add(.instructions, (d.count + 2) / 3) }
        if let s = c.compaction { add(.summary, Tokens.estimate(Compactor.wrap(s.summary))); add(.results, Tokens.estimate(s.files ?? "")); add(.user, Tokens.estimate(s.request ?? "")) }
        let start = c.compaction?.tailStart ?? 0
        for (i, m) in c.messages.enumerated().dropFirst(start) {
            // A question that failed without any reply never reached the model.
            if m.failed || (m.role == .user && c.messages.indices.contains(i + 1) && c.messages[i + 1].failed) { continue }
            let text = Tokens.estimate(m.text) + 4
            switch m.role {
            case .user:
                add(.user, text)
                add(.notes, Tokens.estimate(m.note ?? ""))
                for a in m.attachments { add(.attachments, a.tokens) }
            case .tool: add(.results, text)
            case .assistant:
                add(.replies, m.text.isEmpty ? 0 : text)
                if m.replaysReasoning == true { add(.reasoning, Tokens.estimate(m.reasoning)) }
                for t in m.toolCalls ?? [] { add(.commands, Tokens.estimate(t.arguments) + 16) }
            }
        }
        return n
    }
}
