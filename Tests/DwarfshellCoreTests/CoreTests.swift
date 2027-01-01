import Foundation
import Testing
@testable import DwarfshellCore
import DS4Link

private func message(_ r: Message.Role, tokens: Int) -> Message {
    Message(role: r, text: String(repeating: "abc", count: tokens - 4))
}

@Suite struct CoreTests {
    @Test func loops() {
        #expect(LoopDetector.period(Array(String(repeating: "wait, again. ", count: 200).utf8)) == 13)
        let long = (0..<300).map { "sentence \($0 * 7919 % 1000)" }.joined(separator: " ")
        #expect(LoopDetector.period(Array((long + long).utf8)) == nil)
        #expect(LoopDetector.period(Array(("x" + long + long + long).utf8)) == long.utf8.count)
        #expect(LoopDetector.period(Array((0..<4000).map { "\($0)" }.joined(separator: " ").utf8)) == nil)
        var d = LoopDetector(), found = false
        for _ in 0..<400 where !found { found = d.append("again and again ") }
        #expect(found)
    }

    @Test func parsesStream() throws {
        #expect(try ChatClient.parse(": prefill").isEmpty)
        #expect(try ChatClient.parse(#"data: {"choices":[{"delta":{"reasoning_content":"a"},"finish_reason":null}]}"#) == [.reasoning("a")])
        #expect(try ChatClient.parse(#"data: {"choices":[{"delta":{"content":"è"},"finish_reason":null}]}"#) == [.content("è")])
        #expect(try ChatClient.parse(#"data: {"choices":[],"usage":{"prompt_tokens":9,"completion_tokens":2,"prompt_tokens_details":{"cached_tokens":7}}}"#)
            == [.usage(prompt: 9, cached: 7, completion: 2)])
        #expect(throws: Problem.self) { try ChatClient.parse(#"data: {"error":{"message":"no"}}"#) }
    }

    @Test func prefillProgress() {
        let l = "1229 00:11:16 ds4-server: chat ctx=0..2447:2447 prefill chunk 2048/2447 (83.7%) chunk=0.00 t/s"
        #expect(abs(ServerController.prefillFraction(l)! - 0.837) < 0.001)
        #expect(ServerController.prefillFraction("listening on") == nil)
    }

    @Test func compactionThresholds() {
        #expect(!Compactor.shouldCompact(used: 20_000, ctx: 32_768))
        #expect(Compactor.shouldCompact(used: 28_000, ctx: 32_768))
        for ctx in [4096, 8192, 16_384, 32_768, 65_536] {
            #expect(Compactor.reserve(ctx) < ctx / 2, "\(ctx)")
        }
    }

    @Test func tailKeepsWholeExchanges() {
        let m = (0..<6).flatMap { _ in [message(.user, tokens: 100), message(.assistant, tokens: 300)] }
        let s = Compactor.tailStart(m, from: 0, ctx: 8192)
        #expect(s == 8 && m[s].role == .user)
        #expect(Compactor.tailStart(m, from: 10, ctx: 8192) == 10)
        #expect(Compactor.tailStart([message(.user, tokens: 5000)], from: 0, ctx: 8192) == 1)
    }

    /// The notes tell a request in other words, and the work is judged on the words of the user.
    @Test func aRequestUnderWayStaysWordForWord() {
        let ctx = 32_768
        func step(_ calls: Bool) -> Message { var m = message(.assistant, tokens: 3000); if calls { m.toolCalls = [ToolCall(id: "1", name: "x", arguments: "{}")] }; return m }
        func kept(_ m: [Message], goesOn: Bool = false) -> String? {
            Compactor.request(m, before: Compactor.tailStart(m, from: 0, ctx: ctx), goesOn: goesOn, ctx: ctx)
        }
        var ask = Message(role: .user, text: "Write `per_page = 5`, not 6.", attachments: [Attachment(name: "a.csv", text: "SECRET")])
        ask.note = "a note of the app"
        var more = Message(role: .user, text: "And in Italian.")
        more.correction = true
        let old = [Message(role: .user, text: "before"), step(false)], work = [step(true), message(.tool, tokens: 4000)]
        let words = "Write `per_page = 5`, not 6.\n[Attached, and no longer here: a.csv]"
        #expect(kept(old + [ask] + work) == words)
        #expect(kept(old + [ask] + work + [more] + work) == words + "\n\n[Added while you worked:]\nAnd in Italian.")
        // What the chat still holds in full is not said twice.
        #expect(kept(old + [ask, message(.tool, tokens: 100)]) == nil)
        #expect(kept(old + [ask] + work + [more, message(.tool, tokens: 3000)]) == words)
        // A finished request leaves with the others, unless the user goes on with it. A stopped one may be taken up again.
        #expect(kept(old + [ask] + work + [step(false)]) == nil)
        #expect(kept(old + [ask] + work + [step(false)], goesOn: true) == words)
        var stopped = step(false)
        stopped.interrupted = true
        #expect(kept(old + [ask] + work + [stopped]) == words)
        #expect(kept([]) == nil && kept(work) == nil)

        // A very long one keeps its start and its end, in any alphabet, and never more than its room.
        for c in ["a", "è", "漢", "👩‍👩‍👧"] {
            let long = Message(role: .user, text: "START" + String(repeating: c, count: 40_000) + "END")
            let t = kept([long] + work) ?? ""
            #expect(t.hasPrefix("START" + c) && t.hasSuffix(c + "END") && t.contains("a part is left out"))
            #expect((Compactor.requestBudget(ctx) * 9 / 10...Compactor.requestBudget(ctx)).contains(Tokens.estimate(t)), "\(c)")
        }
    }

    @Test func historyIsAppendOnlyAndHidesReasoning() {
        var c = Conversation(systemPrompt: "s", effort: .low)
        c.messages = [Message(role: .user, text: "one"), Message(role: .assistant, text: "two")]
        c.messages[1].reasoning = "SECRET"
        let before = c.wireMessages()
        c.messages.append(Message(role: .user, text: "three"))
        #expect(Array(c.wireMessages().prefix(before.count)) == before)
        #expect(!c.wireMessages().contains { $0.text.contains("SECRET") })
        c.compaction = Compaction(summary: "R", tailStart: 2)
        #expect(c.wireMessages().map(\.role) == ["system", "user", "user"])
        #expect(c.wireMessages()[1].text.contains("R"))
    }

    @Test func failedQuestionsAreNotSent() {
        var c = Conversation(systemPrompt: "s", effort: .low)
        c.messages = [Message(role: .user, text: "huge"), Message(role: .assistant, text: ""), Message(role: .user, text: "ok")]
        c.messages[1].error = "too long"
        #expect(c.wireMessages().map(\.text) == ["s", "ok"])
        c.messages[1].error = nil
        c.messages[1].interrupted = true
        #expect(c.wireMessages().count == 4)
    }

    @Test func markdown() {
        let b = MarkdownBlock.parse("# T\none\ntwo\n- a\n  1. b\n```c\nint x;\n\n```\n> q\n| A | B |\n|---|---|\n| 1 | 2 |\n---\n```\nopen")
        #expect(b == [.heading(1, "T"), .paragraph("one\ntwo"), .item(marker: "•", indent: 0, "a"),
                      .item(marker: "1.", indent: 1, "b"), .code(language: "c", "int x;\n"), .quote("q"),
                      .table([["A", "B"], ["1", "2"]]), .rule, .code(language: "", "open")])
    }

    @Test func storeRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = try ConversationStore(folder: dir)
        var c = Conversation(systemPrompt: "s", effort: .high)
        c.messages = [Message(role: .user, text: "hello", attachments: [Attachment(name: "a", image: Data([1, 2]), mime: "image/png", tokens: 5)])]
        try s.save(c)
        try Data("broken".utf8).write(to: dir.appending(path: "x.json"))
        let (all, bad) = try s.load()
        #expect(all.map(\.messages) == [c.messages] && bad == ["x.json"])
        try s.delete(c.id)
        #expect(try s.load().conversations.isEmpty)
    }
}
