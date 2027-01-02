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

    func point(_ s: Spot) -> CGPoint { CGPoint(x: (back.x + (s.x - s.y) * 0.866) * k, y: (back.y + (s.x + s.y) * 0.5 - s.z) * k) }
    /// A point of the flat page, where the words are.
    func flat(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * k, y: y * k) }
    func shape(_ spots: [Spot]) -> Path { var p = Path(); p.addLines(spots.map(point)); p.closeSubpath(); return p }
    /// The three sides one sees of a box: left, right, top.
    func sides(_ a: Spot, _ b: Spot) -> [Path] {
        [shape([(a.x, b.y, b.z), (b.x, b.y, b.z), (b.x, b.y, a.z), (a.x, b.y, a.z)]),
         shape([(b.x, a.y, b.z), (b.x, b.y, b.z), (b.x, b.y, a.z), (b.x, a.y, a.z)]),
         shape([(a.x, a.y, b.z), (b.x, a.y, b.z), (b.x, b.y, b.z), (a.x, b.y, b.z)])]
    }
    func outline(_ a: Spot, _ b: Spot) -> Path { var p = Path(); for s in sides(a, b) { p.addPath(s) }; return p }
    /// Only the edge of a box against what is behind it, in one line: a dash that runs around it meets no side twice.
    func rim(_ a: Spot, _ b: Spot) -> Path {
        shape([(a.x, a.y, b.z), (b.x, a.y, b.z), (b.x, a.y, a.z), (b.x, b.y, a.z), (a.x, b.y, a.z), (a.x, b.y, b.z)])
    }
    func line(_ from: CGPoint, _ to: CGPoint) -> Path { var p = Path(); p.move(to: from); p.addLine(to: to); return p }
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
        let s = iso.sides(a, b)
        ZStack {
            IsoSide(path: s[0], tint: tint, shade: 0.06, edge: edge, isThere: isThere)
            IsoSide(path: s[1], tint: tint, shade: 0.12, edge: edge, isThere: isThere)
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
