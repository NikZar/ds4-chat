import CryptoKit
import Foundation
import Network
import Observation
import Testing
@testable import DwarfshellCore
@testable import DS4Link

struct TestKeys: PhoneKeys {
    let session = P256.Signing.PrivateKey(), approval = P256.Signing.PrivateKey()
    var sessionKey: Data { session.publicKey.x963Representation }
    var approvalKey: Data { approval.publicKey.x963Representation }
    func signSession(_ d: Data) async throws -> Data { try session.signature(for: d).derRepresentation }
    func signApproval(_ d: Data) async throws -> Data { try approval.signature(for: d).derRepresentation }
}

@MainActor @Observable private final class Desk: RemoteDesk {
    var state = MacState()
    var chats: [Conversation] = []
    var live: Live?
    var question: (key: String, question: MacQuestion)?
    var answers: [String] = []
    var asked: [String] = []
    var stopped: [UUID] = []
    var uses = 0
    func remoteState() -> MacState { state }
    func remoteQuestion() -> (key: String, question: MacQuestion)? {
        // Like the real one, it makes a new challenge every time.
        question.map { ($0.key, MacQuestion(chat: $0.question.chat, project: $0.question.project, subject: $0.question.subject)) }
    }
    func remoteChat(_ id: UUID) -> Conversation? { chats.first { $0.id == id } }
    func remoteLive() -> Live? { live }
    var changed: [ProjectChange] = []
    var reasonings: [Reasoning?] = []
    var laters: [Bool] = []
    var corrections: [String?] = []
    var slow = false
    func remoteSettings(_ project: String) async -> ProjectPage? { project == "site" || project == "other" ? ProjectPage(project: project, asksEverything: !changed.contains(.asksEverything(false)), web: .chosen) : nil }
    func remoteChange(_ c: ProjectChange, in project: String) async -> ChangeProblem? {
        while slow { try? await Task.sleep(for: .milliseconds(10)) }
        if c == .allow("bad.example") { return .dangerous }
        changed.append(c)
        return nil
    }
    func remoteAsk(_ text: String, chat: UUID?, project: String?, reasoning: Reasoning?, later: Bool) -> UUID? {
        reasonings.append(reasoning)
        laters.append(later)
        guard project == nil || project == "site" else { return nil }
        if let chat, remoteChat(chat) == nil { return nil }
        asked.append(text)
        return chat ?? UUID()
    }
    func remoteStop(_ chat: UUID) { stopped.append(chat) }
    func remoteAnswer(_ key: String, allows: Bool, correction: String?) -> Bool {
        guard question?.key == key else { return false }
        answers.append("\(key) \(allows)")
        corrections.append(correction)
        question = nil
        return true
    }
    func remoteUsed() { uses += 1 }
    func ask(_ key: String, _ s: MacQuestion.Subject = .command("ls", warning: nil)) { question = (key, MacQuestion(chat: UUID(), project: "site", subject: s)) }
}

@MainActor @Suite(.serialized) struct RemoteTests {
    init() { MacClient.patience = 1 }
    private final class Place {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        deinit { try? FileManager.default.removeItem(at: folder) }
    }

    private func wait(_ f: () -> Bool) async throws {
        for _ in 0..<500 where !f() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(f())
    }

    private func host(_ p: Place, _ d: Desk) async throws -> RemoteHost {
        let h = RemoteHost(folder: p.folder, port: 0, advertises: false)
        h.start(d)
        try await wait { h.status == .on }
        return h
    }

    /// The addresses of this computer are left out: the tests stay on it.
    private func code(_ h: RemoteHost) async throws -> PairingCode {
        h.beginPairing(name: "Mac")
        try await wait { h.code != nil }
        var c = h.code!
        c.hosts = ["127.0.0.1"]
        return c
    }

    private func pair(_ h: RemoteHost, _ k: TestKeys, name: String = "Phone") async throws -> PairedMac {
        var m = try await MacClient.pair(try await code(h), name: name, keys: k)
        try await wait { !h.isPairing && h.openPort != nil && h.status == .on }
        m.port = h.openPort!
        return m
    }

