import DS4Link
import SwiftUI

/// The movement of an icon as its author made it, recorded by icon/jelly-moves.mjs.
struct JellyFilm: Decodable, Sendable {
    /// Numbers inside an attribute, such as those of a path: each "~" of the text is one.
    struct Shape: Decodable { let text: String; let values: [[Double]] }
    struct Part: Decodable { let node: Int; let move: [[Double]]?; let opacity: [Double]?; let shape: [String: Shape]? }
    /// Colours of some parts, with one for each step or one for all: at rest, and at the height of the hint of dark.
    struct Paint: Decodable { let from: String; let to: String; let fill: [Int]?; let stroke: [Int]? }
    /// How long it lasts, and when the hint of dark goes away.
    let ms: Double, fade: Double
    /// How the icon gives under a click: one or the other.
    let material: [Double]?, weight: Double?
    /// Only for an icon that stays on while the pointer is over it: see JellySwitch.
    let stiffness: Double?
    /// The drawing, where it has parts that at rest do not show.
    let drawing: String?
    let parts: [Part], paints: [Paint]

    @MainActor private static var made: [Jelly: JellyFilm] = [:]
    /// Read once, when the icon moves for the first time.
    @MainActor static func of(_ jelly: Jelly) -> JellyFilm? {
        if let f = made[jelly] { return f }
        let film = try? JSONDecoder().decode(JellyFilm.self, from: Data(jelly.moves.utf8))
        made[jelly] = film
        return film
    }

    /// The value between the two steps around `t`, from 0 to 1.
    static func value(_ track: [Double], _ t: Double) -> Double {
        guard track.count > 1 else { return track.first ?? 0 }
        let at = min(max(t, 0), 1) * Double(track.count - 1), i = min(Int(at), track.count - 2)
        return track[i] + (track[i + 1] - track[i]) * (at - Double(i))
    }
}

/// A colour as three numbers from 0 to 255.
struct JellyInk: Equatable {
    var parts: [Double]
    init(_ hex: Substring) { let v = Int(hex, radix: 16) ?? 0; parts = [v >> 16, v >> 8 & 255, v & 255].map(Double.init) }
    func mixed(_ other: JellyInk, _ k: Double) -> JellyInk { var c = self; c.parts = zip(parts, other.parts).map { $0 + ($1 - $0) * k }; return c }
    var hex: String { parts.reduce("") { $0 + String(format: "%02X", Int($1.rounded())) } }

    static func track(_ s: String) -> [JellyInk] { s.split(separator: " ").map(JellyInk.init) }
    static func value(_ track: [JellyInk], _ t: Double) -> JellyInk {
        guard track.count > 1 else { return track[0] }
        let at = min(max(t, 0), 1) * Double(track.count - 1), i = min(Int(at), track.count - 2)
        return track[i].mixed(track[i + 1], at - Double(i))
    }
}

/// Where the movement is, moment by moment. The numbers are those of Jelly: "contact" is
/// a spring that the mouse button pushes, apart from the movement of the parts.
struct JellyPlayer {
    let film: JellyFilm
    private var position = 1.0
    /// What is on the screen: where the movement is, and how much darker the colour. A new movement shows from the next moment.
    private(set) var shown = 1.0
    private(set) var shade = 0.0
    private(set) var pressure = 0.0
    private(set) var tail = 0.0
    private var velocity = 0.0, tailV = 0.0, rate = 1.0, age = Double.infinity
    private var isDown = false, again = false
    /// For an icon that stays on: two springs, one after the other, from 0 to 1.
    private var isOn = false, leadV = 0.0, followV = 0.0
    private(set) var lead = 0.0
    private(set) var follow = 0.0
    /// In milliseconds, like all the times here.
    private var until = 0.0, clock = 0.0
    private(set) var isMoving = false

    init(_ film: JellyFilm) { self.film = film }

    /// Still pressed, or still on, is not moving, but it is not at rest either.
    var isAtRest: Bool { !isMoving && !isDown && !isOn }

    mutating func leave(at now: Double) { if film.stiffness != nil, isOn { isOn = false; start(now) } }

    mutating func enter(at now: Double) {
        if film.stiffness != nil {
            if !isOn { isOn = true; if position == 1 { position = 0 }; start(now) }
            return
        }
        if position == 1 { position = 0; rate = 1; age = 0 }
        else if position > 0.1 {
            // Hurries to the end, and starts over.
            again = true
            if age > film.fade { age = 255 * (1 - Self.clamp((age - film.fade) / 510)) }
        }
        start(now)
    }

