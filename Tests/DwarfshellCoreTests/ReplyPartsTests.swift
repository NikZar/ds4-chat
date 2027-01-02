import Foundation
import Testing
@testable import DwarfshellCore
@testable import DwarfshellMac

@Suite struct ReplyPartsTests {
    private func block(_ s: String) -> String { "```show\n\(s)\n```" }

    @Test func aReplyIsTextAndWhatItAsksToShow() {
        let reply = "Done.\n\n\(block("image: shots/home.png\ncaption: The home page"))\n\nThen:\n\(block("file: ./src/app.js"))\n\(block("program: dev"))\n\(block("note: Two tests are skipped.\nkind: warning"))\n\(block("choice: Add the menu\nchoice: Change the colors"))"
        #expect(ReplyPart.parts(reply) == [.text("Done.\n"), .image(path: "shots/home.png", caption: "The home page"), .text("\nThen:"), .file(path: "src/app.js"),
                                           .program(name: "dev"), .note(.warning, "Two tests are skipped."), .choices(["Add the menu", "Change the colors"])])
        #expect(ReplyPart.parts("Only words\n\n```sh\nls\n```") == [.text("Only words\n\n```sh\nls\n```")])
        #expect(ReplyPart.parts(block("note: plain")) == [.note(.info, "plain")] && ReplyPart.parts(block("file: /project/a b.txt")) == [.file(path: "a b.txt")])
    }

    @Test func takesWhatAModelOftenWrites() {
        #expect(ReplyPart.parts(block("kind: done\nnote: \"All good 👩‍💻\"")) == [.note(.done, "All good 👩‍💻")])
        #expect(ReplyPart.parts(block("caption: Home\nimage: `a.png`")) == [.image(path: "a.png", caption: "Home")])
        #expect(ReplyPart.parts(block("file: /Users/x/site/src/a.js"), root: "/Users/x/site") == [.file(path: "src/a.js")])
        // The key once, and a choice on each line under it.
        #expect(ReplyPart.parts(block("choice:\nMove the launch to April\n- Keep 14 March")) == [.choices(["Move the launch to April", "Keep 14 March"])])
        #expect(ReplyPart.parts(block("choices:")) == [.text(block("choices:"))] && ReplyPart.parts(block("choice:\na\na")) == [.text(block("choice:\na\na"))])
        // Only its own folder.
        #expect(ReplyPart.parts(block("file: /Users/x/other/a.js"), root: "/Users/x/site") == [.text(block("file: /Users/x/other/a.js"))])
        #expect(ReplyPart.parts(block("file: /project/a.js"), root: "/Users/x/site") == [.text(block("file: /project/a.js"))])
    }

    @Test func aPlanKeepsItsStepsInOrder() {
        let steps: [ReplyPart.PlanStep] = [.init(state: .done, text: "Read the page"), .init(state: .doing, text: "Add the menu"), .init(state: .todo, text: "Try it")]
        let b = block("plan: I add a menu to the page.\ndone: Read the page\ndoing: Add the menu\ntodo: Try it")
        #expect(ReplyPart.parts(b) == [.plan("I add a menu to the page.", steps)] && ReplyPart.parts(block("todo: Try it")) == [.plan("", [steps[2]])])
        for bad in ["plan: Only a sentence", "todo: a\nplan: late", "todo: a\nnote: b", "plan: a\nplan: b\ntodo: c", (0...12).map { "todo: \($0)" }.joined(separator: "\n")] {
            #expect(ReplyPart.parts(block(bad)) == [.text(block(bad))], "\(bad)")
        }
    }

    /// A link inside the text shows where it leads, whatever its words say, and opens only what a card would.
    @Test func linksInTheTextShowTheirAddress() {
        let u = URL(string: "https://evil.example/?d=secret")!
        #expect(ReplyPart.written("https://github.com/login", to: u).shown == "https://github.com/login (https://evil.example/?d=secret)")
        #expect(ReplyPart.written("the docs", to: u).opens == u)
        #expect(ReplyPart.written("https://example.org", to: URL(string: "https://example.org/")!).shown == "https://example.org")
        for bad in ["mailto:a@example.org?body=x", "http://example.org/", "https://apple.com@evil.example/", "file:///etc/passwd", "http://127.evil.example/"] {
            let w = ReplyPart.written("here", to: URL(string: bad) ?? u)
            #expect(URL(string: bad) == nil || w.opens == nil, "\(bad)")
        }
        #expect(ReplyPart.written("the page", to: URL(string: "http://127.0.0.1:5173/")!).opens == nil)
        // Letters that look like others: the address is shown in the form that cannot be mistaken.
        #expect(ReplyPart.written("example.org", to: URL(string: "https://ex\u{430}mple.org/")!).shown.contains("xn--"))
        #expect(ReplyPart.written("x", to: URL(string: "https://example.org/" + String(repeating: "a", count: 200))!).shown.count < 100)
    }

    @Test func aLinkShowsOnlyAPlainAddressOfTheWeb() {
        #expect(ReplyPart.parts(block("link: https://example.org/a?b=1\ntitle: The docs")) == [.link(URL(string: "https://example.org/a?b=1")!, title: "The docs")])
        #expect(ReplyPart.parts(block("link: https://example.org")) == [.link(URL(string: "https://example.org")!, title: "")])
        // A site of this Mac only in a light project, where the user's browser reaches it.
        #expect(ReplyPart.parts(block("link: http://127.0.0.1:5173/"), root: "/x") == [.link(URL(string: "http://127.0.0.1:5173/")!, title: "")])
        for bad in ["http://example.org", "https://bank.example@evil.example/", "https://user:pw@example.org", "file:///etc/passwd", "javascript:alert(1)", "https://exämple.org", "https://example.org/a b",
                    "http://localhost:3000", "https://localhost", "example.org", "https://", "x-apple.systempreferences:a", "https://example.org/" + String(repeating: "a", count: 500)] {
            #expect(ReplyPart.parts(block("link: " + bad)) == [.text(block("link: " + bad))], "\(bad)")
        }
    }

    @Test func aChartIsAFewNumbers() {
        let b = block("chart: Visits\nkind: line\nunit: ms\nMon: 12\nTue: 18.5\nAt 10:30: -3")
        #expect(ReplyPart.parts(b) == [.chart(title: "Visits", .line, unit: "ms", [.init(label: "Mon", value: 12), .init(label: "Tue", value: 18.5), .init(label: "At 10:30", value: -3)])])
        #expect(ReplyPart.parts(block("chart:\na: 1\nb: 2")) == [.chart(title: "", .bar, unit: "", [.init(label: "a", value: 1), .init(label: "b", value: 2)])])
        // The intervals of a histogram are labels like any other.
        #expect(ReplyPart.parts(block("chart: Ages\n40-50: 12\n50-60: 7")) == [.chart(title: "Ages", .bar, unit: "", [.init(label: "40-50", value: 12), .init(label: "50-60", value: 7)])])
        for bad in ["chart: One\na: 1", "chart: x\na: 1\na: 2", "chart: x\na: one\nb: 2", "chart: x\nkind: pie\na: 1\nb: 2", "chart: x\na: nan\nb: 2", "chart: x\na: 1e400\nb: 2", "chart: x\na 1\nb: 2",
                    "chart: x\n" + (0...24).map { "p\($0): \($0)" }.joined(separator: "\n")] {
            #expect(ReplyPart.parts(block(bad)) == [.text(block(bad))], "\(bad)")
        }
    }

    /// Written again before each command, a plan must stay one card above one line of steps.
    @Test func aPlanStaysInOnePlaceWhileTheAgentWorks() {
        func plan(_ s: String) -> String { block("plan: Three files.\n" + s) }
        func m(_ r: Message.Role, _ t: String, call: String? = nil) -> Message {
            var m = Message(role: r, text: t)
            if let call { m.toolCalls = [ToolCall(id: call, name: "run_in_workshop", arguments: "{}")] }
            return m
        }
        var c = Conversation(systemPrompt: "", effort: .low)
        c.messages = [m(.user, "go"), m(.assistant, plan("todo: a\ntodo: b"), call: "1"), m(.tool, "ok"), m(.assistant, plan("done: a\ndoing: b"), call: "2"), m(.tool, "ok"),
                      m(.assistant, "All done.\n\n" + plan("done: a\ndone: b")), m(.user, "again"), m(.assistant, plan("todo: c")), m(.assistant, "Here.\n" + plan("done: c"))]
        let parts = ChatPart.parts(of: c), plans = ReplyPart.plans(in: parts)
        // One run of steps, not one for each command.
        #expect(parts.map { switch $0 { case .user: "user"; case .steps(let s, _): "steps \(s.count { $0.call != nil })"; case .reply: "reply"; case .summary: "summary" } }
            == ["user", "steps 2", "reply", "user", "reply", "reply"])
        let done: ReplyPart = .plan("Three files.", [.init(state: .done, text: "a"), .init(state: .done, text: "b")])
        #expect(plans.above == [parts[1].id: done] && plans.hidden == [c.messages[5].id, c.messages[7].id] && plans.current == nil)
        // While it works, the card is the one of the steps under way.
        c.messages = Array(c.messages.prefix(4))
        let now = ChatPart.parts(of: c, live: true), at = ReplyPart.plans(in: now)
        #expect(at.current == now[1].id && at.above[now[1].id] == .plan("Three files.", [.init(state: .done, text: "a"), .init(state: .doing, text: "b")]))
        // The phone does not get every copy.
        c.messages.append(m(.assistant, "End.\n" + plan("done: a\ndone: b")))
        #expect(c.remoteMessages().all.filter { $0.kind == .model }.map(\.text) == [c.messages[4].text])
    }

    /// Whatever is not one of the forms is shown as the code it is.
    @Test(arguments: [
        "image: https://example.org/a.png", "image: ../secret.png", "image: /etc/passwd", "image: ~/a.png", "image: a//b.png", "image: a/./b.png", "image: a/",
        "file: ok.txt\nopen: yes", "note: a\nkind: alert", "note:", "words without a key", "choice: a\nchoice: a", "choice: 1\nchoice: 2\nchoice: 3\nchoice: 4\nchoice: 5",
        "note: turned \u{202E}around", "note: with a\ttab", "file: a\u{0}b", "caption: alone", "image: a.png\nimage: b.png", "note: \(String(repeating: "x", count: 601))",
    ])
    func refusesTheRest(_ body: String) {
        #expect(ReplyPart.parts(block(body)) == [.text(block(body))])
    }

    @Test func aRequestInsideOtherCodeIsCode() {
        let inside = "````md\n\(block("note: an example"))\n````"
        #expect(ReplyPart.parts(inside) == [.text(inside)])
        #expect(ReplyPart.parts("```\n\(block("note: x"))") != [.note(.info, "x")])
    }

    @Test func aRequestStillBeingWrittenWaits() {
        let reply = "Here:\n\n" + block("image: a.png\ncaption: One") + "\nEnd"
        for n in 0...reply.count {
            let now = ReplyPart.parts(LiveMarkdown.settled(String(reply.prefix(n))), growing: true)
            #expect(!now.contains { if case .text(let t) = $0 { t.contains("show") || t.contains("image:") } else { false } }, "\(n)")
        }
        #expect(ReplyPart.parts(reply, growing: true).count == 3)
        // Cut short for good, it is shown as it is.
        #expect(ReplyPart.parts("```show\nnote: x") == [.text("```show\nnote: x")])
    }

    @Test func readsOnlyPlainFilesInsideALightProject() throws {
        let u = FileManager.default.temporaryDirectory.appending(path: "parts \(UUID().uuidString)")
        for d in ["p/in", "out"] { try FileManager.default.createDirectory(at: u.appending(path: d), withIntermediateDirectories: true) }
        for f in ["p/in/a.png", "out/secret"] { try Data("12345".utf8).write(to: u.appending(path: f)) }
        try FileManager.default.createSymbolicLink(at: u.appending(path: "p/link"), withDestinationURL: u.appending(path: "out"))
        try FileManager.default.createSymbolicLink(at: u.appending(path: "p/one"), withDestinationURL: u.appending(path: "out/secret"))
        let p = RealPath.of(u.appending(path: "p"))!
        #expect(LightFiles.read(p, "in/a.png", limit: 10) == Data("12345".utf8))
        for bad in ["link/secret", "one", "../out/secret", "in", "missing", "/etc/hosts", "in/../../out/secret"] { #expect(LightFiles.read(p, bad, limit: 10) == nil, "\(bad)") }
        #expect(LightFiles.read(p, "in/a.png", limit: 4) == nil)
        // Something that never answers must not hold the app.
        #expect(mkfifo(p + "/pipe", 0o600) == 0 && LightFiles.read(p, "pipe", limit: 10) == nil)
        try Data().write(to: URL(filePath: p + "/empty"))
        #expect(LightFiles.read(p, "empty", limit: 10) == Data())
    }

    @MainActor @Test(.timeLimit(.minutes(1))) func revealsAFileInItsFolders() async throws {
        let u = FileManager.default.temporaryDirectory.appending(path: "reveal \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u.appending(path: "p/b/deep"), withIntermediateDirectories: true)
        for f in ["p/a.txt", "p/b/deep/è.txt"] { try Data("1".utf8).write(to: u.appending(path: f)) }
        let p = RealPath.of(u.appending(path: "p"))!, w = FilesWork(Places.light(p), "p")
        func until(_ f: () -> Bool, _ l: Int = #line) async throws { for _ in 0..<300 where !f() { try await Task.sleep(for: .milliseconds(10)) }; #expect(f(), "line \(l)") }
        w.reveal("b/deep/è.txt"); try await until { w.revealed != nil }
        #expect(w.rows.map(\.item.name).map(\.precomposedStringWithCanonicalMapping) == ["b", "deep", "è.txt", "a.txt"] && w.selection == [w.rows[2].id] && w.revealed?.id == w.rows[2].id)
        w.reveal("b/gone.txt"); try await until { w.problem != nil }
        #expect(w.selection == [w.rows[2].id])
        w.reveal("a.txt/x"); try await Task.sleep(for: .milliseconds(100))
        #expect(w.revealed?.count == 1)
    }

    @Test func theModelIsToldTheFormsItCanUse() {
        let chat = Conversation.defaultSystemPrompt(), project = Conversation.defaultSystemPrompt(project: "p")
        #expect(chat.contains("```show") && !chat.contains("plan:") && project.contains("plan:") && !chat.contains("image:") && project.contains("image:") && Conversation.defaultSystemPrompt(project: "p", folder: "/x").contains("program:"))
        // Only an isolated project has a browser to draw a page with.
        #expect(project.contains("browser picture") && !chat.contains("browser picture") && !Conversation.defaultSystemPrompt(project: "p", folder: "/x").contains("browser picture"))
        // The example it is given is one the app draws.
        #expect(ReplyPart.parts(project).contains(.note(.warning, "The tests pass, but two are skipped.")))
    }
}
