import Foundation
import Observation

public struct ServerConfig: Sendable, Equatable {
    /// Where the server runs and finds the model.
    public var folder: URL
    /// Where the program is.
    public var engine: URL
    public var context: Int
    public var mtp: Bool
    public var cache: URL
    public var cacheMB: Int
    /// From `ModelTuning`: only what ds4 does for the model that is there.
    public var tuning: [String]
    /// The file that the link of ds4 points to: with another one, the model must start again.
    public var weights: String?
    /// ds4 reads part of the model from the disk while it works.
    public var readsDisk: Bool

    public init(folder: URL, engine: URL? = nil, context: Int, mtp: Bool, cache: URL, cacheMB: Int = 4096, tuning: [String] = [], weights: String? = nil, readsDisk: Bool = false) {
        self.folder = folder; self.engine = engine ?? folder; self.context = context; self.mtp = mtp
        self.cache = cache; self.cacheMB = cacheMB; self.tuning = tuning; self.weights = weights; self.readsDisk = readsDisk
    }
}

@MainActor @Observable
public final class ServerController {
    public enum State: Equatable, Sendable {
        case stopped, starting, ready(context: Int), stopping, failed(String)
    }

    public private(set) var state = State.stopped
    /// Read from the server log: the HTTP stream carries only keepalives.
    public private(set) var prefill: Double?
    public private(set) var log: [String] = []
    /// The model as ds4 names it, known once it has answered. It stays while the model rests.
    public private(set) var model: String?
    /// What the server that is running, or the last one, was started with.
    public private(set) var config: ServerConfig?
    /// The steering the model is running with, or nothing.
    public var steeringMark: String { process == nil ? "" : ModelTuning.steeringMark(config?.tuning ?? []) }
    /// The file of the model it is running with.
    public var weightsMark: String? { process == nil ? nil : config?.weights.map { URL(filePath: $0).lastPathComponent } }
    /// Whether the server that is running serves this app only: it was started with a key, and it was seen to refuse a
    /// request without one. False with a ds4 that has no such option: then any program of the Mac can use the model.
    public private(set) var isKeyed = false
    @ObservationIgnored public private(set) var client: ChatClient?
    @ObservationIgnored public var onReady: (@MainActor () -> Void)?

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var lifeline: Pipe?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private(set) var key: (text: String, file: URL)?

    public init() {}

    /// The server holds 32 GiB, so it must not outlive the app. The shell keeps
    /// reading our pipe and stops the server when the pipe closes, which also
    /// happens if the app crashes.
    private static let supervisor = """
        exec 3<&0
        "$@" 3<&- </dev/null & p=$!
        ( read x <&3; kill $p; i=0
          while kill -0 $p && [ $i -lt 100 ]; do sleep .1; i=$((i+1)); done
          kill -9 $p ) >/dev/null 2>&1 & w=$!
        wait $p; s=$?
        kill $w 2>/dev/null
        exit $s
        """

    nonisolated static func arguments(_ c: ServerConfig, port: Int, keyFile: URL? = nil) -> [String] {
        (keyFile.map { [ServerKey.option, $0.path] } ?? []) +
        ["--host", "127.0.0.1", "--port", "\(port)", "--ctx", "\(c.context)",
         "--kv-disk-dir", c.cache.path, "--kv-disk-space-mb", "\(c.cacheMB)",
         "--kv-cache-continued-interval-tokens", "4096",
         // What a smaller version of the model has read is not good for a better one.
         "--kv-cache-reject-different-quant"] + (c.mtp ? ["--mtp"] : []) + (c.readsDisk ? ["--ssd-streaming"] : []) + c.tuning
    }

    public func start(_ c: ServerConfig) {
        guard process == nil else { return }
        let binary = c.engine.appending(path: "ds4-server")
        guard FileManager.default.isExecutableFile(atPath: binary.path) else {
            state = .failed(String(localized: "ds4-server was not found in \(c.engine.path). Choose the ds4 folder in the settings."))
            return
        }
        guard let port = Self.freePort() else {
            state = .failed(String(localized: "No free local port"))
            return
        }
        // A new key at each start, for a ds4 that can ask for one. With an older ds4 the model starts as before;
        // a ds4 that could be closed is never started open because the key could not be written.
        key = nil
        if ServerKey.isKnown(to: binary) {
            do { key = try ServerKey.make() } catch {
                state = .failed(error.localizedDescription)
                return
            }
        }
        generation += 1
        let run = generation
        config = c
        log = []
        prefill = nil
        state = .starting
        isKeyed = false

        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(filePath: "/bin/sh")
        p.currentDirectoryURL = c.folder
        p.arguments = ["-c", Self.supervisor, "dwarfshell", binary.path] + Self.arguments(c, port: port, keyFile: key?.file)
        p.standardInput = input
        p.standardOutput = output
        p.standardError = output
        let lines = LineBuffer()
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            let new = lines.append(data)
            if !new.isEmpty { Task { @MainActor in self?.receive(new, run: run, port: port) } }
        }
        p.terminationHandler = { [weak self] p in
            let status = p.terminationStatus
            Task { @MainActor in self?.ended(status, run: run) }
        }
        do {
            try FileManager.default.createDirectory(at: c.cache, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try p.run()
            process = p
            lifeline = input
        } catch {
            forgetKeyFile()
            state = .failed(error.localizedDescription)
        }
    }

