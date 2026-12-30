import DwarfshellCore
import DS4Link
import Foundation

/// A Mac to try the iPhone app with: the real engine and the real connection,
/// but a stand-in for the model and for the commands. Nothing runs.
/// Its port is any free one, as Dwarfshell may be open.
/// It prints a new pairing code whenever the last one is gone, for 30 minutes.
@MainActor func servePhone(_ tmp: URL) async throws {
    let bin = tmp.appending(path: "ds4-server")
    try standIn.write(to: bin, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
    let e = ChatEngine(store: try ConversationStore(folder: tmp.appending(path: "chats")), runner: NothingRuns())
    e.server.start(ServerConfig(folder: tmp, context: 32_768, mtp: false, cache: tmp.appending(path: "kv")))
    let desk = TrialDesk(e), host = RemoteHost(folder: tmp.appending(path: "phones"), port: 0)
    host.start(desk)
    print("Say \"command\", \"site\" or \"long\" from the iPhone.")
    var shown: PairingCode?, events = 0
    for _ in 0..<(30 * 60 * 5) {
        if host.status == .on, !host.isPairing, host.phones.isEmpty { host.beginPairing(name: "Trial Mac") }
        if let c = host.code, c != shown { shown = c; print("CODE \(c.text)") }
        for ev in host.events.dropFirst(events) { print("EVENT \(ev.kind.rawValue) \(ev.phone) \(ev.detail ?? "")") }
        events = host.events.count
        try await Task.sleep(for: .milliseconds(200))
    }
    host.stop()
    await e.shutdown()
}

@MainActor private final class TrialDesk: RemoteDesk {
    let engine: ChatEngine
    private var asksAlways = true, rules = WebRules(mode: .chosen, sites: [Site(host: "example.com", level: .read), Site(host: "api.example.net", level: .send)])
    init(_ e: ChatEngine) { engine = e }
    func remoteSettings(_ project: String) async -> ProjectPage? {
        try? await Task.sleep(for: .milliseconds(400))
        return remoteState().projects.contains { $0.id == project } ? ProjectPage(project, asksEverything: asksAlways, rules: rules) : nil
    }
    func remoteChange(_ c: ProjectChange, in _: String) async -> ChangeProblem? {
        try? await Task.sleep(for: .seconds(1))
        switch c {
        case .asksEverything(let b): asksAlways = b
        case .web(let w): rules.mode = WebMode(rawValue: w.rawValue)!
        case .allow(let h): if h.contains("danger") { return .dangerous }; rules.sites.append(Site(host: h, level: .read))
        case .remove(let h): rules.sites.removeAll { $0.host == h }
        }
        return nil
    }
    func remoteState() -> MacState {
        var s = MacState()
        s.name = "Trial Mac"
        s.newReasoning = .low
        engine.fillRemote(&s)
        s.projects = [.init(id: "site", title: "Portfolio", icon: "jelly:palette", pinned: true), .init(id: "trip", title: "Trip to Lisbon", emoji: "🌊", pinned: true),
                      .init(id: "book", title: "Recipe book", color: "FF602D", icon: "jelly:coffee", pinned: true), .init(id: "data", title: "Data for the talk", pinned: false),
                      .init(id: "shop", title: "Shop", icon: "jelly:shoppingBag", pinned: false)]
        return s
    }
    func remoteQuestion() -> (key: String, question: MacQuestion)? { engine.remoteQuestion }
    func remoteChat(_ id: UUID) -> Conversation? { engine.conversation(id) }
    func remoteLive() -> Live? { engine.remoteLive }
    func remoteAsk(_ text: String, chat: UUID?, project: String?, reasoning: Reasoning?, later: Bool) -> UUID? {
        if let project, !remoteState().projects.contains(where: { $0.id == project }) { return nil }
        if let chat, engine.conversation(chat) == nil { return nil }
        let id = chat ?? engine.newConversation(effort: reasoning.flatMap { Effort(rawValue: $0.rawValue) } ?? .low)
        if chat == nil { engine.setProject(project, for: id) }
        engine.send(text, to: id, later: later)
        return id
    }
    func remoteStop(_ chat: UUID) { engine.stop(chat) }
    func remoteAnswer(_ key: String, allows: Bool, correction: String?) -> Bool {
        guard engine.question?.id == key, let p = engine.proposal else { return false }
        if engine.activity == .confirming { if allows { engine.approve(p.id) } else if let correction { engine.refuse(p.id, correcting: correction) } else { engine.refuse(p.id) } }
        else if let r = engine.siteRequests.first { engine.answer(r.id, allows ? .once : .no) }
        return true
    }
    func remoteUsed() {}
}

private struct NothingRuns: CommandRunner {
    func check(_: String) async throws {}
    func snapshot(_: String) async throws -> String { "copy" }
    func restore(_: String, in _: String) async throws -> String { "copy" }
    func changes(since _: String, in _: String) async throws -> FileChanges { FileChanges(listed: [], others: 0) }
    func web(in _: String) async throws -> WebRules { WebRules() }
    func run(_ j: CommandJob, question: SiteQuestion?) async -> CommandResult {
        if j.command.contains("curl") {
            let a = await question?(SiteRequest(project: j.project, host: "fonts.example.org", level: .read, method: "GET", path: "/css?family=Inter"))
            return CommandResult(outcome: .finished, exitCode: a == .once ? 0 : 22, output: a == .once ? "@font-face { font-family: Inter }" : "Blocked by Dwarfshell")
        }
        try? await Task.sleep(for: .seconds(2))
        return CommandResult(outcome: Task.isCancelled ? .stopped : .finished, exitCode: Task.isCancelled ? nil : 0, output: "index.html\nstyle.css")
    }
}

private let standIn = #"""
    #!/usr/bin/python3
    import http.server, json, sys, time
    class H(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a): pass
        def do_GET(self):
            self.send_response(200); self.end_headers()
            self.wfile.write(b'{"data":[{"context_length":32768}]}')
        def do_POST(self):
            m = json.loads(self.rfile.read(int(self.headers["Content-Length"])))["messages"]
            self.send_response(200); self.end_headers()
            def out(o): self.wfile.write(b"data: " + json.dumps(o).encode() + b"\n\n"); self.wfile.flush()
            def d(**k): out({"choices": [{"delta": k, "finish_reason": None}]})
            t, fin = str(m[-1]["content"]).lower(), "stop"
            def call(c):
                d(tool_calls=[{"index": 0, "id": "c%d" % len(m), "function": {"name": "run_in_workshop", "arguments": json.dumps({"command": c})}}])
            try:
                time.sleep(1)
                if m[-1]["role"] == "user" and "command" in t: call("cd /project && ls -la\n" + "\n".join("echo step %d" % i for i in range(1, 25)) + "\nrm -rf build"); fin = "tool_calls"
                elif m[-1]["role"] == "user" and "site" in t: call("curl -s 'https://fonts.example.org/css?family=Inter'"); fin = "tool_calls"
                else:
                    text = "Here is **what I found**:\n\n- a page, `index.html`\n- a style sheet\n\n```css\nbody { font-family: Inter; }\n```\n\n| File | Size |\n|---|---|\n| index.html | 2 KB |\n"
                    if "long" in t: text = "A long story about a lighthouse. " * 120
                    for w in text.split(" "): d(content=w + " "); time.sleep(.03)
                out({"choices": [{"delta": {}, "finish_reason": fin}]})
                out({"choices": [], "usage": {"prompt_tokens": 50, "completion_tokens": 5}})
                self.wfile.write(b"data: [DONE]\n\n")
            except OSError: pass
    s = http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[sys.argv.index("--port") + 1])), H); s.daemon_threads = True
    print("x: listening on http://127.0.0.1", file=sys.stderr, flush=True)
    s.serve_forever()
    """#
