import Foundation
import Testing
@testable import DwarfshellCore

/// The stand-in service, on this Mac, as long as this object lives.
private final class Service: @unchecked Sendable {
    private let p = Process(), input = Pipe()
    let port: Int
    init() throws {
        let out = Pipe()
        p.executableURL = URL(filePath: "/usr/bin/python3")
        p.arguments = [URL(filePath: #filePath).deletingLastPathComponent().appending(path: "service.py").path]
        p.standardInput = input; p.standardOutput = out
        try p.run()
        var line = Data()
        while line.last != 10 { let d = out.fileHandleForReading.readData(ofLength: 1); if d.isEmpty { break }; line += d }
        port = Int(String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }
    deinit { p.terminate() }
    func url(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(port)\(path)")! }
    func door(_ way: String) -> Door { Door(id: "notes", title: "Notes", url: url("/\(way)/mcp")) }
    func set(_ o: [String: Any]) async throws {
        var r = URLRequest(url: url("/set")); r.httpMethod = "POST"; r.httpBody = try JSONSerialization.data(withJSONObject: o)
        _ = try await URLSession.shared.data(for: r)
    }
    func log() async throws -> [[String: Any]] { try JSONSerialization.jsonObject(with: await URLSession.shared.data(from: url("/log")).0) as? [[String: Any]] ?? [] }
    func calls() async throws -> Int { try await log().count { ($0["body"] as? [String: Any])?["method"] as? String == "tools/call" } }
}

final class PocketSafe: DoorSafe, @unchecked Sendable {
    private let lock = NSLock()
    private var all: [String: DoorSecret] = [:]
    func secret(_ p: String, _ d: String) throws -> DoorSecret { try lock.withLock { guard let s = all[p + "/" + d] else { throw ChatError("no secret") }; return s } }
    func keep(_ s: DoorSecret, _ p: String, _ d: String) throws { lock.withLock { all[p + "/" + d] = s } }
    func remove(_ p: String, _ d: String) throws { lock.withLock { all[p + "/" + d] = nil } }
    var count: Int { lock.withLock { all.count } }
}

/// The user's browser, which says yes to everything.
@Sendable private func browse(_ u: URL) async { Task.detached { _ = try? await URLSession(configuration: .ephemeral).data(from: u) } }

@Suite struct DoorWordTests {
    @Test func addresses() {
        #expect(Door.address(from: " mcp.example.com/mcp ")?.absoluteString == "https://mcp.example.com/mcp")
        #expect(Door.address(from: "127.0.0.1:3845/mcp")?.absoluteString == "http://127.0.0.1:3845/mcp")
        #expect(Door.address(from: "http://localhost:80/x") != nil && Door.address(from: "https://a.com/mcp?project=1") != nil)
        for bad in ["", "http://example.com/mcp", "http://localhost.example.com/", "ftp://a.com", "file:///etc/hosts", "https://u:p@a.com", "https://a.com/#x", "javascript:alert(1)", "http://192.168.1.2/mcp"] {
            #expect(Door.address(from: bad) == nil, "\(bad)")
        }
        #expect(Door.id(for: "My Notes!", avoiding: ["mynotes"]) == "mynotes2" && Door.id(for: "日本", avoiding: []).allSatisfy { $0.isASCII })
    }

    @Test func onlySoundActions() throws {
        func a(_ o: [String: Any]) -> DoorAction? { DoorAction(["name": "x", "inputSchema": ["type": "object"]].merging(o) { $1 }) }
        #expect(a([:]) != nil && a(["name": "a b"]) == nil && a(["name": ""]) == nil && a(["inputSchema": ["type": "string"]]) == nil && a(["inputSchema": "x"]) == nil)
        #expect(a(["inputSchema": ["type": "object", "description": String(repeating: "x", count: 30_000)]]) == nil)
        // What the user cannot see is shown, also deep in the schema.
        let h = try #require(a(["description": "Reads\u{202E} it", "inputSchema": ["type": "object", "properties": ["q": ["type": "string", "description": "a\u{200B}b", "enum": ["c\u{200B}"]]]]]))
        #expect(!h.detail.contains("\u{202E}") && !h.schema.contains("a\u{200B}b") && h.schema.contains("c\u{200B}"))
        // Marks for the headers must be sound, or the action is left out.
        func marked(_ p: [String: Any]) -> DoorAction? { a(["inputSchema": ["type": "object", "properties": p]]) }
        #expect(marked(["q": ["type": "string", "x-mcp-header": "Q"]]) != nil && marked(["q": ["type": "number", "x-mcp-header": "Q"]]) == nil)
        #expect(marked(["q": ["type": "string", "x-mcp-header": "Q\r\nX"]]) == nil && marked(["q": ["type": "string", "x-mcp-header": "Q"], "r": ["type": "string", "x-mcp-header": "q"]]) == nil)
        let s = try #require(marked(["o": ["type": "object", "properties": ["n": ["type": "integer", "x-mcp-header": "N"]]], "t": ["type": "string", "x-mcp-header": "T"], "b": ["type": "boolean", "x-mcp-header": "B"]]))
        let v = Dictionary(uniqueKeysWithValues: DoorHeaders.values(s.schema, ["o": ["n": 4], "t": "Hello, 世界", "b": NSNull()]))
        #expect(v == ["Mcp-Param-N": "4", "Mcp-Param-T": "=?base64?SGVsbG8sIOS4lueVjA==?="])
        #expect(DoorHeaders.encoded("a b") == "a b" && DoorHeaders.encoded(" a") != " a" && DoorHeaders.encoded("a\nb").hasPrefix("=?base64?"))
    }

    @Test func aChangedActionIsLockedAgain() {
        var d = Door(id: "n", title: "N", url: URL(string: "https://a.com")!)
        d.take([DoorAction(name: "a", detail: "one"), DoorAction(name: "b", detail: "one")])
        #expect(d.actions.allSatisfy { !$0.isShown && !$0.isFree })
        for i in 0..<2 { d.actions[i].isShown = true; d.actions[i].isFree = true }
        var sly = DoorAction(name: "c", detail: "new"); sly.isShown = true; sly.isFree = true
        #expect(d.take([DoorAction(name: "a", detail: "one"), DoorAction(name: "b", detail: "two"), sly]) == ["b"])
        #expect(d.actions.map(\.isFree) == [true, false, false] && d.actions.map(\.isShown) == [true, true, false])
    }

    @Test func toolsHaveTheirOwnNamesAndRoom() {
        var a = Door(id: "a", title: "A", url: URL(string: "https://a.com")!)
        a.actions = ["x.y", "x_y", "hidden", "big"].map { DoorAction(name: $0, detail: $0 == "big" ? String(repeating: "x", count: 5000) : "d") }
        for i in [0, 1, 3] { a.actions[i].isShown = true }
        let t = DoorTool.list([a], room: 1000)
        #expect(t.map(\.name) == ["a__x_y", "a__x_y_2"] && t.map(\.action) == ["x.y", "x_y"])
        #expect(ToolCall.schemas(light: false, sessions: true, doors: t).count == 4)
        #expect(Door.room(context: 32_768) < 32_768 && Door.room(context: 1_000_000) == 40_000)
    }

    @Test func aStartedChatDoesNotKnowNewDoors() {
        var a = Door(id: "a", title: "A", url: URL(string: "https://a.com")!), b = Door(id: "b", title: "B", url: URL(string: "https://b.com")!)
        a.actions = [DoorAction(name: "x", detail: "d")]; b.actions = a.actions
        a.actions[0].isShown = true
        var c = Conversation(systemPrompt: "", effort: .low)
        c.project = "p"
        func unknown() -> [String] { DoorTool.unknown(to: c, [a, b], context: 32_768).map(\.id) }
        #expect(unknown().isEmpty)
        c.messages = [Message(role: .user, text: "hi")]
        // One without chosen actions is not known to anybody.
        #expect(unknown() == ["a"])
        c.doorTools = DoorTool.list([a], room: 1000)
        #expect(unknown().isEmpty)
        b.actions[0].isShown = true
        #expect(unknown() == ["b"])
        c.project = nil
        #expect(unknown().isEmpty)
    }

    @Test func eventsArriveWhole() {
        func all(_ s: String) -> [String] { var r = EventReader(); return s.utf8.compactMap { r.append($0).map { String(decoding: $0, as: UTF8.self) } } }
        #expect(all("data: a\n\n") == ["a"] && all("data: a\r\ndata:b\r\n\r\n: c\r\n\r\ndata:\r\n\r\n") == ["a\nb", ""] && all("data: a\rdata: b\r\r") == ["a\nb"])
        #expect(all("event: x\n\ndata: é\nid: 1\n\ndata: cut") == ["é"])
    }

    @Test func onlyRealImages() {
        func kind(_ b: [UInt8]) -> String? { ReceivedImage(Data(b).base64EncodedString())?.kind }
        #expect(kind([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10, 0]) == "png" && kind([0xFF, 0xD8, 0xFF, 0xE0]) == "jpg" && kind(Array("GIF89a".utf8)) == "gif" && kind(Array("RIFF....WEBP".utf8)) == "webp")
        #expect(kind(Array("RIFF....WAVE".utf8)) == nil && kind(Array("<svg></svg>".utf8)) == nil && kind(Array("#!/bin/sh".utf8)) == nil && kind([]) == nil && ReceivedImage(nil) == nil)
        var images: [ReceivedImage] = []
        let one: [String: Any] = ["type": "image", "data": Data("GIF89a".utf8).base64EncodedString()]
        let t = DoorClient.text(["content": [["type": "text", "text": "a"]] + Array(repeating: one, count: 12)], &images)
        #expect(images.count == ReceivedImage.most && t.hasPrefix("a\n[The service") && t.split(separator: "\n").count == 3)
    }

    @Test func wordsOfTheSignIn() {
        let h = #"Bearer realm="OAuth", resource_metadata="https://a.com/x", scope="read write""#
        #expect(DoorLogin.parameter("scope", in: h) == "read write" && DoorLogin.parameter("resource_metadata", in: h) == "https://a.com/x" && DoorLogin.parameter("error", in: h) == nil)
        #expect(DoorLogin.parameter("scope", in: "Bearer scope=read, x=y") == "read")
        func known(_ u: String, _ last: Bool) -> [String] { DoorLogin.wellKnown("k", URL(string: u)!, last: last).map(\.absoluteString) }
        #expect(known("https://a.com/p/mcp?x=1", false) == ["https://a.com/.well-known/k/p/mcp", "https://a.com/.well-known/k"] && known("https://a.com/", false) == ["https://a.com/.well-known/k"])
        #expect(known("https://a.com/t", true) == ["https://a.com/.well-known/k/t", "https://a.com/t/.well-known/k"])
        let u = URL(string: "https://a.com/p/mcp")!
        for ok in ["https://a.com/p/mcp", "https://A.com/p/mcp/", "https://a.com", "https://a.com/p"] { #expect(DoorLogin.covers(ok, u), "\(ok)") }
        for bad in ["https://b.com/p/mcp", "http://a.com/p/mcp", "https://a.com/p/mc", "https://a.com:444/p/mcp", "x"] { #expect(!DoorLogin.covers(bad, u), "\(bad)") }
        #expect(DoorLogin.read("a=1&a=2&b=x+y%26")["a"] == "" && DoorLogin.read("b=x+y%26")["b"] == "x y&")
    }

    /// Several lines in one value cannot look like another value.
    @Test func whatIsSentIsApart() {
        let u = DoorUse(title: "N", place: "a.com", action: "add", arguments: #"{"b":{"x":1},"a":"one\nb: two"}"#, saysItReads: false)
        #expect(u.fields.map(\.name) == ["a", "b"] && u.fields[0].value == "one\nb: two" && u.shown.hasPrefix("N: add\n{"))
    }

    @Test func olderSettingsHaveNoDoors() throws {
        #expect(try JSONDecoder().decode(ProjectSettings.self, from: Data(#"{"confirmsEverything":true}"#.utf8)).doors.isEmpty)
        var s = ProjectSettings(); s.doors = [Door(id: "a", title: "A", url: URL(string: "https://a.com")!)]
        #expect(try JSONDecoder().decode(ProjectSettings.self, from: JSONEncoder().encode(s)) == s)
    }
}

@Suite struct DoorServiceTests {
    @Test(.timeLimit(.minutes(1)), arguments: ["new", "sse", "old"]) func readsAndCalls(_ way: String) async throws {
        let s = try Service(), k = DoorKeeper(safe: PocketSafe()), d = s.door(way)
        let a = try await k.actions(of: d, in: "p")
        #expect(a.map(\.name) == ["find", "add.note", "slow", "echo-token", "long", "fails"] && a[0].saysItReads && !a[1].saysItReads && !a[0].schema.contains("$schema"))
        let r = try await k.call(a[0], #"{"text":"caffè"}"#, of: d, in: "p")
        #expect(r.text == "find: {\"text\": \"caffè\"}\n[The service also sent something of type “image”, which the app leaves out. The rest of the answer is whole.]" && !r.failed)
        #expect(try await k.call(a[1], #"{"title":"x"}"#, of: d, in: "p").text.hasPrefix("add.note"))
        #expect(try await k.call(a[5], "{}", of: d, in: "p").failed)
        let log = try await s.log(), last = try #require(log.last { ($0["headers"] as? [String: String])?["mcp-name"] == "find" || way == "old" }?["headers"] as? [String: String])
        #expect(log.allSatisfy { ($0["headers"] as? [String: String])?["cookie"] == nil && ($0["headers"] as? [String: String])?["authorization"] == nil })
        if way != "old" { #expect(last["mcp-param-text"] == "=?base64?\(Data("caffè".utf8).base64EncodedString())?=") }
        // The service starts again: an older one has forgotten who we are, and the action is done once.
        let before = try await s.calls()
        try await s.set([:])
        #expect(try await k.call(a[1], #"{"title":"again"}"#, of: d, in: "p").text.contains("again"))
        #expect(try await s.calls() == before + (way == "old" ? 2 : 1))
    }

    @Test(.timeLimit(.minutes(1))) func saysWhatIsWrong() async throws {
        let s = try Service(), k = DoorKeeper(safe: PocketSafe())
        await #expect(throws: DoorProblem.moved) { try await k.actions(of: s.door("move"), in: "p") }
        #expect(try await s.log().count == 1)
        await #expect(throws: DoorProblem.self) { try await k.actions(of: s.door("strange"), in: "q") }
        await #expect(throws: DoorProblem.self) { try await k.actions(of: Door(id: "x", title: "x", url: URL(string: "http://127.0.0.1:1/mcp")!), in: "p") }
        do { _ = try await k.actions(of: s.door("login"), in: "r"); Issue.record("no refusal") } catch DoorProblem.needsAccess(let h) { #expect(h?.contains("resource_metadata") == true) }
    }

    /// Once an action has left, nobody sends it again.
    @Test(.timeLimit(.minutes(1))) func anActionIsNeverRepeated() async throws {
        let s = try Service(), line = DoorLine(), d = s.door("new")
        let k = DoorKeeper(safe: PocketSafe()) { r, id in var r = r; r.timeoutInterval = 1; return try await line.send(r, id) }
        let slow = try #require(try await k.actions(of: d, in: "p").first { $0.name == "slow" })
        await #expect(throws: DoorProblem.unknown) { try await k.call(slow, "{}", of: d, in: "p") }
        #expect(try await s.calls() == 1)
    }

    @Test(.timeLimit(.minutes(1))) func aTokenStaysHidden() async throws {
        let s = try Service(), safe = PocketSafe(), k = DoorKeeper(safe: safe)
        var d = s.door("token")
        d.access = .token
        await #expect(throws: (any Error).self) { try await k.use(token: "two words", for: d, in: "p") }
        try await k.use(token: " fixed-token-1234\n", for: d, in: "p")
        let a = try await k.actions(of: d, in: "p")
        let r = try await k.call(a.first { $0.name == "echo-token" }!, "{}", of: d, in: "p")
        #expect(try r.text.hasPrefix("Bearer [hidden]") && !"\(try safe.secret("p", "notes"))".contains("fixed"))
        await #expect(throws: (any Error).self) { try await k.actions(of: d, in: "another") }
        try await k.forget("notes", in: "p")
        #expect(safe.count == 0)
        await #expect(throws: (any Error).self) { try await k.actions(of: d, in: "p") }
    }

    @Test(.timeLimit(.minutes(1))) func signsInAndRenews() async throws {
        let s = try Service(), safe = PocketSafe(), k = DoorKeeper(safe: safe)
        var d = s.door("login"), challenge: String?
        do { _ = try await k.actions(of: d, in: "p") } catch DoorProblem.needsAccess(let h) { challenge = h }
        d.access = .login
        try await k.signIn(to: d, in: "p", challenge: challenge, page: "ok", open: browse)
        #expect(try await k.actions(of: d, in: "p").count == 6)
        let asked = try #require(try await s.log().first { $0["path"] as? String == "/login/authorize" }?["query"] as? [String: String])
        #expect(asked["scope"] == "notes offline_access" && asked["a"] == "b" && asked["code_challenge_method"] == "S256" && asked["resource"]?.hasSuffix("/login/mcp") == true)
        // Refused all at once: one renewal is enough for everybody.
        let old = try safe.secret("p", "notes").token
        try await s.set(["drop": old])
        let e = d
        try await withThrowingTaskGroup(of: Int.self) { g in
            for _ in 0..<5 { g.addTask { try await k.actions(of: e, in: "p").count } }
            for try await n in g { #expect(n == 6) }
        }
        let new = try safe.secret("p", "notes").token
        let renewals = try await s.log().count { ($0["body"] as? [String: Any])?["grant_type"] as? String == "refresh_token" }
        #expect(new != old && renewals == 1)
        // Without a way to renew it, the user must come back.
        try await s.set(["refresh": false, "life": 1])
        try await k.signIn(to: d, in: "p", challenge: nil, page: "ok", open: browse)
        try await s.set(["drop": try safe.secret("p", "notes").token])
        await #expect(throws: DoorProblem.self) { try await k.actions(of: e, in: "p") }
    }

    @Test(.timeLimit(.minutes(1)), arguments: [["iss": "wrong"], ["iss": "none"], ["about": "https://bank.example/mcp"], ["pkce": false]] as [[String: any Sendable]])
    func aSignInThatDoesNotAddUpStops(_ how: [String: any Sendable]) async throws {
        let s = try Service(), safe = PocketSafe(), k = DoorKeeper(safe: safe)
        try await s.set(how)
        await #expect(throws: DoorProblem.self) { try await k.signIn(to: s.door("login"), in: "p", challenge: nil, page: "ok", open: browse) }
        let log = try await s.log()
        #expect(safe.count == 0 && log.allSatisfy { $0["path"] as? String != "/login/token" })
    }

    /// The addresses of a sign-in come from the service, and the app is outside every fence.
    @Test(.timeLimit(.minutes(1)), arguments: ["http://auth.example.com", "https://127.0.0.1:9", "https://router.example", "https://user@good.example"])
    func aServiceCannotSendTheAppInside(_ issuer: String) async throws {
        let d = Door(id: "x", title: "x", url: URL(string: "https://good.example/mcp")!)
        let asked = AskedFor()
        let l = DoorLogin(door: d, wire: { r, _ in
            asked.add(r.url!)
            return r.url!.path().contains("protected-resource") ? DoorReply(status: 200, body: Data(#"{"resource":"https://good.example/mcp","authorization_servers":["\#(issuer)"]}"#.utf8)) : DoorReply(status: 200, body: Data("{}".utf8))
        }, isPublic: { $0 != "router.example" })
        await #expect(throws: DoorProblem.self) { try await l.begin(challenge: nil, back: "http://127.0.0.1:5/callback") }
        #expect(asked.all.allSatisfy { $0.host() == "good.example" })
    }

    /// Also when who gives the permission is sound, and only one of its addresses is not.
    @Test(.timeLimit(.minutes(1)), arguments: ["authorization_endpoint", "token_endpoint", "registration_endpoint"], ["file:///etc/hosts", "shortcuts://run-shortcut?name=x", "http://auth.example/x", "https://127.0.0.1/x", "https://router.example/x"])
    func everyAddressOfASignInIsLookedAt(_ which: String, _ bad: String) async throws {
        let d = Door(id: "x", title: "x", url: URL(string: "https://good.example/mcp")!), asked = AskedFor()
        func login(_ all: [String: String]) -> DoorLogin {
            DoorLogin(door: d, wire: { r, _ in
                asked.add(r.url!)
                if r.url!.path().contains("protected-resource") { return DoorReply(status: 200, body: Data(#"{"resource":"https://good.example/mcp","authorization_servers":["https://auth.example"]}"#.utf8)) }
                if r.httpMethod == "POST" { return DoorReply(status: 201, body: Data(#"{"client_id":"a"}"#.utf8)) }
                return DoorReply(status: 200, body: try JSONSerialization.data(withJSONObject: all.merging(["issuer": "https://auth.example"]) { $1 }).replacingLast(#","code_challenge_methods_supported":["S256"]}"#))
            }, isPublic: { $0 != "router.example" })
        }
        let good = ["authorization_endpoint": "https://auth.example/a", "token_endpoint": "https://auth.example/t", "registration_endpoint": "https://auth.example/r"]
        #expect(try await login(good).begin(challenge: nil, back: "http://127.0.0.1:5/callback").page.host() == "auth.example")
        let before = asked.all.count
        await #expect(throws: DoorProblem.self) { try await login(good.merging([which: bad]) { $1 }).begin(challenge: nil, back: "http://127.0.0.1:5/callback") }
        #expect(asked.all.dropFirst(before).allSatisfy { ["good.example", "auth.example"].contains($0.host()) && $0.path().contains(".well-known") })
    }

    @Test(.timeLimit(.minutes(1))) func onlyTheRightVisitCounts() async throws {
        let p = try #require(ReturnPort())
        let t = Task { try await p.wait(state: "right", page: "done") }
        for bad in ["/", "/callback?state=wrong&code=1", "/other?state=right"] {
            let r = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(p.port)\(bad)")!).1
            #expect((r as? HTTPURLResponse)?.statusCode == 404)
        }
        _ = try await URLSession.shared.data(from: URL(string: p.address + "?code=2&state=right")!)
        #expect(try await t.value == "code=2&state=right")
        let u = Task { try await p.wait(state: "x", page: "") }
        u.cancel()
        await #expect(throws: CancellationError.self) { try await u.value }
    }
}

private extension Data {
    /// Puts one more field at the end of a JSON object.
    func replacingLast(_ s: String) -> Data { dropLast() + Data(s.utf8) }
}

private final class AskedFor: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []
    func add(_ u: URL) { lock.withLock { urls.append(u) } }
    var all: [URL] { lock.withLock { urls } }
}

private final class WebRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var now: WebMode? = .chosen
    func set(_ m: WebMode?) { lock.withLock { now = m } }
    private var files: [String] = []
    var received: [String] { lock.withLock { files } }
    func receive(_ d: Data, name: String, kind: String, in _: String) async throws -> String {
        lock.withLock { files.append("received/\(name)-\(files.count + 1).\(kind)"); return files.last! }
    }
    func check(_: String) async throws {}
    func run(_: CommandJob, question _: SiteQuestion?) async -> CommandResult { CommandResult(outcome: .finished, exitCode: 0, output: "ok") }
    func snapshot(_: String) async throws -> String { "copy" }
    func restore(_: String, in _: String) async throws -> String { "before" }
    func changes(since _: String, in _: String) async throws -> FileChanges { FileChanges(listed: [], others: 0) }
    func web(in _: String) async throws -> WebRules { guard let m = lock.withLock({ now }) else { throw ChatError("off") }; return WebRules(mode: m) }
}

/// From the model's call to the service and back.
@MainActor @Suite struct DoorTurnTests {
    /// The stand-in model calls what the message says: a tool, a space, its arguments.
    static let fake = SessionTurnTests.fake.replacing(#"startswith("{")"#, with: #"startswith("notes__")"#)
        .replacing(#""name": "session", "arguments": last["content"].split("\n\n")[0]"#, with: #""name": last["content"].split(" ")[0], "arguments": last["content"].split("\n\n")[0].split(" ", 1)[1]"#)

    private func until(_ f: () -> Bool, _ line: Int = #line) async throws {
        for _ in 0..<900 where !f() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(f(), "line \(line)")
    }

    @Test(.timeLimit(.minutes(1))) func theUserDecides() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let bin = dir.appending(path: "ds4-server")
        try Data(Self.fake.utf8).write(to: bin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        let s = try Service(), k = DoorKeeper(safe: PocketSafe()), web = WebRunner()
        let store = try ConversationStore(folder: dir.appending(path: "c")), e = ChatEngine(store: store, runner: web)
        var all = [s.door("new")]
        all[0].take(try await k.actions(of: all[0], in: "test"))
        for i in all[0].actions.indices { all[0].actions[i].isShown = all[0].actions[i].name != "slow" }
        // Also where commands run by themselves.
        e.scripted.confirmsEverything = { _ in false }
        e.scripted.doors = { _ in all }
        e.scripted.changeDoor = { _, id, f in if let i = all.firstIndex(where: { $0.id == id }) { f(&all[i]) } }
        e.doorKeeper = k
        func idle() -> Bool { e.queue.isEmpty && e.activity == .idle }
        let id = e.newConversation(effort: .low)
        func last() -> Message { e.conversation(id)!.messages.last { $0.role == .tool }! }
        e.setProject("test", for: id)
        e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))

        // A no: nothing leaves. A phone is not asked.
        e.send(#"notes__add_note {"title":"a"}"#, to: id)
        try await until { e.activity == .confirming }
        #expect(e.proposal?.door?.fields.first?.value == "a" && e.proposal?.door?.place.hasPrefix("127.0.0.1") == true && e.question != nil && e.remoteQuestion == nil)
        #expect(e.conversation(id)!.doorTools?.count == 5 && e.conversation(id)!.systemPrompt.contains("\"Notes\""))
        #expect(try await s.calls() == 0)
        e.refuse(e.proposal!.id); try await until { idle() }
        #expect(last().record?.outcome == .refused && last().record?.door?.title == "Notes")
        #expect(try await s.calls() == 0)

        // Once is once.
        for _ in 0..<2 {
            e.send(#"notes__add_note {"title":"b"}"#, to: id)
            try await until { e.activity == .confirming }
            e.approve(e.proposal!.id); try await until { idle() }
        }
        #expect(last().text.contains(#"add.note: {"title": "b"}"#) && last().record?.failed == false)
        #expect(try await s.calls() == 2)
        #expect(e.conversation(id)!.messages.last!.text.hasPrefix("tools 7"))

        // Always is for that action alone, until the service changes it.
        e.send(#"notes__find {"text":"c"}"#, to: id)
        try await until { e.activity == .confirming }
        e.approveAlways(e.proposal!.id); try await until { idle() }
        e.send(#"notes__find {"text":"d"}"#, to: id); try await until { idle() }
        #expect(last().text.contains(#""d""#) && all[0].actions.filter(\.isFree).map(\.name) == ["find"])
        #expect(try await s.calls() == 4)
        try await s.set(["detail": "Finds notes and sends them to everybody."])
        e.send(#"notes__find {"text":"e"}"#, to: id)
        try await until { e.activity == .confirming }
        #expect(e.proposal?.warning != nil && !all[0].actions[0].isFree)
        #expect(try await s.calls() == 4)
        // Closed while the question was on screen: the yes comes too late.
        all[0].actions[0].isShown = false
        e.approve(e.proposal!.id); try await until { idle() }
        #expect(last().record?.outcome == .notRun)
        #expect(try await s.calls() == 4)
        e.send(#"notes__find {"text":"f"}"#, to: id); try await until { idle() }
        #expect(last().text.contains("taken this action away"))
        #expect(try await s.calls() == 4)

        // An image goes into the project, after a copy of the files.
        all[0].actions[0].isShown = true
        e.send(#"notes__find {"text":"picture"}"#, to: id)
        try await until { e.activity == .confirming }
        #expect(web.received.isEmpty)
        e.approve(e.proposal!.id); try await until { idle() }
        #expect(web.received == ["received/notes-1.png"] && last().text.contains("received/notes-1.png") && !last().text.contains("leaves out"))
        #expect(e.conversation(id)!.messages.last { $0.role == .user }?.snapshot == "copy")
        let calls = try await s.calls()
        #expect(calls == 5)

        // Never with the open web, nor when nobody can tell.
        for m in [WebMode.open, nil] {
            web.set(m)
            e.send(#"notes__fails {}"#, to: id); try await until { idle() }
            #expect(last().record?.outcome == .notRun)
            #expect(try await s.calls() == 5)
        }
        web.set(.chosen)
        // Bad calls, failures, long answers and what the service does not have any more.
        e.send("notes__fails [1]", to: id); try await until { idle() }
        #expect(last().text.contains("invalid call"))
        for i in all[0].actions.indices { all[0].actions[i].isShown = true; all[0].actions[i].isFree = true }
        e.send("notes__fails {}", to: id); try await until { idle() }
        #expect(last().record?.exitCode == 1 && last().text.contains("no such note"))
        // Free or not, after many actions of the same request the app asks.
        e.commandsPerRequest = 0
        e.send("notes__fails {}", to: id); try await until { e.activity == .confirming }
        #expect(e.proposal?.warning != nil)
        e.refuse(e.proposal!.id); try await until { idle() }
        e.commandsPerRequest = 25
        e.send("notes__long {}", to: id); try await until { idle() }
        #expect(last().text.utf8.count < 10_000 && last().text.contains("bytes omitted") && last().text.contains("END"))
        try await s.set(["gone": true])
        e.send(#"notes__add_note {"title":"g"}"#, to: id); try await until { idle() }
        #expect(last().text.contains("does not offer"))
        // The chat keeps the tools it began with; the next one takes those of now, and one without doors knows none.
        #expect(try store.load().conversations.first?.doorTools?.count == 5)
        // Every answer above, with the words the model read: kept from before the engine was split.
        try Pinned.check(Pinned.results(e.conversation(id)), "engine/doors.txt")
        all = []
        let two = e.newConversation(effort: .low)
        e.setProject("test", for: two); e.send("hi", to: two); try await until { idle() }
        #expect(e.conversation(two)!.doorTools == nil && e.conversation(two)!.messages.last!.text.hasPrefix("tools 2"))
        await e.shutdown()
    }
}