    private func connect(_ m: PairedMac, _ k: TestKeys) async throws -> MacClient {
        let c = MacClient(m, keys: k)
        c.start()
        try await wait { c.status == .connected }
        return c
    }

    /// Speaks the protocol by hand, to try what the app would never do.
    private func raw(_ m: PairedMac, _ k: TestKeys) async throws -> (Channel, Data) {
        var last: Error = LinkError(why: "no try")
        for _ in 0..<20 {
            let c = Channel(to: PairedMac.endpoint("127.0.0.1", m.port)!, key: ChannelKey(m.membership))
            do {
                try await c.open(within: 3)
                guard case .challenge(let d, _, _) = try await c.receive(MacMessage.self) else { throw LinkError(why: "challenge") }
                return (c, d)
            } catch { last = error; c.close(); try await Task.sleep(for: .milliseconds(50)) }
        }
        throw last
    }

    @Test(.timeLimit(.minutes(1))) func aPairedPhoneWorks() async throws {
        let p = Place(), d = Desk(), k = TestKeys()
        var chat = Conversation(systemPrompt: "secret instructions", effort: .low)
        var u = Message(role: .user, text: "hello"); u.note = "a note for the model"
        var a = Message(role: .assistant, text: "hi"); a.reasoning = "thoughts"
        chat.messages = [u, a]
        d.chats = [chat]
        d.state.name = "Mac"
        let h = try await host(p, d)
        #expect(h.openPort == nil, "without phones nobody can even knock")
        let m = try await pair(h, k, name: "Ni\u{202E}ko")
        #expect(h.phones.map(\.name) == ["Ni⟨U+202E⟩ko"] && h.newest?.id == m.membership.device)
        let c = try await connect(m, k)
        try await wait { c.state.name == "Mac" && h.connected == [m.membership.device] }
        c.open(chat.id)
        try await wait { c.isLoaded }
        #expect(c.messages.map(\.text) == ["hello", "hi"])
        // Only what changes travels, and the reply arrives while it is written.
        d.live = Live(chat: chat.id, text: "wri")
        try await wait { c.live?.text == "wri" }
        d.live = nil
        d.chats[0].messages.append(Message(role: .assistant, text: "written"))
        try await wait { c.messages.count == 3 && c.live == nil }
        let ask = PhoneRequest.Ask(chat: chat.id, text: "go on")
        #expect(await c.ask(ask) == chat.id)
        #expect(await c.ask(ask) == chat.id)
        #expect(d.asked == ["go on"], "sent again, asked once")
        #expect(await c.ask(.init(chat: nil, project: "unknown", text: "x")) == nil)
        #expect(await c.ask(.init(chat: UUID(), text: "x")) == nil)
        #expect(await c.ask(.init(chat: chat.id, text: " \n")) == nil)
        c.stopReply(chat.id)
        try await wait { d.stopped == [chat.id] }
        #expect(d.uses > 0)
        c.stop(); h.stop()
    }

    @Test(.timeLimit(.minutes(1))) func approvesOnlyWhatIsAsked() async throws {
        let p = Place(), d = Desk(), k = TestKeys()
        let h = try await host(p, d), m = try await pair(h, k), c = try await connect(m, k)
        d.ask("one")
        try await wait { c.state.question != nil }
        try await c.answer(c.state.question!, allows: true)
        try await wait { d.answers == ["one true"] }
        d.ask("two", .site(host: "example.org", sends: true, method: "POST", path: "/"))
        try await wait { if case .site = c.state.question?.subject { true } else { false } }
        try await c.answer(c.state.question!, allows: false)
        try await wait { d.answers == ["one true", "two false"] }
        #expect(h.events.map(\.kind) == [.paired, .connected, .allowedCommand, .refused])
        // Shown on the phone, but already another one on the Mac.
        d.ask("three")
        try await wait { if case .command = c.state.question?.subject { true } else { false } }
        let old = c.state.question!
        d.ask("four", .command("rm -rf .", warning: nil))
        try await wait { c.state.question != nil && c.state.question != old }
        await #expect(throws: LinkError.self) { try await c.answer(old, allows: true) }
        #expect(d.answers.count == 2)
        c.stop(); h.stop()
    }

