import Foundation
import Observation

@MainActor @Observable
public final class ChatEngine {
    public enum Activity: Equatable, Sendable { case idle, reading, thinking, answering, compacting }

    public struct Queued: Identifiable, Sendable, Equatable {
        public let id = UUID()
        public let conversation: UUID
        public let text: String
        public let attachments: [Attachment]
    }

    public private(set) var conversations: [Conversation] = []
    public private(set) var queue: [Queued] = []
    public private(set) var activity = Activity.idle
    public private(set) var activeConversation: UUID?
    public var alert: String?
    public let server = ServerController()

    @ObservationIgnored private let store: ConversationStore
    @ObservationIgnored private var turn: Task<Void, Never>?

    public init(store: ConversationStore) {
        self.store = store
        do {
            let (all, bad) = try store.load()
            conversations = all
            if !bad.isEmpty { alert = "Conversazioni illeggibili, lasciate sul disco: \(bad.joined(separator: ", "))" }
        } catch {
            alert = "Non riesco a leggere le conversazioni: \(error.localizedDescription)"
        }
        server.onReady = { [weak self] in self?.pump() }
    }

    public var contextSize: Int {
        if case .ready(let n) = server.state { return n }
        return 0
    }

    public func conversation(_ id: UUID?) -> Conversation? { conversations.first { $0.id == id } }

    // MARK: Conversations

    public func newConversation(effort: Effort, systemPrompt: String? = nil) -> UUID {
        let c = Conversation(systemPrompt: systemPrompt ?? Conversation.defaultSystemPrompt(), effort: effort)
        conversations.insert(c, at: 0)
        return c.id
    }

    /// Only an empty conversation can change effort: later it would throw
    /// away the whole cached prefix.
    public func setEffort(_ e: Effort, for id: UUID) {
        update(id) { if $0.messages.isEmpty { $0.effort = e } }
    }

    public func delete(_ id: UUID) {
        if activeConversation == id { turn?.cancel() }
        queue.removeAll { $0.conversation == id }
        let saved = conversation(id)?.messages.isEmpty == false
        conversations.removeAll { $0.id == id }
        guard saved else { return }
        do { try store.delete(id) } catch { alert = error.localizedDescription }
    }

    private func update(_ id: UUID, _ f: (inout Conversation) -> Void) {
        guard let i = conversations.firstIndex(where: { $0.id == id }) else { return }
        f(&conversations[i])
    }

    private func save(_ id: UUID) {
        update(id) { $0.updatedAt = Date() }
        guard let c = conversation(id), !c.messages.isEmpty else { return }
        do { try store.save(c) } catch { alert = "Salvataggio non riuscito: \(error.localizedDescription)" }
    }

    // MARK: Queue

