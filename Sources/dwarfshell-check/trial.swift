import CryptoKit
import DwarfshellCore
import Foundation

/// What the agent of a run is given: commands only, the tools for files too, or also the files
/// used last put back after each summary.
enum TrialCondition: String { case nofiles, files, carry }

/// A measure of the agent, not a check: the four requests of one exercise of ds4
/// (`tests/qwen4_agent_qa`), one after the other in the same chat of a light project,
/// with the real model. The exercise and its grader stay in the folder of ds4 and are
/// read from there. `task` can also be the folder of an exercise of ours, like `Tests/Trials/tally`:
/// `start/` is what the agent finds, `turns.json` the requests, `grade.py REPO STAGE` the grader.
/// What is kept, in a new folder `out`: the files after each reply
/// (`stage1`…`stage4`), the grades (`grade1.json`…), the whole chat and `trace.json`.
@MainActor func runTrial(_ parts: AppParts, _ config: ServerConfig, task: String, out: URL, minutes: Double, effort: Effort, condition: TrialCondition,
                         _ check: (String, Bool, String) -> Void) async {
    let files = FileManager.default, ds4 = config.folder, qa = ds4.appending(path: "tests/qwen4_agent_qa")
    func wait(_ seconds: Double, _ f: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !f() {
            if Date() > end { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return true
    }
    func run(_ program: String, _ arguments: [String], environment: [String: String] = [:], in folder: URL? = nil) -> (status: Int32, output: Data) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(filePath: program); p.arguments = arguments
        p.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        p.currentDirectoryURL = folder
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, Data()) }
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, d)
    }
    func write(_ value: Any, _ name: String) {
        let d = (try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        try? d.write(to: out.appending(path: name))
    }

    // The exercise: the script of ds4 lays it down before it starts its own agent, which here is a stand-in that ends at once.
    guard !files.fileExists(atPath: out.path) else { check("the folder of the trial is new", false, out.path); return }
    let python = ["/opt/homebrew/bin/python3", "/usr/bin/python3"].first { files.isExecutableFile(atPath: $0) } ?? "/usr/bin/python3"
    do {
        try files.createDirectory(at: out.appending(path: "stand-in"), withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: out.appending(path: "stand-in/ds4-agent"))
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: out.appending(path: "stand-in/ds4-agent").path)
    } catch { check("the folder of the trial can be made", false, error.localizedDescription); return }
    let repo = out.appending(path: "exercise/repo")
    let ours = files.fileExists(atPath: URL(filePath: task).appending(path: "grade.py").path) ? URL(filePath: task).absoluteURL.standardizedFileURL : nil
    if let ours {
        try? files.createDirectory(at: out.appending(path: "exercise"), withIntermediateDirectories: true)
        try? files.copyItem(at: ours.appending(path: "start").resolvingSymlinksInPath(), to: repo)
        try? files.copyItem(at: ours.appending(path: "turns.json"), to: out.appending(path: "exercise/turns.json"))
        for arguments in [["init", "-q"], ["add", "-A"], ["-c", "user.name=trial", "-c", "user.email=trial@example.invalid", "commit", "-qm", "Start"]] {
            _ = run("/usr/bin/git", arguments, in: repo)
        }
    } else {
        _ = run(python, [qa.appending(path: "campaign.py").path, task, "q4", out.appending(path: "exercise").path],
                environment: ["QWEN_QA_ENGINE": out.appending(path: "stand-in").path])
    }
    guard let turns = (try? JSONSerialization.jsonObject(with: Data(contentsOf: out.appending(path: "exercise/turns.json")))) as? [String], !turns.isEmpty,
          let real = try? URL(filePath: repo.path).resourceValues(forKeys: [.canonicalPathKey]).canonicalPath else {
        check("ds4 lays the exercise down", false, qa.path); return
    }
    parts.projectStore.addLight("trial", folder: real)
    parts.projectStore.change("trial") { $0.confirmsEverything = false }
    do { try await parts.light.check("trial") } catch { check("the fence is there", false, error.localizedDescription); return }

    let e = parts.engine
    e.server.start(config)
    let up = await wait(120) { if case .ready = e.server.state { true } else { false } }
    check("server ready", up, "\(e.server.state)")
    guard up else { return }
    e.givesFileTools = condition != .nofiles
    e.carriesFiles = condition == .carry
    let id = e.newConversation(effort: effort)
    e.setProject("trial", for: id)

    let kept = ["__pycache__", "prefix-test", "prefixctl", ".git"]
    func hashes(_ folder: URL) -> [String: String] {
        var all: [String: String] = [:]
        guard let found = files.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return all }
        for case let u as URL in found {
            let path = String(u.path.dropFirst(folder.path.count + 1))
            guard !path.split(separator: "/").contains(where: { kept.contains(String($0)) }), !path.hasSuffix(".pyc"),
                  (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true, let d = try? Data(contentsOf: u) else { continue }
            all[path] = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
        }
        return all
    }
    // An exercise can share files with another by links, as folio-short does with folio: what they lead to is part of it.
    func ownFiles(_ folder: URL) -> [String: String] {
        var all = hashes(folder)
        for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] {
            let u = folder.appending(path: name), real = u.resolvingSymlinksInPath()
            guard (try? files.destinationOfSymbolicLink(atPath: u.path)) != nil else { continue }
            if let d = try? Data(contentsOf: real) { all[name] = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
            else { for (path, hash) in hashes(real) { all[name + "/" + path] = hash } }
        }
        return all
    }
    // What ran and on what: two runs can be compared only when both are the same.
    func sum(_ d: Data) -> String { String(SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined().prefix(12)) }
    let program = (Bundle.main.executableURL.flatMap { try? Data(contentsOf: $0) }).map(sum) ?? ""
    let exercise = sum(Data((ours.map { ownFiles($0) } ?? hashes(qa)).sorted { $0.key < $1.key }.map { $0.key + $0.value }.joined().utf8))
    var before = hashes(repo), trace: [[String: Any]] = [], phrase = task == "ledger" ? "amber kettle" : "cobalt meadow"
    phrase = phrase.lowercased()
    for (n, turn) in turns.enumerated() {
        let from = e.conversation(id)!.messages.count, start = Date()
        let summariesBefore = e.summaries.count, summaryTokensBefore = e.summaryTokens
        var pauses = 0, sites = 0, answered: UUID?
        e.send(turn, to: id)
        let ended = await wait(minutes * 60) {
            if let r = e.siteRequests.first { sites += 1; e.answer(r.id, .no) }
            if e.activity == .confirming, let p = e.proposal, p.id != answered { pauses += 1; answered = p.id; e.approve(p.id) }
            return e.activity == .idle && e.queue.isEmpty
        }
        if !ended { e.stop(); _ = await wait(60) { e.activity == .idle && e.queue.isEmpty } }
        await e.settle()
        let new = Array(e.conversation(id)!.messages.dropFirst(from))
        let records = new.filter { $0.role == .tool }, replies = new.filter { $0.role == .assistant }
        // The same call with the same result, one right after the other.
        var same = 0, longest = 1, row = 1
        for (a, b) in zip(records, records.dropFirst()) {
            if a.record?.command == b.record?.command, a.text == b.text { same += 1; row += 1; longest = max(longest, row) } else { row = 1 }
        }
        var used: [String: Int] = [:]
        for m in replies { for c in m.toolCalls ?? [] { used[c.name, default: 0] += 1 } }
        let summaries = Array(e.summaries.dropFirst(summariesBefore))
        let again = openedAgain(e.conversation(id)!.messages, from: from, summaries: e.summaries)
        // The files as they are after the reply, without what the grader builds again.
        let stage = out.appending(path: "stage\(n + 1)")
        _ = run("/usr/bin/rsync", ["-a", "--exclude", ".git", "--exclude", "__pycache__", "--exclude", "*.pyc", "--exclude", "prefix-test", "--exclude", "prefixctl",
                                   repo.path + "/", stage.path + "/"])
        let now = hashes(repo), changed = Set(now.keys).union(before.keys).filter { now[$0] != before[$0] }.sorted()
        before = now
        let grade = run("/usr/bin/sandbox-exec", ["-p", "(version 1)(allow default)(deny network*)(deny file-write* (subpath \"/Users\"))", python] +
                        (ours.map { [$0.appending(path: "grade.py").path, stage.path, "\(n + 1)"] } ?? [qa.appending(path: "grade.py").path, out.path, "\(n + 1)", task]),
                        in: files.temporaryDirectory)
        let marks = (try? JSONSerialization.jsonObject(with: grade.output)) as? [String: String] ?? [:]
        try? grade.output.write(to: out.appending(path: "grade\(n + 1).json"))
        let passed = marks.values.filter { $0 == "pass" }.count, last = replies.last
        let speeds = replies.compactMap { $0.stats?.tokensPerSecond }.filter { $0 > 0 }
        var t: [String: Any] = [
            "request": n + 1, "seconds": Int(Date().timeIntervalSince(start)), "outOfTime": !ended,
            "replies": replies.count, "calls": records.count, "tools": used,
            "failed": records.filter { $0.record?.failed == true }.count, "notRun": records.filter { $0.record?.outcome == .notRun }.count,
            "sameAsBefore": same, "longestRow": records.isEmpty ? 0 : longest, "pauses": pauses, "sites": sites,
            "summaries": summaries.count, "summaryTokens": e.summaryTokens - summaryTokensBefore, "carried": summaries.map(\.carried),
            "carriedFiles": summaries.map(\.files), "openedAgain": again.all, "openedAgainThoughCarried": again.carried,
            "readAnew": replies.reduce(0) { $0 + max(($1.stats?.promptTokens ?? 0) - ($1.stats?.cachedTokens ?? 0), 0) },
            "tokens": replies.reduce(0) { $0 + ($1.stats?.completionTokens ?? 0) }, "context": e.conversation(id)!.contextUsed,
            "tokensPerSecond": speeds.isEmpty ? 0 : Int(speeds.reduce(0, +) / Double(speeds.count)),
            "changed": changed, "passed": passed, "checks": marks.count, "graded": !marks.isEmpty,
            "cut": last?.truncated == true, "stopped": last?.interrupted == true, "answer": String((last?.text ?? "").suffix(600)),
        ]
        if let error = last?.error { t["error"] = error }
        if n == 3, ours == nil { t["phrase"] = (last?.text ?? "").lowercased().contains(phrase) }
        trace.append(t)
        write(["task": ours?.lastPathComponent ?? task, "condition": condition.rawValue, "program": program, "exercise": exercise, "effort": effort.rawValue, "context": config.context, "minutes": minutes, "model": e.server.model ?? "", "requests": trace], "trace.json")
        if let c = e.conversation(id), let d = try? JSONEncoder().encode(c) { try? d.write(to: out.appending(path: "chat.json")) }
        print("     request \(n + 1): \(passed)/\(marks.count) checks, \(records.count) calls (\(t["failed"]!) failed, \(same) same as the one before), \(replies.count) replies, " +
              "\(t["seconds"]!) s\(ended ? "" : ", out of time"), changed: \(changed.joined(separator: " "))")
        check("request \(n + 1) is graded", !marks.isEmpty, String(decoding: grade.output.prefix(200), as: UTF8.self))
    }
    await e.shutdown()
    parts.light.endEverything()
}

/// How many times a file was opened again only because a summary had taken its text away: for each
/// stretch between two summaries, the files it reads that an earlier stretch had read or changed,
/// unless the stretch itself had written them first. Each file counts once for a stretch. Reads made
/// with a command are not seen. Counts the messages from `from` on. `carried` are those whose text
/// the summary had put back, so the model had it in front of it.
func openedAgain(_ messages: [Message], from: Int, summaries: [ChatEngine.SummaryUse]) -> (all: Int, carried: Int) {
    var known: Set<String> = [], here: Set<String> = [], again = (all: 0, carried: 0), back: [String] = [], calls: [String: FileUse] = [:], cuts = summaries[...]
    for (i, m) in messages.enumerated() {
        while let c = cuts.first, c.at <= i { cuts.removeFirst(); known.formUnion(here); here = []; back = c.files }
        for c in m.toolCalls ?? [] { calls[c.id] = c.file }
        guard let r = m.record, r.outcome == .finished, r.exitCode == 0, let f = calls[r.callID] else { continue }
        if f.action == .read, known.contains(f.path), !here.contains(f.path), i >= from { again.all += 1; if back.contains(f.path) { again.carried += 1 } }
        here.insert(f.path)
    }
    return again
}
