import Testing
@testable import DwarfshellCore

struct ContextUseTests {
    private func chat() -> Conversation {
        var c = Conversation(systemPrompt: String(repeating: "s", count: 300), effort: .low)
        c.project = "test"
        var ask = Message(role: .user, text: String(repeating: "u", count: 90), attachments: [Attachment(name: "a", text: String(repeating: "f", count: 600))])
        ask.note = String(repeating: "n", count: 60)
        var call = Message(role: .assistant, text: "")
        call.reasoning = String(repeating: "r", count: 150); call.replaysReasoning = true
        call.toolCalls = [ToolCall(id: "1", name: "run_in_workshop", arguments: #"{"command":"ls"}"#)]
        c.messages = [ask, call, Message(role: .tool, text: String(repeating: "o", count: 3000)), Message(role: .assistant, text: "Done.")]
        c.contextUsed = 1777
        return c
    }

    @Test func partsAddUpToWhatTheModelSays() {
        let u = ContextUse(chat(), size: 32_768)
        #expect(u.parts.reduce(0) { $0 + $1.tokens } == 1777)
        #expect(u.parts.first?.kind == .results)
        #expect(!u.parts.contains { $0.kind == .summary } && u.parts.contains { $0.kind == .notes })
        #expect(u.used + u.free + u.reserved == 32_768)
    }

    @Test func summarizedMessagesAreNotCounted() {
        var c = chat()
        c.compaction = Compaction(summary: "Notes", tailStart: 3)
        let kinds = Set(ContextUse(c, size: 32_768).parts.map(\.kind))
        #expect(kinds == [.instructions, .summary, .replies])
        c.compaction?.request = "the words of the user"
        #expect(ContextUse.estimate(c)[.user] == Tokens.estimate("the words of the user"))
    }

    @Test func plainChatsDoNotCountTheReasoning() {
        var c = chat()
        c.messages[1].replaysReasoning = nil
        #expect(ContextUse.estimate(c)[.reasoning] == nil)
    }

    @Test(arguments: [8192, 16_384, 32_768, 65_536]) func theThresholdIsWhereSummariesStart(ctx: Int) {
        let t = Compactor.threshold(ctx)
        #expect(Compactor.shouldCompact(used: t, ctx: ctx) && !Compactor.shouldCompact(used: t - 1, ctx: ctx))
    }

    @Test func aFullContextHasNothingFree() {
        var c = chat()
        c.contextUsed = 32_000
        let u = ContextUse(c, size: 32_768)
        #expect(u.free == 0 && u.reserved == 768)
    }
}
