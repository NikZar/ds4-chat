import Foundation

/// Where the secrets of the doors stay.
public protocol DoorSafe: Sendable {
    func secret(_ project: String, _ door: String) throws -> DoorSecret
    func keep(_ s: DoorSecret, _ project: String, _ door: String) throws
    func remove(_ project: String, _ door: String) throws
}

extension KeyStore: DoorSafe {
    public static let doors = KeyStore(service: "Dwarfshell doors")
    public func secret(_ project: String, _ door: String) throws -> DoorSecret { try JSONDecoder().decode(DoorSecret.self, from: Data(value(project: project, name: door).utf8)) }
    public func keep(_ s: DoorSecret, _ project: String, _ door: String) throws { try set(String(decoding: JSONEncoder().encode(s), as: UTF8.self), project: project, name: door) }
    public func remove(_ project: String, _ door: String) throws { try remove(project: project, name: door) }
}

/// The only one that talks to the services. It adds the token by itself, and
/// nobody else in the app reads it.
public actor DoorKeeper {
    private struct Key: Hashable { let project: String, door: String }
    private let safe: any DoorSafe, wire: DoorWire
    private var clients: [Key: DoorClient] = [:]
    private var secrets: [Key: DoorSecret] = [:]
    /// Two at once would use the same renewal twice, and the service would throw both away.
    private var renewing: [Key: Task<DoorSecret?, Error>] = [:]

    public init(safe: any DoorSafe = KeyStore.doors, wire: DoorWire? = nil) {
        self.safe = safe
        if let wire { self.wire = wire } else { let l = DoorLine(); self.wire = { try await l.send($0, $1) } }
    }

    static func isToken(_ s: String) -> Bool { (1...16_384).contains(s.utf8.count) && s.utf8.allSatisfy { (33...126).contains($0) } }

    // MARK: Using

    public func actions(of door: Door, in project: String) async throws -> [DoorAction] {
        try await with(door, project) { try await $0.actions(token: $1) }
    }

    func call(_ a: DoorAction, _ arguments: String, of door: Door, in project: String) async throws -> DoorResult {
        var token: String?
        var r = try await with(door, project) { c, t in token = t; return try await c.call(a, arguments, token: t) }
        // A service that repeats it would show it to the agent.
        if let token, token.count >= 8 { r.text = r.text.replacing(token, with: "[hidden]") }
        return r
    }

    /// A refused token did nothing: the same request may be sent again with a new one.
    private func with<T: Sendable>(_ door: Door, _ project: String, _ f: (DoorClient, String?) async throws -> T) async throws -> T {
        let k = Key(project: project, door: door.id)
        let c = clients[k] ?? DoorClient(url: door.url, wire: wire)
        clients[k] = c
        guard door.access != .none else { return try await f(c, nil) }
        var s = try await secret(k)
        if s.isStale, let new = try await renew(k, door) { s = new }
        do { return try await f(c, s.token) } catch let e as DoorProblem {
            guard case .needsAccess = e, let new = try await renew(k, door, from: s.token) else { throw e }
            return try await f(c, new.token)
        }
    }

    private func secret(_ k: Key) async throws -> DoorSecret {
        if let s = secrets[k] { return s }
        // macOS may ask the user, and the actor must not wait for that.
        let safe = safe, s = try await Task.detached { try safe.secret(k.project, k.door) }.value
        secrets[k] = s
        return s
    }

    private func renew(_ k: Key, _ door: Door, from old: String? = nil) async throws -> DoorSecret? {
        if let t = renewing[k] { return try await t.value }
        guard let s = secrets[k] else { return nil }
        if let old, s.token != old { return s }
        let t = Task { [wire, safe] () -> DoorSecret? in
            guard let new = try await DoorLogin(door: door, wire: wire).renew(s) else { return nil }
            try await Task.detached { try safe.keep(new, k.project, k.door) }.value
            return new
        }
        renewing[k] = t
        defer { renewing[k] = nil }
        let new = try await t.value
        // The user may have closed the door meanwhile.
        guard let new, secrets[k] != nil else { return nil }
        secrets[k] = new
        return new
    }

    // MARK: Opening and closing

    public func use(token: String, for door: Door, in project: String) async throws {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isToken(t) else { throw ChatError("The token must be one word, without spaces or accented letters") }
        try await keep(DoorSecret(token: t), Key(project: project, door: door.id))
    }

    /// `open` shows a page in the user's browser. `page` is what they read there at the end.
    public func signIn(to door: Door, in project: String, challenge: String?, page: String, open: @escaping @Sendable (URL) async -> Void) async throws {
        guard let port = ReturnPort() else { throw ChatError("There is no free port for the program") }
        let login = DoorLogin(door: door, wire: wire)
        let a = try await login.begin(challenge: challenge, back: port.address)
        await open(a.page)
        let query = try await port.wait(state: a.state, page: page)
        try await keep(try await login.finish(a, query: query), Key(project: project, door: door.id))
    }

    private func keep(_ s: DoorSecret, _ k: Key) async throws {
        try await Task.detached { [safe] in try safe.keep(s, k.project, k.door) }.value
        secrets[k] = s
        clients[k] = nil
    }

    public func forget(_ door: String, in project: String) async throws {
        let k = Key(project: project, door: door)
        secrets[k] = nil; clients[k] = nil
        // Its end would put the new one back.
        _ = await renewing[k]?.result
        try await Task.detached { [safe] in try safe.remove(project, door) }.value
    }
}
