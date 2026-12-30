import Foundation
import Network
import Observation

/// What a phone remembers of its Mac.
public struct PairedMac: Codable, Sendable, Equatable {
    public var mac: UUID
    public var name: String
    public var membership: Membership
    public var hosts: [String]
    /// Written by the user, for example the Mac's address in a VPN.
    public var ownHost: String?
    public var port: UInt16

    /// The Mac's name on the local network, then every known address.
    var endpoints: [NWEndpoint] {
        let own = (ownHost.map { [$0] } ?? []) + hosts
        var seen = Set<String>()
        return [.service(name: mac.uuidString, type: Link.service, domain: "local", interface: nil)] + own.filter { seen.insert($0).inserted }.compactMap { Self.endpoint($0, port) }
    }

    /// "name", "192.0.2.1", "name:47474", "[2001:db8::1]:47474".
    static func endpoint(_ s: String, _ port: UInt16) -> NWEndpoint? {
        var host = s.trimmingCharacters(in: .whitespaces), port = port
        if host.hasPrefix("["), let end = host.firstIndex(of: "]") {
            if let p = UInt16(host[host.index(after: end)...].drop { $0 == ":" }) { port = p }
            host = String(host[host.index(after: host.startIndex)..<end])
        } else if host.count(where: { $0 == ":" }) == 1, let i = host.firstIndex(of: ":") {
            guard let p = UInt16(host[host.index(after: i)...]) else { return nil }
            port = p
            host = String(host[..<i])
        }
        guard !host.isEmpty, !host.contains(where: \.isWhitespace), let p = NWEndpoint.Port(rawValue: port) else { return nil }
        return .hostPort(host: NWEndpoint.Host(host), port: p)
    }
    public static func isAddress(_ s: String) -> Bool { endpoint(s, Link.port) != nil }
}

/// The phone's side: finds the Mac, stays connected, keeps what the Mac says.
@MainActor @Observable
public final class MacClient {
    public enum Status: Equatable, Sendable { case off, looking, connected, refused(MacMessage.Refusal) }

    public private(set) var status = Status.off
    public private(set) var state = MacState()
    public private(set) var chat: UUID?
    public private(set) var messages: [ChatMessage] = []
    public private(set) var hasEarlier = false
    public private(set) var live: Live?
    /// Whether what is shown of the chat comes from the Mac's latest word.
    public private(set) var isLoaded = false
    public var paired: PairedMac { didSet { if paired != oldValue { onChange?(paired) } } }
    @ObservationIgnored public var onChange: ((PairedMac) -> Void)?

    @ObservationIgnored private let keys: any PhoneKeys
    @ObservationIgnored private var channel: (any Line)?
    @ObservationIgnored private let demo: DemoMac?
    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var replies: [UUID: CheckedContinuation<UUID?, Never>] = [:]
    @ObservationIgnored private var changes: [UUID: CheckedContinuation<ChangeProblem??, Never>] = [:]
    /// The settings of the project the user is looking at.
    public private(set) var page: ProjectPage?

    public init(_ paired: PairedMac, keys: any PhoneKeys) { self.paired = paired; self.keys = keys; demo = nil }
    /// Without a real Mac: nothing leaves the iPhone.
    public init(demo: DemoMac, keys: any PhoneKeys) { paired = demo.paired; self.keys = keys; self.demo = demo }
    public var isDemo: Bool { demo != nil }

    // MARK: Pairing

    public static func pair(_ code: PairingCode, name: String, keys: any PhoneKeys) async throws -> PairedMac {
        guard code.expires > Date() else { throw LinkError(why: "expired") }
        var p = PairedMac(mac: code.mac, name: code.name, membership: Membership(device: UUID(), key: Data()), hosts: code.hosts, port: code.port)
        // The first time, iOS asks the user about the local network, and until
        // the answer nothing can be reached.
        let end = min(code.expires, Date(timeIntervalSinceNow: patience * 5))
        var reached: Channel?
        while reached == nil {
            do { reached = try await reach(p.endpoints, key: code.channelKey) } catch {
                guard Date() < end else { throw error }
                try await Task.sleep(for: .seconds(1))
            }
        }
        guard let c = reached else { throw LinkError(why: "unreachable") }
        defer { c.close() }
        guard case .challenge(let challenge, let mac, let version) = try await c.receive(MacMessage.self), mac == code.mac else { throw LinkError(why: "mac") }
        guard version == Link.version else { throw LinkError(why: "version") }
        try await c.send(PhoneRequest.pair(Enrollment(name: name, sessionKey: keys.sessionKey, approvalKey: keys.approvalKey, code: code, challenge: challenge)))
        guard case .paired(let m) = try await c.receive(MacMessage.self) else { throw LinkError(why: "refused") }
        p.membership = m
        return p
    }

    /// Seconds before an address that does not answer is given up.
    static var patience = 6.0

    /// Tries every way at once and keeps the first that answers with the right secret.
    private static func reach(_ all: [NWEndpoint], key: ChannelKey) async throws -> Channel {
        let patience = patience
        return try await withThrowingTaskGroup(of: Channel?.self) { g in
            for e in all {
                g.addTask {
                    let c = Channel(to: e, key: key)
                    do { try await c.open(within: patience); return c } catch { c.close(); return nil }
                }
            }
            var first: Channel?
            for try await c in g {
                guard let c else { continue }
                if first == nil { first = c; g.cancelAll() } else { c.close() }
            }
            guard let first else { throw LinkError(why: "unreachable") }
            return first
        }
    }

    // MARK: Connection

