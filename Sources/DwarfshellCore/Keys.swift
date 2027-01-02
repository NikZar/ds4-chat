import Foundation
import Security

/// A key the agent can use on one site without ever seeing it. The value is
/// only in the Mac's Keychain, and in the guardian's memory during a command.
public struct ProjectKey: Codable, Identifiable, Sendable, Equatable {
    /// The environment variable that commands find.
    public var name: String
    public var host: String
    /// The one header of a request where the key is put. Anywhere else the placeholder stays what it is.
    public var header: String
    public var id: String { name }
    public init(name: String, host: String, header: String = ProjectKey.usualHeader) { self.name = name; self.host = host; self.header = header }

    public static let usualHeader = "Authorization"
    private enum Field: String, CodingKey { case name, host, header }
    /// Keys saved before the header could be chosen went in this one.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        name = try c.decode(String.self, forKey: .name); host = try c.decode(String.self, forKey: .host)
        header = try c.decodeIfPresent(String.self, forKey: .header) ?? Self.usualHeader
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Field.self)
        try c.encode(name, forKey: .name); try c.encode(host, forKey: .host)
        if header != Self.usualHeader { try c.encode(header, forKey: .header) }
    }

    /// Headers that say how a request travels, or that a browser fills by itself, carry no key.
    private static let notForKeys: Set<String> = ["host", "content-length", "transfer-encoding", "connection", "upgrade", "te", "trailer", "expect", "cookie",
                                                  "user-agent", "referer", "origin", "accept", "accept-encoding", "content-type", "range", "if-range"]
    public static func isValidHeader(_ s: String) -> Bool {
        s.wholeMatch(of: #/[A-Za-z][A-Za-z0-9-]{0,63}/#) != nil && !notForKeys.contains(s.lowercased()) && !s.lowercased().hasPrefix("proxy-") && !s.lowercased().hasPrefix("sec-")
    }

    private static let taken: Set<String> = ["PATH", "HOME", "USER", "SHELL", "LANG", "PWD", "OLDPWD", "TERM", "IFS", "ENV", "LOGNAME", "HOSTNAME",
                                             "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY", "ALL_PROXY", "SSL_CERT_FILE", "REQUESTS_CA_BUNDLE"]

    public static func isValidName(_ s: String) -> Bool {
        s.wholeMatch(of: #/[A-Z][A-Z0-9_]{1,63}/#) != nil && !taken.contains(s)
            && !["LD_", "BASH", "LC_", "NODE_", "PYTHON", "DS4_"].contains { s.hasPrefix($0) }
    }

    /// It travels in a header, so only visible ASCII. Short values would hide
    /// ordinary text when they are masked in the answers.
    public static func isValidValue(_ s: String) -> Bool {
        (8...4096).contains(s.utf8.count) && s.utf8.allSatisfy { (33...126).contains($0) }
    }
}

/// A key with its value, for one command. Never saved, printed or shown.
public struct KeyGrant: Sendable, CustomStringConvertible {
    public let key: ProjectKey
    let value: String
    public init(key: ProjectKey, value: String) { self.key = key; self.value = value }
    public var description: String { "\(key.name) for \(key.host)" }
}

public struct KeyStore: Sendable {
    let service: String
    public init(service: String = "Dwarfshell") { self.service = service }

    private func query(_ project: String, _ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "\(project)/\(name)"]
    }

    public func set(_ value: String, project: String, name: String) throws {
        try remove(project: project, name: name)
        var q = query(project, name)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrLabel as String] = "Dwarfshell: \(name) (\(project))"
        let s = SecItemAdd(q as CFDictionary, nil)
        guard s == errSecSuccess else { throw problem(s) }
    }

    /// macOS may ask the user first, so never call it on the main thread.
    public func value(project: String, name: String) throws -> String {
        var q = query(project, name), out: CFTypeRef?
        q[kSecReturnData as String] = true
        let s = SecItemCopyMatching(q as CFDictionary, &out)
        guard s == errSecSuccess, let d = out as? Data, let v = String(data: d, encoding: .utf8) else { throw problem(s) }
        return v
    }

    public func remove(project: String, name: String) throws {
        let s = SecItemDelete(query(project, name) as CFDictionary)
        guard s == errSecSuccess || s == errSecItemNotFound else { throw problem(s) }
    }

    private func problem(_ s: OSStatus) -> Problem {
        Problem("The keychain did not give the key: \(SecCopyErrorMessageString(s, nil) as String? ?? String(localized: "error \(s)"))")
    }
}
