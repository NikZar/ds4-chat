import Foundation
import Testing
@testable import DwarfshellCore

private func temporary() throws -> URL {
    let d = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

private func executable(_ text: String, _ url: URL) throws {
    try text.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
}

private final class FakeSession: SessionProcess, @unchecked Sendable {
    private let lock = NSLock()
    private var code: Int?
    let confirms: Bool
    init(confirms: Bool = true) { self.confirms = confirms }
    func end(_ c: Int) { lock.withLock { code = c } }
    var ended: Bool { lock.withLock { code != nil } }
    var exitCode: Int? { lock.withLock { code } }
    func stop() async -> Bool { if confirms, !ended { end(137) }; return confirms }
}

private final class SessionRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var made: [(job: CommandJob, process: FakeSession, write: @Sendable (Data) -> Void)] = []
    private var copies = 0
    var confirms = true
    var all: [(job: CommandJob, process: FakeSession, write: @Sendable (Data) -> Void)] { lock.withLock { made } }
    var copied: Int { lock.withLock { copies } }
    func check(_: String) async throws {}
    func run(_: CommandJob, question _: SiteQuestion?) async -> CommandResult { CommandResult(outcome: .finished, exitCode: 0, output: "ok") }
    func snapshot(_: String) async throws -> String { lock.withLock { copies += 1 }; return "copy" }
    func restore(_: String, in _: String) async throws -> String { "before" }
    func changes(since _: String, in _: String) async throws -> FileChanges { FileChanges(listed: [], others: 0) }
    func startSession(_ job: CommandJob, onOutput: @escaping @Sendable (Data) -> Void) async throws -> any SessionProcess {
        let p = FakeSession(confirms: confirms)
        lock.withLock { made.append((job, p, onOutput)) }
        onOutput(Data("ready\n".utf8))
        if job.command == "fails" { p.end(3) }
        return p
    }
}

@Suite struct SessionCallTests {
    @Test func theLinesWithTheWordsAreFound() {
        let text = "ready on 4871\nGET /index.html 200\nErrore: caffè finito\nget /style.css 200\n"
        #expect(Sessions.lines(of: text, with: "get").lines == ["GET /index.html 200", "get /style.css 200"])
        // Capitals and accents do not count, and spaces around the words neither.
        #expect(Sessions.lines(of: text, with: " CAFFE ").lines == ["Errore: caffè finito"])
        #expect(Sessions.lines(of: text, with: "  ").found == 0 && Sessions.lines(of: text, with: "nothing").lines.isEmpty)
        // Too many to show: the latest ones, and how many there are in all.
        let many = Sessions.lines(of: (1...50).map { "line \($0)" }.joined(separator: "\n"), with: "line", most: 3)
        #expect(many.lines == ["line 48", "line 49", "line 50"] && many.found == 50)
    }

    private func call(_ a: String, _ n: String = "session") -> SessionUse? { ToolCall(id: "1", name: n, arguments: a).session }

