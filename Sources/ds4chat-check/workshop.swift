import DS4ChatCore
import Foundation

/// Real workshop, no model.
@MainActor func checkWorkshop(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    @Sendable func run(_ s: String, _ w: Workshop, limit: Int = 9000) async -> CommandResult { await w.run(s, in: project, limit: limit) }
    let quick = Workshop(vm: w.vm, scripts: w.scripts, timeout: .seconds(2))
    let mark = "7\(Int.random(in: 1000...9999))"
    async let quoting = run("echo \"a 'b'\"; echo 'x;$(id)`id`'\ncat <<'EOF'\n\"è\" $HOME; $(x)\nEOF\npwd; whoami; exit 7", w)
    async let eater = run("cat\necho dopo", w)
    async let flood = run("yes | head -c 20000000", w, limit: 3000)
    async let mac = run("ls /Users; for p in 22 5000; do timeout 2 bash -c \"</dev/tcp/host.lima.internal/$p\" 2>/dev/null && echo APERTO; done; true", w)
    async let slow = run("trap '' TERM; setsid nohup sleep \(mark) & echo via; sleep \(mark)", quick)
    let stopping = Task { await run("echo via; yes >/dev/null & sleep \(mark)", w) }
    try? await Task.sleep(for: .seconds(1.5))
    stopping.cancel()
    let early = Task { await run("sleep \(mark)", w) }
    try? await Task.sleep(for: .milliseconds(250))
    early.cancel()

    let q = await quoting
    check("quoting, start folder, exit code", q.output == "a 'b'\nx;$(id)`id`\n\"è\" $HOME; $(x)\n/project\nworkshop\n" && q.exitCode == 7, "\(q)")
    let e = await eater; check("a command cannot eat the rest", e.output == "dopo\n", "\(e)")
    let f = await flood; check("flood is clipped", f.output.utf8.count < 3100 && f.exitCode == 0, "\(f.output.utf8.count) bytes")
    let m = await mac; check("the Mac is out of reach", m.output.contains("No such file") && !m.output.contains("APERTO"), m.output)
    let s = await slow; check("timeout", s.outcome == .timedOut && s.stopConfirmed && s.output.contains("via"), "\(s)")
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
    let name = "saluto-\(Int.random(in: 1000...9999)).txt"
    let a = await turn("Crea un file \(name) con dentro la frase: L'acqua è \"fresca\" e costa $5. Poi spiegami cosa hai fatto.", id)
    let content = await w.run("cat \(name)", in: project, limit: 9000)
    check("the file is in the workshop", content.output.contains("L'acqua è \"fresca\" e costa $5"), content.output)
    check("and is explained", a.last?.text.isEmpty == false && a.last?.error == nil, "")
    check("not on the Mac", !FileManager.default.fileExists(atPath: NSHomeDirectory() + "/" + name) && !FileManager.default.fileExists(atPath: "/project"), "")
    let free = e.newConversation(effort: .low)
    e.setProject(project, for: free)
    e.confirmsEverything = { _ in false }
    e.keys = { _ in [KeyGrant(key: ProjectKey(name: "PROVA_KEY", host: "httpbin.org"), value: "finta-0123456789-abcdefghij")] }
    let f = "libero-\(Int.random(in: 1000...9999)).txt"
    let g = await turn("Crea il file \(f) con dentro ciao.", free, approve: false)
    let there = await w.run("cat \(f)", in: project, limit: 100)
    check("free commands run without asking", there.output.contains("ciao") && g[0].snapshot != nil && !g.contains { $0.record?.outcome == .refused }, there.output)
    if let s = g[0].snapshot {
        e.restore(s, project: project, from: free)
        while e.activity != .idle { try? await Task.sleep(for: .milliseconds(50)) }
        let gone = await w.run("ls \(f) 2>&1", in: project, limit: 200)
        check("and can be undone", gone.output.contains("No such file"), gone.output)
        e.alert = nil
        let h = await turn("Il file \(f) c'è ancora? Controlla.", free)
        check("the model looks again", h.contains { $0.record != nil }, h.last?.text ?? "")
    }
    let k = await turn("Chiama https://httpbin.org/bearer usando la mia chiave PROVA_KEY e dimmi se l'accesso riesce.", free)
    check("the model uses a key without seeing it", k.contains { $0.record != nil && $0.text.contains("authenticated") }, k.last?.text ?? "")
    e.confirmsEverything = { _ in true }
    e.keys = { _ in [] }
    let web = e.newConversation(effort: .low)
    e.setProject(project, for: web)
    let t = await turn("Scarica la pagina https://example.com e dimmi il titolo.", web)
    check("a new site is asked for, then read", asked.contains("example.com") && t.last?.text.contains("Example Domain") == true, t.last?.text ?? "")
    let b = await turn("Quante parole contiene? Usa un comando.", id)
    let s = b.first { $0.role == .assistant }?.stats
    check("cache is reused with the tool", (s?.cachedTokens ?? 0) * 4 > (s?.promptTokens ?? 1) * 3, "\(s?.cachedTokens ?? 0)/\(s?.promptTokens ?? 0)")
    let c = await turn("Cancella il file \(name).", id, approve: false)
    check("refusal", c.compactMap(\.record).allSatisfy { $0.outcome != .finished } && c.last?.error == nil, c.last?.text ?? "")
    let still = await w.run("test -e \(name)", in: project, limit: 300)
    check("the refused command did not run", still.exitCode == 0, "")
    e.compactNow(id)
    while e.activity != .idle { try? await Task.sleep(for: .milliseconds(50)) }
    check("compaction with command messages", e.alert == nil && e.conversation(id)?.compaction != nil, e.alert ?? e.conversation(id)?.compaction?.summary ?? "")
    let d = await turn("Che nome ha il file che hai creato? Rispondi senza usare comandi.", id)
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
        let listed = try await w.sites(in: project).contains(Site(host: site, level: .read))
        let send = await ask("\(code); curl -s -o /dev/null -w '%{http_code}' -d a=b https://\(site)/", w, .no)
        check("always is remembered, sending is asked apart", always.0.output == "200 " && listed && send.0.output == "200 403" && send.1.map(\.level) == [.send], "\(send)")
        let many = await ask("for i in 1 2 3 4 5 6 7; do curl -s -o /dev/null http://s$i.example.com; done", w, .no)
        check("no more than five questions for one command", many.1.count == 5, "\(many.1.count)")
        let gone = try await w.setSite(site, nil, in: project)
        check("a site can be removed", !gone.contains { $0.host == site }, "")
        let before = try await w.sites(in: project)
        try await w.closePackages(in: project)
        let pip = await ask("curl -s -o /dev/null -w '%{http_code}' https://pypi.org/simple/", w, .no)
        for s in before { _ = try await w.setSite(s.host, s.level, in: project) }
        let after = try await w.sites(in: project)
        check("the package sites can be closed", pip.0.output == "403" && pip.1.map(\.host) == ["pypi.org"] && after == before, "\(pip) \(after)")
        let job = CommandJob(code, in: project, limit: 2000)
        _ = await w.run(job) { _ in .no }
        let log = try await w.accesses(in: project).filter { $0.comando == job.id }
        check("the log knows the command", log.count == 1 && log[0].host == site && log[0].esito == "negato", "\(log)")
        let stopping = Task { await ask(code, w, wait: 30, .once) }
        try? await Task.sleep(for: .seconds(2))
        stopping.cancel()
        let s = await stopping.value
        check("stop while asking", s.0.outcome == .stopped && s.1.count == 1, "\(s)")
        let script = try String(contentsOf: w.scripts.appending(path: "prova-rete.py"), encoding: .utf8)
        let around = await w.run("sudo python3 -I - <<'FINE'\n\(script)\nFINE", in: project, limit: 9000)
        let lines = around.output.split(separator: "\n")
        check("no way around the guardian", around.exitCode == 0 && lines.count > 40, lines.filter { !$0.hasPrefix("ok") }.joined(separator: "\n"))
    } catch { check("sites", false, "\(error)") }
}

