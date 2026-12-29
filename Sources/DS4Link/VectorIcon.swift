import CoreGraphics
import Foundation

/// Draws the app's icons where the system cannot read SVG data. It knows only
/// what those icons use: groups, rectangles, circles and paths, on a square
/// from -12 to 12.
public enum VectorIcon {
    /// `plain` is one dark shape: the white details become holes, so that any
    /// colour can take its place. `side` is in points of the context, y going down.
    public static func draw(_ svg: String, in c: CGContext, side: Double, plain: Bool = false) {
        let p = XMLParser(data: Data("<svg>\(svg)</svg>".utf8)), pen = Pen(c, plain)
        c.saveGState()
        c.scaleBy(x: side / 24, y: side / 24)
        c.translateBy(x: 12, y: 12)
        p.delegate = pen
        p.parse()
        c.restoreGState()
    }

    private final class Pen: NSObject, XMLParserDelegate {
        let c: CGContext, plain: Bool
        var fills: [String] = ["#000000"], layers: [Bool] = []
        init(_ c: CGContext, _ plain: Bool) { self.c = c; self.plain = plain }

        func parser(_: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            func n(_ k: String) -> Double { a[k].flatMap(Double.init) ?? 0 }
            c.saveGState()
            if let t = a["transform"] { VectorIcon.transform(t, c) }
            let opacity = a["opacity"].flatMap(Double.init) ?? 1, fill = a["fill"] ?? fills.last!
            fills.append(fill)
            layers.append(opacity < 1)
            if opacity < 1 { c.setAlpha(opacity); c.beginTransparencyLayer(auxiliaryInfo: nil) }
            let path: CGPath
            switch name {
            case "rect":
                let r = CGRect(x: n("x"), y: n("y"), width: n("width"), height: n("height")), radius = min(n("rx"), r.width / 2)
                path = CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: min(n("rx"), r.height / 2), transform: nil)
            case "circle": path = CGPath(ellipseIn: CGRect(x: n("cx") - n("r"), y: n("cy") - n("r"), width: 2 * n("r"), height: 2 * n("r")), transform: nil)
            case "path": path = VectorIcon.path(a["d"] ?? "")
            default: return
            }
            if let f = paint(fill) { c.setFillColor(f); c.addPath(path); c.fillPath() }
            if let s = a["stroke"].flatMap(paint) {
                c.setStrokeColor(s); c.setLineWidth(n("stroke-width"))
                c.setLineCap(a["stroke-linecap"] == "round" ? .round : .butt); c.setLineJoin(a["stroke-linejoin"] == "round" ? .round : .miter)
                c.addPath(path); c.strokePath()
            }
        }

        func parser(_: XMLParser, didEndElement _: String, namespaceURI: String?, qualifiedName: String?) {
            fills.removeLast()
            if layers.removeLast() { c.endTransparencyLayer() }
            c.restoreGState()
        }

