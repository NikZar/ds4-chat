import os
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
    e.scripted.confirmsEverything = { _ in false }
    func ask(_ t: String) async -> [Message] { await asked(t, id, e) }
    var m = await ask("Make the folder /tmp/ds4check with a page index.html that says Aurora, keep a web server on for it on port 4871, then check with curl that it answers.")
    check("a command goes to the workshop, the server to a session", e.sessions.on(project).count == 1 && m.contains { $0.record?.session == nil && $0.record?.failed == false && $0.text.contains("Aurora") }, m.last!.text)
    m = await ask("Thanks. Stop the server and delete /tmp/ds4check.")
    check("then it stops it", e.sessions.on(project).isEmpty, m.last!.text)
}

/// Real workshop with the browser in it, no model. It leaves nothing in the project.
@MainActor func checkBrowser(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    func run(_ c: String) async -> String { await w.run(c, in: project, limit: 9000).output }
    let page = """
        <!doctype html><title>Aurora</title><script src="https://cdn.example.net/a.js"></script><script src="missing.js"></script>
        <h1>Aurora</h1><label>Name <input id=n></label><button onclick="o.textContent='Hello '+n.value">Greet</button><p id=o></p>
        <div style="position:relative"><button>Under</button><div style="position:absolute;inset:0">veil</div></div>
        <script>throw new Error('early')</script>
        """
    do {
        let before = await run("ls -A /project | sort"), setup = BrowserSetup(w)
        await setup.refresh(project)
        if setup.state(project) != .ready {
            do { _ = try await w.startSession(CommandJob(AgentBrowser.command, in: project, limit: 900)) { _ in }; check("without it, a session is refused", false, "") }
            catch { check("without it, a session is refused", "\(error)".contains("Only the user can add it"), "\(error)") }
            check("the app knows it must ask", await setup.isMissing(project), "")
            // As a yes does. The first time in the VM it downloads the browser.
            let work = Task { try await setup.install(in: project) }
            while !setup.isAdding(project), setup.state(project) == .missing { try? await Task.sleep(for: .milliseconds(5)) }
            var steps: [BrowserSetup.State] = []
            while setup.isAdding(project) {
                if steps.last != setup.state(project) { steps.append(setup.state(project)) }
                try? await Task.sleep(for: .milliseconds(20))
            }
            try await work.value
            check("the button adds it", setup.state(project) == .ready && steps.count > 1, "\(steps) \(setup.state(project))")
        }
        check("off, it says how to start it", await run("browser read").contains("browser serve"), "")
        let site = try await w.startSession(CommandJob("mkdir -p /tmp/ds4check; cd /tmp/ds4check; printf %s '\(page.replacing("'", with: "'\\''"))' > index.html; exec python3 -m http.server 4871 --bind 127.0.0.1", in: project, limit: 900)) { _ in }
        let b = try await w.startSession(CommandJob(AgentBrowser.command, in: project, limit: 900)) { _ in }
        for _ in 0..<60 { if await run("[ -S /tmp/ds4-browser/socket ] && echo on") == "on\n" { break } }
        var t = await run("browser open http://localhost:4871")
        check("opens the page as text", t.contains("[1] textbox \"Name\"") && t.contains("heading \"Aurora\""), t)
        check("says what does not load", t.contains("gets nothing from the Internet: cdn.example.net") && t.contains("Errors: 2"), "")
        t = await run("browser type 1 'Ann Lee' && browser click 2 | tail -5")
        check("types and clicks", t.contains("Hello Ann Lee"), "")
        check("does not click what is covered", await run("browser click 3").contains("another element covers it"), "")
        check("shows errors", await run("browser errors").contains("early"), "")
        t = await run("browser open file:///etc/passwd")
        check("does not open a file", t.contains("only web addresses"), t)
        // From inside the page, where nobody looks at the address first. The guardian is the only one that could answer.
        let g = await run("echo ${http_proxy##*@}").trimmingCharacters(in: .whitespacesAndNewlines)
        t = await run("browser run \"fetch('http://\(g)/', {mode: 'no-cors'}).then(() => 'open', () => 'closed')\"")
        check("a page does not reach the guardian", !g.isEmpty && t == "\"closed\"\n", t)
        let p = await w.browserPicture(in: project)
        check("the picture arrives", p?.address == "http://localhost:4871/" && p?.image.width == 1280 && p?.image.height == 800, "\(p?.address ?? "none")")
        t = await run("cd /project && browser picture ds4check-page.png")
        let saved = await w.read("ds4check-page.png", in: project, limit: 9 << 20).flatMap { PlainPNG($0) }
        check("saves the page as a picture the app can show", t.contains("image: ds4check-page.png") && saved?.width == 1280 && saved?.height == 800, "\(t) \(saved?.height ?? 0)")
        t = await run("cd /tmp && browser picture out.png; browser picture a.jpg; rm -f /tmp/out.png /project/ds4check-page.png")
        check("says when a picture cannot be shown", t.contains("only files of /project") && t.contains("use browser picture page.png"), t)
        _ = await run("browser size phone")
        let small = await w.browserPicture(in: project)
        check("the size of a phone", small?.image.width == 390 && small?.image.height == 844, "\(small?.image.width ?? 0)")
        t = await run("""
            for p in $(pgrep -f 'type=[r]enderer'); do grep -H Seccomp: /proc/$p/status; [ "$(sudo readlink /proc/$p/ns/user)" != "$(readlink /proc/$$/ns/user)" ] && echo apart; done
            """)
        check("Chromium keeps its own fence", t.contains("Seccomp:\t2") && t.contains("apart"), t)
        await checkInternet(w, project, check)
        let ok = await b.stop(), ended = await site.stop()
        check("it ends with its programs", ok && ended, "")
        let last = await w.run(CommandJob("curl -s https://example.com", in: project, limit: 900), question: { _ in .no }).output
        check("when it goes off, its pages close", last.contains("(denied)"), last)
        // With the browser off, who pretends to be one gets a yes for one command, like the others.
        let kinds = OSAllocatedUnfairLock(initialState: [String?]())
        let forged = await w.run(CommandJob("p=${http_proxy#http://}; curl -s -x \"http://${p/:/+browser:}\" -H 'Sec-Fetch-Dest: document' https://example.com", in: project, limit: 900),
                                 question: { r in kinds.withLock { $0.append(r.page) }; return .page }).output
        let later = await w.run(CommandJob("curl -s https://example.com", in: project, limit: 900), question: { _ in .no }).output
        check("nobody opens pages while it is off", forged.contains("Example Domain") && kinds.withLock { $0 } == [nil] && later.contains("(denied)"), later)
        check("nothing is left on", await run("ps -eo args | grep -cE '[c]hrome-headless-shell|[b]rowser serve'") == "0\n", "")
        check("nothing is left in the project", await run("rm -rf /tmp/ds4check; ls -A /project | sort") == before, "")
    } catch { check("browser", false, "\(error)") }
}

