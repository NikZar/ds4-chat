import DS4Link
import Foundation

/// What a phone can see and do in the app. The host asks only this, so
/// whatever is not here is out of a phone's reach.
@MainActor
public protocol RemoteDesk: AnyObject {
    func remoteState() -> MacState
    /// What the Mac is asking now. `key` changes with every new question.
    func remoteQuestion() -> (key: String, question: MacQuestion)?
    func remoteChat(_ id: UUID) -> Conversation?
    func remoteLive() -> Live?
    /// Nil when the chat or the project does not exist.
    /// `later` waits for the end of the work under way. Otherwise the agent reads it before its next step.
    func remoteAsk(_ text: String, chat: UUID?, project: String?, reasoning: Reasoning?, later: Bool) -> UUID?
    func remoteStop(_ chat: UUID)
    /// Once, never for good. False when the question is not there any more.
    /// A `correction` goes only with a no to a command.
    func remoteAnswer(_ key: String, allows: Bool, correction: String?) -> Bool
    /// Nil when the project does not exist. It may wait for the guardian.
    func remoteSettings(_ project: String) async -> ProjectPage?
    /// Already checked and signed. Nil when it is done.
    func remoteChange(_ c: ProjectChange, in project: String) async -> ChangeProblem?
    /// Somebody is using the app from afar.
    func remoteUsed()
}

extension ChatEngine {
    public var remoteQuestion: (key: String, question: MacQuestion)? {
        guard let q = question, let p = proposal else { return nil }
        if activity == .confirming {
            // An iPhone of version 0.1 writes “never on the Mac” under every command.
            // Here it would not be true, so this yes is given only on the Mac.
            // So is the one to a download, or to an action of a service, which that version would show as an ordinary command.
            guard lightFolder(p.project) == nil, !p.addsBrowser, p.door == nil else { return nil }
            let staysOn = p.session == nil ? nil : String(localized: "It stays on after the reply, until you stop it on the Mac or after two hours without activity.")
            return (q.id, MacQuestion(chat: p.conversation, project: p.project, subject: .command(p.command, warning: p.warning ?? staysOn)))
        }
        guard let r = siteRequests.first else { return nil }
        return (q.id, MacQuestion(chat: p.conversation, project: p.project, subject: .site(host: r.host, sends: r.level != .read, method: r.method, path: r.path)))
    }

    public var remoteLive: Live? {
        guard let activeConversation, !incomingText.isEmpty else { return nil }
        return Live(chat: activeConversation, text: incomingText)
    }

    public func fillRemote(_ s: inout MacState) {
        s.model = switch server.state {
        case .stopped, .stopping: .off
        case .starting: .loading
        case .ready: .ready
        case .failed(let why): .failed(why)
        }
        s.activity = switch activity {
        case .idle: .idle
        case .reading: .reading
        case .thinking: .thinking
        case .answering: .answering
        case .compacting: .compacting
        case .confirming: .confirming
        case .saving: .saving
        case .running: .running
        case .restoring: .restoring
        }
        s.active = activeConversation
        s.chats = conversations.filter { !$0.messages.isEmpty }.sorted { $0.updatedAt > $1.updatedAt }.prefix(200)
            .map { .init(id: $0.id, title: $0.title, project: $0.project, updatedAt: $0.updatedAt, reasoning: Reasoning(rawValue: $0.effort.rawValue)) }
        s.waiting = queue.map { .init(id: $0.id, chat: $0.conversation, text: $0.text, entersAtNextStep: entersAtNextStep($0)) }
        s.corrects = true
    }

    /// Only its own reply: another chat may be working.
    public func stop(_ chat: UUID) { if activeConversation == chat { stop() } }
}

extension ProjectPage {
    public init(_ project: String, asksEverything: Bool, rules: WebRules?) {
        self.init(project: project, asksEverything: asksEverything, web: rules.flatMap { Web(rawValue: $0.mode.rawValue) },
                  sites: rules?.sites.map { .init(host: $0.host, sends: $0.level == .send) } ?? [])
    }
}

extension Places {
    /// What a phone may ask of the guardian. The rules are read again, so that
    /// a change is done only when the guardian says so.
    public func change(_ c: ProjectChange, in project: String) async throws -> ChangeProblem? {
        guard c.isAllowed else { return .refused }
        if isLight(project) {
            // There a site can also receive any file, and only the Mac explains it.
            guard case .remove = c else { return .refused }
        }
        switch c {
        case .asksEverything: return .refused
        case .web(let w):
            guard let m = WebMode(rawValue: w.rawValue) else { return .refused }
            _ = try await workshop.setWeb(m, in: project)
        case .allow(let h):
            // Adding it again would take away more than the user meant to change.
            if try await web(in: project).sites.contains(where: { $0.host == h }) { return nil }
            switch try await add(h, in: project).refused {
            case .user: return .blocked
            case .list: return .dangerous
            case nil: break
            }
        case .remove(let h):
            if try await setSite(h, nil, in: project).contains(where: { $0.host == h }) { return .unavailable }
        }
        return nil
    }
}

extension Conversation {
    static let remoteMessages = 80, remoteText = 100_000
    /// Only the outcomes that every phone knows.
    static func remoteOutcome(_ o: CommandRecord.Outcome) -> ChatMessage.Outcome { ChatMessage.Outcome(rawValue: o.rawValue) ?? .notRun }

    /// What a phone shows: no reasoning, no notes for the model, files by name only.
    func remoteMessages() -> (all: [ChatMessage], hasEarlier: Bool) {
        let shown = messages.compactMap { m -> ChatMessage? in
            var c = ChatMessage(id: m.id, kind: m.role == .user ? .user : m.role == .tool ? .command : .model, text: m.text)
            if c.text.count > Self.remoteText { c.text = String(c.text.prefix(Self.remoteText)) + "…" }
            c.files = m.attachments.map(\.name)
            c.command = m.record?.command
            c.outcome = m.record.map { Self.remoteOutcome($0.outcome) }
            c.exitCode = m.record?.exitCode
            c.error = m.error; c.interrupted = m.interrupted; c.truncated = m.truncated
            c.correction = m.correction; c.skippedForCorrection = m.record?.skippedForCorrection
            // A reply that only proposes a command, perhaps with its plan written again: the command follows.
            if m.role == .assistant, m.text.isEmpty || (m.toolCalls?.isEmpty == false && ReplyPart.isOnlyPlan(m.text)), m.error == nil, !m.interrupted, !m.truncated { return nil }
            return c
        }
        return (Array(shown.suffix(Self.remoteMessages)), shown.count > Self.remoteMessages)
    }
}
