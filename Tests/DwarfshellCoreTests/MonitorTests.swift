import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct MonitorTests {
    @Test func accessesGoUnderTheirCommand() throws {
        let json = #"[{"t":10,"host":"a.com","method":"GET","path":"/","outcome":"allowed","status":200,"command":"r1"},{"t":20,"host":"b.com","method":"POST","path":"/x","outcome":"denied","status":null,"command":null}]"#
        let web = try JSONDecoder().decode([WebAccess].self, from: Data(json.utf8))
        var c = Conversation(systemPrompt: "s", effort: .low)
        c.project = "p"
        var m = Message(role: .tool, text: "x")
        m.record = CommandRecord(callID: "1", command: "ls", outcome: .finished, exitCode: 0, startedAt: Date(timeIntervalSince1970: 5), runID: "r1")
        c.messages = [m]
        let e = ActivityEntry.entries(project: "p", conversations: [c], web: web)
        #expect(e.count == 2 && e[0].web.map(\.host) == ["b.com"] && e[0].blocked && e[0].record == nil)
        #expect(e[1].record?.command == "ls" && e[1].web.map(\.host) == ["a.com"] && !e[1].blocked)
        // What the command answered is the text of its message, for the details in "Activity".
        #expect(e[1].result == c.messages.first { $0.record != nil }?.text && e[0].result == nil)
        #expect(ActivityEntry.entries(project: "q", conversations: [c], web: []).isEmpty)
    }

    @Test func onlyTheCommandsStoppedForTheirTimeAfterTheLastLookCount() {
        func command(_ outcome: CommandRecord.Outcome, at t: Double, exit: Int? = nil) -> Message {
            var m = Message(role: .tool, text: "")
            m.record = CommandRecord(callID: "\(t)", command: "sleep 500", outcome: outcome, exitCode: exit, startedAt: Date(timeIntervalSince1970: t), seconds: 10)
            return m
        }
        var c = Conversation(systemPrompt: "s", effort: .low)
        c.project = "p"
        c.updatedAt = Date(timeIntervalSince1970: 400)
        c.messages = [command(.timedOut, at: 50), Message(role: .assistant, text: "again"), command(.finished, at: 200, exit: 1), command(.timedOut, at: 300), command(.stopped, at: 350)]
        #expect(ActivityEntry.stoppedForTime(in: [c], project: "p", since: Date(timeIntervalSince1970: 100)) == 1)
        #expect(ActivityEntry.stoppedForTime(in: [c], project: "p", since: Date(timeIntervalSince1970: 0)) == 2)
        #expect(ActivityEntry.stoppedForTime(in: [c], project: "p", since: Date(timeIntervalSince1970: 320)) == 0)
        #expect(ActivityEntry.stoppedForTime(in: [c], project: "q", since: Date(timeIntervalSince1970: 0)) == 0)
    }

    @Test func recordsWithoutATimeStillOpen() throws {
        let r = try JSONDecoder().decode(CommandRecord.self, from: Data(#"{"callID":"1","command":"ls","outcome":"finished","exitCode":0}"#.utf8))
        #expect(r.startedAt == nil && r.runID == nil)
    }
}
