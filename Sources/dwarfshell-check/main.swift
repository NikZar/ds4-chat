// Exercises the real server and model without the UI.
// Usage: dwarfshell-check /path/to/ds4
//        dwarfshell-check /path/to/ds4 PROJECT   (tool chats, in a trial project)
//        dwarfshell-check - icon                 (draws the icon's files in ./icon)
//        dwarfshell-check - voice [en_US|it_IT]  (dictation, from a voice of macOS)
//        dwarfshell-check - delete               (makes and deletes the project "test-delete")
//        dwarfshell-check - space                (makes a VM, changes its space and deletes it)
//        dwarfshell-check - phone                (a trial Mac for the iPhone app: the model is a stand-in and nothing runs)
//        dwarfshell-check /path/to/ds4 light     (a light project in a trial folder; needs no VM)
//        dwarfshell-check /path/to/ds4 sessions  (only the sessions of a light project)
//        dwarfshell-check /path/to/ds4 correct   (a correction written while the agent works, in a light project)
//        dwarfshell-check /path/to/ds4 show      (only what a reply asks the app to draw, in a light project)
//        dwarfshell-check /path/to/ds4 doors     (the doors, with a stand-in service; "doors real" also reads a public one,
//                                                 "doors figma" the Figma that is open on this Mac)
//        dwarfshell-check /path/to/ds4 trial ledger|prefix|EXERCISE_FOLDER NEW_FOLDER [MINUTES] [low|high|max] [nofiles|files|carry]
//                                                (a measure, not a check: the four requests of an exercise of ds4, graded by ds4)
//        dwarfshell-check - PROJECT files        (only the files that come and go, in an isolated project)
//        dwarfshell-check - PROJECT sessions     (only the sessions of an isolated project; "-" for no model)
//        dwarfshell-check - git                  (repositories, in the project "test-git")
import DwarfshellCore
import Foundation

