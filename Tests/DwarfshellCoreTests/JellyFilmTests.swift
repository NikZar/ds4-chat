import AppKit
import DS4Link
import Testing
@testable import DwarfshellMac

/// The icons must move as their author made them: icon/jelly-moves.mjs writes down what the
/// original shows while the pointer comes, leaves, comes back and presses twice and leaves.
@MainActor @Suite struct JellyFilmTests {
    struct Moment: Decodable { let frame: Int, moving: Bool, contact: [Double], nodes: [String: [String: String]] }
    static let moments: [String: [Moment]] = {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "JellyMoments.json")
        return (try? JSONDecoder().decode([String: [Moment]].self, from: Data(contentsOf: file))) ?? [:]
    }()

    /// The same events as in the script.
    static func play(_ film: JellyFilm, _ look: (Int, JellyPlayer) -> Void) {
        var events: [(Double, (inout JellyPlayer, Double) -> Void)] = [
            (0, { $0.enter(at: $1) }), (300, { $0.release(at: $1); $0.leave(at: $1) }), (500, { $0.enter(at: $1) }), (900, { $0.press(at: $1) }), (930, { $0.release(at: $1) }),
            (2600, { $0.press(at: $1) }), (3000, { $0.release(at: $1) }), (3400, { $0.leave(at: $1) }),
        ]
        var p = JellyPlayer(film)
        for i in 0...300 {
            let now = Double(i) * 1000 / 60
            p.advance(to: now)
            while let e = events.first, e.0 <= now { e.1(&p, now); events.removeFirst() }
            look(i, p)
        }
    }

    static func matrix(_ s: String?) -> [Double] {
        var m = CGAffineTransform.identity
        for t in (s ?? "").matches(of: /(\w+)\(([^)]*)\)/) {
            let v = t.2.split(whereSeparator: { " ,".contains($0) }).compactMap { Double($0) }
            switch t.1 {
            case "translate": m = m.translatedBy(x: v[0], y: v[1])
            case "scale": m = m.scaledBy(x: v[0], y: v.count > 1 ? v[1] : v[0])
            default:
                let (x, y) = v.count > 2 ? (v[1], v[2]) : (0, 0)
                m = m.translatedBy(x: x, y: y).rotated(by: v[0] * .pi / 180).translatedBy(x: -x, y: -y)
            }
        }
        return [m.a, m.b, m.c, m.d, m.tx, m.ty]
    }
    static func numbers(_ s: String) -> [Double] { s.matches(of: /-?(?:\d+\.?\d*|\.\d+)/).compactMap { Double($0.0.hasPrefix(".") ? "0" + $0.0 : String($0.0)) } }
    static func far(_ a: [Double], _ b: [Double]) -> Double { a.count == b.count ? zip(a, b).map { abs($0 - $1) }.max() ?? 0 : .infinity }

    @Test func movesLikeTheOriginal() throws {
        #expect(Self.moments.count == Jelly.allCases.count)
        for jelly in Jelly.allCases {
            let reel = try #require(JellyReel(jelly), "\(jelly)"), all = try #require(Self.moments["\(jelly)"], "\(jelly)")
            #expect((reel.film.stiffness != nil) == jelly.staysOn, "\(jelly)")
            let expected = Dictionary(uniqueKeysWithValues: all.map { ($0.frame, $0) })
            var move = 0.0, contact = 0.0, opacity = 0.0, ink = 0.0
            Self.play(reel.film) { i, p in
                guard let e = expected[i] else { return }
                #expect(p.isMoving == e.moving, "\(jelly) at \(i)")
                let c = p.contact
                contact = max(contact, Self.far([c.a, c.b, c.c, c.d, c.tx, c.ty], e.contact))
                let looks = reel.looks(p)
                for (n, attributes) in e.nodes {
                    let look = looks[Int(n)!]
                    for (key, value) in attributes {
                        switch key {
                        case "transform": move = max(move, Self.far(Self.matrix(look[key]), Self.numbers(value)))
                        case "opacity": opacity = max(opacity, Self.far(Self.numbers(look[key] ?? "1"), Self.numbers(value)))
                        case "fill", "stroke":
                            let mine = look[key].map { $0 == "white" ? "FFFFFF" : String($0.dropFirst()) } ?? ""
                            ink = max(ink, Self.far(JellyInk(mine[...]).parts, JellyInk(value[...]).parts))
                        default: move = max(move, Self.far(Self.numbers(look[key] ?? "0"), Self.numbers(value)))
                        }
                    }
                }
            }
            if ProcessInfo.processInfo.environment["JELLY"] != nil { print("JELLY \(jelly) move \(move) contact \(contact) opacity \(opacity) ink \(ink)") }
            // The icon is 24 wide: these are less than what a screen can show.
            #expect(contact < 0.001, "\(jelly)")
            #expect(move < 0.05, "\(jelly)")
            #expect(opacity < 0.02, "\(jelly)")
            #expect(ink <= 3, "\(jelly)")
        }
    }

    /// When the movement ends, the usual image comes back: nobody must notice.
    @Test func endsWhereItStarts() throws {
        let side = 96
        func pixels(_ svg: String, _ plain: Bool) -> [UInt8] {
            let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            VectorIcon.draw(svg, in: c, side: Double(side), plain: plain)
            return Array(UnsafeBufferPointer(start: c.data!.assumingMemoryBound(to: UInt8.self), count: side * side * 4))
        }
        for jelly in Jelly.allCases {
            for (color, plain) in [(nil, false), (nil, true), ("339CFF", false)] as [(String?, Bool)] {
                let reel = try #require(JellyReel(jelly, color: color, plain: plain))
                var last = JellyPlayer(reel.film)
                Self.play(reel.film) { last = $1 }
                #expect(last.isAtRest)
                let a = pixels(jelly.drawing(color: color), plain), b = pixels(reel.drawing(last), plain)
                let off = zip(a, b).count { abs(Int($0) - Int($1)) > 40 }
                #expect(Double(off) / Double(a.count) < 0.002, "\(jelly) \(color ?? "") \(plain) \(off)")
            }
        }
    }
}
