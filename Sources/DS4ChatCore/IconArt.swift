import CoreGraphics
import Foundation

/// The icon at one moment. Every value runs from 0 to 1, so that states can
/// blend into each other.
public struct IconPose: Equatable, Sendable {
    /// Cold, red, orange, warm white: the inner fire.
    public var heat = 0.0
    /// The outer fire, and the inner one turning white-blue.
    public var blue = 0.0
    public var outerMotion = 0.0, innerMotion = 0.0
    public var light = 0.0, breath = 0.0
    public var lightIsWaiting = false

    /// Where loading stops: only a model in memory makes the fire white.
    static let loadingHeat = 0.67

    public init() {}

    /// The pose a state settles in.
    public init(_ s: IconState) {
        heat = s.fire == .off ? 0 : s.fire == .loading ? Self.loadingHeat : 1
        blue = s.fire == .inference ? 1 : 0
        outerMotion = blue
        innerMotion = switch s.fire { case .inference: 1; case .command: 0.9; case .loading: 0.35; case .off, .ready: 0 }
        light = s.light == .off ? 0 : 1
        breath = s.light == .waiting ? 1 : 0
        lightIsWaiting = s.light == .waiting
    }

    /// Whether the icon keeps moving once it has settled.
    public var moves: Bool { outerMotion > 0 || innerMotion > 0 || breath > 0 }

    /// The same colours, at rest.
    public var still: IconPose {
        var p = self
        p.outerMotion = 0; p.innerMotion = 0; p.breath = 0
        return p
    }

    public mutating func advance(to state: IconState, by dt: Double) {
        let to = IconPose(state)
        func go(_ v: inout Double, _ target: Double, _ seconds: Double) {
            let d = dt / seconds
            v = abs(target - v) <= d ? target : v + (target > v ? d : -d)
        }
        if state.fire == .loading, heat <= to.heat {
            // Nobody knows how long loading takes: get slower, never arrive early.
            heat = to.heat - heat < 0.005 ? to.heat : heat + (to.heat - heat) * (1 - exp(-dt / 4))
        } else { go(&heat, to.heat, to.heat > heat ? 2.5 : 0.9) }
        go(&blue, to.blue, to.blue > blue ? 0.9 : 1.5)
        go(&outerMotion, to.outerMotion, 1)
        go(&innerMotion, to.innerMotion, 1)
        go(&breath, to.breath, 1)
        // One light goes out before the other comes on.
        if to.light > 0, to.lightIsWaiting != lightIsWaiting, light > 0 { go(&light, 0, 0.4) }
        else {
            if to.light > 0 { lightIsWaiting = to.lightIsWaiting }
            go(&light, to.light, 0.8)
        }
    }

    /// The light's colour is not part of it: without light it does not show.
    public func hasReached(_ state: IconState) -> Bool {
        var to = IconPose(state)
        if to.light == 0 { to.lightIsWaiting = lightIsWaiting }
        return self == to
    }
}

/// Draws the icon: a monolith in front of two fires, after the logo of ds4.
public struct IconArt {
    /// The icon in its grid of 1024 points: a square of 824 with round corners.
    public static let grid = 1024.0
    /// Seconds of one breath of the light.
    public static let breath = 3.4
    public static let square = CGRect(x: 100, y: 100, width: 824, height: 824)

    struct Tone {
        var r, g, b: Double
        init(_ hex: Int) { r = Double(hex >> 16 & 255) / 255; g = Double(hex >> 8 & 255) / 255; b = Double(hex & 255) / 255 }
        func mixed(_ o: Tone, _ t: Double) -> Tone {
            var c = self
            c.r += (o.r - r) * t; c.g += (o.g - g) * t; c.b += (o.b - b) * t
            return c
        }
        func cg(_ alpha: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }
    }

