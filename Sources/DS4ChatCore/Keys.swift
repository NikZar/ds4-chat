import Foundation
import Security

/// A key the agent can use on one site without ever seeing it. The value is
/// only in the Mac's Keychain, and in the guardian's memory during a command.
public struct ProjectKey: Codable, Identifiable, Sendable, Equatable {
    /// The environment variable that commands find.
    public var name: String
    public var host: String
    public var id: String { name }
    public init(name: String, host: String) { self.name = name; self.host = host }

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
    /// The name the app had before 0.16, so that the keys already saved are found.
    public init(service: String = "DS4 Chat") { self.service = service }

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

    private func problem(_ s: OSStatus) -> ChatError {
        ChatError("The keychain did not give the key: \(SecCopyErrorMessageString(s, nil) as String? ?? String(localized: "error \(s)"))")
    }
}
