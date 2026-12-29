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
    func turn(_ text: String, _ id: UUID, approve: Bool = true) async -> [Message] {
        let before = e.conversation(id)!.messages.count
        e.send(text, to: id)
        let end = Date().addingTimeInterval(180)
        while Date() < end, !(e.activity == .idle && e.queue.isEmpty) {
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
