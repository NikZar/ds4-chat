import DS4Link
import Compression
import Foundation
import Observation

/// The browser of the agent: a Chromium without a window that lives in the
/// project's workshop, as a session, and opens what is on its localhost or, through
/// the guardian, the sites the user allows: never the two together.
public enum AgentBrowser {
    /// What the agent starts as a session.
    public static let command = "browser serve"
    /// What it downloads, once for all the projects.
    public static let bytes = 130_065_932
    static let absent = "this project has no browser yet"
    static let missing = absent + ". Only the user can add it, by clicking the name of the project under the message, \"\(String(localized: "Browser"))\", \"\(String(localized: "Add the browser"))\". Tell them, and do not install another one"
    static func isIt(_ command: String) -> Bool { command.trimmingCharacters(in: .whitespacesAndNewlines) == Self.command }
}

extension Message {
    /// The agent wanted its browser here, and the project did not have it.
    public var lacksBrowser: Bool {
        guard let r = record, let s = r.session, s.action == .start, AgentBrowser.isIt(s.command ?? "") else { return false }
        return [.notRun, .refused].contains(r.outcome) && text.contains(AgentBrowser.absent)
    }
}

extension Conversation {
    /// The latest request went without the browser: the window offers it under the reply.
    public var lacksBrowser: Bool {
        messages.reversed().prefix { $0.role != .user }.first { $0.record?.session.map { AgentBrowser.isIt($0.command ?? "") } == true }?.lacksBrowser == true
    }
}

extension Sessions.Session {
    public var isBrowser: Bool { AgentBrowser.isIt(command) }
}

/// What the agent's browser shows now. Everything in it comes from the project: it is only looked at.
public struct BrowserPicture: Sendable, Equatable {
    /// Empty when no page is open.
    public let address: String
    public let image: PlainPNG
}

extension Workshop {
    enum BrowserState: Sendable { case missing, old, ready }

    private func addBrowserScript() throws -> String { try String(contentsOf: scripts.appending(path: "add-browser.sh"), encoding: .utf8) }
    private func browserCode() throws -> Data { try Data(contentsOf: scripts.appending(path: "browser.py")) }

    func browserState(in project: String) async throws -> BrowserState {
        let r = await Subprocess(limactl, inVM + Self.inside(try await folder(of: project)) + ["sh", "-c", "cat /opt/ds4-browser/ds4-version 2>/dev/null || echo none"]).finish(within: .seconds(20))
        // A workshop that does not answer is not one without a browser.
        guard r.status == 0 else { throw ChatError("The browser of the agent does not answer") }
        let v = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if v == "none" { return .missing }
        return try addBrowserScript().contains("\nversion=\(v)\n") ? .ready : .old
    }

    /// Only a yes of the user leads here.
    func addBrowser(to project: String, progress: @escaping @Sendable (String) -> Void) async throws {
        _ = try await folder(of: project)
        let input = Data("code=\(try browserCode().base64EncodedString())\n".utf8) + Data(try addBrowserScript().utf8)
        let p = Subprocess(limactl, inVM + ["bash", "-s", project], input: input, limit: 20_000) { line in
            if line.hasPrefix("==> ") { progress(ScriptText.shown(String(line.dropFirst(4)))) }
        }
        let r = await p.finish(within: .seconds(2400))
        guard r.status == 0 else {
            throw ChatError(ScriptText.shown(VisibleText.of(String((r.output.split(separator: "\n").last { !$0.isEmpty } ?? "").prefix(300)))))
        }
    }

    /// Before the browser starts: the commands it answers are those of this version of the app.
    func refreshBrowser(_ dir: String) async throws {
        let r = await Subprocess(limactl, inVM + Self.inside(dir) + ["sh", "-c", "[ -x /opt/ds4-browser/chrome-headless-shell ] || exit 9; cat > /usr/local/bin/browser.new && chmod 755 /usr/local/bin/browser.new && mv /usr/local/bin/browser.new /usr/local/bin/browser"],
                                 input: try browserCode()).finish(within: .seconds(20))
        if r.status == 9 { throw Sessions.Refusal(text: AgentBrowser.missing) }
        guard r.status == 0 else { throw ChatError("The browser of the agent does not answer") }
    }

    /// Nil when the browser is off or busy.
    public func browserPicture(in project: String) async -> BrowserPicture? {
        guard let dir = try? await folder(of: project) else { return nil }
        let r = await Subprocess(limactl, inVM + Self.inside(dir) + ["timeout", "10", "browser", "shot"], limit: 12 << 20).finish(within: .seconds(12))
        return r.status == 0 ? Self.picture(r.output) : nil
    }

    static func picture(_ answer: String) -> BrowserPicture? {
        let l = answer.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard l.count == 2, let d = Data(base64Encoded: l[1].trimmingCharacters(in: .whitespacesAndNewlines)), let i = PlainPNG(d) else { return nil }
        return BrowserPicture(address: VisibleText.of(String(l[0].prefix(300))), image: i)
    }
}

