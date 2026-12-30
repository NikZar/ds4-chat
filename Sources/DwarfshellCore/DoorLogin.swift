import DS4Link
import CryptoKit
import Foundation

/// What opens a door. Only in the Keychain and in the memory of the app.
public struct DoorSecret: Codable, Sendable, CustomStringConvertible {
    var token: String
    var refresh: String?
    var expires: Date?
    var client: String?, clientSecret: String?, usesBasic: Bool?
    var issuer: String?
    var tokenURL: URL?
    var resource: String?
    var scope: String?

    public init(token: String) { self.token = token }
    public var description: String { "a secret" }
    var isStale: Bool { expires.map { $0.timeIntervalSinceNow < 30 } ?? false }
}

/// Signing in to a service in the user's own browser: OAuth 2.1, with a proof that
/// only this app can finish what it has started.
struct DoorLogin: Sendable {
    /// Where the browser goes, and what must be true of its way back.
    struct Attempt: Sendable {
        let page: URL
        let state: String
        fileprivate let verifier: String, back: String
        fileprivate let service: Service, client: Client, scope: String?, resource: String
    }
    fileprivate struct Service: Sendable { var issuer: String, authorize: URL, token: URL, register: URL?, saysWho: Bool, scopes: [String] }
    fileprivate struct Client: Sendable { var id: String, secret: String?, usesBasic: Bool }

    let door: Door
    let wire: DoorWire
    /// Whether a name leads only to the Internet. It may take a while.
    var isPublic: @Sendable (String) -> Bool = { !Address.publicOnes($0).isEmpty }

