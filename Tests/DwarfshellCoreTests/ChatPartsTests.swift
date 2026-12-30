import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct ChatPartsTests {
    private func call(_ id: String) -> ToolCall { ToolCall(id: id, name: "run_in_workshop", arguments: #"{"command":"ls"}"#) }
    private func asks(_ ids: String..., text: String = "", reasoning: String = "why") -> Message {
        var m = Message(role: .assistant, text: text); m.reasoning = reasoning; m.toolCalls = ids.map(call); return m
    }
    private func result(_ id: String, _ outcome: CommandRecord.Outcome = .finished, exit: Int? = 0) -> Message {
        var m = Message(role: .tool, text: "output")
        m.record = CommandRecord(callID: id, command: "ls", outcome: outcome, exitCode: exit)
        return m
    }
    private func reply(_ text: String, reasoning: String = "") -> Message {
        var m = Message(role: .assistant, text: text); m.reasoning = reasoning; return m
    }
    private func parts(_ m: [Message], tail: Int? = nil) -> [ChatPart] {
        var c = Conversation(systemPrompt: "", effort: .low); c.messages = m
        if let tail { c.compaction = Compaction(summary: "notes", tailStart: tail) }
        return ChatPart.parts(of: c)
    }
    /// What the user reads, in short.
    private func shape(_ p: [ChatPart]) -> [String] {
        p.map {
            switch $0 {
            case .user(let m): "user " + m.text
            case .steps(let s, _): "steps " + s.map { ($0.reasoning.isEmpty ? "" : "r") + ($0.call == nil ? "" : "c") + ($0.result == nil ? "" : "=") }.joined(separator: ",")
            case .reply(let m): "reply " + m.text
            case .summary(let s): "summary " + s
            }
        }
    }

    @Test func whatComesBeforeAReplyIsOnePart() {
        let p = parts([Message(role: .user, text: "q"), asks("1"), result("1"), asks("2", "3"), result("2"), result("3"), reply("done", reasoning: "last")])
        #expect(shape(p) == ["user q", "steps rc=,rc=,c=,r", "reply done"])
    }

    @Test func whatTheAgentSaysOnItsWayStaysInSight() {
        let p = parts([Message(role: .user, text: "q"), asks("1"), result("1"), asks("2", text: "I try again"), result("2"), reply("done")])
        #expect(shape(p) == ["user q", "steps rc=,r", "reply I try again", "steps c=", "reply done"])
        var stopped = reply(""); stopped.interrupted = true
        #expect(shape(parts([asks("1"), result("1", .stopped, exit: nil), stopped])) == ["steps rc=", "reply "])
        var broken = reply(""); broken.error = "no"
        #expect(shape(parts([asks("1"), broken])) == ["steps rc", "reply "])
    }

    @Test func aPlainReplyKeepsItsReasoning() {
        #expect(shape(parts([Message(role: .user, text: "q"), reply("a", reasoning: "r")])) == ["user q", "steps r", "reply a"])
        #expect(!parts([reply("a", reasoning: "r")])[0].hasCommands && parts([asks("1")])[0].hasCommands)
    }

    /// From the question to the reply there is one line, which never goes away or changes name.
    @Test func theLineIsThereFromTheStart() {
        func live(_ m: [Message]) -> [ChatPart] {
            var c = Conversation(systemPrompt: "", effort: .low); c.messages = m
            return ChatPart.parts(of: c, live: true)
        }
        let q = Message(role: .user, text: "q"), a = asks("1"), r = result("1")
        let stages = [[q], [q, reply("")], [q, a], [q, a, r], [q, a, r, reply("")], [q, a, r, reply("done", reasoning: "r")]].map(live)
        #expect(stages.map(shape) == [["user q", "steps "], ["user q", "steps ", "reply "], ["user q", "steps rc"], ["user q", "steps rc="],
                                      ["user q", "steps rc=", "reply "], ["user q", "steps rc=,r", "reply done"]])
        #expect(Set(stages.map { $0[1].id }).count == 1)
        #expect(shape(live([q, reply("done")])) == ["user q", "reply done"])
    }

    @Test func theSummaryKeepsItsPlace() {
        let m = [Message(role: .user, text: "q"), asks("1"), result("1"), reply("a"), Message(role: .user, text: "p")]
        #expect(shape(parts(m, tail: 4)) == ["user q", "steps rc=", "reply a", "summary notes", "user p"])
        #expect(shape(parts(m, tail: 5)).last == "summary notes")
    }

    /// An open line must not close when the next step comes.
    @Test func thePartsKeepTheirIdentity() {
        let a = asks("1"), r = result("1")
        #expect(parts([a])[0].id == parts([a, r, asks("2")])[0].id)
        let all = parts([Message(role: .user, text: "q"), a, r, asks("2", text: "t"), result("2"), reply("x")])
        #expect(Set(all.map(\.id)).count == all.count)
    }

    @Test func whatDidNotEndWellIsAFailure() {
        let p = parts([asks("1", "2", "3", "4", "5"), result("1"), result("2", exit: 1), result("3", .timedOut, exit: nil), result("4", .refused, exit: nil), result("5", .stopped, exit: nil)])
        guard case .steps(let s, _) = p[0] else { Issue.record("no steps"); return }
        #expect(s.map(\.failed) == [false, true, true, true, true])
    }

    @Test(arguments: [("python3 - <<'PY'\nprint(1)\nPY", CommandName.python), ("python3 -c 'print(1)'", .python), ("cd /project && python3 - <<EOF", .python),
                      ("node -e '1'", .javaScript), ("bash <<'E'\nls\nE", .shell), ("python3 run.py", .line("python3 run.py")),
                      ("\n  ls -la\nrm x", .line("ls -la")), ("cat > a.py <<'E'", .line("cat > a.py <<'E'")), ("cd a; rm -r b && python3 - <<E", .line("cd a; rm -r b && python3 - <<E"))])
    func scriptsHaveAName(_ command: String, _ name: CommandName) { #expect(CommandName(command) == name) }
}
