import Foundation

/// One connection to a Mac: the encrypted one, or the demo.
@MainActor protocol Line: AnyObject, Sendable {
    func send(_ r: PhoneRequest) async throws
    func next() async throws -> MacMessage
    func close()
}

extension Channel: Line {
    func next() async throws -> MacMessage { try await receive(MacMessage.self) }
}

/// An invented Mac inside the iPhone, to try the app without a real one. It
/// speaks like the real one, so the screens are the real ones. It has no
/// network, no model and runs nothing: the answers are written beforehand.
@MainActor
public final class DemoMac {
    /// What it says, in the language of the user.
    public struct Texts: Sendable {
        public var mac: String, website: String, trip: String
        public var menuChat: String, menuAsked: String, menuFound: String, menuTested: String
        public var tideChat: String, tideAsked: String, tideAnswer: String
        public var tripChat: String, tripAsked: String, tripAnswer: String
        /// The reply to what the user writes, in a chat alone and in a project.
        public var chatReply: String, commandReply: String, siteReply: String, declined: String
        public init(mac: String, website: String, trip: String, menuChat: String, menuAsked: String, menuFound: String, menuTested: String,
                    tideChat: String, tideAsked: String, tideAnswer: String, tripChat: String, tripAsked: String, tripAnswer: String,
                    chatReply: String, commandReply: String, siteReply: String, declined: String) {
            self.mac = mac; self.website = website; self.trip = trip
            self.menuChat = menuChat; self.menuAsked = menuAsked; self.menuFound = menuFound; self.menuTested = menuTested
            self.tideChat = tideChat; self.tideAsked = tideAsked; self.tideAnswer = tideAnswer
            self.tripChat = tripChat; self.tripAsked = tripAsked; self.tripAnswer = tripAnswer
            self.chatReply = chatReply; self.commandReply = commandReply; self.siteReply = siteReply; self.declined = declined
        }
    }

    private let texts: Texts
    /// One tick of the writing. Shorter only in the tests.
    private let tick: Duration
    let paired: PairedMac
    private var state = MacState()
    private var messages: [UUID: [ChatMessage]] = [:]
    private var pages: [String: ProjectPage] = [:]
    /// What is still to be answered, one at a time like the real model.
    private var queue: [MacState.Waiting] = []
    /// Messages written while the agent worked on their chat.
    private var corrections: Set<UUID> = []
    private var work: Task<Void, Never>?
    private var answer: CheckedContinuation<Bool, Never>?
    private var asksSite = false
    /// Questions set aside while another chat answers. A real Mac makes that chat wait,
    /// but here it would only look stuck.
    private var aside: [(question: MacQuestion, work: Task<Void, Never>, answer: CheckedContinuation<Bool, Never>)] = []
    private weak var line: DemoLine?
    private var open: UUID?

    public init(_ t: Texts, tick: Duration = .milliseconds(60)) {
        texts = t; self.tick = tick
        paired = PairedMac(mac: UUID(), name: t.mac, membership: Membership(device: UUID(), key: Data()), hosts: [], port: Link.port)
        state.name = t.mac
        state.model = .ready
        state.newReasoning = .low
        state.projects = [.init(id: "website", title: t.website, icon: "jelly:globe", pinned: true), .init(id: "trip", title: t.trip, icon: "jelly:map")]
        pages = ["website": ProjectPage(project: "website", asksEverything: true, web: .chosen, sites: [.init(host: "developer.mozilla.org", sends: false), .init(host: "github.com", sends: false)]),
                 "trip": ProjectPage(project: "trip", asksEverything: false, web: .read)]
        let menu = UUID()
        add(menu, t.menuChat, "website", minutes: 1, [
            .init(kind: .user, text: t.menuAsked),
            .command("grep -n 'menu' style.css", "12:.menu { display: flex; width: 960px; }\n40:.menu a { padding: 12px; }\n"),
            .init(kind: .model, text: t.menuFound),
        ])
        add(UUID(), t.tripChat, "trip", minutes: 60 * 5, [.init(kind: .user, text: t.tripAsked), .init(kind: .model, text: t.tripAnswer)])
        add(UUID(), t.tideChat, nil, minutes: 60 * 26, [.init(kind: .user, text: t.tideAsked), .init(kind: .model, text: t.tideAnswer)])
        // It starts where the app is most useful: with a question.
        state.active = menu
        work = Task { [weak self] in await self?.propose("npm test", output: "\n> website@1.0.0 test\n> node --test\n\n✔ the menu fits 320 px (12 ms)\n✔ the menu opens and closes (8 ms)\n\ntests 2, pass 2, fail 0\n", then: t.menuTested, in: menu); self?.ended() }
    }

