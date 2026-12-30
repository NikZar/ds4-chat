import DS4Link
import Foundation
import Network
import Observation

/// Lets the paired phones in, and nobody else. Off until the user turns it on.
@MainActor @Observable
public final class RemoteHost {
    public enum Status: Equatable, Sendable { case off, starting, on, failed(String) }

    public private(set) var status = Status.off
    public private(set) var phones: [PairedPhone] = []
    public private(set) var events: [RemoteEvent] = []
    /// The code to show, once the Mac is ready for it.
    public private(set) var code: PairingCode?
    /// Without it nobody new can come in.
    public var isPairing: Bool { pairing != nil }
    private var pairing: PairingCode?
    /// The phone that has just been paired, to tell the user.
    public private(set) var newest: PairedPhone?
    public private(set) var connected: Set<UUID> = []

    @ObservationIgnored private let store: RemoteStore
    @ObservationIgnored private var saved: RemoteStore.Phones?
    @ObservationIgnored private weak var desk: (any RemoteDesk)?
    @ObservationIgnored private let port: UInt16
    @ObservationIgnored private let advertises: Bool
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var restarting: Task<Void, Never>?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var sessions: [ObjectIdentifier: Session] = [:]
    @ObservationIgnored private var asked: [UUID: UUID] = [:]
    @ObservationIgnored private var askedOrder: [UUID] = []
    @ObservationIgnored private var question: (key: String, question: MacQuestion)?
    static let mostSessions = 32

    /// One connection. Until `phone` is set it can only introduce itself.
    @MainActor private final class Session {
        let channel: Channel, challenge = Data.random(32)
        var phone: UUID?
        var chat: UUID?
        var sent: [UUID: ChatMessage] = [:]
        var order: [UUID]?
        var state: MacState?
        var live: Live?
        var pushing: Task<Void, Never>?
        var wake: (() -> Void)?
        var isStale = false
        /// The settings on the phone's screen, until a change uses them.
        var page: (project: String, challenge: Data)?
        /// One at a time: each may wait for the guardian.
        var isBusy = false
        init(_ c: Channel) { channel = c }
        func poke() { isStale = true; wake?(); wake = nil }
    }

    /// Port 0 and no announcement are for the tests.
    public init(folder: URL, port: UInt16 = Link.port, advertises: Bool = true) {
        store = RemoteStore(folder: folder)
        self.port = port
        self.advertises = advertises
        saved = store.phones()
        phones = saved?.phones ?? []
        events = store.log()
    }

    public var mac: UUID? { saved?.mac }
    public private(set) var openPort: UInt16?

    // MARK: On and off

    public func start(_ desk: any RemoteDesk) {
        self.desk = desk
        guard saved != nil else { status = .failed(String(localized: "The list of paired phones cannot be read.")); return }
        // A new Mac's name must be the same the next time.
        if phones.isEmpty { keep() }
        restart()
    }

    public func stop() {
        endPairing(restarts: false)
        generation += 1
        restarting?.cancel()
        listener?.cancel(); listener = nil; openPort = nil
        for s in sessions.values { end(s) }
        status = .off
    }

    /// The secrets a listener accepts are fixed, so a change needs a new one.
    /// Connections already open are not touched.
    private func restart() {
        guard let saved else { return }
        generation += 1
        let run = generation, before = restarting, old = listener
        listener = nil
        if status != .on { status = .starting }
        let keys = phones.map { ChannelKey(identity: $0.id.uuidString, key: $0.key) } + (pairing.map { [$0.channelKey] } ?? [])
        restarting = Task { [weak self] in
            await before?.value
            if let old { await Self.close(old) }
            guard let self, run == generation, !Task.isCancelled else { return }
            // Nobody could come in: do not even listen.
            guard !keys.isEmpty else { openPort = nil; status = .on; return }
            do {
                let l = try NWListener(using: Channel.parameters(keys), on: NWEndpoint.Port(rawValue: openPort ?? port) ?? .any)
                if advertises { l.service = NWListener.Service(name: saved.mac.uuidString, type: Link.service) }
                l.newConnectionHandler = { [weak self] c in Task { @MainActor in self?.accept(c, run) } }
                l.stateUpdateHandler = { [weak self, weak l] s in
                    let port = l?.port?.rawValue
                    Task { @MainActor in self?.changed(s, port, run) }
                }
                listener = l
                l.start(queue: .main)
            } catch { failed(error, run) }
        }
    }

