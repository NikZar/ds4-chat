import DS4Link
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
        /// What it does with a session. Nil for an ordinary command.
        public var session: SessionUse?
        /// The question is whether to add the browser it needs, and then start it.
        public var addsBrowser = false
        /// The question is about an action of a service, and `command` says it in words.
        public var door: DoorUse?
    }

    /// What one message of the user has led to so far.
    private struct Request {
        var commands = 0, sites = 0, saved = false
        var asking: [String] = []
        var problem: String?
        /// Asked once: after a no, the agent goes on without it.
        var refusedBrowser = false
        /// The last call that was carried out and what it answered, and how many times in a row.
        var lastCall: String?, lastResult: String?, sameInARow = 0
    }
    static let sitesPerRequest = 10
    /// The same call with the same result, one right after the other: at the first number the model is told, at the second the work stops.
    static let sameCallsNoted = 3, sameCallsAllowed = 5
    /// After these many commands the app asks whether to go on.
    @ObservationIgnored public var commandsPerRequest = 25
    /// Whether the new chats of a project get the tools for files. A chat keeps what it started with.
    @ObservationIgnored public var givesFileTools = true
    /// After a summary, puts the files used last back in front of the model. Off: an experiment asks whether it helps.
    @ObservationIgnored public var carriesFiles = false
    /// What the summaries took since the app started, for the experiments. Nothing of it is saved.
    public struct SummaryUse: Sendable {
        /// How many messages the chat had.
        public let at: Int
        /// Written by the model, reasoning included.
        public let tokens: Int
        /// Estimated, of the files carried over.
        public let carried: Int
        /// Their paths.
        public let files: [String]
    }
    @ObservationIgnored public private(set) var summaries: [SummaryUse] = []
    /// Written for the summaries, also those that came to nothing.
    @ObservationIgnored public private(set) var summaryTokens = 0

    public struct Queued: Identifiable, Sendable, Equatable {
        public let id = UUID()
        public let conversation: UUID
        public let text: String
        public let attachments: [Attachment]
        /// Asked to wait for the end of the work under way. The others are read before the agent's next step.
        public var later = false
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
    /// Who answers about the projects. Without one every command asks, no project is light,
    /// and there are no keys and no services.
    @ObservationIgnored public weak var host: (any ChatHost)?
    @ObservationIgnored private var ownHost: ScriptedHost?
    /// A host to give answers to one by one, made and kept the first time it is asked for: for the checks and the tests.
    public var scripted: ScriptedHost {
        if let s = host as? ScriptedHost { return s }
        let s = ScriptedHost()
        ownHost = s; host = s
        return s
    }
    private func confirmsEverything(_ project: String) -> Bool { host?.confirmsEverything(in: project) ?? true }
    func lightFolder(_ project: String) -> String? { host?.lightFolder(of: project) }
    private func keys(_ project: String) async throws -> [KeyGrant] { try await host?.keys(of: project) ?? [] }
    private func lacksBrowser(_ project: String) async -> Bool { await host?.lacksBrowser(in: project) ?? false }
    private func addBrowser(_ project: String) async throws { try await host?.addBrowser(to: project) }
    private func doors(_ project: String) -> [Door] { host?.doors(of: project) ?? [] }
    private func changeDoor(_ project: String, _ door: Door.ID, _ change: (inout Door) -> Void) { host?.changeDoor(door, of: project, change) }
    /// Reaches the services of the projects. Without it no chat knows any.
    @ObservationIgnored public var doorKeeper: DoorKeeper?
    /// A chat has something new to read. Not called when the user stopped it.
    @ObservationIgnored public var onAnswer: (@MainActor (UUID) -> Void)?
    /// The reply on its way. Apart from the conversations, which half the window
    /// and the menus depend on: they would be rebuilt at every word.
    public struct Incoming: Sendable, Equatable { public var reasoning = "", text = ""; public init() {} }
    public private(set) var incoming: Incoming {
        get { var i = Incoming(); i.reasoning = incomingReasoning; i.text = incomingText; return i }
        set {
            if newValue.reasoning != incomingReasoning { incomingReasoning = newValue.reasoning }
            if newValue.text != incomingText { incomingText = newValue.text }
        }
    }
    /// One by one: nothing on screen is drawn again for a thought that nobody has open.
    public private(set) var incomingReasoning = ""
    public private(set) var incomingText = ""

    /// Work for the window alone. The engine holds one conversation at a time, so
    /// this waits while the agent has something to do, and gives way at once.
    public struct RecapJob: Identifiable, Sendable, Equatable {
        /// The user's message it is about.
        public let id: Message.ID
        public let conversation: UUID
    }
    public var recaps: [RecapJob] { recapQueue.jobs }
    /// The one being written now. The others wait.
    public var writingRecap: Message.ID? { recapQueue.writing }
    public var recapProblems: [Message.ID: String] { recapQueue.problems }
    @ObservationIgnored private let recapQueue = RecapQueue()
    @ObservationIgnored private var request = Request()
    @ObservationIgnored private var tracking: Task<Void, Never>?
    /// The chat whose agent reads, between one step and the next, what the user writes meanwhile.
    public private(set) var steering: UUID?

    /// Programs that stay on between one request and the next.
    public let sessions: Sessions

    @ObservationIgnored private let store: ConversationStore
    @ObservationIgnored private var turn: Task<Void, Never>?
    @ObservationIgnored private var decision: CheckedContinuation<Decision, Never>?
    @ObservationIgnored private var siteAnswers: [SiteRequest.ID: CheckedContinuation<SiteRequest.Answer?, Never>] = [:]
    @ObservationIgnored private let runner: (any CommandRunner)?

    public init(store: ConversationStore, runner: (any CommandRunner)? = nil) {
        self.store = store
        self.runner = runner
        sessions = Sessions(runner)
        do {
            let (all, bad) = try store.load()
            conversations = all
            if !bad.isEmpty { alert = String(localized: "Conversations that cannot be read, left on the disk: \(bad.joined(separator: ", "))") }
        } catch {
            alert = String(localized: "The conversations cannot be read: \(error.localizedDescription)")
        }
        recapQueue.writer = self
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
            let folder = name.flatMap(lightFolder)
            $0.project = name
            $0.isLight = folder == nil ? nil : true
            $0.hasSessions = name == nil ? nil : true
            $0.hasFileTools = name == nil || !givesFileTools ? nil : true
            $0.systemPrompt = Conversation.defaultSystemPrompt(project: name, folder: folder, files: givesFileTools)
        }
    }

    /// The user has moved the folder of a light project: its chats must know where it is now.
    public func moveFolder(of project: String, from old: String, to new: String) {
        for c in conversations where c.project == project && c.isLight == true {
            update(c.id) { $0.systemPrompt = Conversation.systemPrompt($0.systemPrompt, movedFrom: old, to: new) }
        }
    }

    public func delete(_ id: UUID) {
        if activeConversation == id { turn?.cancel() }
        queue.removeAll { $0.conversation == id }
        for r in recaps where r.conversation == id { cancelRecap(r.id) }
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
    /// While the agent works on that conversation it reads them before its next
    /// step, unless they are `later`: those wait for the end, as a new request.
    public func send(_ text: String, attachments: [Attachment] = [], to id: UUID, later: Bool = false) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty || !attachments.isEmpty, conversation(id) != nil else { return }
        queue.append(Queued(conversation: id, text: t, attachments: attachments, later: later))
        pump()
    }

    /// Whether a waiting message will be read at the agent's next step, and not at the end of its work.
    public func entersAtNextStep(_ q: Queued) -> Bool { !q.later && steering == q.conversation }

    /// The user changes their mind about a message that is still waiting.
    public func setLater(_ later: Bool, for id: UUID) {
        guard let i = queue.firstIndex(where: { $0.id == id }) else { return }
        queue[i].later = later
    }

    private func hasCorrection(_ id: UUID) -> Bool { queue.contains { $0.conversation == id && !$0.later } }

    /// What the user wrote meanwhile becomes one message at the end of the chat, so
    /// that nothing already read changes. It starts no request: the limits, the copy
    /// of the project and the recap stay with the one under way. It is never an
    /// answer to a question about a command or a site. False when there is none.
    private func deliverCorrection(_ id: UUID) -> Bool {
        let batch = queue.filter { $0.conversation == id && !$0.later }
        guard !batch.isEmpty, !Task.isCancelled, conversation(id) != nil else { return false }
        queue.removeAll { q in batch.contains { $0.id == q.id } }
        var m = Message(role: .user, text: batch.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n"), attachments: batch.flatMap(\.attachments))
        m.correction = true
        m.note = Self.correctionNote
        update(id) { $0.messages.append(m) }
        save(id)
        return true
    }

    public func unqueue(_ id: UUID) -> Queued? {
        guard let i = queue.firstIndex(where: { $0.id == id }) else { return nil }
        return queue.remove(at: i)
    }

    public func stop() { turn?.cancel() }

    public func shutdown() async {
        recapQueue.clear()
        turn?.cancel()
        await turn?.value
        await sessions.stopAll()
        await recapQueue.wait()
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
        // What is told about the old reply does not hold for the new one.
        if let asked = conversation(id)?.messages.last(where: \.isRequest)?.id {
            cancelRecap(asked)
            update(id) { c in if let i = c.messages.firstIndex(where: { $0.id == asked }) { c.messages[i].recap = nil } }
        }
        update(id) {
            // The old reply no longer takes room.
            let old = $0.messages.removeLast(), new = $0.messages.last.map { $0.role == .user ? $0.estimatedTokens : 0 } ?? 0
            if let prompt = old.stats?.promptTokens, prompt > 0 { $0.contextUsed = max(prompt - new, 1) }
        }
        begin(id) { await self.converse(id); self.answered(id) }
    }

    private func pump() {
        guard turn == nil, server.client != nil else { return }
        guard let id = queue.first?.conversation else { recapQueue.writeNext(); return }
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
        // The user comes first: a recap stops here, and starts again later.
        let recap = recapQueue.giveWay()
        turn = Task {
            await recap?.value
            await work()
            if self.request.commands > 0 { self.track(id) }
            self.activity = .idle
            self.activeConversation = nil
            self.turn = nil
            self.pump()
        }
    }

    // MARK: Recaps

    /// Never blocks, like a message: it is written when nothing else needs the model.
    public func recap(_ request: Message.ID, in id: UUID) {
        guard conversation(id)?.messages.contains(where: { $0.id == request && $0.role == .user }) == true, !recapQueue.contains(request) else { return }
        recapQueue.add(RecapJob(id: request, conversation: id))
        pump()
    }

    public func cancelRecap(_ request: Message.ID) { recapQueue.cancel(request) }

    /// A request of its own, not one more message of the chat: the agent does not
    /// read it, and the server can put the whole chat aside and take it back.
    func write(_ job: RecapJob) async throws -> Recap {
        // The list of the changed files may still be on its way.
        await tracking?.value
        try Task.checkCancellation()
        let ctx = contextSize
        guard let client = server.client, let c = conversation(job.conversation) else { throw CancellationError() }
        guard let text = Recapper.material(c, request: job.id, budget: Recapper.budget(ctx)) else {
            throw Problem("There is nothing to tell about this request")
        }
        let messages = [WireMessage(role: "system", text: Recapper.instructions), WireMessage(role: "user", text: text)]
        let room = ctx - messages.reduce(0) { $0 + Tokens.estimate($1.text) + 8 } - 64
        var said = "", finish = "", loops = LoopDetector()
        for try await e in client.stream(messages, effort: .low, maxTokens: max(min(room, 6000), 256)) {
            switch e {
            case .reasoning(let s): if loops.append(s) { throw Problem("The model could not write it") }
            case .content(let s): said += s
            case .finish(let s): finish = s
            default: break
            }
        }
        try Task.checkCancellation()
        guard finish == "stop", let recap = Recap(said) else { throw Problem("The model could not write it") }
        return recap
    }

    // MARK: Turns

    private func ask(_ message: Message, _ id: UUID) async {
        guard let c = conversation(id) else { return }
        var message = message
        message.note = c.pendingNote
        update(id) { $0.pendingNote = nil }
        // What the model has already read of this chat keeps the steering of then: the chat says where it changed.
        let mark = server.steeringMark
        if !c.messages.isEmpty, (c.steering ?? "") != mark { message.steeringChanged = true }
        update(id) { $0.steering = mark.isEmpty ? nil : mark }
        if let weights = server.weightsMark {
            if !c.messages.isEmpty, let before = c.weights, before != weights { message.modelChanged = true }
            update(id) { $0.weights = weights }
        }
        let ctx = contextSize
        // From here on the head of the prompt does not change any more.
        if c.messages.isEmpty, let project = c.project, doorKeeper != nil {
            let all = doors(project), tools = DoorTool.list(all, room: Door.room(context: ctx))
            if !tools.isEmpty { update(id) { $0.doorTools = tools; $0.systemPrompt += "\n\n" + DoorTool.rules(all) } }
        }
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
            let known = Site.lastNote(c.messages[(c.compaction?.tailStart ?? 0)...]), now = Site.note(web.sites, mode: web.mode, light: c.isLight == true)
            if now != known, known != nil || web.mode != .chosen || web.sites.contains(where: { !Site.packages.contains($0.host) }) {
                message.note = [message.note, now].compactMap(\.self).joined(separator: "\n\n")
                update(id) { $0.messages[$0.messages.count - 1].note = message.note }
                save(id)
            }
        }
        // They may have ended meanwhile, or another chat of the project may have changed them.
        if c.hasSessions == true, let project = c.project, let now = sessions.news(project, for: c.messages[(c.compaction?.tailStart ?? 0)...]) {
            message.note = [message.note, now].compactMap(\.self).joined(separator: "\n\n")
            update(id) { $0.messages[$0.messages.count - 1].note = message.note }
            save(id)
        }
        if Task.isCancelled { fail(id, nil); return }
        let size = message.estimatedTokens
        if size > ctx - Tokens.estimate(c.systemPrompt) - (conversation(id)?.doorTools ?? []).reduce(0, { $0 + Tokens.estimate($1.detail + $1.schema) + 30 }) - Compactor.reserve(ctx) - 256 {
            fail(id, String(localized: "The message is too long for a context of \(ctx) tokens."))
            return
        }
        await converse(id)
    }

    /// Reply, run what the user approves, and reply again until the model is done.
    private func converse(_ id: UUID) async {
        var again = true
        steering = id
        defer { steering = nil }
        while await makeRoom(id) {
            let calls = await reply(id)
            if calls.isEmpty {
                // A whole reply, and the user has written meanwhile: the agent reads it and goes on.
                if let last = conversation(id)?.messages.last, last.error == nil, !last.interrupted, !last.truncated, deliverCorrection(id) { continue }
                guard again, await makeRoomForCutReply(id) else { return }
                again = false
                continue
            }
            guard await handle(calls, id) else { return }
            _ = deliverCorrection(id)
        }
    }

    /// Summarizes the chat when the reply would have too little room. False ends the turn.
    private func makeRoom(_ id: UUID) async -> Bool {
        guard let c = conversation(id) else { return false }
        // Results are already counted, a new message is not. Nor is it part of what gets summarized.
        let new = c.messages.last.map { $0.role == .user ? $0.estimatedTokens : 0 } ?? 0, ctx = contextSize
        guard c.contextUsed > 0, Compactor.shouldCompact(used: c.contextUsed + new, ctx: ctx) else { return true }
        await compact(id, end: c.messages.count - (new > 0 ? 1 : 0))
        if Task.isCancelled { fail(id, nil); return false }
        guard (conversation(id)?.contextUsed ?? 0) + new > ctx - 256 else { return true }
        fail(id, new > 0 ? String(localized: "The message does not fit in the context, not even after compaction.")
            : String(localized: "The result does not fit in the context, not even after compaction."))
        return false
    }

    /// A long reasoning can fill the room and leave the reply in half. Then what comes
    /// before is summarized and the reply starts again, once. True when it can.
    private func makeRoomForCutReply(_ id: UUID) async -> Bool {
        guard !Task.isCancelled, let c = conversation(id), let cut = c.messages.last, cut.truncated,
              let asked = c.messages.dropLast().last, let prompt = cut.stats?.promptTokens, prompt > contextSize / 4 else { return false }
        let new = asked.role == .user ? asked.estimatedTokens : 0
        update(id) { $0.messages.removeLast(); $0.contextUsed = max(prompt - new, 1) }
        await compact(id, end: c.messages.count - 1 - (new > 0 ? 1 : 0))
        guard let now = conversation(id) else { return false }
        if !Task.isCancelled, now.compaction != c.compaction, now.contextUsed + new < prompt { return true }
        // Half a reply is better than none.
        update(id) { $0.messages.append(cut); $0.contextUsed = c.contextUsed }
        save(id)
        return false
    }

    // MARK: Commands

    private enum Decision: Sendable { case run, always, refuse, stop }

    /// The answer counts only for the command the user was looking at.
    public func approve(_ p: Proposal.ID) { decide(p, .run) }
    public func refuse(_ p: Proposal.ID) { decide(p, .refuse) }
    /// A no, with what to do instead: the agent reads it right after the refusal.
    public func refuse(_ p: Proposal.ID, correcting text: String, attachments: [Attachment] = []) {
        guard let now = proposal, now.id == p, decision != nil else { return }
        send(text, attachments: attachments, to: now.conversation)
        decide(p, .refuse)
    }
    /// Only for an action of a service: from now on it runs without asking, in this project.
    public func approveAlways(_ p: Proposal.ID) { if proposal?.id == p, proposal?.door != nil { decide(p, .always) } }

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

    /// How one call ended: what the model reads, what is kept of it, and what it means for the calls after it.
    private struct CallResult {
        var outcome: CommandRecord.Outcome, text: String, exit: Int?
        /// The action of a service, as the user reads it.
        var door: DoorUse?
        /// When it started, if it got that far, and the id of the command that ran.
        var started: Date?, runID: String?
        /// Sites the app was still asking about when the command ended.
        var unanswered: [String] = []
        /// It did not start because the user wrote a correction first.
        var corrected = false
        /// The other calls of the same reply do not start.
        var endsTheRest = false
        /// Why the turn cannot go on: the user reads it in place of the next reply.
        var problem: String?
        init(_ o: CommandRecord.Outcome, _ t: String, exit: Int? = nil, door: DoorUse? = nil, started: Date? = nil, endsTheRest: Bool = false, problem: String? = nil) {
            outcome = o; text = t; self.exit = exit; self.door = door; self.started = started; self.endsTheRest = endsTheRest; self.problem = problem
        }
    }

    /// Every call gets a result, whatever happens. False ends the turn.
    private func handle(_ calls: [ToolCall], _ id: UUID) async -> Bool {
        defer { proposal = nil }
        let isLight = conversation(id)?.project.flatMap(lightFolder) != nil
        var skip = false, problem: String?, repeated = false
        for call in calls {
            var r: CallResult
            if Task.isCancelled { r = CallResult(.notRun, ResultText.stoppedReply) }
            else if skip { r = CallResult(.notRun, ResultText.earlierNotCompleted) }
            // Written before this command started: the agent reads it first. One that waits for a yes, or runs, is not touched.
            else if hasCorrection(id) { r = CallResult(.notRun, ResultText.skippedForCorrection); r.corrected = true }
            else {
                r = await carryOut(call, id, isLight: isLight, limit: min(9000, contextSize * 3 / 8) / calls.count)
                // A model that is stuck asks for the same thing and reads the same answer, again and again.
                // Reading a program that stays on is not that: waiting for it looks the same.
                if call.session?.action != .read {
                    let asked = call.name + "\n" + call.arguments
                    if asked == request.lastCall, r.text == request.lastResult { request.sameInARow += 1 } else {
                        request.lastCall = asked; request.lastResult = r.text; request.sameInARow = 1
                    }
                    if request.sameInARow == Self.sameCallsNoted { r.text += ResultText.sameAgain }
                    if request.sameInARow >= Self.sameCallsAllowed { r.text += ResultText.sameTooOften; r.endsTheRest = true; repeated = true }
                }
            }
            var m = Message(role: .tool, text: r.text)
            m.record = CommandRecord(callID: call.id, command: r.door?.shown ?? call.command ?? call.session?.command ?? call.shown, outcome: r.outcome, exitCode: r.exit,
                                     startedAt: r.started ?? Date(), seconds: r.started.map { Date().timeIntervalSince($0) }, runID: r.runID,
                                     unanswered: r.unanswered.isEmpty ? nil : r.unanswered, session: call.session, door: r.door, skippedForCorrection: r.corrected ? true : nil)
            update(id) { $0.messages.append(m); $0.contextUsed += m.estimatedTokens }
            save(id)
            if r.endsTheRest { skip = true }
            if let why = r.problem { problem = why }
        }
        if Task.isCancelled { fail(id, nil); return false }
        if let problem {
            fail(id, isLight ? String(localized: "The command was not run. \(problem). When this is solved, ask again.")
                : String(localized: "The command was not run, neither in the project nor on the Mac. \(problem). When this is solved, ask again."))
            return false
        }
        if repeated {
            fail(id, String(localized: "The agent asked for the same thing \(Self.sameCallsAllowed) times in a row and got the same answer each time, so the app stopped it. Tell it what to do differently, or ask again."))
            return false
        }
        return true
    }

    /// Finds what a call asks for: an action of a service, a session or a command.
    private func carryOut(_ call: ToolCall, _ id: UUID, isLight: Bool, limit: Int) async -> CallResult {
        if let tool = conversation(id)?.doorTools?.first(where: { $0.name == call.name }), let project = conversation(id)?.project {
            let r = await service(tool, call, id, project, limit: limit)
            proposal = nil
            return r
        }
        if conversation(id)?.hasFileTools == true, FileUse.names.contains(call.name) {
            guard let file = call.file else { return CallResult(.notRun, ResultText.invalidFile) }
            guard let runner, let project = conversation(id)?.project else { return CallResult(.notRun, ResultText.noWorkshop, endsTheRest: true) }
            return await start(file.shown, nil, id, project, runner, isLight: isLight, limit: limit, file: file)
        }
        let use = conversation(id)?.hasSessions == true ? call.session : nil
        guard let command = call.command ?? use.map({ $0.command ?? $0.shown }) else {
            return CallResult(.notRun, call.name == ToolCall.sessionName && conversation(id)?.hasSessions == true ? ResultText.invalidSession : ResultText.invalidCommand)
        }
        guard let runner, let project = conversation(id)?.project else { return CallResult(.notRun, ResultText.noWorkshop, endsTheRest: true) }
        return await start(command, use, id, project, runner, isLight: isLight, limit: limit)
    }

    /// What a command and a session have in common before they start: the browser to add, the copy
    /// of the project, the yes of the user and the settings of the project. Then each goes its way.
    private func start(_ command: String, _ use: SessionUse?, _ id: UUID, _ project: String, _ runner: any CommandRunner, isLight: Bool, limit: Int, file: FileUse? = nil) async -> CallResult {
        var p = Proposal(conversation: id, project: project, command: command, session: use)
        sessions.use(project)
        // Reading or ending what the user has let start changes nothing that needs a yes.
        // Nor does reading a file of the project: what it holds stays where it is.
        let isFree = (use != nil && use?.action != .start) || file?.action == .read
        if let use, use.action == .start {
            do { try sessions.check(use.name, project) } catch {
                return CallResult(.notRun, ResultText.notExecuted(((error as? Sessions.Refusal)?.text ?? "") + "."))
            }
        }
        var isAgreed = false
        if !isLight, use?.action == .start, AgentBrowser.isIt(command), !request.refusedBrowser, await lacksBrowser(project), !Task.isCancelled {
            p.addsBrowser = true
            let answer = await ask(about: p)
            if answer == .run {
                activity = .running
                do { try await addBrowser(project); isAgreed = true } catch {
                    let r = CallResult(.notRun, Task.isCancelled ? ResultText.browserOnItsWay : ResultText.browserFailed(error))
                    request.refusedBrowser = true
                    proposal = nil
                    return r
                }
            } else {
                request.refusedBrowser = true
                proposal = nil
                return CallResult(answer == .stop ? .notRun : .refused, answer == .stop ? ResultText.stoppedReply : ResultText.browserNotWanted)
            }
            p = Proposal(conversation: id, project: project, command: command, session: use)
        }
        if Task.isCancelled { return CallResult(.notRun, ResultText.stoppedReply) }
        if !isFree, !request.saved, let why = await save(project, id, runner) {
            if Task.isCancelled { return CallResult(.notRun, ResultText.stoppedReply) }
            do { try await runner.check(project) } catch {
                return CallResult(.notRun, ResultText.workshopNotAvailable, endsTheRest: true, problem: error.localizedDescription)
            }
            request.problem = why
        }
        // Reading a file changes nothing and is no command: it neither counts towards the pause nor waits for it.
        let onlyReads = file?.action == .read
        if !onlyReads, request.commands >= commandsPerRequest {
            p.warning = String(localized: "It has already run \(request.commands) commands for this request. If you say yes, it can go on.")
        } else if !isFree, let why = request.problem { p.warning = String(localized: "\(why). You will not be able to go back.") }
        let decided: Decision
        if p.warning == nil, isFree || isAgreed || !confirmsEverything(project) {
            proposal = p
            decided = Task.isCancelled ? .stop : .run
        } else {
            decided = await ask(about: p)
            if decided == .run, request.commands >= commandsPerRequest { request.commands = 0 }
        }
        if !onlyReads { request.commands += 1 }
        switch decided {
        case .stop: return CallResult(.notRun, ResultText.stoppedReply)
        case .refuse: return CallResult(.refused, file == nil ? ResultText.refused(use, isLight: isLight) : ResultText.fileChangeRefused, endsTheRest: true)
        case .run, .always: break
        }
        activity = .running
        let started = Date()
        var job = CommandJob(command, in: project, limit: limit)
        // For a session too: it also puts the first rules of a new project in place. It gets no key.
        do { if !isFree { job.keys = try await keys(project) } } catch {
            return CallResult(.notRun, ResultText.settingsNotApplied, started: started, endsTheRest: true, problem: error.localizedDescription)
        }
        if let use { return await session(use, job, started, limit: limit) }
        if let file {
            var r = await work(on: file, in: project, runner, limit: limit)
            r.started = started
            proposal = nil
            return r
        }
        return await execute(job, started, runner, isLight: isLight, files: conversation(id)?.hasFileTools == true)
    }

    /// Reads a part of a file, replaces a passage of it or makes a new one. The app counts and matches;
    /// the file is read and written where the commands of the project run, so the same fence holds.
    private func work(on use: FileUse, in project: String, _ runner: any CommandRunner, limit: Int) async -> CallResult {
        func run(_ script: String, keep: Int) async -> CommandResult { await runner.run(CommandJob(script, in: project, limit: keep), question: nil) }
        /// A script that did not get to its end.
        func cut(_ r: CommandResult) -> CallResult? {
            switch r.outcome {
            case .finished: nil
            case .timedOut: CallResult(.timedOut, ResultText.fileLate, endsTheRest: true)
            case .stopped: CallResult(.stopped, ResultText.fileStopped)
            case .notRun, .refused: CallResult(.notRun, ResultText.workshopNotAvailable, endsTheRest: true, problem: r.output)
            }
        }
        func said(_ r: CommandResult) -> String { String(VisibleText.of(r.output).trimmingCharacters(in: .whitespacesAndNewlines).prefix(600)) }
        func no(_ text: String) -> CallResult { CallResult(.finished, text, exit: 1) }
        let path = use.path
        if use.action == .write {
            let bytes = Data(use.content.utf8)
            guard bytes.count <= FileScript.mostWritten else { return no(ResultText.fileTooLargeToWrite(path, bytes.count)) }
            let r = await run(FileScript.write(path, bytes, new: true), keep: 2000)
            if let c = cut(r) { return c }
            switch r.exitCode {
            case 0: return CallResult(.finished, ResultText.fileWritten(path, lines: FilePage.lines(of: use.content).count), exit: 0)
            case FileScript.Exit.exists.rawValue: return no(ResultText.fileExists(path))
            default: return no(ResultText.fileFailed(path, said(r)))
            }
        }
        let r = await run(FileScript.read(path), keep: FileScript.mostRead * 5 / 2)
        if let c = cut(r) { return c }
        switch r.exitCode {
        case 0: break
        case FileScript.Exit.missing.rawValue: return no(ResultText.fileNotFound(path))
        case FileScript.Exit.notAFile.rawValue: return no(ResultText.fileNotPlain(path))
        case FileScript.Exit.tooLarge.rawValue: return no(ResultText.fileTooLarge(path, r.output.filter(\.isNumber)))
        default: return no(ResultText.fileFailed(path, said(r)))
        }
        guard let bytes = FileScript.bytes(in: r.output) else { return no(ResultText.fileFailed(path, "")) }
        guard !bytes.contains(0), let text = String(data: bytes, encoding: .utf8) else { return no(ResultText.fileNotText(path)) }
        if use.action == .read {
            return CallResult(.finished, FilePage.text(text, path: path, from: use.from, lines: use.lines, room: limit), exit: 0)
        }
        switch FileEdit.apply(text, old: use.old, new: use.new) {
        case .refused(let why): return no(ResultText.fileRefused(why))
        case .done(let changed, let lines):
            let new = Data(changed.utf8)
            guard new.count <= FileScript.mostWritten else { return no(ResultText.fileTooLargeToWrite(path, new.count)) }
            let w = await run(FileScript.write(path, new, new: false), keep: 2000)
            if let c = cut(w) { return c }
            guard w.exitCode == 0 else { return no(ResultText.fileNotWritten(path, said(w))) }
            let page = FilePage.text(changed, path: path, from: max(lines.lowerBound - 3, 1), lines: min(lines.count + 6, 80), room: limit)
            return CallResult(.finished, ResultText.fileEdited(page), exit: 0)
        }
    }

    /// Starts, reads or ends a program that stays on.
    private func session(_ use: SessionUse, _ job: CommandJob, _ started: Date, limit: Int) async -> CallResult {
        var job = job, r: CallResult
        if use.action == .start { job.keys = [] }
        do {
            switch use.action {
            case .start:
                let s = try await sessions.start(use.name, job)
                r = CallResult(.finished, s.text, exit: s.exit ?? 0)
            case .read: r = CallResult(.finished, try await sessions.read(use.name, in: job.project, limit: limit).text, exit: 0)
            case .stop:
                let s = try await sessions.stop(use.name, in: job.project, limit: limit)
                r = CallResult(.finished, (s.confirmed ? "" : ResultText.stopNotConfirmed) + s.text, exit: s.confirmed ? 0 : 1)
            }
        } catch let e as Sessions.Refusal {
            r = CallResult(.notRun, ResultText.notExecuted(e.text + "."))
        } catch {
            if Task.isCancelled { r = CallResult(.stopped, ResultText.sessionNotReady) } else {
                r = CallResult(.notRun, ResultText.workshopNotAvailable, endsTheRest: true, problem: error.localizedDescription)
            }
        }
        r.started = started
        if use.action == .start { r.runID = job.id }
        proposal = nil
        return r
    }

    /// Runs a command to its end, answering the questions about sites that come up meanwhile.
    private func execute(_ job: CommandJob, _ started: Date, _ runner: any CommandRunner, isLight: Bool, files: Bool) async -> CallResult {
        var job = job
        job.browserIsOn = sessions.on(job.project).contains(where: \.isBrowser)
        request.asking = []
        let r = await runner.run(job) {
            await self.ask(about: $0)
        }
        proposal = nil
        let late = r.outcome == .finished || r.outcome == .timedOut ? request.asking : []
        let output = ResultText.output(r.output, late: late) + ResultText.cut(r.output, files: files), doubt = ResultText.doubt(r)
        var result: CallResult
        switch r.outcome {
        // ssh reports a lost connection as 255.
        case .finished where r.exitCode == 255: result = CallResult(.finished, ResultText.connectionLost(output), exit: 255)
        case .finished: result = CallResult(.finished, ResultText.finished(r, output), exit: r.exitCode)
        case .timedOut: result = CallResult(.timedOut, ResultText.timedOut(doubt, output), endsTheRest: true)
        case .stopped: result = CallResult(.stopped, ResultText.stopped(doubt, output))
        case .notRun, .refused: result = CallResult(.notRun, ResultText.workshopNotAvailable, endsTheRest: true, problem: r.output)
        }
        result.started = started; result.runID = job.id; result.unanswered = late
        if !r.stopConfirmed {
            alert = isLight ? String(localized: "There is no confirmation that the command stopped: it may still be running on the Mac, inside its fence.")
                : String(localized: "There is no confirmation that the command stopped: it may still be running in the workshop, never on the Mac.")
        }
        return result
    }

    /// An action of a service. Nothing here enters the workshop, and nothing of the
    /// workshop decides: what the user allows is read now, not when the chat began.
    private func service(_ tool: DoorTool, _ call: ToolCall, _ id: UUID, _ project: String, limit: Int) async -> CallResult {
        guard let o = try? JSONSerialization.jsonObject(with: Data((call.arguments.isEmpty ? "{}" : call.arguments).utf8)) as? [String: Any], call.arguments.utf8.count <= 256 * 1024 else {
            return CallResult(.notRun, ResultText.invalidArguments)
        }
        func current() -> Door? { doors(project).first { d in d.id == tool.door && d.actions.contains { $0.name == tool.action && $0.isShown } } }
        guard let keeper = doorKeeper, let door = current(), let known = door.actions.first(where: { $0.name == tool.action }) else {
            return CallResult(.notRun, ResultText.actionTakenAway)
        }
        var use = DoorUse(title: door.title, place: door.place, action: known.shownTitle, arguments: DoorUse.tidy(o), saysItReads: known.saysItReads)
        let stopped = ResultText.stoppedReply
        // With the whole web open, what the agent reads there could leave without a question.
        if lightFolder(project) == nil {
            guard let mode = try? await runner?.web(in: project).mode else {
                return CallResult(.notRun, Task.isCancelled ? stopped : ResultText.environmentSilent, door: use)
            }
            guard mode != .open else { return CallResult(.notRun, ResultText.servicesClosed, door: use) }
        }
        var p = Proposal(conversation: id, project: project, command: use.shown)
        p.door = use
        proposal = p
        activity = .running
        // The service may have changed what the action does since the user let it in.
        var changed = false
        do {
            let now = try await keeper.actions(of: door, in: project)
            changeDoor(project, door.id) { changed = $0.take(now).contains(tool.action); $0.needsAccess = false }
        } catch {
            if Task.isCancelled { return CallResult(.notRun, stopped, door: use) }
            return CallResult(.notRun, ResultText.notExecuted(doorFailure(error, door, project)), door: use)
        }
        guard let action = current()?.actions.first(where: { $0.name == tool.action }) else {
            return CallResult(.notRun, ResultText.actionGone, door: use)
        }
        use.action = action.shownTitle; use.saysItReads = action.saysItReads
        p = Proposal(conversation: id, project: project, command: use.shown)
        p.door = use
        var warnings: [String] = []
        if changed { warnings.append(String(localized: "The service has changed this action since you chose it. Look at it again in the project's “Doors” tab.")) }
        if request.commands >= commandsPerRequest { warnings.append(String(localized: "It has already run \(request.commands) commands for this request. If you say yes, it can go on.")) }
        if !warnings.isEmpty { p.warning = warnings.joined(separator: "\n") }
        var decided = Decision.run
        if Task.isCancelled { decided = .stop } else if action.isFree, p.warning == nil { proposal = p } else {
            decided = await ask(about: p)
            if decided == .run || decided == .always, request.commands >= commandsPerRequest { request.commands = 0 }
        }
        request.commands += 1
        switch decided {
        case .stop: return CallResult(.notRun, stopped, door: use)
        case .refuse:
            return CallResult(.refused, ResultText.actionRefused, door: use, endsTheRest: true)
        case .always, .run: break
        }
        // The question may have waited for hours.
        guard let still = current(), still.url == door.url, still.actions.contains(where: { $0.isSame(as: action) }) else {
            return CallResult(.notRun, ResultText.changedMeanwhile, door: use)
        }
        if decided == .always { changeDoor(project, door.id) { d in if let i = d.actions.firstIndex(where: { $0.isSame(as: action) }) { d.actions[i].isFree = true } } }
        activity = .running
        let started = Date()
        do {
            let r = try await keeper.call(action, use.arguments, of: still, in: project)
            let images = await receive(r.images, tool.door, id, project)
            let all = Data(VisibleText.of(r.text).utf8), head = limit * 2 / 3
            let text = all.count <= limit ? String(decoding: all, as: UTF8.self) : Workshop.clip(head: all.prefix(head), tail: all.suffix(limit - head), omitted: all.count - limit)
            return CallResult(.finished, ResultText.done(r, images, text), exit: r.failed ? 1 : 0, door: use, started: started)
        } catch {
            if Task.isCancelled { return CallResult(.stopped, ResultText.serviceStopped, door: use, started: started) }
            if error as? DoorProblem == .unknown {
                return CallResult(.timedOut, ResultText.serviceLate, door: use, started: started)
            }
            return CallResult(.finished, ResultText.notDone(doorFailure(error, door, project)), exit: 1, door: use, started: started)
        }
    }

    /// Puts them in the project, and says so to the model.
    private func receive(_ images: [ReceivedImage], _ door: String, _ id: UUID, _ project: String) async -> String {
        guard !images.isEmpty, let runner else { return "" }
        // New files too must go away when the user goes back.
        if !request.saved, let why = await save(project, id, runner) { request.problem = why }
        activity = .running
        var said = ""
        for i in images {
            do {
                let path = try await runner.receive(i.data, name: door, kind: i.kind, in: project)
                said += ResultText.imageSaved(path, i)
            } catch { said += ResultText.imageNotSaved }
        }
        return ResultText.images(said)
    }

    /// Why a service could not be used, for the model. A service that wants a sign-in is marked so in the project.
    private func doorFailure(_ e: Error, _ door: Door, _ project: String) -> String {
        switch e as? DoorProblem {
        case .needsAccess, .needsMore:
            var wanted: String?
            if case .needsMore(let h) = e as? DoorProblem { wanted = DoorLogin.parameter("scope", in: h) }
            changeDoor(project, door.id) { d in
                d.needsAccess = true
                if let wanted { d.scope = Set((d.scope ?? "").split(separator: " ") + wanted.split(separator: " ")).sorted().joined(separator: " ") }
            }
        default: break
        }
        return ResultText.failure(e)
    }

    /// Notes what the request changed, without making the user wait. The next
    /// copy waits for it, so that later commands are not counted here.
    private func track(_ id: UUID) {
        guard let runner, let c = conversation(id), let project = c.project,
              let m = c.messages.last(where: \.isRequest), let s = m.snapshot else { return }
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
                guard let i = c.messages.lastIndex(where: \.isRequest), c.messages[i].snapshot == nil else { return }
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
                // They would write on files that are going back, and read what is not there any more.
                guard await self.sessions.stopAll(in: { $0 == project }) else { throw Problem("A program of the project does not stop") }
                _ = try await runner.restore(snapshot, in: project)
                for c in self.conversations where c.project == project && !c.messages.isEmpty {
                    self.update(c.id) {
                        $0.pendingNote = Self.filesPutBackNote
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

        var r = ReplyReader(escapesLoops: true), calls: [ToolCall] = [], empties = 0
        do {
            for attempt in 0..<3 {
                guard let c = conversation(id) else { return [] }
                r = ReplyReader(escapesLoops: attempt < 2)
                activity = .reading
                try await receive(client.stream(c.wireMessages(upTo: c.messages.count - 1),
                                                effort: c.effort, maxTokens: room, tool: tool, light: c.isLight == true, sessions: c.hasSessions == true, files: c.hasFileTools == true, doors: c.doorTools ?? []),
                                  into: &r, id: id)
                if r.cameOutEmpty { empties += 1 }
                guard r.looped || (r.cameOutEmpty && empties == 1 && attempt < 2) else { break }
                // The API cannot close a thought from outside, nor say what it could not read, so ask
                // again with a note. It becomes part of the fixed history.
                let note = r.looped ? LoopDetector.note : ReplyReader.emptyNote
                update(id) {
                    let i = $0.messages.count - 2
                    $0.messages[i].note = [$0.messages[i].note, note].compactMap { $0 }.joined(separator: "\n\n")
                    $0.messages[$0.messages.count - 1].reasoning = ""
                    $0.messages[$0.messages.count - 1].text = ""
                }
            }
            if tool { calls = r.calls }
            update(id) {
                let i = $0.messages.count - 1
                if !calls.isEmpty { $0.messages[i].toolCalls = calls }
                $0.messages[i].truncated = r.finish == "length"
                $0.messages[i].stats = r.stats
                if r.cameOutEmpty {
                    $0.messages[i].text = ""
                    $0.messages[i].error = String(localized: "The model stopped without an answer, twice in a row. The work may not be finished: write to it to go on.")
                }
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
        if !Task.isCancelled, r.finish != "length", let c = conversation(id),
           Compactor.shouldCompact(used: c.contextUsed, ctx: ctx) {
            await compact(id, end: c.messages.count)
        }
        return []
    }

    /// Reads a reply to its end, showing it as it comes.
    private func receive(_ stream: AsyncThrowingStream<ChatEvent, Error>, into r: inout ReplyReader, id: UUID) async throws {
        let clock = ContinuousClock(), start = clock.now
        var firstToken: ContinuousClock.Instant?, shown = start
        func show() { incoming.reasoning = r.reasoning; incoming.text = r.content }
        defer {
            update(id) {
                $0.messages[$0.messages.count - 1].reasoning = r.reasoning
                $0.messages[$0.messages.count - 1].text = r.content
            }
            incoming = Incoming()
        }
        for try await e in stream {
            var changed = false
            switch r.take(e) {
            case .thought:
                changed = activity != .thinking
                if changed { activity = .thinking }
            case .text:
                changed = activity != .answering
                if changed { activity = .answering }
            case .other: break
            }
            if r.looped { break }
            if firstToken == nil, !r.isEmpty { firstToken = clock.now }
            if changed || clock.now - shown > r.pause { show(); shown = clock.now }
        }
        try Task.checkCancellation()
        if let firstToken { r.time(first: firstToken - start, rest: clock.now - firstToken) }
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
            guard limit >= 256 else { throw Problem("there is no room left for the summary") }
            var summary = "", finish = "", written = 0
            for try await e in client.stream(c.wireMessages(upTo: end) + [ask], effort: c.effort, maxTokens: limit,
                                           tool: c.project != nil, light: c.isLight == true, sessions: c.hasSessions == true, files: c.hasFileTools == true, doors: c.doorTools ?? []) {
                if case .content(let s) = e { summary += s }
                if case .finish(let s) = e { finish = s }
                if case .usage(_, _, let n) = e { summaryTokens += n - written; written = n }
            }
            try Task.checkCancellation()
            summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
            guard finish == "stop", !summary.isEmpty else { throw Problem("incomplete summary") }
            let start = Compactor.tailStart(Array(c.messages[..<end]), from: c.compaction?.tailStart ?? 0, ctx: ctx)
            let (files, paths) = carriesFiles ? await filesToCarry(c, upTo: end, budget: Compactor.filesBudget(ctx)) : (nil, [])
            try Task.checkCancellation()
            // A correction just read, or about to be, goes on with the request even after a whole reply.
            let goesOn = hasCorrection(id) || (c.messages.indices.contains(end) && c.messages[end].correction == true)
            let request = Compactor.request(c.messages[..<end], before: start, goesOn: goesOn, ctx: ctx)
            summaries.append(SummaryUse(at: end, tokens: written, carried: Tokens.estimate(files ?? ""), files: paths))
            update(id) {
                $0.compaction = Compaction(summary: summary, tailStart: start, date: Date(), files: files, request: request)
                $0.contextUsed = Tokens.estimate($0.systemPrompt) + Tokens.estimate(Compactor.wrap(summary, files: files, request: request)) +
                    $0.messages[start..<end].reduce(0) { $0 + $1.estimatedTokens }
            }
            save(id)
        } catch {
            if !Task.isCancelled { alert = String(localized: "Compaction failed: \(error.localizedDescription)") }
        }
        activity = .reading
    }

    /// The files used last, as they are now and as a read gives them, until the room ends. One that
    /// does not fit whole is left out, and so is one that cannot be read. They are read where the
    /// commands of the project run, like any read: the same fence holds.
    private func filesToCarry(_ c: Conversation, upTo end: Int, budget: Int) async -> (String?, [String]) {
        guard c.hasFileTools == true, let runner, let project = c.project else { return (nil, []) }
        var left = budget, pages: [String] = [], paths: [String] = []
        for path in Compactor.filesUsed(c.messages[..<end]) {
            // Less than this holds no file worth carrying.
            guard left > 200, !Task.isCancelled else { break }
            let r = await runner.run(CommandJob(FileScript.read(path), in: project, limit: FileScript.mostRead * 5 / 2), question: nil)
            guard r.outcome == .finished, r.exitCode == 0, let bytes = FileScript.bytes(in: r.output), bytes.count <= left * 3, !bytes.contains(0),
                  let text = String(data: bytes, encoding: .utf8) else { continue }
            let page = FilePage.text(text, path: path, from: 1, lines: max(FilePage.lines(of: text).count, 1), room: .max), size = Tokens.estimate(page) + 1
            if size <= left { pages.append(page); paths.append(path); left -= size }
        }
        return (pages.isEmpty ? nil : pages.joined(separator: "\n\n"), paths)
    }
}

extension ChatEngine: RecapWriter {
    func keep(_ recap: Recap, of job: RecapJob) {
        update(job.conversation) { c in
            if let i = c.messages.firstIndex(where: { $0.id == job.id }) { c.messages[i].recap = recap }
        }
        store(job.conversation)
    }

    var hasModel: Bool { server.client != nil }

    func recapEnded() { pump() }
}
