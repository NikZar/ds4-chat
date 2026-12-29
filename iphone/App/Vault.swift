import CryptoKit
import DS4Link
import Foundation
import LocalAuthentication
import Security

/// Small secrets, only on this iPhone and only while it is unlocked.
enum Vault {
    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Dwarfshell", kSecAttrAccount as String: name]
    }

    static func read(_ name: String) -> Data? {
        var q = query(name), out: CFTypeRef?
        q[kSecReturnData as String] = true
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    static func write(_ d: Data, _ name: String) throws {
        remove(name)
        var q = query(name)
        q[kSecValueData as String] = d
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let s = SecItemAdd(q as CFDictionary, nil)
        guard s == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(s)) }
    }

    static func remove(_ name: String) { SecItemDelete(query(name) as CFDictionary) }
}

/// The Secure Enclave keeps the private halves: what is saved is of no use on
/// another device. The approval key works only after Face ID or the passcode.
struct EnclaveKeys: PhoneKeys {
    struct Saved: Codable { var session: Data, approval: Data, sessionKey: Data, approvalKey: Data }
    private let saved: Saved
    var sessionKey: Data { saved.sessionKey }
    var approvalKey: Data { saved.approvalKey }

    static func load() -> EnclaveKeys? {
        Vault.read("keys").flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }.map(EnclaveKeys.init(saved:))
    }

    #if targetEnvironment(simulator)
    // No Secure Enclave and no Face ID here: only to try the app.
    static func make() throws -> EnclaveKeys {
        let s = P256.Signing.PrivateKey(), a = P256.Signing.PrivateKey()
        return EnclaveKeys(saved: Saved(session: s.rawRepresentation, approval: a.rawRepresentation,
                                        sessionKey: s.publicKey.x963Representation, approvalKey: a.publicKey.x963Representation))
    }
    func signSession(_ d: Data) async throws -> Data { try P256.Signing.PrivateKey(rawRepresentation: saved.session).signature(for: d).derRepresentation }
    func signApproval(_ d: Data) async throws -> Data { try P256.Signing.PrivateKey(rawRepresentation: saved.approval).signature(for: d).derRepresentation }
    #else
    static func make() throws -> EnclaveKeys {
        func key(_ flags: SecAccessControlCreateFlags) throws -> SecureEnclave.P256.Signing.PrivateKey {
            var e: Unmanaged<CFError>?
            guard let a = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, flags, &e) else { throw e!.takeRetainedValue() }
            return try SecureEnclave.P256.Signing.PrivateKey(accessControl: a)
        }
        // Without a passcode nobody would be asked anything.
        guard LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { throw LAError(.passcodeNotSet) }
        let s = try key(.privateKeyUsage), a = try key([.privateKeyUsage, .userPresence])
        return EnclaveKeys(saved: Saved(session: s.dataRepresentation, approval: a.dataRepresentation,
                                        sessionKey: s.publicKey.x963Representation, approvalKey: a.publicKey.x963Representation))
    }

    func signSession(_ d: Data) async throws -> Data {
        try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: saved.session).signature(for: d).derRepresentation
    }

    func signApproval(_ d: Data) async throws -> Data {
        let reason = String(localized: "Allow this on your Mac")
        // It waits for the user, so not on the main thread. A new context every time: one yes, one command.
        return try await Task.detached {
            let c = LAContext()
            c.localizedReason = reason
            return try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: saved.approval, authenticationContext: c).signature(for: d).derRepresentation
        }.value
    }
    #endif

    func keep() throws { try Vault.write(JSONEncoder().encode(saved), "keys") }
}
