import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import DwarfshellCore

/// A site that gives a file, and breaks off when told.
final class FakeSite: URLProtocol, @unchecked Sendable {
    struct Behavior: Sendable { var data = Data(), breaksAfter: [Int] = [], ignoresRange = false, status: Int?, asked: [String] = [] }
    static let now = Mutex(Behavior())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let range = request.value(forHTTPHeaderField: "Range") ?? ""
        let (b, stop) = Self.now.withLock { s in
            s.asked.append(range)
            return (s, s.breaksAfter.isEmpty ? nil : s.breaksAfter.removeFirst())
        }
        let from = b.ignoresRange ? 0 : Int(range.dropFirst(6).dropLast()) ?? 0
        let status = b.status ?? (b.ignoresRange ? 200 : 206)
        let r = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
                                headerFields: ["Content-Range": "bytes \(from)-\(b.data.count - 1)/\(b.data.count)"])!
        client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
        let rest = b.data.dropFirst(from)
        client?.urlProtocol(self, didLoad: Data(stop.map { rest.prefix($0) } ?? rest))
        // What has arrived must be delivered before the line goes down.
        if stop != nil { Thread.sleep(forTimeInterval: 0.1); client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost)) } else { client?.urlProtocolDidFinishLoading(self) }
    }
}

@MainActor @Suite(.serialized) struct DownloadTests {
    private let data = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })

    private func download(_ b: FakeSite.Behavior, sha: String? = nil, left: Data? = nil) async throws -> (ModelDownloader, URL, done: Bool) {
        FakeSite.now.withLock { $0 = b }
        let d = FileManager.default.temporaryDirectory.appending(path: "download \(UUID().uuidString)")
        let f = ModelFile(name: "m.gguf", bytes: data.count, sha256: sha ?? SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), url: URL(string: "https://example.test/m.gguf")!)
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [FakeSite.self]
        let m = ModelDownloader(configuration: c, pause: .milliseconds(5))
        var done = false
        m.onDone = { done = true }
        try FileManager.default.createDirectory(at: d.appending(path: "gguf"), withIntermediateDirectories: true)
        if let left { try left.write(to: ModelDownloader.part(f, in: d)) }
        m.start(f, in: d)
        while m.isBusy { try await Task.sleep(for: .milliseconds(5)) }
        return (m, d, done)
    }

    private var asked: [String] { FakeSite.now.withLock { $0.asked } }

    @Test func continuesAfterEveryInterruption() async throws {
        let (m, d, done) = try await download(.init(data: data, breaksAfter: [70_000, 50_000]))
        defer { try? FileManager.default.removeItem(at: d) }
        #expect(done && m.state == .idle && asked.count == 3 && asked.first == "bytes=0-" && asked.last != "bytes=0-", "\(asked) \(m.state)")
        #expect(try Data(contentsOf: d.appending(path: "ds4flash.gguf")) == data)
        #expect(SetupStatus.modelBytes(in: d) == data.count)
    }

    @Test func startsFromWhatIsOnDisk() async throws {
        let (_, d, done) = try await download(.init(data: data), left: data.prefix(150_000))
        defer { try? FileManager.default.removeItem(at: d) }
        #expect(done && asked == ["bytes=150000-"])
        #expect(try Data(contentsOf: d.appending(path: "ds4flash.gguf")) == data)
    }

    @Test func aSiteThatSendsEverythingAgainIsFine() async throws {
        let (_, d, done) = try await download(.init(data: data, ignoresRange: true), left: Data(repeating: 1, count: 100))
        defer { try? FileManager.default.removeItem(at: d) }
        #expect(try done && Data(contentsOf: d.appending(path: "ds4flash.gguf")) == data)
    }

    @Test func aDamagedFileIsNeverUsed() async throws {
        let (m, d, done) = try await download(.init(data: data), sha: "00")
        defer { try? FileManager.default.removeItem(at: d) }
        guard case .failed = m.state else { Issue.record("\(m.state)"); return }
        #expect(!done && SetupStatus.modelBytes(in: d) == 0 && m.received == 0)
        #expect(try FileManager.default.contentsOfDirectory(atPath: d.appending(path: "gguf").path).isEmpty)
    }

    @Test func givesUpWhenRefusedAndWhenNothingArrives() async throws {
        let (m, d, _) = try await download(.init(data: data, status: 404))
        guard case .failed(let why) = m.state else { Issue.record("\(m.state)"); return }
        #expect(why.contains("404") && asked.count == 1)
        let (n, e, _) = try await download(.init(data: data, status: 503))
        guard case .failed = n.state else { Issue.record("\(n.state)"); return }
        #expect(asked.count == 5)
        for x in [d, e] { try? FileManager.default.removeItem(at: x) }
    }

    @Test(arguments: [(true, true), (false, true), (true, false)])
    func installsLimaOnlyIfIntactAndWorking(intact: Bool, works: Bool) async throws {
        let files = FileManager.default, d = files.temporaryDirectory.appending(path: "lima \(UUID().uuidString)")
        defer { try? files.removeItem(at: d) }
        try files.createDirectory(at: d.appending(path: "made/bin"), withIntermediateDirectories: true)
        let program = d.appending(path: "made/bin/limactl")
        try Data("#!/bin/sh\nexit \(works ? 0 : 1)\n".utf8).write(to: program)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let tar = await Subprocess("/usr/bin/tar", ["-czf", d.appending(path: "l.tgz").path, "-C", d.appending(path: "made").path, "."]).finish(within: .seconds(20))
        #expect(tar.status == 0)
        let archive = try Data(contentsOf: d.appending(path: "l.tgz"))
        FakeSite.now.withLock { $0 = .init(data: archive) }
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [FakeSite.self]
        let sum = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
        let f = ModelFile(name: "l.tgz", bytes: archive.count, sha256: intact ? sum : "00", url: URL(string: "https://example.test/l.tgz")!)
        let support = d.appending(path: "Application Support")
        let l = LimaInstaller(folder: support.appending(path: "Lima"), file: f, configuration: c)
        let w = Workshop(places: ["/nowhere/limactl", support.appending(path: "Lima/bin/limactl").path], scripts: d)
        #expect(w.limactl == "/nowhere/limactl")
        await l.install()
        // Only a Lima that runs takes its place, and nothing is left behind.
        #expect((l.state == .idle) == (intact && works) && (w.limactl != "/nowhere/limactl") == (intact && works), "\(l.state)")
        #expect(try files.contentsOfDirectory(atPath: support.path) == (intact && works ? ["Lima"] : []))
    }

    @Test func theFilesAreTheOnesOfThePinnedCommit() {
        for v in ModelVersion.allCases {
            // The file is asked for at one commit, never at the latest: it cannot change under the fingerprint.
            #expect(v.file.sha256.count == 64 && v.file.url.absoluteString.wholeMatch(of: #/https://huggingface\.co/antirez/[a-z0-9.\-]+/resolve/[0-9a-f]{40}/.+\.gguf/#) != nil, "\(v)")
            #expect(v.file.url.lastPathComponent == v.file.name)
        }
        #expect(ModelVersion.allCases.map(\.size) == [34, 46, 55, 62, 81, 90, 134, 341])
        #expect(Set(ModelVersion.allCases.map(\.file.sha256)).count == ModelVersion.allCases.count)
    }
}
