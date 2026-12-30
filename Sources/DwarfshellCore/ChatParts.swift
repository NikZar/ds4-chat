import Foundation

/// One thing the agent did on its way to a reply: a thought, a command, or a thought that led to one.
public struct ChatStep: Identifiable, Sendable, Equatable {
    public let id: String
    public var reasoning = ""
    /// Nil for a thought alone.
    public var call: ToolCall?
    /// The message with the result. Nil while the command has not ended.
    public var result: Message?
    /// The plan the agent wrote before this command, when it said nothing else.
    public var plan: ReplyPart?

    public var failed: Bool { result?.record?.failed ?? false }
}

/// A chat as it is read: what comes between a question and its reply is a single part, which the user may open.
public enum ChatPart: Identifiable, Sendable, Equatable {
    case user(Message)
    /// `after` is the part before them: it names them before the first one is there. None yet means that the model is still at the first thought.
    case steps([ChatStep], after: String)
    case reply(Message)
    /// From here on the model reads the messages in full.
    case summary(String)

    public var id: String {
        switch self {
        case .user(let m), .reply(let m): m.id.uuidString
        case .steps(_, let after): "steps " + after
        case .summary: "summary"
        }
    }

    /// `live`: a reply is on its way, so there is always a line that says what the model is doing.
    public static func parts(of c: Conversation, live: Bool = false) -> [ChatPart] {
        var all: [ChatPart] = [], run: [ChatStep] = []
        func close() {
            if !run.isEmpty { all.append(.steps(run, after: all.last?.id ?? "")); run = [] }
        }
        for (i, m) in c.messages.enumerated() {
            if let k = c.compaction, k.tailStart == i { close(); all.append(.summary(k.summary)) }
            switch m.role {
            case .user: close(); all.append(.user(m))
            case .tool:
                if let s = run.lastIndex(where: { $0.result == nil && $0.call != nil && $0.call?.id == m.record?.callID }) { run[s].result = m }
                else { run.append(ChatStep(id: m.id.uuidString, result: m)) }
            case .assistant:
                let calls = m.toolCalls ?? []
                var reasoning = m.reasoning
                // A plan written again before a command is not a reply: it would cut the steps at every command.
                let plan = !calls.isEmpty && ReplyPart.isOnlyPlan(m.text) ? ReplyPart.plan(in: m.text) : nil
                // What the agent tells the user is never put away with the steps.
                if calls.isEmpty || (plan == nil && !m.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || m.error != nil || m.interrupted || m.truncated {
                    if !reasoning.isEmpty { run.append(ChatStep(id: m.id.uuidString, reasoning: reasoning)) }
                    close()
                    all.append(.reply(m))
                    reasoning = ""
                }
                for (n, call) in calls.enumerated() {
                    run.append(ChatStep(id: "\(m.id.uuidString) \(n)", reasoning: n == 0 ? reasoning : "", call: call, plan: n == 0 ? plan : nil))
                }
            }
        }
        close()
        if let k = c.compaction, k.tailStart == c.messages.count { all.append(.summary(k.summary)) }
        guard live else { return all }
        var end = all.count
        if case .reply(let m) = all.last, m.text.isEmpty, m.error == nil, !m.interrupted { end -= 1 } else if case .reply = all.last { return all }
        if end > 0, case .steps = all[end - 1] { return all }
        all.insert(.steps([], after: end > 0 ? all[end - 1].id : ""), at: end)
        return all
    }

    public var hasCommands: Bool { if case .steps(let s, _) = self { s.contains { $0.call != nil || $0.result != nil } } else { false } }
}

/// How a command is called in one line. The command itself is always shown whole next to it, or a click away.
public enum CommandName: Sendable, Equatable {
    case python, javaScript, shell
    /// Its first line.
    case line(String)

    public init(_ command: String) {
        let line = command.split(separator: "\n").lazy.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        // A script written inside the command: its first line says only "here it comes".
        let program = line.replacing(/^cd [^;&|]+&& */, with: "")
        self = if program.contains(/^python3?( -\w*)* *(<<|-c\b)|^python3?( -\w*)* -c\b/) { .python }
        else if program.contains(/^node( -\w*)* *(<<|-e\b)|^node( -\w*)* -e\b/) { .javaScript }
        else if program.contains(/^(ba|z)?sh( -\w*)* *<</) { .shell }
        else { .line(line) }
    }
}
