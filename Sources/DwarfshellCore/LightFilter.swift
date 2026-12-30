import DS4Link
import Foundation

/// The only way out for the commands of light projects: a proxy inside the app.
/// Each command has a word of its own, which is worth nothing once it has ended.
final class LightFilter: @unchecked Sendable {
    let port: UInt16
    private let fd: Int32
    private let sites: LightSites
    private let lock = NSLock()
    private var sessions: [String: Session] = [:]
    private var open = 0
    static let questions = 5, patience = 300.0, connections = 200
    /// Finds the addresses of a name. Replaced in the tests, which cannot use public sites.
    private let resolve: @Sendable (String) -> [Address]
    private let ports: (tls: Int, plain: Int)

    init?(_ sites: LightSites, ports: (tls: Int, plain: Int) = (443, 80), resolve: @escaping @Sendable (String) -> [Address] = Address.publicOnes) {
        guard let (fd, port) = Loopback.listen() else { return nil }
        self.fd = fd; self.port = port; self.sites = sites; self.resolve = resolve; self.ports = ports
        Thread.detachNewThread { [weak self] in
            while true {
                let c = accept(fd, nil, nil)
                if c < 0 { if errno == EINTR || errno == ECONNABORTED { continue }; if errno == EMFILE || errno == ENFILE { usleep(50_000); continue }; return }
                guard let self else { close(c); return }
                guard self.lock.withLock({ if self.open >= Self.connections { return false }; self.open += 1; return true }) else { close(c); continue }
                Thread.detachNewThread {
                    let l = Line(c)
                    self.serve(l)
                    l.end()
                    self.lock.withLock { self.open -= 1 }
                }
            }
        }
    }

    deinit { shutdown(fd, SHUT_RDWR); close(fd) }

    // MARK: Commands

    /// One running command, and what its user has answered so far.
    final class Session: @unchecked Sendable {
        let project: String, run: String, word = (0..<24).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        private let question: SiteQuestion?
        private let lock = NSLock()
        private var asked = 0, isClosed = false
        private var answers: [String: SiteRequest.Answer] = [:]
        private var waiting: [String: (task: Task<Void, Never>, done: [DispatchSemaphore])] = [:]
        private var lines: [ObjectIdentifier: Line] = [:]
        private var refused: [(host: String, why: String)] = []

        init(_ project: String, _ run: String, _ question: SiteQuestion?) { self.project = project; self.run = run; self.question = question }

        /// The clock of the command stands still while the user decides.
        var isAsking: Bool { lock.withLock { !waiting.isEmpty } }
        /// Each site that was refused, once, with the last reason.
        var blocked: [(host: String, why: String)] { lock.withLock { refused } }

        func proxy(_ port: UInt16) -> String { "http://\(project):\(word)@127.0.0.1:\(port)" }

        fileprivate func add(_ l: Line) -> Bool { lock.withLock { if isClosed { return false }; lines[ObjectIdentifier(l)] = l; return true } }
        fileprivate func drop(_ l: Line) { lock.withLock { _ = lines.removeValue(forKey: ObjectIdentifier(l)) } }
        fileprivate func refuse(_ host: String, _ why: String) {
            lock.withLock { refused.removeAll { $0.host == host }; if refused.count < 20 { refused.append((host, why)) } }
        }

        /// Nil when the site is allowed, otherwise why not. Waits for the user.
        fileprivate func permission(_ host: String, _ method: String, _ path: String, _ sites: LightSites) -> String? {
            func settled() -> String?? {
                if sites.isBlocked(host) { return "blocked by the user" }
                if sites.isAllowed(host, project) { return .some(nil) }
                switch lock.withLock({ answers[host] }) {
                case .once, .page, .always: return .some(nil)
                case .no, .block: return "denied"
                case nil: return nil
                }
            }
            if let s = settled() { return s }
            guard let question else { return "no answer" }
            let done = DispatchSemaphore(value: 0)
            let why: String? = lock.withLock {
                if isClosed { return "no answer" }
                if waiting[host] != nil { waiting[host]!.done.append(done); return nil }
                guard asked < LightFilter.questions else { return "too many questions" }
                asked += 1
                let r = SiteRequest(project: project, host: host, level: .send, method: method, path: path)
                let t = Task {
                    let a = await question(r)
                    if !Task.isCancelled, let a {
                        if a == .always { try? sites.set(host, true, self.project) }
                        if a == .block { try? sites.block(host, true) }
                    }
                    self.settle(host, a)
                }
                waiting[host] = (t, [done])
                return nil
            }
            if let why { return why }
            if done.wait(timeout: .now() + LightFilter.patience) == .timedOut { settle(host, nil) }
            return settled() ?? "no answer"
        }