    public func start() {
        guard run == nil else { return }
        status = .looking
        run = Task { [weak self] in
            var pause = 0.5
            while !Task.isCancelled {
                guard let self else { return }
                let began = Date()
                do { try await self.stay() } catch {}
                self.lost()
                if Task.isCancelled { return }
                if case .refused = self.status { self.run = nil; return }
                self.status = .looking
                pause = Date().timeIntervalSince(began) > 20 ? 0.5 : min(pause * 1.6, 8)
                try? await Task.sleep(for: .seconds(pause))
            }
        }
    }

    public func stop() {
        run?.cancel(); run = nil
        channel?.close()
        lost()
        status = .off
    }

    private func lost() {
        channel?.close(); channel = nil
        live = nil; isLoaded = false
        // An old question must not be answered.
        state.question = nil
        page = nil
        for k in replies.values { k.resume(returning: nil) }
        replies = [:]
        for k in changes.values { k.resume(returning: nil) }
        changes = [:]
    }

    private func stay() async throws {
        let c: any Line = if let demo { demo.connect() } else { try await Self.reach(paired.endpoints, key: ChannelKey(paired.membership)) }
        guard !Task.isCancelled else { c.close(); return }
        channel = c
        guard case .challenge(let challenge, let mac, let version) = try await c.next(), mac == paired.mac else { return }
        guard version == Link.version else { status = .refused(.version); return }
        let me = paired.membership.device
        try await c.send(PhoneRequest.hello(device: me, signature: try await keys.signSession(Trust.session(mac: mac, device: me, challenge: challenge))))
        while !Task.isCancelled {
            let m = try await c.next()
            guard channel === c else { return }
            switch m {
            case .welcome:
                status = .connected
                if let chat { try await c.send(PhoneRequest.open(chat)) }
            case .refused(let why): status = .refused(why); return
            case .state(let s):
                state = s
                if !s.name.isEmpty { paired.name = s.name }
                if !s.hosts.isEmpty { paired.hosts = s.hosts }
            case .chat(let p):
                guard p.chat == chat else { continue }
                var all = Dictionary(messages.map { ($0.id, $0) }) { $1 }
                for m in p.changed { all[m.id] = m }
                messages = p.order.compactMap { all[$0] }
                hasEarlier = p.hasEarlier
                isLoaded = true
            case .live(let l): live = l.chat == chat && !l.text.isEmpty ? l : nil
            case .received(let id, let chat): replies.removeValue(forKey: id)?.resume(returning: chat)
            case .rejected(let id): replies.removeValue(forKey: id)?.resume(returning: nil)
            case .settings(let p): page = p
            case .changed(let id, let problem): changes.removeValue(forKey: id)?.resume(returning: .some(problem))
            case .challenge, .paired: return
            }
        }
    }

    // MARK: What the user does

    public func open(_ id: UUID?) {
        guard chat != id else { return }
        chat = id; messages = []; live = nil; hasEarlier = false; isLoaded = false
        tell(.open(id))
    }

    /// A message has left and the Mac has not answered yet.
    public var isAsking: Bool { !replies.isEmpty }

    /// The chat that has the message, or nil if the Mac did not confirm it.
    /// Trying again with the same request is safe.
    public func ask(_ a: PhoneRequest.Ask) async -> UUID? {
        guard status == .connected, let channel, replies[a.id] == nil else { return nil }
        return await withCheckedContinuation { k in
            replies[a.id] = k
            Task {
                do { try await channel.send(PhoneRequest.ask(a)) } catch { self.replies.removeValue(forKey: a.id)?.resume(returning: nil) }
                try? await Task.sleep(for: .seconds(10))
                self.replies.removeValue(forKey: a.id)?.resume(returning: nil)
            }
        }
    }

    public func stopReply(_ id: UUID) { tell(.stop(id)) }

    /// Allowing asks for Face ID, and throws if the user does not pass it.
    /// A `correction` is what to do instead: it goes only with a no, to a Mac that reads it.
    public func answer(_ q: MacQuestion, allows: Bool, correction: String? = nil) async throws {
        let s = allows ? try await keys.signApproval(Trust.approval(q, mac: paired.mac, device: paired.membership.device)) : nil
        guard status == .connected, state.question == q else { throw LinkError(why: "gone") }
        tell(.answer(.init(question: q.id, allows: allows, signature: s, correction: allows || state.corrects != true ? nil : correction)))
    }

    public func showSettings(of project: String) {
        if page?.project != project { page = nil }
        tell(.settings(project))
    }

    /// Asks for Face ID, and throws if the user does not pass it or the Mac does
    /// not confirm. The page then shows what the Mac says, not what was tapped.
    public func change(_ c: ProjectChange, on p: ProjectPage) async throws -> ChangeProblem? {
        let s = try await keys.signApproval(Trust.change(c, project: p.project, challenge: p.challenge, mac: paired.mac, device: paired.membership.device))
        guard status == .connected, page == p, let channel else { throw LinkError(why: "gone") }
        let r = PhoneRequest.Change(project: p.project, change: c, signature: s)
        let answer: ChangeProblem?? = await withCheckedContinuation { k in
            changes[r.id] = k
            Task {
                do { try await channel.send(PhoneRequest.change(r)) } catch { self.changes.removeValue(forKey: r.id)?.resume(returning: nil) }
                // The guardian may take its time.
                try? await Task.sleep(for: .seconds(60))
                self.changes.removeValue(forKey: r.id)?.resume(returning: nil)
            }
        }
        guard let answer else { throw LinkError(why: "no answer") }
        return answer
    }

    private func tell(_ r: PhoneRequest) {
        guard status == .connected, let channel else { return }
        Task { try? await channel.send(r) }
    }
}
