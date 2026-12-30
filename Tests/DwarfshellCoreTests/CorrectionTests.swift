import Foundation
import Testing
@testable import DwarfshellCore

private func temporary() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func executable(_ text: String, _ url: URL) throws {
    try text.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
}

/// Runs what it is given at once, except "hold", which waits for the test.
private final class HoldingRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var commands: [String] = [], copies = 0, free = false
    var ran: [String] { lock.withLock { commands } }
    var copied: Int { lock.withLock { copies } }
    func release() { lock.withLock { free = true } }
    func check(_: String) async throws {}
    func run(_ job: CommandJob, question _: SiteQuestion?) async -> CommandResult {
        lock.withLock { commands.append(job.command) }
        if job.command == "hold" {
            while !lock.withLock({ free }) {
                if Task.isCancelled { return CommandResult(outcome: .stopped, output: "") }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        return CommandResult(outcome: .finished, exitCode: 0, output: "ok")
    }
    func snapshot(_: String) async throws -> String { lock.withLock { copies += 1 }; return "copy" }
    func restore(_: String, in _: String) async throws -> String { "before" }
    func changes(since _: String, in _: String) async throws -> FileChanges { FileChanges(listed: [], others: 0) }
    func startSession(_: CommandJob, onOutput _: @escaping @Sendable (Data) -> Void) async throws -> any SessionProcess { throw ChatError("no sessions here") }
}

/// What the user writes while the agent works, against a stand-in server.
/// "run a b" makes the model ask for the commands a and b; "wait" makes it slow to answer.
@MainActor @Suite struct CorrectionTests {
    static let fake = #"""
        #!/usr/bin/python3
        import http.server, json, sys, time
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_GET(self):
                self.send_response(200); self.end_headers(); self.wfile.write(b'{"data":[{"context_length":32768}]}')
            def do_POST(self):
                b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                m = b["messages"]; last = m[-1]; said = last["content"].split("\n\n")[0]
                self.send_response(200); self.end_headers()
                def out(o): self.wfile.write(b"data: " + json.dumps(o).encode() + b"\n\n"); self.wfile.flush()
                def d(**k): out({"choices": [{"delta": k, "finish_reason": None}]})
                fin = "stop"; d(reasoning_content="thinking")
                try:
                    if last["role"] == "user" and said.startswith("run "):
                        fin = "tool_calls"
                        for i, w in enumerate(said.split()[1:]):
                            d(tool_calls=[{"index": i, "id": "c%d-%d" % (len(m), i), "function": {"name": "run_in_workshop", "arguments": json.dumps({"command": w})}}])
                    else:
                        if said == "wait": time.sleep(0.6)
                        d(content="read: %s / %s" % (last["content"], ",".join(x["role"] for x in m)))
                    out({"choices": [{"delta": {}, "finish_reason": fin}]})
                    out({"choices": [], "usage": {"prompt_tokens": 50, "completion_tokens": 5}})
                    self.wfile.write(b"data: [DONE]\n\n")
                except OSError: pass
        port = int(sys.argv[sys.argv.index("--port") + 1])
        s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H); s.daemon_threads = True
        print("x: listening on http://127.0.0.1", file=sys.stderr, flush=True)
        s.serve_forever()
        """#

    private func until(_ f: () -> Bool) async throws {
        for _ in 0..<900 where !f() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(f())
    }

    private func start(asks: Bool) throws -> (ChatEngine, HoldingRunner, UUID, URL) {
        let dir = try temporary(), r = HoldingRunner()
        try executable(Self.fake, dir.appending(path: "ds4-server"))
        let e = ChatEngine(store: try ConversationStore(folder: dir.appending(path: "c")), runner: r)
        e.scripted.confirmsEverything = { _ in asks }
        let id = e.newConversation(effort: .low)
        e.setProject("test", for: id)
        e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))
        return (e, r, id, dir)
    }

    private func idle(_ e: ChatEngine) -> Bool { e.queue.isEmpty && e.activity == .idle }

    @Test(.timeLimit(.minutes(1))) func entersAfterTheRunningCommand() async throws {
        let (e, r, id, dir) = try start(asks: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        e.send("run hold b c", to: id)
        try await until { r.ran == ["hold"] }
        e.send("use blue", to: id)
        #expect(e.queue.count == 1 && e.entersAtNextStep(e.queue[0]))
        r.release()
        try await until { idle(e) }
        let m = e.conversation(id)!.messages
        // The running command ended, the others did not start, and each has its result.
        #expect(r.ran == ["hold"] && m.count == 7)
        #expect(m[2].record?.outcome == .finished && m[2].record?.skippedForCorrection == nil)
        for i in [3, 4] { #expect(m[i].record?.outcome == .notRun && m[i].record?.skippedForCorrection == true && m[i].text == ResultText.skippedForCorrection) }
        #expect(m[5].role == .user && m[5].correction == true && m[5].text == "use blue" && m[5].note == ChatEngine.correctionNote)
        // Only added at the end: nothing the model had read has changed.
        #expect(m[6].text.hasPrefix("read: use blue") && m[6].text.hasSuffix("system,user,assistant,tool,tool,tool,user"))
        // The copy and the request stay with the first message.
        #expect(r.copied == 1 && m[0].snapshot == "copy" && m[5].snapshot == nil && m[0].isRequest && !m[5].isRequest)
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func aMessageForLaterWaitsForTheEnd() async throws {
        let (e, r, id, dir) = try start(asks: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        e.send("run hold b", to: id)
        try await until { r.ran == ["hold"] }
        e.send("next thing", to: id, later: true)
        #expect(!e.entersAtNextStep(e.queue[0]))
        r.release()
        try await until { idle(e) }
        let m = e.conversation(id)!.messages
        #expect(r.ran == ["hold", "b"] && m.count == 7)
        #expect(m[4].text.hasPrefix("read: ") && m[5].text == "next thing" && m[5].correction == nil && m[5].isRequest && m[6].text.hasPrefix("read: next thing"))
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func isNeverAYesNorANo() async throws {
        let (e, r, id, dir) = try start(asks: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        e.send("run a b", to: id)
        try await until { e.activity == .confirming }
        let p = try #require(e.proposal)
        e.send("use blue", to: id)
        try await Task.sleep(for: .milliseconds(300))
        // Writing decided nothing: the same question is still there.
        #expect(e.activity == .confirming && e.proposal?.id == p.id && r.ran.isEmpty && e.queue.count == 1)
        e.approve(p.id)
        try await until { idle(e) }
        let m = e.conversation(id)!.messages
        #expect(r.ran == ["a"] && m[2].record?.outcome == .finished && m[3].record?.skippedForCorrection == true && m[4].correction == true)
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func aNoCanCarryACorrection() async throws {
        let (e, r, id, dir) = try start(asks: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        e.send("run a b", to: id)
        try await until { e.activity == .confirming }
        let p = try #require(e.proposal)
        // An old question takes nothing.
        e.refuse(UUID(), correcting: "wrong")
        #expect(e.queue.isEmpty && e.activity == .confirming)
        e.refuse(p.id, correcting: "no, use blue")
        try await until { idle(e) }
        let m = e.conversation(id)!.messages
        #expect(r.ran.isEmpty && m[2].record?.outcome == .refused && m[3].record?.outcome == .notRun && m[3].record?.skippedForCorrection == nil)
        #expect(m[4].correction == true && m[4].text == "no, use blue" && m[5].text.hasPrefix("read: no, use blue"))
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func doesNotResetTheLimits() async throws {
        let (e, r, id, dir) = try start(asks: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        e.commandsPerRequest = 2
        e.send("run hold", to: id)
        try await until { r.ran == ["hold"] }
        e.send("run x y", to: id)
        r.release()
        // The third command of the same request: the app asks, as without a correction.
        try await until { e.activity == .confirming }
        #expect(r.ran == ["hold", "x"] && e.proposal?.command == "y" && e.proposal?.warning != nil && r.copied == 1)
        e.approve(e.proposal!.id)
        try await until { idle(e) }
        #expect(r.ran == ["hold", "x", "y"] && r.copied == 1)
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func entersAfterAReplyThatWasBeingWritten() async throws {
        let (e, _, id, dir) = try start(asks: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        e.send("wait", to: id)
        // The reply is on its way: the stand-in takes its time before the text.
        try await until { e.steering == id }
        try await Task.sleep(for: .milliseconds(200))
        e.send("use blue", to: id)
        #expect(e.queue.count == 1 && e.entersAtNextStep(e.queue[0]))
        try await until { idle(e) }
        let m = e.conversation(id)!.messages
        #expect(m.count == 4 && m[1].text.hasPrefix("read: wait") && !m[1].interrupted && m[2].correction == true && m[3].text.hasPrefix("read: use blue"))
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func afterAStopItIsANewRequest() async throws {
        let (e, r, id, dir) = try start(asks: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        e.send("run hold b", to: id)
        try await until { r.ran == ["hold"] }
        e.send("do this instead", to: id)
        e.stop()
        try await until { idle(e) }
        let m = e.conversation(id)!.messages
        #expect(r.ran == ["hold"] && m[2].record?.outcome == .stopped && m[3].record?.outcome == .notRun && m[3].record?.skippedForCorrection == nil)
        #expect(m[4].interrupted && m[5].text == "do this instead" && m[5].correction == nil && m[6].text.hasPrefix("read: do this instead"))
        await e.shutdown()
    }

    @Test func oldChatsStillRead() throws {
        // A message saved before corrections existed has no such field.
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","role":"user","text":"hi","attachments":[],"reasoning":"","interrupted":false,"truncated":false}"#
        let m = try JSONDecoder().decode(Message.self, from: Data(old.utf8))
        #expect(m.correction == nil && m.isRequest)
    }
}