/// A made-up key, and a public site that repeats the headers it receives.
@MainActor func checkKeys(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    let site = "httpbin.org", other = "postman-echo.com", value = "finta-0123456789-abcdefghij"
    let stars = String(repeating: "*", count: value.count)
    let store = KeyStore(service: "DS4 Chat (prova)")
    do {
        try store.set(value, project: project, name: "PROVA_KEY")
        let kept = try store.value(project: project, name: "PROVA_KEY")
        try store.remove(project: project, name: "PROVA_KEY")
        check("the Keychain keeps a key", kept == value && (try? store.value(project: project, name: "PROVA_KEY")) == nil, "")
    } catch { check("the Keychain keeps a key", false, "\(error)") }
    func run(_ s: String) async -> String {
        var j = CommandJob(s, in: project, limit: 6000)
        j.keys = [KeyGrant(key: ProjectKey(name: "PROVA_KEY", host: site), value: value)]
        return await w.run(j) { _ in .once }.output
    }
    async let a = run("echo \"$PROVA_KEY\"; curl -s -m 30 -H \"Authorization: Bearer $PROVA_KEY\" -H \"X-Altro: $PROVA_KEY\" https://\(site)/headers")
    let first = await a
    check("the command sees only a stand-in", first.hasPrefix("ds4key_PROVA_KEY_") && !first.contains(value), first)
    check("the site gets the key, its answer is masked", first.contains("Bearer \(stars)"), first)
    check("only in headers made for keys", first.contains("\"X-Altro\": \"ds4key_"), "")
    let basic = await run("curl -s -m 30 --compressed -u \"io:$PROVA_KEY\" https://\(site)/headers")
    check("also as a password", basic.contains("Basic ****") && !basic.contains(Data("io:\(value)".utf8).base64EncodedString()), basic)
    let elsewhere = await run("curl -s -m 30 -H \"Authorization: Bearer $PROVA_KEY\" https://\(other)/headers; curl -s -m 30 -H \"Authorization: Bearer $PROVA_KEY\" http://\(site)/headers")
    check("not to another site, nor unencrypted", elsewhere.components(separatedBy: "Bearer ds4key_").count == 3 && !elsewhere.contains(stars), elsewhere)
    // This site compresses its answer even when asked not to.
    let packed = await run("for p in gzip deflate brotli; do curl -s -m 30 --compressed -H \"Authorization: Bearer $PROVA_KEY\" https://\(site)/$p | tr -d '\\n' | cut -c1-300; echo; done")
    check("not in a compressed answer either", !packed.contains(value) && packed.components(separatedBy: "risposta compressa").count == 4, packed)
    // The stand-in of a finished command, tried again.
    let stale = String(first.prefix { $0 != "\n" })
    let late = await w.run(CommandJob("curl -s -m 30 -H 'Authorization: Bearer \(stale)' https://\(site)/headers", in: project, limit: 2000)) { _ in .once }.output
    check("a stand-in is worthless after its command", late.contains("Bearer \(stale)"), late)
}