    private static func close(_ l: NWListener) async {
        let once = OnceFlag()
        await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
            l.stateUpdateHandler = { if case .cancelled = $0, once.first() { k.resume() } }
            l.cancel()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if once.first() { k.resume() } }
        }
    }

    private func changed(_ s: NWListener.State, _ port: UInt16?, _ run: Int) {
        guard run == generation else { return }
        switch s {
        case .ready:
            openPort = port; status = .on
            pairing?.port = port ?? self.port
            pairing?.hosts = Self.addresses()
            code = pairing
        case .failed(let e), .waiting(let e): failed(e, run)
        default: break
        }
    }

    private func failed(_ e: Error, _ run: Int) {
        guard run == generation else { return }
        listener?.cancel(); listener = nil
        status = .failed(String(localized: "The iPhone cannot connect: \(e.localizedDescription)"))
        // The network may come back, or the port may be freed.
        Task {
            try? await Task.sleep(for: .seconds(5))
            if run == generation { restart() }
        }
    }

    // MARK: Pairing

    public func beginPairing(name: String) {
        guard let saved, status != .off else { return }
        newest = nil
        code = nil
        pairing = PairingCode(mac: saved.mac, name: name, hosts: [], port: port)
        expiry?.cancel()
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(PairingCode.lifetime))
            if !Task.isCancelled { self?.endPairing() }
        }
        restart()
    }

    public func endPairing() { endPairing(restarts: true) }
    private func endPairing(restarts: Bool) {
        expiry?.cancel(); expiry = nil
        guard pairing != nil else { return }
        pairing = nil; code = nil
        if restarts { restart() }
    }

    public func remove(_ phone: UUID) {
        guard let p = phones.first(where: { $0.id == phone }) else { return }
        phones.removeAll { $0.id == phone }
        keep()
        for s in sessions.values where s.phone == phone { end(s) }
        note(p.name, .removed)
        if status != .off { restart() }
    }

    private func enroll(_ e: Enrollment, _ s: Session) async {
        guard let c = pairing, c.accepts(e, challenge: s.challenge) else {
            note(nil, .rejected)
            try? await s.channel.send(MacMessage.refused(.pairing))
            return
        }
        // Before anything that waits: the code works once.
        let name = String(VisibleText.of(e.name).replacing("\n", with: " ").prefix(40))
        let p = PairedPhone(id: UUID(), name: name.isEmpty ? "iPhone" : name, key: .random(32), sessionKey: e.sessionKey, approvalKey: e.approvalKey)
        pairing = nil; code = nil
        expiry?.cancel()
        phones.append(p)
        guard keep() else { phones.removeLast(); restart(); return }
        newest = p
        note(p.name, .paired)
        try? await s.channel.send(MacMessage.paired(Membership(device: p.id, key: p.key)))
        restart()
        // Time to read it: closing at once could cut it off.
        try? await Task.sleep(for: .seconds(1))
    }

    @discardableResult private func keep() -> Bool {
        saved?.phones = phones
        guard let saved else { return false }
        do { try store.save(saved); return true } catch { status = .failed(error.localizedDescription); return false }
    }

    private func note(_ phone: String?, _ k: RemoteEvent.Kind, _ detail: String? = nil) {
        // Somebody who keeps trying must not push the rest out of the list.
        if k == .rejected, let l = events.last, l.kind == .rejected, l.date.timeIntervalSinceNow > -60 { return }
        events.append(RemoteEvent(phone: phone ?? "", kind: k, detail: detail))
        events.removeFirst(max(0, events.count - RemoteStore.events))
        store.save(events)
    }

    // MARK: Sessions

    private func accept(_ connection: NWConnection, _ run: Int) {
        guard run == generation, sessions.count < Self.mostSessions else { connection.cancel(); return }
        let s = Session(Channel(accepted: connection))
        sessions[ObjectIdentifier(s)] = s
        Task {
            // Whoever does not introduce themselves leaves the place to others.
            let limit = Task { try? await Task.sleep(for: .seconds(15)); if !Task.isCancelled, s.phone == nil { s.channel.close() } }
            try? await serve(s)
            limit.cancel()
            end(s)
        }
    }

    private func end(_ s: Session) {
        s.channel.close()
        s.pushing?.cancel()
        s.poke()
        sessions[ObjectIdentifier(s)] = nil
        connected = Set(sessions.values.compactMap(\.phone))
    }

    private func isOpen(_ s: Session) -> Bool { sessions[ObjectIdentifier(s)] === s }

    private func serve(_ s: Session) async throws {
        try await s.channel.open(within: 10)
        guard let mac else { return }
        try await s.channel.send(MacMessage.challenge(s.challenge, mac: mac, version: Link.version))
        switch try await s.channel.receive(PhoneRequest.self, most: 4096) {
        case .pair(let e): await enroll(e, s); return
        case .hello(let id, let signature):
            guard let p = phones.first(where: { $0.id == id }), Trust.verify(signature, Trust.session(mac: mac, device: id, challenge: s.challenge), key: p.sessionKey) else {
                note(nil, .rejected)
                try await s.channel.send(MacMessage.refused(.unknown))
                return
            }
            guard isOpen(s) else { return }
            s.phone = id
            connected.insert(id)
            seen(id)
        default: note(nil, .rejected); return
        }
        try await s.channel.send(MacMessage.welcome)
        s.pushing = Task { await push(s) }
        while isOpen(s) {
            let r = try await s.channel.receive(PhoneRequest.self)
            // It may have been removed while this was on its way.
            guard isOpen(s), let p = phones.first(where: { $0.id == s.phone }) else { return }
            try await handle(r, p, s)
        }
    }

    private func seen(_ id: UUID) {
        guard let i = phones.firstIndex(where: { $0.id == id }) else { return }
        // A phone that comes and goes is one visit.
        if (phones[i].lastSeen ?? .distantPast).timeIntervalSinceNow < -600 { note(phones[i].name, .connected) }
        phones[i].lastSeen = Date()
        keep()
    }

    private func handle(_ r: PhoneRequest, _ p: PairedPhone, _ s: Session) async throws {
        guard let desk else { return }
        switch r {
        case .pair, .hello: s.channel.close()
        case .open(let id):
            s.chat = id; s.sent = [:]; s.order = nil; s.live = nil
            s.poke()
        case .ask(let a):
            if let done = asked[a.id] { try await s.channel.send(MacMessage.received(a.id, chat: done)); return }
            desk.remoteUsed()
            guard a.text.utf8.count <= Link.longestText, !a.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let chat = desk.remoteAsk(a.text, chat: a.chat, project: a.project, reasoning: a.reasoning, later: a.later == true) else {
                try await s.channel.send(MacMessage.rejected(a.id)); return
            }
            asked[a.id] = chat; askedOrder.append(a.id)
            if askedOrder.count > 500 { asked[askedOrder.removeFirst()] = nil }
            note(p.name, .asked, desk.remoteChat(chat)?.project)
            try await s.channel.send(MacMessage.received(a.id, chat: chat))
        case .stop(let chat):
            desk.remoteUsed()
            desk.remoteStop(chat)
            note(p.name, .stopped)
        case .answer(let a):
            desk.remoteUsed()
            answer(a, p)
            for s in sessions.values { s.poke() }
        // Apart from the rest: "Stop" must not wait for the guardian.
        case .settings(let project):
            guard !s.isBusy else { return }
            s.isBusy = true
            Task { await showSettings(project, s) }
        case .change(let c):
            // Used, whatever happens next.
            let page = s.page
            s.page = nil
            guard !s.isBusy, let page, page.project == c.project, c.change.isAllowed, let mac,
                  Trust.verify(c.signature, Trust.change(c.change, project: c.project, challenge: page.challenge, mac: mac, device: p.id), key: p.approvalKey) else {
                note(p.name, .rejected)
                try await s.channel.send(MacMessage.changed(c.id, problem: .refused))
                return
            }
            s.isBusy = true
            Task {
                let problem = await desk.remoteChange(c.change, in: c.project)
                if problem == nil { note(p.name, c.change, in: c.project) }
                await showSettings(c.project, s)
                try? await s.channel.send(MacMessage.changed(c.id, problem: problem))
            }
        }
    }

    private func showSettings(_ project: String, _ s: Session) async {
        let page = await desk?.remoteSettings(project)
        // Before the phone has it, or what it does next could come too early.
        s.isBusy = false
        guard let p = page, isOpen(s) else { return }
        s.page = (p.project, p.challenge)
        try? await s.channel.send(MacMessage.settings(p))
    }

    private func note(_ phone: String, _ c: ProjectChange, in project: String) {
        switch c {
        case .asksEverything: note(phone, .changedConfirmations, project)
        case .web: note(phone, .changedWeb, project)
        case .allow(let h): note(phone, .addedSite, "\(h) · \(project)")
        case .remove(let h): note(phone, .removedSite, "\(h) · \(project)")
        }
    }

    /// The Mac decides, on what it is asking right now: the phone is only
    /// believed about who said yes.
    private func answer(_ a: PhoneRequest.Answer, _ p: PairedPhone) {
        guard let mac, let now = currentQuestion(), now.question.id == a.question else { return }
        if a.allows {
            guard let s = a.signature, Trust.verify(s, Trust.approval(now.question, mac: mac, device: p.id), key: p.approvalKey) else {
                note(p.name, .rejected)
                return
            }
        }
        // Used, whatever happens next.
        question = nil
        // What comes with a yes is not read: only Face ID says yes, and nothing else rides on it.
        var correction = a.allows ? nil : a.correction?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let c = correction, c.isEmpty || c.utf8.count > Link.longestText { correction = nil }
        guard desk?.remoteAnswer(now.key, allows: a.allows, correction: correction) == true else { return }
        switch now.question.subject {
        case .command: note(p.name, a.allows ? .allowedCommand : .refused, now.question.project)
        case .site(let host, _, _, _): note(p.name, a.allows ? .allowedSite : .refused, host)
        }
    }

    /// The same question keeps its challenge until it is answered or changes.
    private func currentQuestion() -> (key: String, question: MacQuestion)? {
        guard let new = desk?.remoteQuestion() else { question = nil; return nil }
        if let old = question, old.key == new.key, old.question.subject == new.question.subject,
           old.question.chat == new.question.chat, old.question.project == new.question.project { return old }
        question = new
        return new
    }

    // MARK: What the phone sees

    /// Sends what changed, at most ten times a second, and waits for the phone
    /// to take it.
    private func push(_ s: Session) async {
        do {
            while isOpen(s), !Task.isCancelled {
                s.isStale = false
                let news = withObservationTracking { compose(s) } onChange: { Task { @MainActor in s.poke() } }
                for m in news { try await s.channel.send(m) }
                try await Task.sleep(for: .milliseconds(100))
                if !s.isStale, isOpen(s) { await withCheckedContinuation { k in s.wake = { k.resume() } } }
            }
        } catch { end(s) }
    }

    private func compose(_ s: Session) -> [MacMessage] {
        guard let desk else { return [] }
        var out: [MacMessage] = []
        var state = desk.remoteState()
        state.question = currentQuestion()?.question
        // Asking the system at every change would be a waste.
        state.hosts = s.state?.hosts ?? Self.addresses()
        if state != s.state { s.state = state; out.append(.state(state)) }
        if let id = s.chat {
            if let c = desk.remoteChat(id) {
                let (all, earlier) = c.remoteMessages(), order = all.map(\.id)
                let changed = all.filter { s.sent[$0.id] != $0 }
                if order != s.order || !changed.isEmpty {
                    s.order = order
                    s.sent = Dictionary(all.map { ($0.id, $0) }) { $1 }
                    out.append(.chat(ChatPage(chat: id, order: order, changed: changed, hasEarlier: earlier)))
                }
            }
            let live = desk.remoteLive().flatMap { $0.chat == id ? $0 : nil } ?? Live(chat: id, text: "")
            if live != s.live { s.live = live; out.append(.live(live)) }
        }
        return out
    }

    /// Where a phone may find this Mac: on the local network, and in a VPN if it is on.
    nonisolated static func addresses() -> [String] {
        var out: [String] = [], first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        for i in sequence(first: first, next: { $0?.pointee.ifa_next }) {
            guard let i = i?.pointee, let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET),
                  i.ifa_flags & UInt32(IFF_UP) != 0, i.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: i.ifa_name)
            // Not the networks of virtual machines, which exist only inside the Mac.
            guard name.hasPrefix("en") || name.hasPrefix("utun") || name.hasPrefix("ppp") || name.hasPrefix("ipsec") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let s = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if !s.hasPrefix("169.254."), !out.contains(s) { out.append(s) }
        }
        return Array(out.prefix(6))
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func first() -> Bool { lock.withLock { defer { done = true }; return !done } }
}
