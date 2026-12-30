import DS4Link
import Foundation

public enum DoorProblem: LocalizedError, Sendable, Equatable {
    /// Who the user is, or a wider permission. With what the service said about it.
    case needsAccess(String?), needsMore(String?)
    case moved, tooLong, silent
    /// The words of the service, or what does not work with it.
    case said(String)
    /// The request left, and nobody knows what came of it.
    case unknown

    public var errorDescription: String? {
        switch self {
        case .needsAccess: String(localized: "The service asks you to sign in")
        case .needsMore: String(localized: "The service asks for a wider permission: sign in again")
        case .moved: String(localized: "The service sends elsewhere, and the app does not follow it: write its final address")
        case .tooLong: String(localized: "The answer of the service is too long")
        case .silent: String(localized: "The service does not answer")
        case .said(let s): s
        case .unknown: String(localized: "The service did not answer in time: the action may have been done all the same")
        }
    }
}

public struct DoorReply: Sendable {
    public var status: Int
    /// With small letters.
    public var headers: [String: String]
    public var body: Data
    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) { self.status = status; self.headers = headers; self.body = body }
    var object: [String: Any]? { try? JSONSerialization.jsonObject(with: body) as? [String: Any] }
}

/// Sends one request. When the answer is a stream, its body is only the message with this id.
public typealias DoorWire = @Sendable (URLRequest, _ id: Int?) async throws -> DoorReply

/// The messages in a stream of events, read byte by byte.
struct EventReader {
    private var line: [UInt8] = [], data: [UInt8] = [], hasData = false, afterReturn = false

    /// The data of an event, when this byte ends it.
    mutating func append(_ b: UInt8) -> Data? {
        defer { afterReturn = b == 13 }
        if b == 10, afterReturn { return nil }
        guard b == 10 || b == 13 else { line.append(b); return nil }
        defer { line = [] }
        if line.isEmpty {
            defer { data = []; hasData = false }
            return hasData ? Data(data) : nil
        }
        let start = Array("data:".utf8)
        if line.starts(with: start) {
            if hasData { data.append(10) }
            hasData = true
            data += line.dropFirst(line.count > 5 && line[5] == 32 ? 6 : 5)
        }
        return nil
    }
}

/// The way out of the app: no cookies, nothing kept, and never to another address
/// than the one asked for, because the token would go there too.
final class DoorLine: NSObject, URLSessionTaskDelegate, Sendable {
    /// Enough for a large image, which travels as text.
    static let longest = 16 << 20
    private let far: URLSession, near: URLSession

    override init() {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCache = nil; c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 90; c.timeoutIntervalForResource = 300
        far = URLSession(configuration: c)
        c.connectionProxyDictionary = [:]
        near = URLSession(configuration: c)
    }

    func urlSession(_: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest _: URLRequest) async -> URLRequest? { nil }

    func send(_ r: URLRequest, _ id: Int?) async throws -> DoorReply {
        let (bytes, response) = try await (Door.isLocal(r.url!) ? near : far).bytes(for: r, delegate: self)
        defer { bytes.task.cancel() }
        guard let h = response as? HTTPURLResponse else { throw DoorProblem.silent }
        var out = DoorReply(status: h.statusCode)
        for (k, v) in h.allHeaderFields { if let k = k as? String, let v = v as? String { out.headers[k.lowercased()] = v } }
        var n = 0
        if let id, h.statusCode == 200, out.headers["content-type"]?.lowercased().hasPrefix("text/event-stream") == true {
            var events = EventReader()
            for try await b in bytes {
                n += 1
                guard n <= Self.longest else { throw DoorProblem.tooLong }
                guard let d = events.append(b), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      o["id"] as? Int == id, o["result"] != nil || o["error"] != nil else { continue }
                out.body = d
                return out
            }
            throw DoorProblem.silent
        }
        for try await b in bytes {
            n += 1
            guard n <= Self.longest else { throw DoorProblem.tooLong }
            out.body.append(b)
        }
        return out
    }
}

/// What an action gave back, as the model reads it.
public struct DoorResult: Sendable, Equatable {
    public var text: String
    public var failed: Bool
    /// They go into the project: the model cannot see them.
    var images: [ReceivedImage] = []
}

/// An image from a service. Its kind comes from its first bytes, not from what the service says.
struct ReceivedImage: Sendable, Equatable {
    static let most = 10
    let data: Data, kind: String

