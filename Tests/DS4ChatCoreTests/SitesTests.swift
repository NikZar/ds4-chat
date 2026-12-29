import Foundation
import Testing
@testable import DS4ChatCore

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

/// Asks about two sites, then ends.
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