/// The browser is on, and so is a site on localhost:4871. Real sites, only read.
@MainActor private func checkInternet(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    /// What it printed, and what the user was asked.
    func run(_ c: String, _ a: SiteRequest.Answer? = .no, after wait: Double = 0) async -> (String, [SiteRequest]) {
        let all = OSAllocatedUnfairLock(initialState: [SiteRequest]())
        let answer: SiteQuestion = { r in
            all.withLock { $0.append(r) }
            try? await Task.sleep(for: .seconds(wait))
            return a
        }
        let q: SiteQuestion? = a == nil ? nil : answer
        var j = CommandJob(c, in: project, limit: 9000)
        j.browserIsOn = true
        let t = await w.run(j, question: q).output
        return (t, all.withLock { $0 })
    }
    func hosts(_ r: [SiteRequest]) -> String { r.map { "\($0.level.rawValue) \($0.host) \($0.page ?? "-")" }.joined(separator: ", ") }

    // Longer than any wait of Chromium, with LONG=1.
    let patience: Double = ProcessInfo.processInfo.environment["LONG"] == nil ? 5 : 45
    var (t, q) = await run("browser open https://example.com", nil)
    check("without anybody to ask, a page stays closed", t.contains("Blocked by Dwarfshell (no answer)"), t)
    (t, q) = await run("browser open https://example.com", .no)
    check("a no keeps it closed", t.contains("(denied)") && !t.contains("Parts not") && hosts(q) == "read example.com example.com", "\(hosts(q)) \(t)")
    // A yes given on the iPhone is for one command.
    (t, q) = await run("browser open https://example.com", .once)
    let first = t; (t, q) = await run("browser reload")
    check("once is for one command", first.contains("Example Domain") && q.count == 1 && t.contains("(denied)"), "\(hosts(q)) \(t)")
    (t, q) = await run("browser open https://www.example.com/", .page, after: patience)
    check("the question names the whole site and waits", t.contains("Example Domain") && hosts(q) == "read example.com www.example.com", "\(hosts(q)) \(t)")
    (t, q) = await run("browser reload; browser open http://example.com")
    check("then it asks no more, and http becomes https", q.isEmpty && t.contains("Address: https://example.com/"), "\(hosts(q)) \(t)")
    (t, q) = await run("browser click 1", .no, after: 5)
    check("a link to another site asks", hosts(q).hasPrefix("read iana.org ") && t.contains("Blocked by Dwarfshell"), "\(hosts(q)) \(t)")
    _ = await run("browser open https://example.com")
    (t, q) = await run("browser run \"location.href = 'http://localhost:4871/'; 1\"; sleep 1; browser read; browser run \"location.href = 'http://127.0.0.1:4871/'; 1\"; sleep 1; browser read")
    check("a page of the Internet does not reach localhost", q.isEmpty && !t.contains("Aurora") && t.components(separatedBy: "address not public").count == 3, "\(hosts(q)) \(t)")
    _ = await run("browser open https://example.com")
    (t, q) = await run("browser run \"Promise.all(['https://www.iana.org/', 'https://example.org/'].map(u => fetch(u, {mode: 'no-cors'}).catch(() => 0))).then(() => fetch('/', {method: 'POST', body: 'x'})).then(r => r.status)\"; browser read")
    check("the parts of a page ask nothing", q.isEmpty && t.hasPrefix("403") && t.contains("Not sent") && t.contains("example.org"), "\(hosts(q)) \(t)")
    (t, q) = await run("browser run \"const f = document.createElement('form'); f.method = 'post'; f.action = '/'; document.body.append(f); f.submit(); 1\"; browser read")
    check("a form asks to send", hosts(q) == "send example.com example.com" && t.contains("Blocked by Dwarfshell"), "\(hosts(q)) \(t)")
    (t, q) = await run("browser ask example.com send")
    check("sending can be asked for", hosts(q) == "send example.com example.com" && t.contains("Not done"), "\(hosts(q)) \(t)")
    // One command, whatever the answer says. Example.com takes no data: it answers 405.
    let post = "browser run \"fetch('/', {method: 'POST', body: 'x'}).then(r => r.status)\""
    (t, q) = await run("browser open https://example.com >/dev/null; browser ask example.com send >/dev/null && \(post)", .page)
    let sent = t; (t, q) = await run(post)
    check("a yes to send is for one command", !sent.contains("403") && !sent.isEmpty && t.hasPrefix("403") && q.isEmpty, "\(sent) \(t)")
    (t, q) = await run("browser run \"fetch('/not-there-ds4').then(r => r.status)\"; browser errors; browser read")
    check("an error of the site is not a refusal", t.contains("/not-there-ds4 (404)") && !t.contains("Parts not"), t)
    (t, q) = await run("browser open https://github.com/mitmproxy/mitmproxy", .page)
    check("a real page asks once", hosts(q) == "read github.com github.com" && t.contains("Parts not loaded") && t.contains("github.githubassets.com") && t.count > 3000, "\(hosts(q)) \(t.count) \(t.prefix(600))")
    (t, q) = await run("browser ask github.githubassets.com && browser reload", .page)
    check("its parts can be asked for", hosts(q) == "read githubassets.com github.githubassets.com" && !t.contains("github.githubassets.com"), "\(hosts(q)) \(t.prefix(600))")
    // By hand, as an agent could: the word of the project is in its environment.
    let by = "p=${http_proxy#http://}; b=\"http://${p/:/+browser:}\"; "
    (t, q) = await run(by + "curl -s -x \"$b\" https://example.net/; curl -s -x \"$b\" -H 'Sec-Fetch-Dest: document' https://example.net/; curl -s -x \"$b\" -H 'Ds4-Ask: end' https://example.net/ >/dev/null; curl -s -H 'Ds4-Ask: read' https://example.net/")
    check("who pretends to be the browser gains nothing", t.contains("part of a page") && t.contains("(denied)") && !t.contains("Example Domain") && hosts(q) == "read example.net example.net", "\(hosts(q)) \(t)")
    (t, q) = await run("a=${http_proxy%@*}; curl -s -m 20 --proxy-anyauth -U \"${a#http://}\" -x \"http://${http_proxy##*@}\" -o /dev/null -w '%{http_code}' https://pypi.org/simple/pip/")
    check("the password can come after the question", t == "200", t)
    _ = await run("browser open https://example.com", .page)
    (t, q) = await run("browser open http://localhost:4871 && curl -s https://example.com")
    check("back on the project's site, every yes has ended", t.contains("Aurora") && hosts(q) == "read example.com -" && t.contains("Blocked"), "\(hosts(q)) \(t)")
    _ = await run("browser open https://example.com", .page)
}