    /// Finds who gives the permission, introduces the app and prepares the page to open.
    func begin(challenge: String?, back: String) async throws -> Attempt {
        let what = try await resource(challenge)
        let service = try await self.service(what.issuer)
        let client = try await register(service, back: back)
        var scopes = Self.words(door.scope) + Self.words(Self.parameter("scope", in: challenge))
        if scopes.isEmpty { scopes = what.scopes }
        // Without it the user would have to sign in again and again.
        if !scopes.isEmpty, service.scopes.contains("offline_access") { scopes.append("offline_access") }
        var seen: Set<String> = []
        let scope = scopes.isEmpty ? nil : scopes.filter { seen.insert($0).inserted }.joined(separator: " ")
        let state = Self.random(), verifier = Self.random()
        let proof = Self.plain64(Data(SHA256.hash(data: Data(verifier.utf8))))
        var fields = [("response_type", "code"), ("client_id", client.id), ("redirect_uri", back), ("code_challenge", proof), ("code_challenge_method", "S256"),
                      ("state", state), ("resource", what.resource)]
        if let scope { fields.append(("scope", scope)) }
        var page = URLComponents(url: service.authorize, resolvingAgainstBaseURL: false)!
        page.percentEncodedQuery = [page.percentEncodedQuery, Self.form(fields)].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: "&")
        guard let u = page.url else { throw Self.odd }
        return Attempt(page: u, state: state, verifier: verifier, back: back, service: service, client: client, scope: scope, resource: what.resource)
    }

    /// `query` is what the browser has brought back.
    func finish(_ a: Attempt, query: String) async throws -> DoorSecret {
        let got = Self.read(query)
        guard got["state"] == a.state else { throw Self.odd }
        // Another service could pass its own answer for the one of this.
        if let who = got["iss"] { guard who == a.service.issuer else { throw Self.odd } } else if a.service.saysWho { throw Self.odd }
        if let e = got["error"] {
            throw e == "access_denied" ? DoorProblem.said(String(localized: "The permission was not given")) : DoorProblem.said(String(VisibleText.of(got["error_description"] ?? e).prefix(300)))
        }
        guard let code = got["code"], !code.isEmpty else { throw Self.odd }
        var s = DoorSecret(token: "")
        s.client = a.client.id; s.clientSecret = a.client.secret; s.usesBasic = a.client.usesBasic
        s.issuer = a.service.issuer; s.tokenURL = a.service.token; s.resource = a.resource; s.scope = a.scope
        try await fill(&s, [("grant_type", "authorization_code"), ("code", code), ("redirect_uri", a.back), ("code_verifier", a.verifier)])
        return s
    }

    /// Nil when the service does not take it any more: the user must sign in again.
    func renew(_ old: DoorSecret) async throws -> DoorSecret? {
        guard let r = old.refresh, old.tokenURL != nil else { return nil }
        var s = old
        do { try await fill(&s, [("grant_type", "refresh_token"), ("refresh_token", r)]) } catch DoorProblem.needsAccess { return nil }
        return s
    }

    private func fill(_ s: inout DoorSecret, _ fields: [(String, String)]) async throws {
        guard let u = s.tokenURL, let client = s.client else { throw Self.odd }
        var r = URLRequest(url: u), fields = fields
        if let x = s.resource { fields.append(("resource", x)) }
        if let secret = s.clientSecret, s.usesBasic == true {
            r.setValue("Basic " + Data("\(Self.escaped(client)):\(Self.escaped(secret))".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        } else {
            fields.append(("client_id", client))
            if let secret = s.clientSecret { fields.append(("client_secret", secret)) }
        }
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.httpBody = Data(Self.form(fields).utf8)
        let reply = try await wire(r, nil), o = reply.object
        guard reply.status == 200, let token = o?["access_token"] as? String, DoorKeeper.isToken(token), (o?["token_type"] as? String ?? "bearer").lowercased() == "bearer" else {
            // Not when the service is only having trouble.
            if [400, 401].contains(reply.status) { throw DoorProblem.needsAccess(nil) }
            throw DoorProblem.said(String(localized: "The service did not complete the sign-in"))
        }
        s.token = token
        s.refresh = o?["refresh_token"] as? String ?? s.refresh
        s.expires = (o?["expires_in"] as? Double).map { Date().addingTimeInterval($0) }
        if let x = o?["scope"] as? String { s.scope = x }
    }

    // MARK: Who gives the permission

    private func resource(_ challenge: String?) async throws -> (issuer: String, resource: String, scopes: [String]) {
        var places: [URL] = []
        if let s = Self.parameter("resource_metadata", in: challenge), let u = URL(string: s) { places.append(u) }
        places += Self.wellKnown("oauth-protected-resource", door.url, last: false)
        for u in places {
            guard let o = try await read(u) else { continue }
            // It must talk about this very service, or its token could be meant for another.
            guard let about = o["resource"] as? String, Self.covers(about, door.url), let issuer = (o["authorization_servers"] as? [String])?.first else { throw Self.odd }
            return (issuer, about, o["scopes_supported"] as? [String] ?? [])
        }
        // The services of the first version are their own.
        var root = URLComponents(url: door.url, resolvingAgainstBaseURL: false)!
        root.path = ""; root.query = nil
        return (root.string ?? "", door.url.absoluteString, [])
    }

    private func service(_ issuer: String) async throws -> Service {
        guard let base = URL(string: issuer) else { throw Self.odd }
        for u in Self.wellKnown("oauth-authorization-server", base, last: false) + Self.wellKnown("openid-configuration", base, last: true) {
            guard let o = try await read(u) else { continue }
            guard let who = o["issuer"] as? String, Self.trimmed(who) == Self.trimmed(issuer), let a = (o["authorization_endpoint"] as? String).flatMap(URL.init), let t = (o["token_endpoint"] as? String).flatMap(URL.init) else { throw Self.odd }
            guard (o["code_challenge_methods_supported"] as? [String])?.contains("S256") == true else { throw DoorProblem.said(String(localized: "The sign-in of this service is not safe enough")) }
            let r = (o["registration_endpoint"] as? String).flatMap(URL.init)
            for x in [a, t, r].compactMap(\.self) { try await check(x) }
            return Service(issuer: who, authorize: a, token: t, register: r, saysWho: o["authorization_response_iss_parameter_supported"] as? Bool == true, scopes: o["scopes_supported"] as? [String] ?? [])
        }
        throw DoorProblem.said(String(localized: "The service does not say how to sign in. If it gives you a token, paste it here"))
    }

    private func register(_ s: Service, back: String) async throws -> Client {
        guard let u = s.register else { throw DoorProblem.said(String(localized: "This service lets in only the apps it knows, and Dwarfshell is not one of them. If it gives you a token, paste it here")) }
        var r = URLRequest(url: u)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["client_name": "Dwarfshell", "redirect_uris": [back], "application_type": "native", "grant_types": ["authorization_code", "refresh_token"],
                                                                 "response_types": ["code"], "token_endpoint_auth_method": "none"] as [String: Any], options: .sortedKeys)
        let reply = try await wire(r, nil)
        guard (200..<300).contains(reply.status), let o = reply.object, let id = o["client_id"] as? String else {
            throw DoorProblem.said(String(localized: "This service lets in only the apps it knows, and Dwarfshell is not one of them. If it gives you a token, paste it here"))
        }
        return Client(id: id, secret: o["client_secret"] as? String, usesBasic: o["token_endpoint_auth_method"] as? String == "client_secret_basic")
    }

    /// These addresses come from the service, and the app is outside every fence: a
    /// service of the Internet must not send it to look inside the user's network.
    private func check(_ u: URL) async throws {
        guard let host = u.host(), u.user() == nil else { throw Self.odd }
        if door.isLocal, Door.isLocal(u), ["http", "https"].contains(u.scheme) { return }
        guard u.scheme == "https", !Door.isLocal(u) else { throw Self.odd }
        let mine = door.url.host() ?? "", isPublic = isPublic
        if host == mine { return }
        guard await Task.detached(operation: { isPublic(host) || (!Door.isLocal(URL(string: "https://\(mine)")!) && !isPublic(mine)) }).value else { throw Self.odd }
    }

    private func read(_ u: URL) async throws -> [String: Any]? {
        try await check(u)
        var r = URLRequest(url: u)
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        let reply = try await wire(r, nil)
        return reply.status == 200 ? reply.object : nil
    }

    // MARK: Words

    private static var odd: DoorProblem { .said(String(localized: "The sign-in of this service does not add up, so the app stopped it")) }

    /// The path of the address goes after the well-known one, or before it.
    static func wellKnown(_ name: String, _ u: URL, last: Bool) -> [URL] {
        guard var c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return [] }
        let path = c.percentEncodedPath.hasSuffix("/") ? String(c.percentEncodedPath.dropLast()) : c.percentEncodedPath, known = "/.well-known/" + name
        c.percentEncodedQuery = nil
        return (path.isEmpty ? [known] : last ? [known + path, path + known] : [known + path, known]).compactMap { c.percentEncodedPath = $0; return c.url }
    }

    /// Same place, and a path that contains the one of the door.
    static func covers(_ about: String, _ u: URL) -> Bool {
        guard let a = URL(string: about), a.scheme?.lowercased() == u.scheme?.lowercased(), a.host()?.lowercased() == u.host()?.lowercased(), a.port == u.port else { return false }
        let p = trimmed(a.path()), q = trimmed(u.path())
        return p == q || q.hasPrefix(p + "/")
    }

    private static func trimmed(_ s: String) -> String { s.hasSuffix("/") ? String(s.dropLast()) : s }
    private static func words(_ s: String?) -> [String] { (s ?? "").split(separator: " ").map(String.init) }

    /// From a header such as: Bearer scope="a b", resource_metadata="https://…"
    static func parameter(_ name: String, in header: String?) -> String? {
        guard let header, let r = try? Regex("(?i)(?:^|[\\s,])" + name + #"\s*=\s*(?:"([^"]*)"|([^\s,"]+))"#), let m = header.firstMatch(of: r) else { return nil }
        return (m.output[1].substring ?? m.output[2].substring).map(String.init)
    }

    private static func random() -> String { plain64(Data((0..<32).map { _ in UInt8.random(in: 0...255) })) }
    private static func plain64(_ d: Data) -> String { d.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "") }
    private static func escaped(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"))! }
    private static func form(_ f: [(String, String)]) -> String { f.map { "\(escaped($0))=\(escaped($1))" }.joined(separator: "&") }
    /// Something said twice is not to be trusted.
    static func read(_ query: String) -> [String: String] {
        let all = query.split(separator: "&").map { p -> (String, String) in
            let h = p.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map { String($0).replacing("+", with: " ").removingPercentEncoding ?? "" }
            return (h[0], h.count > 1 ? h[1] : "")
        }
        return Dictionary(all) { _, _ in "" }
    }
}

