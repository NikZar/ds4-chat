import Foundation
import Testing
@testable import DwarfshellCore

/// Texts kept beside the tests, in `Tests/Pinned`: what the app must go on writing
/// exactly as it does, because a model, a saved chat or an older version reads it.
///
/// When one of them changes on purpose, `DWARFSHELL_PIN=1 swift test` writes the
/// files again: read the difference before keeping it. The two in `saved` are never
/// written again, because they stand for what is already on somebody's disk.
enum Pinned {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardized
    static let folder = root.appending(path: "Tests/Pinned")

    static func text(_ name: String) throws -> String { try String(contentsOf: folder.appending(path: name), encoding: .utf8) }
    static func data(_ name: String) throws -> Data { try Data(contentsOf: folder.appending(path: name)) }

    /// Fails with the first line that is not the same.
    static func check(_ now: String, _ name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let file = folder.appending(path: name)
        if ProcessInfo.processInfo.environment["DWARFSHELL_PIN"] != nil {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(now.utf8).write(to: file)
            return
        }
        let kept = try String(contentsOf: file, encoding: .utf8)
        guard kept != now else { return }
        let a = kept.components(separatedBy: "\n"), b = now.components(separatedBy: "\n")
        let i = zip(a, b).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(a.count, b.count)
        Issue.record("Tests/Pinned/\(name) is no longer what the app writes. Line \(i + 1):\n  kept: \(i < a.count ? a[i] : "<the end>")\n  now:  \(i < b.count ? b[i] : "<the end>")",
                     sourceLocation: sourceLocation)
    }

    /// How every call of a chat ended, with the words the model read: what the engine decides, and nothing of the reply.
    /// Ports and times, which change at every run, are left out.
    static func results(_ c: Conversation?) -> String {
        var s = ""
        for m in c?.messages ?? [] {
            if let r = m.record {
                var flags = "\(r.outcome.rawValue)" + (r.exitCode.map { " exit \($0)" } ?? "")
                if r.session != nil { flags += " session" }
                if r.door != nil { flags += " door" }
                if r.runID != nil { flags += " ran" }
                if r.seconds != nil { flags += " timed" }
                if let u = r.unanswered { flags += " unanswered \(u.joined(separator: ","))" }
                if r.skippedForCorrection == true { flags += " corrected" }
                s += "call: \(r.command)\n  \(flags)\n" + m.text.split(separator: "\n", omittingEmptySubsequences: false).map { "  | \($0)\n" }.joined()
            } else if m.role == .assistant, m.error != nil || m.interrupted {
                s += "reply: " + (m.interrupted ? "stopped by the user" : "error: \(m.error ?? "")") + "\n"
            } else if m.role == .user { s += "user\n" }
        }
        return s.replacing(/127\.0\.0\.1:\d+/, with: "127.0.0.1:PORT").replacing(/localhost:\d+/, with: "localhost:PORT")
    }

    /// JSON with its keys in order, one value for each line.
    static func tidy(_ value: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), as: UTF8.self) + "\n"
    }

    /// The names of the properties that none of the values has: a fixture that leaves
    /// one out would not notice when it stops being read.
    static func unset(_ values: [Any]) -> [String] {
        var all: [String] = [], set: Set<String> = []
        for v in values {
            for c in Mirror(reflecting: v).children {
                guard let l = c.label else { continue }
                if !all.contains(l) { all.append(l) }
                let m = Mirror(reflecting: c.value)
                if m.displayStyle != .optional || !m.children.isEmpty { set.insert(l) }
            }
        }
        return all.filter { !set.contains($0) }
    }
}
