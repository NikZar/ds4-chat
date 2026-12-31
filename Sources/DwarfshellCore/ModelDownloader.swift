import CryptoKit
import Foundation
import Observation

/// One file of the model, exactly as it was when this version of the app was made.
public struct ModelFile: Sendable, Equatable {
    public var name: String
    public var bytes: Int
    public var sha256: String
    public var url: URL

    init(name: String, bytes: Int, sha256: String, url: URL) {
        self.name = name; self.bytes = bytes; self.sha256 = sha256; self.url = url
    }

    init(_ repository: String, _ commit: String, _ name: String, bytes: Int, sha256: String) {
        self.init(name: name, bytes: bytes, sha256: sha256, url: URL(string: "https://huggingface.co/antirez/\(repository)/resolve/\(commit)/\(name)")!)
    }
}

extension ModelVersion {
    public var file: ModelFile {
        let nano = ("mistral-5-nano-gguf", "cd71ee4a9abcc4473ca915fc5acc2e69f90ba2f7")
        return switch self {
        case .small: ModelFile(nano.0, nano.1, "NemoChonk-Nano-95B-A7B-Preview-Q8_0-TQ2-TQ2_5-block.gguf", bytes: 36_251_665_792,
                               sha256: "f7a93bd187730be9dc06eb809030b7d6fa70901f02431083f95b95ebf1770101")
        case .balanced: ModelFile(nano.0, nano.1, "NemoChonk-Nano-95B-A7B-Preview-Q8_0-MXFP4-Q2_K.gguf", bytes: 49_023_321_472,
                                  sha256: "e935991be58f1984d767266063a83bf953249ddfc07d1a5d473ca23afb7dd42a")
        case .best: ModelFile(nano.0, nano.1, "NemoChonk-Nano-95B-A7B-Preview-Q8_0-MXFP4.gguf", bytes: 58_510_837_120,
                              sha256: "e48b54426894d4eb86e13927a19609d6bfef94aacf197681c86a90a049e66d6b")
        case .qwen4: ModelFile("qwen4-35b-a3b-gguf", "c62113c65a1619373b5da0e950ad2231e1f8192d", "Qwen4-35B-A3B-Q4_K-Routed-BF16.gguf", bytes: 66_253_568_128,
                               sha256: "9f4ec1d7a5d00d838ff14ba914076367dd5fa9e58bcb502d0b958de1673ba956")
        case .deepseek4: ModelFile("deepseek-v4-gguf", "f71f23d552d664e523b422157b2befbf74040380",
                                   "DeepSeek-V4-Flash-IQ2XXS-w2Q2K-AProjQ8-SExpQ8-OutQ8-chat-v2-imatrix-0731.gguf", bytes: 86_720_111_488,
                                   sha256: "ca22ae2f838e14077c22bc1c1417b71b45b5e5a3687bd96c2ac6e17fdb6261c0")
        case .glm: ModelFile("glm-5.3-flash-gguf", "b2fa29d7a6b410db11221c904973967b80b760f5", "GLM-5.3-Flash-Q2.gguf", bytes: 96_505_816_384,
                             sha256: "e81fd6241c6e55a64e1e14e47a3eab61a173fa8d7e4b5c1d1848827119705b32")
        case .mistralFlash: ModelFile("mistral-5-flash-gguf", "f3639b3daa3608f55d69946f167ae776253a96f5",
                                      "NemoChonk-Flash-422B-A24B-Preview-Q8_0-TQ2-TQ2_5-layer.gguf", bytes: 143_609_595_264,
                                      sha256: "95aef41ac83616e5e6bc51611539b3a4a114448b9f9ac4dbfef3e16db35a45c2")
        case .deepseek41: ModelFile("deepseek-v4.1-flash-gguf", "4eeb4ecb485cac2d94a0f489d0bb5c19e2ebe422",
                                    "DeepSeek-V4.1-Flash-1214-TQ2-TQ2_5-layer.gguf", bytes: 365_713_686_528,
                                    sha256: "a8ce7e7d6ab056009e96484cee428f2c68c8d871e47a31b7bbba447aff1947b4")
        }
    }
}

