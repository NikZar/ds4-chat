import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct SummaryTests {
    private func f(_ p: String, _ k: FileChange.Kind) -> FileChange { FileChange(path: p, kind: k, bytes: 1) }

    @Test func severalRequestsCountAsOne() {
        var gone = FileChanges(listed: [f("undone", .added)], others: 9); gone.undone = true
        let all = FileChanges.together([
            FileChanges(listed: [f("a", .added), f("b", .changed), f("c", .added), f("d", .removed)], others: 2),
            FileChanges(listed: [f("a", .changed), f("b", .removed), f("c", .removed), f("d", .added)], others: 1), gone,
        ])
        #expect(Dictionary(uniqueKeysWithValues: all.listed.map { ($0.path, $0.kind) }) == ["a": .added, "b": .removed, "d": .changed])
        #expect(all.others == 2)
    }

    /// Chats saved up to version 0.1.
    @Test func changesSavedInItalianStillOpen() throws {
        let old = #"{"cambi":[{"path":"a","tipo":"nuovo","bytes":1},{"path":"b","tipo":"modificato","bytes":2},{"path":"c","tipo":"tolto","bytes":3}],"altri":4,"undone":true}"#
        let c = try JSONDecoder().decode(FileChanges.self, from: Data(old.utf8))
        #expect(c.listed == [f("a", .added), FileChange(path: "b", kind: .changed, bytes: 2), FileChange(path: "c", kind: .removed, bytes: 3)])
        #expect(c.others == 4 && c.undone == true)
        #expect(try JSONDecoder().decode(FileChanges.self, from: JSONEncoder().encode(c)) == c)
    }

    @Test func figuresForAChatAndForTheProject() throws {
        func chat(_ run: String, _ exit: Int) -> Conversation {
            var c = Conversation(systemPrompt: "", effort: .low); c.project = "p"
            var m = Message(role: .tool, text: "")
            m.record = CommandRecord(callID: "1", command: "x", outcome: .finished, exitCode: exit, startedAt: Date(), seconds: 2, runID: run)
            c.messages = [m]
            return c
        }
        func web(_ host: String, _ method: String, _ ok: Bool, _ run: String?) -> WebAccess {
            WebAccess(t: 1, host: host, method: method, path: "/", outcome: ok ? "allowed" : "no", status: 200, command: run)
        }
        let one = chat("r1", 0), two = chat("r2", 1)
        let log = [web("a.com", "GET", true, "r1"), web("a.com", "POST", true, "r1"), web("b.com", "GET", false, "r2"), web("c.com", "GET", true, nil)]
        let mine = ActivitySummary(project: "p", chat: one.id, conversations: [one, two], web: log)
        #expect(mine.commands == 1 && mine.failed == 0 && mine.accesses == 2 && mine.blocked == 0 && mine.hosts.map(\.host) == ["a.com"])
        let all = ActivitySummary(project: "p", chat: nil, conversations: [one, two], web: log)
        #expect(all.commands == 2 && all.failed == 1 && all.seconds == 4 && all.blocked == 1)
        #expect(all.hosts.map(\.host) == ["b.com", "a.com", "c.com"])
    }
}