    /// ds4 reads the key once, before it listens: after that the file has no reason to stay.
    private func forgetKeyFile() {
        if let f = key?.file { try? FileManager.default.removeItem(at: f) }
    }

    public func stop() async {
        guard process != nil else { state = .stopped; return }
        state = .stopping
        client = nil
        try? lifeline?.fileHandleForWriting.close()
        lifeline = nil
        for _ in 0..<150 where process != nil { try? await Task.sleep(for: .milliseconds(100)) }
    }

    private func receive(_ new: [String], run: Int, port: Int) {
        guard run == generation else { return }
        log.append(contentsOf: new)
        if log.count > 400 { log.removeFirst(log.count - 400) }
        for l in new {
            if let f = Self.prefillFraction(l) { prefill = f }
            if l.contains(" prompt done ") || l.contains(" finish=") { prefill = nil }
            if l.contains("listening on http://"), state == .starting {
                let c = ChatClient(port: port, key: key?.text)
                forgetKeyFile()
                Task {
                    do {
                        let (name, ctx) = try await c.model()
                        // Said only of a server that was seen to turn away a request without the key.
                        let keyed = c.hasKey ? await c.refusesOthers() : false
                        guard run == self.generation, self.state == .starting else { return }
                        self.isKeyed = keyed
                        self.model = name
                        self.client = c
                        self.state = .ready(context: ctx)
                        self.onReady?()
                    } catch {
                        guard run == self.generation else { return }
                        await self.stop()
                        self.state = .failed(error.localizedDescription)
                    }
                }
            }
        }
    }

    private func ended(_ status: Int32, run: Int) {
        guard run == generation else { return }
        let expected = state == .stopping
        process = nil
        lifeline = nil
        client = nil
        prefill = nil
        forgetKeyFile()
        key = nil
        isKeyed = false
        if expected { state = .stopped; return }
        if log.contains(where: { $0.contains("another ds4 process is already running") }) {
            state = .failed(String(localized: "Another ds4 is already running. Quit it (/quit in the terminal), then restart the model."))
        } else {
            let last = log.last { !$0.isEmpty } ?? ""
            state = .failed(String(localized: "ds4-server quit (code \(status)). \(last)"))
        }
    }

    nonisolated static func prefillFraction(_ line: String) -> Double? {
        guard let m = line.firstMatch(of: #/prefill chunk (\d+)/(\d+)\s/#),
              let done = Double(m.1), let total = Double(m.2), total > 0 else { return nil }
        return min(done / total, 1)
    }

    nonisolated static func freePort() -> Int? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &a) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, len) == 0 && getsockname(fd, $0, &len) == 0
            }
        }
        return ok ? Int(UInt16(bigEndian: a.sin_port)) : nil
    }
}

/// The key that a ds4-server with `--api-key-file` asks of every request, so that the model serves this app only.
/// Without it any program of the Mac, and a page open in a browser, reaches the port of the server.
enum ServerKey {
    static let option = "--api-key-file"

    /// Whether this ds4-server knows the option: its name is among the bytes of the program. Nothing is run to find out.
    static func isKnown(to binary: URL) -> Bool {
        guard let data = try? Data(contentsOf: binary, options: .mappedIfSafe) else { return false }
        return data.range(of: Data(option.utf8)) != nil
    }

    /// A new key, in a file that only this user can read. Not among the arguments, which every user of the Mac can list.
    static func make() throws -> (text: String, file: URL) {
        var random = SystemRandomNumberGenerator()
        let text = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &random)) }.joined()
        let file = FileManager.default.temporaryDirectory.appending(path: "ds4-key-\(UUID().uuidString)")
        // Made with its permissions, and never over a file that is already there.
        let fd = open(file.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        let bytes = Array(text.utf8)
        guard write(fd, bytes, bytes.count) == bytes.count else {
            let e = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            unlink(file.path)
            throw e
        }
        return (text, file)
    }
}

private final class LineBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ d: Data) -> [String] {
        lock.withLock {
            data.append(d)
            guard let end = data.lastIndex(of: 10) else { return [] }
            let text = String(decoding: data[data.startIndex..<end], as: UTF8.self)
            data = Data(data[(end + 1)...])
            return text.components(separatedBy: "\n")
        }
    }
}
