import Foundation
import os

/// A child process whose output is bounded in memory however much it writes.
final class Subprocess: @unchecked Sendable {
    private let lock = NSLock()
    private let process = Process()
    private let limit: Int
    private var head = Data(), tail = Data(), total = 0
    private var line = Data()
    private var closed = false, exited = false, status = 0
    private let stdin = Pipe()
    private let counts: Bool
    /// How many programs of this app are inside a VM now.
    private static let inside = OSAllocatedUnfairLock(initialState: 0)
    static var isInsideVM: Bool { inside.withLock { $0 > 0 } }

    init(_ executable: String, _ arguments: [String], input: Data = Data(), limit: Int = 100_000,
         environment: [String: String] = [:], onlyThatEnvironment: Bool = false, folder: String = "/",
         keepsInputOpen: Bool = false, isLong: Bool = false, onLine: (@Sendable (String) -> Void)? = nil, onData: (@Sendable (Data) -> Void)? = nil) {
        self.limit = max(limit, 300)
        // A session stays inside for hours: who waits for quiet stops it first.
        counts = arguments.first == "shell" && !isLong
        let output = Pipe()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = URL(filePath: folder)
        process.environment = onlyThatEnvironment ? environment : ProcessInfo.processInfo.environment.merging(environment) { $1 }
        process.standardInput = stdin
        process.standardOutput = output
        process.standardError = output
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil }
            guard let self else { h.readabilityHandler = nil; return }
            onData?(d)
            for l in self.receive(d, lines: onLine != nil) { onLine?(l) }
        }
        process.terminationHandler = { [weak self, counts] p in
            if counts { Self.inside.withLock { $0 -= 1 } }
            self?.lock.withLock { self?.exited = true; self?.status = Int(p.terminationStatus) }
        }
        if counts { Self.inside.withLock { $0 += 1 } }
        do { try process.run() } catch {
            if counts { Self.inside.withLock { $0 -= 1 } }
            lock.withLock { exited = true; closed = true; status = 127; head = Data(error.localizedDescription.utf8) }
            return
        }
        let w = stdin.fileHandleForWriting
        _ = fcntl(w.fileDescriptor, F_SETNOSIGPIPE, 1)
        // On a thread of its own: the shared ones can all be busy waiting for programs like this one,
        // which would then wait for an input that nobody is free to give.
        Thread.detachNewThread { try? w.write(contentsOf: input); if !keepsInputOpen { try? w.close() } }
    }

    func closeInput() { try? stdin.fileHandleForWriting.close() }

    var ended: Bool { lock.withLock { exited } }
    var exitCode: Int? { lock.withLock { exited ? status : nil } }
    var outputSoFar: String { lock.withLock { Workshop.clip(head: head, tail: tail, omitted: total - head.count - tail.count) } }

    private func receive(_ d: Data, lines: Bool) -> [String] {
        lock.withLock {
            if d.isEmpty { closed = true; return [] }
            total += d.count
            let room = limit * 2 / 3 - head.count
            if room > 0 { head.append(d.prefix(room)) }
            tail.append(d.dropFirst(max(room, 0)))
            if tail.count > limit / 3 { tail = Data(tail.suffix(limit / 3)) }
            guard lines else { return [] }
            line.append(d)
            guard let end = line.lastIndex(of: 10) else { return [] }
            let text = String(decoding: line[line.startIndex..<end], as: UTF8.self)
            line = Data(line[(end + 1)...])
            return text.components(separatedBy: "\n")
        }
    }

    /// Waits for the end, then kills. Works in a cancelled task too.
    func finish(within d: Duration) async -> (status: Int, output: String) {
        await Task.detached { [self] in
            let clock = ContinuousClock(), end = clock.now + d
            while !ended, clock.now < end { try? await Task.sleep(for: .milliseconds(15)) }
            if !ended { process.terminate() }
            for _ in 0..<40 where !ended { try? await Task.sleep(for: .milliseconds(50)) }
            if !ended { kill(process.processIdentifier, SIGKILL) }
            // A background ssh may keep the pipe open, so do not wait for long.
            for _ in 0..<40 where !lock.withLock({ closed }) { try? await Task.sleep(for: .milliseconds(15)) }
            return lock.withLock {
                (exited ? status : -1, Workshop.clip(head: head, tail: tail, omitted: total - head.count - tail.count))
            }
        }.value
    }
}