/// Downloads the model where ds4 looks for it. What has arrived stays on disk, so a
/// download that stops, for any reason, continues from there.
@MainActor @Observable
public final class ModelDownloader {
    public enum State: Equatable, Sendable { case idle, downloading, checking, failed(String) }

    public private(set) var state = State.idle
    public private(set) var file: ModelFile?
    public private(set) var received = 0
    public private(set) var secondsLeft: Double?
    /// The model is in its place.
    @ObservationIgnored public var onDone: (@MainActor () -> Void)?

    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let configuration: URLSessionConfiguration
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var speed = 0.0
    @ObservationIgnored private var last: (at: Date, bytes: Int)?

    public init() {
        let c = URLSessionConfiguration.ephemeral
        c.waitsForConnectivity = true
        configuration = c
        pause = .seconds(5)
    }

    init(configuration: URLSessionConfiguration, pause: Duration) { self.configuration = configuration; self.pause = pause }

    public var isBusy: Bool { work != nil }
    public var fraction: Double { file.map { min(1, Double(received) / Double(max($0.bytes, 1))) } ?? 0 }

    nonisolated static func part(_ f: ModelFile, in folder: URL) -> URL { folder.appending(path: "gguf/\(f.name).dwarfshell-part") }

    /// Bytes that a stopped download left here.
    public nonisolated static func partial(_ f: ModelFile, in folder: URL) -> Int { size(part(f, in: folder)) }

    nonisolated static func size(_ u: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? Int) ?? 0
    }

    public func start(_ f: ModelFile, in folder: URL) {
        guard work == nil else { return }
        file = f
        received = Self.partial(f, in: folder)
        secondsLeft = nil; speed = 0; last = nil
        state = .downloading
        work = Task {
            // The Mac must not fall asleep halfway.
            let awake = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiatedAllowingIdleSystemSleep], reason: "Downloading the model")
            defer { ProcessInfo.processInfo.endActivity(awake) }
            do {
                try await run(f, in: folder)
                state = .idle
                work = nil
                onDone?()
            } catch {
                state = Task.isCancelled ? .idle : .failed(error.localizedDescription)
                work = nil
            }
        }
    }

    /// What has arrived stays.
    public func stop() async {
        work?.cancel()
        await work?.value
    }

    private func run(_ f: ModelFile, in folder: URL) async throws {
        let files = FileManager.default, part = Self.part(f, in: folder), place = folder.appending(path: "gguf/\(f.name)")
        try files.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)

        if Self.size(place) != f.bytes {
            let missing = f.bytes - Self.size(part), gib = SetupStatus.gib
            let free = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage).flatMap { $0 } ?? .max
            guard free > Int64(missing + gib) else {
                throw Problem(String(localized: "The disk is too full: free \((missing + gib - Int(free)) / gib + 1) GB more, then try again."))
            }
            try await fetch(f, to: part)
            state = .checking
            guard try await Self.digest(of: part) == f.sha256 else {
                try? files.removeItem(at: part)
                received = 0
                throw Problem(String(localized: "The downloaded file is damaged and was deleted. Download it again."))
            }
            try Task.checkCancellation()
            try? files.removeItem(at: place)
            try files.moveItem(at: part, to: place)
            // It can always be downloaded again: backups need not carry it.
            var u = place, v = URLResourceValues()
            v.isExcludedFromBackup = true
            try? u.setResourceValues(v)
        }
        // The first model is used at once. Another one waits for the user to choose it.
        let library = ModelLibrary(folder: folder, isOwn: false)
        if library.current == nil { try library.use(f) }
    }

    /// Insists while something arrives. Gives up after a few empty attempts in a row.
    private func fetch(_ f: ModelFile, to part: URL) async throws {
        var empty = 0
        while true {
            let before = Self.size(part)
            if before == f.bytes { return }
            if before > f.bytes { try FileManager.default.removeItem(at: part) }
            do {
                try await Transfer(f, part, configuration) { n in Task { @MainActor in self.arrived(n) } }.run()
            } catch let e as Transfer.Refused where !e.isPassing {
                throw Problem(String(localized: "The site of the model answered with the error \(e.status)."))
            } catch {
                try Task.checkCancellation()
                empty = Self.size(part) > before ? 0 : empty + 1
                if empty >= 5 { throw error }
                try await Task.sleep(for: pause)
                continue
            }
            // Ended early without an error: go on from there.
            empty = Self.size(part) > before ? 0 : empty + 1
            if empty >= 5 { throw URLError(.networkConnectionLost) }
        }
    }

    private func arrived(_ total: Int) {
        guard state == .downloading, let file else { return }
        received = total
        let now = Date.now
        guard let l = last, total >= l.bytes else { last = (now, total); return }
        let seconds = now.timeIntervalSince(l.at)
        guard seconds >= 2 else { return }
        let current = Double(total - l.bytes) / seconds
        speed = speed == 0 ? current : speed * 0.8 + current * 0.2
        last = (now, total)
        secondsLeft = speed > 0 ? Double(file.bytes - total) / speed : nil
    }

    nonisolated static func digest(of u: URL) async throws -> String {
        let t = Task.detached(priority: .userInitiated) {
            let h = try FileHandle(forReadingFrom: u)
            defer { try? h.close() }
            var sum = SHA256()
            while try autoreleasepool(invoking: {
                guard let d = try h.read(upToCount: 8 << 20), !d.isEmpty else { return false }
                sum.update(data: d)
                return true
            }) { try Task.checkCancellation() }
            return sum.finalize().map { String(format: "%02x", $0) }.joined()
        }
        return try await withTaskCancellationHandler { try await t.value } onCancel: { t.cancel() }
    }
}