    struct Theme { let ground, outer, inner, floor, side: Tone; let line: Tone?; let halo: Double }
    static let bright = Theme(ground: Tone(0xFFFFFF), outer: Tone(0x161616), inner: Tone(0x4A4A4A), floor: Tone(0x161616),
                              side: Tone(0xBFBFBF), line: Tone(0x161616), halo: 0.75)
    static let dark = Theme(ground: Tone(0x1C1C1E), outer: Tone(0x55555A), inner: Tone(0x7C7C82), floor: Tone(0x343437),
                            side: Tone(0xA6A6AB), line: nil, halo: 0.6)
    static let white = Tone(0xFFFFFF), red = Tone(0xD93A26), orange = Tone(0xFF8A3D), warm = Tone(0xFFE08F)
    static let hot = Tone(0xDDF3FF), blue = Tone(0x339CFF)

    /// Core, body and side of the lit monolith.
    static func light(waiting: Bool) -> (Tone, Tone, Tone) {
        waiting ? (Tone(0xFFF4E6), Tone(0xFFC48F), Tone(0xFFA866)) : (Tone(0xF1FFF7), Tone(0xA6EBC7), Tone(0x7FD9AC))
    }

    static func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }

    static func innerFire(_ p: IconPose, _ t: Theme) -> Tone {
        let steps = [t.inner, red, orange, warm], at = p.heat * 3, i = min(2, Int(at))
        return steps[i].mixed(steps[i + 1], at - Double(i)).mixed(hot, ease(p.blue))
    }

    /// Fills `size` × `size` points of a context whose y axis points down.
    /// `rounded: false` fills the whole square, for an icon that macOS cuts out.
    public static func draw(_ p: IconPose, time: Double, dark isDark: Bool, size: Double, rounded: Bool = true, in c: CGContext) {
        let t = isDark ? dark : bright
        c.saveGState()
        defer { c.restoreGState() }
        if rounded {
            c.scaleBy(x: size / grid, y: size / grid)
            c.addPath(CGPath(roundedRect: square, cornerWidth: 190, cornerHeight: 190, transform: nil))
            c.clip()
        } else {
            c.scaleBy(x: size / square.width, y: size / square.width)
            c.translateBy(x: -square.minX, y: -square.minY)
        }
        c.setLineJoin(.round)
        c.setFillColor(t.ground.cg())
        c.fill(square)

        let lit = ease(p.light) * (1 - p.breath * (0.2 + 0.2 * cos(time * 2 * .pi / breath)))
        let (core, body, edge) = light(waiting: p.lightIsWaiting), b = ease(p.blue)
        if lit > 0 {
            let at = CGPoint(x: 512, y: 500)
            c.drawRadialGradient(gradient([(0, body.cg(0.95 * lit)), (0.35, body.cg(t.halo * lit)), (1, body.cg(0))]),
                                 startCenter: at, startRadius: 0, endCenter: at, endRadius: 200 + 230 * ease(p.light), options: [])
        }

        let outer = flames(radius: 272 + 28 * b, height: 76 + 36 * b, count: 9, lean: 9 + 3 * b, motion: p.outerMotion * b, phase: 0, time: time)
        // Once it has climbed all the way, one colour is enough, and much cheaper.
        paint(outer, b == 1 ? blue : t.outer, 26, c)
        if b > 0, b < 1 {
            // The blue climbs from the floor.
            let y = 850 - 600 * b
            c.saveGState()
            c.addPath(outer.union(outer.copy(strokingWithWidth: 26, lineCap: .butt, lineJoin: .round, miterLimit: 10)))
            c.clip()
            c.drawLinearGradient(gradient([(0, blue.cg(0)), (1, blue.cg())]), start: CGPoint(x: 0, y: y - 170), end: CGPoint(x: 0, y: y),
                                 options: .drawsAfterEndLocation)
            c.restoreGState()
        }
        paint(flames(radius: 208 + 10 * b, height: 66 + 24 * b, count: 7, lean: 9 + 3 * b, motion: p.innerMotion, phase: 1.3, time: time),
              innerFire(p, t), 18, c)

        if let line = t.line { paint(polygon([(393, 297), (469.5, 235), (633, 275), (647, 782), (379, 782)]), line, 76, c) }
        paint(polygon([(393, 297), (469.5, 235), (469.5, 782), (379, 782)]), t.side.mixed(edge, lit), 36, c)
        c.saveGState()
        c.addPath(front)
        c.clip()
        let far = white.mixed(body, lit).cg()
        c.drawLinearGradient(gradient([(0, far), (0.55, white.mixed(core, lit).cg()), (1, far)]),
                             start: CGPoint(x: 0, y: 235), end: CGPoint(x: 0, y: 790), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()

        c.setFillColor(t.floor.cg())
        c.fill(CGRect(x: 100, y: 800, width: 824, height: 130))
        guard lit > 0 else { return }
        c.clip(to: CGRect(x: 100, y: 800, width: 824, height: 124))
        c.saveGState()
        c.translateBy(x: 512, y: 800)
        c.scaleBy(x: 330, y: 105)
        c.drawRadialGradient(gradient([(0, body.cg(0.7 * lit)), (1, body.cg(0))]), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        c.restoreGState()
        for (shape, tone) in [([(451.0, 800.0), (665, 800), (674, 924), (451, 924)], body), ([(361, 800), (451, 800), (451, 924), (352, 924)], edge)] {
            c.saveGState()
            c.addPath(polygon(shape))
            c.clip()
            c.drawLinearGradient(gradient([(0, tone.cg(0.85 * lit)), (0.9, tone.cg(0))]), start: CGPoint(x: 0, y: 800), end: CGPoint(x: 0, y: 924), options: [])
            c.restoreGState()
        }
    }

    /// With its round border: filling and stroking apart would cancel out where they overlap.
    /// Never changed, so safe to share.
    nonisolated(unsafe) private static let front: CGPath = {
        let p = polygon([(469.5, 235), (633, 275), (647, 782), (469.5, 782)])
        return p.union(p.copy(strokingWithWidth: 36, lineCap: .butt, lineJoin: .round, miterLimit: 10))
    }()

    /// Tongues around a half circle that stands on the floor.
    private static func flames(radius: Double, height: Double, count: Int, lean: Double, motion: Double, phase: Double, time: Double) -> CGPath {
        func at(_ degrees: Double, _ q: Double) -> CGPoint {
            CGPoint(x: 512 + q * cos(degrees * .pi / 180), y: 800 - q * sin(degrees * .pi / 180))
        }
        let path = CGMutablePath(), step = 180 / Double(count)
        path.move(to: at(0, radius))
        for i in 0..<count {
            let n = Double(i), start = n * step, middle = start + step / 2, right = middle < 90
            let sway = sin(time * 3.1 + n * 2.4 + phase) * 0.6 + sin(time * 5.3 + n * 1.3 + phase) * 0.4
            let h = height * (i % 2 == 1 ? 1.18 : 0.82) * (1 + 0.24 * motion * sway)
            let l = lean + 5 * motion * sin(time * 2.6 + n * 1.7 + phase)
            path.addQuadCurve(to: at(middle + (right ? l : -l), radius + h),
                              control: at(middle - step * (right ? 0.46 : 0.02), radius + h * (right ? 0.7 : 0.3)))
            path.addQuadCurve(to: at(start + step, radius),
                              control: at(middle + step * (right ? 0.02 : 0.46), radius + h * (right ? 0.3 : 0.7)))
        }
        path.closeSubpath()
        return path
    }

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func polygon(_ points: [(Double, Double)]) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        p.closeSubpath()
        return p
    }

    private static func paint(_ path: CGPath, _ tone: Tone, _ width: Double, _ c: CGContext) {
        c.setFillColor(tone.cg()); c.setStrokeColor(tone.cg()); c.setLineWidth(width)
        c.addPath(path)
        c.drawPath(using: .fillStroke)
    }

    private static func gradient(_ stops: [(Double, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) })!
    }

    public static func image(_ p: IconPose, time: Double = 0, dark: Bool, pixels: Int, rounded: Bool = true) -> CGImage? {
        guard let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.translateBy(x: 0, y: Double(pixels))
        c.scaleBy(x: 1, y: -1)
        draw(p, time: time, dark: dark, size: Double(pixels), rounded: rounded, in: c)
        return c.makeImage()
    }
}
