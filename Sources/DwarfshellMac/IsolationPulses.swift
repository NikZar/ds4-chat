import AppKit
import QuartzCore
import SwiftUI

/// One line of what moves in the drawing of a project while the agent works.
struct Pulse: Equatable {
    enum Kind: Equatable {
        /// A dashed line around a part: it runs while something happens there, and stands still while it waits for you.
        case dash(runs: Bool)
        /// The thin line a stretch runs along.
        case track
        /// A short stretch along a line, again and again. With a place, it stands there.
        case stretch(at: Double?)
        /// The same, once: a site that was reached. `since` tells one access from the next.
        case pass(since: Date, at: Double?)
        /// An outline that fades: a site that was refused.
        case flash(since: Date, at: Double?)
    }
    var path: Path
    var color: Color.Resolved
    var kind: Kind

    /// A stretch is this much of its line.
    static let length = 0.22
    /// Seconds for a stretch to run its line, and for an access to pass.
    static let lap = 1.1, passage = 1.2
    /// The dash and its gap, and how many points it runs in a second.
    static let dash = 5.0, speed = 14.0
}

/// What moves, on layers of its own that the system animates by itself.
/// Drawn by the app at every moment, it made the whole panel be drawn again thirty times a second; while the model holds
/// the graphics memory of the Mac, some of those pictures came out broken.
struct PulseLayers: NSViewRepresentable {
    var pulses: [Pulse]

    func makeNSView(context: Context) -> PulseView { PulseView() }
    func updateNSView(_ view: PulseView, context: Context) { view.show(pulses) }
}

final class PulseView: NSView {
    private var shown: [(pulse: Pulse, layer: CAShapeLayer)] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The measures of the drawing start at the top left.
    override var isFlipped: Bool { true }
    /// The pointer is for the drawing under it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Only what changed is made again: a line that goes on keeps its pace.
    func show(_ pulses: [Pulse]) {
        var left = shown.filter { !pulses.contains($0.pulse) }
        shown = pulses.map { p in
            if let kept = shown.first(where: { $0.pulse == p }) { return kept }
            // The same line on another path: the scene was turned. It goes on from where it was.
            if let i = left.firstIndex(where: { $0.pulse.kind == p.kind && $0.pulse.color == p.color }) {
                let l = left.remove(at: i).layer
                l.path = p.path.cgPath
                return (p, l)
            }
            let l = Self.layer(for: p, scale: Double(window?.backingScaleFactor ?? 2))
            layer?.addSublayer(l)
            return (p, l)
        }
        for old in left { old.layer.removeFromSuperlayer() }
    }

    /// A window that comes back has lost what moved in it.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        let all = shown.map(\.pulse)
        show([])
        show(all)
    }

    /// The name of what moves on a layer: a name for the layer, not a preference of the app.
    private static let moving = "moving"

    static func layer(for p: Pulse, scale: Double) -> CAShapeLayer {
        let l = CAShapeLayer()
        l.path = p.path.cgPath
        l.fillColor = nil
        l.strokeColor = p.color.cgColor
        l.contentsScale = scale
        l.lineJoin = .round
        // Nothing of what is set here may move by itself.
        l.actions = ["strokeStart": NSNull(), "strokeEnd": NSNull(), "opacity": NSNull(), "lineDashPhase": NSNull(), "path": NSNull()]
        switch p.kind {
        case .dash(let runs):
            l.lineWidth = 1.75
            l.lineCap = .round
            l.lineDashPattern = [NSNumber(value: Pulse.dash), NSNumber(value: Pulse.dash)]
            if runs {
                let a = CABasicAnimation(keyPath: "lineDashPhase")
                (a.fromValue, a.toValue, a.duration, a.repeatCount) = (0, -2 * Pulse.dash, 2 * Pulse.dash / Pulse.speed, .infinity)
                l.add(a, forKey: moving)
            }
        case .track:
            l.lineWidth = 1
            l.opacity = 0.35
        case .stretch(let at):
            l.lineWidth = 2.5
            l.lineCap = .round
            stretch(l, at: at ?? 0)
            if at == nil { l.add(lap(Pulse.lap, forever: true), forKey: moving) }
        case .pass(_, let at):
            l.lineWidth = 2.5
            l.lineCap = .round
            // When it has passed nothing is left.
            stretch(l, at: at ?? 2)
            if at == nil { l.add(lap(Pulse.passage, forever: false), forKey: moving) }
        case .flash(_, let at):
            l.lineWidth = 2.5
            l.opacity = Float(at.map { 1 - $0 } ?? 0)
            if at == nil {
                let a = CABasicAnimation(keyPath: "opacity")
                (a.fromValue, a.toValue, a.duration) = (1, 0, Pulse.passage)
                l.add(a, forKey: moving)
            }
        }
        return l
    }

    /// A stretch at one place of its line: 0 has not started, 1 has arrived.
    private static func stretch(_ l: CAShapeLayer, at: Double) {
        l.strokeStart = min(1, max(0, at * (1 + Pulse.length) - Pulse.length))
        l.strokeEnd = min(1, max(0, at * (1 + Pulse.length)))
    }

    private static func lap(_ seconds: Double, forever: Bool) -> CAAnimation {
        let start = CABasicAnimation(keyPath: "strokeStart"), end = CABasicAnimation(keyPath: "strokeEnd")
        (start.fromValue, start.toValue) = (-Pulse.length, 1)
        (end.fromValue, end.toValue) = (0, 1 + Pulse.length)
        let g = CAAnimationGroup()
        g.animations = [start, end]
        g.duration = seconds
        if forever { g.repeatCount = .infinity }
        return g
    }
}
