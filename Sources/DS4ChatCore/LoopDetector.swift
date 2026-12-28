/// The check ds4-agent runs on token IDs, applied to the UTF-8 reasoning
/// stream: three exact copies of a passage, or a long run of a short cycle.
public struct LoopDetector: Sendable {
    static let minSpan = 384 * 4
    static let maxPeriod = 2048 * 4
    static let stride = 256

    private var bytes: [UInt8] = []
    private var checkedAt = 0

    public init() {}

    /// Returns true once the text ends in a loop.
    public mutating func append(_ text: String) -> Bool {
        bytes.append(contentsOf: text.utf8)
        guard bytes.count - checkedAt >= Self.stride else { return false }
        checkedAt = bytes.count
        return Self.period(bytes) != nil
    }

    static func period(_ v: [UInt8]) -> Int? {
        let n = v.count
        guard n >= minSpan else { return nil }
        return v.withUnsafeBufferPointer { b in
            for p in 1...min(maxPeriod, n / 3) where b[n - 1] == b[n - 1 - p] {
                let start = n - Swift.max(p * 3, minSpan)
                var i = n - 1 - p
                while i >= start, b[i] == b[i + p] { i -= 1 }
                if i < start { return p }
            }
            return nil
        }
    }

    static let note = """
        [Note: a previous attempt at this reply got stuck repeating the same \
        reasoning. Do not repeat yourself: think briefly, then answer.]
        """
}
