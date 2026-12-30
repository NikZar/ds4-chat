import DS4Link
import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct LiveMarkdownTests {
    @Test(arguments: [("Per il **ven", "Per il **ven**"), ("Per il **", "Per il "), ("Per il **ven*", "Per il **ven**"), ("Per il **ven ", "Per il **ven**"), ("Per il **ven** a", "Per il **ven** a"),
                      ("a\n-", "a"), ("a\n1.", "a"), ("a\n##", "a"), ("a\n- b", "a\n- b"), ("a\n- **", "a"), ("a\n- *", "a"), ("a\n- `", "a"), ("2 * 3", "2 * 3"), ("a\n- **b", "a\n- **b**"), ("usa `ls -", "usa `ls -`"), ("usa `a**b` ora", "usa `a**b` ora"),
                      ("a\n\n| Ora | At", "a\n"), ("a\n\n| Ora | At |\n", "a\n"), ("a\n| O | A |\n| --- | --- |\n| 1", "a\n| O | A |\n| --- | --- |"),
                      ("a\n```swi", "a"), ("a\n```\n| x **", "a\n```\n| x **"), ("vedi [il sito](https://a", "vedi il sito"), ("vedi [il s", "vedi il s"), ("", "")])
    func showsNothingHalfWritten(_ text: String, _ shown: String) { #expect(LiveMarkdown.settled(text) == shown) }

    /// Whatever the point it is cut at, no sign shows that is not in the whole reply.
    @Test func neverShowsASign() {
        let all = "Per il **venerdì 8**, così:\n\n- **09:30 — Spa:** sauna.\n- `ls -la` e [sito](https://a.it).\n\n| Ora | Cosa |\n| --- | --- |\n| 15 | **Museo** |\n\n## Fine\n\n1. uno\n"
        for n in 0...all.count {
            for b in MarkdownBlock.parse(LiveMarkdown.settled(String(all.prefix(n)))) {
                if case .paragraph(let s) = b {
                    #expect(!s.contains("|") && !s.hasPrefix("#") && !s.hasPrefix("-") && s.matches(of: /\*\*/).count % 2 == 0, "\(n): \(s)")
                }
            }
        }
        #expect(LiveMarkdown.settled(all) == all)
    }
}

@MainActor @Suite struct RoomTests {
    /// The first reply after a long chat is cut, unless the chat was summarized.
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
                text = json.dumps(b["messages"]); last = b["messages"][-1]["content"]
                summary = "about to undergo compaction" in last
                short = "these notes" in text
                with open("log", "a") as f: f.write(("summary" if summary else last) + " %d\n" % b["max_tokens"])
                cut = "hard" in last and not summary and not short
                self.send_response(200); self.end_headers()
                def out(o): self.wfile.write(b"data: " + json.dumps(o).encode() + b"\n\n")
                out({"choices": [{"delta": {"content": "" if summary and "FAIL" in text else "NOTES" if summary else "half" if cut else "whole"}, "finish_reason": None}]})
                out({"choices": [{"delta": {}, "finish_reason": "length" if cut else "stop"}]})
                out({"choices": [], "usage": {"prompt_tokens": 900 if short else 22388 if "long" in text else 12000, "completion_tokens": 700}})
                self.wfile.write(b"data: [DONE]\n\n")
        port = int(sys.argv[sys.argv.index("--port") + 1])
        s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H); s.daemon_threads = True
        print("x: listening on http://127.0.0.1", file=sys.stderr, flush=True)
        s.serve_forever()
        """#

    private func talk(_ said: [String], again: Bool = false) async throws -> (Conversation, [String]) {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bin = dir.appending(path: "ds4-server")
        try Self.fake.write(to: bin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        let e = ChatEngine(store: try ConversationStore(folder: dir.appending(path: "c"))), id = e.newConversation(effort: .low)
        e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))
        func rest() async throws { for _ in 0..<500 where !(e.isAtRest && e.activity == .idle) || e.server.client == nil { try await Task.sleep(for: .milliseconds(10)) } }
        try await rest()
        for s in said { e.send(s, to: id); try await rest() }
        if again { e.regenerate(id); try await rest() }
        let c = try #require(e.conversation(id))
        await e.shutdown()
        return (c, try String(contentsOf: dir.appending(path: "log"), encoding: .utf8).split(separator: "\n").map(String.init))
    }

    @Test(.timeLimit(.minutes(1))) func aCutReplyStartsAgainWithMoreRoom() async throws {
        let (c, log) = try await talk(["one", "hard"])
        #expect(c.messages.map(\.text) == ["one", "whole", "hard", "whole"] && !c.messages[3].truncated && c.compaction != nil)
        #expect(log.map { $0.split(separator: " ")[0] } == ["one", "hard", "summary", "hard"])
    }

    @Test(.timeLimit(.minutes(1))) func aLongChatIsSummarizedBeforeTheReply() async throws {
        let (c, log) = try await talk(["long", "hard"])
        #expect(c.messages.last?.text == "whole")
        #expect(log.map { $0.split(separator: " ")[0] } == ["long", "summary", "hard"])
        #expect(Int(log[2].split(separator: " ")[1])! > 15_000)
    }

    @Test(.timeLimit(.minutes(1))) func withoutASummaryTheHalfReplyStays() async throws {
        let (c, log) = try await talk(["one FAIL", "hard"])
        #expect(c.messages.map(\.text) == ["one FAIL", "whole", "hard", "half"] && c.messages[3].truncated && c.compaction == nil)
        #expect(log.count == 3)
    }

    /// The reply to replace must not take room from the new one.
    @Test(.timeLimit(.minutes(1))) func regeneratingHasTheSameRoom() async throws {
        let (_, log) = try await talk(["one", "two"], again: true)
        let room = log.compactMap { Int($0.split(separator: " ").last!) }
        #expect(log.count == 3 && abs(room[1] - room[2]) < 800 && room[2] >= room[1], "\(log)")
    }

    /// With 32K the reply of a long chat had 1,700 tokens, reasoning included.
    @Test(arguments: [8192, 16_384, 32_768, 65_536]) func aReplyAlwaysHasRoom(_ ctx: Int) {
        let most = Compactor.threshold(ctx) - 1
        #expect(ctx - most - Compactor.reserve(ctx) >= ctx / 8)
        #expect(Compactor.shouldCompact(used: 22_388, ctx: 32_768) && !Compactor.shouldCompact(used: 14_000, ctx: 32_768))
    }
}