        private func settle(_ host: String, _ a: SiteRequest.Answer?) {
            let w = lock.withLock { if let a { answers[host] = a }; return waiting.removeValue(forKey: host) }
            w?.task.cancel()
            w?.done.forEach { $0.signal() }
        }

        fileprivate func close() {
            let (w, l) = lock.withLock { isClosed = true; defer { waiting = [:]; lines = [:] }; return (Array(waiting.values), Array(lines.values)) }
            for x in w { x.task.cancel(); x.done.forEach { $0.signal() } }
            l.forEach { $0.cut() }
        }
    }

    func begin(_ project: String, run: String, question: SiteQuestion?) -> Session {
        let s = Session(project, run, question)
        lock.withLock { sessions[s.word] = s }
        return s
    }

    /// Its connections close, and what it left behind can open no other.
    func end(_ s: Session) {
        lock.withLock { _ = sessions.removeValue(forKey: s.word) }
        s.close()
    }

    // MARK: Connections

    private func session(_ head: Head) -> Session? {
        guard let a = head["proxy-authorization"], a.lowercased().hasPrefix("basic "), let d = Data(base64Encoded: a.dropFirst(6).trimmingCharacters(in: .whitespaces)),
              let word = String(decoding: d, as: UTF8.self).split(separator: ":", maxSplits: 1).last else { return nil }
        // Looked up whole: a word is 48 random digits.
        return lock.withLock { sessions[String(word)] }
    }