    private func add(_ id: UUID, _ title: String, _ project: String?, minutes: Double, _ all: [ChatMessage]) {
        state.chats.append(.init(id: id, title: title, project: project, updatedAt: Date(timeIntervalSinceNow: -minutes * 60), reasoning: .low))
        messages[id] = all
    }

    // MARK: Connection

    func connect() -> any Line {
        let l = DemoLine(self)
        line = l; open = nil
        state.corrects = true
        l.say(.challenge(.random(32), mac: paired.mac, version: Link.version))
        return l
    }

    fileprivate func hear(_ r: PhoneRequest, _ l: DemoLine) {
        guard l === line else { return }
        switch r {
        case .pair: break
        case .hello: l.say(.welcome); tell()
        case .open(let id): open = id; show()
        case .ask(let a): ask(a, l)
        case .stop(let id): if state.active == id { stop() }
        case .answer(let a):
            guard let q = state.question, q.id == a.question, !a.allows || a.signature != nil else { break }
            // What to do instead comes only with a no, and the agent reads it after the refusal.
            if !a.allows, let c = a.correction, !c.isEmpty {
                let id = UUID()
                queue.append(.init(id: id, chat: q.chat, text: c, entersAtNextStep: true)); corrections.insert(id)
                state.waiting = queue
            }
            answered(a.allows)
        case .settings(let p): if let page = pages[p] { l.say(.settings(page)) }
        case .change(let c): change(c, l)
        }
    }

    private func tell() { line?.say(.state(state)) }
    private func show() {
        guard let open, let all = messages[open] else { return }
        line?.say(.chat(ChatPage(chat: open, order: all.map(\.id), changed: all, hasEarlier: false)))
    }

    // MARK: What the user asks

    private func ask(_ a: PhoneRequest.Ask, _ l: DemoLine) {
        let chat = a.chat ?? UUID()
        if a.chat == nil {
            state.chats.insert(.init(id: chat, title: String(a.text.prefix(60)), project: a.project, updatedAt: Date(), reasoning: a.reasoning ?? state.newReasoning), at: 0)
            messages[chat] = []
        }
        guard messages[chat] != nil else { l.say(.rejected(a.id)); return }
        // Written while the agent works on this chat: it reads it before going on, unless it is for later.
        let enters = state.active == chat && work != nil && a.later != true
        if enters { corrections.insert(a.id) }
        queue.append(.init(id: a.id, chat: chat, text: a.text, entersAtNextStep: enters))
        state.waiting = queue
        l.say(.received(a.id, chat: chat))
        if let q = state.question, q.chat != chat, let work, let answer {
            aside.append((q, work, answer))
            state.question = nil; self.work = nil; self.answer = nil
        }
        tell()
        next()
    }

    private func next() {
        guard work == nil else { return }
        guard let i = queue.firstIndex(where: { q in !aside.contains { $0.question.chat == q.chat } }) else {
            guard let a = aside.popLast() else { return }
            (state.question, work, answer) = (a.question, a.work, a.answer)
            state.active = a.question.chat; state.activity = .confirming
            tell()
            return
        }
        let q = queue.remove(at: i)
        state.waiting = queue
        state.active = q.chat; state.activity = .reading
        var asked = ChatMessage(kind: .user, text: q.text)
        if corrections.remove(q.id) != nil { asked.correction = true }
        write(asked, in: q.chat)
        work = Task { [weak self] in await self?.reply(to: q.chat); self?.ended() }
    }