    mutating func press(at now: Double) { isDown = true; until = now + (film.material.map { $0.count > 4 ? $0[4] : 78 } ?? 68); start(now) }
    mutating func release(at now: Double) { if isDown { isDown = false; start(now) } }

    private mutating func start(_ now: Double) { if !isMoving { isMoving = true; clock = now } }

    mutating func advance(to now: Double) {
        guard isMoving, now > clock else { return }
        let dt = min(0.05, max(1e-4, (now - clock) / 1000)), m = film.material
        clock = now
        age += 1000 * dt
        if again { age = min(age, film.fade) }
        let pushing = isDown || now < until, target = pushing ? 1.0 : 0
        for _ in 0..<8 {
            let h = dt / 8, force: Double, drag: Double
            if let m, m.count > 2 { force = pushing ? 846 : m[2]; drag = pushing ? 48 : 1.13 * force.squareRoot() }
            else if m != nil { force = pushing ? 1300 : 448; drag = pushing ? 60 : 23.5 }
            else { force = pushing ? 1700 : 690; drag = pushing ? 69 : 26 }
            velocity += ((target - pressure) * force - velocity * drag) * h
            pressure += velocity * h
            if m != nil { tailV += (720 * (pressure - tail) - 37 * tailV) * h; tail += h * tailV }
            if let stiffness = film.stiffness {
                let k = stiffness * (isOn ? 1 : 1.12)
                leadV += (((isOn ? 1 : 0) - lead) * k - 1.54 * k.squareRoot() * leadV) * h; lead += h * leadV
                followV += (575 * (lead - follow) - 41 * followV) * h; follow += h * followV
            }
        }
        if abs(pressure - target) + abs(velocity) < 0.007 { pressure = target; velocity = 0 }
        if abs(tail - target) + abs(tailV) < 0.004, pressure == target { tail = target; tailV = 0 }
        if film.stiffness != nil {
            let end = isOn ? 1.0 : 0
            position = Self.clamp(position + 1000 * dt / film.ms)
            if abs(lead - end) + abs(leadV) + abs(follow - end) + abs(followV) < 0.001 { lead = end; follow = end; leadV = 0; followV = 0 }
            shown = position
            shade = Self.ease(lead)
            isMoving = tailV != 0 || tail != target || leadV != 0 || followV != 0 || position < 1 || velocity != 0 || pressure != target || (!isDown && pushing) || lead != end
            return
        }
        if position < 1 {
            rate += ((again ? (m == nil ? 1.36 : 1.29) : 1) - rate) * (1 - exp(-18 * dt))
            position = Self.clamp(position + 1000 * dt * rate / film.ms)
            shown = position
            if position == 1, again { position = 0; again = false; rate = 1; age = min(age, film.fade) }
        }
        shade = Self.ease(age / 255) * (1 - Self.ease((age - film.fade) / 510))
        isMoving = (m != nil && (tailV != 0 || tail != target)) || velocity != 0 || pressure != target || (!isDown && pushing) || position < 1 || age < film.fade + 510
    }

    /// The whole icon under the click.
    var contact: CGAffineTransform {
        guard let m = film.material else {
            let p = pressure * (film.weight ?? 1)
            return Self.turned(-2.2 * p, width: 1 - 0.048 * p, height: 1 - 0.159 * p).concatenating(.init(translationX: 0, y: 1.12 * p))
        }
        let p = m[0] * pressure, lag = m[0] * (pressure - tail), y = m.count > 3 ? m[3] : 7.7
        let t: CGAffineTransform
        if m.count > 2 {
            let spread = 0.066 * p - 0.041 * lag
            t = Self.turned(m[1] * (pressure - 0.56 * lag), width: 1 + spread, height: 1 - 0.173 * p + 0.034 * lag)
        } else { t = Self.turned(m[1] * (pressure - 0.44 * lag), width: 1 + 0.044 * p - 0.044 * lag, height: 1 - 0.161 * p + 0.027 * lag) }
        return CGAffineTransform(translationX: 0, y: -y).concatenating(t).concatenating(.init(translationX: 0, y: y))
    }

    private static func turned(_ degrees: Double, width: Double, height: Double) -> CGAffineTransform {
        CGAffineTransform(scaleX: width, y: height).concatenating(.init(rotationAngle: degrees * .pi / 180))
    }
    static func clamp(_ x: Double) -> Double { min(1, max(x, 0)) }
    static func ease(_ x: Double) -> Double { let n = clamp(x); return n * n * (3 - 2 * n) }
}