    init?(_ encoded: Any?) {
        guard let s = encoded as? String, let d = Data(base64Encoded: s, options: .ignoreUnknownCharacters) else { return nil }
        let b = [UInt8](d.prefix(12))
        func has(_ x: [UInt8], at i: Int = 0) -> Bool { b.count >= i + x.count && Array(b[i..<i + x.count]) == x }
        if has([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10]) { kind = "png" }
        else if has([0xFF, 0xD8, 0xFF]) { kind = "jpg" }
        else if has(Array("GIF8".utf8)) { kind = "gif" }
        else if has(Array("RIFF".utf8)), has(Array("WEBP".utf8), at: 8) { kind = "webp" }
        else { return nil }
        data = d
    }
}

/// Speaks MCP with one service, only about tools. Since version 2026-07-28 each
/// request stands alone; the services of before want to be greeted first.
actor DoorClient {
    static let version = "2026-07-28", olderOnes = ["2025-11-25", "2025-06-18", "2025-03-26"]
    private enum Era { case modern, old(version: String, session: String?) }

    private let url: URL, wire: DoorWire
    private var era: Era?
    private var last = 0

    init(url: URL, wire: @escaping DoorWire) { self.url = url; self.wire = wire }

    private static var me: [String: Any] { ["name": "Dwarfshell", "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"] }

    func actions(token: String?) async throws -> [DoorAction] {
        var all: [DoorAction] = [], cursor: String?, seen: Set<String> = []
        repeat {
            let r = try await ask("tools/list", cursor.map { ["cursor": $0] } ?? [:], token: token)
            guard let list = r["tools"] as? [[String: Any]] else { throw DoorProblem.said(String(localized: "The service does not answer like one with an MCP address")) }
            for a in list.compactMap(DoorAction.init) where !all.contains(where: { $0.name == a.name }) { all.append(a) }
            cursor = r["nextCursor"] as? String
            // An empty one counts too. One that comes back would go on for ever.
        } while cursor.map { seen.insert($0).inserted } == true && all.count < DoorAction.most && seen.count < 40
        return Array(all.prefix(DoorAction.most))
    }

    func call(_ a: DoorAction, _ arguments: String, token: String?) async throws -> DoorResult {
        guard let o = try? JSONSerialization.jsonObject(with: Data(arguments.utf8)) as? [String: Any] else { throw DoorProblem.said("invalid arguments") }
        let r = try await ask("tools/call", ["name": a.name, "arguments": o], token: token, headers: [("Mcp-Name", DoorHeaders.encoded(a.name))] + DoorHeaders.values(a.schema, o))
        guard r["resultType"] as? String ?? "complete" == "complete" else { throw DoorProblem.said(String(localized: "The service asks for more information in a way that the app does not know")) }
        var images: [ReceivedImage] = []
        let text = Self.text(r, &images)
        return DoorResult(text: text, failed: r["isError"] as? Bool == true, images: images)
    }

    static func text(_ r: [String: Any], _ images: inout [ReceivedImage]) -> String {
        func take(_ d: Any?) -> Bool {
            guard images.count < ReceivedImage.most, let i = ReceivedImage(d) else { return false }
            images.append(i)
            return true
        }
        let parts = (r["content"] as? [[String: Any]] ?? []).map { c -> String in
            switch c["type"] as? String {
            case "text": return c["text"] as? String ?? ""
            case "resource_link": return "[link: \(c["name"] as? String ?? "") \(c["uri"] as? String ?? "")]"
            case "resource":
                let x = c["resource"] as? [String: Any]
                if take(x?["blob"]) { return "" }
                return x?["text"] as? String ?? "[file, not shown: \(x?["uri"] as? String ?? "")]"
            case "image" where take(c["data"]): return ""
            case let t: return "[The service also sent something of type “\(t ?? "unknown")”, which the app leaves out. The rest of the answer is whole.]"
            }
        }.filter { !$0.isEmpty }
        if parts.isEmpty, images.isEmpty, let s = r["structuredContent"] { return DoorUse.tidy(s) }
        return parts.joined(separator: "\n")
    }

    // MARK: Requests

    private func ask(_ method: String, _ params: [String: Any], token: String?, headers: [(String, String)] = []) async throws -> [String: Any] {
        if era == nil {
            // Learned with a harmless question, never with an action.
            guard method == "tools/list" else { _ = try await actions(token: token); return try await ask(method, params, token: token, headers: headers) }
            let r = try await send(method, params, as: .modern, token: token, headers: headers)
            if !Self.isOld(r) { let o = try Self.result(r); era = .modern; return o }
            era = try await greet(token)
        }
        let r = try await send(method, params, as: era!, token: token, headers: headers)
        // The service has forgotten the session, so it did nothing with this request.
        if case .old(_, let session?) = era!, r.status == 404 {
            _ = session
            era = try await greet(token)
            return try Self.result(try await send(method, params, as: era!, token: token, headers: headers))
        }
        return try Self.result(r)
    }

    /// Whether the answer to a request of today comes from a service of before.
    private static func isOld(_ r: DoorReply) -> Bool {
        if (300..<400).contains(r.status) || [401, 403, 408, 429].contains(r.status) || r.status >= 500 { return false }
        let e = r.object?["error"] as? [String: Any], code = e?["code"] as? Int
        // It knows this way of speaking, but not this version of it.
        if code == -32022 { return !Set((e?["data"] as? [String: Any])?["supported"] as? [String] ?? []).isDisjoint(with: olderOnes) }
        if [-32020, -32021].contains(code) { return false }
        return e != nil || r.status >= 400
    }

    private func greet(_ token: String?) async throws -> Era {
        let r = try await send("initialize", ["protocolVersion": Self.olderOnes[0], "capabilities": [String: Any](), "clientInfo": Self.me], as: .old(version: "", session: nil), token: token)
        let o = try Self.result(r)
        guard let v = o["protocolVersion"] as? String, Self.olderOnes.contains(v) else { throw DoorProblem.said(String(localized: "The service speaks a version of MCP that the app does not know")) }
        let session = r.headers["mcp-session-id"].flatMap { s in s.utf8.count <= 1000 && s.utf8.allSatisfy { (33...126).contains($0) } ? s : nil }
        let e = Era.old(version: v, session: session)
        _ = try await send("notifications/initialized", nil, as: e, token: token)
        return e
    }

    private func send(_ method: String, _ params: [String: Any]?, as era: Era, token: String?, headers: [(String, String)] = []) async throws -> DoorReply {
        var body: [String: Any] = ["jsonrpc": "2.0", "method": method], id: Int?
        var params = params
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let token { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        switch era {
        case .modern:
            params?["_meta"] = ["io.modelcontextprotocol/protocolVersion": Self.version, "io.modelcontextprotocol/clientInfo": Self.me, "io.modelcontextprotocol/clientCapabilities": [String: Any]()] as [String: Any]
            r.setValue(Self.version, forHTTPHeaderField: "MCP-Protocol-Version")
            r.setValue(method, forHTTPHeaderField: "Mcp-Method")
            for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        case .old(let v, let session):
            if !v.isEmpty { r.setValue(v, forHTTPHeaderField: "MCP-Protocol-Version") }
            if let session { r.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
        }
        if let params { last += 1; id = last; body["id"] = last; body["params"] = params }
        r.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
        do { return try await wire(r, id) } catch let e as DoorProblem where e == .tooLong || method != "tools/call" { throw e } catch {
            try Task.checkCancellation()
            // Refused before anything could leave.
            let never: [URLError.Code] = [.cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet, .secureConnectionFailed, .serverCertificateUntrusted,
                                          .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .appTransportSecurityRequiresSecureConnection]
            if method == "tools/call", !((error as? URLError).map { never.contains($0.code) } ?? false) { throw DoorProblem.unknown }
            throw DoorProblem.said(error.localizedDescription)
        }
    }

    private static func result(_ r: DoorReply) throws -> [String: Any] {
        switch r.status {
        case 300..<400: throw DoorProblem.moved
        case 401: throw DoorProblem.needsAccess(r.headers["www-authenticate"])
        case 403 where r.headers["www-authenticate"]?.contains("insufficient_scope") == true: throw DoorProblem.needsMore(r.headers["www-authenticate"])
        default: break
        }
        if let e = r.object?["error"] as? [String: Any] {
            throw DoorProblem.said(String(VisibleText.of(e["message"] as? String ?? "error \(e["code"] as? Int ?? 0)").prefix(500)))
        }
        guard (200..<300).contains(r.status) else { throw DoorProblem.said(String(localized: "The service answered with error \(r.status)")) }
        guard let o = r.object?["result"] as? [String: Any] else { throw DoorProblem.said(String(localized: "The service does not answer like one with an MCP address")) }
        return o
    }
}
