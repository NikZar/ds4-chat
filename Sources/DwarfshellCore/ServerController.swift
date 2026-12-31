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
    @ObservationIgnored public private(set) var client: ChatClient?
    @ObservationIgnored public var onReady: (@MainActor () -> Void)?

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var lifeline: Pipe?
    @ObservationIgnored private var generation = 0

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

    nonisolated static func arguments(_ c: ServerConfig, port: Int) -> [String] {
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
        generation += 1
        let run = generation
        config = c
        log = []
        prefill = nil
        state = .starting

        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(filePath: "/bin/sh")
        p.currentDirectoryURL = c.folder
        p.arguments = ["-c", Self.supervisor, "dwarfshell", binary.path] + Self.arguments(c, port: port)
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
            state = .failed(error.localizedDescription)
        }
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
                let c = ChatClient(port: port)
                Task {
                    do {
                        let (name, ctx) = try await c.model()
                        guard run == self.generation, self.state == .starting else { return }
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
