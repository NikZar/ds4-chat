import Foundation

/// Mistral accepts only these levels. "none" is deliberately missing: Nano
/// reasons anyway and the server then returns the reasoning as answer text.
public enum Effort: String, Codable, CaseIterable, Sendable {
    case low, high, max
}

public struct Attachment: Codable, Identifiable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case text, image }
    public var id = UUID()
    public var name: String
    public var kind: Kind
    public var text: String?
    public var data: Data?
    public var mime: String?
    public var tokens: Int

    public init(name: String, text: String) {
        self.name = name; kind = .text; self.text = text; tokens = Tokens.estimate(text)
    }
    public init(name: String, image: Data, mime: String, tokens: Int) {
        self.name = name; kind = .image; data = image; self.mime = mime; self.tokens = tokens
    }
}

public struct Message: Codable, Identifiable, Sendable, Equatable {
    public enum Role: String, Codable, Sendable { case user, assistant }
    public var id = UUID()
    public var role: Role
    public var text: String
    public var attachments: [Attachment] = []
    /// Shown in the UI only. Sending it back would break prefix reuse.
    public var reasoning = ""
    /// Text for the model that follows the user's own words.
    public var note: String?
    public var interrupted = false
    public var truncated = false
    public var error: String?
    public var stats: TurnStats?

    public init(role: Role, text: String, attachments: [Attachment] = []) {
        self.role = role; self.text = text; self.attachments = attachments
    }

    /// The exact text sent to the model, which must never change afterwards.
    public var wireText: String {
        if role == .assistant {
            if !text.isEmpty { return text }
            return "[The reply was interrupted before it started.]"
        }
        var parts = attachments.compactMap { a in
            a.kind == .text ? "<file name=\"\(a.name)\">\n\(a.text ?? "")\n</file>" : nil
        }
        if !text.isEmpty { parts.append(text) }
        if let note { parts.append(note) }
        return parts.joined(separator: "\n\n")
    }

    var failed: Bool { role == .assistant && error != nil && text.isEmpty }

    public var estimatedTokens: Int {
        Tokens.estimate(wireText) + 4 +
            attachments.reduce(0) { $0 + ($1.kind == .image ? $1.tokens : 0) }
    }
}

public struct TurnStats: Codable, Sendable, Equatable {
    public var promptTokens = 0
    public var cachedTokens = 0
    public var completionTokens = 0
    public var firstTokenSeconds = 0.0
    public var tokensPerSecond = 0.0
}

public struct Compaction: Codable, Sendable, Equatable {
    public var summary: String
    /// First message still sent verbatim.
    public var tailStart: Int
}

public struct Conversation: Codable, Identifiable, Sendable, Equatable {
    public var id = UUID()
    public var title = ""
    public var createdAt = Date()
    public var updatedAt = Date()
    /// System prompt and effort sit at the head of the prompt, so they stay
    /// fixed for the whole conversation.
    public var systemPrompt: String
    public var effort: Effort
    public var messages: [Message] = []
    public var compaction: Compaction?
    public var contextUsed = 0

    public init(systemPrompt: String, effort: Effort) {
        self.systemPrompt = systemPrompt; self.effort = effort
    }

    public static func title(from text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.count > 60 ? String(t.prefix(59)) + "…" : t
    }

    public static func defaultSystemPrompt(now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss zzz"
        return """
            You are a helpful assistant in a private chat running on the user's Mac. \
            Reply in the user's language. Be accurate and direct, say so when you are \
            not sure, and use Markdown only when it helps. You have no tools and no \
            Internet access: work from the conversation and the attached files.

            Current local date and time at session start: \(f.string(from: now)). \
            Use this only when date or time matters.
            """
    }

    public func wireMessages(upTo end: Int? = nil) -> [WireMessage] {
        var out = [WireMessage(role: "system", text: systemPrompt)]
        var start = 0
        if let compaction {
            out.append(WireMessage(role: "user", text: Compactor.wrap(compaction.summary)))
            start = compaction.tailStart
        }
        let end = end ?? messages.count
        guard start < end else { return out }
        for (i, m) in messages[start..<end].enumerated() {
            // A question that failed without any reply never reached the model.
            let next = start + i + 1
            if m.failed || (m.role == .user && next < messages.count && messages[next].failed) { continue }
            let images = m.attachments.filter { $0.kind == .image }.compactMap { a in
                a.data.map { "data:\(a.mime ?? "image/png");base64,\($0.base64EncodedString())" }
            }
            out.append(WireMessage(role: m.role.rawValue, text: m.wireText, images: images))
        }
        return out
    }
}

public enum Tokens {
    /// The server has no tokenizer endpoint. Three bytes per token errs on the
    /// high side for prose; real usage replaces the estimate after each turn.
    public static func estimate(_ s: String) -> Int { (s.utf8.count + 2) / 3 }
}
