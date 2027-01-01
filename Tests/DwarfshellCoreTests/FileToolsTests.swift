import Foundation
import Testing
@testable import DwarfshellCore

/// Runs the scripts for real, with Bash, in a folder of its own.
private final class FolderRunner: CommandRunner, @unchecked Sendable {
    let folder: URL
    private let lock = NSLock()
    private var commands = 0, copies = 0
    var ran: Int { lock.withLock { commands } }
    var copied: Int { lock.withLock { copies } }
    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "files \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: folder) }

    func check(_: String) async throws {}
    func run(_ job: CommandJob, question _: SiteQuestion?) async -> CommandResult {
        lock.withLock { commands += 1 }
        let p = Process(), out = Pipe()
        p.executableURL = URL(filePath: "/bin/bash"); p.arguments = ["-c", job.command]
        p.currentDirectoryURL = folder; p.standardOutput = out; p.standardError = out
        do { try p.run() } catch { return CommandResult(outcome: .notRun, output: error.localizedDescription) }
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return CommandResult(outcome: .finished, exitCode: Int(p.terminationStatus), output: String(decoding: d.prefix(job.limit), as: UTF8.self))
    }
    func snapshot(_: String) async throws -> String { lock.withLock { copies += 1 }; return "copy" }
    func restore(_: String, in _: String) async throws -> String { "before" }
    func changes(since _: String, in _: String) async throws -> FileChanges { FileChanges(listed: [], others: 0) }

    func put(_ name: String, _ text: String) throws {
        let u = folder.appending(path: name)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: u)
    }
    func text(_ name: String) -> String? { try? String(contentsOf: folder.appending(path: name), encoding: .utf8) }
}

@Suite struct FileEditTests {
    static let text = "def a():\n    return 1\n\ndef b():\n    return 1\n"

    @Test func replacesWhatIsThereOnce() {
        #expect(FileEdit.apply(Self.text, old: "def b():\n    return 1", new: "def b():\n    x = 2\n    return x") ==
            .done("def a():\n    return 1\n\ndef b():\n    x = 2\n    return x\n", lines: 4...6))
        #expect(FileEdit.apply(Self.text, old: "\ndef b():\n    return 1\n", new: "") == .done("def a():\n    return 1\n", lines: 3...3))
        #expect(FileEdit.apply("one", old: "one", new: "two\n") == .done("two\n", lines: 1...1))
    }

    @Test func refusesWhatIsThereTwiceAndSaysWhere() {
        guard case .refused(let why) = FileEdit.apply(Self.text, old: "    return 1", new: "    return 2") else { Issue.record("changed"); return }
        #expect(why.contains("2 times") && why.contains("lines 2, 5"), "\(why)")
    }

    @Test func refusesWhatIsNotThereAndPointsNear() {
        guard case .refused(let why) = FileEdit.apply(Self.text, old: "def b():\n  return 1", new: "x") else { Issue.record("changed"); return }
        #expect(why.contains("not in the file") && why.contains("line 4"), "\(why)")
        guard case .refused(let far) = FileEdit.apply(Self.text, old: "class C:", new: "x") else { Issue.record("changed"); return }
        #expect(far.contains("Read the file again") && !far.contains("looks like"), "\(far)")
        guard case .refused(let same) = FileEdit.apply(Self.text, old: "def a():", new: "def a():") else { Issue.record("changed"); return }
        #expect(same.contains("the same text"))
    }

    @Test func forgivesLineNumbersCopiedFromARead() {
        #expect(FileEdit.apply(Self.text, old: "4\tdef b():\n5\t    return 1", new: "4\tdef b():\n5\t    return 2") ==
            .done("def a():\n    return 1\n\ndef b():\n    return 2\n", lines: 4...5))
        #expect(FileEdit.apply(Self.text, old: "4\tdef b():", new: "def c():") == .done("def a():\n    return 1\n\ndef c():\n    return 1\n", lines: 4...4))
        // A file whose lines really start with a number and a tab is taken as it is.
        #expect(FileEdit.apply("1\ta\n2\tb\n", old: "2\tb", new: "2\tc") == .done("1\ta\n2\tc\n", lines: 2...2))
    }

    @Test func keepsTheLineEndsOfWindows() {
        #expect(FileEdit.apply("a\r\nb\r\nc\r\n", old: "a\nb", new: "a\nB\nb") == .done("a\r\nB\r\nb\r\nc\r\n", lines: 1...3))
    }
}

