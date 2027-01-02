import SwiftUI

// What the drawings seen from a corner are made of: that of a project, and that of the memory and the disk.

typealias Spot = (x: Double, y: Double, z: Double)

/// Turns the places of the scene, measured on the ground and in height, into points of the drawing.
struct Iso {
    /// The drawing of a project is made for this size, and grows with the panel.
    static let size = CGSize(width: 300, height: 205)
    let k: Double
    /// Where the back corner of the scene is, on the flat page.
    var back = CGPoint(x: 150, y: 30)

    /// How far the scene is turned around the middle of its plate, seen from above, in radians.
    var turn = 0.0
    var middle = CGPoint(x: 75, y: 75)

    /// The turn after a pull to the side: the front follows the hand, and the width of the drawing is half a turn.
    /// From minus half a turn to half a turn, so that the way back is the short one.
    static func turn(from: Double = 0, pull: Double, width: Double) -> Double { remainder(from - pull / max(1, width) * .pi, 2 * .pi) }
    /// Up to here the names keep the places chosen by hand; and up to here a scene that is let go takes its place again.
    static let byHand = 16 * Double.pi / 180, nearlyHome = 6 * Double.pi / 180

    func point(_ s: Spot) -> CGPoint { flatten(turn == 0 ? s : turned(s)) }
    private func turned(_ s: Spot) -> Spot {
        let x = s.x - middle.x, y = s.y - middle.y
        return (middle.x + x * cos(turn) - y * sin(turn), middle.y + x * sin(turn) + y * cos(turn), s.z)
    }
    /// A place of the page that goes where a spot of the scene goes: for a name beside its part.
    func flat(_ x: Double, _ y: Double, with s: Spot) -> CGPoint {
        let now = point(s), rest = flatten(s)
        return CGPoint(x: x * k + (now.x - rest.x), y: y * k + (now.y - rest.y))
    }
    private func flatten(_ s: Spot) -> CGPoint { CGPoint(x: (back.x + (s.x - s.y) * 0.866) * k, y: (back.y + (s.x + s.y) * 0.5 - s.z) * k) }
    /// A point of the flat page, where the words are.
    func flat(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * k, y: y * k) }
    func shape(_ spots: [Spot]) -> Path { var p = Path(); p.addLines(spots.map(point)); p.closeSubpath(); return p }
    /// Towards who looks, on the ground: how much nearer a step along x, and one along y, takes you.
    private var near: (x: Double, y: Double) { turn == 0 ? (1, 1) : (cos(turn) + sin(turn), cos(turn) - sin(turn)) }
    /// The corners of a box as one sees it: the far one at the bottom, the near one at the top.
    private func facing(_ a: Spot, _ b: Spot) -> (a: Spot, b: Spot, mirrored: Bool) {
        let (x, y) = (near.x >= 0, near.y >= 0)
        return ((x ? a.x : b.x, y ? a.y : b.y, a.z), (x ? b.x : a.x, y ? b.y : a.y, b.z), x != y)
    }
    /// The three sides one sees of a box: left, right, top.
    func sides(_ a: Spot, _ b: Spot) -> [Path] {
        let (a, b, mirrored) = facing(a, b)
        let one = shape([(a.x, b.y, b.z), (b.x, b.y, b.z), (b.x, b.y, a.z), (a.x, b.y, a.z)])
        let other = shape([(b.x, a.y, b.z), (b.x, b.y, b.z), (b.x, b.y, a.z), (b.x, a.y, a.z)])
        return (mirrored ? [other, one] : [one, other]) + [shape([(a.x, a.y, b.z), (b.x, a.y, b.z), (b.x, b.y, b.z), (a.x, b.y, b.z)])]
    }
    /// The two sides at the back of a box and its floor, for a box one can see into.
    func inside(_ a: Spot, _ b: Spot) -> [Path] {
        let (a, b, _) = facing(a, b)
        return [shape([(a.x, a.y, b.z), (a.x, b.y, b.z), (a.x, b.y, a.z), (a.x, a.y, a.z)]),
                shape([(a.x, a.y, b.z), (b.x, a.y, b.z), (b.x, a.y, a.z), (a.x, a.y, a.z)]),
                shape([(a.x, a.y, a.z), (b.x, a.y, a.z), (b.x, b.y, a.z), (a.x, b.y, a.z)])]
    }
    /// The light comes from the left: a side is darker the more it looks to the right.
    var shades: (left: Double, right: Double) {
        guard turn != 0 else { return (0.06, 0.12) }
        // What the two sides in sight look at, across the page: the one along x, and the one along y.
        let x = (near.x >= 0 ? 1 : -1) * near.y, y = -(near.y >= 0 ? 1 : -1) * near.x
        return (0.09 + 0.03 * min(x, y), 0.09 + 0.03 * max(x, y))
    }
    func outline(_ a: Spot, _ b: Spot) -> Path { var p = Path(); for s in sides(a, b) { p.addPath(s) }; return p }
    /// Only the edge of a box against what is behind it, in one line: a dash that runs around it meets no side twice.
    func rim(_ a: Spot, _ b: Spot) -> Path {
        let (a, b, _) = facing(a, b)
        return shape([(a.x, a.y, b.z), (b.x, a.y, b.z), (b.x, a.y, a.z), (b.x, b.y, a.z), (a.x, b.y, a.z), (a.x, b.y, b.z)])
    }

    typealias Box = (a: Spot, b: Spot)
    /// Whether the first box may stand in front of the second. It cannot when it is all behind it, or all under it.
    func mayCover(_ one: Box, _ other: Box) -> Bool {
        let behindX = near.x >= 0 ? one.b.x <= other.a.x : one.a.x >= other.b.x
        let behindY = near.y >= 0 ? one.b.y <= other.a.y : one.a.y >= other.b.y
        return !(behindX || behindY || one.b.z <= other.a.z)
    }
    /// Boxes that do not cut into each other, in the order to draw them: what is behind first.
    func backToFront<ID>(_ boxes: [(id: ID, box: Box)]) -> [ID] {
        var left = boxes, all: [ID] = []
        while !left.isEmpty {
            let i = left.indices.first { i in left.indices.allSatisfy { $0 == i || !mayCover(left[i].box, left[$0].box) } } ?? 0
            all.append(left.remove(at: i).id)
        }
        return all
    }
    func line(_ from: CGPoint, _ to: CGPoint) -> Path { var p = Path(); p.move(to: from); p.addLine(to: to); return p }
}

