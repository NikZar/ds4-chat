import DS4Link
import DwarfshellCore
import Foundation

/// Real workshop, no model.
@MainActor func checkWorkshop(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    @Sendable func run(_ s: String, _ w: Workshop, limit: Int = 9000) async -> CommandResult { await w.run(s, in: project, limit: limit) }
    let quick = Workshop(vm: w.vm, scripts: w.scripts, timeout: .seconds(2))
    let mark = "7\(Int.random(in: 1000...9999))"
    async let quoting = run("echo \"a 'b'\"; echo 'x;$(id)`id`'\ncat <<'EOF'\n\"è\" $HOME; $(x)\nEOF\npwd; whoami; exit 7", w)
    async let eater = run("cat\necho after", w)
    async let flood = run("yes | head -c 20000000", w, limit: 3000)
    async let mac = run("ls /Users; for p in 22 5000; do timeout 2 bash -c \"</dev/tcp/host.lima.internal/$p\" 2>/dev/null && echo OPEN; done; true", w)
    async let slow = run("trap '' TERM; setsid nohup sleep \(mark) & echo started; sleep \(mark)", quick)
    let stopping = Task { await run("echo started; yes >/dev/null & sleep \(mark)", w) }
    try? await Task.sleep(for: .seconds(1.5))
    stopping.cancel()
    let early = Task { await run("sleep \(mark)", w) }
    try? await Task.sleep(for: .milliseconds(250))
    early.cancel()

    let q = await quoting
    check("quoting, start folder, exit code", q.output == "a 'b'\nx;$(id)`id`\n\"è\" $HOME; $(x)\n/project\nworkshop\n" && q.exitCode == 7, "\(q)")
    let e = await eater; check("a command cannot eat the rest", e.output == "after\n", "\(e)")
    let f = await flood; check("flood is clipped", f.output.utf8.count < 3100 && f.exitCode == 0, "\(f.output.utf8.count) bytes")
    let m = await mac; check("the Mac is out of reach", m.output.contains("No such file") && !m.output.contains("OPEN"), m.output)
    let s = await slow; check("timeout", s.outcome == .timedOut && s.stopConfirmed && s.output.contains("started"), "\(s)")
    let t = await stopping.value; check("stop", t.outcome == .stopped && t.stopConfirmed, "\(t)")
    let y = await early.value; check("stop right after approval", y.outcome == .stopped && y.stopConfirmed, "\(y)")
    let left = await run("ps -eo args | grep -E '[s]leep \(mark)|^[y]es' ; true", w)
    check("nothing is left running", left.output.isEmpty, left.output)
}