/// One request, written to disk as it arrives.
final class Transfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    struct Refused: Error {
        let status: Int
        /// The site is busy: worth another try.
        var isPassing: Bool { status == 408 || status == 429 || status >= 500 }
    }

    // After `run` starts, only the session's queue touches these.
    private let file: ModelFile, part: URL, configuration: URLSessionConfiguration, progress: @Sendable (Int) -> Void
    private var handle: FileHandle?, total = 0, told = Date.distantPast, problem: (any Error)?
    private var done: CheckedContinuation<Void, any Error>?

    init(_ f: ModelFile, _ part: URL, _ c: URLSessionConfiguration, progress: @escaping @Sendable (Int) -> Void) {
        file = f; self.part = part; configuration = c; self.progress = progress
    }

    func run() async throws {
        if !FileManager.default.fileExists(atPath: part.path) { FileManager.default.createFile(atPath: part.path, contents: nil) }
        let h = try FileHandle(forWritingTo: part)
        total = Int(try h.seekToEnd())
        handle = h
        var r = URLRequest(url: file.url)
        r.setValue("bytes=\(total)-", forHTTPHeaderField: "Range")
        r.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        let task = session.dataTask(with: r)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done = $0; task.resume() }
        } onCancel: { task.cancel() }
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse) async -> URLSession.ResponseDisposition {
        let r = response as? HTTPURLResponse
        do {
            switch r?.statusCode ?? 0 {
            case 206 where r?.value(forHTTPHeaderField: "Content-Range")?.hasPrefix("bytes \(total)-") == true: break
            // The whole file again: what was here does not count.
            case 200: try handle?.truncate(atOffset: 0); total = 0
            default: throw Refused(status: r?.statusCode ?? 0)
            }
            return .allow
        } catch { problem = error; return .cancel }
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        do {
            // Never more than the file should have.
            guard total + data.count <= file.bytes else { throw URLError(.dataLengthExceedsMaximum) }
            try handle?.write(contentsOf: data)
            total += data.count
        } catch { problem = error; dataTask.cancel(); return }
        let now = Date.now
        if now.timeIntervalSince(told) > 0.3 { told = now; progress(total) }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        try? handle?.close()
        handle = nil
        progress(total)
        if let e = problem ?? error { done?.resume(throwing: e) } else { done?.resume() }
        done = nil
    }
}