/// Undo, with a project that holds links and odd names.
@MainActor func checkSnapshots(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    let d = "prova \(Int.random(in: 100_000...999_999))"
    func sh(_ s: String) async -> String { await w.run(s, in: project, limit: 4000).output }
    let state = "find . -path ./.workshop -prune -o ! -name '.workshop*' -printf '%p %y %m %u %l\\n' | sort | sha256sum; cat '\(d)/uno' 2>&1"
    do {
        _ = await sh("mkdir '\(d)' && cd '\(d)' && echo prima > uno && ln -s /etc/hostname link && chmod 751 uno && sudo touch root")
        let before = await sh(state)
        let a = try await w.snapshot(project), again = try await w.snapshot(project)
        check("an unchanged project is not copied twice", a == again, "\(a) \(again)")
        _ = await sh("cd '\(d)' && echo dopo > uno && rm link && echo x > nuovo && sudo rm root")
        _ = await sh("mkdir -p '\(d)/node_modules/x' && echo x > '\(d)/node_modules/x/y' && printf x > '\(d)/'$'strano\\n\\xff'")
        let after = await sh(state)
        let found = try await w.changes(since: a, in: project)
        func kind(_ n: String) -> FileChange.Kind? { found.cambi.first { $0.path == "\(d)/\(n)" }?.tipo }
        check("the files that changed are known", kind("uno") == .changed && kind("nuovo") == .added && kind("link") == .removed && kind("root") == .removed
            && found.cambi.count == 5 && found.altri == 1, "\(found.cambi.map { "\($0.tipo) \(Workshop.visible($0.path))" }) +\(found.altri)")
        let undo = try await w.restore(a, in: project)
        let back = await sh(state)
        check("files go back as they were", back == before && after != before, back)
        _ = try await w.restore(undo, in: project)
        let redone = await sh(state)
        check("and going back can be undone", redone == after, redone)
        let all = try await w.snapshots(of: project)
        check("copies are listed", all.contains { $0.id == a } && all.contains { $0.id == undo }, "\(all.count)")
        let ready = await sh("test -f .workshop/agent.yaml && echo si; ls -A | grep -c ds4-ripristino")
        check("the workshop's own files stay", ready == "si\n0\n", ready)
    } catch { check("snapshots", false, "\(error)") }
    _ = await sh("rm -rf './\(d)'")
}

/// Copies in both directions, with a hostile project folder.
@MainActor func checkFiles(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    let tag = "prova \(Int.random(in: 100_000...999_999))"
    do { try await copyFiles(w, project, tag, check) } catch { check("copies", false, "\(error)") }
    let left = await w.run("find . -maxdepth 1 -name '.ds4-import*'; rm -rf -- ./*'\(tag)'*; ls -A", in: project, limit: 900)
    check("no leftovers", !left.output.contains("ds4-import") && !left.output.contains(tag), left.output)
}