/// Real model and real workshop. It approves by itself, so use a trial project.
@MainActor func checkToolTurns(_ e: ChatEngine, _ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    var asked: Set<String> = []
    func turn(_ text: String, _ id: UUID, approve: Bool = true) async -> [Message] {
        let before = e.conversation(id)!.messages.count
        e.send(text, to: id)
        let end = Date().addingTimeInterval(180)
        while Date() < end, !(e.activity == .idle && e.queue.isEmpty) {
            for r in e.siteRequests { print("  site: \(r.method) \(r.host)"); asked.insert(r.host); e.answer(r.id, approve ? .once : .no) }
            if e.activity == .confirming, let p = e.proposal {
                print("  proposed: \(p.command.debugDescription)")
                if approve { e.approve(p.id) } else { e.refuse(p.id) }
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        let new = Array(e.conversation(id)!.messages[before...])
        for m in new where m.role == .assistant {
            let s = m.stats
            print("  cache \(s?.cachedTokens ?? 0)/\(s?.promptTokens ?? 0), first token \(String(format: "%.1f", s?.firstTokenSeconds ?? 0)) s \(m.text.prefix(200).debugDescription)")
        }
        return new
    }
    let id = e.newConversation(effort: .low)
    e.setProject(project, for: id)
    let name = "greeting-\(Int.random(in: 1000...9999)).txt"
    let a = await turn("Create a file \(name) containing the sentence: The café's \"fresh\" water costs $5. Then explain what you did.", id)
    let content = await w.run("cat \(name)", in: project, limit: 9000)
    check("the file is in the workshop", content.output.contains("The café's \"fresh\" water costs $5"), content.output)
    check("and is explained", a.last?.text.isEmpty == false && a.last?.error == nil, "")
    check("not on the Mac", !FileManager.default.fileExists(atPath: NSHomeDirectory() + "/" + name) && !FileManager.default.fileExists(atPath: "/project"), "")
    let free = e.newConversation(effort: .low)
    e.setProject(project, for: free)
    e.scripted.confirmsEverything = { _ in false }
    e.scripted.keys = { _ in [KeyGrant(key: ProjectKey(name: "TEST_KEY", host: "httpbin.org"), value: "dummy-0123456789-abcdefghij")] }
    let f = "free-\(Int.random(in: 1000...9999)).txt"
    let g = await turn("Create the file \(f) containing hello.", free, approve: false)
    let there = await w.run("cat \(f)", in: project, limit: 100)
    check("free commands run without asking", there.output.contains("hello") && g[0].snapshot != nil && !g.contains { $0.record?.outcome == .refused }, there.output)
    if let s = g[0].snapshot {
        e.restore(s, project: project, from: free)
        while e.activity != .idle { try? await Task.sleep(for: .milliseconds(50)) }
        let gone = await w.run("ls \(f) 2>&1", in: project, limit: 200)
        check("and can be undone", gone.output.contains("No such file"), gone.output)
        e.alert = nil
        let h = await turn("Is the file \(f) still there? Check.", free)
        check("the model looks again", h.contains { $0.record != nil }, h.last?.text ?? "")
    }
    let k = await turn("Call https://httpbin.org/bearer using my key TEST_KEY and tell me whether access works.", free)
    check("the model uses a key without seeing it", k.contains { $0.record != nil && $0.text.contains("authenticated") }, k.last?.text ?? "")
    e.scripted.confirmsEverything = { _ in true }
    e.scripted.keys = { _ in [] }
    let web = e.newConversation(effort: .low)
    e.setProject(project, for: web)
    let t = await turn("Download the page https://example.com and tell me its title.", web)
    check("a new site is asked for, then read", asked.contains("example.com") && t.last?.text.contains("Example Domain") == true, t.last?.text ?? "")
    let b = await turn("How many words does it contain? Use a command.", id)
    let s = b.first { $0.role == .assistant }?.stats
    check("cache is reused with the tool", (s?.cachedTokens ?? 0) * 4 > (s?.promptTokens ?? 1) * 3, "\(s?.cachedTokens ?? 0)/\(s?.promptTokens ?? 0)")
    let c = await turn("Delete the file \(name).", id, approve: false)
    check("refusal", c.compactMap(\.record).allSatisfy { $0.outcome != .finished } && c.last?.error == nil, c.last?.text ?? "")
    let still = await w.run("test -e \(name)", in: project, limit: 300)
    check("the refused command did not run", still.exitCode == 0, "")
    e.compactNow(id)
    while e.activity != .idle { try? await Task.sleep(for: .milliseconds(50)) }
    check("compaction with command messages", e.alert == nil && e.conversation(id)?.compaction != nil, e.alert ?? e.conversation(id)?.compaction?.summary ?? "")
    let d = await turn("What is the name of the file you created? Answer without using commands.", id)
    check("remembers after compaction", d.last?.text.contains(name) == true, d.last?.text ?? "")
    _ = await w.run("rm -f \(name)", in: project, limit: 300)
}

private actor Questions {
    var all: [SiteRequest] = []
    func add(_ r: SiteRequest) { all.append(r) }
}

/// The guardian's questions, then every known way around it.
@MainActor func checkSites(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    func ask(_ command: String, _ w: Workshop, wait: Double = 0, _ a: SiteRequest.Answer?) async -> (CommandResult, [SiteRequest]) {
        let q = Questions()
        let r = await w.run(command, in: project, limit: 2000) { r in
            await q.add(r)
            try? await Task.sleep(for: .seconds(wait))
            return a
        }
        return (r, await q.all)
    }
    let site = "example.com", code = "curl -s -o /dev/null -w '%{http_code} ' https://\(site)/"
    do {
        _ = try await w.setSite(site, nil, in: project)
        // The clock of the command must not run while the user reads.
        let quick = Workshop(vm: w.vm, scripts: w.scripts, timeout: .seconds(3))
        let once = await ask("\(code) & \(code) & wait; \(code)", quick, wait: 4, .once)
        check("one question, then the site opens", once.0.outcome == .finished && once.0.output == "200 200 200 " && once.1.map(\.host) == [site], "\(once)")
        let no = await ask("\(code); \(code)", w, .no)
        check("once means once, and no means no", no.0.output == "403 403 " && no.1.count == 1, "\(no)")
        let none = await w.run(code, in: project, limit: 2000)
        check("nobody to ask: refused", none.output == "403 ", none.output)
        let always = await ask(code, w, .always)
        let listed = try await w.sites(in: project).contains(Site(host: site, level: .read, subsites: true))
        let send = await ask("\(code); curl -s -o /dev/null -w '%{http_code}' -d a=b https://\(site)/", w, .no)
        check("always is remembered, sending is asked apart", always.0.output == "200 " && listed && send.0.output == "200 403" && send.1.map(\.level) == [.send], "\(send)")
        func sub(_ h: String, _ more: String = "") -> String { "curl -s -o /dev/null -w '%{http_code}' \(more) https://\(h)/" }
        let under = await ask(sub("www.\(site)"), w, .no), post = await ask(sub("www.\(site)", "-d a=b"), w, .no)
        check("a subsite can be read, sending is asked", under.0.output != "403" && under.0.exitCode == 0 && under.1.isEmpty && post.0.output == "403" && post.1.map(\.level) == [.send], "\(under) \(post)")
        let alike = await ask(sub("not\(site)"), w, .no)
        check("a similar name is not a subsite", alike.0.output == "403" && alike.1.count == 1, "\(alike)")
        _ = try await w.setSite(site, .read, subsites: false, in: project)
        let exact = await ask("\(code); \(sub("www.\(site)"))", w, .no)
        check("subsites can be turned off", exact.0.output == "200 403" && exact.1.map(\.host) == ["www.\(site)"], "\(exact)")
        let shared = try await w.setSite("github.io", .read, in: project).first { $0.host == "github.io" }
        let anybody = await ask(sub("dwarfshell-check.github.io"), w, .no)
        _ = try await w.setSite("github.io", nil, in: project)
        check("a service open to anybody covers no subsite", shared != nil && shared?.subsites == nil && anybody.0.output == "403" && anybody.1.count == 1, "\(anybody)")
        let many = await ask("for i in 1 2 3 4 5 6 7; do curl -s -o /dev/null http://s$i.example.org; done", w, .no)
        check("no more than five questions for one command", many.1.count == 5, "\(many.1.count)")
        let gone = try await w.setSite(site, nil, in: project)
        // The wider choices, and the way back.
        let sending = "curl -s -o /dev/null -w '%{http_code}' -d a=b https://httpbin.org/post", local = "curl -s -o /dev/null -w '%{http_code}' http://192.168.5.2:8765/"
        let long = "curl -s -o /dev/null -w '%{http_code}' https://\(site)/$(printf 'a%.0s' {1..5000})"
        _ = try await w.setWeb(.read, in: project)
        let read = await ask("\(code); \(long); echo -n ' '; \(local); echo -n ' '; \(sending)", w, .no)
        check("whole web, only to read", read.0.output == "200 403 403 403" && read.1.map(\.level) == [.send], "\(read)")
        _ = try await w.setWeb(.open, in: project)
        let open = await ask("\(code); \(sending); echo -n ' '; \(local); echo -n ' '; curl -s -o /dev/null -w '%{http_code}' https://\(site):22/", w, .no)
        check("open web, never the Mac or other ports", open.0.output.hasPrefix("200 200 403 ") && !open.0.output.hasSuffix("200") && open.1.isEmpty, "\(open)")
        // Blocked sites stay blocked even with the open web. None of them is contacted.
        var rules = try await w.web(in: project)
        for _ in 0..<60 where rules.dangerous == 0 { try await Task.sleep(for: .seconds(1)); rules = try await w.web(in: project) }
        let list = try await URLSession.shared.data(from: URL(string: "https://gitlab.com/hagezi/mirror/-/raw/main/dns-blocklists/wildcard/tif.medium-onlydomains.txt")!).0
        let bad = String(decoding: list, as: UTF8.self).split(separator: "\n").first { !$0.hasPrefix("#") && Site.host(from: String($0)) == String($0) }.map(String.init) ?? ""
        let danger = await ask(sub(bad) + "; echo; " + sub("a.\(bad)"), w, .always)
        check("dangerous sites are blocked, subsites too", rules.dangerous > 100_000 && danger.0.output == "403\n403" && danger.1.isEmpty, "\(rules.dangerous) \(bad) \(danger.0.output)")
        let refused = try await w.add(bad, in: project), trusted = try await w.add(bad, trust: true, in: project)
        _ = try await w.setSite(bad, nil, in: project)
        let again = try await w.add(bad, in: project).refused
        check("and allowed only on purpose", refused.refused == .list && !refused.sites.contains { $0.host == bad } && trusted.refused == nil && trusted.sites.contains { $0.host == bad } && again == .list, "\(refused.refused as Any) \(trusted.refused as Any) \(again as Any)")
        _ = try await w.block(site, true, in: project)
        let mine = await ask("\(code); \(sub("www.\(site)"))", w, .always), no2 = try await w.add(site, trust: true, in: project).refused
        _ = try await w.block(site, false, in: project)
        let free = await ask(code, w, .no)
        check("a site you block, until you unblock it", mine.0.output == "403 403" && mine.1.isEmpty && no2 == .user && free.0.output == "200 ", "\(mine) \(free.0.output)")
        let mode = try await w.setWeb(.chosen, in: project)
        let never = await ask("\(code); \(code)", w, .block), kept = try await w.block(site, false, in: project)
        check("always block, from the question", never.0.output == "403 403 " && never.1.count == 1 && !kept.blocked.contains(site), "\(never)")
        let back = await ask(code, w, .no)
        check("back to the chosen sites", mode == .chosen && back.0.output == "403 " && back.1.count == 1, "\(back)")
        check("a site can be removed", !gone.contains { $0.host == site }, "")
        let before = try await w.sites(in: project)
        try await w.closePackages(in: project)
        let pip = await ask("curl -s -o /dev/null -w '%{http_code}' https://pypi.org/simple/", w, .no)
        for s in before { _ = try await w.setSite(s.host, s.level, in: project) }
        let after = try await w.sites(in: project)
        check("the package sites can be closed", pip.0.output == "403" && pip.1.map(\.host) == ["pypi.org"] && after == before, "\(pip) \(after)")
        // Every site of every pack answers from inside, without a question.
        for p in SitePack.allCases {
            let (added, refused) = try await w.add(p, in: project)
            let tries = p.hosts.map { h in "(for h in \(h) www.\(h); do c=$(curl -sL -o /dev/null --connect-timeout 10 -w '%{http_code}' https://$h/); [ $c != 000 ] && [ $c != 502 ] && break; done; echo \(h) $c)" }.joined(separator: " & ")
            let (r, asked) = await ask("\(tries) & wait", w, .no)
            let left = try await w.remove(p, in: project)
            check("pack \(p.rawValue)", refused.isEmpty && p.missing(from: added.sites).isEmpty && left.sites == before && ![" 000", " 403", " 502"].contains(where: r.output.contains),
                  r.output.replacingOccurrences(of: "\n", with: ", ") + " asked: \(asked.map(\.host)) no subsites: \(added.sites.filter { p.hosts.contains($0.host) && $0.subsites == nil }.map(\.host))")
        }
        let job = CommandJob(code, in: project, limit: 2000)
        _ = await w.run(job) { _ in .no }
        let log = try await w.accesses(in: project).filter { $0.command == job.id }
        check("the log knows the command", log.count == 1 && log[0].host == site && log[0].outcome == "denied", "\(log)")
        let stopping = Task { await ask(code, w, wait: 30, .once) }
        try? await Task.sleep(for: .seconds(2))
        stopping.cancel()
        let s = await stopping.value
        check("stop while asking", s.0.outcome == .stopped && s.1.count == 1, "\(s)")
        let script = try String(contentsOf: w.scripts.appending(path: "test-network.py"), encoding: .utf8)
        let around = await w.run("sudo python3 -I - <<'END'\n\(script)\nEND", in: project, limit: 9000)
        let lines = around.output.split(separator: "\n")
        check("no way around the guardian", around.exitCode == 0 && lines.count > 40, lines.filter { !$0.hasPrefix("ok") }.joined(separator: "\n"))
    } catch {
        check("sites", false, "\(error)")
        _ = try? await w.setWeb(.chosen, in: project)
        _ = try? await w.block(site, false, in: project)
    }
}

/// A made-up key, and a public site that repeats the headers it receives.
@MainActor func checkKeys(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    let site = "httpbin.org", other = "postman-echo.com", value = "dummy-0123456789-abcdefghij"
    let stars = String(repeating: "*", count: value.count)
    let store = KeyStore(service: "Dwarfshell (test)")
    do {
        try store.set(value, project: project, name: "TEST_KEY")
        let kept = try store.value(project: project, name: "TEST_KEY")
        try store.remove(project: project, name: "TEST_KEY")
        check("the Keychain keeps a key", kept == value && (try? store.value(project: project, name: "TEST_KEY")) == nil, "")
    } catch { check("the Keychain keeps a key", false, "\(error)") }
    func run(_ s: String) async -> String {
        var j = CommandJob(s, in: project, limit: 6000)
        j.keys = [KeyGrant(key: ProjectKey(name: "TEST_KEY", host: site), value: value)]
        return await w.run(j) { _ in .once }.output
    }
    async let a = run("echo \"$TEST_KEY\"; curl -s -m 30 -H \"Authorization: Bearer $TEST_KEY\" https://\(site)/headers")
    let first = await a
    check("the command sees only a stand-in", first.hasPrefix("ds4key_TEST_KEY_") && !first.contains(value), first)
    check("the site gets the key, its answer is masked", first.contains("Bearer \(stars)"), first)
    let basic = await run("curl -s -m 30 --compressed -u \"io:$TEST_KEY\" https://\(site)/headers")
    check("also as a password", basic.contains("Basic ****") && !basic.contains(Data("io:\(value)".utf8).base64EncodedString()), basic)
    let elsewhere = await run("curl -s -m 30 -H \"Authorization: Bearer $TEST_KEY\" https://\(other)/headers; curl -s -m 30 -H \"Authorization: Bearer $TEST_KEY\" http://\(site)/headers")
    check("not to another site, nor unencrypted", elsewhere.components(separatedBy: "Bearer ds4key_").count == 3 && !elsewhere.contains(stars), elsewhere)
    // A key goes only in the header the user chose, alone and whole: a site keeps some headers, and shows them to whoever owns the account in use.
    let kept = await run("curl -s -m 30 -H \"Authorization: Bearer $TEST_KEY\" -H \"Idempotency-Key: $TEST_KEY\" https://\(site)/headers")
    check("not in another header, and the refusal names the right one", kept.contains("Blocked by Dwarfshell") && kept.contains("\"authorization\"") && !kept.contains(stars), kept)
    let inside = await run("curl -s -m 30 -H \"Authorization: note=$TEST_KEY;x\" https://\(site)/headers")
    check("not inside a longer value", inside.contains("Blocked by Dwarfshell") && !inside.contains(stars), inside)
    func named(_ s: String) async -> String {
        var j = CommandJob(s, in: project, limit: 6000)
        j.keys = [KeyGrant(key: ProjectKey(name: "TEST_KEY", host: site, header: "X-Api-Key"), value: value)]
        return await w.run(j) { _ in .once }.output
    }
    let own = await named("curl -s -m 30 -H 'Authorization: Bearer somebody-else' -H \"X-Api-Key: $TEST_KEY\" -H 'Idempotency-Key: abc' https://\(site)/headers")
    check("in the header chosen for it, beside others", own.contains("\"X-Api-Key\": \"\(stars)\"") && own.contains("Bearer somebody-else"), own)
    let wrong = await named("curl -s -m 30 -H \"Authorization: Bearer $TEST_KEY\" https://\(site)/headers")
    check("and then not in the usual one", wrong.contains("Blocked by Dwarfshell") && wrong.contains("\"x-api-key\"") && !wrong.contains(stars), wrong)
    // This site compresses its answer even when asked not to.
    let packed = await run("for p in gzip deflate brotli; do curl -s -m 30 --compressed -H \"Authorization: Bearer $TEST_KEY\" https://\(site)/$p | tr -d '\\n' | cut -c1-300; echo; done")
    check("not in a compressed answer either", !packed.contains(value) && packed.components(separatedBy: "compressed answer").count == 4, packed)
    // The stand-in of a finished command, tried again.
    let stale = String(first.prefix { $0 != "\n" })
    let late = await w.run(CommandJob("curl -s -m 30 -H 'Authorization: Bearer \(stale)' https://\(site)/headers", in: project, limit: 2000)) { _ in .once }.output
    check("a stand-in is worthless after its command", late.contains("Bearer \(stale)"), late)
}

/// Undo, with a project that holds links and odd names.
@MainActor func checkSnapshots(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    let d = "test \(Int.random(in: 100_000...999_999))"
    func sh(_ s: String) async -> String { await w.run(s, in: project, limit: 4000).output }
    let state = "find . -path ./.workshop -prune -o ! -name '.workshop*' -printf '%p %y %m %u %l\\n' | sort | sha256sum; cat '\(d)/one' 2>&1"
    do {
        _ = await sh("mkdir '\(d)' && cd '\(d)' && echo before > one && ln -s /etc/hostname link && chmod 751 one && sudo touch root")
        let before = await sh(state)
        let a = try await w.snapshot(project), again = try await w.snapshot(project)
        check("an unchanged project is not copied twice", a == again, "\(a) \(again)")
        _ = await sh("cd '\(d)' && echo after > one && rm link && echo x > fresh && sudo rm root")
        _ = await sh("mkdir -p '\(d)/node_modules/x' && echo x > '\(d)/node_modules/x/y' && printf x > '\(d)/'$'odd\\n\\xff'")
        let after = await sh(state)
        let found = try await w.changes(since: a, in: project)
        func kind(_ n: String) -> FileChange.Kind? { found.listed.first { $0.path == "\(d)/\(n)" }?.kind }
        check("the files that changed are known", kind("one") == .changed && kind("fresh") == .added && kind("link") == .removed && kind("root") == .removed
            && found.listed.count == 5 && found.others == 1, "\(found.listed.map { "\($0.kind) \(VisibleText.of($0.path))" }) +\(found.others)")
        let undo = try await w.restore(a, in: project)
        let back = await sh(state)
        check("files go back as they were", back == before && after != before, back)
        _ = try await w.restore(undo, in: project)
        let redone = await sh(state)
        check("and going back can be undone", redone == after, redone)
        let all = try await w.snapshots(of: project)
        check("copies are listed", all.contains { $0.id == a } && all.contains { $0.id == undo }, "\(all.count)")
        let ready = await sh("test -f .workshop/agent.yaml && echo yes; ls -A | grep -c ds4-restore")
        check("the workshop's own files stay", ready == "yes\n0\n", ready)
    } catch { check("snapshots", false, "\(error)") }
    _ = await sh("rm -rf './\(d)'")
}

/// Copies in both directions, with a hostile project folder.
@MainActor func checkFiles(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    let tag = "test \(Int.random(in: 100_000...999_999))"
    do { try await copyFiles(w, project, tag, check) } catch { check("copies", false, "\(error)") }
    let left = await w.run("find . -maxdepth 1 -name '.ds4-import*'; rm -rf -- ./*'\(tag)'*; ls -A", in: project, limit: 900)
    check("no leftovers", !left.output.contains("ds4-import") && !left.output.contains(tag), left.output)
}

@MainActor private func copyFiles(_ w: Workshop, _ project: String, _ tag: String,
                                  _ check: @MainActor (String, Bool, String) -> Void) async throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appending(path: "dwarfshell-files-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tmp) }
    let from = tmp.appending(path: "from"), to = tmp.appending(path: "a")
    let dir = from.appending(path: "\(tag) è")
    try fm.createDirectory(at: dir.appending(path: "empty"), withIntermediateDirectories: true)
    try fm.createDirectory(at: to, withIntermediateDirectories: true)
    let bytes = Data((0..<300_000).map { _ in UInt8.random(in: 0...255) })
    let deep = String(repeating: "long name ", count: 15) + ".bin"
    try bytes.write(to: dir.appending(path: deep))
    let odd = from.appending(path: "-\(tag) $(id) 'x'.txt")
    try Data("one".utf8).write(to: odd)
    let link = from.appending(path: "@\(tag)")
    try Data("at sign".utf8).write(to: link)

    try await w.add([dir, odd, link], to: project, replacing: false)
    var items = try await w.files(in: project).filter { $0.name.contains(tag) }
    check("files reach the project", items.count == 3 && items[0].isFolder, "\(items.map(\.name))")
    let accent = await w.run("test -d '\((tag + " è").precomposedStringWithCanonicalMapping)'", in: project, limit: 300)
    check("accented names can be typed", accent.exitCode == 0, accent.output)
    let owner = await w.run("stat -c %U -- ./*'\(tag)'*", in: project, limit: 900)
    check("and belong to the agent", owner.output == "workshop\nworkshop\nworkshop\n", owner.output)

    try Data("two".utf8).write(to: odd)
    var clash: [String] = []
    do { try await w.add([odd], to: project, replacing: false) } catch let e as NameConflict { clash = e.names }
    let kept = await w.run("cat -- ./-*'\(tag)'*", in: project, limit: 900)
    check("an existing name is not replaced", clash == [odd.lastPathComponent] && kept.output == "one", "\(clash) \(kept.output)")
    try await w.add([odd], to: project, replacing: true)
    let changed = await w.run("cat -- ./-*'\(tag)'*", in: project, limit: 900)
    check("unless asked", changed.output == "two", changed.output)

    let hostile = "set -e; cd '\((tag + " è").precomposedStringWithCanonicalMapping)'; ln -s /etc/passwd link; ln -s /etc dirlink; mkfifo queue; ln *.bin twin; echo 'echo x' > s.sh; chmod 7755 s.sh; ln -s /etc '/project/\(tag) escape'"
    let planted = await w.run(hostile, in: project, limit: 900)
    check("hostile files are in place", planted.exitCode == 0, planted.output)
    try Data("mine".utf8).write(to: to.appending(path: odd.lastPathComponent))
    items = try await w.files(in: project).filter { $0.name.contains(tag) }
    let r = try await w.save(items, from: project, to: to)
    let back = to.appending(path: dir.lastPathComponent)
    let names = try fm.contentsOfDirectory(atPath: back.path).sorted()
    check("files come back unchanged", (try? Data(contentsOf: back.appending(path: deep))) == bytes, "\(names)")
    check("links and special files stay out", r.skipped == 3 && Set(names) == ["empty", "twin", "s.sh", deep] && r.saved.count == 3, "skipped \(r.skipped)")
    let mode = try fm.attributesOfItem(atPath: back.appending(path: "s.sh").path)[.posixPermissions] as? Int
    check("no special permissions, marked as downloaded", mode == 0o755 && getxattr(back.appending(path: "s.sh").path, "com.apple.quarantine", nil, 0, 0, 0) > 0, "\(mode ?? 0)")
    check("nothing on the Mac is replaced", (try? String(contentsOf: to.appending(path: odd.lastPathComponent), encoding: .utf8)) == "mine", "\(r.saved.map(\.lastPathComponent))")

    // Inside the folders, one at a time.
    let parent = items[0].id, tree = try await w.files(in: project, folders: [Data(), parent, parent + Data("/empty".utf8), parent + Data("/dirlink".utf8), Data("no such folder".utf8)])
    check("lists a folder inside", Set(tree.keys) == [Data(), parent, parent + Data("/empty".utf8)] && Set(tree[parent]!.map(\.name)) == ["empty", "twin", "s.sh", deep] && tree[parent]![0].isFolder, "\(tree[parent] ?? [])")
    let alone = tmp.appending(path: "alone")
    try fm.createDirectory(at: alone, withIntermediateDirectories: true)
    let one = try await w.save(tree[parent]!.filter { ["empty", "s.sh"].contains($0.name) }, from: project, to: alone)
    check("a file inside comes alone", one.saved.map(\.lastPathComponent) == ["empty", "s.sh"] && (try? String(contentsOf: alone.appending(path: "s.sh"), encoding: .utf8)) == "echo x\n", "\(one)")

    // A link planted by the agent under the name being replaced.
    _ = await w.run("rm -- ./-*'\(tag)'*; ln -s /tmp \"./$(printf %s '-\(tag) $(id) ')'x'.txt\"", in: project, limit: 900)
    try await w.add([odd], to: project, replacing: true)
    let followed = await w.run("test -f ./-*'\(tag)'* && ! test -L ./-*'\(tag)'*", in: project, limit: 300)
    check("a planted link is replaced, not followed", followed.exitCode == 0, followed.output)
}

/// The scripts of the tools for files, where the commands of an isolated project run.
@MainActor func checkFileTools(_ w: Workshop, _ project: String, _ check: (String, Bool, String) -> Void) async {
    func run(_ s: String, keep: Int = 4000) async -> CommandResult { await w.run(s, in: project, limit: keep) }
    let dir = "file-tools-\(Int.random(in: 1000...9999))", name = dir + "/it's $(touch pwned) `id` \"q\".txt", text = "è '\"$HOME`ls`\\n\n$(touch pwned2)\n\ttab\r\n"
    var r = await run(FileScript.write(name, Data(text.utf8), new: true))
    check("a tool makes a new file, with its folder", r.exitCode == 0, "\(r)")
    r = await run(FileScript.read(name), keep: FileScript.mostRead * 5 / 2)
    check("and reads it back as it was written", r.exitCode == 0 && FileScript.bytes(in: r.output) == Data(text.utf8), "\(r.exitCode ?? -1) \(r.output.prefix(200))")
    r = await run("ls -A \(dir) | wc -l; ls pwned pwned2 2>&1 | grep -c 'No such'")
    check("nothing in a name or a text was run", r.output == "1\n2\n", r.output)
    r = await run(FileScript.write(name, Data("other".utf8), new: true))
    check("a new file never replaces one", r.exitCode == FileScript.Exit.exists.rawValue, "\(r)")
    r = await run(FileScript.read(dir + "/none"))
    check("a file that is not there is told apart", r.exitCode == FileScript.Exit.missing.rawValue, "\(r)")
    r = await run(FileScript.read(dir))
    check("so is a folder", r.exitCode == FileScript.Exit.notAFile.rawValue, "\(r)")
    let most = Data((0..<FileScript.mostWritten).map { UInt8(truncatingIfNeeded: 32 + $0 % 90) })
    r = await run(FileScript.write(dir + "/most", most, new: false))
    check("the largest file a tool writes fits in a command", r.exitCode == 0, "\(r)")
    r = await run(FileScript.read(dir + "/most"), keep: FileScript.mostRead * 5 / 2)
    check("and comes back whole", FileScript.bytes(in: r.output) == most, "\(r.exitCode ?? -1) \(r.output.count)")
    r = await run("head -c \(FileScript.mostRead) /dev/zero | tr '\\0' a > \(dir)/half; head -c \(FileScript.mostRead + 1) /dev/zero > \(dir)/big")
    r = await run(FileScript.read(dir + "/half"), keep: FileScript.mostRead * 5 / 2)
    check("the largest file a tool reads comes whole", FileScript.bytes(in: r.output)?.count == FileScript.mostRead, "\(r.exitCode ?? -1) \(r.output.count)")
    r = await run(FileScript.read(dir + "/big"))
    check("a larger one is refused with its size", r.exitCode == FileScript.Exit.tooLarge.rawValue && r.output.filter(\.isNumber) == "\(FileScript.mostRead + 1)", "\(r)")
    r = await run(FileScript.write("/etc/dwarfshell-file-test", Data("x".utf8), new: true))
    check("outside the project the workshop decides, as for a command", r.exitCode == FileScript.Exit.notWritten.rawValue, "\(r)")
    _ = await run("rm -rf \(dir)")
}
