import AppKit
import DwarfshellCore

/// Keeps the icon in the Dock in step with the engine and the chats. Works
/// only while something moves: at rest there is no timer at all.
@MainActor
final class DockIcon {
    private final class Tile: NSView {
        var pose = IconPose(), time = 0.0, isDark = false
        override var isFlipped: Bool { true }
        override func draw(_: NSRect) {
            guard let c = NSGraphicsContext.current?.cgContext else { return }
            // macOS hands over a deep colour context, in which drawing costs far more.
            guard let image = IconArt.image(pose, time: time, dark: isDark, pixels: 256) else { return }
            c.translateBy(x: 0, y: bounds.height)
            c.scaleBy(x: 1, y: -1)
            c.draw(image, in: bounds)
        }
    }

    private static let framesPerSecond = 8.0
    private let model: AppModel
    private let tile = Tile(frame: NSRect(x: 0, y: 0, width: 128, height: 128))
    private var state = IconState(fire: .off)
    private var timer: Timer?
    private var last = ContinuousClock.now
    private var since = ContinuousClock.now
    /// The user may be away for hours: then the light just stays on.
    private static let breathing = Duration.seconds(120)
    private var isTired = false
    /// Without it macOS slows the timer down when another app covers ours,
    /// which is when the icon matters.
    private var awake: (any NSObjectProtocol)?
    private var appearance: NSKeyValueObservation?

    init(_ model: AppModel) {
        self.model = model
        NSApp.dockTile.contentView = tile
        appearance = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.show() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.wake() }
        }
        follow()
        show()
    }

    /// The virtual machine we started outlives us, and for macOS that keeps the
    /// app half open: the Dock would go on showing it, with a blank icon.
    /// An icon the user keeps in the Dock stays, drawn from the app's file.
    func leave() {
        timer?.invalidate()
        NSApp.dockTile.contentView = nil
        NSApp.setActivationPolicy(.accessory)
    }

    /// Observation reports a change before it happens, so read on the next turn.
    private func follow() {
        let new = withObservationTracking { model.iconState } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        if new != state { state = new; since = .now; isTired = false }
        wake()
    }

    private var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func wake() {
        guard timer == nil else { return }
        last = .now
        awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Icon in the Dock")
        let t = Timer(timeInterval: 1 / Self.framesPerSecond, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func step() {
        let now = ContinuousClock.now, dt = min((now - last) / .seconds(1), 0.25)
        last = now
        tile.time += dt
        tile.pose.advance(to: state, by: dt)
        // Stops at the brightest moment, so that nothing jumps.
        if state == IconState(fire: .ready, light: .waiting), now - since > Self.breathing,
           cos(tile.time * 2 * .pi / IconArt.breath) < -0.9 { isTired = true }
        show()
        guard tile.pose.hasReached(state), isStill || isTired || !tile.pose.moves else { return }
        timer?.invalidate()
        timer = nil
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
    }

    private func show() {
        tile.isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let pose = tile.pose
        if isStill || isTired { tile.pose = pose.still }
        NSApp.dockTile.display()
        tile.pose = pose
    }
}
