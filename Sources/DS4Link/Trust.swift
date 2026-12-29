import CryptoKit
import Foundation

extension Data {
    public static func random(_ n: Int) -> Data { SymmetricKey(size: .init(bitCount: n * 8)).withUnsafeBytes { Data($0) } }
}

/// What the code on the Mac's screen holds. It works once, and for a short time.
public struct PairingCode: Codable, Sendable, Equatable {
    public static let lifetime = 120.0
    static let prefix = "dwarfshell1:"
    public var mac: UUID
    public var name: String
    public var secret: Data
    public var hosts: [String]
    public var port: UInt16
    public var expires: Date

    public init(mac: UUID, name: String, secret: Data = .random(32), hosts: [String], port: UInt16, expires: Date = Date(timeIntervalSinceNow: lifetime)) {
        self.mac = mac; self.name = name; self.secret = secret; self.hosts = hosts; self.port = port; self.expires = expires
    }

    public var text: String { Self.prefix + ((try? JSONEncoder().encode(self)) ?? Data()).base64EncodedString() }

    public init?(text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix(Self.prefix), let d = Data(base64Encoded: String(t.dropFirst(Self.prefix.count))),
              let c = try? JSONDecoder().decode(Self.self, from: d), c.secret.count == 32 else { return nil }
        self = c
    }

    private func derive(_ use: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), info: Data("dwarfshell \(use) v1".utf8), outputByteCount: 32)
    }
    /// Opens the encrypted connection, only to pair.
    public var channelKey: ChannelKey { ChannelKey(identity: "pair", key: derive("pairing channel").withUnsafeBytes { Data($0) }) }

    func proof(_ challenge: Data, _ e: Enrollment) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Statement("enrollment", [mac.data, challenge, Data(e.name.utf8), e.sessionKey, e.approvalKey]).data, using: derive("pairing proof")))
    }
    public func accepts(_ e: Enrollment, challenge: Data) -> Bool {
        guard expires > Date(), Trust.isKey(e.sessionKey), Trust.isKey(e.approvalKey), e.sessionKey != e.approvalKey else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(e.proof, authenticating: Statement("enrollment", [mac.data, challenge, Data(e.name.utf8), e.sessionKey, e.approvalKey]).data, using: derive("pairing proof"))
    }
}

/// How a phone introduces itself: two public keys whose private halves never leave it.
public struct Enrollment: Codable, Sendable, Equatable {
    public var name: String
    public var sessionKey: Data
    public var approvalKey: Data
    public var proof = Data()
    public init(name: String, sessionKey: Data, approvalKey: Data, code: PairingCode, challenge: Data) {
        self.name = name; self.sessionKey = sessionKey; self.approvalKey = approvalKey
        proof = code.proof(challenge, self)
    }
}

/// Bytes to sign that can mean only one thing: every part carries its length.
struct Statement {
    let data: Data
    init(_ purpose: String, _ parts: [Data]) {
        var d = Data()
        for p in [Data("dwarfshell \(purpose) v1".utf8)] + parts {
            withUnsafeBytes(of: UInt32(p.count).bigEndian) { d.append(contentsOf: $0) }
            d.append(p)
        }
        data = d
    }
}

extension UUID { var data: Data { withUnsafeBytes(of: uuid) { Data($0) } } }

public enum Trust {
    public static func session(mac: UUID, device: UUID, challenge: Data) -> Data {
        Statement("session", [mac.data, device.data, challenge]).data
    }

    /// Covers all that the phone has shown, so a yes cannot be moved to anything else.
    public static func approval(_ q: MacQuestion, mac: UUID, device: UUID) -> Data {
        let subject: [Data] = switch q.subject {
        case .command(let c, let w): [Data("command".utf8), Data(c.utf8), Data((w ?? "").utf8)]
        case .site(let h, let s, let m, let p): [Data("site".utf8), Data(h.utf8), Data((s ? "sends" : "reads").utf8), Data(m.utf8), Data(p.utf8)]
        }
        return Statement("approval", [mac.data, device.data, q.id.data, q.challenge, q.chat.data, Data(q.project.utf8)] + subject).data
    }

    /// Another purpose: a yes to a command can never pass for a change, or the reverse.
    public static func change(_ c: ProjectChange, project: String, challenge: Data, mac: UUID, device: UUID) -> Data {
        Statement("project change", [mac.data, device.data, challenge, Data(project.utf8)] + c.parts).data
    }

    public static func isKey(_ d: Data) -> Bool { (try? P256.Signing.PublicKey(x963Representation: d)) != nil }

    public static func verify(_ signature: Data, _ data: Data, key: Data) -> Bool {
        guard let k = try? P256.Signing.PublicKey(x963Representation: key),
              let s = try? P256.Signing.ECDSASignature(derRepresentation: signature) else { return false }
        return k.isValidSignature(s, for: data)
    }
}

/// The phone's two private keys. On an iPhone they are made in the Secure
/// Enclave, and the second one asks for Face ID every time.
public protocol PhoneKeys: Sendable {
    var sessionKey: Data { get }
    var approvalKey: Data { get }
    func signSession(_ d: Data) async throws -> Data
    func signApproval(_ d: Data) async throws -> Data
}