    private func serve(_ client: Line) {
        client.patience(60)
        for _ in 0..<4 {
            guard let head = Head(client) else { return }
            guard let s = session(head) else {
                // Some programs, like browsers, say who they are only when asked, on the same connection.
                guard head.length == 0, head["transfer-encoding"] == nil, head["proxy-authorization"] == nil,
                      client.send("HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"dwarfshell\"\r\nContent-Length: 0\r\n\r\n") else {
                    _ = client.send("HTTP/1.1 407 Proxy Authentication Required\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                    return
                }
                continue
            }
            guard s.add(client) else { return }
            defer { s.drop(client) }
            pass(head, client, s)
            return
        }
    }

    private func pass(_ head: Head, _ client: Line, _ s: Session) {
        let tunnel = head.method == "CONNECT"
        var name = "", port = 0, path = ""
        if tunnel {
            let p = head.target.split(separator: ":", omittingEmptySubsequences: false)
            if p.count == 2 { name = String(p[0]); port = Int(p[1]) ?? 0 }
        } else if let u = URLComponents(string: head.target), u.scheme == "http", u.user == nil {
            name = u.host ?? ""; port = u.port ?? 80
            path = (u.percentEncodedPath.isEmpty ? "/" : u.percentEncodedPath) + (u.percentEncodedQuery.map { "?" + $0 } ?? "")
        }
        var clean = name.lowercased()
        if clean.hasSuffix(".") { clean.removeLast() }
        let host = Self.isPublic(clean) ? clean : nil, shown = host ?? String(VisibleText.of(name).prefix(100))
        func log(_ outcome: String, _ status: Int? = nil) {
            sites.note(WebAccess(t: (Date().timeIntervalSince1970 * 10).rounded() / 10, host: shown, method: head.method, path: String(path.prefix(500)), outcome: outcome, status: status, command: s.run), s.project)
        }
        func refuse(_ why: String) {
            log(why)
            s.refuse(shown, why)
            let text = "Blocked by Dwarfshell (\(why)): \(shown.isEmpty ? "this address" : shown). Only the user can allow a site, in the app. Do not look for a way around it.\n"
            _ = client.send("HTTP/1.1 403 Forbidden\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(text.utf8.count)\r\nConnection: close\r\n\r\n" + text)
        }
        guard let host else { return refuse("address not public") }
        guard port == (tunnel ? ports.tls : ports.plain) else { return refuse("port not allowed") }
        if !tunnel {
            let named = head.all("host").map { $0.lowercased().split(separator: ":").first.map(String.init) ?? "" }
            guard named.allSatisfy({ $0 == clean }), named.count < 2 else { return refuse("site names do not match") }
            guard head["transfer-encoding"] == nil, head["upgrade"] == nil, head.length != nil else { return refuse("request not allowed") }
        }
        if let why = s.permission(host, head.method, path, sites) { return refuse(why) }
        // The addresses that are checked are the ones used: the name is not looked up again.
        let addresses = resolve(host)
        guard !addresses.isEmpty else { return refuse("the site has no public address") }
        var reached: Line?
        for a in addresses.prefix(4) where reached == nil { reached = Line(a, port: port) }
        guard let far = reached else {
            log("allowed", 0)
            _ = client.send("HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
            return
        }
        guard s.add(far) else { far.end(); return }
        defer { s.drop(far); far.end() }
        if tunnel {
            guard client.send("HTTP/1.1 200 Connection established\r\n\r\n") else { return }
            // Behind one address there can be many sites: the name inside must be the one allowed.
            guard let hello = ClientHello(client), hello.name == host else {
                log("site names do not match"); s.refuse(shown, "site names do not match")
                return
            }
            guard far.send(hello.bytes) else { return }
        } else {
            var lines = ["\(head.method) \(path) HTTP/1.1", "Host: \(name)"]
            lines += head.fields.filter { !["host", "connection", "proxy-connection", "proxy-authorization", "keep-alive"].contains($0.0.lowercased()) }.map { "\($0.0): \($0.1)" }
            guard far.send(lines.joined(separator: "\r\n") + "\r\nConnection: close\r\n\r\n") else { return }
        }
        log("allowed")
        // Quiet connections are ordinary once they are open. The command's end closes them.
        client.patience(0); far.patience(0)
        let up = DispatchSemaphore(value: 0), body = tunnel ? nil : head.length
        Thread.detachNewThread { client.copy(to: far, most: body); up.signal() }
        far.copy(to: client, most: nil)
        client.cut(); far.cut()
        up.wait()
    }

    private static func isPublic(_ h: String) -> Bool {
        Site.host(from: h) == h && ![".local", ".localhost", ".internal", ".lan", ".home", ".wp", ".arpa", ".test", ".onion"].contains { h.hasSuffix($0) }
    }
}

/// An address on the Internet, never one of the Mac or of its network.
struct Address: Sendable {
    let family: Int32
    let bytes: [UInt8]

    static let publicOnes: @Sendable (String) -> [Address] = { name in
        var hints = addrinfo(), list: UnsafeMutablePointer<addrinfo>?
        hints.ai_socktype = SOCK_STREAM
        guard getaddrinfo(name, nil, &hints, &list) == 0 else { return [] }
        defer { freeaddrinfo(list) }
        var out: [Address] = [], next = list
        while let a = next?.pointee {
            if let x = Address(a.ai_addr) { out.append(x) }
            next = a.ai_next
        }
        // One that is not public makes the whole name suspect.
        let own = Address.own()
        return out.allSatisfy { $0.isPublic && !$0.isNear(own) } ? out : []
    }

    init(family: Int32, bytes: [UInt8]) { self.family = family; self.bytes = bytes }

    init?(_ s: UnsafePointer<sockaddr>?) {
        guard let s else { return nil }
        switch Int32(s.pointee.sa_family) {
        case AF_INET: self.init(family: AF_INET, bytes: s.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { withUnsafeBytes(of: $0.pointee.sin_addr) { Array($0) } })
        case AF_INET6: self.init(family: AF_INET6, bytes: s.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) } })
        default: return nil
        }
    }

    var isPublic: Bool {
        let b = bytes
        if family == AF_INET {
            switch (b[0], b[1]) {
            case (0, _), (10, _), (127, _), (224..., _), (100, 64...127), (169, 254), (172, 16...31), (192, 168), (198, 18...19): return false
            case (192, 0) where b[2] == 0: return false
            default: return true
            }
        }
        // Only what is given out for the Internet, without the forms that carry an old address inside.
        guard b[0] & 0xE0 == 0x20 else { return false }
        return !(b[0] == 0x20 && b[1] == 0x02) && !(b[0] == 0x20 && b[1] == 0x01 && b[2] == 0 && b[3] == 0)
    }

    /// The Mac itself or, with the new addresses, a device next to it: those are public too.
    func isNear(_ own: [Address]) -> Bool {
        own.contains { $0.family == family && (family == AF_INET ? $0.bytes == bytes : $0.bytes.prefix(8) == bytes.prefix(8)) }
    }

    static func own() -> [Address] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        return sequence(first: list, next: { $0?.pointee.ifa_next }).prefix { $0 != nil }.compactMap { Address($0?.pointee.ifa_addr) }
    }
}

