import Foundation
import Testing
@testable import DS4ChatCore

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
                try:
                    if "stuck repeating" not in b["messages"][-1]["content"]:
                        while True: d(reasoning_content="Aspetta, ricomincio da capo. ")
                    d(reasoning_content="breve"); d(content="fatto")
                    out({"choices": [{"delta": {}, "finish_reason": "stop"}]})
                    out({"choices": [], "usage": {"prompt_tokens": 50, "completion_tokens": 5}})
                    self.wfile.write(b"data: [DONE]\n\n")
                except OSError: pass
        port = int(sys.argv[sys.argv.index("--port") + 1])
        s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H); s.daemon_threads = True
        print("x: listening on http://127.0.0.1", file=sys.stderr, flush=True)
        s.serve_forever()
        """#

    @Test(.timeLimit(.minutes(1))) func retriesWithNote() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bin = dir.appending(path: "ds4-server")
        try Self.fake.write(to: bin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)

        let e = ChatEngine(store: try ConversationStore(folder: dir.appending(path: "c")))
        let id = e.newConversation(effort: .low)
        e.send("domanda", to: id)
        e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))
        for _ in 0..<400 where !(e.queue.isEmpty && e.activity == .idle) { try await Task.sleep(for: .milliseconds(50)) }
        let m = e.conversation(id)!.messages
        #expect(m.count == 2 && m[1].text == "fatto" && m[1].reasoning == "breve" && m[1].error == nil)
        #expect(m[0].text == "domanda" && m[0].note == LoopDetector.note)
        await e.shutdown()
        #expect(e.server.state == .stopped)
    }
}
