import DS4Link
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

/// One of the two tools. Its arguments are kept as the model wrote them, because
/// they are sent back and must not change.
public struct ToolCall: Codable, Sendable, Equatable {
    static let name = "run_in_workshop", sessionName = "session"
    public var id: String
    public var name: String
    public var arguments: String

    /// Nil when the call cannot be run as it is.
    public var command: String? {
        // The model sometimes adds a time limit. The app has its own.
        guard name == Self.name, let o = values, Set(o.keys).subtracting(["timeout"]) == ["command"] else { return nil }
        return Self.valid(o["command"])
    }

    /// What it asks of a session. Nil when it is another tool or a call that cannot be carried out.
    public var session: SessionUse? {
        guard name == Self.sessionName, let o = values, let a = (o["action"] as? String).flatMap(SessionUse.Action.init), let n = o["name"] as? String else { return nil }
        let title = n.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 40, title == VisibleText.of(title), !title.contains(where: \.isNewline) else { return nil }
        let command = Self.valid(o["command"])
        if a == .start, command == nil { return nil }
        return SessionUse(action: a, name: title, command: a == .start ? command : nil)
    }

    /// To be read by a person, whatever the call is.
    public var shown: String { command ?? session?.shown ?? file?.shown ?? (name.contains("__") || FileUse.names.contains(name) ? name + " " : "") + arguments }

    private var values: [String: Any]? { try? JSONSerialization.jsonObject(with: Data(arguments.utf8)) as? [String: Any] }

    private static func valid(_ command: Any?) -> String? {
        guard let c = command as? String, !c.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              c.utf8.count <= 64 * 1024, !c.contains("\0") else { return nil }
        return c
    }
}

/// What a call did with a session.
public struct SessionUse: Codable, Sendable, Equatable {
    public enum Action: String, Codable, Sendable { case start, read, stop }
    public var action: Action
    public var name: String
    /// Only for a start.
    public var command: String?
    public var shown: String { "session \(action.rawValue) \(name)" + (command.map { ": " + $0 } ?? "") }
}

public struct Message: Codable, Identifiable, Sendable, Equatable {
    public enum Role: String, Codable, Sendable { case user, assistant, tool }
    public var id = UUID()
    public var role: Role
    public var text: String
    public var attachments: [Attachment] = []
    /// Shown in the UI. Sent back only when `replaysReasoning` is set.
    public var reasoning = ""
    /// In plain chats ds4-server matches the visible text, and sending the
    /// reasoning would break prefix reuse. With a tool it needs the opposite.
    public var replaysReasoning: Bool?
    public var toolCalls: [ToolCall]?
    /// For role `tool`, whose `text` is exactly what the model reads.
    public var record: CommandRecord?
    /// For a user's message: the project as it was before the first command.
    public var snapshot: String?
    /// For a user's message: what the request did to the files.
    public var changes: FileChanges?
    /// For a user's message: what came of it, told to the user. Never sent to the model.
    public var recap: Recap?
    /// Text for the model that follows the user's own words.
    public var note: String?
    /// For a user's message: from here on the model runs with another steering than before in this chat. Never sent to the model.
    public var steeringChanged: Bool?
    /// From this message on another model answers.
    public var modelChanged: Bool?
    /// For a user's message: written while the agent worked, and read before its next step.
    /// It belongs to the request that was under way: copies, recaps and limits stay with that one.
    public var correction: Bool?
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
            if !text.isEmpty || toolCalls != nil { return text }
            return "[The reply was interrupted before it started.]"
        }
        var parts = attachments.compactMap { a in
            a.kind == .text ? "<file name=\"\(a.name)\">\n\(a.text ?? "")\n</file>" : nil
        }
        if !text.isEmpty { parts.append(text) }
        if let note { parts.append(note) }
        return parts.joined(separator: "\n\n")
    }

    /// A message of the user that starts a request of its own.
    public var isRequest: Bool { role == .user && correction != true }

    var failed: Bool { role == .assistant && error != nil && text.isEmpty && toolCalls == nil }

    public var estimatedTokens: Int {
        Tokens.estimate(wireText) + 4 +
            (replaysReasoning == true ? Tokens.estimate(reasoning) : 0) +
            (toolCalls ?? []).reduce(0) { $0 + Tokens.estimate($1.arguments) + 16 } +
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
    /// Missing in chats summarized before version 0.6.
    public var date: Date?
    /// The files carried over with the notes, as the model reads them. Written once: a later change of the
    /// files does not touch it. Only an experiment writes it, so far: see `ChatEngine.carriesFiles`.
    public var files: String?
    /// The request under way, in the user's own words, when its message gave way to the notes. Written once.
    public var request: String?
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
    /// Set when the chat has the tool. Fixed like the system prompt.
    public var project: String?
    /// The project's commands run on the Mac, in a fence. Fixed with it.
    public var isLight: Bool?
    /// The chat has the tool for sessions too. Fixed with the project: older chats never heard of it.
    public var hasSessions: Bool?
    /// The chat has the three tools for files too. Fixed with the project: older chats never heard of them.
    public var hasFileTools: Bool?
    /// The actions of services that the chat has as tools. Fixed by the first message.
    public var doorTools: [DoorTool]?
    public var messages: [Message] = []
    public var compaction: Compaction?
    /// Something the model must know with the next message.
    public var pendingNote: String?
    /// The steering the model had at the last request, as `ModelTuning.steeringMark`. What was read with it stays as it was.
    public var steering: String?
    /// The file of the model at the last request.
    public var weights: String?
    public var contextUsed = 0

    public init(systemPrompt: String, effort: Effort) {
        self.systemPrompt = systemPrompt; self.effort = effort
    }

    public static func title(from text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.count > 60 ? String(t.prefix(59)) + "…" : t
    }

    public func wireMessages(upTo end: Int? = nil) -> [WireMessage] {
        var out = [WireMessage(role: "system", text: systemPrompt)]
        var start = 0
        if let compaction {
            out.append(WireMessage(role: "user", text: Compactor.wrap(compaction.summary, files: compaction.files, request: compaction.request)))
            start = compaction.tailStart
        }
        let end = end ?? messages.count
        guard start < end else { return out }
        var open: [String] = []
        /// Every call needs a result. One is missing if the app died meanwhile.
        func close() {
            for id in open {
                out.append(WireMessage(role: "tool", text: "[No result was recorded. The command may or may not have run.]", toolCallID: id))
            }
            open = []
        }
        for (i, m) in messages[start..<end].enumerated() {
            // A question that failed without any reply never reached the model. With an empty one it did.
            let next = start + i + 1
            if m.role != .tool { close() }
            if m.failed || (m.role == .user && next < messages.count && messages[next].failed && messages[next].stats == nil) { continue }
            let images = m.attachments.filter { $0.kind == .image }.compactMap { a in
                a.data.map { "data:\(a.mime ?? "image/png");base64,\($0.base64EncodedString())" }
            }
            out.append(WireMessage(role: m.role.rawValue, text: m.wireText, images: images,
                                   reasoning: m.replaysReasoning == true ? m.reasoning : "",
                                   toolCalls: m.toolCalls ?? [], toolCallID: m.record?.callID))
            open.append(contentsOf: (m.toolCalls ?? []).map(\.id))
            if let r = m.record { open.removeAll { $0 == r.callID } }
        }
        close()
        return out
    }
}

public enum Tokens {
    /// The server has no tokenizer endpoint. Three bytes per token errs on the
    /// high side for prose; real usage replaces the estimate after each turn.
    public static func estimate(_ s: String) -> Int { (s.utf8.count + 2) / 3 }
}