/// A picture that comes from a place the agent controls. It could have written
/// anything there, so the big decoders of macOS never see it: this one knows
/// only the kind of PNG that Chromium makes, and refuses the rest.
public struct PlainPNG: Sendable, Equatable {
    public static let longest = 2000
    public let width: Int, height: Int
    /// Four bytes for each point: red, green, blue, unused.
    public let pixels: Data

    public init?(_ data: Data) {
        let d = [UInt8](data)
        guard d.count < 9 << 20, d.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else { return nil }
        func number(_ i: Int) -> Int { d[i..<(i + 4)].reduce(0) { $0 << 8 | Int($1) } }
        var at = 8, packed: [UInt8] = [], size: (w: Int, h: Int, n: Int)?, isWhole = false
        while !isWhole {
            guard at + 12 <= d.count else { return nil }
            let n = number(at), kind = String(decoding: d[(at + 4)..<(at + 8)], as: UTF8.self), body = at + 8
            guard n <= d.count - body - 4 else { return nil }
            switch kind {
            case "IHDR":
                guard size == nil, n == 13, d[body + 8] == 8, [2, 6].contains(d[body + 9]), d[(body + 10)..<(body + 13)].allSatisfy({ $0 == 0 }) else { return nil }
                let w = number(body), h = number(body + 4)
                guard 1...Self.longest ~= w, 1...Self.longest ~= h else { return nil }
                size = (w, h, d[body + 9] == 2 ? 3 : 4)
            case "IDAT": packed += d[body..<(body + n)]
            case "IEND": isWhole = true
            default: break
            }
            at = body + n + 4
        }
        guard let (w, h, n) = size, packed.count > 6 else { return nil }
        let row = w * n, total = h * (row + 1)
        // Two bytes of zlib come before what Compression reads. One byte more tells whether there is too much.
        var raw = [UInt8](repeating: 0, count: total + 1)
        let got = packed.withUnsafeBufferPointer { compression_decode_buffer(&raw, total + 1, $0.baseAddress! + 2, $0.count - 2, nil, COMPRESSION_ZLIB) }
        guard got == total else { return nil }
        var before = [UInt8](repeating: 0, count: row), now = before, out = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            let start = y * (row + 1), filter = raw[start]
            guard filter < 5 else { return nil }
            for x in 0..<row {
                let a = x < n ? 0 : Int(now[x - n]), b = Int(before[x]), c = x < n ? 0 : Int(before[x - n])
                let guess: Int
                switch filter {
                case 0: guess = 0
                case 1: guess = a
                case 2: guess = b
                case 3: guess = (a + b) / 2
                default:
                    let p = a + b - c, pa = abs(p - a), pb = abs(p - b), pc = abs(p - c)
                    guess = pa <= pb && pa <= pc ? a : pb <= pc ? b : c
                }
                now[x] = raw[start + 1 + x] &+ UInt8(truncatingIfNeeded: guess)
            }
            for x in 0..<w { for k in 0..<3 { out[(y * w + x) * 4 + k] = now[x * n + k] } }
            swap(&before, &now)
        }
        width = w; height = h; pixels = Data(out)
    }
}

/// Whether each project has the browser, and the work to add it.
@MainActor @Observable
public final class BrowserSetup {
    public enum State: Equatable, Sendable { case unknown, missing, old, ready, adding(String), failed(String) }
    private var states: [String: State] = [:]
    @ObservationIgnored private let workshop: Workshop

    public init(_ w: Workshop) { workshop = w }

    public func state(_ project: String) -> State { states[project] ?? .unknown }
    public func isAdding(_ project: String) -> Bool { if case .adding = state(project) { true } else { false } }
    public var isAdding: Bool { states.keys.contains(where: isAdding) }

    public func refresh(_ project: String) async {
        if isAdding(project) { return }
        let new = try? await workshop.browserState(in: project)
        if isAdding(project) { return }
        // A failure stays in sight until the browser is there.
        if case .failed = state(project), new != .ready { return }
        states[project] = switch new { case .ready: .ready; case .old: .old; case .missing: .missing; case nil: .unknown }
    }

    /// One at a time: they share the download.
    public func add(to project: String) {
        guard !isAdding else { return }
        states[project] = .adding(String(localized: "Preparing"))
        Task {
            do {
                try await workshop.addBrowser(to: project) { s in Task { @MainActor in if self.isAdding(project) { self.states[project] = .adding(s) } } }
                states[project] = .ready
            } catch { states[project] = .failed(error.localizedDescription) }
        }
    }

    /// Whether the user must be asked. Not when nobody knows.
    public func isMissing(_ project: String) async -> Bool {
        if isAdding(project) { return true }
        guard let s = try? await workshop.browserState(in: project) else { return false }
        if !isAdding(project) { states[project] = switch s { case .ready: .ready; case .old: .old; case .missing: .missing } }
        return s == .missing
    }

    /// Adds it and waits. Who stops waiting does not stop the work, which would leave it in half.
    public func install(in project: String) async throws {
        while isAdding, !isAdding(project) { try await Task.sleep(for: .milliseconds(300)) }
        if state(project) != .ready { add(to: project) }
        while isAdding(project) { try await Task.sleep(for: .milliseconds(300)) }
        if case .failed(let why) = state(project) { throw ChatError(why) }
    }

    public func forget(_ project: String) { states[project] = nil }
}
