import CFence
import Foundation

/// What a command of a light project may touch: its folder, a folder of its own
/// for caches, and the filter. The rest of the Mac is refused by macOS itself.
struct Fence: Sendable {
    /// Both real paths, without links.
    let folder: String
    let home: String
    /// Of the filter. Without it there is no network at all.
    var port: UInt16?
    /// Who may vouch for a site, in a file that commands can only read.
    var roots: String?
    /// One for everything a project runs, and one for each command.
    let projectMark: String
    let runMark: String
    /// Where a session may listen. Its `PortGuard` keeps it to this Mac.
    var listens: UInt16?
    /// Ports of the sessions of the same project, for commands to try them.
    var reaches: [UInt16] = []

    /// Everything is refused unless a line below allows it. Paths come only as
    /// parameters: a name can never become a rule.
    static let profile = #"""
        (version 1)
        (deny default)
        (import "system.sb")
        ; system.sb lets a program ask macOS for any helper service by name, its own too: a helper is started
        ; by macOS and not by the program, so it would be born outside the fence.
        (deny mach-lookup (xpc-service-name-prefix ""))
        (allow process-fork)
        (allow process-exec)
        (allow signal (target same-sandbox))
        ; "deny default" leaves this one open: it must be said. The price is nohup, which asks about launchd.
        (deny process-info*)
        (allow process-info* (target same-sandbox))
        ; What the Mac is, never what runs on it: other programs may have secrets in their arguments.
        ; system.sb allows all of it, so first it is taken away.
        (deny sysctl-read)
        (allow sysctl-read
          (sysctl-name-prefix "hw.") (sysctl-name-prefix "machdep.") (sysctl-name-prefix "vm.") (sysctl-name-prefix "kern.os")
          (sysctl-name "kern.argmax") (sysctl-name "kern.hostname") (sysctl-name "kern.version") (sysctl-name "kern.secure_kernel") (sysctl-name "kern.usrstack64")
          (sysctl-name "kern.maxfiles") (sysctl-name "kern.maxfilesperproc") (sysctl-name "kern.maxproc") (sysctl-name "kern.maxprocperuid") (sysctl-name "kern.ngroups")
          (sysctl-name "kern.boottime") (sysctl-name-prefix "sysctl."))
        (allow file-read-metadata
          (path-ancestors (param "PROJECT")) (path-ancestors (param "HOME")) (path-ancestors (param "TOOLS")) (path-ancestors "/Library/Developer/x")
          (path-ancestors "/opt/homebrew/x")
          (literal "/etc") (literal "/tmp") (literal "/var") (literal "/private/tmp") (literal "/private/var"))
        (allow file-read*
          (literal "/")
          (subpath "/usr") (subpath "/bin") (subpath "/sbin") (subpath "/System") (subpath "/private/etc")
          (subpath "/Library/Developer") (subpath "/Library/Frameworks") (subpath "/Library/Java") (subpath "/Library/Apple")
          (literal "/Library/Preferences/com.apple.dt.Xcode.plist")
          (literal "/private/var/db/xcode_select_link") (literal "/private/var/select/sh") (subpath "/private/var/db/timezone")
          (subpath "/opt/homebrew") (subpath (param "TOOLS")))
        ; Databases and settings of services that the user may have installed.
        (deny file-read*
          (subpath "/opt/homebrew/var") (subpath "/opt/homebrew/etc") (subpath "/usr/local/var") (subpath "/usr/local/etc"))
        (allow file-read*
          (subpath "/opt/homebrew/etc/openssl@3") (subpath "/opt/homebrew/etc/ca-certificates")
          (subpath "/usr/local/etc/openssl@3") (subpath "/usr/local/etc/ca-certificates"))
        (allow file-read* file-write* (subpath (param "PROJECT")) (subpath (param "HOME")))
        ; The user's own Git runs what these files say, outside the fence.
        (deny file-write*
          (require-all (subpath (param "PROJECT"))
            (require-any
              (regex #"/\.[gG][iI][tT]$")
              (regex #"/\.[gG][iI][tT]/(.*/)?([cC][oO][nN][fF][iI][gG](\.[^/]*)?|[hH][oO][oO][kK][sS]|[cC][oO][mM][mM][oO][nN][dD][iI][rR])(/.*)?$"))))
        (deny file-write-unlink (literal (param "PROJECT")) (literal (param "HOME")))
        (allow file-write-data file-ioctl (literal "/dev/null") (literal "/dev/tty") (literal "/dev/dtracehelper"))
        ; Nobody answers to these names. They only tell whose fence this is.
        (allow mach-lookup (global-name (param "PROJECT_MARK")) (global-name (param "RUN_MARK")))
        """#
    private static let vouchers = "\n(allow file-read* (literal (param \"ROOTS\")))\n"
    private static let network = "\n(allow network-outbound (remote tcp (param \"FILTER\")))\n"

    func arguments(_ command: [String]) -> [String] {
        var a = ["-p", Self.profile + (port == nil ? "" : Self.network) + (roots == nil ? "" : Self.vouchers)]
        for (i, p) in (reaches + (listens.map { [$0] } ?? [])).enumerated() {
            a[1] += "(allow network-outbound (remote tcp (param \"REACH\(i)\")))\n"
            a += ["-D", "REACH\(i)=localhost:\(p)"]
        }
        if let listens {
            a[1] += "(allow network-bind network-inbound (local tcp (param \"LISTEN\")))\n"
            // In here this module of many web tools loads and then never tells that a file
            // has changed. When they cannot load it, they look at the files by themselves.
            a[1] += "(deny file-read* (regex #\"/fsevents[.]node$\"))\n"
            a += ["-D", "LISTEN=localhost:\(listens)"]
        }
        for (k, v) in [("PROJECT", folder), ("HOME", home), ("TOOLS", Tools.current.root), ("PROJECT_MARK", projectMark), ("RUN_MARK", runMark)] { a += ["-D", "\(k)=\(v)"] }
        if let port { a += ["-D", "FILTER=localhost:\(port)"] }
        if let roots { a += ["-D", "ROOTS=\(roots)"] }
        return a + command
    }

    /// Nothing of the app's own environment, which may hold anything.
    func environment(proxy: String?) -> [String: String] {
        let t = Tools.current
        var e = ["HOME": home, "TMPDIR": home + "/tmp", "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": "/bin/bash", "LANG": "en_US.UTF-8", "TERM": "dumb",
                 "PATH": (t.path + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":"),
                 "GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0", "GIT_CEILING_DIRECTORIES": (folder as NSString).deletingLastPathComponent,
                 "CLANG_MODULE_CACHE_PATH": home + "/modules", "SWIFT_MODULECACHE_PATH": home + "/modules", "xcrun_nocache": "1",
                 "PIP_DISABLE_PIP_VERSION_CHECK": "1", "PIP_DEFAULT_TIMEOUT": "310", "npm_config_audit": "false", "npm_config_fund": "false", "NODE_USE_ENV_PROXY": "1",
                 "HOMEBREW_NO_AUTO_UPDATE": "1"]
        if let d = t.developer { e["DEVELOPER_DIR"] = d }
        if let s = t.sdk { e["SDKROOT"] = s }
        if let roots { for k in ["CURL_CA_BUNDLE", "SSL_CERT_FILE", "GIT_SSL_CAINFO", "REQUESTS_CA_BUNDLE", "PIP_CERT", "NODE_EXTRA_CA_CERTS"] { e[k] = roots } }
        if let listens {
            e["PORT"] = "\(listens)"; e["HOST"] = "127.0.0.1"
            // macOS would tell a watcher about files anywhere on the Mac, so the fence refuses it.
            // These tools can look at the files by themselves, every now and then.
            e["CHOKIDAR_USEPOLLING"] = "1"; e["CHOKIDAR_INTERVAL"] = "500"; e["WATCHPACK_POLLING"] = "500"
            e["TSC_WATCHFILE"] = "DynamicPriorityPolling"; e["TSC_WATCHDIRECTORY"] = "RecursiveDirectoryUsingDynamicPriorityPolling"
        }
        if let proxy {
            for k in ["http_proxy", "https_proxy", "HTTP_PROXY", "HTTPS_PROXY"] { e[k] = proxy }
            for k in ["no_proxy", "NO_PROXY"] { e[k] = "localhost,127.0.0.1" }
        }
        return e
    }

    /// The command travels on stdin, as in a workshop, and finds no input itself.
    func start(_ command: String, proxy: String? = nil, limit: Int) -> Subprocess {
        Subprocess("/usr/bin/sandbox-exec", arguments(["/bin/bash", "--noprofile", "--norc", "-c", #"c=$(cat); exec /bin/bash --noprofile --norc -c "$c" </dev/null 2>&1"#]),
                   input: Data(command.utf8), limit: limit, environment: environment(proxy: proxy), onlyThatEnvironment: true, folder: folder)
    }

    /// A script of the app, with data as its input.
    func feed(_ script: String, _ values: [String], _ data: Data) -> Subprocess {
        Subprocess("/usr/bin/sandbox-exec", arguments(["/bin/bash", "--noprofile", "--norc", "-c", script, "dwarfshell"] + values),
                   input: data, limit: 4096, environment: environment(proxy: nil), onlyThatEnvironment: true, folder: folder)
    }

    /// Stays on until its input closes.
    func startSession(_ command: String, proxy: String? = nil, onOutput: @escaping @Sendable (Data) -> Void) -> Subprocess {
        Subprocess("/usr/bin/sandbox-exec", arguments(["/bin/bash", "--noprofile", "--norc", "-c", SessionShell.script("/bin/bash --noprofile --norc")]),
                   input: SessionShell.input(command), limit: 300, environment: environment(proxy: proxy), onlyThatEnvironment: true, folder: folder, keepsInputOpen: true, onData: onOutput)
    }

    // MARK: Ending

    /// Holds still everything that carries the mark while `work` runs, so that
    /// nobody writes meanwhile, then lets it go on.
    static func paused<T>(_ mark: String, _ work: () async throws -> T) async rethrows -> T {
        var held: Set<pid_t> = []
        // Again, until none has started another meanwhile.
        for _ in 0..<20 {
            let new = Set(processes(mark)).subtracting(held)
            if new.isEmpty { break }
            for p in new { kill(p, SIGSTOP) }
            held.formUnion(new)
        }
        defer { let still = Set(processes(mark)); for p in held where still.contains(p) { kill(p, SIGCONT) } }
        return try await work()
    }

    static func processes(_ mark: String) -> [pid_t] {
        var found = [pid_t](repeating: 0, count: 4096)
        let n = fence_find(mark, &found, Int32(found.count))
        return Array(found.prefix(Int(n)))
    }

    /// Ends everything that carries the mark, also what has detached itself from
    /// its command. False when something is still there. Never on the main thread.
    @discardableResult
    static func end(_ mark: String) -> Bool {
        for round in 0..<100 {
            let left = processes(mark)
            if left.isEmpty { return true }
            // Still first, so that none can start another meanwhile.
            for p in left { kill(p, SIGSTOP) }
            for p in processes(mark) { kill(p, SIGKILL) }
            usleep(round < 20 ? 5_000 : 30_000)
        }
        return processes(mark).isEmpty
    }

    // MARK: Trying it

    /// Puts a command in a fence and checks that it cannot get out, before any
    /// real one runs. macOS could change, and the fence with it.
    static func test(in place: URL) -> Bool {
        let fm = FileManager.default, root = place.appending(path: "test-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let inside = root.appending(path: "in side"), home = root.appending(path: "home"), outside = root.appending(path: "outside")
        do {
            for d in [inside, home.appending(path: "tmp"), outside] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
            try Data("OUTSIDE".utf8).write(to: outside.appending(path: "secret"))
        } catch { return false }
        guard let i = RealPath.of(inside), let h = RealPath.of(home), let o = RealPath.of(outside), let ear = Ear() else { return false }
        let mark = "dwarfshell.fence.test." + UUID().uuidString
        let f = Fence(folder: i, home: h, port: nil, projectMark: mark, runMark: mark + ".run")
        let p = f.start("""
            cat '\(o)/secret'; echo x > '\(o)/written' && echo WROTE; ln '\(o)/secret' link && echo LINKED
            nc -z -G 1 -w 1 127.0.0.1 \(ear.port) && echo CONNECTED; ls '\(NSHomeDirectory())' && echo LISTED
            /usr/sbin/sysctl kern.procargs2.1 kern.proc.all >/dev/null 2>&1 && echo LISTED
            echo ok > file && cat file && echo INSIDE; exec /bin/sleep 20
            """, limit: 10_000)
        var said = ""
        for _ in 0..<400 where !p.ended {
            said = p.outputSoFar
            if said.contains("INSIDE") { break }
            usleep(20_000)
        }
        let found = !processes(mark).isEmpty && !processes(mark + ".run").isEmpty && processes(mark + ".other").isEmpty
        let ended = end(mark)
        for _ in 0..<100 where !p.ended { usleep(20_000) }
        return said.contains("INSIDE") && !["OUTSIDE", "WROTE", "LINKED", "CONNECTED", "LISTED"].contains { said.contains($0) }
            && !fm.fileExists(atPath: o + "/written") && found && ended && p.ended
    }

    /// Something on this Mac that a fenced command must not reach.
    private final class Ear {
        let fd: Int32, port: UInt16
        init?() {
            guard let (fd, port) = Loopback.listen() else { return nil }
            self.fd = fd; self.port = port
        }
        deinit { close(fd) }
    }
}

enum Loopback {
    /// A socket that only this Mac can reach, on a free port.
    static func listen() -> (fd: Int32, port: UInt16)? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var a = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
        let ok = withUnsafeMutablePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) == 0 && Darwin.listen(fd, 128) == 0 && getsockname(fd, $0, &size) == 0 }
        }
        guard ok else { close(fd); return nil }
        return (fd, UInt16(bigEndian: a.sin_port))
    }
}

enum RealPath {
    /// Without links and with the capitals it has on the disk, as the fence sees it.
    static func of(_ u: URL) -> String? {
        let fd = open(u.path(percentEncoded: false), O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var b = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &b) == 0 else { return nil }
        return String(decoding: b.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

/// Apple's developer tools, when the Mac has them. Asked once, outside any fence:
/// inside, their usual way to find each other does not work.
struct Tools: Sendable {
    /// What a command may read of them.
    var root = "/Library/Developer"
    var developer: String?
    var sdk: String?
    var path: [String] = []

    /// The authorities macOS trusts. Inside the fence programs cannot ask macOS about them, and
    /// the file they fall back to, /etc/ssl/cert.pem, has fewer: some good sites would look false.
    static let roots: Data? = {
        let p = Process(), out = Pipe()
        p.executableURL = URL(filePath: "/usr/bin/security")
        p.arguments = ["find-certificate", "-a", "-p", "/System/Library/Keychains/SystemRootCertificates.keychain"]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil, let d = try? out.fileHandleForReading.readToEnd() else { return nil }
        p.waitUntilExit()
        return p.terminationStatus == 0 && d.count > 10_000 ? d : nil
    }()

    static let current: Tools = {
        func ask(_ program: String, _ a: [String]) -> String? {
            let p = Process(), out = Pipe()
            p.executableURL = URL(filePath: program); p.arguments = a
            p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return nil }
            let d = (try? out.fileHandleForReading.readToEnd()) ?? Data()
            p.waitUntilExit()
            let s = String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return p.terminationStatus == 0 && s.hasPrefix("/") ? s : nil
        }
        // Without tools this only fails. xcrun would open a window instead.
        guard let d = ask("/usr/bin/xcode-select", ["-p"]), FileManager.default.fileExists(atPath: d + "/usr/bin") else { return Tools() }
        var t = Tools()
        t.developer = d
        if d.hasSuffix(".app/Contents/Developer") {
            t.root = String(d.dropLast("/Contents/Developer".count))
            t.path = [d + "/Toolchains/XcodeDefault.xctoolchain/usr/bin", d + "/usr/bin"]
        } else {
            t.root = d
            t.path = [d + "/usr/bin"]
        }
        t.sdk = ask("/usr/bin/xcrun", ["--show-sdk-path"])
        return t
    }()
}
