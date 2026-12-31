import Foundation
import Testing
@testable import DwarfshellCore

/// Does what each command says by its name.
private final class NamedRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var commands: [String] = [], copyFails = false, checkFails = false
    var ran: [String] { lock.withLock { commands } }
    func set(copyFails: Bool, checkFails: Bool = false) { lock.withLock { self.copyFails = copyFails; self.checkFails = checkFails } }

    func check(_: String) async throws { if lock.withLock({ checkFails }) { throw Problem("the VM is off") } }
    func run(_ job: CommandJob, question _: SiteQuestion?) async -> CommandResult {
        lock.withLock { commands.append(job.command) }
        return switch job.command {
        case "exit3": CommandResult(outcome: .finished, exitCode: 3, output: "bad")
        case "lost": CommandResult(outcome: .finished, exitCode: 255, output: "half")
        case "silent": CommandResult(outcome: .finished, exitCode: 0, output: "")
        case "slow": CommandResult(outcome: .timedOut, output: "partial")
        case "slow-unsure": CommandResult(outcome: .timedOut, output: "partial", stopConfirmed: false)
        case "ended": CommandResult(outcome: .stopped, output: "some")
        case "ended-unsure": CommandResult(outcome: .stopped, output: "", stopConfirmed: false)
        case "off": CommandResult(outcome: .notRun, output: "The VM is off")
        case "kept-out": CommandResult(outcome: .refused, output: "The guardian does not answer")
        default: CommandResult(outcome: .finished, exitCode: 0, output: "ok")
        }
    }
    func snapshot(_: String) async throws -> String { if lock.withLock({ copyFails }) { throw Problem("The disk is full") }; return "copy" }
    func restore(_: String, in _: String) async throws -> String { "before" }
    func changes(since _: String, in _: String) async throws -> FileChanges { FileChanges(listed: [], others: 0) }
}