    @Test(.timeLimit(.minutes(1))) func refusesForgedAndOldApprovals() async throws {
        let p = Place(), d = Desk(), k = TestKeys()
        let h = try await host(p, d), m = try await pair(h, k), me = m.membership.device
        d.ask("one", .command("rm -rf .", warning: "careful"))
        let (c, challenge) = try await raw(m, k)
        try await c.send(PhoneRequest.hello(device: me, signature: try await k.signSession(Trust.session(mac: m.mac, device: me, challenge: challenge))))
        var q: MacQuestion?
        func next() async throws {
            q = nil
            while q == nil { if case .state(let s) = try await c.receive(MacMessage.self) { q = s.question } }
        }
        try await next()
        let real = q!, good = Trust.approval(real, mac: m.mac, device: me)
        var other = real; other.subject = .command("ls", warning: "careful")
        var quiet = real; quiet.subject = .command("rm -rf .", warning: nil)
        var again = real; again.challenge = .random(32)
        let bad: [Data?] = [nil, Data(), try await k.signSession(good), try await TestKeys().signApproval(good),
                            try await k.signApproval(Trust.approval(other, mac: m.mac, device: me)), try await k.signApproval(Trust.approval(quiet, mac: m.mac, device: me)),
                            try await k.signApproval(Trust.approval(again, mac: m.mac, device: me)), try await k.signApproval(Trust.approval(real, mac: m.mac, device: UUID())),
                            try await k.signApproval(Trust.approval(real, mac: UUID(), device: me))]
        for s in bad { try await c.send(PhoneRequest.answer(.init(question: real.id, allows: true, signature: s))) }
        try await c.send(PhoneRequest.answer(.init(question: UUID(), allows: true, signature: try await k.signApproval(good))))
        // Requests are handled in order: once this is done, so are the others.
        try await c.send(PhoneRequest.stop(UUID()))
        try await wait { d.stopped.count == 1 }
        #expect(d.answers.isEmpty && h.events.last { $0.kind == .rejected } != nil)
        let yes = PhoneRequest.answer(.init(question: real.id, allows: true, signature: try await k.signApproval(good)))
        try await c.send(yes)
        try await wait { d.answers == ["one true"] }
        // The same command, asked again: the yes of before is worth nothing.
        d.ask("two", .command("rm -rf .", warning: "careful"))
        try await c.send(yes)
        try await c.send(PhoneRequest.stop(UUID()))
        try await wait { d.stopped.count == 2 }
        #expect(d.answers == ["one true"])
        c.close(); h.stop()
    }

    @Test(.timeLimit(.minutes(1))) func changesAProjectAfterFaceID() async throws {
        let p = Place(), d = Desk(), k = TestKeys()
        let h = try await host(p, d), m = try await pair(h, k), c = try await connect(m, k)
        c.showSettings(of: "unknown")
        c.showSettings(of: "site")
        try await wait { c.page?.project == "site" }
        let first = c.page!
        #expect(first.asksEverything)
        #expect(try await c.change(.asksEverything(false), on: first) == nil)
        #expect(d.changed == [.asksEverything(false)] && c.page?.asksEverything == false && c.page?.challenge != first.challenge)
        // The page of before is worth nothing.
        await #expect(throws: LinkError.self) { try await c.change(.web(.read), on: first) }
        #expect(try await c.change(.allow("bad.example"), on: c.page!) == .dangerous)
        #expect(try await c.change(.allow("example.org"), on: c.page!) == nil)
        #expect(h.events.map(\.kind) == [.paired, .connected, .changedConfirmations, .addedSite])
        // While the guardian thinks, "Stop" still works.
        d.slow = true
        let page = c.page!, job = Task { try await c.change(.web(.read), on: page) }
        try await Task.sleep(for: .milliseconds(200))
        c.stopReply(UUID())
        try await wait { d.stopped.count == 1 }
        #expect(d.changed.count == 2)
        d.slow = false
        let done = try await job.value
        #expect(done == nil && d.changed.last == .web(.read))
        _ = await c.ask(.init(chat: nil, text: "x", reasoning: .high))
        #expect(d.reasonings == [.high])
        c.stop(); h.stop()
    }

