import Foundation
import Testing
@testable import DwarfshellCore

private final class AskedSites: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [SiteRequest] = []
    func add(_ r: SiteRequest) { lock.withLock { all.append(r) } }
    var requests: [SiteRequest] { lock.withLock { all } }
}

/// What the app and control.py say to each other, one line of JSON each way. The names
/// and the values are the ones the scripts in the VM read and write, so they are kept
/// in `Tests/Pinned/guardian`: a version of the app must go on talking to the VM that
/// another version prepared.
@Suite struct GuardianTests {
    /// Stands in for limactl: keeps the line it is sent and answers with the file "reply".
    /// For a command that listens, it stays until its input closes, as control.py does.
    static let fake = """
        #!/bin/bash
        d="$(dirname "$0")"
        IFS= read -r line
        printf '%s\\n' "$line" >> "$d/said"
        cat "$d/reply"
        case "$line" in *'"listen"'*) cat > /dev/null;; esac
        """

    private let dir = FileManager.default.temporaryDirectory.appending(path: "guardian \(UUID().uuidString)")

    private func workshop(reply: String = #"{"sites":{}}"#) throws -> Workshop {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let bin = dir.appending(path: "limactl")
        try Data(Self.fake.utf8).write(to: bin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        try answer(reply)
        return Workshop(limactl: bin.path, scripts: dir)
    }

    private func answer(_ reply: String) throws { try Data((reply + "\n").utf8).write(to: dir.appending(path: "reply")) }

    /// Every line sent so far, with its names in order.
    private func said() throws -> String {
        try String(contentsOf: dir.appending(path: "said"), encoding: .utf8).split(separator: "\n").map { line in
            let o = try JSONSerialization.jsonObject(with: Data(line.utf8))
            return String(decoding: try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
        }.joined(separator: "\n") + "\n"
    }

    @Test(.timeLimit(.minutes(1))) func whatTheAppAsksOfTheGuardian() async throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let w = try workshop()
        _ = try await w.web(in: "site")
        _ = try await w.block("evil.example", true, in: "site")
        _ = try await w.block("evil.example", false, in: "site")
        _ = try await w.add("example.com", in: "site")
        _ = try await w.add("example.com", trust: true, in: "site")
        _ = try await w.setSite("example.com", .send, in: "site")
        _ = try await w.setSite("example.com", .read, subsites: true, in: "site")
        _ = try await w.setSite("example.com", .read, subsites: false, in: "site")
        _ = try await w.setSite("example.com", nil, in: "site")
        await w.closePages(of: "site")
        let read = SiteRequest(project: "site", host: "example.org", level: .read, method: "GET", path: "/a")
        let page = SiteRequest(project: "site", host: "example.org", level: .read, method: "GET", path: "/a", page: "www.example.org")
        for a in [SiteRequest.Answer.no, .once, .always, .block] { try await w.answer(read, a) }
        try await w.answer(page, .page)
        try await w.answer(SiteRequest(project: "site", host: "example.org", level: .send, method: "POST", path: "/b"), .once)
        try answer(#"{"sites":{},"web":"read"}"#)
        _ = try await w.setWeb(.read, in: "site")
        try answer(#"{"sites":{},"web":"open"}"#)
        _ = try await w.setWeb(.open, in: "site")
        try answer(#"{"sites":{},"web":"chosen"}"#)
        _ = try await w.setWeb(.chosen, in: "site")
        // The guardian did not do it: the app must not believe that the web changed.
        await #expect(throws: (any Error).self) { _ = try await w.setWeb(.open, in: "site") }
        try answer(#"{"entries":[]}"#)
        _ = try await w.accesses(in: "site")

        // A command that runs: its id, whether the browser is on, and its keys with what the command sees in their place.
        try answer(#"{"ready":true}"#)
        var job = CommandJob("x", in: "site", limit: 100)
        job.id = "0000-aaaa"
        job.keys = [KeyGrant(key: ProjectKey(name: "TOKEN", host: "api.example.com"), value: "secret")]
        job.browserIsOn = true
        let l = try Workshop.Listener(w, job) { _ in nil }
        #expect(await l.ready())
        l.close()
        job.keys = []; job.browserIsOn = false
        let plain = try Workshop.Listener(w, job) { _ in nil }
        #expect(await plain.ready())
        plain.close()
        try Pinned.check(try said(), "guardian/requests.txt")
    }

    @Test(.timeLimit(.minutes(1))) func whatTheGuardianAnswers() async throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let w = try workshop(reply: #"{"sites":{"b.example":"send","a.example":"read","c.example":"unknown"},"subsites":{"a.example":true,"b.example":false},"web":"read","blocked":["evil.example"],"dangerous":1234,"updated":1767000000.5,"refused":"on the list of dangerous sites","more":"ignored"}"#)
        var expected = WebRules(mode: .read, sites: [Site(host: "a.example", level: .read, subsites: true), Site(host: "b.example", level: .send, subsites: false)])
        expected.blocked = ["evil.example"]; expected.dangerous = 1234; expected.updated = Date(timeIntervalSince1970: 1767000000.5); expected.refused = .list
        #expect(try await w.web(in: "site") == expected)
        #expect(try await w.sites(in: "site") == expected.sites)

        // Only the sites must be there. What an older guardian does not say has its usual value, and so has what it says badly.
        try answer(#"{"sites":{"a.example":"read"}}"#)
        #expect(try await w.web(in: "site") == WebRules(mode: .chosen, sites: [Site(host: "a.example", level: .read)]))
        try answer(#"{"sites":{},"subsites":"all","web":"everything","blocked":"none","dangerous":"many","updated":0,"refused":"another reason"}"#)
        #expect(try await w.web(in: "site") == WebRules())
        try answer(#"{"sites":{},"dangerous":7,"updated":1767000000,"refused":"blocked by the user"}"#)
        let r = try await w.web(in: "site")
        #expect(r.dangerous == 7 && r.updated == Date(timeIntervalSince1970: 1767000000) && r.refused == .user)

        for bad in [#"{"web":"read"}"#, #"{"sites":["a.example"]}"#, #"{"sites":{"a.example":1}}"#, "not json", "[]", ""] {
            try answer(bad)
            await #expect(throws: (any Error).self, "\(bad)") { _ = try await w.web(in: "site") }
        }
    }

    @Test(.timeLimit(.minutes(1))) func whatTheGuardianAsksWhileACommandRuns() async throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        // Lines that are not questions, and names that cannot be sites, are passed over.
        let w = try workshop(reply: [
            #"{"ready":true}"#,
            #"{"host":"example.org","level":"read","method":"GET","path":"/a?b=1"}"#,
            #"{"host":"cdn.example.org","level":"read","method":"GET","path":"/x","page":"www.example.org"}"#,
            #"{"host":"upload.example.org","level":"send"}"#,
            #"{"host":"Bad Host","level":"read"}"#, #"{"host":"example.net","level":"write"}"#, #"{"host":"example.net"}"#, "noise", #"{"level":"read"}"#,
            #"{"host":"example.com","level":"read","page":"not a host"}"#,
        ].joined(separator: "\n"))
        let asked = AskedSites()
        let l = try Workshop.Listener(w, CommandJob("x", in: "site", limit: 100)) { asked.add($0); try? await Task.sleep(for: .seconds(30)); return nil }
        #expect(await l.ready())
        for _ in 0..<500 where asked.requests.count < 4 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(l.isAsking)
        #expect(asked.requests.sorted { $0.host < $1.host } == [
            SiteRequest(project: "site", host: "cdn.example.org", level: .read, method: "GET", path: "/x", page: "www.example.org"),
            SiteRequest(project: "site", host: "example.com", level: .read, method: "", path: ""),
            SiteRequest(project: "site", host: "example.org", level: .read, method: "GET", path: "/a?b=1"),
            SiteRequest(project: "site", host: "upload.example.org", level: .send, method: "", path: ""),
        ])
        l.close()
        #expect(!l.isAsking)
    }

    /// The guardian takes a question back when its command has gone: nobody waits for an answer any more.
    @Test(.timeLimit(.minutes(1))) func aQuestionTakenBackIsNoLongerAsked() async throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let w = try workshop(reply: [#"{"ready":true}"#, #"{"host":"example.org","level":"read","method":"GET","path":"/a"}"#].joined(separator: "\n"))
        let asked = AskedSites()
        let l = try Workshop.Listener(w, CommandJob("x", in: "site", limit: 100)) { asked.add($0); try? await Task.sleep(for: .seconds(30)); return nil }
        #expect(await l.ready())
        for _ in 0..<500 where asked.requests.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(l.isAsking)
        l.close()

        try answer([#"{"ready":true}"#, #"{"host":"example.org","level":"read","method":"GET","path":"/a"}"#, #"{"expired":"example.org","level":"read","method":"GET","path":"/a"}"#].joined(separator: "\n"))
        let second = try Workshop.Listener(w, CommandJob("x", in: "site", limit: 100)) { asked.add($0); try? await Task.sleep(for: .seconds(30)); return nil }
        #expect(await second.ready())
        for _ in 0..<300 where second.isAsking || asked.requests.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!second.isAsking)
        second.close()
    }
}