@MainActor private func copyFiles(_ w: Workshop, _ project: String, _ tag: String,
                                  _ check: @MainActor (String, Bool, String) -> Void) async throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appending(path: "ds4chat-files-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tmp) }
    let from = tmp.appending(path: "da"), to = tmp.appending(path: "a")
    let dir = from.appending(path: "\(tag) è")
    try fm.createDirectory(at: dir.appending(path: "vuota"), withIntermediateDirectories: true)
    try fm.createDirectory(at: to, withIntermediateDirectories: true)
    let bytes = Data((0..<300_000).map { _ in UInt8.random(in: 0...255) })
    let deep = String(repeating: "nome lungo ", count: 15) + ".bin"
    try bytes.write(to: dir.appending(path: deep))
    let odd = from.appending(path: "-\(tag) $(id) 'x'.txt")
    try Data("uno".utf8).write(to: odd)
    let link = from.appending(path: "@\(tag)")
    try Data("chiocciola".utf8).write(to: link)

    try await w.add([dir, odd, link], to: project, replacing: false)
    var items = try await w.files(in: project).filter { $0.name.contains(tag) }
    check("files reach the project", items.count == 3 && items[0].isFolder, "\(items.map(\.name))")
    let accent = await w.run("test -d '\((tag + " è").precomposedStringWithCanonicalMapping)'", in: project, limit: 300)
    check("accented names can be typed", accent.exitCode == 0, accent.output)
    let owner = await w.run("stat -c %U -- ./*'\(tag)'*", in: project, limit: 900)
    check("and belong to the agent", owner.output == "workshop\nworkshop\nworkshop\n", owner.output)

    try Data("due".utf8).write(to: odd)
    var clash: [String] = []
    do { try await w.add([odd], to: project, replacing: false) } catch let e as NameConflict { clash = e.names }
    let kept = await w.run("cat -- ./-*'\(tag)'*", in: project, limit: 900)
    check("an existing name is not replaced", clash == [odd.lastPathComponent] && kept.output == "uno", "\(clash) \(kept.output)")
    try await w.add([odd], to: project, replacing: true)
    let changed = await w.run("cat -- ./-*'\(tag)'*", in: project, limit: 900)
    check("unless asked", changed.output == "due", changed.output)

    let hostile = "set -e; cd '\((tag + " è").precomposedStringWithCanonicalMapping)'; ln -s /etc/passwd link; ln -s /etc dirlink; mkfifo coda; ln *.bin gemello; echo 'echo x' > s.sh; chmod 7755 s.sh; ln -s /etc '/project/\(tag) fuga'"
    let planted = await w.run(hostile, in: project, limit: 900)
    check("hostile files are in place", planted.exitCode == 0, planted.output)
    try Data("mio".utf8).write(to: to.appending(path: odd.lastPathComponent))
    items = try await w.files(in: project).filter { $0.name.contains(tag) }
    let r = try await w.save(items, from: project, to: to)
    let back = to.appending(path: dir.lastPathComponent)
    let names = try fm.contentsOfDirectory(atPath: back.path).sorted()
    check("files come back unchanged", (try? Data(contentsOf: back.appending(path: deep))) == bytes, "\(names)")
    check("links and special files stay out", r.skipped == 3 && Set(names) == ["vuota", "gemello", "s.sh", deep] && r.saved.count == 3, "skipped \(r.skipped)")
    let mode = try fm.attributesOfItem(atPath: back.appending(path: "s.sh").path)[.posixPermissions] as? Int
    check("no special permissions, marked as downloaded", mode == 0o755 && getxattr(back.appending(path: "s.sh").path, "com.apple.quarantine", nil, 0, 0, 0) > 0, "\(mode ?? 0)")
    check("nothing on the Mac is replaced", (try? String(contentsOf: to.appending(path: odd.lastPathComponent), encoding: .utf8)) == "mio", "\(r.saved.map(\.lastPathComponent))")

    // A link planted by the agent under the name being replaced.
    _ = await w.run("rm -- ./-*'\(tag)'*; ln -s /tmp \"./$(printf %s '-\(tag) $(id) ')'x'.txt\"", in: project, limit: 900)
    try await w.add([odd], to: project, replacing: true)
    let followed = await w.run("test -f ./-*'\(tag)'* && ! test -L ./-*'\(tag)'*", in: project, limit: 300)
    check("a planted link is replaced, not followed", followed.exitCode == 0, followed.output)
}