/// What is drawn for a turn of the scene, drawn again at each step while the scene goes back to its place.
struct Turning<Content: View>: View, @preconcurrency Animatable {
    var turn: Double
    @ViewBuilder let content: (Double) -> Content
    var animatableData: Double {
        get { turn }
        set { turn = newValue }
    }
    var body: some View { content(turn) }
}

/// One side of something. Solid when it is there; a dashed outline when it is off, missing or not known yet.
struct IsoSide: View {
    let path: Path
    var tint = Color.primary.opacity(0.05)
    var shade = 0.0
    var edge = Color.primary.opacity(0.3)
    var isThere = true

    var body: some View {
        ZStack {
            ZStack {
                // What is behind must not show through.
                path.fill(Color(nsColor: .textBackgroundColor))
                path.fill(tint)
                path.fill(Color.black.opacity(shade))
            }
            .opacity(isThere ? 1 : 0)
            path.stroke(edge, style: StrokeStyle(lineWidth: 0.75, lineJoin: .round, dash: isThere ? [] : [3, 3]))
        }
    }
}

struct IsoBlock: View {
    let iso: Iso
    let a: Spot
    let b: Spot
    var tint = Color.primary.opacity(0.05)
    var edge = Color.primary.opacity(0.3)
    var isThere = true

    var body: some View {
        let s = iso.sides(a, b), shades = iso.shades
        ZStack {
            IsoSide(path: s[0], tint: tint, shade: shades.left, edge: edge, isThere: isThere)
            IsoSide(path: s[1], tint: tint, shade: shades.right, edge: edge, isThere: isThere)
            IsoSide(path: s[2], tint: tint, edge: edge, isThere: isThere)
        }
    }
}

/// The name of a part, and what is known about it. A click opens its section, where it has one.
struct PartLabel: View {
    let title: Text
    var detail: Text?
    var detailStyle = AnyShapeStyle(.secondary)
    var alignment = HorizontalAlignment.leading
    var width: Double?
    var lines = 2
    var detailLines = 1
    /// The note of this part is showing.
    var isShown = false
    /// For who does not point: what the note says.
    var hint: Text?
    var over: (Bool) -> Void = { _ in }
    var action: (() -> Void)?

    var body: some View {
        let words = VStack(alignment: alignment, spacing: 0) {
            title.font(.subheadline).foregroundStyle(isShown ? HierarchicalShapeStyle.primary : .secondary)
                .multilineTextAlignment(alignment == .leading ? .leading : .trailing).lineLimit(lines).truncationMode(.middle)
            if let detail { detail.font(.caption.monospacedDigit()).foregroundStyle(detailStyle).lineLimit(detailLines).multilineTextAlignment(alignment == .leading ? .leading : .trailing) }
        }
        .frame(width: width.map { CGFloat($0) }, alignment: alignment == .leading ? .leading : .trailing)
        Group {
            if let action { Button(action: action) { words.contentShape(.rect) }.buttonStyle(.plain) } else { words.contentShape(.rect) }
        }
        .onHover(perform: over).accessibilityHint(hint ?? Text(verbatim: ""))
    }
}

extension View {
    /// The top left corner at a point of the drawing. Nothing moves the other parts.
    func leading(at p: CGPoint) -> some View { fixedSize().offset(x: p.x, y: p.y) }
    /// The top right corner at a point of the drawing.
    func trailing(at p: CGPoint) -> some View { fixedSize().frame(width: p.x, alignment: .trailing).offset(y: p.y) }
}