    @Test(.timeLimit(.minutes(1))) func refusesForgedAndOldChanges() async throws {
        let p = Place(), d = Desk(), k = TestKeys()
        let h = try await host(p, d), m = try await pair(h, k), me = m.membership.device
        let (c, challenge) = try await raw(m, k)
        try await c.send(PhoneRequest.hello(device: me, signature: try await k.signSession(Trust.session(mac: m.mac, device: me, challenge: challenge))))
        func page() async throws -> ProjectPage {
            try await c.send(PhoneRequest.settings("site"))
            while true { if case .settings(let p) = try await c.receive(MacMessage.self) { return p } }
        }
        func result(_ x: ProjectChange, _ s: Data, project: String = "site") async throws -> ChangeProblem? {
            try await c.send(PhoneRequest.change(.init(project: project, change: x, signature: s)))
            while true { if case .changed(_, let r) = try await c.receive(MacMessage.self) { return r } }
        }
        let off = ProjectChange.asksEverything(false)
        func text(_ x: ProjectChange, _ p: ProjectPage, project: String = "site", mac: UUID? = nil, device: UUID? = nil) -> Data {
            Trust.change(x, project: project, challenge: p.challenge, mac: mac ?? m.mac, device: device ?? me)
        }
        // Without having asked for the page.
        #expect(try await result(off, k.signApproval(text(off, ProjectPage(project: "site", asksEverything: true)))) == .refused)
        let forged: [(ProjectPage) async throws -> Data] = [
            { _ in Data() }, { try await k.signSession(text(off, $0)) }, { try await TestKeys().signApproval(text(off, $0)) },
            { try await k.signApproval(text(.asksEverything(true), $0)) }, { try await k.signApproval(text(off, $0, project: "other")) },
            { try await k.signApproval(text(off, $0, mac: UUID())) }, { try await k.signApproval(text(off, $0, device: UUID())) },
            // A yes to a command with the same challenge.
            { try await k.signApproval(Trust.approval(MacQuestion(challenge: $0.challenge, chat: UUID(), project: "site", subject: .command("borders", warning: nil)), mac: m.mac, device: me)) },
        ]
        for f in forged { #expect(try await result(off, f(page())) == .refused) }
        // Signed well, but not for a phone; and a good one on another project's page.
        for x in [ProjectChange.web(.open), .allow("localhost"), .allow("EXAMPLE.org"), .remove("a b")] {
            let p = try await page()
            #expect(try await result(x, k.signApproval(text(x, p))) == .refused)
        }
        var p1 = try await page()
        #expect(try await result(off, k.signApproval(text(off, p1, project: "other")), project: "other") == .refused)
        // A failed try uses the page up.
        #expect(try await result(off, k.signApproval(text(off, p1))) == .refused)
        #expect(d.changed.isEmpty)
        p1 = try await page()
        let good = try await k.signApproval(text(off, p1))
        #expect(try await result(off, good) == nil)
        #expect(try await result(off, good) == .refused)
        #expect(d.changed == [off])
        c.close(); h.stop()
    }

    @Test(.timeLimit(.minutes(1))) func correctionsTravel() async throws {
        let p = Place(), d = Desk(), k = TestKeys()
        var chat = Conversation(systemPrompt: "", effort: .low)
        var skipped = Message(role: .tool, text: "not run")
        skipped.record = CommandRecord(callID: "1", command: "ls", outcome: .notRun, skippedForCorrection: true)
        var said = Message(role: .user, text: "use blue"); said.correction = true; said.note = "a note for the model"
        chat.messages = [Message(role: .user, text: "hello"), skipped, said]
        d.chats = [chat]
        d.state.corrects = true
        d.state.waiting = [.init(id: UUID(), chat: chat.id, text: "soon", entersAtNextStep: true)]
        let h = try await host(p, d), m = try await pair(h, k), c = try await connect(m, k)
        try await wait { c.state.corrects == true && c.state.waiting.first?.entersAtNextStep == true }
        c.open(chat.id)
        try await wait { c.isLoaded }
        #expect(c.messages.map(\.correction) == [nil, nil, true] && c.messages[1].skippedForCorrection == true && c.messages[1].outcome == .notRun)
        // Before the next step unless the phone says later.
        #expect(await c.ask(.init(chat: chat.id, text: "now")) == chat.id)
        #expect(await c.ask(.init(chat: chat.id, text: "after", later: true)) == chat.id)
        #expect(d.laters == [false, true])
        // What to do instead goes with a no, and never with a yes.
        d.ask("one")
        try await wait { c.state.question != nil }
        try await c.answer(c.state.question!, allows: false, correction: " use blue \n")
        try await wait { d.answers == ["one false"] }
        let first = c.state.question
        d.ask("two")
        try await wait { c.state.question != nil && c.state.question != first }
        try await c.answer(c.state.question!, allows: true, correction: "and this")
        try await wait { d.answers == ["one false", "two true"] }
        #expect(d.corrections == ["use blue", nil])
        // A phone that sends it with a yes all the same gets the yes alone.
        c.stop()
        try await wait { h.connected.isEmpty }
        d.ask("three")
        let me = m.membership.device, (r, challenge) = try await raw(m, k)
        try await r.send(PhoneRequest.hello(device: me, signature: try await k.signSession(Trust.session(mac: m.mac, device: me, challenge: challenge))))
        var q: MacQuestion?
        while q == nil { if case .state(let s) = try await r.receive(MacMessage.self) { q = s.question } }
        let s = try await k.signApproval(Trust.approval(q!, mac: m.mac, device: me))
        try await r.send(PhoneRequest.answer(.init(question: q!.id, allows: true, signature: s, correction: "hidden")))
        try await wait { d.answers.count == 3 }
        #expect(d.answers[2] == "three true" && d.corrections == ["use blue", nil, nil])
        r.close(); h.stop()
    }

    /// What iPhone 0.1.0 knows of each message, to read what a new Mac writes.
    private struct OldWaiting: Codable { var id: UUID, chat: UUID, text: String }
    private struct OldMessage: Codable { var id: UUID, kind: ChatMessage.Kind, text: String, files: [String], command: String?, outcome: ChatMessage.Outcome?, exitCode: Int?, error: String?, interrupted: Bool, truncated: Bool }
    private struct OldAsk: Codable { var id: UUID, chat: UUID?, project: String?, text: String, reasoning: Reasoning? }
    private struct OldAnswer: Codable { var question: UUID, allows: Bool, signature: Data? }

    /// Corrections add only values that may be missing: iPhone 0.1.0 and a new Mac still read each other, with version 1.
    @Test func correctionsKeepTheVersionBefore() throws {
        #expect(Link.version == 1)
        let enc = JSONEncoder(), dec = JSONDecoder()
        func text<T: Encodable>(_ v: T) throws -> String { String(decoding: try enc.encode(v), as: UTF8.self) }
        // Without the new values, a message is written exactly as before.
        let plain = try text(PhoneRequest.ask(.init(chat: nil, text: "x"))) + (try text(PhoneRequest.answer(.init(question: UUID(), allows: false))))
            + (try text(MacState.Waiting(id: UUID(), chat: UUID(), text: "x"))) + (try text(ChatMessage(kind: .user, text: "x"))) + (try text(MacState()))
        for new in ["later", "orrect", "entersAtNextStep", "skipped"] { #expect(!plain.contains(new), "\(new)") }
        // What 0.1.0 writes, a new Mac reads.
        let id = UUID()
        let ask = try dec.decode(PhoneRequest.self, from: enc.encode(["ask": ["_0": OldAsk(id: id, chat: nil, project: nil, text: "x", reasoning: nil)]]))
        #expect(ask == .ask(.init(id: id, chat: nil, text: "x")))
        let answer = try dec.decode(PhoneRequest.self, from: enc.encode(["answer": ["_0": OldAnswer(question: id, allows: false, signature: nil)]]))
        #expect(answer == .answer(.init(question: id, allows: false)))
        // What a new Mac writes, 0.1.0 reads: the new values are left aside, and no outcome is new.
        var m = ChatMessage(kind: .command, text: "not run"); m.outcome = .notRun; m.skippedForCorrection = true; m.correction = true
        let old = try dec.decode(OldMessage.self, from: enc.encode(m))
        #expect(old.outcome == .notRun && old.text == "not run")
        #expect(try dec.decode(OldWaiting.self, from: enc.encode(MacState.Waiting(id: id, chat: id, text: "x", entersAtNextStep: true))).text == "x")
        // A command skipped for a correction travels with an outcome that 0.1.0 knows.
        #expect(Conversation.remoteOutcome(.notRun) == .notRun)
        var s = MacState(); s.corrects = true
        #expect(try text(s).contains("corrects"))
    }

    /// The app of before must go on working with a new Mac, and the reverse.
    @Test func understandsTheVersionBefore() throws {
        var s = MacState(); s.chats = [.init(id: UUID(), title: "x", project: nil, updatedAt: Date())]
        let old = String(decoding: try JSONEncoder().encode(s), as: UTF8.self)
        #expect(!old.contains("easoning"))
        #expect(try JSONDecoder().decode(MacState.self, from: Data(old.utf8)) == s)
        let ask = String(decoding: try JSONEncoder().encode(PhoneRequest.Ask(chat: nil, text: "x")), as: UTF8.self)
        #expect(!ask.contains("reasoning"))
    }

    @Test(.timeLimit(.minutes(1))) func strangersStayOut() async throws {
        let p = Place(), d = Desk(), k = TestKeys()
        let h = try await host(p, d), m = try await pair(h, k), me = m.membership.device
        // Without the secret there is no connection.
        var wrong = m; wrong.membership.key = .random(32)
        await #expect(throws: (any Error).self) { try await self.once(wrong) }
        var unknown = m; unknown.membership.device = UUID()
        await #expect(throws: (any Error).self) { try await self.once(unknown) }
        // With the secret but another key, or with an old signature.
        let (_, old) = try await raw(m, k)
        for s in [try await TestKeys().signSession(Data()), try await k.signSession(Trust.session(mac: m.mac, device: me, challenge: old))] {
            let (c, _) = try await raw(m, k)
            try await c.send(PhoneRequest.hello(device: me, signature: s))
            #expect(try await c.receive(MacMessage.self) == .refused(.unknown))
        }
        // Before saying who they are, nothing is listened to.
        for r in [PhoneRequest.ask(.init(chat: nil, text: "x")), .open(UUID()), .stop(UUID())] {
            let (c, _) = try await raw(m, k)
            try await c.send(r)
            await #expect(throws: (any Error).self) { try await c.receive(MacMessage.self) }
        }
        let (big, _) = try await raw(m, k)
        try await big.send(PhoneRequest.ask(.init(chat: nil, text: String(repeating: "x", count: 5000))))
        await #expect(throws: (any Error).self) { try await big.receive(MacMessage.self) }
        #expect(d.asked.isEmpty && d.stopped.isEmpty)
        h.stop()
    }

    private func once(_ m: PairedMac) async throws {
        let c = Channel(to: PairedMac.endpoint("127.0.0.1", m.port)!, key: ChannelKey(m.membership))
        defer { c.close() }
        try await c.open(within: 3)
        _ = try await c.receive(MacMessage.self)
    }

    @Test(.timeLimit(.minutes(1))) func theCodeWorksOnceAndOnlyOnScreen() async throws {
        let p = Place(), d = Desk(), k = TestKeys()
        let h = try await host(p, d)
        var c = try await code(h)
        // Seen, but the user closes it.
        h.endPairing()
        await #expect(throws: (any Error).self) { _ = try await MacClient.pair(c, name: "x", keys: k) }
        #expect(h.phones.isEmpty)
        c = try await code(h)
        _ = try await MacClient.pair(c, name: "Phone", keys: k)
        await #expect(throws: (any Error).self) { _ = try await MacClient.pair(c, name: "Other", keys: TestKeys()) }
        #expect(h.phones.count == 1)
        // A paired phone cannot bring in another one without a code on screen.
        try await wait { h.status == .on && h.openPort != nil }
        c.expires = Date(timeIntervalSinceNow: -1)
        #expect(!c.accepts(Enrollment(name: "x", sessionKey: k.sessionKey, approvalKey: k.approvalKey, code: c, challenge: Data()), challenge: Data()))
        h.stop()
    }

    @Test(.timeLimit(.minutes(1))) func removingAPhoneCutsItOff() async throws {
        let p = Place(), d = Desk(), k = TestKeys(), k2 = TestKeys()
        let h = try await host(p, d), m = try await pair(h, k), c = try await connect(m, k)
        // Pairing another does not disturb the first.
        let m2 = try await pair(h, k2, name: "Second"), c2 = try await connect(m2, k2)
        #expect(c.status == .connected && h.connected.count == 2)
        h.remove(m.membership.device)
        try await wait { c.status != .connected && h.connected == [m2.membership.device] }
        c.stop()
        try await wait { h.status == .on && h.openPort != nil }
        await #expect(throws: (any Error).self) { try await self.once(m) }
        #expect(c2.status == .connected)
        // Off means off, and the phones are remembered in a private file.
        h.stop()
        try await wait { c2.status != .connected && h.connected.isEmpty }
        c2.stop()
        let file = p.folder.appending(path: "phones.json")
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        let again = RemoteHost(folder: p.folder, port: 0, advertises: false)
        #expect(again.phones.map(\.name) == ["Second"] && again.mac == m.mac)
        // A damaged list is left alone, and lets nobody in.
        try Data("{".utf8).write(to: file)
        let broken = RemoteHost(folder: p.folder, port: 0, advertises: false)
        broken.start(d)
        guard case .failed = broken.status else { Issue.record("started with a damaged list"); return }
        #expect(try Data(contentsOf: file) == Data("{".utf8))
    }

    @Test func thePhoneGetsNoSecretsOfTheChat() throws {
        var c = Conversation(systemPrompt: "SECRET", effort: .low), u = Message(role: .user, text: "q", attachments: [Attachment(name: "a.txt", text: "SECRET")])
        u.note = "SECRET"
        var a = Message(role: .assistant, text: ""); a.reasoning = "SECRET"; a.toolCalls = [ToolCall(id: "1", name: "n", arguments: "SECRET")]
        var t = Message(role: .tool, text: "out"); t.record = CommandRecord(callID: "1", command: "ls", outcome: .finished, exitCode: 0)
        c.messages = [u, a, t]
        let r = c.remoteMessages().all
        #expect(!String(decoding: try JSONEncoder().encode(r), as: UTF8.self).contains("SECRET"))
        #expect(r.map(\.kind) == [.user, .command] && r[0].files == ["a.txt"] && r[1].command == "ls" && r[1].outcome == .finished)
        c.messages = (0..<100).map { Message(role: .user, text: "\($0)") }
        #expect(c.remoteMessages().hasEarlier && c.remoteMessages().all.count == Conversation.remoteMessages && c.remoteMessages().all.last?.text == "99")
    }

    @Test func readsAddressesWrittenByHand() {
        func e(_ s: String) -> String? { PairedMac.endpoint(s, 1).map { "\($0)" } }
        #expect(e("10.0.0.2") == "10.0.0.2:1" && e(" mac.example:22 ") == "mac.example:22" && e("[fd00::1]:22") == "fd00::1.22" && e("fd00::1") == "fd00::1.1")
        for bad in ["", " ", "a b", "a:99999", "a:"] { #expect(e(bad) == nil, "\(bad)") }
    }

    @Test func theCodeSurvivesTheScreen() {
        let c = PairingCode(mac: UUID(), name: "Mac di Niko 🎨", hosts: ["192.0.2.1"], port: 5)
        #expect(PairingCode(text: c.text)?.secret == c.secret && PairingCode(text: c.text)?.name == c.name)
        for bad in ["", "https://example.org", "dwarfshell1:", "dwarfshell1:e30="] { #expect(PairingCode(text: bad) == nil) }
    }
}
