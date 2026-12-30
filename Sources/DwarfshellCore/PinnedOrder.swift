import CoreGraphics

/// Where the pinned projects are, in rows of equal tiles.
public struct PinnedLayout: Sendable {
    public static let columns = 4, gap = 7.0, height = 42.0
    public var width: Double
    public init(width: Double) { self.width = width }

    public var tile: Double { max(1, (width - Double(Self.columns - 1) * Self.gap) / Double(Self.columns)) }

    public func center(_ i: Int) -> CGPoint {
        CGPoint(x: Double(i % Self.columns) * (tile + Self.gap) + tile / 2, y: Double(i / Self.columns) * (Self.height + Self.gap) + Self.height / 2)
    }

    /// The place nearest to a point, also outside, among the first `count`.
    public func slot(at p: CGPoint, count: Int) -> Int {
        let column = min(max(Int((p.x + Self.gap / 2) / (tile + Self.gap)), 0), Self.columns - 1)
        let row = max(Int((p.y + Self.gap / 2) / (Self.height + Self.gap)), 0)
        return min(row * Self.columns + column, max(count - 1, 0))
    }
}

extension Array where Element: Equatable {
    /// Moves it there, or adds it. Too far counts as the end.
    public mutating func place(_ e: Element, at i: Int) {
        removeAll { $0 == e }
        insert(e, at: Swift.min(Swift.max(i, 0), count))
    }

    /// The others keep their order.
    public mutating func move(_ e: Element, to i: Int) {
        guard let from = firstIndex(of: e), from != i, indices.contains(i) else { return }
        insert(remove(at: from), at: i)
    }
}
