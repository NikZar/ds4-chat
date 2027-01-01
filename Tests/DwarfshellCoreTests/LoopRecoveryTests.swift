import Foundation
import Testing
@testable import DwarfshellCore

/// Runs the whole path against a stand-in server that loops on the first request.
@MainActor @Suite struct LoopRecoveryTests {
    static let fake = #"""
        #!/usr/bin/python3
        import http.server, json, sys
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_GET(self):
                self.send_response(200); self.end_headers()
                self.wfile.write(b'{"data":[{"context_length":32768}]}')
            def do_POST(self):
                b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                self.send_response(200); self.end_headers()
                def out(o): self.wfile.write(b"data: " + json.dumps(o).encode() + b"\n\n"); self.wfile.flush()
                def d(**k): out({"choices": [{"delta": k, "finish_reason": None}]})
                last = b["messages"][-1]["content"]
                def end(n):
                    out({"choices": [{"delta": {}, "finish_reason": "stop"}]})
                    out({"choices": [], "usage": {"prompt_tokens": 50, "completion_tokens": n}})
                    self.wfile.write(b"data: [DONE]\n\n")
                try:
                    if "mute" in last or ("blank" in last and "came out empty" not in last):
                        d(reasoning_content="Now run the tests."); d(content="\n"); return end(30)
                    if "blank" in last or "go on" in last:
                        d(content="; ".join(m["content"].split("\n")[0] for m in b["messages"][1:])); return end(5)
                    if "stuck repeating" not in b["messages"][-1]["content"]:
                        while True: d(reasoning_content="Wait, let me start over. ")
                    d(reasoning_content="short"); d(content="done")
                    out({"choices": [{"delta": {}, "finish_reason": "stop"}]})
                    out({"choices": [], "usage": {"prompt_tokens": 50, "completion_tokens": 5}})
                    self.wfile.write(b"data: [DONE]\n\n")
                except OSError: pass
        port = int(sys.argv[sys.argv.index("--port") + 1])
        s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H); s.daemon_threads = True
        print("x: listening on http://127.0.0.1", file=sys.stderr, flush=True)
        s.serve_forever()
        """#

    /// An engine with the stand-in server, and the chat where `text` was sent.
    private func start(_ text: String) throws -> (ChatEngine, UUID, URL) {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let bin = dir.appending(path: "ds4-server")
        try Self.fake.write(to: bin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)

        let e = ChatEngine(store: try ConversationStore(folder: dir.appending(path: "c")))
        let id = e.newConversation(effort: .low)
        e.send(text, to: id)
        e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))
        return (e, id, dir)
    }

    private func settle(_ e: ChatEngine) async throws {
        for _ in 0..<400 where !(e.queue.isEmpty && e.activity == .idle) { try await Task.sleep(for: .milliseconds(50)) }
    }

    /// The model thinks, and what it wrote after that never arrives: it is asked once more.
    @Test(.timeLimit(.minutes(1))) func asksAgainForAnEmptyReply() async throws {
        let (e, id, dir) = try start("blank")
        defer { try? FileManager.default.removeItem(at: dir) }
        try await settle(e)
        let m = e.conversation(id)!.messages
        #expect(m.count == 2 && m[1].text == "blank" && m[1].reasoning.isEmpty && m[1].error == nil)
        #expect(m[0].note == ReplyReader.emptyNote)
        await e.shutdown()
    }

    /// Empty twice: the user is told, and the request is still there for the next message.
    @Test(.timeLimit(.minutes(1))) func twoEmptyRepliesAreNotTheEndOfTheWork() async throws {
        let (e, id, dir) = try start("mute")
        defer { try? FileManager.default.removeItem(at: dir) }
        try await settle(e)
        var m = e.conversation(id)!.messages
        #expect(m.count == 2 && m[1].text.isEmpty && m[1].error != nil && !m[1].interrupted)
        #expect(m[0].note == ReplyReader.emptyNote)
        e.send("go on", to: id)
        try await settle(e)
        m = e.conversation(id)!.messages
        #expect(m.count == 4 && m[3].text == "mute; go on" && m[3].error == nil)
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func retriesWithNote() async throws {
        let (e, id, dir) = try start("question")
        defer { try? FileManager.default.removeItem(at: dir) }
        try await settle(e)
        let m = e.conversation(id)!.messages
        #expect(m.count == 2 && m[1].text == "done" && m[1].reasoning == "short" && m[1].error == nil)
        #expect(m[0].text == "question" && m[0].note == LoopDetector.note)
        await e.shutdown()
        #expect(e.server.state == .stopped)
    }
}
