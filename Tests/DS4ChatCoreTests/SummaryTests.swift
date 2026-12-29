import Foundation
import Testing
@testable import DS4ChatCore

@Suite struct SummaryTests {
    private func f(_ p: String, _ k: FileChange.Kind) -> FileChange { FileChange(path: p, tipo: k, bytes: 1) }

    @Test func severalRequestsCountAsOne() {
        var gone = FileChanges(cambi: [f("annullato", .added)], altri: 9); gone.undone = true
        let all = FileChanges.together([
            FileChanges(cambi: [f("a", .added), f("b", .changed), f("c", .added), f("d", .removed)], altri: 2),
            FileChanges(cambi: [f("a", .changed), f("b", .removed), f("c", .removed), f("d", .added)], altri: 1), gone,
        ])
        #expect(Dictionary(uniqueKeysWithValues: all.cambi.map { ($0.path, $0.tipo) }) == ["a": .added, "b": .removed, "d": .changed])
        #expect(all.altri == 2)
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
            WebAccess(t: 1, host: host, method: method, path: "/", esito: ok ? "consentito" : "no", status: 200, comando: run)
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
