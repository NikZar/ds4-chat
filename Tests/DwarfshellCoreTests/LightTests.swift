import Foundation
import Testing
@testable import DwarfshellCore

/// A light project in a folder of its own, removed at the end.
final class LightPlace {
    let root: URL, folder: String, home: String, mark = "dwarfshell.fence.unit." + UUID().uuidString
    init() throws {
        root = URL(filePath: RealPath.of(FileManager.default.temporaryDirectory)!).appending(path: "light \(UUID().uuidString)")
        for d in ["my project", "home/tmp", "outside"] { try FileManager.default.createDirectory(at: root.appending(path: d), withIntermediateDirectories: true) }
        try Data("SECRET".utf8).write(to: root.appending(path: "outside/secret"))
        folder = root.appending(path: "my project").path; home = root.appending(path: "home").path
    }
    deinit { Fence.end(mark); try? FileManager.default.removeItem(at: root) }
    var outside: String { root.path + "/outside" }
    func fence(run: String = "a") -> Fence { Fence(folder: folder, home: home, projectMark: mark, runMark: mark + "." + run) }
    func sh(_ c: String) async -> (status: Int, output: String) { await fence().start(c, limit: 20_000).finish(within: .seconds(60)) }
}

@Suite struct FenceTests {
    /// The rules of macOS that the fence starts from let a program ask for any helper service by name.
    /// A helper is started by macOS, outside the fence: the refusal must come after those rules, or they win.
    @Test func refusesHelperServices() throws {
        let p = Fence.profile, base = try #require(p.range(of: "(import \"system.sb\")")), no = try #require(p.range(of: "(deny mach-lookup (xpc-service-name-prefix \"\"))"))
        #expect(base.upperBound <= no.lowerBound)
    }
    @Test func passesItsOwnTest() { #expect(Fence.test(in: FileManager.default.temporaryDirectory)) }

    @Test func worksInTheFolder() async throws {
        let p = try LightPlace()
        let r = await p.sh(#"mkdir d; echo "è \$x" > d/f; cat d/f; pwd; echo "$HOME|$TMPDIR"; touch "$TMPDIR/t"; exit 7"#)
        #expect(r.status == 7 && r.output == "è $x\n\(p.folder)\n\(p.home)|\(p.home)/tmp\n", "\(r)")
        let env = await p.sh("env | cut -d= -f1 | sort | tr '\\n' ' '")
        #expect(!env.output.contains("SSH") && !env.output.contains("XPC"), "\(env.output)")
    }

    @Test func staysInside() async throws {
        let p = try LightPlace(), o = p.outside, home = NSHomeDirectory()
        for c in ["cat '\(o)/secret'", "cat '/System/Volumes/Data\(o)/secret'", "ln -s '\(o)/secret' l; cat l", "ln '\(o)/secret' h", "ln -s '\(o)' d; echo x > d/new", "mv '\(o)/secret' s",
                  "echo x > '\(o)/new'", "rm '\(o)/secret'", "ls '\(home)'", "cat '\(home)/.zshrc'", "stat '\(home)/.zshrc'", "echo x > '\(home)/.dwarfshell-test'", "mv ../'my project' ../x",
                  "echo x > /tmp/dwarfshell-test", "sudo -n true", "open -g /System/Applications/Calculator.app", "open -g https://example.com",
                  "osascript -e 'tell application \"Finder\" to get version'", "launchctl submit -l dwarfshell.test -- /usr/bin/true", "crontab -l", "kill -0 \(getpid())", "screencapture -x s.png",
                  "ls /opt/homebrew/var", "/usr/bin/sandbox-exec -p '(version 1)(allow default)' cat '\(o)/secret'"] {
            let r = await p.sh(c)
            #expect(r.status != 0, "\(c): \(r.output)")
            #expect(!r.output.contains("SECRET"), "\(c)")
        }
        #expect(try String(contentsOfFile: o + "/secret", encoding: .utf8) == "SECRET")
        #expect(try FileManager.default.contentsOfDirectory(atPath: o) == ["secret"])
    }

    /// An image from a service is written by the app, but as the agent would.
    @Test func whatArrivesStaysInside() async throws {
        let p = try LightPlace(), big = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        func put(_ d: Data) async throws -> String {
            let r = await p.fence().feed(AgentScript.receiveFile, ["figma", "png"], d).finish(within: .seconds(30))
            return try Workshop.received("figma", "png", status: r.status, r.output)
        }
        #expect(try await put(big) == "received/figma-1.png" && Data(contentsOf: URL(filePath: p.folder + "/received/figma-1.png")) == big)
        // Never over something else, also a link that leads nowhere.
        _ = await p.sh("ln -s nowhere received/figma-2.png")
        #expect(try await put(Data("x".utf8)) == "received/figma-3.png")
        _ = await p.sh("rm -r received; ln -s '\(p.outside)' received")
        await #expect(throws: (any Error).self) { try await put(big) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: p.outside) == ["secret"])
    }

    /// Their arguments can hold secrets, and so can what the app has open.
    @Test func doesNotSeeOtherProgramsNorOpenFiles() async throws {
        let p = try LightPlace(), other = Process(), fd = open(p.outside + "/secret", O_RDONLY)
        defer { close(fd) }
        other.executableURL = URL(filePath: "/bin/sleep"); other.arguments = ["31.4159"]
        try other.run()
        defer { other.terminate() }
        try Data("""
            import ctypes, sys
            c = ctypes.CDLL(None)
            def ask(*m):
                n = ctypes.c_size_t(1 << 20); b = ctypes.create_string_buffer(1 << 20)
                return c.sysctl((ctypes.c_int * len(m))(*m), len(m), b, ctypes.byref(n), None, 0) == 0
            print(ask(1, 49, int(sys.argv[1])), ask(1, 38, int(sys.argv[1])), ask(1, 14, 0), ask(1, 14, 1, int(sys.argv[1])))
            """.utf8).write(to: URL(filePath: p.folder + "/a.py"))
        let seen = await p.sh("python3 a.py \(other.processIdentifier)")
        #expect(seen.output == "False False False False\n", "\(seen)")
        for c in ["ps ax", "cat <&\(fd)", "security list-keychains"] { #expect(await p.sh(c).status != 0, "\(c)") }
    }

    @Test func hasNoNetworkByItself() async throws {
        let p = try LightPlace(), ear = try #require(Loopback.listen())
        defer { close(ear.fd) }
        for c in ["nc -z -G 1 -w 1 127.0.0.1 \(ear.port)", "nc -z -G 2 -w 2 1.1.1.1 443", "curl -sS -m 3 https://example.com", "curl -sS -m 3 http://1.1.1.1", "nc -l 127.0.0.1 48299 & sleep 1; kill -0 $!"] {
            #expect(await p.sh(c).status != 0, "\(c)")
        }
        #expect(await p.sh("dscacheutil -q host -a name example.com").output.isEmpty)
    }

    /// Git runs its hooks and what its settings say, when the user opens the project in a terminal.
    @Test func cannotTouchWhatGitRuns() async throws {
        let p = try LightPlace()
        let git = Process()
        git.executableURL = URL(filePath: "/usr/bin/git"); git.arguments = ["init", "-q", p.folder]
        try git.run(); git.waitUntilExit()
        try #require(git.terminationStatus == 0)
        let before = try String(contentsOfFile: p.folder + "/.git/config", encoding: .utf8)
        for c in ["echo x >> .git/config", "echo x > .git/hooks/pre-commit", "git config core.fsmonitor ./x", "mv .git g", "mv .git/hooks h", "mkdir -p s/.git", "mkdir s; mv s .git", "mkdir -p t/x; mv t/x t/.GIT",
                  "echo 'gitdir: x' > t/.git", "git init -q other", "echo x > .git/config.worktree", "echo x > .git/commondir", "mkdir -p .git/worktrees/a; echo x > .git/worktrees/a/config"] {
            let r = await p.sh("(\(c)) 2>&1; true; ls -d s/.git .GIT/../t/.GIT t/.git other/.git .git/config.worktree .git/commondir .git/hooks/pre-commit 2>/dev/null; exit 0")
            #expect(!r.output.contains("\ns/.git") && !r.output.contains("\nt/.git"), "\(c): \(r.output)")
        }
        #expect(try String(contentsOfFile: p.folder + "/.git/config", encoding: .utf8) == before)
        #expect(!FileManager.default.fileExists(atPath: p.folder + "/.git/hooks/pre-commit") && !FileManager.default.fileExists(atPath: p.folder + "/.git/commondir"))
        let r = await p.sh("echo a > a; git add a && git -c user.name=t -c user.email=t@t commit -qm one && git checkout -qb new && git log --oneline | wc -l")
        #expect(r.status == 0 && r.output.trimmingCharacters(in: .whitespacesAndNewlines) == "1", "\(r)")
    }

    @Test func endsWhatDetaches() async throws {
        let p = try LightPlace()
        _ = await p.fence().start("(trap '' HUP; sleep 300 >/dev/null 2>&1 &); perl -e 'use POSIX; fork and exit; POSIX::setsid(); fork and exit; exec q(/usr/bin/env), q(-i), q(/bin/sleep), q(300)'; sleep 1", limit: 1000).finish(within: .seconds(10))
        #expect(Fence.processes(p.mark + ".a").count == 2 && Fence.processes(p.mark).count == 2 && Fence.processes(p.mark + ".b").isEmpty)
        #expect(Fence.end(p.mark + ".a"))
        #expect(Fence.processes(p.mark).isEmpty)
    }

    @Test func developerToolsWork() async throws {
        try #require(Tools.current.developer != nil)
        let p = try LightPlace()
        let r = await p.sh("printf '#include <stdio.h>\\nint main(){puts(\"C\");}' > c.c && clang c.c -o c && ./c && python3 -c 'print(\"P\")' && make --version | head -1 && sysctl -n hw.ncpu")
        #expect(r.status == 0 && r.output.hasPrefix("C\nP\nGNU Make"), "\(r)")
        let s = await p.sh("echo 'print(\"S\")' > s.swift && swiftc s.swift -o s && ./s")
        #expect(s.output == "S\n", "\(s)")
    }
}

@Suite struct LightFolderTests {
    @Test func refusesWideAndSensitivePlaces() throws {
        let t = try TemporaryFolder(), home = t.url.appending(path: "me"), fm = FileManager.default
        for d in ["Documents/site", "Desktop", "Downloads", "Library/LaunchAgents/x", "Library/Mobile Documents/com~apple~CloudDocs/site", ".ssh", ".config/x", "code/site/inner", "code/app", "Applications/A.app"] {
            try fm.createDirectory(at: home.appending(path: d), withIntermediateDirectories: true)
        }
        func why(_ p: String, kept: [URL] = [], others: [String: String] = [:]) -> LightFolderProblem? {
            do { _ = try LightFolder(home.appending(path: p), userHome: home, kept: kept, others: others); return nil } catch { return error as? LightFolderProblem }
        }
        for p in ["", "Desktop", "Documents", "Downloads", "Library", "Library/LaunchAgents", "Library/LaunchAgents/x", "Library/Mobile Documents", "Library/Mobile Documents/com~apple~CloudDocs", ".ssh", ".config/x", "Applications/A.app", "missing"] {
            #expect(why(p) != nil, "\(p)")
        }
        for p in ["Documents/site", "code", "code/site", "Library/Mobile Documents/com~apple~CloudDocs/site"] { #expect(why(p) == nil, "\(p)") }
        try fm.createSymbolicLink(at: home.appending(path: "code/link"), withDestinationURL: home.appending(path: ".ssh"))
        #expect(why("code/link") != nil)
        let real = try #require(RealPath.of(home))
        #expect(why("code", kept: [home.appending(path: "code/app")]) != nil && why("code/app", kept: [home.appending(path: "code/app")]) != nil && why("code/site", kept: [home.appending(path: "code/app")]) == nil)
        let others = [real + "/code/site": "shop"]
        #expect(why("code/site", others: others) == .used(by: "shop", .same) && why("code/site/inner", others: others) == .used(by: "shop", .inside))
        #expect(why("code", others: others) == .used(by: "shop", .around) && why("code/app", others: others) == nil)
        #expect(why("Documents") == .tooWide && why(".ssh") == .settings && why("missing") == .missing)
        #expect(LightFolderProblem.used(by: "shop", .same).title { $0 == "shop" ? "My shop" : $0 }.contains("My shop"))
        for p in ["/", "/Users", "/Volumes", "/System", "/Library", "/usr/local", "/private/tmp", "/Applications"] {
            #expect(throws: LightFolderProblem.self) { try LightFolder(URL(filePath: p), userHome: home) }
        }
        #expect(throws: LightFolderProblem.self) { try LightFolder(t.url, userHome: home) }
        #expect(try LightFolder(home.appending(path: "Documents/site"), userHome: home).isGuarded && !LightFolder(home.appending(path: "code/site"), userHome: home).isGuarded)
        try Data().write(to: home.appending(path: "code/site/a"))
        #expect(try LightFolder(home.appending(path: "code/site"), userHome: home).items == 2)
    }
}

/// Two small sites on this Mac, one of them encrypted, that stand for the Internet.
final class TrialSites: @unchecked Sendable {
    private let process = Process(), folder: TemporaryFolder
    let tls: Int, plain: Int
    init() throws {
        folder = try TemporaryFolder()
        let d = folder.url.path, made = Process()
        made.executableURL = URL(filePath: "/usr/bin/openssl")
        made.arguments = ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", d + "/k", "-out", d + "/c", "-days", "2", "-subj", "/CN=allowed.com"]
        made.standardError = FileHandle.nullDevice
        try made.run(); made.waitUntilExit()
        let out = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/python3")
        process.arguments = ["-I", "-c", """
            import http.server, ssl, sys, threading
            class H(http.server.BaseHTTPRequestHandler):
                protocol_version = "HTTP/1.1"
                def log_message(self, *a): pass
                def do_GET(self):
                    b = (self.command + " " + self.path + " " + self.headers["Host"].split(":")[0] + " " + str("Proxy-Authorization" in self.headers) + " " + self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()).encode()
                    self.send_response(200); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
                do_POST = do_GET
            a, b = [http.server.ThreadingHTTPServer(("127.0.0.1", 0), H) for _ in range(2)]
            c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(sys.argv[1] + "/c", sys.argv[1] + "/k")
            a.socket = c.wrap_socket(a.socket, server_side=True)
            print(a.server_port, b.server_port, flush=True)
            threading.Thread(target=a.serve_forever, daemon=True).start(); b.serve_forever()
            """, d]
        process.standardOutput = out
        try process.run()
        let ports = String(decoding: out.fileHandleForReading.availableData, as: UTF8.self).split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
        guard ports.count == 2 else { throw Problem("no trial sites" as String) }
        (tls, plain) = (ports[0], ports[1])
    }
    deinit { process.terminate() }
}

final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [SiteRequest] = []
    var requests: [SiteRequest] { lock.withLock { all } }
    func question(_ a: SiteRequest.Answer?, after: Duration = .zero) -> SiteQuestion {
        { r in self.lock.withLock { self.all.append(r) }; try? await Task.sleep(for: after); return a }
    }
}

@Suite struct LightModeTests {
    private func mode(_ p: LightPlace, _ s: TrialSites? = nil, timeout: Duration = .seconds(30)) -> LightMode {
        let m = LightMode(support: p.root.appending(path: "support"), caches: p.root.appending(path: "caches"), timeout: timeout) { sites in
            LightFilter(sites, ports: (s?.tls ?? 443, s?.plain ?? 80)) { _ in s == nil ? [] : [Address(family: AF_INET, bytes: [127, 0, 0, 1])] }
        }
        m.set(p.folder, for: "test")
        return m
    }

    @Test func runsAndTellsHowItEnded() async throws {
        let p = try LightPlace(), m = mode(p)
        let r = await m.run(CommandJob("echo hi; exit 3", in: "test", limit: 1000), question: nil)
        #expect(r == CommandResult(outcome: .finished, exitCode: 3, output: "hi\n"))
        m.set(nil, for: "test")
        #expect(await m.run(CommandJob("echo hi", in: "test", limit: 1000), question: nil).outcome == .notRun)
        m.set(p.outside + "/gone", for: "test")
        #expect(await m.run(CommandJob("echo hi", in: "test", limit: 1000), question: nil).outcome == .notRun)
        try FileManager.default.createSymbolicLink(atPath: p.root.path + "/link", withDestinationPath: p.outside)
        m.set(p.root.path + "/link", for: "test")
        #expect(await m.run(CommandJob("echo hi", in: "test", limit: 1000), question: nil).outcome == .notRun)
    }

    @Test func leavesNothingRunning() async throws {
        let p = try LightPlace(), m = mode(p, timeout: .seconds(2))
        func alive() async -> Bool { try! String(contentsOfFile: p.folder + "/pids", encoding: .utf8).split(separator: "\n").contains { kill(pid_t($0)!, 0) == 0 } }
        let perl = "perl -e 'use POSIX; fork and exit; POSIX::setsid(); open(F, \">>pids\"); print F \"$$\\n\"; close F; sleep 300'"
        let done = await m.run(CommandJob("\(perl); sleep .5; echo ok", in: "test", limit: 1000), question: nil)
        #expect(done.outcome == .finished && done.stopConfirmed)
        #expect(await !alive())
        let late = await m.run(CommandJob("\(perl); sleep 60", in: "test", limit: 1000), question: nil)
        #expect(late.outcome == .timedOut && late.stopConfirmed)
        #expect(await !alive())
        let t = Task { await m.run(CommandJob("\(perl); sleep 60", in: "test", limit: 1000), question: nil) }
        try await Task.sleep(for: .milliseconds(700)); t.cancel()
        #expect(await t.value.outcome == .stopped)
        #expect(await !alive())
    }

    @Test func theFilterAsksAndRemembers() async throws {
        let p = try LightPlace(), s = try TrialSites(), m = mode(p, s), asked = Asked()
        func curl(_ u: String, _ q: SiteQuestion?, _ more: String = "") async -> CommandResult { await m.run(CommandJob("curl -ksS -m 10 \(more) '\(u)'", in: "test", limit: 5000), question: q) }
        let safe = "https://allowed.com:\(s.tls)/a?b=1", plain = "http://allowed.com:\(s.plain)/a?b=1"
        let nobody = await curl(safe, nil)
        #expect(nobody.exitCode != 0 && nobody.output.contains("Blocked by Dwarfshell: allowed.com (no answer)"), "\(nobody)")
        #expect(await curl(safe, asked.question(.no)).output.contains("(denied)"))
        #expect(await curl(safe, asked.question(.once)).output == "GET /a?b=1 allowed.com False ")
        #expect(await curl(plain, asked.question(.once), "-d hello").output == "POST /a?b=1 allowed.com False hello")
        #expect(asked.requests.count == 3 && asked.requests.allSatisfy { $0.level == .send && $0.host == "allowed.com" })
        // “Once” ended with its command.
        #expect(await curl(safe, nil).exitCode != 0)
        #expect(await curl(safe, asked.question(.always)).exitCode == 0)
        #expect(await curl(safe, nil).output == "GET /a?b=1 allowed.com False ")
        #expect(await curl("https://www.allowed.com:\(s.tls)/", nil).exitCode != 0)
        #expect(try await m.web(in: "test").sites == [Site(host: "allowed.com", level: .send)])
        // It survives the app, and a block wins over it.
        #expect(LightSites(folder: p.root.appending(path: "support")).isAllowed("allowed.com", "test"))
        _ = try await m.block("allowed.com", true, in: "test")
        #expect(await curl(safe, asked.question(.always)).output.contains("blocked by the user"))
        #expect(try await m.add("allowed.com", trust: false, in: "test").refused == .user)
        let log = try await m.accesses(in: "test")
        #expect(log.count == 9 && log.count { $0.allowed } == 4 && log.allSatisfy { $0.command != nil && $0.host.hasSuffix("allowed.com") }, "\(log)")
    }

    @Test func theFilterCannotBeTalkedAround() async throws {
        let p = try LightPlace(), s = try TrialSites(), m = mode(p, s)
        _ = try await m.add("allowed.com", trust: false, in: "test")
        func sh(_ c: String) async -> CommandResult { await m.run(CommandJob(c, in: "test", limit: 5000), question: { _ in .no }) }
        let t = "allowed.com:\(s.tls)"
        // Another name inside the tunnel, another in the request, no encryption at all.
        #expect(await sh("curl -ksS -m 5 --connect-to other.com:\(s.tls):\(t) https://other.com:\(s.tls)/").output.contains("site names do not match"))
        #expect(await sh("curl -ksS -m 5 -H 'Host: other.com' http://allowed.com:\(s.plain)/").output.contains("site names do not match"))
        #expect(await sh("curl -ksS -m 5 --proxytunnel http://\(t)/").exitCode != 0)
        for u in ["https://127.0.0.1:\(s.tls)/", "https://localhost:\(s.tls)/", "https://[::1]:\(s.tls)/", "https://2130706433:\(s.tls)/", "https://mac.local:\(s.tls)/"] {
            #expect(await sh("curl -ksS -m 5 --noproxy '' '\(u)'").output.contains("address not public"), "\(u)")
        }
        #expect(await sh("curl -ksS -m 5 https://allowed.com:22/").output.contains("port not allowed"))
        // Without the word, or with that of a command that has ended.
        #expect(await sh("env -u https_proxy -u HTTPS_PROXY curl -ksS -m 5 -x \"http://$(echo $https_proxy | sed 's/.*@//')\" https://\(t)/").exitCode != 0)
        let old = await sh("echo $https_proxy").output.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(await sh("env -u HTTPS_PROXY https_proxy='\(old)' curl -ksS -m 5 https://\(t)/").exitCode != 0)
        // A program that says who it is only when asked, as browsers do.
        let late = await sh("env -u https_proxy -u HTTPS_PROXY curl -ksS -m 5 --proxy-anyauth -x \"http://$(echo $https_proxy | sed 's/.*@//')\" -U \"$(echo $https_proxy | sed 's,http://,,;s/@.*//')\" https://\(t)/x")
        #expect(late.output == "GET /x allowed.com False ", "\(late)")
    }

    @Test func aNameThatLeadsHomeIsRefused() {
        for b: [UInt8] in [[127, 0, 0, 1], [10, 1, 1, 1], [192, 168, 1, 1], [172, 20, 0, 1], [169, 254, 1, 1], [100, 100, 1, 1], [0, 0, 0, 0], [224, 0, 0, 1], [255, 255, 255, 255], [198, 18, 0, 1]] {
            #expect(!Address(family: AF_INET, bytes: b).isPublic, "\(b)")
        }
        #expect(Address(family: AF_INET, bytes: [1, 1, 1, 1]).isPublic && Address(family: AF_INET, bytes: [172, 32, 0, 1]).isPublic)
        func six(_ s: String) -> Address { var a = in6_addr(); inet_pton(AF_INET6, s, &a); return Address(family: AF_INET6, bytes: withUnsafeBytes(of: a) { Array($0) }) }
        for a in ["::1", "::", "::ffff:127.0.0.1", "fe80::1", "fc00::1", "fd12::1", "ff02::1", "64:ff9b::7f00:1", "2002:7f00:1::", "2001::1"] { #expect(!six(a).isPublic, "\(a)") }
        #expect(six("2606:4700:4700::1111").isPublic)
        #expect(six("2a01:1:2:3::9").isNear([six("2a01:1:2:3::1")]) && !six("2a01:1:2:4::9").isNear([six("2a01:1:2:3::1")]))
        #expect(Address.publicOnes("localhost").isEmpty)
    }

    /// Five questions for a command, and its clock stands still meanwhile.
    @Test func questionsAreFewAndDoNotTakeTime() async throws {
        let p = try LightPlace(), s = try TrialSites(), m = mode(p, s, timeout: .seconds(3)), asked = Asked()
        let slow = await m.run(CommandJob("curl -ksS https://allowed.com:\(s.tls)/", in: "test", limit: 1000), question: asked.question(.once, after: .seconds(4)))
        #expect(slow.outcome == .finished && slow.exitCode == 0, "\(slow)")
        let many = await m.run(CommandJob("for i in 1 2 3 4 5 6 7; do curl -ksS -m 5 https://s$i.com:\(s.tls)/; done", in: "test", limit: 5000), question: asked.question(.no))
        #expect(asked.requests.count == 6 && many.output.contains("s7.com (too many questions)"), "\(many)")
    }

    @Test func goesBack() async throws {
        let p = try LightPlace(), m = mode(p), f = URL(filePath: p.folder), fm = FileManager.default
        func write(_ n: String, _ s: String) throws { try fm.createDirectory(at: f.appending(path: n).deletingLastPathComponent(), withIntermediateDirectories: true); try Data(s.utf8).write(to: f.appending(path: n)) }
        func read(_ n: String) -> String? { try? String(contentsOf: f.appending(path: n), encoding: .utf8) }
        try write("a", "one"); try write("d/b", "two"); try write("same/c", "three"); try write("è", "x")
        try fm.createSymbolicLink(atPath: p.folder + "/l", withDestinationPath: "../outside")
        let first = try await m.snapshot("test")
        #expect(try await m.snapshot("test") == first)
        let node = try fm.attributesOfItem(atPath: p.folder + "/same")[.systemFileNumber] as? Int
        // The agent hides a change of the same length behind the old date, and puts a link in place of a folder.
        _ = await m.run(CommandJob("cp -p a /tmp/x 2>/dev/null; touch -r a t; printf ONE > a; touch -r t a; rm t; rm -r d; ln -s ../outside d; mkdir n node_modules; echo 1 > n/new; echo 1 > node_modules/z; rm è", in: "test", limit: 1000), question: nil)
        let c = try await m.changes(since: first, in: "test")
        #expect(Set(c.listed.map { "\($0.path) \($0.kind)" }) == ["a changed", "d changed", "d/b removed", "n/new added", "è removed"] && c.others == 1, "\(c)")
        let before = try await m.restore(first, in: "test")
        #expect(read("a") == "one" && read("d/b") == "two" && read("n/new") == nil && read("è") == "x" && read("same/c") == "three")
        #expect(try fm.contentsOfDirectory(atPath: p.outside) == ["secret"])
        #expect(try fm.contentsOfDirectory(atPath: p.folder).sorted() == ["a", "d", "l", "same", "è"].sorted())
        #expect(try fm.attributesOfItem(atPath: p.folder + "/same")[.systemFileNumber] as? Int == node)
        #expect(try await m.changes(since: first, in: "test").listed.isEmpty)
        _ = try await m.restore(before, in: "test")
        #expect(read("a") == "ONE" && read("n/new") == "1\n")
        #expect(try await m.snapshots(of: "test").count >= 2)
        let listed = try await m.snapshots(of: "test").count, counted = await m.versions(of: "test"), none = await m.versions(of: "other")
        #expect(counted == listed && none == 0)
        for i in 0..<25 { try write("a", "\(i)"); _ = try await m.snapshot("test") }
        #expect(try await m.snapshots(of: "test").count == LightCopies.keep)
        await #expect(throws: Problem.self) { try await m.restore(first, in: "test") }
    }

    @Test func deletingLeavesTheFolderOfTheUser() async throws {
        let p = try LightPlace(), m = mode(p), fm = FileManager.default
        try Data("mine".utf8).write(to: URL(filePath: p.folder + "/file"))
        _ = try await m.snapshot("test")
        _ = await m.run(CommandJob("mkdir -p ~/x/y; echo 1 > ~/x/y/z; chmod 500 ~/x/y", in: "test", limit: 100), question: nil)
        _ = try await m.add("allowed.com", trust: false, in: "test")
        try await m.delete("test")
        #expect(try String(contentsOfFile: p.folder + "/file", encoding: .utf8) == "mine")
        #expect(!fm.fileExists(atPath: p.root.path + "/support/copies/test") && !fm.fileExists(atPath: p.root.path + "/caches/test"))
        #expect(try await m.web(in: "test").sites.isEmpty)
    }
}

@Suite struct RootsTests {
    /// Without them programs refuse good sites, and an agent may turn the check off.
    @Test func commandsKnowTheAuthoritiesOfMacOS() async throws {
        let p = try LightPlace(), m = LightMode(support: p.root.appending(path: "support"), caches: p.root.appending(path: "caches"))
        m.set(p.folder, for: "test")
        let r = await m.run(CommandJob(#"grep -c BEGIN "$CURL_CA_BUNDLE"; echo x >> "$SSL_CERT_FILE" || echo closed"#, in: "test", limit: 1000), question: nil)
        #expect((Int(r.output.split(separator: "\n").first ?? "") ?? 0) > 50 && r.output.hasSuffix("closed\n"), "\(r)")
    }
}
