import Foundation
import Network
import Security

/// A secret known only to the Mac and one phone.
public struct ChannelKey: Sendable, Equatable {
    public var identity: String
    public var key: Data
    public init(identity: String, key: Data) { self.identity = identity; self.key = key }
    public init(_ m: Membership) { self.init(identity: m.device.uuidString, key: m.key) }
}

public struct LinkError: Error, Equatable { public let why: String }

/// One encrypted connection that carries whole messages. The encryption is the
/// system's TLS. Both sides must know the same secret, which is what identifies
/// the Mac to the phone, and each connection has keys of its own (ECDHE).
public final class Channel: Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "dwarfshell.link")
    private let limit: Int

    public static func parameters(_ keys: [ChannelKey]) -> NWParameters {
        let tls = NWProtocolTLS.Options(), o = tls.securityProtocolOptions
        // Keys agreed beforehand are only in TLS 1.2 here.
        sec_protocol_options_set_min_tls_protocol_version(o, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(o, .TLSv12)
        sec_protocol_options_append_tls_ciphersuite(o, tls_ciphersuite_t(rawValue: UInt16(TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256))!)
        sec_protocol_options_set_tls_resumption_enabled(o, false)
        for k in keys { sec_protocol_options_add_pre_shared_key(o, dispatch(k.key), dispatch(Data(k.identity.utf8))) }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10; tcp.keepaliveInterval = 5; tcp.keepaliveCount = 3
        tcp.connectionDropTime = 20
        let p = NWParameters(tls: tls, tcp: tcp)
        p.allowLocalEndpointReuse = true
        return p
    }

    private static func dispatch(_ d: Data) -> dispatch_data_t { d.withUnsafeBytes { DispatchData(bytes: $0) } as dispatch_data_t }

    /// From the Mac's listener.
    public convenience init(accepted c: NWConnection) { self.init(c, limit: Link.largestRequest) }
    /// From a phone.
    public convenience init(to e: NWEndpoint, key: ChannelKey) { self.init(NWConnection(to: e, using: Self.parameters([key])), limit: Link.largestMessage) }

    private init(_ c: NWConnection, limit: Int) { connection = c; self.limit = limit }

    /// Returns when the other side has proved that it knows the secret.
    public func open(within seconds: Double) async throws {
        let once = Once()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
                connection.stateUpdateHandler = { [connection] s in
                    switch s {
                    case .ready: once.run { k.resume() }
                    // Waiting means refused or unreachable: whoever called decides whether to try again.
                    case .waiting(let e), .failed(let e): once.run { k.resume(throwing: e) }; connection.cancel()
                    case .cancelled: once.run { k.resume(throwing: CancellationError()) }
                    default: break
                    }
                }
                connection.start(queue: queue)
                if Task.isCancelled { connection.cancel() }
                queue.asyncAfter(deadline: .now() + seconds) { [connection] in once.run { k.resume(throwing: LinkError(why: "timeout")); connection.cancel() } }
            }
        } onCancel: { connection.cancel() }
    }

    public func close() { connection.cancel() }

    /// Returns when the system has taken it, so a slow phone slows down only itself.
    public func send(_ m: some Encodable & Sendable) async throws {
        let body = try JSONEncoder().encode(m)
        var d = withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) }
        d.append(body)
        try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
            connection.send(content: d, completion: .contentProcessed { e in if let e { k.resume(throwing: e) } else { k.resume() } })
        }
    }

    /// `most` is lower for whoever has not said who they are.
    public func receive<T: Decodable>(_: T.Type, most: Int? = nil) async throws -> T {
        let head = try await read(4)
        let n = head.reduce(0) { $0 << 8 | Int($1) }
        guard n > 0, n <= min(limit, most ?? limit) else { close(); throw LinkError(why: "size") }
        return try JSONDecoder().decode(T.self, from: try await read(n))
    }

    private func read(_ n: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { k in
            connection.receive(minimumIncompleteLength: n, maximumLength: n) { d, _, _, e in
                if let d, d.count == n { k.resume(returning: d) } else { k.resume(throwing: e ?? .posix(.ECONNRESET)) }
            }
        }
    }
}

final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func run(_ f: () -> Void) {
        guard lock.withLock({ if done { return false }; done = true; return true }) else { return }
        f()
    }
}
