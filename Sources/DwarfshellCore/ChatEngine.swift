import Foundation
import Observation

@MainActor @Observable
public final class ChatEngine {
    public enum Activity: Equatable, Sendable { case idle, reading, thinking, answering, compacting, confirming, saving, running, restoring }

    /// A command that waits for the user, or is running after a yes.
    public struct Proposal: Identifiable, Sendable, Equatable {
        public let id = UUID()
        public let conversation: UUID
        public let project: String
        public let command: String
        /// Why the app asks, when it normally would not.
        public var warning: String?
    }

    /// What one message of the user has led to so far.
    private struct Request {
        var commands = 0, sites = 0, saved = false
        var asking: [String] = []
        var problem: String?
    }
    static let sitesPerRequest = 10
    /// After these many commands the app asks whether to go on.
    @ObservationIgnored public var commandsPerRequest = 25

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
    public private(set) var proposal: Proposal?
    /// Sites that the running command is waiting for. The first one is shown.
    public private(set) var siteRequests: [SiteRequest] = []
    public var alert: String?
    public let server = ServerController()
    /// Whether every command of a project needs a yes, or only what crosses its borders.
    @ObservationIgnored public var confirmsEverything: @MainActor (String) -> Bool = { _ in true }
    /// The keys the user gave to a project. Asked before every command: when it
    /// throws, the command does not run.
    @ObservationIgnored public var keys: @Sendable (String) async throws -> [KeyGrant] = { _ in [] }
    /// A chat has something new to read. Not called when the user stopped it.
    @ObservationIgnored public var onAnswer: (@MainActor (UUID) -> Void)?
    /// The reply on its way. Apart from the conversations, which half the window
    /// and the menus depend on: they would be rebuilt at every word.
    public struct Incoming: Sendable, Equatable { public var reasoning = "", text = ""; public init() {} }
    public private(set) var incoming = Incoming()
    @ObservationIgnored private var request = Request()
    @ObservationIgnored private var tracking: Task<Void, Never>?

    @ObservationIgnored private let store: ConversationStore
    @ObservationIgnored private var turn: Task<Void, Never>?
    @ObservationIgnored private var decision: CheckedContinuation<Decision, Never>?
    @ObservationIgnored private var siteAnswers: [SiteRequest.ID: CheckedContinuation<SiteRequest.Answer?, Never>] = [:]
    @ObservationIgnored private let runner: (any CommandRunner)?

    public init(store: ConversationStore, runner: (any CommandRunner)? = nil) {
        self.store = store
        self.runner = runner
        do {
            let (all, bad) = try store.load()
            conversations = all
            if !bad.isEmpty { alert = String(localized: "Conversations that cannot be read, left on the disk: \(bad.joined(separator: ", "))") }
        } catch {
            alert = String(localized: "The conversations cannot be read: \(error.localizedDescription)")
        }
        server.onReady = { [weak self] in self?.pump() }
    }

    public var contextSize: Int {
        if case .ready(let n) = server.state { return n }
        return 0
    }

    public func conversation(_ id: UUID?) -> Conversation? { conversations.first { $0.id == id } }

    /// A command or a site needs an answer in this chat.
    public func waitsForUser(_ id: UUID) -> Bool {
        proposal?.conversation == id && (activity == .confirming || !siteRequests.isEmpty)
    }

    /// The same, in any chat.
    public var waitsForUser: Bool { proposal.map { waitsForUser($0.conversation) } ?? false }

    /// What the user has to answer now. A new question has a new id.
    public struct Question: Sendable, Equatable { public let conversation: UUID, id: String }
    public var question: Question? {
        guard let p = proposal, waitsForUser(p.conversation) else { return nil }
        return Question(conversation: p.conversation, id: activity == .confirming ? p.id.uuidString : siteRequests[0].id)
    }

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

    /// Nil means a plain chat. Like the effort, it is fixed by the first message.
    public func setProject(_ name: String?, for id: UUID) {
        update(id) {
            guard $0.messages.isEmpty, $0.project != name else { return }
            $0.project = name
            $0.systemPrompt = Conversation.defaultSystemPrompt(project: name)
        }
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
        store(id)
    }

