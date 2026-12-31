import Foundation
import Synchronization

/// What the head of a model's file says that decides how ds4 must be started. It holds for any file,
/// also for one that the app does not know.
public struct ModelFacts: Sendable, Equatable {
    /// The model carries the weights that guess the next words, and ds4 can use them. With "--mtp" and
    /// a model without, ds4 refuses to start.
    public var guessesAhead = false
    /// Tables that ds4 always reads from the disk, never kept in memory.
    public var onDisk = 0

    /// The families whose built-in guessing ds4 can use. DeepSeek files name it too, but ds4 refuses it there.
    static let guessing: Set<String> = ["glm-dsa", "glm5-next", "qwen4exp", "mistral5"]
    /// The tables left on the disk, with the bytes of each of their values.
    static let tables: [String: [String: Int]] = [
        "qwen4exp": ["per_layer_token_embd.weight": 2],
        "deepseek41": ["blk.1.engram_embd.weight": 1, "blk.14.engram_embd.weight": 1],
    ]

    private static let seen = Mutex<[String: ModelFacts]>([:])

    /// Reads a file once: its head is a few megabytes, and the settings ask often.
    public static func of(_ file: URL) -> ModelFacts {
        let key = "\(file.path) \(ModelDownloader.size(file))"
        if let f = seen.withLock({ $0[key] }) { return f }
        let f = (try? Data(contentsOf: file, options: .alwaysMapped)).flatMap { $0.withUnsafeBytes { read($0) } } ?? ModelFacts()
        seen.withLock { $0[key] = f }
        return f
    }

    /// Nil when it is not the head of a model.
    static func read(_ b: UnsafeRawBufferPointer) -> ModelFacts? {
        var r = Reader(b: b)
        guard r.number(4) == 0x4655_4747, r.number(4) != nil, let tensors = r.number(8), let values = r.number(8) else { return nil }
        var family = "", guesses = false, facts = ModelFacts()
        for _ in 0..<values {
            guard let name = r.text(), let kind = r.number(4) else { return nil }
            if name == "general.architecture", kind == 8 {
                guard let t = r.text() else { return nil }
                family = t
            } else if name.hasSuffix(".nextn_predict_layers"), kind == 4 {
                guard let n = r.number(4) else { return nil }
                guesses = n > 0
            } else if !r.skip(kind) { return nil }
        }
        facts.guessesAhead = guesses && guessing.contains(family)
        guard let tables = tables[family] else { return facts }
        for _ in 0..<tensors {
            guard let name = r.text(), let sides = r.number(4), sides <= 8 else { return nil }
            var count = 1
            for _ in 0..<sides {
                guard let n = r.number(8) else { return nil }
                let (product, over) = count.multipliedReportingOverflow(by: n)
                guard !over else { return nil }
                count = product
            }
            guard r.number(4) != nil, r.number(8) != nil else { return nil }
            if let bytes = tables[name] {
                let (size, over) = count.multipliedReportingOverflow(by: bytes)
                guard !over, size <= b.count, facts.onDisk <= b.count - size else { return nil }
                facts.onDisk += size
            }
        }
        return facts
    }

    /// Never past the end, whatever the file says.
    private struct Reader {
        let b: UnsafeRawBufferPointer
        var at = 0

        mutating func number(_ bytes: Int) -> Int? {
            guard b.count - at >= bytes else { return nil }
            defer { at += bytes }
            return bytes == 4 ? Int(b.loadUnaligned(fromByteOffset: at, as: UInt32.self)) : Int(exactly: b.loadUnaligned(fromByteOffset: at, as: UInt64.self))
        }

        mutating func jump(_ bytes: Int) -> Bool {
            guard bytes <= b.count - at else { return false }
            at += bytes
            return true
        }

        mutating func text() -> String? {
            guard let n = number(8), n <= b.count - at else { return nil }
            defer { at += n }
            return String(decoding: b[at..<at + n], as: UTF8.self)
        }

        private static func width(_ kind: Int) -> Int? {
            switch kind {
            case 0, 1, 7: 1
            case 2, 3: 2
            case 4, 5, 6: 4
            case 10, 11, 12: 8
            default: nil
            }
        }

        mutating func skip(_ kind: Int) -> Bool {
            if kind == 8 { return number(8).map { jump($0) } ?? false }
            if kind == 9 {
                guard let of = number(4), let count = number(8) else { return false }
                if of == 8 {
                    for _ in 0..<count { guard let n = number(8), jump(n) else { return false } }
                    return true
                }
                guard let w = Self.width(of) else { return false }
                let (size, over) = count.multipliedReportingOverflow(by: w)
                return !over && jump(size)
            }
            return Self.width(kind).map { jump($0) } ?? false
        }
    }
}