@Suite struct FilePageTests {
    static let text = (1...300).map { "line \($0)" }.joined(separator: "\n") + "\n"

    @Test func showsNumberedLinesAndHowToGoOn() {
        let p = FilePage.text(Self.text, path: "a.txt", from: 1, lines: 3, room: 9000)
        #expect(p == "a.txt, lines 1-3 of 300:\n1\tline 1\n2\tline 2\n3\tline 3\n[There is more. To go on: read_file with \"from\": 4.]")
        let end = FilePage.text(Self.text, path: "a.txt", from: 299, lines: 120, room: 9000)
        #expect(end == "a.txt, lines 299-300 of 300:\n299\tline 299\n300\tline 300\n[This is the end of the file.]")
    }

    @Test func endsEarlierRatherThanLoseItsMiddle() {
        let p = FilePage.text(Self.text, path: "a.txt", from: 1, lines: 400, room: 1000)
        #expect(p.utf8.count <= 1000 && p.hasPrefix("a.txt, lines 1-") && !p.contains("omitted"), "\(p.utf8.count)")
        let last = try! #require(p.firstMatch(of: #/lines 1-(\d+) of 300/#).flatMap { Int($0.1) })
        #expect(last > 20 && last < 300 && p.hasSuffix("read_file with \"from\": \(last + 1).]"))
        // One line always comes, cut if it is very long.
        let long = FilePage.text(String(repeating: "x", count: 50_000) + "\nb\n", path: "l", from: 1, lines: 10, room: 500)
        #expect(long.contains("this line goes on, 50000 bytes in all") && long.utf8.count < 2400 && long.contains("\"from\": 2"))
    }

    @Test func saysWhenThereIsNothing() {
        #expect(FilePage.text("", path: "e", from: 1, lines: 10, room: 900) == "e is empty.")
        #expect(FilePage.text("a\nb", path: "e", from: 3, lines: 10, room: 900) == "e has only 2 lines.")
    }

    @Test func showsWhatCouldDeceive() {
        #expect(FilePage.text("a\u{202E}b\r\n", path: "e", from: 1, lines: 1, room: 900).contains("1\ta⟨U+202E⟩b\n"))
    }
}

@Suite struct FileCallTests {
    private func call(_ name: String, _ arguments: String) -> FileUse? { ToolCall(id: "c", name: name, arguments: arguments).file }

