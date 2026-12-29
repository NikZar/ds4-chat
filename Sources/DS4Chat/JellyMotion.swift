import SwiftUI

/// One moment of a movement, which starts and ends at rest.
struct JellyPose {
    var x = 0.0, y = 0.0, width = 1.0, height = 1.0, angle = 0.0
}

extension Jelly {
    /// Every icon moves as the thing it shows would.
    var poses: [JellyPose] {
        let rest = JellyPose()
        switch self {
        // Crouches, jumps, lands.
        case .send: return [rest, .init(y: 2, width: 1.14, height: 0.84), .init(y: -6, width: 0.88, height: 1.16), .init(y: 1, width: 1.08, height: 0.93)]
        case .check: return [rest, .init(width: 0.6, height: 0.6), .init(width: 1.3, height: 1.2, angle: -8), .init(width: 0.94, height: 1.04, angle: 3)]
        // Rattle.
        case .trash, .key, .star, .attach, .history: return [rest, .init(angle: -14), .init(angle: 11), .init(angle: -6)]
        case .undo, .sidebar: return [rest, .init(x: -3, width: 1.1, height: 0.92), .init(x: 1)]
        case .retry, .plus, .close: return [rest]
        default: return [rest, .init(width: 1.16, height: 0.86), .init(y: -1.5, width: 0.92, height: 1.12), .init(width: 1.04, height: 0.97)]
        }
    }

    /// Degrees that some icons turn, always onward.
    var turn: Double {
        switch self {
        case .retry: 360
        case .plus, .close: 90
        default: 0
        }
    }
}

/// An icon that moves each time `plays` grows, unless the user has asked macOS
/// for less motion.
struct MovingIcon: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let jelly: Jelly
    var plain = false
    var color: ProjectColor?
    var size = 16.0
    let plays: Int

    var body: some View {
        let image = Image(jelly: jelly, plain: plain, color: color, size: size)
        if still { image }
        else {
            // Only the movement is animated: the image itself would fade.
            image.animation(.linear(duration: jelly.turn == 0 ? 0.55 : 0.45)) {
                $0.modifier(JellyMotion(jelly: jelly, size: size, progress: Double(plays)))
            }
        }
    }
}

/// Goes through the poses while `progress` runs from one whole number to the next.
private struct JellyMotion: GeometryEffect {
    let jelly: Jelly
    let size: Double
    var progress: Double
    var animatableData: Double { get { progress } set { progress = newValue } }

    func effectValue(size box: CGSize) -> ProjectionTransform {
        let part = progress - progress.rounded(.down), p = pose(at: part)
        let angle = p.angle + jelly.turn * (1 - pow(1 - part, 3))
        // Distances are for an icon of 16 points. Everything turns around the centre.
        let k = size / 16
        return ProjectionTransform(CGAffineTransform(translationX: -box.width / 2, y: -box.height / 2)
            .concatenating(CGAffineTransform(scaleX: p.width, y: p.height))
            .concatenating(CGAffineTransform(rotationAngle: angle * .pi / 180))
            .concatenating(CGAffineTransform(translationX: box.width / 2 + p.x * k, y: box.height / 2 + p.y * k)))
    }

    private func pose(at part: Double) -> JellyPose {
        let all = jelly.poses + [JellyPose()], at = part * Double(all.count - 1)
        let i = min(Int(at), all.count - 2), a = all[i], b = all[i + 1]
        let t = (1 - cos((at - Double(i)) * .pi)) / 2
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        return JellyPose(x: mix(a.x, b.x), y: mix(a.y, b.y), width: mix(a.width, b.width), height: mix(a.height, b.height), angle: mix(a.angle, b.angle))
    }
}

/// The label of a button: its icon moves when the pointer arrives.
struct MovingLabel: View {
    let title: String
    let jelly: Jelly
    var plain = false
    var size = 16.0
    @State private var plays = 0

    var body: some View {
        Label { Text(verbatim: title) } icon: { MovingIcon(jelly: jelly, plain: plain, size: size, plays: plays) }
            .contentShape(.rect)
            .onHover { if $0 { plays += 1 } }
    }
}

/// Moves once if what it stands for has just happened, not when an old chat opens.
struct ArrivingIcon: View {
    let jelly: Jelly
    let since: Date?
    @State private var plays = 0

    var body: some View {
        MovingIcon(jelly: jelly, plays: plays)
            .onAppear { if let since, abs(since.timeIntervalSinceNow) < 3 { plays += 1 } }
    }
}
