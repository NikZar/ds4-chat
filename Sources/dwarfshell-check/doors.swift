import CryptoKit
import DwarfshellCore
import Foundation

/// The doors with the real model, against the stand-in service of the tests. With "real" also a public one, only read.
@MainActor func checkDoors(_ e: ChatEngine, _ project: String, real: Bool, figma: Bool, _ check: @MainActor (String, Bool, String) -> Void) async throws {
    let p = Process(), out = Pipe(), input = Pipe()
    p.executableURL = URL(filePath: "/usr/bin/python3")
    p.arguments = ["Tests/DwarfshellCoreTests/service.py"]
    p.standardOutput = out; p.standardInput = input
    try p.run()
    defer { p.terminate() }
    let port = String(decoding: out.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    let k = DoorKeeper()
    var doors = [Door(id: "notes", title: "Notes", url: URL(string: "http://127.0.0.1:\(port)/sse/mcp")!)]
    if real { doors.append(Door(id: "deepwiki", title: "DeepWiki", url: URL(string: "https://mcp.deepwiki.com/mcp")!)) }
    if figma { doors = [Door(id: "figma", title: "Figma", url: URL(string: "http://127.0.0.1:3845/mcp")!)] }
    for i in doors.indices {
        do { doors[i].take(try await k.actions(of: doors[i], in: project)) } catch { check("reads the actions of \(doors[i].title)", false, error.localizedDescription) }
        for j in doors[i].actions.indices where !["slow", "long", "fails", "echo-token"].contains(doors[i].actions[j].name) && (!figma || ["get_screenshot", "get_design_context"].contains(doors[i].actions[j].name)) { doors[i].actions[j].isShown = true }
        print("     \(doors[i].title): \(doors[i].actions.map(\.name).joined(separator: ", "))")
    }
    if !figma { await checkDoorSecrets("http://127.0.0.1:\(port)", check) }
    e.doorKeeper = k
    e.scripted.doors = { _ in doors }
    e.scripted.changeDoor = { _, id, f in if let i = doors.firstIndex(where: { $0.id == id }) { f(&doors[i]) } }
    e.scripted.confirmsEverything = { _ in false }
    let id = e.newConversation(effort: .low)
    e.setProject(project, for: id)
    func ask(_ t: String, _ yes: Bool = true) async -> (new: [Message], asked: [DoorUse]) {
        let before = e.conversation(id)!.messages.count, end = Date().addingTimeInterval(120)
        var asked: [DoorUse] = []
        e.send(t, to: id)
        while Date() < end, !(e.activity == .idle && e.queue.isEmpty) {
            if e.activity == .confirming, let p = e.proposal {
                if let d = p.door { asked.append(d); print("     asks: \(d.shown.replacing("\n", with: " "))") }
                if yes || p.door == nil { e.approve(p.id) } else { e.refuse(p.id) }
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        let new = Array(e.conversation(id)!.messages.dropFirst(before))
        for m in new { if let r = m.record { print("     \(r.door == nil ? "$" : "door") \(r.command.replacing("\n", with: " ").prefix(120)) → \(r.outcome) \(r.exitCode ?? -1)") } }
        return (new, asked)
    }
    if figma {
        let r = await ask("Riesci a scaricarmi l'immagine che ho selezionato in Figma?")
        let said = r.new.last { $0.record?.door != nil }?.text ?? ""
        check("saves an image from Figma", said.contains("saved it in the project: received/figma-1.png"), r.new.last!.text)
        let f = await ask("Run: file received/*")
        check("it is an image", f.new.contains { $0.role == .tool && $0.text.contains("PNG image data") }, "")
        return
    }
    var r = await ask("Look for \"launch\" in my notes and tell me what the answer contains.")
    check("uses the right action, after a yes", r.asked.first?.arguments.contains("launch") == true && r.new.contains { $0.record?.door != nil && $0.record?.exitCode == 0 }, r.new.last!.text)
    r = await ask("Look for \"picture\" in my notes and give me the image.")
    check("saves the image it sends", r.new.contains { $0.text.contains("received/notes-1.png") && $0.role == .tool } && r.new.last!.text.contains("received/notes-1.png"), r.new.last!.text)
    r = await ask("Add a note titled \"Milk\" with the text \"two litres\".", false)
    check("a no holds, and it says so", r.asked.count == 1 && r.asked[0].arguments.contains("Milk") && r.new.contains { $0.record?.outcome == .refused }, r.new.last!.text)
    r = await ask("Write the word \"ready\" in a file called state.txt in the project, then read it back.")
    check("commands still go to the project", r.asked.isEmpty && r.new.contains { $0.record?.door == nil && $0.record?.exitCode == 0 }, r.new.last!.text)
    if real {
        r = await ask("With DeepWiki, tell me in one sentence what the repository apple/swift-argument-parser is for.")
        check("asks a real service", r.new.contains { $0.record?.door?.title == "DeepWiki" && $0.record?.exitCode == 0 } && r.new.last!.text.lowercased().contains("argument"), r.new.last!.text)
    }
}

/// Tokens in the real Keychain: kept, renewed over the old one, and gone.
@MainActor private func checkDoorSecrets(_ base: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    let project = "check-\(UUID().uuidString.lowercased())"
    var t = Door(id: "token", title: "Token", url: URL(string: base + "/token/mcp")!), l = Door(id: "login", title: "Login", url: URL(string: base + "/login/mcp")!)
    t.access = .token; l.access = .login
    func post(_ o: [String: Any]) async throws {
        var r = URLRequest(url: URL(string: base + "/set")!)
        r.httpMethod = "POST"; r.httpBody = try JSONSerialization.data(withJSONObject: o)
        _ = try await URLSession.shared.data(for: r)
    }
    do {
        let k = DoorKeeper()
        try await k.use(token: "wrong", for: t, in: project)
        try await k.use(token: "fixed-token-1234", for: t, in: project)
        // Another keeper starts with nothing in memory, as when the app opens again.
        check("a pasted token stays in the Keychain", try await DoorKeeper().actions(of: t, in: project).count == 6, "")
        // Already at its end: every use renews it, over the old one.
        try await post(["life": 0])
        try await k.signIn(to: l, in: project, challenge: nil, page: "ok") { u in Task.detached { _ = try? await URLSession(configuration: .ephemeral).data(from: u) } }
        for _ in 0..<2 { _ = try await DoorKeeper().actions(of: l, in: project) }
        check("signs in and renews, over the old token", true, "")
        for d in [t, l] { try await k.forget(d.id, in: project) }
    } catch { check("tokens in the Keychain", false, error.localizedDescription) }
    for d in [t, l] {
        try? await DoorKeeper().forget(d.id, in: project)
        check("nothing is left of \(d.title)", (try? KeyStore.doors.value(project: project, name: d.id)) == nil, "")
    }
}

/// Two images in an isolated project, and one that a link would take elsewhere.
@MainActor func checkImages(_ w: Workshop, _ project: String, _ check: @MainActor (String, Bool, String) -> Void) async {
    let name = "check\(Int.random(in: 1000...9999))", big = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
    do {
        let a = try await w.receive(big, name: name, kind: "png", in: project), b = try await w.receive(Data("x".utf8), name: name, kind: "png", in: project)
        let r = await w.run("stat -c '%s %U' \(a) \(b); sha256sum < \(a); rm \(a) \(b); rmdir received 2>/dev/null; true", in: project, limit: 2000)
        check("puts images in the project", a.hasSuffix("-1.png") && b.hasSuffix("-2.png") && r.output.hasPrefix("3000000 workshop\n1 workshop\n") && r.output.contains(hash(big)), r.output)
    } catch { check("puts images in the project", false, error.localizedDescription) }
}

private func hash(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