    @Test func readsTheCallsOfTheModel() {
        #expect(call("read_file", #"{"path":"src/a.py"}"#).map { [$0.from, $0.lines] } == [1, 120])
        #expect(call("read_file", #"{"path":" a.py ","from":"40","lines":5000}"#).map { "\($0.path) \($0.from) \($0.lines)" } == "a.py 40 400")
        #expect(call("read_file", #"{"path":"a.py","from":-3}"#)?.from == 1)
        #expect(call("edit_file", #"{"path":"a.py","old":"x","new":""}"#)?.old == "x")
        #expect(call("write_file", #"{"path":"a.py","content":""}"#)?.content == "")
        for bad in [("read_file", "{}"), ("read_file", #"{"path":""}"#), ("read_file", #"{"path":"a\nb"}"#), ("read_file", #"{"path":"a\u202eb"}"#), ("read_file", "nothing"),
                    ("edit_file", #"{"path":"a","old":"","new":"x"}"#), ("edit_file", #"{"path":"a","old":"x"}"#), ("write_file", #"{"path":"a"}"#),
                    ("write_file", #"{"path":"a","content":"x\u0000"}"#), ("run_in_workshop", #"{"path":"a"}"#)] {
            #expect(call(bad.0, bad.1) == nil, "\(bad)")
        }
    }

    @Test func saysWhatItDoesToTheUser() {
        #expect(call("read_file", #"{"path":"a.py","from":40}"#)?.shown == "read_file a.py from line 40")
        #expect(call("edit_file", #"{"path":"a.py","old":"x\ny","new":"z"}"#)?.shown == "edit_file a.py\n- x\n- y\n+ z")
        #expect(call("write_file", #"{"path":"a.py","content":"x\n"}"#)?.shown == "write_file a.py\n+ x")
    }
}

/// The scripts, run by a real Bash.
@Suite struct FileScriptTests {
    @Test func readAndWriteWhatTheyAreGiven() async throws {
        let r = try FolderRunner()
        func run(_ s: String) async -> CommandResult { await r.run(CommandJob(s, in: "p", limit: 2_000_000), question: nil) }
        // A name and a text that a shell would read otherwise, if they ever became its words.
        let name = "a dir/it's $(touch pwned) `id` \"q\".txt", text = "è '\"$HOME`ls`\\n\n$(touch pwned2)\n\ttab\r\n"
        var w = await run(FileScript.write(name, Data(text.utf8), new: true))
        #expect(w.exitCode == 0 && r.text(name) == text, "\(w)")
        #expect(try FileManager.default.contentsOfDirectory(atPath: r.folder.path) == ["a dir"])
        w = await run(FileScript.write(name, Data("other".utf8), new: true))
        #expect(w.exitCode == FileScript.Exit.exists.rawValue && r.text(name) == text)
        let read = await run("echo noise; " + FileScript.read(name))
        #expect(read.exitCode == 0 && FileScript.bytes(in: read.output) == Data(text.utf8))
        w = await run(FileScript.write(name, Data(), new: false))
        #expect(w.exitCode == 0 && r.text(name) == "")
        #expect(await run(FileScript.read("nothing")).exitCode == FileScript.Exit.missing.rawValue)
        #expect(await run(FileScript.read("a dir")).exitCode == FileScript.Exit.notAFile.rawValue)
        // A link that leads nowhere is not written through.
        try FileManager.default.createSymbolicLink(atPath: r.folder.appending(path: "link").path, withDestinationPath: "nowhere")
        #expect(await run(FileScript.write("link", Data("x".utf8), new: true)).exitCode == FileScript.Exit.exists.rawValue && r.text("nowhere") == nil)
        try Data(count: FileScript.mostRead + 1).write(to: r.folder.appending(path: "big"))
        let big = await run(FileScript.read("big"))
        #expect(big.exitCode == FileScript.Exit.tooLarge.rawValue && big.output.filter(\.isNumber) == "\(FileScript.mostRead + 1)")
        // The largest file that these tools write still fits in the text of a command.
        let most = Data((0..<FileScript.mostWritten).map { UInt8(truncatingIfNeeded: 32 + $0 % 90) })
        #expect(await run(FileScript.write("most", most, new: true)).exitCode == 0)
        #expect(try Data(contentsOf: r.folder.appending(path: "most")) == most)
    }
}

/// The same scripts inside the fence of a light project: it decides what they reach, as for any command.
@Suite struct FencedFileTests {
    @Test func theFenceHoldsForTheFileTools() async throws {
        let p = try LightPlace(), o = p.outside
        _ = await p.sh("echo inside > in.txt; ln -s '\(o)/secret' link; ln -s '\(o)' dir")
        let read = await p.sh(FileScript.read("in.txt"))
        #expect(read.status == 0 && FileScript.bytes(in: read.output) == Data("inside\n".utf8), "\(read)")
        for path in ["\(o)/secret", "../outside/secret", "link", "dir/secret", NSHomeDirectory() + "/.zshrc"] {
            let r = await p.sh(FileScript.read(path))
            #expect(r.status != 0 && FileScript.bytes(in: r.output) == nil && !r.output.contains("SECRET"), "\(path): \(r)")
        }
        for path in ["\(o)/new", "../outside/new", "dir/new", "../outside/deep/new", "/tmp/dwarfshell-file-test"] {
            let r = await p.sh(FileScript.write(path, Data("x".utf8), new: true))
            #expect(r.status != 0, "\(path): \(r)")
        }
        let over = await p.sh(FileScript.write("link", Data("x".utf8), new: false))
        #expect(over.status != 0, "\(over)")
        #expect(try String(contentsOfFile: o + "/secret", encoding: .utf8) == "SECRET")
        #expect(try FileManager.default.contentsOfDirectory(atPath: o) == ["secret"] && !FileManager.default.fileExists(atPath: "/tmp/dwarfshell-file-test"))
        let made = await p.sh(FileScript.write("sub/new.txt", Data("ok".utf8), new: true))
        #expect(made.status == 0 && (try? String(contentsOfFile: p.folder + "/sub/new.txt", encoding: .utf8)) == "ok", "\(made)")
    }
}

/// The three tools as the engine carries them out, against a stand-in model that calls what the message lists.
@MainActor @Suite struct FileToolTests {
    private func until(_ f: () -> Bool, _ line: Int = #line) async throws {
        for _ in 0..<900 where !f() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(f(), "line \(line)")
    }

    private func engine(_ runner: any CommandRunner) throws -> ChatEngine {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let bin = dir.appending(path: "ds4-server")
        try Data(EngineResultTests.fake.utf8).write(to: bin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        let e = ChatEngine(store: try ConversationStore(folder: dir.appending(path: "c")), runner: runner)
        e.scripted.confirmsEverything = { _ in false }
        e.server.start(ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv")))
        return e
    }

    /// One request in a chat of its own. Each question is answered with the next of `answers`: true is a yes.
    private func scene(_ title: String, _ calls: [[String]], _ answers: [Bool] = [], on e: ChatEngine) async throws -> String {
        let id = e.newConversation(effort: .low)
        e.setProject("test", for: id)
        e.send(String(decoding: try JSONSerialization.data(withJSONObject: calls, options: [.withoutEscapingSlashes]), as: UTF8.self), to: id)
        var said = "## \(title)\n", answers = answers, seen: UUID?
        func idle() -> Bool { e.queue.isEmpty && e.activity == .idle }
        while true {
            try await until { idle() || (e.activity == .confirming && e.proposal?.id != seen) }
            guard !idle(), let p = e.proposal else { break }
            seen = p.id
            let yes = answers.isEmpty ? false : answers.removeFirst()
            said += "question: \(p.command.replacing("\n", with: " ⏎ ")) -> \(yes ? "yes" : "no")\n"
            if yes { e.approve(p.id) } else { e.refuse(p.id) }
        }
        #expect(answers.isEmpty, "\(title): more answers than questions")
        return said + Pinned.results(e.conversation(id)) + "\n"
    }

    private static func json(_ o: [String: Any]) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self) }
    private static func read(_ path: String, from: Int? = nil, lines: Int? = nil) -> [String] {
        var o: [String: Any] = ["path": path]
        if let from { o["from"] = from }
        if let lines { o["lines"] = lines }
        return ["read_file", json(o)]
    }
    private static func edit(_ path: String, _ old: String, _ new: String) -> [String] { ["edit_file", json(["path": path, "old": old, "new": new])] }
    private static func write(_ path: String, _ content: String) -> [String] { ["write_file", json(["path": path, "content": content])] }

    @Test(.timeLimit(.minutes(2))) func everyWayAFileToolEnds() async throws {
        let r = try FolderRunner(), e = try engine(r)
        try r.put("stock.py", "def balances(events):\n    result = {}\n    for event in events:\n        result[event] = 1\n    return result\n")
        try r.put("pair.txt", "same\nsame\n")
        try r.put("picture.bin", "a\u{0}b")
        var all = ""
        all += try await scene("reading: a whole file, a part, past the end, what is not there, a folder, what is not text",
                               [Self.read("stock.py"), Self.read("stock.py", from: 2, lines: 2), Self.read("stock.py", from: 9), Self.read("none.py"), Self.read("."), Self.read("picture.bin")], on: e)
        #expect(r.copied == 0, "reading needs no copy of the project")
        all += try await scene("an edit, and the lines it leaves", [Self.edit("stock.py", "        result[event] = 1", "        item = event[\"item\"]\n        result[item] = 1")], on: e)
        #expect(r.copied == 1 && r.text("stock.py")?.contains("item = event[\"item\"]\n        result[item] = 1\n    return result\n") == true)
        all += try await scene("edits that change nothing: not there, there twice, not there but close, a file that is missing",
                               [Self.edit("stock.py", "nothing like this", "x"), Self.edit("pair.txt", "same", "other"), Self.edit("stock.py", "  for event in events:\n  pass", "x"), Self.edit("none.py", "a", "b")], on: e)
        #expect(r.text("pair.txt") == "same\nsame\n")
        all += try await scene("a new file with its folders, then the same again", [Self.write("docs/notes/a.md", "# Notes\n\nOne.\n"), Self.write("docs/notes/a.md", "other")], on: e)
        #expect(r.text("docs/notes/a.md") == "# Notes\n\nOne.\n")
        all += try await scene("calls that cannot be carried out", [["read_file", "{}"], ["edit_file", #"{"path":"stock.py","old":"","new":"x"}"#], ["write_file", #"{"path":"a\nb","content":"x"}"#]], on: e)

        e.scripted.confirmsEverything = { _ in true }
        let before = r.text("stock.py")
        all += try await scene("when every command asks: reading does not, a change does, and a no holds",
                               [Self.read("pair.txt"), Self.edit("pair.txt", "same\nsame", "one\ntwo"), Self.write("b.txt", "x\n"), Self.read("pair.txt")], [true, false], on: e)
        #expect(r.text("pair.txt") == "one\ntwo\n" && r.text("b.txt") == nil && r.text("stock.py") == before)
        e.scripted.confirmsEverything = { _ in false }

        // Reading is no command: thirty reads do not bring the pause that comes after a few commands.
        e.commandsPerRequest = 3
        all += try await scene("many reads, then commands: only the commands count towards the pause",
                               (1...6).map { Self.read("pair.txt", from: $0 % 2 + 1, lines: 1) } + [["run_in_workshop", #"{"command":"echo 1"}"#], ["run_in_workshop", #"{"command":"echo 2"}"#],
                                ["run_in_workshop", #"{"command":"echo 3"}"#], Self.read("pair.txt", lines: 1), ["run_in_workshop", #"{"command":"echo 4"}"#]], [true], on: e)
        e.commandsPerRequest = 25

        // A chat from before these tools does not have them, whatever the model calls.
        e.givesFileTools = false
        let ran = r.ran
        all += try await scene("a chat without the tools for files", [Self.read("stock.py")], on: e)
        #expect(r.ran == ran)
        await e.shutdown()
        try Pinned.check(all, "engine/files.txt")
    }

    /// Off, as in the app, a summary carries nothing. On, the files come back as they are on the disk, the last used first.
    @Test(.timeLimit(.minutes(2))) func aSummaryCanCarryTheFilesUsedLast() async throws {
        let r = try FolderRunner(), e = try engine(r), budget = Compactor.filesBudget(32_768)
        try r.put("a.txt", "one\ntwo\n")
        try r.put("b.txt", "three\n")
        try r.put("large.txt", String(repeating: "a line of a large file\n", count: budget / 7))
        try r.put("gone.txt", "x\n")
        func chat() async throws -> UUID {
            let id = e.newConversation(effort: .low)
            e.setProject("test", for: id)
            for calls in [[Self.read("a.txt"), Self.read("b.txt"), Self.read("none.txt")], [Self.read("large.txt", lines: 3), Self.read("gone.txt"), Self.edit("a.txt", "two", "2")]] {
                e.send(String(decoding: try JSONSerialization.data(withJSONObject: calls, options: [.withoutEscapingSlashes]), as: UTF8.self), to: id)
                try await until { e.queue.isEmpty && e.activity == .idle }
            }
            // Changed by someone else, and taken away, after the agent saw them.
            try r.put("b.txt", "THREE\n")
            try FileManager.default.removeItem(at: r.folder.appending(path: "gone.txt"))
            e.compactNow(id)
            try await until { e.activity == .idle }
            return id
        }
        let plain = try #require(e.conversation(try await chat()))
        #expect(plain.compaction?.summary == "done" && plain.compaction?.files == nil && e.summaries.map(\.carried) == [0])
        #expect(e.summaryTokens == 5 && e.summaries.map(\.tokens) == [5] && e.summaries.first?.at == plain.messages.count)
        #expect(String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("\"files\"") == false)

        try r.put("a.txt", "one\ntwo\n"); try r.put("gone.txt", "x\n")
        e.carriesFiles = true
        let id = try await chat(), c = try #require(e.conversation(id))
        #expect(c.compaction?.files == "a.txt, lines 1-2 of 2:\n1\tone\n2\t2\n[This is the end of the file.]\n\nb.txt, lines 1-1 of 1:\n1\tTHREE\n[This is the end of the file.]")
        #expect(c.compaction?.summary == "done", "what the user reads is the notes alone")
        #expect(e.summaries.map(\.files) == [[], ["a.txt", "b.txt"]])
        #expect(e.summaries.count == 2 && (1...budget).contains(e.summaries[1].carried) && e.summaryTokens == 10)
        // What was sent once stays as it was, whatever becomes of the files, also after the chat is opened again.
        let sent = c.wireMessages()
        try r.put("a.txt", "other\n")
        #expect(e.conversation(id)?.wireMessages() == sent && sent[1].text.contains("2\t2\n") && sent[1].role == "user")
        #expect(try JSONDecoder().decode(Conversation.self, from: JSONEncoder().encode(c)).wireMessages() == sent)
        #expect(c.contextUsed >= plain.contextUsed + e.summaries[1].carried)

        // A chat without the tools for files has nothing to carry.
        e.givesFileTools = false
        let old = e.newConversation(effort: .low)
        e.setProject("test", for: old)
        e.send("hello", to: old)
        try await until { e.queue.isEmpty && e.activity == .idle }
        e.compactNow(old)
        try await until { e.activity == .idle }
        #expect(e.conversation(old)?.compaction != nil && e.conversation(old)?.compaction?.files == nil)
        await e.shutdown()
    }

    @Test func aChatKeepsTheToolsItStartedWith() throws {
        let e = ChatEngine(store: try ConversationStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)))
        let new = e.newConversation(effort: .low)
        e.setProject("site", for: new)
        #expect(e.conversation(new)?.hasFileTools == true && e.conversation(new)?.systemPrompt.contains("read_file") == true)
        e.givesFileTools = false
        let old = e.newConversation(effort: .low)
        e.setProject("site", for: old)
        #expect(e.conversation(old)?.hasFileTools == nil && e.conversation(old)?.systemPrompt.contains("read_file") == false)
        // Chats saved before the tools existed open without them.
        let saved = try JSONDecoder().decode(Conversation.self, from: Data(#"{"id":"\#(UUID().uuidString)","title":"","createdAt":0,"updatedAt":0,"systemPrompt":"x","effort":"low","messages":[],"contextUsed":0}"#.utf8))
        #expect(saved.hasFileTools == nil)
    }
}
