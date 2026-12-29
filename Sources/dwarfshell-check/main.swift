// Exercises the real server and model without the UI.
// Usage: dwarfshell-check /path/to/ds4
//        dwarfshell-check /path/to/ds4 PROJECT   (tool chats, in a trial project)
//        dwarfshell-check - icon                 (draws the icon's files in ./icon)
//        dwarfshell-check - voice [en_US|it_IT]  (dictation, from a voice of macOS)
//        dwarfshell-check - delete               (makes and deletes the project "test-delete")
//        dwarfshell-check - space                (makes a VM, changes its space and deletes it)
//        dwarfshell-check - phone                (a trial Mac for the iPhone app: the model is a stand-in and nothing runs)
//        dwarfshell-check - git                  (repositories, in the project "test-git")
import DwarfshellCore
import Foundation

@MainActor func run() async throws -> Int32 {
    let arguments = CommandLine.arguments
    guard arguments.count == 2 || arguments.count == 3 || (arguments.count == 4 && arguments[2] == "voice") else { print("usage: dwarfshell-check DS4_FOLDER [PROJECT]"); return 2 }
    let tmp = FileManager.default.temporaryDirectory.appending(path: "dwarfshell-check-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let config = ServerConfig(folder: URL(filePath: arguments[1]).absoluteURL.standardizedFileURL, context: arguments.count == 3 ? 32_768 : 4096, mtp: true,
                              cache: tmp.appending(path: "kv"), cacheMB: 1024)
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
        try await w.check(arguments[2])
        await checkWorkshop(w, arguments[2], check)
        await checkSites(w, arguments[2], check)
        await checkKeys(w, arguments[2], check)
        await checkSnapshots(w, arguments[2], check)
        await checkFiles(w, arguments[2], check)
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