/// One end of a connection, read and written by blocking calls.
private final class Line: @unchecked Sendable {
    private let fd: Int32
    private let lock = NSLock()
    private var isOver = false
    private var pending: [UInt8] = []

    init(_ fd: Int32) {
        self.fd = fd
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &on, 4)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    }

    convenience init?(_ a: Address, port: Int) {
        let fd = socket(a.family, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        self.init(fd)
        var wait: Int32 = 10
        setsockopt(fd, IPPROTO_TCP, TCP_CONNECTIONTIMEOUT, &wait, 4)
        let ok: Bool
        if a.family == AF_INET {
            var s = sockaddr_in()
            s.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); s.sin_family = sa_family_t(AF_INET); s.sin_port = UInt16(port).bigEndian
            withUnsafeMutableBytes(of: &s.sin_addr) { $0.copyBytes(from: a.bytes) }
            ok = withUnsafePointer(to: &s) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 } }
        } else {
            var s = sockaddr_in6()
            s.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size); s.sin6_family = sa_family_t(AF_INET6); s.sin6_port = UInt16(port).bigEndian
            withUnsafeMutableBytes(of: &s.sin6_addr) { $0.copyBytes(from: a.bytes) }
            ok = withUnsafePointer(to: &s) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) == 0 } }
        }
        if !ok { end(); return nil }
    }

    deinit { end() }

    /// Seconds a read may wait. 0: for ever.
    func patience(_ s: Int) { var t = timeval(tv_sec: s, tv_usec: 0); setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size)) }

    /// Wakes whoever is reading or writing. The number is given back only by `end`.
    func cut() { lock.withLock { if !isOver { shutdown(fd, SHUT_RDWR) } } }
    func end() { lock.withLock { if !isOver { isOver = true; close(fd) } } }

    private func receive() -> [UInt8]? {
        if !pending.isEmpty { defer { pending = [] }; return pending }
        var b = [UInt8](repeating: 0, count: 65_536)
        while true {
            let n = recv(fd, &b, b.count, 0)
            if n > 0 { return Array(b[0..<n]) }
            if n < 0, errno == EINTR { continue }
            return nil
        }
    }

    func send(_ s: String) -> Bool { send(Array(s.utf8)) }
    func send(_ b: [UInt8]) -> Bool {
        var at = 0
        while at < b.count {
            let n = b.withUnsafeBytes { Darwin.send(fd, $0.baseAddress! + at, b.count - at, 0) }
            if n > 0 { at += n } else if n < 0, errno == EINTR { continue } else { return false }
        }
        return true
    }

    /// Up to the empty line, which is included. What follows waits for the next read.
    func head() -> [UInt8]? {
        var all: [UInt8] = []
        while all.count <= 64 << 10 {
            guard let more = receive() else { return nil }
            let from = max(0, all.count - 3)
            all += more
            if let end = all[from...].indices.first(where: { $0 + 3 < all.count && all[$0] == 13 && all[$0 + 1] == 10 && all[$0 + 2] == 13 && all[$0 + 3] == 10 }) {
                pending = Array(all[(end + 4)...])
                return Array(all[..<(end + 4)])
            }
        }
        return nil
    }

    func exactly(_ n: Int) -> [UInt8]? {
        var all: [UInt8] = []
        while all.count < n { guard let more = receive() else { return nil }; all += more }
        pending = Array(all[n...])
        return Array(all[..<n])
    }

    /// Until one side ends, or `most` bytes. Tells the other side that no more will come.
    func copy(to other: Line, most: Int?) {
        var left = most ?? Int.max
        while left > 0, let b = receive() {
            guard other.send(b.count > left ? Array(b[..<left]) : b) else { return }
            left -= min(left, b.count)
        }
        // With a length, the site knows by itself where the request ends.
        if most == nil { other.lock.withLock { if !other.isOver { _ = shutdown(other.fd, SHUT_WR) } } }
    }
}