    /// Never blocks: messages wait while the model loads or works, and all
    /// those waiting for one conversation go out together, as in ds4-agent.
    public func send(_ text: String, attachments: [Attachment] = [], to id: UUID) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty || !attachments.isEmpty, conversation(id) != nil else { return }
        queue.append(Queued(conversation: id, text: t, attachments: attachments))
        pump()
    }

    public func unqueue(_ id: UUID) -> Queued? {
        guard let i = queue.firstIndex(where: { $0.id == id }) else { return nil }
        return queue.remove(at: i)
    }

    public func stop() { turn?.cancel() }

    public func shutdown() async {
        turn?.cancel()
        await turn?.value
        await server.stop()
    }

    /// Ask again for the last reply.
    public func regenerate(_ id: UUID) {
        guard turn == nil, server.client != nil, let c = conversation(id),
              c.messages.last?.role == .assistant, c.messages.dropLast().last?.role == .user,
              (c.compaction?.tailStart ?? 0) < c.messages.count - 1 else { return }
        update(id) { $0.messages.removeLast() }
        begin(id) { await self.reply(id) }
    }

    private func pump() {
        guard turn == nil, server.client != nil, let id = queue.first?.conversation else { return }
        let batch = queue.filter { $0.conversation == id }
        queue.removeAll { $0.conversation == id }
        let text = batch.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n")
        let message = Message(role: .user, text: text, attachments: batch.flatMap(\.attachments))
        begin(id) { await self.ask(message, id) }
    }

    private func begin(_ id: UUID, _ work: @escaping @MainActor () async -> Void) {
        activeConversation = id
        activity = .reading
        turn = Task {
            await work()
            self.activity = .idle
            self.activeConversation = nil
            self.turn = nil
            self.pump()
        }
    }

    // MARK: Turns

    private func ask(_ message: Message, _ id: UUID) async {
        guard var c = conversation(id) else { return }
        let ctx = contextSize, size = message.estimatedTokens
        update(id) {
            $0.messages.append(message)
            if $0.title.isEmpty {
                $0.title = Conversation.title(from: message.text.isEmpty
                    ? message.attachments.first?.name ?? "" : message.text)
            }
        }
        save(id)
        if size > ctx - Tokens.estimate(c.systemPrompt) - Compactor.reserve(ctx) - 256 {
            fail(id, "Il messaggio è troppo lungo per un contesto di \(ctx) token.")
            return
        }
        if c.contextUsed > 0, Compactor.shouldCompact(used: c.contextUsed + size, ctx: ctx) {
            // The new message is not part of what gets summarized.
            await compact(id, end: c.messages.count)
            if Task.isCancelled { fail(id, nil); return }
            c = conversation(id) ?? c
            if c.contextUsed + size > ctx - 256 {
                fail(id, "Il messaggio non entra nel contesto, nemmeno dopo la compattazione.")
                return
            }
        }
        await reply(id)
    }

    /// Record a turn without a reply; a nil error means the user stopped it.
    private func fail(_ id: UUID, _ error: String?) {
        var m = Message(role: .assistant, text: "")
        m.error = error
        m.interrupted = error == nil
        update(id) { $0.messages.append(m) }
        save(id)
    }

    private struct Reply {
        var reasoning = "", content = "", finish = "", looped = false
        var stats = TurnStats()
    }

    private func reply(_ id: UUID) async {
        guard let client = server.client, let first = conversation(id) else { return }
        let ctx = contextSize
        let promptSize = max(first.contextUsed, 0) + (first.messages.last?.estimatedTokens ?? 0)
        let room = max(ctx - promptSize - Compactor.reserve(ctx), 256)
        update(id) { $0.messages.append(Message(role: .assistant, text: "")) }

        var r = Reply()
        do {
            for attempt in 0..<3 {
                guard let c = conversation(id) else { return }
                r = Reply()
                activity = .reading
                try await receive(client.stream(c.wireMessages(upTo: c.messages.count - 1),
                                                effort: c.effort, maxTokens: room),
                                  into: &r, id: id, escapeLoops: attempt < 2)
                if !r.looped { break }
                // The API cannot close a thought from outside, so ask again
                // with a note. It becomes part of the fixed history.
                update(id) {
                    $0.messages[$0.messages.count - 2].note = LoopDetector.note
                    $0.messages[$0.messages.count - 1].reasoning = ""
                }
            }
            update(id) {
                let i = $0.messages.count - 1
                $0.messages[i].truncated = r.finish == "length"
                $0.messages[i].stats = r.stats
                $0.contextUsed = r.stats.promptTokens + r.stats.completionTokens
            }
        } catch {
            let stopped = Task.isCancelled
            update(id) {
                let i = $0.messages.count - 1
                $0.messages[i].interrupted = stopped
                if !stopped { $0.messages[i].error = error.localizedDescription }
                $0.contextUsed = promptSize + Tokens.estimate($0.messages[i].text)
            }
        }
        save(id)
        // Do it now, while the user reads, rather than before the next answer.
        if !Task.isCancelled, let c = conversation(id),
           Compactor.shouldCompact(used: c.contextUsed, ctx: ctx) {
            await compact(id, end: c.messages.count)
        }
    }

    private func receive(_ stream: AsyncThrowingStream<ChatEvent, Error>, into r: inout Reply,
                         id: UUID, escapeLoops: Bool) async throws {
        let clock = ContinuousClock(), start = clock.now
        var firstToken: ContinuousClock.Instant?, shown = start
        var loops = LoopDetector()
        func show() {
            update(id) {
                $0.messages[$0.messages.count - 1].reasoning = r.reasoning
                $0.messages[$0.messages.count - 1].text = r.content
            }
        }
        defer { show() }
        events: for try await e in stream {
            var changed = false
            switch e {
            case .reasoning(let s):
                r.reasoning += s
                changed = activity != .thinking
                if changed { activity = .thinking }
                if escapeLoops, loops.append(s) { r.looped = true; break events }
            case .content(let s):
                r.content += s
                changed = activity != .answering
                if changed { activity = .answering }
            case .finish(let s): r.finish = s
            case .usage(let p, let cached, let n):
                r.stats.promptTokens = p
                r.stats.cachedTokens = cached
                r.stats.completionTokens = n
            }
            if firstToken == nil, !(r.reasoning.isEmpty && r.content.isEmpty) { firstToken = clock.now }
            // Fifteen redraws a second are enough to look continuous.
            if changed || clock.now - shown > .milliseconds(66) { show(); shown = clock.now }
        }
        try Task.checkCancellation()
        if let firstToken {
            r.stats.firstTokenSeconds = (firstToken - start) / .seconds(1)
            let t = (clock.now - firstToken) / .seconds(1)
            if t > 0 { r.stats.tokensPerSecond = Double(r.stats.completionTokens) / t }
        }
    }

    // MARK: Compaction

    public func compactNow(_ id: UUID) {
        guard turn == nil, let c = conversation(id), c.contextUsed > 0 else { return }
        begin(id) { await self.compact(id, end: c.messages.count) }
    }

    /// Summarize messages before `end`, reusing the cached prefix. On failure
    /// the conversation keeps its full history.
    private func compact(_ id: UUID, end: Int) async {
        guard let client = server.client, let c = conversation(id) else { return }
        activity = .compacting
        let ctx = contextSize
        let ask = WireMessage(role: "user", text: Compactor.prompt)
        let room = ctx - c.contextUsed - Tokens.estimate(Compactor.prompt) - 64
        let limit = min(room, Compactor.summaryBudget(ctx) + Compactor.thinkingTokens)
        do {
            guard limit >= 256 else { throw ChatError("non c'è più spazio per il riassunto") }
            var summary = "", finish = ""
            for try await e in client.stream(c.wireMessages(upTo: end) + [ask], effort: c.effort, maxTokens: limit) {
                if case .content(let s) = e { summary += s }
                if case .finish(let s) = e { finish = s }
            }
            try Task.checkCancellation()
            summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
            guard finish == "stop", !summary.isEmpty else { throw ChatError("riassunto incompleto") }
            let start = Compactor.tailStart(Array(c.messages[..<end]), from: c.compaction?.tailStart ?? 0, ctx: ctx)
            update(id) {
                $0.compaction = Compaction(summary: summary, tailStart: start)
                $0.contextUsed = Tokens.estimate($0.systemPrompt) + Tokens.estimate(Compactor.wrap(summary)) +
                    $0.messages[start..<end].reduce(0) { $0 + $1.estimatedTokens }
            }
            save(id)
        } catch {
            if !Task.isCancelled { alert = "Compattazione non riuscita: \(error.localizedDescription)" }
        }
        activity = .reading
    }
}