    private func store(_ id: UUID) {
        guard let c = conversation(id), !c.messages.isEmpty else { return }
        do { try store.save(c) } catch { alert = String(localized: "Saving failed: \(error.localizedDescription)") }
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

    public func canRegenerate(_ id: UUID) -> Bool {
        guard turn == nil, let c = conversation(id), let last = c.messages.last, let before = c.messages.dropLast().last
        else { return false }
        return last.role == .assistant && last.toolCalls == nil && before.role != .assistant &&
            (c.compaction?.tailStart ?? 0) < c.messages.count - 1
    }

    /// Ask again for the last reply. Commands that already ran are not repeated.
    public func regenerate(_ id: UUID) {
        guard canRegenerate(id), server.client != nil else { return }
        update(id) { $0.messages.removeLast() }
        begin(id) { await self.converse(id); self.answered(id) }
    }

    private func pump() {
        guard turn == nil, server.client != nil, let id = queue.first?.conversation else { return }
        let batch = queue.filter { $0.conversation == id }
        queue.removeAll { $0.conversation == id }
        let text = batch.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n")
        let message = Message(role: .user, text: text, attachments: batch.flatMap(\.attachments))
        begin(id) { await self.ask(message, id); self.answered(id) }
    }

    private func answered(_ id: UUID) {
        if !Task.isCancelled, conversation(id) != nil { onAnswer?(id) }
    }

    private func begin(_ id: UUID, _ work: @escaping @MainActor () async -> Void) {
        activeConversation = id
        activity = .reading
        request = Request()
        turn = Task {
            await work()
            if self.request.commands > 0 { self.track(id) }
            self.activity = .idle
            self.activeConversation = nil
            self.turn = nil
            self.pump()
        }
    }

    // MARK: Turns

    private func ask(_ message: Message, _ id: UUID) async {
        guard var c = conversation(id) else { return }
        var message = message
        message.note = c.pendingNote
        update(id) { $0.pendingNote = nil }
        let ctx = contextSize
        update(id) {
            $0.messages.append(message)
            if $0.title.isEmpty {
                $0.title = Conversation.title(from: message.text.isEmpty
                    ? message.attachments.first?.name ?? "" : message.text)
            }
        }
        save(id)
        // The list may have changed since the last message. Without the VM
        // there is nothing to say: the first command will explain.
        if let runner, let project = c.project, let web = try? await runner.web(in: project) {
            let known = Site.lastNote(c.messages[(c.compaction?.tailStart ?? 0)...]), now = Site.note(web.sites, mode: web.mode)
            if now != known, known != nil || web.mode != .chosen || web.sites.contains(where: { !Site.packages.contains($0.host) }) {
                message.note = [message.note, now].compactMap(\.self).joined(separator: "\n\n")
                update(id) { $0.messages[$0.messages.count - 1].note = message.note }
                save(id)
            }
        }
        if Task.isCancelled { fail(id, nil); return }
        let size = message.estimatedTokens
        if size > ctx - Tokens.estimate(c.systemPrompt) - Compactor.reserve(ctx) - 256 {
            fail(id, String(localized: "The message is too long for a context of \(ctx) tokens."))
            return
        }
        if c.contextUsed > 0, Compactor.shouldCompact(used: c.contextUsed + size, ctx: ctx) {
            // The new message is not part of what gets summarized.
            await compact(id, end: c.messages.count)
            if Task.isCancelled { fail(id, nil); return }
            c = conversation(id) ?? c
            if c.contextUsed + size > ctx - 256 {
                fail(id, String(localized: "The message does not fit in the context, not even after compaction."))
                return
            }
        }
        await converse(id)
    }

    /// Reply, run what the user approves, and reply again until the model is done.
    private func converse(_ id: UUID) async {
        while true {
            let calls = await reply(id)
            if calls.isEmpty { return }
            guard await handle(calls, id) else { return }
            guard let c = conversation(id) else { return }
            if Compactor.shouldCompact(used: c.contextUsed, ctx: contextSize) {
                await compact(id, end: c.messages.count)
                if Task.isCancelled { fail(id, nil); return }
                if (conversation(id)?.contextUsed ?? 0) > contextSize - 256 {
                    fail(id, String(localized: "The result does not fit in the context, not even after compaction."))
                    return
                }
            }
        }
    }

    // MARK: Commands

    private enum Decision: Sendable { case run, refuse, stop }

    /// The answer counts only for the command the user was looking at.
    public func approve(_ p: Proposal.ID) { decide(p, .run) }
    public func refuse(_ p: Proposal.ID) { decide(p, .refuse) }

    private func decide(_ p: Proposal.ID, _ d: Decision) {
        guard proposal?.id == p, let c = decision else { return }
        decision = nil
        c.resume(returning: d)
    }

    private func ask(about p: Proposal) async -> Decision {
        proposal = p
        activity = .confirming
        return await withTaskCancellationHandler {
            await withCheckedContinuation { decision = $0 }
        } onCancel: {
            Task { @MainActor in self.decide(p.id, .stop) }
        }
    }

    public func answer(_ r: SiteRequest.ID, _ a: SiteRequest.Answer?) {
        siteRequests.removeAll { $0.id == r }
        if a != nil, let host = r.split(separator: " ").last { request.asking.removeAll { $0 == host } }
        siteAnswers.removeValue(forKey: r)?.resume(returning: a)
    }

    private func ask(about r: SiteRequest) async -> SiteRequest.Answer? {
        guard siteAnswers[r.id] == nil, !Task.isCancelled else { return nil }
        request.sites += 1
        guard request.sites <= Self.sitesPerRequest else { return .no }
        if !request.asking.contains(r.host) { request.asking.append(r.host) }
        return await withTaskCancellationHandler {
            await withCheckedContinuation {
                siteAnswers[r.id] = $0
                siteRequests.append(r)
            }
        } onCancel: {
            Task { @MainActor in self.answer(r.id, nil) }
        }
    }

    /// Every call gets a result, whatever happens. False ends the turn.
    private func handle(_ calls: [ToolCall], _ id: UUID) async -> Bool {
        defer { proposal = nil }
        var skip = false, problem: String?
        for call in calls {
            var started: Date?, job: CommandJob?, unanswered: [String] = []
            func add(_ outcome: CommandRecord.Outcome, _ text: String, exit: Int? = nil) {
                var m = Message(role: .tool, text: text)
                m.record = CommandRecord(callID: call.id, command: call.command ?? call.arguments, outcome: outcome, exitCode: exit,
                                         startedAt: started ?? Date(), seconds: started.map { Date().timeIntervalSince($0) }, runID: job?.id,
                                         unanswered: unanswered.isEmpty ? nil : unanswered)
                update(id) { $0.messages.append(m); $0.contextUsed += m.estimatedTokens }
                save(id)
            }
            if Task.isCancelled { add(.notRun, "Not executed: the user stopped the reply."); continue }
            if skip { add(.notRun, "Not executed, because an earlier command of the same reply was not completed."); continue }
            guard let command = call.command else {
                add(.notRun, "Not executed: invalid call. Use \(ToolCall.name) with one non-empty string, \"command\".")
                continue
            }
            guard let runner, let project = conversation(id)?.project else {
                add(.notRun, "Not executed: this chat has no workshop.")
                skip = true
                continue
            }
            var p = Proposal(conversation: id, project: project, command: command)
            if !request.saved, let why = await save(project, id, runner) {
                if Task.isCancelled { add(.notRun, "Not executed: the user stopped the reply."); continue }
                do { try await runner.check(project) } catch {
                    add(.notRun, "Not executed: the workshop is not available.")
                    problem = error.localizedDescription
                    skip = true
                    continue
                }
                request.problem = why
            }
            if request.commands >= commandsPerRequest {
                p.warning = String(localized: "It has already run \(request.commands) commands for this request. If you say yes, it can go on.")
            } else if let why = request.problem { p.warning = String(localized: "\(why). You will not be able to go back.") }
            let decided: Decision
            if p.warning == nil, !confirmsEverything(project) {
                proposal = p
                decided = Task.isCancelled ? .stop : .run
            } else {
                decided = await ask(about: p)
                if decided == .run, request.commands >= commandsPerRequest { request.commands = 0 }
            }
            request.commands += 1
            switch decided {
            case .stop: add(.notRun, "Not executed: the user stopped the reply.")
            case .refuse:
                add(.refused, """
                    The user refused this command. It was not executed and nothing changed. Do not try it again in \
                    another form and do not suggest running it on the Mac. Ask the user what they prefer.
                    """)
                skip = true
            case .run:
                activity = .running
                started = Date()
                var j = CommandJob(command, in: project, limit: min(9000, contextSize * 3 / 8) / calls.count)
                do { j.keys = try await keys(project) } catch {
                    add(.notRun, "Not executed: the settings of the project could not be applied.")
                    problem = error.localizedDescription
                    skip = true
                    continue
                }
                job = j
                request.asking = []
                let r = await runner.run(j) {
                    await self.ask(about: $0)
                }
                proposal = nil
                let late = r.outcome == .finished || r.outcome == .timedOut ? request.asking : []
                unanswered = late
                let output = (late.isEmpty ? "" : "The command ended while the app was still asking the user about \(late.joined(separator: ", ")). " +
                              "The site did not fail and was not refused: the permission did not come in time. Tell the user, who can answer if you try again.\n") + "output:\n" + (r.output.isEmpty ? "(empty)" : r.output)
                let doubt = r.stopConfirmed ? "" : " The stop could not be confirmed: it may still be running."
                switch r.outcome {
                // ssh reports a lost connection as 255.
                case .finished where r.exitCode == 255:
                    add(.finished, "exit code: 255. The connection may have been lost: the command may have run only in part.\n\(output)", exit: 255)
                case .finished: add(.finished, "exit code: \(r.exitCode ?? -1)\n\(output)", exit: r.exitCode)
                case .timedOut: add(.timedOut, "Stopped because it took too long.\(doubt)\n\(output)"); skip = true
                case .stopped: add(.stopped, "Stopped by the user before it finished.\(doubt)\n\(output)")
                case .notRun, .refused:
                    add(.notRun, "Not executed: the workshop is not available.")
                    problem = r.output
                    skip = true
                }
                if !r.stopConfirmed {
                    alert = String(localized: "There is no confirmation that the command stopped: it may still be running in the workshop, never on the Mac.")
                }
            }
        }
        if Task.isCancelled { fail(id, nil); return false }
        if let problem { fail(id, String(localized: "The command was not run, neither in the project nor on the Mac. \(problem). When this is solved, ask again.")); return false }
        return true
    }

    /// Notes what the request changed, without making the user wait. The next
    /// copy waits for it, so that later commands are not counted here.
    private func track(_ id: UUID) {
        guard let runner, let c = conversation(id), let project = c.project,
              let m = c.messages.last(where: { $0.role == .user }), let s = m.snapshot else { return }
        let before = tracking
        tracking = Task {
            await before?.value
            guard let found = try? await runner.changes(since: s, in: project) else { return }
            self.update(id) { c in
                if let i = c.messages.firstIndex(where: { $0.id == m.id }) { c.messages[i].changes = found }
            }
            self.store(id)
        }
    }

    /// Copies the project before the first command of a request. Returns why it could not.
    private func save(_ project: String, _ id: UUID, _ runner: any CommandRunner) async -> String? {
        activity = .saving
        request.saved = true
        await tracking?.value
        do {
            let s = try await runner.snapshot(project)
            update(id) { c in
                guard let i = c.messages.lastIndex(where: { $0.role == .user }), c.messages[i].snapshot == nil else { return }
                c.messages[i].snapshot = s
            }
            save(id)
            return nil
        } catch { return error.localizedDescription }
    }

    /// Nothing is running, waiting, or still reading the files of a project.
    public var isAtRest: Bool { turn == nil && queue.isEmpty }
    public func settle() async { await tracking?.value }

    /// Puts a project's files back, while no command can run. Every chat of the
    /// project is told, because its history no longer matches the files.
    public func restore(_ snapshot: String, project: String, from id: UUID) {
        guard turn == nil, let runner else { return }
        begin(id) {
            self.activity = .restoring
            do {
                await self.tracking?.value
                _ = try await runner.restore(snapshot, in: project)
                for c in self.conversations where c.project == project && !c.messages.isEmpty {
                    self.update(c.id) {
                        $0.pendingNote = "[The user has put the files of /project back to an earlier copy. Look at them again before relying on earlier results.]"
                        // Copies are named by their time.
                        for i in $0.messages.indices where $0.messages[i].changes != nil {
                            let later = ($0.messages[i].snapshot ?? "") >= snapshot
                            $0.messages[i].changes?.undone = later
                        }
                    }
                    self.store(c.id)
                }
                self.alert = String(localized: "The project files are back as they were. You will find the previous version in the project's “Versions” tab.")
            } catch { self.alert = error.localizedDescription }
        }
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
        var calls: [Int: ToolCall] = [:]
        var stats = TurnStats()
    }

    /// Returns the commands the model asks for, if any.
    private func reply(_ id: UUID) async -> [ToolCall] {
        guard let first = conversation(id) else { return [] }
        guard let client = server.client else { fail(id, String(localized: "The model is no longer in memory.")); return [] }
        let tool = first.project != nil
        let ctx = contextSize
        // Command results are already counted.
        let new = first.messages.last.map { $0.role == .user ? $0.estimatedTokens : 0 } ?? 0
        let promptSize = max(first.contextUsed, 0) + new
        let room = max(ctx - promptSize - Compactor.reserve(ctx), 256)
        update(id) {
            var m = Message(role: .assistant, text: "")
            if tool { m.replaysReasoning = true }
            $0.messages.append(m)
        }

        var r = Reply(), calls: [ToolCall] = []
        do {
            for attempt in 0..<3 {
                guard let c = conversation(id) else { return [] }
                r = Reply()
                activity = .reading
                try await receive(client.stream(c.wireMessages(upTo: c.messages.count - 1),
                                                effort: c.effort, maxTokens: room, tool: tool),
                                  into: &r, id: id, escapeLoops: attempt < 2)
                if !r.looped { break }
                // The API cannot close a thought from outside, so ask again
                // with a note. It becomes part of the fixed history.
                update(id) {
                    let i = $0.messages.count - 2
                    $0.messages[i].note = [$0.messages[i].note, LoopDetector.note].compactMap { $0 }.joined(separator: "\n\n")
                    $0.messages[$0.messages.count - 1].reasoning = ""
                }
            }
            // A call cut short by the token limit must not reach the user.
            if tool, r.finish == "tool_calls" { calls = r.calls.sorted { $0.key < $1.key }.map(\.value) }
            update(id) {
                let i = $0.messages.count - 1
                if !calls.isEmpty { $0.messages[i].toolCalls = calls }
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
        if !calls.isEmpty { return calls }
        // Do it now, while the user reads, rather than before the next answer.
        if !Task.isCancelled, let c = conversation(id),
           Compactor.shouldCompact(used: c.contextUsed, ctx: ctx) {
            await compact(id, end: c.messages.count)
        }
        return []
    }

    private func receive(_ stream: AsyncThrowingStream<ChatEvent, Error>, into r: inout Reply,
                         id: UUID, escapeLoops: Bool) async throws {
        let clock = ContinuousClock(), start = clock.now
        var firstToken: ContinuousClock.Instant?, shown = start
        var loops = LoopDetector()
        func show() { incoming.reasoning = r.reasoning; incoming.text = r.content }
        defer {
            update(id) {
                $0.messages[$0.messages.count - 1].reasoning = r.reasoning
                $0.messages[$0.messages.count - 1].text = r.content
            }
            incoming = Incoming()
        }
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
            case .toolCall(let i, let callID, let name, let arguments):
                var c = r.calls[i] ?? ToolCall(id: "", name: "", arguments: "")
                c.id += callID; c.name += name; c.arguments += arguments
                r.calls[i] = c
            case .finish(let s): r.finish = s
            case .usage(let p, let cached, let n):
                r.stats.promptTokens = p
                r.stats.cachedTokens = cached
                r.stats.completionTokens = n
            }
            if firstToken == nil, !(r.reasoning.isEmpty && r.content.isEmpty) { firstToken = clock.now }
            // Fifteen redraws a second are enough to look continuous. A long text
            // takes longer to lay out: fewer leave time for what the user types.
            let pause = min(66 + (r.reasoning.utf8.count + r.content.utf8.count) / 100, 250)
            if changed || clock.now - shown > .milliseconds(pause) { show(); shown = clock.now }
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
            guard limit >= 256 else { throw ChatError("there is no room left for the summary") }
            var summary = "", finish = ""
            for try await e in client.stream(c.wireMessages(upTo: end) + [ask], effort: c.effort, maxTokens: limit,
                                           tool: c.project != nil) {
                if case .content(let s) = e { summary += s }
                if case .finish(let s) = e { finish = s }
            }
            try Task.checkCancellation()
            summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
            guard finish == "stop", !summary.isEmpty else { throw ChatError("incomplete summary") }
            let start = Compactor.tailStart(Array(c.messages[..<end]), from: c.compaction?.tailStart ?? 0, ctx: ctx)
            update(id) {
                $0.compaction = Compaction(summary: summary, tailStart: start, date: Date())
                $0.contextUsed = Tokens.estimate($0.systemPrompt) + Tokens.estimate(Compactor.wrap(summary)) +
                    $0.messages[start..<end].reduce(0) { $0 + $1.estimatedTokens }
            }
            save(id)
        } catch {
            if !Task.isCancelled { alert = String(localized: "Compaction failed: \(error.localizedDescription)") }
        }
        activity = .reading
    }
}