/// The drawing of an icon, ready to be written again with each part in its place.
struct JellyReel {
    let jelly: Jelly
    let film: JellyFilm
    private var pieces: [String] = []
    /// For each tag that opens, where it is in `pieces`, and its attributes that may change.
    private var tags: [(piece: Int, end: String, fixed: [String: String])] = []
    /// Another colour, or one alone, leaves no room for those of the film.
    private let ownInk: Bool
    private let inks: [(from: [JellyInk], to: [JellyInk])]

    @MainActor init?(_ jelly: Jelly, color: String? = nil, plain: Bool = false) {
        guard let film = JellyFilm.of(jelly) else { return nil }
        self.jelly = jelly
        self.film = film
        ownInk = !plain && color == nil
        inks = film.paints.map { (JellyInk.track($0.from), JellyInk.track($0.to)) }
        for m in jelly.drawing(color: color, of: film.drawing).matches(of: /<[^>]*>/) {
            let tag = String(m.0)
            guard !tag.hasPrefix("</") else { pieces.append(tag); continue }
            let end = tag.hasSuffix("/>") ? "/>" : ">"
            var fixed: [String: String] = [:]
            let rest = tag.dropLast(end.count).replacing(/\ ([\w\-]+)="([^"]*)"/) { fixed[String($0.1)] = String($0.2); return "" }
            tags.append((pieces.count, end, fixed))
            pieces.append(String(rest))
        }
    }

    /// The attributes of each part at a moment.
    func looks(_ p: JellyPlayer) -> [[String: String]] {
        var all = tags.map(\.fixed)
        if film.stiffness != nil { JellySwitch.draw(jelly, p, ownInk, &all); return all }
        let t = p.shown
        for p in film.parts {
            if let m = p.move {
                let v = m.map { JellyFilm.value($0, t) }
                all[p.node]["transform"] = Self.text(CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]))
            }
            if let o = p.opacity { all[p.node]["opacity"] = Self.text(JellyFilm.value(o, t)) }
            for (key, s) in p.shape ?? [:] {
                var words = s.text.split(separator: "~", omittingEmptySubsequences: false).map(String.init)
                for (i, v) in s.values.enumerated() { words[i] += " " + Self.text(JellyFilm.value(v, t)) }
                all[p.node][key] = words.joined()
            }
        }
        if ownInk {
            for (paint, ink) in zip(film.paints, inks) {
                let hex = "#" + JellyInk.value(ink.from, t).mixed(JellyInk.value(ink.to, t), p.shade).hex
                for n in paint.fill ?? [] { all[n]["fill"] = hex }
                for n in paint.stroke ?? [] { all[n]["stroke"] = hex }
            }
        }
        return all
    }

    func drawing(_ p: JellyPlayer) -> String {
        var out = pieces
        for (tag, look) in zip(tags, looks(p)) {
            out[tag.piece] += look.map { " \($0)=\"\($1)\"" }.joined() + tag.end
        }
        return "<g transform=\"\(Self.text(p.contact))\">" + out.joined() + "</g>"
    }

    /// As a turn, a stretch and another turn: VectorIcon knows no matrices.
    static func text(_ m: CGAffineTransform) -> String {
        let e = (m.a + m.d) / 2, f = (m.a - m.d) / 2, g = (m.b + m.c) / 2, h = (m.b - m.c) / 2
        let q = hypot(e, h), r = hypot(f, g), one = atan2(g, f), two = atan2(h, e), k = 180 / Double.pi
        return "translate(\(text(m.tx)) \(text(m.ty)))rotate(\(text((two + one) / 2 * k)))scale(\(text(q + r)) \(text(q - r)))rotate(\(text((two - one) / 2 * k)))"
    }
    static func text(_ x: Double) -> String { String(format: "%.4f", x) }
}

/// The icons that stay on while the pointer is over them. They follow springs that can turn
/// back at any moment, so there is no film: this is their code, from Jelly.
enum JellySwitch {
    private static func beat(_ t: Double, _ a: Double, _ b: Double, _ c: Double) -> Double {
        let x = (t - a) / (c - a), p = (b - a) / (c - a)
        return x < p ? JellyPlayer.ease(x / p) : 1 - JellyPlayer.ease((x - p) / (1 - p))
    }
    private static func move(_ x: Double, _ y: Double, turn: Double = 0, _ width: Double = 1, _ height: Double = 1) -> String {
        "translate(\(JellyReel.text(x)) \(JellyReel.text(y)))rotate(\(JellyReel.text(turn)))scale(\(JellyReel.text(width)) \(JellyReel.text(height)))"
    }