        private func paint(_ s: String) -> CGColor? {
            if s == "none" { return nil }
            let white = s == "white" || s.uppercased() == "#FFFFFF"
            if plain { c.setBlendMode(white ? .clear : .normal); return CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1) }
            guard !white, let v = Int(s.dropFirst(), radix: 16) else { return CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1) }
            return CGColor(srgbRed: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: 1)
        }
    }

    private static func transform(_ s: String, _ c: CGContext) {
        for m in s.matches(of: /(rotate|scale|translate)\(([^)]*)\)/) {
            var r = Reader(String(m.2)), v: [Double] = []
            while let x = r.number() { v.append(x) }
            guard let x = v.first else { continue }
            switch m.1 {
            case "translate": c.translateBy(x: x, y: v.count > 1 ? v[1] : 0)
            case "scale": c.scaleBy(x: x, y: v.count > 1 ? v[1] : x)
            default:
                let (px, py) = v.count > 2 ? (v[1], v[2]) : (0, 0)
                c.translateBy(x: px, y: py); c.rotate(by: x * .pi / 180); c.translateBy(x: -px, y: -py)
            }
        }
    }

    private struct Reader {
        let s: [UInt8]
        var i = 0
        init(_ t: String) { s = Array(t.utf8) }
        mutating func skip() { while i < s.count, s[i] == 32 || s[i] == 44 || s[i] == 10 { i += 1 } }
        mutating func command() -> Character? {
            skip()
            guard i < s.count, s[i] >= 65 else { return nil }
            defer { i += 1 }
            return Character(UnicodeScalar(s[i]))
        }
        /// Numbers may touch: "1.5.5-2" is three.
        mutating func number() -> Double? {
            skip()
            let start = i
            var dot = false
            if i < s.count, s[i] == 45 || s[i] == 43 { i += 1 }
            while i < s.count, (48...57).contains(s[i]) || (s[i] == 46 && !dot) { if s[i] == 46 { dot = true }; i += 1 }
            guard let v = Double(String(decoding: s[start..<i], as: UTF8.self)) else { i = start; return nil }
            return v
        }
        mutating func flag() -> Bool { skip(); defer { i += 1 }; return i < s.count && s[i] == 49 }
    }

    static func path(_ d: String) -> CGPath {
        let p = CGMutablePath()
        var r = Reader(d), at = CGPoint.zero, start = CGPoint.zero, last: Character = "M", control = CGPoint.zero
        func mirrored(_ kinds: String) -> CGPoint { kinds.contains(last) ? CGPoint(x: 2 * at.x - control.x, y: 2 * at.y - control.y) : at }
        while true {
            r.skip()
            guard r.i < r.s.count else { return p }
            let before = r.i
            // Without a letter the last one goes on; after a move, as a line.
            let c = r.command() ?? (last == "M" ? "L" : last == "m" ? "l" : last)
            let rel = c.isLowercase, o = rel ? at : .zero
            func x() -> Double { o.x + (r.number() ?? 0) }
            func y() -> Double { o.y + (r.number() ?? 0) }
            func point() -> CGPoint { let a = x(); return CGPoint(x: a, y: y()) }
            switch c.uppercased() {
            case "M": at = point(); start = at; p.move(to: at)
            case "L": at = point(); p.addLine(to: at)
            case "H": at.x = x(); p.addLine(to: at)
            case "V": at.y = y(); p.addLine(to: at)
            case "Q": control = point(); at = point(); p.addQuadCurve(to: at, control: control)
            case "T": control = mirrored("QqTt"); at = point(); p.addQuadCurve(to: at, control: control)
            case "C": let a = point(); control = point(); at = point(); p.addCurve(to: at, control1: a, control2: control)
            case "S": let a = mirrored("CcSs"); control = point(); at = point(); p.addCurve(to: at, control1: a, control2: control)
            case "A":
                let radius = r.number() ?? 0, _ = r.number(), _ = r.number(), large = r.flag(), sweep = r.flag(), to = point()
                arc(p, from: at, to: to, radius: radius, large: large, sweep: sweep)
                at = to
            case "Z": p.closeSubpath(); at = start
            default: return p
            }
            last = c
            // Something unreadable must not go on for ever.
            if r.i == before { return p }
        }
    }

    /// Only round ones: the icons have no others.
    private static func arc(_ p: CGMutablePath, from a: CGPoint, to b: CGPoint, radius: Double, large: Bool, sweep: Bool) {
        let dx = b.x - a.x, dy = b.y - a.y, half = hypot(dx, dy) / 2
        guard half > 0, radius > 0 else { p.addLine(to: b); return }
        let r = max(radius, half), h = (r * r - half * half).squareRoot() * (large == sweep ? -1 : 1)
        let m = CGPoint(x: (a.x + b.x) / 2 - dy / (2 * half) * h, y: (a.y + b.y) / 2 + dx / (2 * half) * h)
        p.addArc(center: m, radius: r, startAngle: atan2(a.y - m.y, a.x - m.x), endAngle: atan2(b.y - m.y, b.x - m.x), clockwise: !sweep)
    }
}