/// The first lines of a request.
private struct Head {
    var method = "", target = "", fields: [(String, String)] = []

    init?(_ l: Line) {
        guard let b = l.head(), let s = String(bytes: b, encoding: .utf8) else { return nil }
        let lines = s.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ", omittingEmptySubsequences: false)
        guard first.count == 3, first[2].hasPrefix("HTTP/1."), first[0].wholeMatch(of: #/[A-Z]{1,20}/#) != nil else { return nil }
        method = String(first[0]); target = String(first[1])
        for l in lines.dropFirst() where !l.isEmpty {
            guard let c = l.firstIndex(of: ":"), l[..<c].wholeMatch(of: #/[A-Za-z0-9!#$%&'*+.^_`|~\-]+/#) != nil, !l.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\n" || $0 == "\0" }) else { return nil }
            fields.append((String(l[..<c]), l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)))
        }
    }

    func all(_ n: String) -> [String] { fields.filter { $0.0.lowercased() == n }.map(\.1) }
    subscript(_ n: String) -> String? { all(n).first }
    /// Bytes that follow. Nil when it is not clear.
    var length: Int? {
        let a = all("content-length")
        return a.isEmpty ? 0 : a.count == 1 && a[0].allSatisfy({ $0.isASCII && $0.isNumber }) ? Int(a[0]) : nil
    }
}

/// The start of an encrypted connection, which says in the clear which site it wants.
private struct ClientHello {
    var bytes: [UInt8] = []
    var name: String?

    init?(_ l: Line) {
        var message: [UInt8] = []
        // It can be cut in more than one record.
        while message.count < 4 || message.count < 4 + Self.number(message[1..<4]) {
            guard let h = l.exactly(5), h[0] == 22, h[1] == 3, bytes.count < 64 << 10 else { return nil }
            let n = Self.number(h[3..<5])
            guard n > 0, n <= 16_384 + 256, let body = l.exactly(n) else { return nil }
            bytes += h + body
            message += body
        }
        guard message[0] == 1 else { return nil }
        name = Self.name(message)
    }

    private static func number(_ b: ArraySlice<UInt8>) -> Int { b.reduce(0) { $0 << 8 | Int($1) } }

    static func name(_ m: [UInt8]) -> String? {
        var at = 4 + 2 + 32
        func take(_ n: Int) -> ArraySlice<UInt8>? { guard n >= 0, at + n <= m.count else { return nil }; defer { at += n }; return m[at..<(at + n)] }
        guard let s = take(1), take(number(s)) != nil, let c = take(2), take(number(c)) != nil, let z = take(1), take(number(z)) != nil, let e = take(2) else { return nil }
        let end = min(m.count, at + number(e))
        var found: String?
        while at + 4 <= end, let kind = take(2), let size = take(2), let body = take(number(size)) {
            // A second, hidden name can travel next to this one. It cannot be told from the
            // filler that browsers send, so it passes: see the limits in docs/architecture/light-projects.md.
            guard number(kind) == 0 else { continue }
            let b = Array(body)
            guard found == nil, b.count > 5, b[2] == 0, number(b[3..<5]) == b.count - 5 else { return nil }
            found = String(decoding: b[5...], as: UTF8.self).lowercased()
        }
        return found
    }
}