    static func draw(_ jelly: Jelly, _ p: JellyPlayer, _ ownInk: Bool, _ all: inout [[String: String]]) {
        let clamp = JellyPlayer.clamp, ease = JellyPlayer.ease, text: (Double) -> String = JellyReel.text
        let v = p.lead, lead = clamp(v), lag = clamp(p.follow), jump = 4 * lead * (1 - lead), t = p.shown
        switch jelly {
        // The panel closes.
        case .sidebar:
            let f = clamp(0.57 * v + 0.43 * p.follow), x = -1 - 7.4 * f, side = max(0.01, 5 - 7.4 * f)
            all[2]["width"] = text(side); all[2]["rx"] = text(min(2.2, side / 2)); all[2]["opacity"] = text(1 - ease((f - 0.45) / 0.22))
            all[3]["x"] = text(x); all[3]["width"] = text(8.4 - x); all[3]["rx"] = text(2.35 + 0.15 * f)
        // Goes in, with two sparks.
        case .pin:
            let h = lead * beat(t, 0.08, 0.28, 0.68)
            all[0]["transform"] = move(0, -1.36 * jump + 0.73 * h, turn: -7 * (v - p.follow))
            all[1]["transform"] = move(0, -1.64 * lag - 2.53 * sin(lead * .pi), turn: -32 * p.follow, 1 - 0.07 * lag, 1 - 0.096 * lag)
            all[5]["transform"] = move(0, 0, turn: 0, 0.69 + 0.31 * lag); all[5]["opacity"] = text(0.62 * lag)
            for (n, side) in [(7, -1.0), (8, 1.0)] {
                let size = max(0.01, 0.9 * (0.38 + 0.62 * h))
                all[n]["transform"] = move(side * (5 + 3 * h), 8 - 3 * h, turn: 36 * side, size, size); all[n]["opacity"] = text(h)
            }
            if ownInk {
                let red = JellyInk("FF4769").mixed(JellyInk("E84160"), p.shade)
                all[3]["stroke"] = "#" + red.hex; all[4]["fill"] = "#" + red.hex
                all[6]["fill"] = "#" + red.mixed(JellyInk("977AFF"), lead).hex
            }
        // Becomes a voice: three bars.
        case .mic:
            let a = clamp(0.55 * lead + 0.45 * lag)
            let h = zip([3.22, 6.93, 4.4], 0...).map { y, i in
                let i = Double(i), b = 0.083 * i, c = 0.08 * i
                return y * (1 + 0.33 * beat(t, 0.12 + b, 0.25 + b, 0.428 + b) - 0.24 * beat(t, 0.354 + c, 0.474 + c, 0.637 + c) + 0.085 * beat(t, 0.54 + c, 0.65 + c, 0.826 + c))
            }
            all[0]["transform"] = move(0, -0.84 * jump, turn: 3 * (v - p.follow), 1 + 0.04 * jump, 1 + 0.04 * jump)
            for (n, side, tall) in [(2, -1.0, h[0]), (3, 1.0, h[2])] {
                let x = side * (8 - 3 * a), bottom = 6.85 + (tall - 6.85) * a * ease(a / 0.54)
                all[n]["d"] = "M\(text(x)) \(text((1.15 - tall) * a - 1.15))Q\(text(x)) \(text(6.85 * (1 - a))) \(text(x * ease(a / 0.43))) \(text(bottom))"
            }
            all[4]["transform"] = move(0, 7 - 7 * (1 - 0.91 * lead), turn: 0, 1, 1 - 0.91 * lead); all[4]["opacity"] = text(1 - ease(lead / 0.65))
            let radius = 5.13 - 3.68 * a, half = 7.175 + (h[1] - 7.175) * a
            all[6]["x"] = text(-radius); all[6]["width"] = text(2 * radius); all[6]["rx"] = text(radius)
            all[6]["y"] = text(-half - 3.455 * (1 - a)); all[6]["height"] = text(2 * half)
            all[7]["transform"] = move(0, 3.455 * a, turn: 0, radius / 5.13); all[7]["opacity"] = text(1 - ease(lead / 0.61))
            if ownInk {
                let ink = "#" + JellyInk("48B5FF").mixed(JellyInk("FF4769"), a).hex
                all[2]["stroke"] = ink; all[3]["stroke"] = ink; all[6]["fill"] = ink
            }
        default: break
        }
    }
}