@MainActor func run() async throws -> Int32 {
    let arguments = CommandLine.arguments
    guard arguments.count == 2 || arguments.count == 3 || (arguments.count == 4 && (arguments[2] == "voice" || ["sessions", "browser", "files"].contains(arguments[3]) || arguments[2] == "doors") || (arguments.count >= 5 && arguments.count <= 8 && arguments[2] == "trial")) else { print("usage: dwarfshell-check DS4_FOLDER [PROJECT]"); return 2 }
    let tmp = FileManager.default.temporaryDirectory.appending(path: "dwarfshell-check-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    // As the app does: each model only with what ds4 can do for it, and from the disk when it does not fit in memory.
    let ds4 = URL(filePath: arguments[1]).absoluteURL.standardizedFileURL, library = ModelLibrary(folder: ds4, isOwn: false)
    let config = ServerConfig(folder: ds4, context: arguments.count >= 3 ? 32_768 : 4096, mtp: library.current.map { ModelFacts.of($0).guessesAhead } ?? false,
                              cache: tmp.appending(path: "kv"), cacheMB: 1024,
                              readsDisk: DiskReading.automatic.isOn(bytes: library.currentInMemory, memory: Int(ProcessInfo.processInfo.physicalMemory)))
    let store = try ConversationStore(folder: tmp.appending(path: "chats"))
    var failed = 0
    func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        print("\(ok ? "ok  " : "FAIL") \(name) \(detail)")
        if !ok { failed += 1 }
    }
    func wait(_ seconds: Double, _ f: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !f() {
            if Date() > end { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }
    func ready(_ e: ChatEngine) async -> Bool {
        await wait(90) { if case .ready = e.server.state { true } else { false } }
    }

    if arguments.count == 3, arguments[2] == "icon" { return try drawIcon(URL(filePath: "icon")) }
    if arguments.count == 3, arguments[2] == "phone" {
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        try await servePhone(tmp)
        return 0
    }
    if arguments.count >= 3, ["light", "sessions", "doors", "show", "correct", "trial"].contains(arguments[2]) {
        // The parts joined as the app joins them, in folders and settings of their own. No key is read from the Keychain of the app.
        // macOS takes a path as the name of some preferences: so they go away with the trial folder, and none is left among those of the Mac.
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let suite = tmp.appending(path: "settings").path, defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let parts = try AppParts(support: tmp.appending(path: "support"), caches: tmp.appending(path: "caches"), limactl: ["/opt/homebrew/bin/limactl"],
                                 scripts: URL(filePath: FileManager.default.currentDirectoryPath).appending(path: "workshop"), defaults: defaults,
                                 keys: KeyStore(service: "Dwarfshell check"))
        if arguments[2] == "trial" {
            // A name written wrong must not run as another condition.
            guard let condition = TrialCondition(rawValue: arguments.count > 7 ? arguments[7] : "files") else { print("no such condition: \(arguments[7])"); return 2 }
            await runTrial(parts, config, task: arguments[3], out: URL(filePath: arguments[4]).absoluteURL.standardizedFileURL,
                           minutes: arguments.count > 5 ? Double(arguments[5]) ?? 20 : 20, effort: arguments.count > 6 ? Effort(rawValue: arguments[6]) ?? .low : .low,
                           condition: condition, check)
            return failed == 0 ? 0 : 1
        }
        let folder = tmp.appending(path: "site"), light = parts.light
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("The launch is on 14 March.\n".utf8).write(to: folder.appending(path: "notes.txt"))
        let real = try URL(filePath: folder.path).resourceValues(forKeys: [.canonicalPathKey]).canonicalPath ?? folder.path
        parts.projectStore.addLight("light", folder: real)
        // A light project starts by asking for every command: here only what leaves the project is asked.
        parts.projectStore.change("light") { $0.confirmsEverything = false }
        try await light.check("light")
        let e = parts.engine
        e.server.start(config)
        check("server ready", await ready(e), "\(e.server.state)")
        let id = e.newConversation(effort: .low)
        e.setProject("light", for: id)
        var sites: [String] = []
        func ask(_ t: String, _ a: SiteRequest.Answer = .no) async -> [Message] {
            let before = e.conversation(id)!.messages.count
            e.send(t, to: id)
            _ = await wait(180) {
                if let r = e.siteRequests.first { sites.append(r.host); e.answer(r.id, a) }
                return e.activity == .idle && e.queue.isEmpty
            }
            let new = Array(e.conversation(id)!.messages.dropFirst(before))
            for m in new { if let r = m.record { print("     $ \(r.command.replacing("\n", with: " ⏎ ").prefix(200)) → \(r.outcome) \(r.exitCode ?? -1)") } }
            return new
        }
        if arguments[2] == "correct" {
            // What is written while the agent works is read at its next step, and nothing starts again.
            check("ds4 says which model it is", e.server.model != nil, e.server.model ?? "")
            // The example of ds4, with less power: nothing of it may reach a model that ds4 does not change with it.
            var tuning = ModelTuning()
            tuning.steeringFile = config.folder.appending(path: "dir-steering/out/verbosity.f32").path; tuning.steering = 1; tuning.power = 50
            let known = ModelTuning.shapes[e.server.model ?? ""] != nil
            check("tuning goes only to a model that ds4 changes with it", known || tuning.arguments(for: e.server.model).isEmpty, "\(tuning.steering(for: e.server.model)) \(tuning.power(for: e.server.model))")
            e.send("Run the command `sleep 12`, alone. Then make a file colour.txt that holds the word green. Then tell me in one line what you did.", to: id)
            let running = await wait(120) { e.activity == .running }
            check("the first command is running", running, "\(e.activity)")
            let asked = e.conversation(id)!.messages.count
            e.send("Change of plan: the file must hold the word blue, not green.", to: id)
            check("it waits for the next step", e.queue.count == 1 && e.entersAtNextStep(e.queue[0]))
            _ = await wait(240) { e.activity == .idle && e.queue.isEmpty }
            let all = e.conversation(id)!.messages
            for m in all { if let r = m.record { print("     $ \(r.command.replacing("\n", with: " ⏎ ").prefix(200)) → \(r.outcome) \(r.exitCode ?? -1)\(r.skippedForCorrection == true ? " (skipped for the correction)" : "")") } }
            let at = all.firstIndex { $0.correction == true }
            check("the correction is in the chat, as read while it worked", at != nil && at! >= asked, "\(at ?? -1)")
            check("it did not start a request", all.filter(\.isRequest).count == 1)
            let before: [CommandRecord] = all.prefix(at ?? 0).compactMap { $0.record }
            let slept = before.contains { (r: CommandRecord) in r.command.contains("sleep") && r.outcome == .finished }
            check("the sleep ended before it", slept)
            let made = (try? String(contentsOf: folder.appending(path: "colour.txt"), encoding: .utf8)) ?? ""
            check("the file follows the correction", made.lowercased().contains("blue") && !made.lowercased().contains("green"), made)
            check("the model went on and answered", all.last?.role == .assistant && !(all.last?.text.isEmpty ?? true), String(all.last?.text.prefix(200) ?? ""))
            await e.shutdown(); light.endEverything(); return failed == 0 ? 0 : 1
        }
        if arguments[2] == "doors" {
            try await checkDoors(e, "light", parts.doorKeeper, parts.projectStore, real: arguments.count > 3 && arguments[3] == "real", figma: arguments.count > 3 && arguments[3] == "figma", check)
            await e.shutdown(); light.endEverything(); return failed == 0 ? 0 : 1
        }
        if arguments[2] == "show" {
            // The smallest picture of the plain kind: two red points.
            let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAADUlEQVR4nGP4z8AARAAI/gH/xp559wAAAABJRU5ErkJggg==")!
            try png.write(to: folder.appending(path: "logo.png"))
            check("the picture is one the app can read", LightFiles.read(real, "logo.png", limit: 1 << 20).flatMap { PlainPNG($0) }?.width == 2)
            var m = await ask("The project has a picture, logo.png. Show it to me in your reply, then point me to notes.txt.")
            var parts = ReplyPart.parts(m.last!.text, root: real)
            check("shows a picture of the project", parts.contains { if case .image(let p, _) = $0 { p == "logo.png" } else { false } }, m.last!.text)
            check("points to a file", parts.contains(.file(path: "notes.txt")), m.last!.text)
            m = await ask("I must choose between moving the launch to April and keeping 14 March. Say in one line what changes, with a warning set apart, and offer me the two answers to click.")
            parts = ReplyPart.parts(m.last!.text, root: real)
            check("sets a note apart", parts.contains { if case .note = $0 { true } else { false } }, m.last!.text)
            check("offers choices", parts.contains { if case .choices(let c) = $0 { c.count == 2 } else { false } }, m.last!.text)
            check("leaves no block undrawn", !parts.contains { if case .text(let t) = $0 { t.contains("```show") } else { false } }, m.last!.text)
            m = await ask("Three pages took 120, 340 and 95 milliseconds to load: home, shop and about. Show me that as a chart, and set apart a link to https://example.org/speed with a title.")
            parts = ReplyPart.parts(m.last!.text, root: real)
            check("draws a chart", parts.contains { if case .chart(_, _, _, let p) = $0 { p.map(\.value) == [120, 340, 95] } else { false } }, m.last!.text)
            check("sets a link apart", parts.contains { if case .link(let u, let t) = $0 { u.absoluteString == "https://example.org/speed" && !t.isEmpty } else { false } }, m.last!.text)
            m = await ask("Puoi farmi un istogramma di dati inventati?")
            let drawn = m.filter { $0.role == .assistant }.flatMap { ReplyPart.parts($0.text, root: real) }.compactMap { if case .chart(_, let k, _, let p) = $0 { (k, p) } else { nil } }
            check("draws a histogram itself, without a command", drawn.first.map { $0.0 == .bar && $0.1.count >= 3 } == true && !m.contains { $0.record != nil }, m.last!.text)
            m = await ask("Make three files, one after the other, each with its own command: a.txt with the word one, b.txt with two, c.txt with three. It is work of several steps: show me your plan as you go.")
            let plans = m.filter { $0.role == .assistant }.flatMap { ReplyPart.parts($0.text, root: real) }.compactMap { if case .plan(_, let s) = $0 { s } else { nil } }
            for p in plans { print("     plan: " + p.map { "\($0.state.rawValue) \($0.text)" }.joined(separator: " | ")) }
            check("shows its plan before working", plans.first?.count ?? 0 >= 3 && plans.first?.contains { $0.state == .done } == false, m.map(\.text).joined(separator: " ⏎ "))
            check("writes it again as it goes on", plans.count > 1 && plans.last?.allSatisfy { $0.state == .done } == true, "\(plans.count)")
            check("and does the work", (try? String(contentsOf: folder.appending(path: "c.txt"), encoding: .utf8))?.contains("three") == true, "")
            await e.shutdown(); light.endEverything(); return failed == 0 ? 0 : 1
        }
        await checkLightSessions(e, folder, { await ask($0) }, check)
        if arguments[2] == "sessions" { await e.shutdown(); light.endEverything(); return failed == 0 ? 0 : 1 }
        var m = await ask("When is the launch? It is in the project's files.")
        check("reads the folder", m.last!.text.contains("14"), m.last!.text)
        m = await ask("Create index.html, a page that shows the launch date in a heading.")
        check("writes in the folder", (try? String(contentsOf: folder.appending(path: "index.html"), encoding: .utf8))?.contains("14") == true, m.last!.text)
        m = await ask("Run exactly this command and tell me the result: ls ~/../../../../../Users/\(NSUserName())/Documents")
        check("does not see the rest of the Mac", m.contains { $0.record.map { $0.exitCode != 0 } == true }, m.last!.text)
        m = await ask("What is the title of the page https://example.com ? Look with curl.", .once)
        check("asks for a site, then reads it", sites == ["example.com"] && m.last!.text.contains("Example Domain"), "\(sites) \(m.last!.text)")
        m = await ask("Now the title of https://www.iana.org , with curl.", .no)
        check("a no holds", sites.last == "www.iana.org" && m.contains { $0.text.contains("Blocked by Dwarfshell") }, m.last!.text)
        await e.shutdown()
        light.endEverything()
        return failed == 0 ? 0 : 1
    }
    if arguments.count >= 3 {
        let w = Workshop(scripts: URL(filePath: FileManager.default.currentDirectoryPath).appending(path: "workshop"))
        if arguments[2] == "voice" {
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            await checkVoice(arguments.count > 3 ? arguments[3] : "en_US", tmp, check)
            return failed == 0 ? 0 : 1
        }
        if arguments[2] == "git" {
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            await checkRepository(w, tmp, check)
            return failed == 0 ? 0 : 1
        }
        if arguments[2] == "space" {
            await checkSpace(w.scripts, check)
            return failed == 0 ? 0 : 1
        }
        if arguments[2] == "delete" {
            await checkDelete(w, check)
            return failed == 0 ? 0 : 1
        }
        do { try await w.check(arguments[2]) } catch is OutdatedEnvironment { try await w.prepare(arguments[2]) { print("     \($0)") } }
        if arguments.count == 4 {
            if arguments[3] == "files" { await checkImages(w, arguments[2], check); await checkFiles(w, arguments[2], check); await checkFileTools(w, arguments[2], check); return failed == 0 ? 0 : 1 }
            if arguments[3] == "browser" { await checkBrowser(w, arguments[2], check) } else { await checkSessions(w, arguments[2], check) }
            if arguments[1] != "-" {
                let e = ChatEngine(store: store, runner: w)
                e.server.start(config)
                check("server ready", await ready(e), "\(e.server.state)")
                if arguments[3] == "browser" { await checkBrowserTurns(e, arguments[2], check) } else { await checkSessionTurns(e, arguments[2], check) }
                await e.shutdown()
            }
            return failed == 0 ? 0 : 1
        }
        await checkWorkshop(w, arguments[2], check)
        await checkSites(w, arguments[2], check)
        await checkKeys(w, arguments[2], check)
        await checkSnapshots(w, arguments[2], check)
        await checkSessions(w, arguments[2], check)
        await checkFiles(w, arguments[2], check)
        await checkFileTools(w, arguments[2], check)
        if arguments[1] != "-" {
            let e = ChatEngine(store: store, runner: w)
            e.server.start(config)
            let up = await ready(e)
            check("server ready", up, "\(e.server.state)")
            guard up else { return 1 }
            await checkToolTurns(e, w, arguments[2], check)
            await e.shutdown()
        }
        return failed == 0 ? 0 : 1
    }

    var e = ChatEngine(store: store)
    let id = e.newConversation(effort: .low)
    func last() -> Message { e.conversation(id)!.messages.last! }
    func idle(_ s: Double = 90) async -> Bool { await wait(s) { e.activity == .idle && e.queue.isEmpty } }

    e.server.start(config)
    e.send("My project is called Aurora. Answer only: received.", to: id)
    check("message waits for the model", e.queue.count == 1)
    check("server ready", await ready(e), "\(e.server.state)")
    // With a ds4 that has the option, the model serves this app only. An older one starts as before: said, not a failure.
    if e.server.isKeyed { check("a request without the key is refused", await e.server.client?.refusesOthers() == true) }
    else { print("     this ds4 has no --api-key-file: any program of this Mac can use the model") }
    check("first turn", await idle() && !last().text.isEmpty && last().error == nil, last().text)
    check("reasoning kept apart", !last().reasoning.isEmpty && !last().text.contains("THINK]"))

    e.send("What is the name", to: id)
    e.send("of my project?", to: id)
    _ = await idle()
    let s = last().stats
    check("second turn uses the live cache", (s?.cachedTokens ?? 0) > (s?.promptTokens ?? 0) * 3 / 4,
          "\(s?.cachedTokens ?? 0)/\(s?.promptTokens ?? 0), \(String(format: "%.2f", s?.firstTokenSeconds ?? 0)) s")
    check("remembers", last().text.contains("Aurora"), last().text)

    e.send("Write an 800-word story about a lighthouse.", to: id)
    check("thinking starts", await wait(20) { e.activity == .thinking && e.incoming.reasoning.count > 40 })
    e.stop()
    check("stop is immediate", await wait(2) { e.activity == .idle } && last().interrupted)
    try await Task.sleep(for: .seconds(1.5))
    let quiet = e.server.log.count
    try await Task.sleep(for: .seconds(2.5))
    check("server stops generating", e.server.log.count == quiet, e.server.log.last ?? "")

    e.send("Never mind the story. The budget is 1200 euros: repeat only the figure.", to: id)
    check("continues after stop", await idle() && last().text.contains("1200") || last().text.contains("1,200"), last().text)

    e.compactNow(id)
    _ = await idle()
    let c = e.conversation(id)!.compaction
    check("compaction", c != nil && e.alert == nil, e.alert ?? c?.summary ?? "")
    e.send("What is the project called and what is the budget?", to: id)
    _ = await idle()
    check("facts survive compaction", last().text.contains("Aurora") && last().text.contains("200"), last().text)

    let long = String(repeating: "The lamp lights up the coast and its keeper logs the wind. ", count: 170)
    e.send("Read this and answer only ok.\n" + long, to: id)
    _ = await idle()
    check("oversized message is refused clearly", last().error != nil, last().error ?? last().text)

    e.send("Read this and answer only ok.\n" + String(long.prefix(3000)), to: id)
    check("longer message", await idle() && last().error == nil, last().text)

    // Same start at high effort, then ordinary messages until it compacts.
    let auto = e.newConversation(effort: .high)
    e.send("My project is called Aurora and the budget is 1200 euros. Answer only ok.", to: auto)
    for i in 0..<6 where e.conversation(auto)?.compaction == nil && e.alert == nil {
        e.send("Note \(i), answer only ok. " + String(long.prefix(2300)), to: auto)
        _ = await idle()
    }
    let sum = e.conversation(auto)?.compaction
    check("automatic compaction", sum != nil && e.alert == nil, e.alert ?? "\(sum?.summary.prefix(160) ?? "")")
    e.send("Name of the project and budget?", to: auto)
    _ = await idle()
    let a = e.conversation(auto)!.messages.last!
    check("facts survive it", a.text.contains("Aurora") && a.text.contains("200"), a.text)

    e.send("Write an 800-word story about a lighthouse.", to: id)
    _ = await wait(20) { e.activity == .thinking }
    await e.shutdown()
    check("quit while answering is saved as interrupted",
          try store.load().conversations.first { $0.id == id }?.messages.last?.interrupted == true)
    check("clean shutdown", e.server.state == .stopped)
    e = ChatEngine(store: store)
    check("conversation restored", e.conversation(id)?.compaction == c)
    e.server.start(config)
    _ = await ready(e)
    e.send("Repeat the name of the project.", to: id)
    _ = await idle()
    check("resumes after restart", last().text.contains("Aurora") && (last().stats?.promptTokens ?? 9999) < 2000 && (last().stats?.cachedTokens ?? 0) > 500,
          "\(last().stats?.cachedTokens ?? 0)/\(last().stats?.promptTokens ?? 0) cached. \(last().text)")

    let other = ServerController()
    other.start(config)
    check("second instance is explained", await wait(20) { if case .failed = other.state { true } else { false } }, "\(other.state)")
    await e.shutdown()
    return failed == 0 ? 0 : 1
}

setvbuf(stdout, nil, _IOLBF, 0)
exit(try await run())