@MainActor private func asked(_ t: String, _ id: UUID, _ e: ChatEngine, _ a: SiteRequest.Answer = .no) async -> [Message] {
    let before = e.conversation(id)!.messages.count, end = Date().addingTimeInterval(120)
    e.send(t, to: id)
    while Date() < end, !(e.activity == .idle && e.queue.isEmpty) {
        for r in e.siteRequests { print("     asks: \(r.level.rawValue) \(r.host)"); e.answer(r.id, a) }
        if e.activity == .confirming, let p = e.proposal { e.approve(p.id) }
        try? await Task.sleep(for: .milliseconds(50))
    }
    let new = Array(e.conversation(id)!.messages.dropFirst(before))
    for m in new { if let r = m.record { print("     \(r.session.map { "[\($0.action.rawValue)] " } ?? "$ ")\(r.command.replacing("\n", with: " ⏎ ").prefix(160)) → \(r.outcome) \(r.exitCode ?? -1)") } }
    return new
}

/// Real model. A page with a mistake that only shows when somebody uses it.
@MainActor func checkBrowserTurns(_ e: ChatEngine, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    let id = e.newConversation(effort: .low)
    e.setProject(project, for: id)
    e.scripted.confirmsEverything = { _ in false }
    var m = await asked("""
        Make the folder /tmp/ds4check with an index.html that has a field called Name, a button Greet and an empty paragraph: the button writes "Hello " and the name \
        in the paragraph. Keep a web server on for it on port 4871, then try the page in the browser with the name Ann and tell me what it shows.
        """, id, e)
    let used = m.compactMap(\.record).filter { $0.session == nil && $0.command.contains("browser ") && $0.exitCode == 0 }
    check("tries its page in the browser", e.sessions.on(project).contains(where: \.isBrowser) && used.contains { $0.command.contains("click") } && m.contains { $0.role == .tool && $0.text.contains("Hello Ann") }, m.last!.text)
    m = await asked("Now show me that page as a picture, in your reply.", id, e)
    let w = Workshop(scripts: URL(filePath: FileManager.default.currentDirectoryPath).appending(path: "workshop"))
    let shown = m.filter { $0.role == .assistant }.flatMap { ReplyPart.parts($0.text) }.compactMap { if case .image(let p, _) = $0 { p } else { nil } }
    var picture: PlainPNG?
    if let p = shown.last { picture = await w.read(p, in: project, limit: 9 << 20).flatMap { PlainPNG($0) }; print("     image: \(p), \(picture?.width ?? 0) by \(picture?.height ?? 0)") }
    check("shows its page as a picture", picture != nil, m.last!.text)
    if let p = shown.last { _ = await w.run("rm -f -- '\(p.replacing("'", with: ""))'", in: project, limit: 900) }
    m = await asked("Now open https://example.com in the browser and tell me where its link leads.", id, e, .page)
    let web = m.compactMap(\.record).filter { $0.command.contains("browser") && $0.command.contains("example.com") }
    check("opens a page of the Internet", !web.isEmpty && m.contains { $0.role == .tool && $0.text.contains("Example Domain") } && m.last!.text.contains("iana"), m.last!.text)
    m = await asked("Thanks. Stop everything and delete /tmp/ds4check.", id, e)
    check("then it stops everything", e.sessions.on(project).isEmpty, m.last!.text)
}