/// Waits, only on this Mac, for the browser to come back from the sign-in.
final class ReturnPort: Sendable {
    let port: UInt16
    private let fd: Int32

    init?() {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var a = sockaddr_in(), n = socklen_t(MemoryLayout<sockaddr_in>.size)
        a.sin_len = UInt8(n); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
        let ok = withUnsafeMutablePointer(to: &a) { p in p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, n) == 0 && listen(fd, 8) == 0 && getsockname(fd, $0, &n) == 0 } }
        guard ok else { close(fd); return nil }
        self.fd = fd
        port = UInt16(bigEndian: a.sin_port)
    }
    deinit { close(fd) }

    var address: String { "http://127.0.0.1:\(port)/callback" }

    /// The query of the one visit whose `state` is right. Others are turned away and the wait goes on.
    func wait(state: String, page: String, seconds: Double = 300) async throws -> String {
        let over = OverFlag()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<String, Error>) in
                Thread.detachNewThread { [self] in
                    let end = Date().addingTimeInterval(seconds)
                    while !over.isSet, Date() < end { if let q = visit(state, page) { c.resume(returning: q); return } }
                    c.resume(throwing: over.isSet ? CancellationError() : DoorProblem.said(String(localized: "Nobody signed in within five minutes")))
                }
            }
        } onCancel: { over.set() }
    }

    private func visit(_ state: String, _ page: String) -> String? {
        var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        guard poll(&p, 1, 200) > 0 else { return nil }
        let c = accept(fd, nil, nil)
        guard c >= 0 else { return nil }
        defer { close(c) }
        var on: Int32 = 1, t = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
        var head: [UInt8] = [], b = [UInt8](repeating: 0, count: 4096)
        while head.count < 32_768, !head.contains(10) {
            let n = recv(c, &b, b.count, 0)
            guard n > 0 else { break }
            head += b.prefix(n)
        }
        let line = String(decoding: head.prefix { $0 != 13 && $0 != 10 }, as: UTF8.self).split(separator: " ")
        let query = line.count == 3 && line[0] == "GET" && line[1].hasPrefix("/callback?") ? String(line[1].dropFirst(10)) : nil
        let ok = query.map { DoorLogin.read($0)["state"] == state } ?? false
        let text = Array(ok ? page.utf8 : "Not found".utf8)
        let answer = Array("HTTP/1.1 \(ok ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(text.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n".utf8) + text
        _ = send(c, answer, answer.count, 0)
        return ok ? query : nil
    }
}

private final class OverFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    var isSet: Bool { lock.withLock { on } }
    func set() { lock.withLock { on = true } }
}
