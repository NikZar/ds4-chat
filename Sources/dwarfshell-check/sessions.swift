import DwarfshellCore
import Foundation

/// Real workshop, no model.
@MainActor func checkSessions(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    final class Said: @unchecked Sendable {
        private let lock = NSLock(); private var data = Data()
        func add(_ d: Data) { lock.withLock { data.append(d) } }
        var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
    }
    let said = Said(), mark = "8\(Int.random(in: 1000...9999))"
    func left() async -> String { await w.run("ps -eo args | grep -E '[s]leep \(mark)|[h]ttp.server 4871' ; true", in: project, limit: 900).output }
    do {
        let s = try await w.startSession(CommandJob("setsid nohup sleep \(mark) >/dev/null 2>&1 & mkdir -p /tmp/ds4check; echo HELLO > /tmp/ds4check/page; cd /tmp/ds4check; exec python3 -u -m http.server 4871", in: project, limit: 900)) { said.add($0) }
        var page = ""
        for _ in 0..<10 where !page.contains("HELLO") { page = await w.run("sleep 0.5; curl -sS -m 5 http://localhost:4871/page", in: project, limit: 900).output }
        check("a session answers to later commands", page == "HELLO\n", page)
        _ = try await w.snapshot(project)
        check("it stays on after a copy", !s.ended, "")
        check("its output arrives", said.text.contains("GET /page"), said.text)
        check("it does not keep the VM busy", await Workshop.isQuiet(within: .seconds(2)), "")
        let ok = await s.stop(), rest = await left()
        check("a session ends with all it started", ok && s.ended && rest.isEmpty, rest)
        let t = try await w.startSession(CommandJob("echo no; exit 4", in: project, limit: 900)) { said.add($0) }
        for _ in 0..<100 where !t.ended { try? await Task.sleep(for: .milliseconds(50)) }
        check("one that ends tells how", t.exitCode == 4, "\(t.exitCode ?? -1)")
        _ = await t.stop()
    } catch { check("sessions", false, error.localizedDescription) }
}

/// Real model, in a light project.
@MainActor func checkLightSessions(_ e: ChatEngine, _ folder: URL, _ ask: @MainActor (String) async -> [Message], _ check: @MainActor (String, Bool, String) -> Void) async {
    try? Data("<h1>Aurora</h1>".utf8).write(to: folder.appending(path: "index.html"))
    var m = await ask("Keep a small web server on for this folder while I work, and give me its address.")
    let on = e.sessions.on("light")
    check("starts a session", on.count == 1, m.last!.text)
    guard let s = on.first, let port = s.port else { return }
    print("     \(s.name): \(s.command)\n     \(e.sessions.output(s.id).prefix(300))")
    let page = (try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/")!).0).map { String(decoding: $0, as: UTF8.self) } ?? ""
    check("the browser of the Mac reaches it", page.contains("Aurora"), page)
    check("gives the address", m.last!.text.contains("\(port)"), m.last!.text)
    m = await ask("Is the server still on? Tell me the last page somebody asked for.")
    check("reads it", e.sessions.on("light").count == 1 && m.contains { $0.record?.session?.action == .read }, m.last!.text)
    m = await ask("Good, I am done with the server.")
    check("stops it", e.sessions.on("light").isEmpty && e.sessions.of("light").last?.end == .byAgent, m.last!.text)
}

/// Real model and real workshop. It leaves nothing in the project.
@MainActor func checkSessionTurns(_ e: ChatEngine, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    let id = e.newConversation(effort: .low)
    e.setProject(project, for: id)
    e.confirmsEverything = { _ in false }
    func ask(_ t: String) async -> [Message] {
        let before = e.conversation(id)!.messages.count, end = Date().addingTimeInterval(120)
        e.send(t, to: id)
        while Date() < end, !(e.activity == .idle && e.queue.isEmpty) {
            for r in e.siteRequests { e.answer(r.id, .no) }
            if e.activity == .confirming, let p = e.proposal { e.approve(p.id) }
            try? await Task.sleep(for: .milliseconds(50))
        }
        let new = Array(e.conversation(id)!.messages.dropFirst(before))
        for m in new { if let r = m.record { print("     \(r.session.map { "[\($0.action.rawValue)] " } ?? "$ ")\(r.command.replacing("\n", with: " ⏎ ").prefix(160)) → \(r.outcome) \(r.exitCode ?? -1)") } }
        return new
    }
    var m = await ask("Make the folder /tmp/ds4check with a page index.html that says Aurora, keep a web server on for it on port 4871, then check with curl that it answers.")
    check("a command goes to the workshop, the server to a session", e.sessions.on(project).count == 1 && m.contains { $0.record?.session == nil && $0.record?.failed == false && $0.text.contains("Aurora") }, m.last!.text)
    m = await ask("Thanks. Stop the server and delete /tmp/ds4check.")
    check("then it stops it", e.sessions.on(project).isEmpty, m.last!.text)
}