    private func reply(to chat: UUID) async {
        guard let project = state.chats.first(where: { $0.id == chat })?.project else { await say(texts.chatReply, in: chat); return }
        asksSite.toggle()
        if asksSite || pages[project]?.web == .read {
            await propose("ls -la", output: "total 16\ndrwxr-xr-x 2 workshop workshop 4096 .\n-rw-r--r-- 1 workshop workshop  812 index.html\n-rw-r--r-- 1 workshop workshop  640 style.css\n", then: texts.commandReply, in: chat)
        } else {
            guard await allows(.site(host: "example.com", sends: false, method: "GET", path: "/"), in: chat) else { await say(texts.declined, in: chat); return }
            await say(texts.siteReply, in: chat)
        }
    }

    private func propose(_ command: String, output: String, then text: String, in chat: UUID) async {
        let project = state.chats.first { $0.id == chat }?.project ?? ""
        if pages[project]?.asksEverything == true {
            guard await allows(.command(command, warning: nil), in: chat) else {
                if Task.isCancelled { return }
                write(.command(command, "", .refused), in: chat)
                await say(texts.declined, in: chat)
                return
            }
        }
        state.activity = .running; tell()
        try? await Task.sleep(for: tick * 25)
        if Task.isCancelled { return }
        write(.command(command, output), in: chat)
        await say(text, in: chat)
    }

    private func allows(_ s: MacQuestion.Subject, in chat: UUID) async -> Bool {
        state.activity = .confirming
        state.question = MacQuestion(chat: chat, project: state.chats.first { $0.id == chat }?.project ?? "", subject: s)
        tell()
        return await withCheckedContinuation { answer = $0 }
    }

    private func answered(_ yes: Bool) {
        state.question = nil; tell()
        answer?.resume(returning: yes); answer = nil
    }

    /// Word by word, like the real model.
    private func say(_ text: String, in chat: UUID) async {
        if Task.isCancelled { return }
        state.activity = .thinking; tell()
        try? await Task.sleep(for: tick * 15)
        state.activity = .answering; tell()
        var said = ""
        for w in text.split(separator: " ", omittingEmptySubsequences: false) {
            if Task.isCancelled { break }
            said += (said.isEmpty ? "" : " ") + w
            line?.say(.live(Live(chat: chat, text: said)))
            try? await Task.sleep(for: tick)
        }
        var m = ChatMessage(kind: .model, text: said)
        m.interrupted = Task.isCancelled
        write(m, in: chat)
    }

    private func write(_ m: ChatMessage, in chat: UUID) {
        messages[chat, default: []].append(m)
        if let i = state.chats.firstIndex(where: { $0.id == chat }) { state.chats[i].updatedAt = Date(); state.chats.insert(state.chats.remove(at: i), at: 0) }
        line?.say(.live(Live(chat: chat, text: "")))
        if open == chat { show() }
        tell()
    }

    private func stop() {
        work?.cancel()
        if answer != nil { answered(false) }
    }

    private func ended() {
        work = nil
        state.active = nil; state.activity = .idle
        tell()
        next()
    }

    private func change(_ c: PhoneRequest.Change, _ l: DemoLine) {
        guard var p = pages[c.project], c.change.isAllowed else { l.say(.changed(c.id, problem: .refused)); return }
        switch c.change {
        case .asksEverything(let b): p.asksEverything = b
        case .web(let w): p.web = w
        case .allow(let h): if !p.sites.contains(where: { $0.host == h }) { p.sites.append(.init(host: h, sends: false)) }
        case .remove(let h): p.sites.removeAll { $0.host == h }
        }
        p.challenge = .random(32)
        pages[c.project] = p
        l.say(.settings(p))
        l.say(.changed(c.id, problem: nil))
    }
}

private final class DemoLine: Line {
    private let mac: DemoMac
    private let out: AsyncStream<MacMessage>
    private let input: AsyncStream<MacMessage>.Continuation

    init(_ m: DemoMac) { mac = m; (out, input) = AsyncStream.makeStream() }
    func say(_ m: MacMessage) { input.yield(m) }
    func send(_ r: PhoneRequest) async throws { mac.hear(r, self) }
    func next() async throws -> MacMessage {
        for await m in out { return m }
        throw LinkError(why: "closed")
    }
    func close() { input.finish() }
}

private extension ChatMessage {
    static func command(_ c: String, _ output: String, _ o: Outcome = .finished) -> ChatMessage {
        var m = ChatMessage(kind: .command, text: output)
        m.command = c; m.outcome = o; m.exitCode = o == .finished ? 0 : nil
        return m
    }
}