/// Every way a call of the model can end in `ChatEngine.handle`, with the words the model then reads.
/// Written before the engine was split, from what it did then: `Tests/Pinned/engine`.
/// The actions of the services and the browser are in `DoorTests` and `SessionTests`, which pin theirs too.
@MainActor @Suite struct EngineResultTests {
    /// The stand-in model calls what the message lists: pairs of a tool and its arguments. After the results it says "done".
    static let fake = #"""
        #!/usr/bin/python3
        import http.server, json, sys
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_GET(self):
                self.send_response(200); self.end_headers(); self.wfile.write(b'{"data":[{"context_length":32768}]}')
            def do_POST(self):
                b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                m = b["messages"]; last = m[-1]
                self.send_response(200); self.end_headers()
                def out(o): self.wfile.write(b"data: " + json.dumps(o).encode() + b"\n\n")
                def d(**k): out({"choices": [{"delta": k, "finish_reason": None}]})
                fin = "stop"; d(reasoning_content="thinking")
                if last["role"] == "user" and last["content"].startswith("[["):
                    fin = "tool_calls"
                    for i, c in enumerate(json.loads(last["content"].split("\n\n")[0])):
                        d(tool_calls=[{"index": i, "id": "c%d-%d" % (len(m), i), "function": {"name": c[0], "arguments": c[1]}}])
                else: d(content="done")
                out({"choices": [{"delta": {}, "finish_reason": fin}]})
                out({"choices": [], "usage": {"prompt_tokens": 50, "completion_tokens": 5}})
                self.wfile.write(b"data: [DONE]\n\n")
        port = int(sys.argv[sys.argv.index("--port") + 1])
        s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H); s.daemon_threads = True
        print("x: listening on http://127.0.0.1", file=sys.stderr, flush=True)
        s.serve_forever()
        """#

    private enum Answer { case yes, no, stop }

    private func until(_ f: () -> Bool, _ line: Int = #line) async throws {
        for _ in 0..<900 where !f() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(f(), "line \(line)")
    }

    private func engine(_ runner: (any CommandRunner)?) throws -> ChatEngine {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let bin = dir.appending(path: "ds4-server")
        try Data(Self.fake.utf8).write(to: bin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        let e = ChatEngine(store: try ConversationStore(folder: dir.appending(path: "c")), runner: runner)
        // "notes" is a light project, the others are isolated.
        e.scripted.lightFolder = { $0 == "notes" ? "/Users/someone/notes" : nil }
        e.scripted.confirmsEverything = { _ in false }
        e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))
        return e
    }

    private static func run(_ commands: String...) -> [[String]] { commands.map { ["run_in_workshop", #"{"command":"\#($0)"}"#] } }

    /// One request in a chat of its own. Each question is answered with the next of `answers`.
    private func scene(_ title: String, _ calls: [[String]], in project: String = "test", _ answers: [Answer] = [], on e: ChatEngine) async throws -> String {
        let id = e.newConversation(effort: .low)
        e.setProject(project, for: id)
        e.alert = nil
        e.send(String(decoding: try JSONSerialization.data(withJSONObject: calls, options: [.withoutEscapingSlashes]), as: UTF8.self), to: id)
        var said = "## \(title)\n", answers = answers, seen: UUID?
        func idle() -> Bool { e.queue.isEmpty && e.activity == .idle }
        while true {
            try await until { idle() || (e.activity == .confirming && e.proposal?.id != seen) }
            guard !idle(), let p = e.proposal else { break }
            seen = p.id
            let a = answers.isEmpty ? Answer.stop : answers.removeFirst()
            said += "question: \(p.command)" + (p.session != nil ? " (session)" : "") + (p.addsBrowser ? " (adds the browser)" : "") + " -> \(a)\n"
            if let w = p.warning { said += "  warning: \(w)\n" }
            switch a {
            case .yes: e.approve(p.id)
            case .no: e.refuse(p.id)
            case .stop: e.stop()
            }
        }
        #expect(answers.isEmpty, "\(title): more answers than questions")
        said += Pinned.results(e.conversation(id))
        if let a = e.alert { said += "notice: \(a)\n" }
        return said + "\n"
    }

    @Test(.timeLimit(.minutes(2))) func everyWayACommandEnds() async throws {
        let r = NamedRunner(), e = try engine(r)
        var all = ""
        all += try await scene("ends by itself", Self.run("ok", "exit3", "silent", "lost"), on: e)
        all += try await scene("takes too long, and the rest does not start", Self.run("slow", "ok"), on: e)
        all += try await scene("is ended, and the model goes on", Self.run("ended", "ok"), on: e)
        all += try await scene("a stop that nothing confirms", Self.run("ended-unsure"), on: e)
        all += try await scene("the same, too late and in a light project", Self.run("slow-unsure"), in: "notes", on: e)
        all += try await scene("the place does not run it", Self.run("off", "ok"), on: e)
        all += try await scene("the same in a light project", Self.run("kept-out"), in: "notes", on: e)
        all += try await scene("calls that cannot be carried out", [["run_in_workshop", "{}"], ["run_in_workshop", "not json"], ["run_in_workshop", #"{"command":"  "}"#],
                                                                    ["session", "{}"], ["session", #"{"action":"start","name":"web"}"#], ["another_tool", #"{"command":"ok"}"#]], on: e)
        all += try await scene("a session that is not there, and one that cannot start", [["session", #"{"action":"read","name":"web"}"#], ["session", #"{"action":"stop","name":"web"}"#],
                                                                                         ["session", #"{"action":"start","name":"web","command":"serve"}"#], ["run_in_workshop", #"{"command":"ok"}"#]], on: e)

        e.scripted.confirmsEverything = { _ in true }
        all += try await scene("the user says yes, then no", Self.run("ok", "exit3", "ok"), [.yes, .no], on: e)
        all += try await scene("a no in a light project", Self.run("ok"), in: "notes", [.no], on: e)
        all += try await scene("a no to a session", [["session", #"{"action":"start","name":"web","command":"serve"}"#]], [.no], on: e)
        all += try await scene("reading a session asks nothing", [["session", #"{"action":"read","name":"web"}"#]], on: e)
        all += try await scene("the user stops the reply at the question", Self.run("ok", "ok"), [.stop], on: e)
        e.scripted.confirmsEverything = { _ in false }

        e.scripted.keys = { _ in throw Problem("The package sites cannot be removed") }
        all += try await scene("the settings of the project do not apply", Self.run("ok", "ok"), on: e)
        e.scripted.keys = { _ in [] }

        r.set(copyFails: true, checkFails: true)
        all += try await scene("no copy, and the place is off", Self.run("ok", "ok"), on: e)
        r.set(copyFails: true)
        all += try await scene("no copy: the app asks, once told the reason", Self.run("ok", "ok"), [.yes, .yes], on: e)
        all += try await scene("the same in a light project, and a no", Self.run("ok"), in: "notes", [.no], on: e)
        r.set(copyFails: false)

        e.commandsPerRequest = 2
        all += try await scene("after the chosen number of commands the app asks", Self.run("ok", "ok", "ok", "ok", "ok"), [.yes, .no], on: e)
        e.commandsPerRequest = 25
        all += try await scene("the same call with the same result: told at the third, stopped at the fifth", Self.run("ok", "ok", "ok", "ok", "ok", "ok"), on: e)
        all += try await scene("another call in between starts the count again", Self.run("ok", "ok", "exit3", "ok", "ok", "exit3", "exit3"), on: e)
        // Nothing ran that the transcript does not show.
        #expect(r.ran.count == all.components(separatedBy: " ran timed\n").count - 1 - 1, "\(r.ran)")
        await e.shutdown()

        let alone = try engine(nil)
        all += try await scene("a chat whose project has no place", Self.run("ok", "ok"), on: alone)
        await alone.shutdown()
        try Pinned.check(all, "engine/commands.txt")
    }
}