    @Test func readsOnlyWholeCalls() {
        #expect(call(#"{"action":"start","name":" web ","command":"npm run dev"}"#) == SessionUse(action: .start, name: "web", command: "npm run dev"))
        #expect(call(#"{"action":"read","name":"web","command":""}"#) == SessionUse(action: .read, name: "web"))
        for bad in [#"{"action":"start","name":"web"}"#, #"{"action":"start","name":"web","command":" "}"#, #"{"action":"kill","name":"web"}"#, #"{"action":"stop"}"#,
                    #"{"action":"stop","name":""}"#, #"{"action":"stop","name":"a\nb"}"#, #"{"action":"stop","name":"a\u202eb"}"#, "x"] { #expect(call(bad) == nil, "\(bad)") }
        #expect(call(#"{"action":"stop","name":"web"}"#, "run_in_workshop") == nil)
        let c = ToolCall(id: "1", name: "session", arguments: #"{"action":"start","name":"web","command":"npm run dev"}"#)
        #expect(c.command == nil && c.shown == "session start web: npm run dev")
    }

    @Test func olderChatsKeepTheirOnlyTool() throws {
        #expect(ToolCall.schemas(light: false, sessions: false).count == 1 && ToolCall.schemas(light: true, sessions: true).count == 2)
        let old = try JSONEncoder().encode(Conversation(systemPrompt: "x", effort: .low))
        #expect(try JSONDecoder().decode(Conversation.self, from: old).hasSessions == nil)
    }

    @Test func outputIsPlainAndBounded() {
        let l = SessionLog()
        l.append(Data("\u{1B}[32mgreen\u{1B}[0m\r\n\u{1B}]0;title\u{07}\u{1B}[2Kend".utf8))
        #expect(l.readNew(limit: 1000) == "green\nend" && !l.isNew && l.readNew(limit: 1000).isEmpty)
        for _ in 0..<50 { l.append(Data(String(repeating: "x", count: 20_000).utf8)) }
        l.append(Data("LAST".utf8))
        #expect(l.latest(.max).utf8.count <= SessionLog.kept * 2 + 4)
        let new = l.readNew(limit: 500)
        #expect(new.hasPrefix("[... 999504 earlier bytes omitted ...]") && new.hasSuffix("LAST"), "\(new.prefix(60))")
    }
}

@MainActor @Suite struct SessionListTests {
    private func job(_ c: String = "serve", _ p: String = "a") -> CommandJob { CommandJob(c, in: p, limit: 1000) }

    @Test(.timeLimit(.minutes(1))) func startsReadsAndStops() async throws {
        let r = SessionRunner(), s = Sessions(r)
        let begun = try await s.start("web", job())
        #expect(begun.text.contains("is on") && begun.text.hasSuffix("ready\n") && begun.exit == nil)
        #expect(throws: Sessions.Refusal.self) { try s.check("web", "a") }
        r.all[0].write(Data("GET /\n".utf8))
        #expect(try await s.read("web", in: "a", limit: 1000).text.hasSuffix("new output:\nGET /\n"))
        await #expect(throws: Sessions.Refusal.self) { try await s.read("web", in: "b", limit: 1000) }
        #expect(try await s.stop("web", in: "a", limit: 1000).confirmed && s.on("a").isEmpty && s.of("a").first?.end == .byAgent)
        // The name is free again, and the ended one gives it its place.
        _ = try await s.start("web", job())
        #expect(s.of("a").count == 1 && s.on("a").count == 1)
    }

    @Test(.timeLimit(.minutes(1))) func saysWhatFailedAtOnce() async throws {
        let s = Sessions(SessionRunner()), r = try await s.start("web", job("fails"))
        #expect(r.exit == 3 && r.text.contains("has ended by itself, with exit code 3") && s.on("a").isEmpty)
    }

    @Test(.timeLimit(.minutes(1))) func hasLimits() async throws {
        let s = Sessions(SessionRunner())
        for n in 1...3 { _ = try await s.start("\(n)", job()) }
        #expect(throws: Sessions.Refusal.self) { try s.check("4", "a") }
        #expect(throws: Never.self) { try s.check("4", "b") }
        #expect(await s.stopAll(in: { $0 == "a" }) && s.on("a").isEmpty)
    }

    @Test(.timeLimit(.minutes(1))) func idleOnesEnd() async throws {
        let r = SessionRunner(), s = Sessions(r)
        _ = try await s.start("web", job())
        s.now = { Date().addingTimeInterval(Sessions.patience - 60) }
        #expect(await s.round() && s.on("a").count == 1)
        s.now = { Date().addingTimeInterval(Sessions.patience + 60) }
        _ = await s.round()
        #expect(s.of("a").first?.end == .idle && r.all[0].process.ended)
    }

    @Test(.timeLimit(.minutes(1))) func oneThatDoesNotStopStaysListed() async throws {
        let r = SessionRunner(), s = Sessions(r)
        r.confirms = false
        _ = try await s.start("web", job())
        #expect(await !s.stopAll() && s.on("a").count == 1)
    }

    @Test(.timeLimit(.minutes(1))) func theModelIsToldOnlyWhatIsNew() async throws {
        let s = Sessions(SessionRunner())
        #expect(s.news("a", for: [Message]()) == nil)
        _ = try await s.start("web", job())
        let on = try #require(s.news("a", for: [Message]()))
        #expect(on.contains("\"web\" (serve)"))
        var m = Message(role: .user, text: "x"); m.note = "other\n\n" + on
        #expect(s.news("a", for: [m]) == nil)
        await s.stop(s.on("a")[0].id)
        #expect(s.news("a", for: [m])?.contains("none is on") == true)
    }
}

@Suite struct LightSessionTests {
    private func mode(_ p: LightPlace) -> LightMode {
        let m = LightMode(support: p.root.appending(path: "support"), caches: p.root.appending(path: "caches"))
        m.set(p.folder, for: "test")
        return m
    }
    private func connects(_ host: String, _ port: UInt16) async -> Bool { await Subprocess("/usr/bin/nc", ["-z", "-G", "1", "-w", "1", host, "\(port)"]).finish(within: .seconds(4)).status == 0 }
    private func until(_ f: () async -> Bool) async -> Bool {
        for _ in 0..<200 { if await f() { return true }; try? await Task.sleep(for: .milliseconds(50)) }
        return false
    }

    @Test(.timeLimit(.minutes(1))) func aServerStaysOnAndOnlyForThisMac() async throws {
        let p = try LightPlace(), m = mode(p), log = SessionLog()
        try Data("HELLO".utf8).write(to: URL(filePath: p.folder + "/page"))
        let s = try await m.startSession(CommandJob(#"python3 -u -m http.server --bind 127.0.0.1 "$PORT""#, in: "test", limit: 1000)) { log.append($0) }
        let port = try #require(s.port)
        #expect(await until { await connects("127.0.0.1", port) }, "\(log.latest(2000))")
        for a in PortGuard.addresses() where !a.contains("%") { #expect(await !connects(a, port), "\(a)") }
        // A copy only makes it wait.
        _ = try await m.snapshot("test")
        #expect(!s.ended)
        let r = await m.run(CommandJob("curl -sS -m 5 http://127.0.0.1:\(port)/page", in: "test", limit: 1000), question: nil)
        #expect(r.output == "HELLO", "\(r)")
        // Not the business of another project.
        try FileManager.default.createDirectory(atPath: p.outside + "/two", withIntermediateDirectories: true)
        m.set(p.outside + "/two", for: "two")
        #expect(await m.run(CommandJob("curl -sS -m 5 http://127.0.0.1:\(port)/page", in: "two", limit: 1000), question: nil).exitCode != 0)
        #expect(await s.stop() && s.ended)
        #expect(await !connects("127.0.0.1", port))
        #expect(await m.run(CommandJob("nc -z -G 1 -w 1 127.0.0.1 \(port)", in: "test", limit: 1000), question: nil).exitCode != 0)
    }

    @Test(.timeLimit(.minutes(1))) func cannotOpenToTheNetwork() async throws {
        let p = try LightPlace(), m = mode(p), log = SessionLog()
        let lan = PortGuard.addresses().filter { !$0.contains(":") }.sorted()
        let code = """
            import os, socket
            P = int(os.environ["PORT"])
            for a in ["0.0.0.0", "::"] + \(lan):
                for o in ([], [socket.SO_REUSEADDR], [socket.SO_REUSEPORT], [socket.SO_REUSEADDR, socket.SO_REUSEPORT]):
                    s = socket.socket(socket.AF_INET6 if ":" in a else socket.AF_INET)
                    for x in o: s.setsockopt(socket.SOL_SOCKET, x, 1)
                    try: s.bind((a, P)); s.listen(); print("OPEN", a)
                    except OSError: pass
            s = socket.socket()
            try: s.bind(("127.0.0.1", 0)); print("OPEN another")
            except OSError: print("END")
            """
        try Data(code.utf8).write(to: URL(filePath: p.folder + "/try.py"))
        let s = try await m.startSession(CommandJob("python3 -u try.py", in: "test", limit: 1000)) { log.append($0) }
        #expect(await until { s.ended })
        #expect(log.latest(5000) == "END\n" && s.exitCode == 0, "\(log.latest(5000))")
        _ = await s.stop()
    }

    @Test(.timeLimit(.minutes(1))) func endsWithAllItStarted() async throws {
        let p = try LightPlace(), m = mode(p)
        let detached = "perl -e 'use POSIX; fork and exit; POSIX::setsid(); open(F, \">pid\"); print F $$; close F; sleep 300'; sleep 300"
        let s = try await m.startSession(CommandJob(detached, in: "test", limit: 1000)) { _ in }
        func pid() -> pid_t? { (try? String(contentsOfFile: p.folder + "/pid", encoding: .utf8)).flatMap { pid_t($0) } }
        #expect(await until { pid() != nil })
        #expect(await s.stop() && s.ended && kill(pid()!, 0) != 0)
    }

    /// As when the app crashes: nobody is there to end it.
    @Test(.timeLimit(.minutes(1))) func endsWhenItsInputCloses() async throws {
        let p = try LightPlace(), f = p.fence(run: "s")
        let s = f.startSession("sleep 300 & sleep 300") { _ in }
        #expect(await until { Fence.processes(p.mark).count >= 3 } && !s.ended)
        s.closeInput()
        #expect(await until { s.ended && Fence.processes(p.mark).isEmpty })
    }

    /// Nobody is asked: a session outlives the request.
    @Test(.timeLimit(.minutes(1))) func reachesOnlyTheSitesAlreadyAllowed() async throws {
        let p = try LightPlace(), t = try TrialSites(), log = SessionLog()
        let m = LightMode(support: p.root.appending(path: "support"), caches: p.root.appending(path: "caches"), timeout: .seconds(20)) { sites in
            LightFilter(sites, ports: (t.tls, t.plain)) { _ in [Address(family: AF_INET, bytes: [127, 0, 0, 1])] }
        }
        m.set(p.folder, for: "test")
        _ = try await m.add("allowed.com", trust: false, in: "test")
        let c = "curl -ksS -m 5 https://allowed.com:\(t.tls)/a; echo; curl -ksS -m 5 https://other.com:\(t.tls)/b; echo \"end $?\""
        let s = try await m.startSession(CommandJob(c, in: "test", limit: 1000)) { log.append($0) }
        #expect(await until { s.ended })
        #expect(log.latest(5000).hasPrefix("GET /a allowed.com False") && !log.latest(5000).contains("GET /b") && !log.latest(5000).contains("end 0"), "\(log.latest(5000))")
        _ = await s.stop()
    }

    /// Vite and others watch the files by themselves only when they cannot load this module, which in a fence tells nothing.
    @Test(.timeLimit(.minutes(1))) func watchersKnowThatMacOSTellsNothing() async throws {
        let p = try LightPlace(), m = mode(p), log = SessionLog(), c = "cat m/fsevents.node; cat m/other.node; echo $CHOKIDAR_USEPOLLING"
        try FileManager.default.createDirectory(atPath: p.folder + "/m", withIntermediateDirectories: true)
        for n in ["fsevents", "other"] { try Data(n.utf8).write(to: URL(filePath: p.folder + "/m/\(n).node")) }
        let s = try await m.startSession(CommandJob(c, in: "test", limit: 1000)) { log.append($0) }
        // The last line can come a moment after the end.
        #expect(await until { s.ended && log.latest(1000).hasSuffix("other1\n") })
        #expect(log.latest(1000).contains("not permitted") && log.latest(1000).hasSuffix("other1\n"), "\(log.latest(1000))")
        _ = await s.stop()
        #expect(await m.run(CommandJob(c, in: "test", limit: 1000), question: nil).output == "fseventsother\n")
    }

    @Test func aTakenPortIsNotGiven() throws {
        let ear = try #require(Loopback.listen())
        defer { close(ear.fd) }
        #expect(PortGuard.take(preferring: ear.port)?.port != ear.port)
        let a = try #require(PortGuard.take())
        #expect(PortGuard.take(preferring: a.port)?.port != a.port)
    }
}

/// From the model's call to the next message, against a stand-in server.
@MainActor @Suite struct SessionTurnTests {
    static let fake = #"""
        #!/usr/bin/python3
        import http.server, json, sys
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_GET(self):
                self.send_response(200); self.end_headers(); self.wfile.write(b'{"data":[{"context_length":32768}]}')
            def do_POST(self):
                b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                m = b["messages"]; last = m[-1]
                self.send_response(200); self.end_headers()
                def out(o): self.wfile.write(b"data: " + json.dumps(o).encode() + b"\n\n")
                def d(**k): out({"choices": [{"delta": k, "finish_reason": None}]})
                fin = "stop"; d(reasoning_content="thinking")
                if last["role"] == "user" and last["content"].startswith("{"):
                    fin = "tool_calls"
                    d(tool_calls=[{"index": 0, "id": "c%d" % len(m), "function": {"name": "session", "arguments": last["content"].split("\n\n")[0]}}])
                else: d(content="tools %d, read: %s" % (len(b["tools"]), last["content"]))
                out({"choices": [{"delta": {}, "finish_reason": fin}]})
                out({"choices": [], "usage": {"prompt_tokens": 50, "completion_tokens": 5}})
                self.wfile.write(b"data: [DONE]\n\n")
        port = int(sys.argv[sys.argv.index("--port") + 1])
        s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H); s.daemon_threads = True
        print("x: listening on http://127.0.0.1", file=sys.stderr, flush=True)
        s.serve_forever()
        """#

    private func until(_ f: () -> Bool) async throws {
        for _ in 0..<900 where !f() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(f())
    }

    @Test(.timeLimit(.minutes(1))) func staysOnBetweenRequests() async throws {
        let dir = try temporary(), r = SessionRunner()
        try executable(Self.fake, dir.appending(path: "ds4-server"))
        let store = try ConversationStore(folder: dir.appending(path: "c")), e = ChatEngine(store: store, runner: r)
        e.scripted.keys = { _ in [KeyGrant(key: ProjectKey(name: "TOKEN", host: "a.com"), value: "secret")] }
        func idle() -> Bool { e.queue.isEmpty && e.activity == .idle }
        let id = e.newConversation(effort: .low)
        e.setProject("test", for: id)
        e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))
        e.send(#"{"action":"start","name":"web","command":"serve"}"#, to: id)
        try await until { e.activity == .confirming }
        #expect(e.proposal?.command == "serve" && e.proposal?.session?.name == "web" && r.all.isEmpty && r.copied == 1)
        e.approve(e.proposal!.id)
        try await until { idle() }
        #expect(e.sessions.on("test").count == 1 && r.all[0].job.keys.isEmpty)
        let first = e.conversation(id)!.messages
        #expect(first[2].record?.session?.action == .start && first[2].record?.failed == false && first.last?.text.hasPrefix("tools 5") == true)
        // Reading asks nothing and makes no copy.
        e.send(#"{"action":"read","name":"web"}"#, to: id)
        try await until { idle() }
        #expect(r.copied == 1 && !r.all[0].process.ended && e.conversation(id)!.messages.last!.text.contains("is on"))
        #expect(e.conversation(id)!.messages[4].note?.contains("\"web\" (serve)") == true)
        // The user stops it, and the model hears it once.
        await e.sessions.stop(e.sessions.on("test")[0].id)
        e.send("hello", to: id); try await until { idle() }
        #expect(e.conversation(id)!.messages.last!.text.contains("none is on"))
        e.send("hello", to: id); try await until { idle() }
        #expect(!e.conversation(id)!.messages.last!.text.contains("none is on"))
        #expect(try store.load().conversations.first?.hasSessions == true)
        // Going back and quitting end what is on.
        for end in 0..<2 {
            _ = try await e.sessions.start("web", CommandJob("serve", in: "test", limit: 1000))
            if end == 0 { e.restore("copy", project: "test", from: id); try await until { idle() } } else { await e.shutdown() }
            #expect(e.sessions.on("test").isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1))) func asksForTheBrowserWhenItIsNeeded() async throws {
        let dir = try temporary(), r = SessionRunner()
        try executable(Self.fake, dir.appending(path: "ds4-server"))
        let e = ChatEngine(store: try ConversationStore(folder: dir.appending(path: "c")), runner: r)
        var isThere = false, added = 0, fails = false, waits = false
        // Even in a project whose commands run by themselves.
        e.scripted.confirmsEverything = { _ in false }
        e.scripted.lacksBrowser = { _ in !isThere }
        e.scripted.addBrowser = { _ in
            added += 1
            if waits { try await Task.sleep(for: .seconds(50)) }
            if fails { throw Problem("no network") }
            isThere = true
        }
        func idle() -> Bool { e.queue.isEmpty && e.activity == .idle }
        let id = e.newConversation(effort: .low), ask = #"{"action":"start","name":"browser","command":"browser serve"}"#
        e.setProject("test", for: id)
        e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))
        // Not now: the reply comes all the same, with the button under it. A phone is not asked.
        e.send(ask, to: id)
        try await until { e.activity == .confirming }
        #expect(e.proposal?.addsBrowser == true && e.question != nil && e.remoteQuestion == nil && added == 0)
        e.refuse(e.proposal!.id); try await until { idle() }
        #expect(e.conversation(id)!.lacksBrowser && e.conversation(id)!.messages.last!.text.hasPrefix("tools") && added == 0 && r.all.isEmpty)
        // It fails: the same.
        fails = true
        e.send(ask, to: id); try await until { e.activity == .confirming }
        e.approve(e.proposal!.id); try await until { idle() }
        #expect(e.conversation(id)!.lacksBrowser && e.conversation(id)!.messages.last!.text.contains("no network") && r.all.isEmpty)
        // Stopped while it arrives.
        fails = false; waits = true
        e.send(ask, to: id); try await until { e.activity == .confirming }
        e.approve(e.proposal!.id); try await until { added == 2 }
        e.stop(); try await until { idle() }
        #expect(r.all.isEmpty)
        // Yes: one answer is enough, also where every command asks.
        waits = false; e.scripted.confirmsEverything = { _ in true }
        e.send(ask, to: id); try await until { e.activity == .confirming }
        e.approve(e.proposal!.id); try await until { idle() }
        #expect(added == 3 && e.sessions.on("test").first?.isBrowser == true && !e.conversation(id)!.lacksBrowser)
        // With the words the model read each time: kept from before the engine was split.
        try Pinned.check(Pinned.results(e.conversation(id)), "engine/browser.txt")
        await e.shutdown()
    }
}
