import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct RecapTextTests {
    @Test func readsTheForm() throws {
        let r = try #require(Recap("""
            RESULT:
            Ora c'è un pulsante.
            Funziona.
            DRAWING:
            ```
            Pagina -> `export.py`: filtri scelti
            - export.py --> File CSV
            una riga qualunque
            A -> A: niente
            ```
            **CHOICES:**
            - Una riga alla volta
            CHECK:
            - none
            1. Le date sono in UTC
            """))
        #expect(r.result == "Ora c'è un pulsante.\nFunziona.")
        #expect(r.links == [.init(from: "Pagina", to: "export.py", label: "filtri scelti"), .init(from: "export.py", to: "File CSV")])
        #expect(r.choices == ["Una riga alla volta"] && r.checks == ["Le date sono in UTC"])
        #expect(r.rows == [["Pagina"], ["export.py"], ["File CSV"]])
    }

    @Test func aFormWithoutTitlesIsStillTheResult() {
        #expect(Recap("Tutto fatto.")?.result == "Tutto fatto.")
        #expect(Recap("## RESULT: Done")?.result == "Done")
        #expect(Recap("RESULT:\n\nCHECK:\n- x") == nil && Recap("") == nil)
    }

    @Test func aDrawingTooLargeIsLeftOut() {
        let many = (0..<9).map { "box \($0) -> box \($0 + 1)" }.joined(separator: "\n")
        #expect(Recap("RESULT: x\nDRAWING:\n" + many)?.links == [])
    }

    @Test func rowsGoDownAlsoWithACircle() {
        #expect(Recap("RESULT: x\nDRAWING:\na -> b\na -> c\nb -> d\nc -> d\nd -> a")?.rows == [["a"], ["b", "c"], ["d"]])
        #expect(Recap("RESULT: x\nDRAWING:\na -> b\nb -> c\na -> c")?.rows == [["a"], ["b"], ["c"]])
    }

    private func chat(_ steps: Int, _ size: Int) -> Conversation {
        var c = Conversation(systemPrompt: "SYSTEM", effort: .low); c.project = "p"
        c.messages = [Message(role: .user, text: "Vuoi il CSV?"), Message(role: .assistant, text: "Posso farlo con export.py."), Message(role: .user, text: "Sì, procedi")]
        c.messages[2].changes = FileChanges(listed: [FileChange(path: "a/export.py", kind: .added, bytes: 1)], others: 0)
        for i in 0..<steps {
            var a = Message(role: .assistant, text: ""); a.reasoning = "think\(i) " + String(repeating: "r", count: size)
            a.toolCalls = [ToolCall(id: "c\(i)", name: ToolCall.name, arguments: #"{"command":"run\#(i)"}"#)]
            var r = Message(role: .tool, text: "exit code: 1\n" + String(repeating: "o", count: size) + "END")
            r.record = CommandRecord(callID: "c\(i)", command: "run\(i)", outcome: .finished, exitCode: 1)
            c.messages += [a, r]
        }
        c.messages += [Message(role: .assistant, text: "Fatto: c'è il pulsante."), Message(role: .user, text: "LATER"), Message(role: .assistant, text: "LATER")]
        return c
    }

    @Test func materialHoldsTheRequestAndNothingElse() throws {
        let c = chat(2, 10), t = try #require(Recapper.material(c, request: c.messages[2].id, budget: 12_000))
        for s in ["Vuoi il CSV?", "export.py.", "Sì, procedi", "think0", "run1", "exit code: 1", "added: a/export.py", "c'è il pulsante"] { #expect(t.contains(s), "\(s)") }
        #expect(!t.contains("LATER") && !t.contains("SYSTEM"))
        #expect(Recapper.material(c, request: c.messages[1].id, budget: 12_000) == nil)
    }

    @Test(arguments: [(3, 9000), (40, 3000), (200, 3000)]) func materialFitsAnySize(_ steps: Int, _ size: Int) throws {
        let c = chat(steps, size)
        for budget in [2000, 4096, 12_000] {
            let t = try #require(Recapper.material(c, request: c.messages[2].id, budget: budget))
            #expect(Tokens.estimate(t) <= budget)
            #expect(t.contains("Sì, procedi") && t.contains("c'è il pulsante"))
        }
    }

    @Test func theAgentNeverReadsIt() throws {
        var c = chat(1, 10)
        let before = c.wireMessages(), used = ContextUse.estimate(c)
        c.messages[2].recap = Recap("RESULT: SECRET")
        #expect(c.wireMessages() == before && ContextUse.estimate(c) == used)
        let back = try JSONDecoder().decode(Conversation.self, from: JSONEncoder().encode(c))
        #expect(back == c && back.messages[2].recap?.result == "SECRET")
    }
}

/// The user's messages and the recaps share one engine: a stand-in server notes what reaches it.
@MainActor @Suite struct RecapTurnTests {
    static let fake = #"""
        #!/usr/bin/python3
        import http.server, json, os, sys, time
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_GET(self):
                self.send_response(200); self.end_headers()
                self.wfile.write(b'{"data":[{"context_length":32768}]}')
            def do_POST(self):
                b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                recap = "RESULT:" in b["messages"][0]["content"]
                def note(s):
                    with open("log", "a") as f: f.write(s + "\n")
                last = b["messages"][-1]["content"]
                note(("recap" if recap else last) + (" tools" if "tools" in b else ""))
                self.send_response(200); self.end_headers()
                def out(o): self.wfile.write(b"data: " + json.dumps(o).encode() + b"\n\n"); self.wfile.flush()
                def d(**k): out({"choices": [{"delta": k, "finish_reason": None}]})
                try:
                    n = 0
                    # Until the test says so, a recap has no end. So has the message "slow".
                    while (recap and not os.path.exists("go")) or (last == "slow" and not os.path.exists("answer")):
                        n += 1; d(reasoning_content="%d " % n); time.sleep(.02)
                    d(reasoning_content="short"); d(content="RESULT: told" if recap and not os.path.exists("bad") else "" if recap else "done")
                    out({"choices": [{"delta": {}, "finish_reason": "stop"}]})
                    out({"choices": [], "usage": {"prompt_tokens": 50, "completion_tokens": 5}})
                    self.wfile.write(b"data: [DONE]\n\n")
                    note("end")
                except OSError: note("closed")
        port = int(sys.argv[sys.argv.index("--port") + 1])
        s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H); s.daemon_threads = True
        print("x: listening on http://127.0.0.1", file=sys.stderr, flush=True)
        s.serve_forever()
        """#

    private func until(_ what: String, _ f: () -> Bool) async throws {
        for _ in 0..<500 where !f() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(f(), "\(what)")
    }

    private func withEngine(_ body: (ChatEngine, URL, UUID, Message.ID) async throws -> Void) async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bin = dir.appending(path: "ds4-server")
        try Self.fake.write(to: bin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        let e = ChatEngine(store: try ConversationStore(folder: dir.appending(path: "c")))
        let id = e.newConversation(effort: .low)
        e.send("first", to: id)
        e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))
        try await until("first reply") { e.isAtRest && e.activity == .idle && e.conversation(id)!.messages.count == 2 }
        do { try await body(e, dir, id, e.conversation(id)!.messages[0].id) } catch { await e.shutdown(); throw error }
        await e.shutdown()
    }
    private func log(_ dir: URL) -> [String] { ((try? String(contentsOf: dir.appending(path: "log"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    private func touch(_ dir: URL, _ name: String) throws { try Data().write(to: dir.appending(path: name)) }

    @Test(.timeLimit(.minutes(1))) func aMessageComesFirstAndTheRecapStartsAgain() async throws {
        try await withEngine { e, dir, id, first in
            e.recap(first, in: id)
            e.recap(first, in: id)
            #expect(e.recaps.count == 1)
            try await until("recap at work") { self.log(dir).contains("recap") }
            // It is no activity of the agent, and blocks nothing.
            #expect(e.writingRecap == first && e.activity == .idle && e.activeConversation == nil && e.isAtRest)
            e.send("second", to: id)
            #expect(e.activity == .reading)
            try await until("second reply") { e.conversation(id)!.messages.count == 4 && e.conversation(id)!.messages[3].text == "done" }
            #expect(e.conversation(id)!.messages[0].recap == nil && e.recapProblems.isEmpty)
            try await until("recap again") { self.log(dir).filter { $0 == "recap" }.count == 2 }
            try touch(dir, "go")
            try await until("recap done") { e.recaps.isEmpty && e.writingRecap == nil }
            #expect(e.conversation(id)!.messages[0].recap?.result == "told")
            let seen = log(dir).filter { $0 != "end" && $0 != "closed" }
            #expect(seen == ["first", "recap", "second", "recap"])
            #expect(try ConversationStore(folder: dir.appending(path: "c")).load().conversations[0].messages[0].recap?.result == "told")
            #expect(e.conversation(id)!.messages.count == 4)
        }
    }

    @Test(.timeLimit(.minutes(1))) func waitsForTheAgentAndForTheQueue() async throws {
        try await withEngine { e, dir, id, first in
            e.send("slow", to: id)
            try await until("slow at work") { self.log(dir).contains("slow") }
            e.recap(first, in: id)
            // For later, or the agent would read it as a correction of "slow": here it is the queue that counts.
            e.send("third", to: id, later: true)
            try await Task.sleep(for: .milliseconds(200))
            #expect(e.writingRecap == nil && e.recaps.count == 1 && !log(dir).contains("recap"))
            try touch(dir, "go"); try touch(dir, "answer")
            try await until("all done") { e.recaps.isEmpty && e.isAtRest && e.activity == .idle }
            #expect(log(dir).filter { $0 != "end" && $0 != "closed" } == ["first", "slow", "third", "recap"])
        }
    }

    @Test(.timeLimit(.minutes(1))) func canBeCancelledAndSaysWhenItFails() async throws {
        try await withEngine { e, dir, id, first in
            e.recap(first, in: id)
            try await until("recap at work") { self.log(dir).contains("recap") }
            e.cancelRecap(first)
            try await until("stopped") { e.writingRecap == nil }
            #expect(e.recaps.isEmpty && e.recapProblems.isEmpty && e.conversation(id)!.messages[0].recap == nil)
            try touch(dir, "go"); try touch(dir, "bad")
            e.recap(first, in: id)
            try await until("failed") { e.recapProblems[first] != nil }
            #expect(e.recaps.isEmpty && e.alert == nil)
            // Deleting the chat takes its recaps away.
            try FileManager.default.removeItem(at: dir.appending(path: "go"))
            e.recap(first, in: id)
            try await until("at work again") { e.writingRecap == first }
            e.delete(id)
            try await until("gone") { e.writingRecap == nil && e.recaps.isEmpty }
        }
    }

    @Test(.timeLimit(.minutes(1))) func startsAgainWhenTheModelComesBack() async throws {
        try await withEngine { e, dir, id, first in
            e.recap(first, in: id)
            try await until("recap at work") { self.log(dir).contains("recap") }
            await e.server.stop()
            try await until("stopped") { e.writingRecap == nil }
            #expect(e.recaps.count == 1 && e.recapProblems.isEmpty)
            try touch(dir, "go")
            e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))
            try await until("told") { e.conversation(id)!.messages[0].recap?.result == "told" }
        }
    }
}
