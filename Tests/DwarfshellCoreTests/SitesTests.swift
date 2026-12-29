import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct SiteTests {
    @Test func hostsFromWhatTheUserTypes() {
        #expect(Site.host(from: " https://Docs.Python.org/3/?a=b ") == "docs.python.org")
        #expect(Site.host(from: "example.com") == "example.com")
        #expect(Site.host(from: "example.com:8080/x") == "example.com")
        for bad in ["", "a", "localhost", "127.0.0.1", "[::1]", "a b.com", "-a.com", "a..com", "http://"] {
            #expect(Site.host(from: bad) == nil, "\(bad)")
        }
        // A letter that only looks like another one must be recognizable.
        #expect(Site.host(from: "еxample.com").map { $0.hasPrefix("xn--") } ?? true)
    }
}

@Test func aHabitIsTheUsersNotTheAgents() throws {
    func ask(_ h: String, _ l: Site.Level = .read) -> SiteRequest { SiteRequest(project: "p", host: h, level: l, method: "GET", path: "/") }
    var s = ProjectSettings()
    let one = UUID()
    // Many questions for the same message are one time.
    for _ in 0..<5 { s.learn(ask("a.com"), .once, message: one) }
    s.learn(ask("a.com"), .once, message: UUID())
    #expect(s.habits["a.com"]?.times == 2 && s.suggestion(for: ask("a.com")) == nil)
    s.learn(ask("a.com"), .once, message: UUID())
    #expect(s.suggestion(for: ask("a.com")) == 3 && s.suggestion(for: ask("a.com", .send)) == nil && s.suggestion(for: ask("b.a.com")) == nil)
    #expect(try JSONDecoder().decode(ProjectSettings.self, from: JSONEncoder().encode(s)) == s)
    // Sending neither counts nor cancels; any other answer starts again.
    s.learn(ask("a.com", .send), .no, message: UUID())
    #expect(s.suggestion(for: ask("a.com")) == 3)
    for a in [SiteRequest.Answer.no, .always, .block] {
        var t = s; t.learn(ask("a.com"), a, message: UUID())
        #expect(t.habits.isEmpty)
    }
}

@Test func packsAreCleanAndNeverTouchSending() {
    let all = SitePack.allCases.flatMap(\.hosts)
    #expect(all.allSatisfy { Site.host(from: $0) == $0 } && Set(all).count == all.count && Set(all).isDisjoint(with: Site.packages))
    let p = SitePack.encyclopedias
    let some = [Site(host: p.hosts[0], level: .send), Site(host: p.hosts[1], level: .read), Site(host: "example.com", level: .read)]
    #expect(p.missing(from: some) == Array(p.hosts.dropFirst(2)) && p.removable(from: some) == [p.hosts[1]])
}

/// Asks about two sites, then ends.
@Test func theModelLearnsTheAllowedSites() {
    let packages = Site.packages.map { Site(host: $0, level: .read) }
    let n = Site.note(packages + [Site(host: "example.net", level: .read), Site(host: "api.example.org", level: .send)])
    #expect(n.contains("Read-only: example.net.") && n.contains("Read and send: api.example.org.") && !n.contains("pypi.org"))
    #expect(Site.note([Site(host: "a.org", level: .read, subsites: true), Site(host: "b.org", level: .read, subsites: false)]).contains("Read-only: a.org and *.a.org, b.org."))
    #expect(Site.note(packages).contains("not chosen any") && !n.contains("\n"))
    let wide = Site.note(packages + [Site(host: "api.example.org", level: .send)], mode: .read), open = Site.note(packages, mode: .open)
    #expect(wide.contains("read every public site") && wide.contains("api.example.org") && wide.contains("still asks") && !open.contains("still asks"))
    #expect(Set([n, wide, open]).count == 3 && !wide.contains("\n") && !open.contains("\n"))
    var w = Message(role: .user, text: "w"); w.note = open
    #expect(Site.lastNote([w]) == open)
    var a = Message(role: .user, text: "a"), b = Message(role: .user, text: "b")
    a.note = "[Other]\n\n" + n; b.note = "[Other]"
    #expect(Site.lastNote([a, b]) == n && Site.lastNote([b]) == nil)
}

/// Like curl with a time limit: it ends while the user is still deciding.
final class HastyRunner: CommandRunner, @unchecked Sendable {
    func check(_: String) async throws {}
    func snapshot(_: String) async throws -> String { "copy" }
    func restore(_: String, in _: String) async throws -> String { "before" }
    func changes(since _: String, in _: String) async throws -> FileChanges { FileChanges(listed: [], others: 0) }
    func run(_ j: CommandJob, question: SiteQuestion?) async -> CommandResult {
        let t = Task { await question?(SiteRequest(project: j.project, host: "late.com", level: .read, method: "GET", path: "/")) }
        try? await Task.sleep(for: .milliseconds(200))
        t.cancel()
        return CommandResult(outcome: .finished, exitCode: 28, output: "")
    }
}

final class AskingRunner: CommandRunner, @unchecked Sendable {
    let lock = NSLock()
    private var got: [SiteRequest.Answer?] = []
    var answers: [SiteRequest.Answer?] { lock.withLock { got } }
    func check(_: String) async throws {}
    func snapshot(_: String) async throws -> String { "copy" }
    func restore(_: String, in _: String) async throws -> String { "before" }
    func changes(since _: String, in _: String) async throws -> FileChanges { FileChanges(listed: [], others: 0) }
    func run(_ j: CommandJob, question: SiteQuestion?) async -> CommandResult {
        for h in ["a.com", "b.com"] {
            let a = await question?(SiteRequest(project: j.project, host: h, level: .read, method: "GET", path: "/"))
            lock.withLock { got.append(a ?? nil) }
        }
        return CommandResult(outcome: Task.isCancelled ? .stopped : .finished, exitCode: 0, output: "")
    }
}
