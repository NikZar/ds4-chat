import AppKit
import SwiftUI

/// The empty part of a card's top row: dragging it moves the window, a double
/// click makes the window fill the screen, and the next one puts it back.
struct TitleArea: NSViewRepresentable {
    final class Area: NSView {
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 { WindowFill.toggle(window) }
            else if event.clickCount == 1 { window.performDrag(with: event) }
        }
    }
    func makeNSView(context _: Context) -> Area { Area() }
    func updateNSView(_: Area, context _: Context) {}
}

@MainActor enum WindowFill {
    private static let key = "frameBeforeFill"

    static func toggle(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen), let area = (window.screen ?? .main)?.visibleFrame else { return }
        let target: NSRect
        if isFull(window.frame, area) {
            target = smaller(NSRectFromString(UserDefaults.standard.string(forKey: key) ?? ""), in: area)
        } else {
            UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: key)
            target = area
        }
        window.setFrame(target, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    static func isFull(_ frame: NSRect, _ area: NSRect) -> Bool {
        abs(frame.minX - area.minX) < 3 && abs(frame.minY - area.minY) < 3 && abs(frame.width - area.width) < 3 && abs(frame.height - area.height) < 3
    }

    /// The frame of before, unless it is missing, as large as the screen, or on
    /// a screen that is gone.
    static func smaller(_ old: NSRect, in area: NSRect) -> NSRect {
        if old.width > 0, !isFull(old, area), area.insetBy(dx: -40, dy: -40).contains(old) { return old }
        let size = NSSize(width: min(980, area.width * 0.8), height: min(720, area.height * 0.8))
        return NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height).integral
    }
}

extension View {
    /// In front of what scrolls below, which reaches under this row and would
    /// take its clicks.
    func titleArea() -> some View { background { TitleArea() }.zIndex(1) }
}
