import DS4Link
import Foundation
import Testing
@testable import DwarfshellCore

private func temporary() throws -> URL {
    let d = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

private func executable(_ text: String, _ url: URL) throws {
    try text.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
}

@Suite struct ToolMessageTests {
    @Test func parsesCalls() throws {
        let l = #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"a","type":"function","function":{"name":"run_in_workshop","arguments":"{\"command\":\"ls\"}"}}]},"finish_reason":null}]}"#
        #expect(try ChatClient.parse(l) == [.toolCall(index: 0, id: "a", name: "run_in_workshop", arguments: #"{"command":"ls"}"#)])
    }

    @Test func anyTitleMakesAValidSlug() {
        for (t, s) in [("My Site 2027", "my-site-2027"), ("Perché no?", "perche-no"), ("  --Àé  ", "ae"), ("Straße", "strasse"), ("🎨", "project"), ("", "project"), ("demo", "demo")] {
            #expect(ProjectName.slug(for: t) == s, "\(t)")
        }
        let long = String(repeating: "a b", count: 40)
        for t in ["Проект", "東京の地図", "../../etc", "a\n; rm -rf /", long] { #expect(ProjectName.isValid(ProjectName.slug(for: t)), "\(t)") }
        #expect(ProjectName.slug(for: "Demo", avoiding: ["demo", "demo-2"]) == "demo-3")
        let first = ProjectName.slug(for: long), second = ProjectName.slug(for: long, avoiding: [first])
        #expect(second != first && ProjectName.isValid(second))
    }

    @Test func acceptsOnlyWholeCommands() {
        func c(_ a: String, _ n: String = "run_in_workshop") -> String? { ToolCall(id: "1", name: n, arguments: a).command }
        #expect(c(#"{"command":"a\nb; $(c) \"d\""}"#) == "a\nb; $(c) \"d\"")
        #expect(c(#"{"command":"ls","timeout":45}"#) == "ls" && c(#"{"timeout":45}"#) == nil)
        for bad in ["", "{", "{}", #"{"command":" "}"#, #"{"command":3}"#, #"{"command":"a","where":"mac"}"#, #"{"command":"a\u0000b"}"#] {
            #expect(c(bad) == nil, "\(bad)")
        }
        #expect(c(#"{"command":"ls"}"#, "run_on_mac") == nil)
    }

    @Test func everyCallHasAResult() {
        var c = Conversation(systemPrompt: "s", effort: .low)
        var a = Message(role: .assistant, text: "")
        a.toolCalls = [ToolCall(id: "1", name: "n", arguments: "{}"), ToolCall(id: "2", name: "n", arguments: "{}")]
        a.reasoning = "R"; a.replaysReasoning = true
        var t = Message(role: .tool, text: "done")
        t.record = CommandRecord(callID: "1", command: "x", outcome: .finished, exitCode: 0)
        c.messages = [Message(role: .user, text: "u"), a, t, Message(role: .user, text: "v")]
        let w = c.wireMessages()
        #expect(w.map(\.role) == ["system", "user", "assistant", "tool", "tool", "user"])
        #expect(w[2].text == "" && w[2].reasoning == "R" && w[3].toolCallID == "1" && w[4].toolCallID == "2")
        // A failed reply after a result must not drop the result.
        c.messages[3] = Message(role: .assistant, text: ""); c.messages[3].error = "no"
        #expect(c.wireMessages().map(\.role) == ["system", "user", "assistant", "tool", "tool"])
    }

    @Test func chatsSavedBeforeTheToolStillOpen() throws {
        let old = #"{"id":"6F1B2C52-6F0C-4B39-9C0B-0C8C8B1D7B11","title":"t","createdAt":1,"updatedAt":2,"systemPrompt":"s","effort":"low","contextUsed":3,"messages":[{"id":"6F1B2C52-6F0C-4B39-9C0B-0C8C8B1D7B12","role":"assistant","text":"x","attachments":[],"reasoning":"r","interrupted":false,"truncated":false}]}"#
        let c = try JSONDecoder().decode(Conversation.self, from: Data(old.utf8))
        #expect(c.project == nil && c.messages[0].toolCalls == nil && c.wireMessages()[1].reasoning == "")
    }

    @Test func showsHiddenCharacters() {
        #expect(VisibleText.of("echo è 🙂\n\tls") == "echo è 🙂\n\tls")
        #expect(VisibleText.of("a\u{202E}b\rc\u{200B}") == "a⟨U+202E⟩b⟨U+D⟩c⟨U+200B⟩")
    }

    @Test func projectNames() {
        for ok in ["a", "site-2026"] { #expect(ProjectName.isValid(ok)) }
        for bad in ["", "-a", "../x", "a b", "A", "a;b", "a\n", String(repeating: "a", count: 41)] { #expect(!ProjectName.isValid(bad), "\(bad)") }
    }
}

/// A stand-in for limactl. It records what it is asked and never runs it.
@Suite struct WorkshopTests {
    static let fake = #"""
        #!/bin/bash
        d=$(dirname "$0")
        if [ "$1" = list ]; then cat "$d/list"; exit; fi
        case "$*" in
            *"bash -s gone") cat > "$d/deleted"; echo "The workshop cannot be removed"; exit $(cat "$d/check") ;;
            *"bash -s test"*) cat >/dev/null; [ -s "$d/check" ] && exit $(cat "$d/check"); echo "/home/u/projects/${@: -2:1}" ;;
            *"systemctl stop"*) touch "$d/stopped" ;;
            *systemd-run*) printf '%s\0' "$@" > "$d/args"; cat > "$d/stdin"; cat "$d/out"
                if [ -e "$d/hang" ]; then while [ ! -e "$d/stopped" ]; do sleep .05; done; exit 0; fi; exit 7 ;;
        esac
        """#

    private func make(timeout: Duration = .seconds(20), list: String = "dwarfshell-linux Running 0") throws -> (Workshop, URL) {
        let d = try temporary()
        try executable(Self.fake, d.appending(path: "limactl"))
        for (n, t) in ["list": list, "out": "hello\n", "check.sh": "#", "check": ""] {
            try t.write(to: d.appending(path: n), atomically: true, encoding: .utf8)
        }
        for f in Workshop.versionedFiles { try "x".write(to: d.appending(path: f), atomically: true, encoding: .utf8) }
        return (Workshop(limactl: d.appending(path: "limactl").path, scripts: d, timeout: timeout), d)
    }

    @Test func commandTravelsOnlyOnStdin() async throws {
        let (w, d) = try make()
        let command = "echo \"a 'b'\"; $(rm -rf x) `y`\ncat <<'EOF'\nè $HOME\nEOF"
        let r = await w.run(command, in: "test", limit: 9000)
        #expect(r == CommandResult(outcome: .finished, exitCode: 7, output: "hello\n"))
        #expect(try String(contentsOf: d.appending(path: "stdin"), encoding: .utf8) == command)
        let args = try String(contentsOf: d.appending(path: "args"), encoding: .utf8)
        #expect(args.contains("--start=false") && args.contains("--working-directory=/project") && !args.contains("rm -rf"))
    }

    @Test func offMeansNothingRuns() async throws {
        for (list, check, word) in [("dwarfshell-linux Stopped 0", "", "is off"), ("lab2 Running 1", "", "not exist"), ("dwarfshell-linux Running 1", "", "folders of the Mac"),
                                    ("dwarfshell-linux Running 0", "21", "isolate"), ("dwarfshell-linux Running 0", "22", "prepared"), ("dwarfshell-linux Running 0", "23", "is off")] {
            let (w, d) = try make(list: list)
            try check.write(to: d.appending(path: "check"), atomically: true, encoding: .utf8)
            let r = await w.run("ls", in: "test", limit: 9000)
            #expect(r.outcome == .notRun && r.output.contains(word), "\(r.output)")
            #expect(!FileManager.default.fileExists(atPath: d.appending(path: "stdin").path))
        }
    }

    @MainActor @Test func theStatusTellsFaultsFromRest() async throws {
        // What Lima and the VM say, then: the VM, the project, faults with and without projects.
        let cases: [(String, String, VMState, ProjectHealth?, Int, Int)] = [
            ("dwarfshell-linux Running 0", "", .on, .ready, 0, 0), ("dwarfshell-linux Stopped 0", "", .off, nil, 0, 0),
            ("lab2 Running 0", "", .missing, nil, 1, 0), ("dwarfshell-linux Running 1", "", .exposed, nil, 1, 1),
            ("dwarfshell-linux Running 0", "21", .on, .networkOpen, 1, 1), ("dwarfshell-linux Running 0", "22", .on, .notPrepared, 0, 0),
            ("dwarfshell-linux Running 0", "23", .on, .stopped, 0, 0), ("dwarfshell-linux Running 0", "24", .on, .noGuardian, 1, 1),
            ("dwarfshell-linux Running 0", "25", .on, .outdated, 0, 0), ("dwarfshell-linux Running 0", "9", .on, .noAnswer, 1, 1),
        ]
        for (list, check, vm, project, needed, not) in cases {
            let (w, d) = try make(list: list)
            try check.write(to: d.appending(path: "check"), atomically: true, encoding: .utf8)
            let h = HealthMonitor(w)
            #expect(h.vm == nil && h.faults(needed: true) == 0)
            await h.check(["test"])
            #expect(h.vm == vm && h.projects["test"] == project, "\(list) \(check)")
            #expect(h.faults(needed: true) == needed && h.faults(needed: false) == not, "\(list) \(check)")
            #expect(!h.isChecking && !FileManager.default.fileExists(atPath: d.appending(path: "stdin").path))
        }
        let none = HealthMonitor(Workshop(limactl: "/nowhere/limactl", scripts: URL(filePath: "/")))
        await none.check(["test"])
        #expect(none.vm == .noLima && none.faults(needed: true) == 1 && none.faults(needed: false) == 0)
    }

    @Test func theSummaryCarriesNoTextOfTheUser() {
        let s = HealthSummary.text(app: "1", system: .init(majorVersion: 27, minorVersion: 3, patchVersion: 0), setup: SetupStatus(),
                                   server: .failed("/Users/me/secret"), vm: .on, projects: [.ready, .ready, .stopped], phones: 1)
        #expect(!s.contains("secret") && s.contains("failed") && s.contains("Projects: 1 stopped, 2 ready"))
    }

    @Test func deletesOnlyWithTheVMOn() async throws {
        func delete(_ project: String, list: String = "dwarfshell-linux Running 0", status: String = "0") async throws -> (String?, Bool) {
            let (w, d) = try make(list: list)
            try status.write(to: d.appending(path: "check"), atomically: true, encoding: .utf8)
            try "THE SCRIPT".write(to: d.appending(path: "delete-project.sh"), atomically: true, encoding: .utf8)
            var problem: String?
            do { try await w.delete(project) } catch { problem = error.localizedDescription }
            return (problem, (try? String(contentsOf: d.appending(path: "deleted"), encoding: .utf8)) == "THE SCRIPT")
        }
        #expect(try await delete("gone") == (nil, true))
        let failed = try await delete("gone", status: "4")
        #expect(failed.0?.contains("cannot be removed") == true && failed.1)
        // No VM, nothing to delete.
        #expect(try await delete("gone", list: "lab2 Running 0") == (nil, false))
        for (p, list) in [("gone", "dwarfshell-linux Stopped 0"), ("gone", "dwarfshell-linux Running 1"), ("../x", "dwarfshell-linux Running 0"), ("", "dwarfshell-linux Running 0")] {
            let r = try await delete(p, list: list)
            #expect(r.0 != nil && !r.1, "\(p) \(list)")
        }
    }

    @Test(.timeLimit(.minutes(1))) func timeoutAndStop() async throws {
        let (w, d) = try make(timeout: .milliseconds(400))
        try Data().write(to: d.appending(path: "hang"))
        let r = await w.run("sleep 99", in: "test", limit: 9000)
        #expect(r.outcome == .timedOut && r.stopConfirmed && r.output == "hello\n")

        let (w2, d2) = try make()
        try Data().write(to: d2.appending(path: "hang"))
        let t = Task { await w2.run("sleep 99", in: "test", limit: 9000) }
        while !FileManager.default.fileExists(atPath: d2.appending(path: "stdin").path) { try await Task.sleep(for: .milliseconds(20)) }
        t.cancel()
        let s = await t.value
        #expect(s.outcome == .stopped && s.stopConfirmed)
        #expect(FileManager.default.fileExists(atPath: d2.appending(path: "stopped").path))
    }

    @Test(.timeLimit(.minutes(1))) @MainActor func theVMIsPreparedWithoutAProject() async throws {
        for (end, step) in [("", WorkshopSetup.VMStep.idle), ("echo broken; exit 3", .failed("Preparation failed. broken"))] {
            let (w, d) = try make()
            try executable("#!/bin/bash\nd=$(dirname \"$0\"); echo \"$#\" > \"$d/prepared\"; echo '==> Step'\n\(end)\n", d.appending(path: "prepare-environment.sh"))
            let s = WorkshopSetup(w)
            s.prepareVM { try await w.prepareVM(progress: $0) }
            #expect(s.isPreparing)
            for _ in 0..<300 where s.isPreparing { try await Task.sleep(for: .milliseconds(20)) }
            #expect(s.vm == step)
            // Only the name of the VM: no project is prepared.
            #expect(try String(contentsOf: d.appending(path: "prepared"), encoding: .utf8) == "1\n")
        }
    }

    @Test(.timeLimit(.minutes(1))) @MainActor func newProjectsPrepareThemselvesUnlessTheVMIsMissing() async throws {
        for (list, prepared) in [("dwarfshell-linux Running 0", true), ("lab2 Running 1", false)] {
            let (w, d) = try make(list: list)
            try "22".write(to: d.appending(path: "check"), atomically: true, encoding: .utf8)
            try executable("#!/bin/bash\nd=$(dirname \"$0\"); echo \"$1 $2\" > \"$d/prepared\"; echo '==> Step'; : > \"$d/check\"\n",
                           d.appending(path: "prepare-environment.sh"))
            let s = WorkshopSetup(w)
            await s.prepareNew("test")
            for _ in 0..<300 where s.isPreparing { try await Task.sleep(for: .milliseconds(20)) }
            #expect(FileManager.default.fileExists(atPath: d.appending(path: "prepared").path) == prepared)
            if prepared { #expect(s.state("test") == .ready) }
            else { #expect(s.state("test") == .missingVM("The virtual machine dwarfshell-linux does not exist yet")) }
        }
    }

    /// Projects made one right after the other wait for their turn.
    @Test(.timeLimit(.minutes(1))) @MainActor func preparationsFollowOneAnother() async throws {
        let (w, d) = try make()
        try executable("""
            #!/bin/bash
            cd "$(dirname "$0")"; mkdir busy || { echo "together" >> order; exit 1; }
            sleep .15; echo "$2" >> order; rmdir busy; [ "$2" != test2 ]
            """, d.appending(path: "prepare-environment.sh"))
        let s = WorkshopSetup(w)
        for p in ["test", "test2", "test3", "test"] { s.prepare(p) }
        #expect(s.state("test2") == .queued && s.state("test3") == .queued)
        for _ in 0..<500 where s.isPreparing { try await Task.sleep(for: .milliseconds(20)) }
        #expect(try String(contentsOf: d.appending(path: "order"), encoding: .utf8) == "test\ntest2\ntest3\n")
        // One that fails does not stop the next.
        #expect(s.state("test") == .ready && s.state("test3") == .ready && s.fresh == ["test", "test3"])
        if case .off = s.state("test2") {} else { Issue.record("\(s.state("test2"))") }
    }

    /// An update of the app reaches a project that was ready, without a click.
    @Test(.timeLimit(.minutes(1))) @MainActor func outdatedProjectsPrepareThemselves() async throws {
        let (w, d) = try make()
        try "25".write(to: d.appending(path: "check"), atomically: true, encoding: .utf8)
        try executable("#!/bin/bash\n: > \"$(dirname \"$0\")/check\"\n", d.appending(path: "prepare-environment.sh"))
        let s = WorkshopSetup(w)
        await s.refresh("test")
        for _ in 0..<300 where s.isPreparing { try await Task.sleep(for: .milliseconds(20)) }
        #expect(s.state("test") == .ready)
    }

    @Test func longOutputKeepsBothEnds() async throws {
        let (w, d) = try make()
        try ("START" + String(repeating: "è", count: 500_000) + "END").write(to: d.appending(path: "out"), atomically: true, encoding: .utf8)
        let r = await w.run("x", in: "test", limit: 3000)
        #expect(r.output.hasPrefix("START") && r.output.hasSuffix("END") && r.output.contains("bytes omitted"))
        #expect(r.output.utf8.count < 3100)
    }
}

private final class FakeRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var ran: [String] = []
    let result: CommandResult
    let hangs: Bool
    init(_ r: CommandResult = CommandResult(outcome: .finished, exitCode: 0, output: "ok"), hangs: Bool = false) { result = r; self.hangs = hangs }
    var commands: [String] { lock.withLock { ran } }
    private var copies = 0
    var copied: Int { lock.withLock { copies } }
    var snapshotProblem: String?

    func snapshot(_: String) async throws -> String {
        lock.withLock { copies += 1 }
        if let snapshotProblem { throw Problem(snapshotProblem) }
        return "copy"
    }
    func restore(_ s: String, in _: String) async throws -> String { lock.withLock { ran.append("restore " + s) }; return "before" }
    func changes(since s: String, in _: String) async throws -> FileChanges { FileChanges(listed: [FileChange(path: "from " + s, kind: .added, bytes: 1)], others: 0) }
    func check(_: String) async throws {}
    func run(_ j: CommandJob, question _: SiteQuestion?) async -> CommandResult {
        lock.withLock { ran.append(j.command) }
        guard hangs else { return result }
        while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
        return CommandResult(outcome: .stopped, output: "")
    }
}

/// The whole path against a stand-in server that asks for commands.
@MainActor @Suite struct ToolTurnTests {
    /// "two" asks for two commands at once; otherwise one, then an answer that
    /// repeats the last result. Requests without a result for a call are refused.
    static let fake = #"""
        #!/usr/bin/python3
        import http.server, json, sys
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_GET(self):
                self.send_response(200); self.end_headers()
                self.wfile.write(b'{"data":[{"context_length":32768}]}')
            def do_POST(self):
                b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                m = b["messages"]; last = m[-1]; summary = "compaction" in last["content"]
                want = [c["id"] for x in m for c in x.get("tool_calls", [])]
                got = [x["tool_call_id"] for x in m if x["role"] == "tool"]
                ok = want == got and "tools" in b and all(x.get("reasoning_content") for x in m if x["role"] == "assistant" and x.get("tool_calls"))
                self.send_response(200 if ok else 400); self.end_headers()
                if not ok: self.wfile.write(b'{"error":{"message":"invalid history"}}'); return
                def out(o): self.wfile.write(b"data: " + json.dumps(o).encode() + b"\n\n")
                def d(**k): out({"choices": [{"delta": k, "finish_reason": None}]})
                fin = "stop"; d(reasoning_content="thinking")
                if summary: d(content="SUMMARY")
                elif last["role"] == "user" and "summary" not in last["content"]:
                    fin = "length" if "truncate" in last["content"] else "tool_calls"
                    for i in range(2 if "two" in last["content"] else 1):
                        d(tool_calls=[{"index": i, "id": "c%d-%d" % (len(m), i), "function": {"name": "run_in_workshop", "arguments": json.dumps({"command": "cmd%d" % i})}}])
                elif "loop" in last["content"] and "stuck repeating" not in last["content"]:
                    try:
                        while True: d(reasoning_content="Wait, let me start over. ")
                    except OSError: return
                elif "nothing" in last["content"] and "came out empty" not in last["content"]: pass
                else: d(content="read: " + last["content"])
                out({"choices": [{"delta": {}, "finish_reason": fin}]})
                used = 28000 if "full" in last["content"] else 50
                out({"choices": [], "usage": {"prompt_tokens": used, "completion_tokens": 5}})
                self.wfile.write(b"data: [DONE]\n\n")
        port = int(sys.argv[sys.argv.index("--port") + 1])
        s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H); s.daemon_threads = True
        print("x: listening on http://127.0.0.1", file=sys.stderr, flush=True)
        s.serve_forever()
        """#

    private func start(_ runner: any CommandRunner, _ text: String, folder: String? = nil) throws -> (ChatEngine, UUID, ConversationStore) {
        let dir = try temporary()
        try executable(Self.fake, dir.appending(path: "ds4-server"))
        let store = try ConversationStore(folder: dir.appending(path: "c"))
        let e = ChatEngine(store: store, runner: runner)
        e.scripted.lightFolder = { _ in folder }
        let id = e.newConversation(effort: .low)
        e.setProject("test", for: id)
        e.send(text, to: id)
        e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))
        return (e, id, store)
    }

    private func until(_ f: () -> Bool) async throws {
        for _ in 0..<600 where !f() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(f())
    }

    private func idle(_ e: ChatEngine) -> Bool { e.queue.isEmpty && e.activity == .idle }

    /// The whole path of a light project: real commands, in a fence on this Mac.
    @Test(.timeLimit(.minutes(1))) func lightProjectsRunOnTheMac() async throws {
        let p = try LightPlace(), light = LightMode(support: p.root.appending(path: "support"), caches: p.root.appending(path: "caches"))
        light.set(p.folder, for: "test")
        let places = Places(workshop: Workshop(limactl: "/usr/bin/false", scripts: p.root), light: light)
        let (e, id, store) = try start(places, "go", folder: p.folder)
        #expect(e.conversation(id)?.isLight == true && e.conversation(id)!.systemPrompt.contains(p.folder) && !e.conversation(id)!.systemPrompt.contains("Ubuntu"))
        try await until { e.proposal?.conversation == id && e.activity == .confirming }
        // An iPhone of version 0.1 would say that it does not run on the Mac.
        #expect(e.question != nil && e.remoteQuestion == nil)
        e.approve(e.proposal!.id)
        try await until { idle(e) && e.conversation(id)?.messages.first?.changes != nil }
        let m = e.conversation(id)!.messages
        try #require(m.count == 4)
        #expect(m[2].record?.outcome == .finished && m[2].record?.exitCode == 127 && m[3].text.contains("cmd0: command not found"), "\(m[3].text)")
        #expect(m[0].snapshot != nil && e.alert == nil)
        #expect(try store.load().conversations.first { $0.id == id }?.isLight == true)
        e.moveFolder(of: "test", from: p.folder, to: "/new")
        #expect(e.conversation(id)!.systemPrompt.contains("in the folder /new, which"))
        await e.shutdown()
    }

    @Test func eachProjectGoesToItsPlace() async throws {
        let p = try LightPlace(), light = LightMode(support: p.root.appending(path: "support"), caches: p.root.appending(path: "caches"))
        light.set(p.folder, for: "light")
        let places = Places(workshop: Workshop(limactl: "/usr/bin/false", scripts: p.root), light: light), setup = WorkshopSetup(places)
        await setup.refresh("light"); await setup.refresh("other")
        #expect(setup.state("light") == .ready && setup.state("other") != .ready && places.needsVM("other") && !places.needsVM("light"))
        #expect(await places.run(CommandJob("echo hi", in: "other", limit: 100), question: nil).outcome == .notRun)
        // More space for the VM does not concern it.
        try await setup.hold { #expect(setup.state("light") == .ready) }
        // A phone can take a site away, not give one nor open the web.
        _ = try await places.add("example.org", in: "light")
        #expect(try await places.change(.web(.read), in: "light") == .refused)
        #expect(try await places.change(.allow("example.net"), in: "light") == .refused)
        #expect(try await places.change(.remove("example.org"), in: "light") == nil)
        #expect(try await places.web(in: "light").sites.isEmpty)
        let saved = try JSONDecoder().decode(ProjectSettings.self, from: JSONEncoder().encode(ProjectSettings.light("/x")))
        #expect(saved.lightFolder == "/x" && saved.confirmsEverything)
    }

    @Test(.timeLimit(.minutes(1))) func notesTheFilesOfEachRequest() async throws {
        let (e, id, store) = try start(FakeRunner(), "go")
        e.scripted.confirmsEverything = { _ in false }
        try await until { idle(e) && e.conversation(id)?.messages.first?.changes != nil }
        #expect(e.conversation(id)?.messages.first?.changes?.listed.map(\.path) == ["from copy"])
        #expect(try store.load().conversations.first?.messages.first?.changes != nil)
        e.restore("copy", project: "test", from: id)
        try await until { idle(e) }
        #expect(e.conversation(id)?.messages.first?.changes?.undone == true)
    }

    @Test(.timeLimit(.minutes(1))) func tellsAboutAnswersNotAboutStops() async throws {
        let (e, id, _) = try start(FakeRunner(), "go")
        var answered: [UUID] = []
        e.onAnswer = { answered.append($0) }
        try await until { e.waitsForUser }
        #expect(answered.isEmpty)
        let asked = e.question
        #expect(asked?.conversation == id)
        e.approve(e.proposal!.id)
        try await until { idle(e) }
        #expect(answered == [id] && !e.waitsForUser && e.question == nil)
        e.send("go", to: id)
        try await until { e.waitsForUser }
        #expect(e.question != nil && e.question != asked)
        e.stop()
        try await until { idle(e) }
        #expect(answered == [id])
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func runsOnlyAfterApproval() async throws {
        let r = FakeRunner()
        let (e, id, store) = try start(r, "go")
        try await until { e.proposal != nil }
        try await Task.sleep(for: .milliseconds(200))
        #expect(r.commands.isEmpty && e.activity == .confirming && e.proposal?.command == "cmd0")
        e.approve(UUID())  // a stale click
        #expect(e.activity == .confirming && r.commands.isEmpty)
        e.approve(e.proposal!.id)
        try await until { idle(e) }
        let m = e.conversation(id)!.messages
        #expect(r.commands == ["cmd0"] && m.map(\.role) == [.user, .assistant, .tool, .assistant])
        #expect(m[3].text == "read: exit code: 0\noutput:\nok" && m[2].record?.outcome == .finished && e.proposal == nil)
        #expect(try store.load().conversations.first?.messages == m)
        #expect(e.conversation(id)!.systemPrompt.contains("run_in_workshop"))
        #expect(e.conversation(id)!.systemPrompt.contains("only through a gatekeeper"))
        #expect(e.canRegenerate(id))
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func refusalRunsNothing() async throws {
        let r = FakeRunner()
        let (e, id, _) = try start(r, "two")
        try await until { e.proposal != nil }
        e.refuse(e.proposal!.id)
        try await until { idle(e) }
        let m = e.conversation(id)!.messages
        #expect(r.commands.isEmpty && m.compactMap(\.record).map(\.outcome) == [.refused, .notRun])
        #expect(m.last?.error == nil && m.last?.text.isEmpty == false)
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func stopWhileAskingAndWhileRunning() async throws {
        let r = FakeRunner(hangs: true)
        let (e, id, _) = try start(r, "go")
        try await until { e.proposal != nil }
        e.stop()
        try await until { idle(e) }
        #expect(r.commands.isEmpty && e.conversation(id)!.messages.last?.interrupted == true)
        e.send("again", to: id)
        try await until { e.proposal != nil }
        e.approve(e.proposal!.id)
        try await until { e.activity == .running && r.commands.count == 1 }
        e.stop()
        try await until { idle(e) }
        #expect(e.conversation(id)!.messages.compactMap(\.record).map(\.outcome) == [.notRun, .stopped])
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func freeCommandsAreCopiedFirstAndCanBeUndone() async throws {
        let r = FakeRunner()
        let (e, id, _) = try start(r, "two")
        e.scripted.confirmsEverything = { _ in false }
        try await until { idle(e) && !r.commands.isEmpty }
        #expect(r.commands == ["cmd0", "cmd1"] && r.copied == 1)
        #expect(e.conversation(id)!.messages[0].snapshot == "copy")
        e.restore("copy", project: "test", from: id)
        try await until { idle(e) }
        #expect(r.commands.last == "restore copy" && e.conversation(id)!.pendingNote != nil)
        e.alert = nil
        e.send("summary", to: id)
        try await until { idle(e) && e.queue.isEmpty }
        let m = e.conversation(id)!.messages.last { $0.role == .user }!
        #expect(m.wireText.contains("earlier copy") && e.conversation(id)!.pendingNote == nil)
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func asksAfterTheChosenNumberOfCommands() async throws {
        let r = FakeRunner()
        let (e, _, _) = try start(r, "two")
        e.scripted.confirmsEverything = { _ in false }
        e.commandsPerRequest = 1
        try await until { e.activity == .confirming }
        #expect(r.commands == ["cmd0"] && e.proposal?.warning != nil)
        e.approve(e.proposal!.id)
        try await until { idle(e) }
        #expect(r.commands == ["cmd0", "cmd1"])
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func nothingRunsUntilTheSettingsApply() async throws {
        let r = FakeRunner()
        let (e, id, _) = try start(r, "go")
        e.scripted.confirmsEverything = { _ in false }
        e.scripted.keys = { _ in throw Problem("Cannot do it") }
        try await until { idle(e) }
        #expect(r.commands.isEmpty && e.conversation(id)!.messages.last?.error?.contains("Cannot do it") == true)
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func withoutACopyTheAppAsks() async throws {
        let r = FakeRunner()
        r.snapshotProblem = "Disk full"
        let (e, _, _) = try start(r, "go")
        e.scripted.confirmsEverything = { _ in false }
        try await until { e.activity == .confirming }
        #expect(r.commands.isEmpty && e.proposal?.warning?.contains("Disk full") == true)
        e.refuse(e.proposal!.id)
        try await until { idle(e) }
        #expect(r.commands.isEmpty)
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func siteQuestions() async throws {
        let r = AskingRunner()
        let (e, id, _) = try start(r, "go")
        try await until { e.proposal != nil }
        #expect(e.siteRequests.isEmpty)
        e.approve(e.proposal!.id)
        try await until { e.siteRequests.first?.host == "a.com" }
        // An answer to another question changes nothing.
        e.answer("test send a.com", .always)
        #expect(e.siteRequests.count == 1 && r.answers.isEmpty)
        e.answer(e.siteRequests[0].id, .once)
        try await until { e.siteRequests.first?.host == "b.com" }
        e.stop()
        try await until { idle(e) }
        #expect(r.answers == [.once, nil] && e.siteRequests.isEmpty)
        #expect(e.conversation(id)!.messages.compactMap(\.record).map(\.outcome) == [.stopped])
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func saysWhenThePermissionCameTooLate() async throws {
        let (e, id, _) = try start(HastyRunner(), "go")
        e.scripted.confirmsEverything = { _ in false }
        try await until { e.conversation(id)!.messages.contains { $0.record != nil } }
        let m = e.conversation(id)!.messages.first { $0.record != nil }!
        #expect(m.record?.unanswered == ["late.com"] && m.text.contains("still asking the user about late.com") && m.text.contains("exit code: 28"))
        e.stop()
        try await until { idle(e) }
        #expect(e.siteRequests.isEmpty)
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func workshopOffEndsTheTurn() async throws {
        let r = FakeRunner(CommandResult(outcome: .notRun, output: "The VM is off"))
        let (e, id, _) = try start(r, "two")
        try await until { e.proposal != nil }
        e.approve(e.proposal!.id)
        try await until { idle(e) }
        let m = e.conversation(id)!.messages
        #expect(r.commands == ["cmd0"] && m.last?.error?.contains("The VM is off") == true)
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func truncatedCallsAreNeverProposed() async throws {
        let r = FakeRunner()
        let (e, id, _) = try start(r, "truncate")
        try await until { idle(e) && e.conversation(id)!.messages.count == 2 }
        #expect(e.proposal == nil && e.conversation(id)!.messages[1].toolCalls == nil && e.conversation(id)!.messages[1].truncated)
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func anEmptyReplyAfterACommandIsAskedAgain() async throws {
        let r = FakeRunner(CommandResult(outcome: .finished, exitCode: 0, output: "nothing"))
        let (e, id, _) = try start(r, "go")
        try await until { e.proposal != nil }
        e.approve(e.proposal!.id)
        try await until { idle(e) }
        let m = e.conversation(id)!.messages
        #expect(r.commands == ["cmd0"] && m.count == 4 && m[2].note == ReplyReader.emptyNote)
        #expect(m[3].error == nil && m[3].text.hasPrefix("read:"))
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func leavesALoopAfterACommand() async throws {
        let r = FakeRunner(CommandResult(outcome: .finished, exitCode: 0, output: "loop"))
        let (e, id, _) = try start(r, "go")
        try await until { e.proposal != nil }
        e.approve(e.proposal!.id)
        try await until { idle(e) }
        let m = e.conversation(id)!.messages
        #expect(r.commands == ["cmd0"] && m.count == 4 && m[2].note == LoopDetector.note && m[3].error == nil)
        #expect(m[3].text.hasPrefix("read:") && m[3].reasoning == "thinking")
        await e.shutdown()
    }

    @Test(.timeLimit(.minutes(1))) func compactsBetweenCommandAndReply() async throws {
        let r = FakeRunner()
        let (e, id, store) = try start(r, "full")
        try await until { e.proposal != nil }
        e.approve(e.proposal!.id)
        try await until { idle(e) }
        let c = e.conversation(id)!
        #expect(e.alert == nil && c.compaction?.summary == "SUMMARY")
        #expect(c.messages.last?.error == nil && c.messages.last?.text.hasPrefix("read:") == true)
        #expect(try store.load().conversations.first?.compaction == c.compaction)
        await e.shutdown()
    }

    /// A request that was stopped, then a new one that no longer fits: the old one comes back as not finished, the new one as it is.
    @Test(.timeLimit(.minutes(1))) func aStoppedRequestDoesNotTakeThePlaceOfTheNext() async throws {
        let r = FakeRunner()
        let (e, id, _) = try start(r, "The full list. " + String(repeating: "word ", count: 4200))
        try await until { e.proposal != nil }
        e.stop()
        try await until { idle(e) }
        #expect(e.conversation(id)?.compaction == nil)
        e.send("Something else", to: id)
        try await until { e.proposal != nil }
        let c = e.conversation(id)!, sent = c.wireMessages(), k = try #require(c.compaction)
        #expect(k.request?.hasPrefix("The full list. word") == true)
        #expect(sent[1].text.contains("was not finished yet") && sent[1].text.contains("If the user asks for something else after it, that comes first."))
        #expect(sent[2].role == "user" && sent[2].text.hasPrefix("Something else"))
        e.stop()
        try await until { idle(e) }
        await e.shutdown()
    }

    /// To "full" the model answers that the chat is nearly full, so a summary follows each command, and the request has to last through all of them.
    @Test(.timeLimit(.minutes(1))) func aLongRequestKeepsItsWordsThroughEverySummary() async throws {
        let r = FakeRunner()
        // Too long to stay among the latest messages, so what comes back is its start and its end.
        let asked = "The full list: 5 a page, not 6. " + String(repeating: "word ", count: 4200) + "And in Italian."
        let (e, id, store) = try start(r, asked)
        var dates: Set<Date> = []
        for _ in 0..<2 {
            try await until { e.proposal != nil }
            let p = try #require(e.proposal?.id)
            e.approve(p)
            try await until { e.proposal != nil && e.proposal?.id != p }
            let c = e.conversation(id)!, k = try #require(c.compaction)
            dates.insert(try #require(k.date))
            #expect(k.request?.hasPrefix("The full list: 5 a page, not 6. word") == true && k.request?.hasSuffix("word And in Italian.") == true && k.summary == "SUMMARY" && k.tailStart > 0)
            #expect(c.wireMessages()[1].text == Compactor.wrap("SUMMARY", request: k.request))
            #expect(try store.load().conversations.first?.compaction == k)
        }
        #expect(dates.count == 2 && e.alert == nil)
        e.stop()
        try await until { idle(e) }
        await e.shutdown()
    }
}
