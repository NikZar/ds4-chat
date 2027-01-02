import SwiftUI

/// Finds room on the page for the names of the parts, when the scene is turned and the places chosen by hand no longer hold.
/// A name goes at the left or at the right edge, as near as it can to its part, off the other names and, where there is room, off the scene.
struct IsoNames<ID: Hashable> {
    struct Name {
        var id: ID
        var size: CGSize
        /// The first line, the name itself: the line to the part starts at its end.
        var title: Double
        /// The point of its part the line leads to.
        var part: CGPoint
    }
    struct Place: Equatable {
        var frame: CGRect
        var isLeft: Bool
        var title: Double
        /// Where the line to the part starts.
        var lead: CGPoint { CGPoint(x: isLeft ? frame.minX + title + 4 : frame.maxX - title - 4, y: frame.minY + min(8, frame.height / 2)) }
    }
    let page: CGRect
    /// Words that do not move.
    let taken: [CGRect]
    /// The ground of the scene: a name over it is still read, but it is better beside it.
    let ground: Path
    /// What stands on it: a name over this hides something.
    let blocks: [Path]

    func places(for names: [Name]) -> [ID: Place] {
        var done: [ID: Place] = [:]
        // The ones at the edges of the page first: those in the middle have more choice.
        for name in names.sorted(by: { abs($0.part.x - page.midX) > abs($1.part.x - page.midX) }) {
            var best: (cost: Double, place: Place)?
            for isLeft in [true, false] {
                for y in stride(from: page.minY, through: page.maxY - name.size.height, by: 4) {
                    let frame = CGRect(origin: CGPoint(x: isLeft ? page.minX : page.maxX - name.size.width, y: y), size: name.size)
                    let place = Place(frame: frame, isLeft: isLeft, title: name.title)
                    let air = frame.insetBy(dx: -3, dy: -2)
                    if taken.contains(where: air.intersects) || done.values.contains(where: { air.intersects($0.frame) }) { continue }
                    let way = hypot(place.lead.x - name.part.x, place.lead.y - name.part.y)
                    let crossed = done.contains { id, other in crosses(place.lead, name.part, other.lead, names.first { $0.id == id }!.part) }
                    let cost = way + covered(frame) + (crossed ? 80 : 0)
                    if cost < best?.cost ?? .infinity { best = (cost, place) }
                }
            }
            if let best { done[name.id] = best.place }
        }
        return done
    }

    private func covered(_ r: CGRect) -> Double {
        var cost = 0.0
        for i in 0..<5 {
            for j in 0..<3 {
                let p = CGPoint(x: r.minX + r.width * Double(i) / 4, y: r.minY + r.height * Double(j) / 2)
                if blocks.contains(where: { $0.contains(p) }) { cost += 30 } else if ground.contains(p) { cost += 6 }
            }
        }
        return cost
    }

    private func crosses(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> Bool { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) > 0 }
        return side(a, b, c) != side(a, b, d) && side(c, d, a) != side(c, d, b)
    }
}