extension Jelly {
    /// Whether it moves for as long as the pointer is over it, and not once.
    var staysOn: Bool { [.mic, .pin, .sidebar].contains(self) }
}

/// An icon that moves each time `plays` grows, as its author made it, unless the user has
/// asked macOS for less motion.
struct MovingIcon: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let jelly: Jelly
    var plain = false
    var color: ProjectColor?
    /// A colour that is not one of those of the projects.
    var hex: String?
    var size = 16.0
    let plays: Int
    /// Needed by the icons that stay on.
    var isOver = false

    var body: some View {
        let ink = hex ?? color?.hex
        if still { Image(jelly: jelly, plain: plain, hex: ink, size: size) }
        else { FilmIcon(jelly: jelly, plain: plain, color: ink, size: size, plays: plays, isOver: isOver) }
    }
}

/// The usual image at rest, its parts while it moves.
private struct FilmIcon: View {
    @Environment(\.isJellyPressed) private var isPressed
    let jelly: Jelly
    let plain: Bool
    let color: String?
    let size: Double
    let plays: Int
    let isOver: Bool
    @State private var stage: Stage?
    /// Nothing changes while an icon stays on or pressed: no need to draw it again.
    @State private var isStill = false

    /// Lives as long as one movement.
    @MainActor private final class Stage {
        private var reel: JellyReel, look: (String?, Bool)
        var player: JellyPlayer
        init?(_ jelly: Jelly, _ color: String?, _ plain: Bool) {
            guard let r = JellyReel(jelly, color: color, plain: plain) else { return nil }
            reel = r; look = (color, plain); player = JellyPlayer(r.film)
        }
        /// A click may select the icon, and give it back its colours, while it moves.
        func drawing(at now: Double, _ color: String?, _ plain: Bool) -> String {
            if look != (color, plain), let r = JellyReel(reel.jelly, color: color, plain: plain) { reel = r; look = (color, plain) }
            player.advance(to: now)
            return reel.drawing(player)
        }
    }

    var body: some View {
        Image(jelly: jelly, plain: plain, hex: color, size: size)
            .opacity(stage == nil ? 1 : 0)
            .overlay {
                if let stage {
                    TimelineView(.animation(paused: isStill)) { time in
                        let svg = stage.drawing(at: Self.milliseconds(time.date), color, plain)
                        picture(svg).onChange(of: time.date) { if stage.player.isAtRest { self.stage = nil } else if !stage.player.isMoving { isStill = true } }
                    }
                    // Some parts go past the edges.
                    .frame(width: size * 2, height: size * 2)
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .onChange(of: plays) { if !jelly.staysOn { begin { $0.enter(at: $1) } } }
            .onChange(of: isOver) { _, over in if jelly.staysOn { begin { if over { $0.enter(at: $1) } else { $0.leave(at: $1) } } } }
            .onChange(of: isPressed) { _, down in
                if down { begin { $0.press(at: $1) } } else if stage != nil { begin { $0.release(at: $1) } }
            }
    }

    private func begin(_ act: (inout JellyPlayer, Double) -> Void) {
        guard let s = stage ?? Stage(jelly, color, plain) else { return }
        act(&s.player, Self.milliseconds(.now))
        stage = s
        isStill = false
    }

    @ViewBuilder private func picture(_ svg: String) -> some View {
        let canvas = Canvas { c, box in
            c.withCGContext {
                $0.translateBy(x: box.width / 4, y: box.height / 4)
                // The holes of a plain icon must not reach what is below.
                $0.beginTransparencyLayer(auxiliaryInfo: nil)
                VectorIcon.draw(svg, in: $0, side: size, plain: plain)
                $0.endTransparencyLayer()
            }
        }
        if plain { Rectangle().fill(.foreground).mask { canvas } } else { canvas }
    }

    private static func milliseconds(_ d: Date) -> Double { d.timeIntervalSinceReferenceDate * 1000 }
}

extension EnvironmentValues {
    /// Whether the mouse button is down on the button around the icon.
    @Entry var isJellyPressed = false
}

/// Like the plain one, and the icon inside feels the click.
struct JellyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.75 : 1).environment(\.isJellyPressed, configuration.isPressed)
    }
}

extension ButtonStyle where Self == JellyButtonStyle {
    static var jelly: JellyButtonStyle { JellyButtonStyle() }
}
