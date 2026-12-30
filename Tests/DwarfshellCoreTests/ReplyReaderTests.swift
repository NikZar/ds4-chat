import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct ReplyReaderTests {
    @Test func aReplyIsPutTogetherFromItsPieces() {
        var r = ReplyReader(escapesLoops: true)
        #expect(r.isEmpty && r.pause == .milliseconds(500))
        #expect(r.take(.reasoning("Let me ")) == .thought && r.take(.reasoning("see.")) == .thought)
        #expect(!r.isEmpty && r.pause == .milliseconds(500))
        #expect(r.take(.content("Hello")) == .text && r.take(.content(", world")) == .text)
        #expect(r.take(.finish("stop")) == .other && r.take(.usage(prompt: 100, cached: 60, completion: 20)) == .other)
        #expect(r.reasoning == "Let me see." && r.content == "Hello, world" && r.finish == "stop" && !r.looped && r.calls.isEmpty)
        #expect(r.stats.promptTokens == 100 && r.stats.cachedTokens == 60 && r.stats.completionTokens == 20)
        // A short text is shown seven times a second, a long one a little less often.
        #expect(r.pause == .milliseconds(140))
        _ = r.take(.content(String(repeating: "a", count: 40_000)))
        #expect(r.pause == .milliseconds(300))
        r.time(first: .milliseconds(500), rest: .seconds(4))
        #expect(r.stats.firstTokenSeconds == 0.5 && r.stats.tokensPerSecond == 5)
        // No time passed: the speed stays as it was, without a division by nothing.
        r.time(first: .zero, rest: .zero)
        #expect(r.stats.tokensPerSecond == 5)
    }

    @Test func callsArriveInPiecesAndCountOnlyWhenWhole() {
        var r = ReplyReader(escapesLoops: true)
        _ = r.take(.toolCall(index: 1, id: "b", name: "session", arguments: #"{"action":"#))
        _ = r.take(.toolCall(index: 0, id: "a", name: "run_in_", arguments: ""))
        _ = r.take(.toolCall(index: 0, id: "", name: "workshop", arguments: #"{"command":"ls"}"#))
        _ = r.take(.toolCall(index: 1, id: "", name: "", arguments: #""read","name":"web"}"#))
        // Until the model says it has finished asking, there is nothing to propose.
        #expect(r.calls.isEmpty)
        _ = r.take(.finish("length"))
        #expect(r.calls.isEmpty)
        _ = r.take(.finish("tool_calls"))
        #expect(r.calls == [ToolCall(id: "a", name: "run_in_workshop", arguments: #"{"command":"ls"}"#), ToolCall(id: "b", name: "session", arguments: #"{"action":"read","name":"web"}"#)])
        #expect(r.calls[0].command == "ls" && r.calls[1].session?.name == "web" && r.isEmpty)
    }

    @Test func aThoughtThatGoesRoundEndsTheReadingUnlessItIsTheLastAttempt() {
        var escapes = ReplyReader(escapesLoops: true), last = ReplyReader(escapesLoops: false)
        for _ in 0..<4000 where !escapes.looped {
            _ = escapes.take(.reasoning("Wait, let me start over. "))
            _ = last.take(.reasoning("Wait, let me start over. "))
        }
        #expect(escapes.looped && !last.looped && !last.reasoning.isEmpty)
    }
}
