import AppKit
import SwiftUI

/// With the sidebar hidden, the pointer at the left edge of the window or on the button
/// that shows it brings the sidebar over the card, which does not move: the chats, or the pages of the settings. It goes when the pointer leaves.
struct SidebarPeek: ViewModifier {
    /// False while the sidebar has its own place.
    let isAllowed: Bool
    let width: Double
    @Binding var isOpen: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .leading) {
                if isAllowed, !isOpen {
                    Color.clear.frame(width: WindowLayout.gap).contentShape(.rect).modifier(PeekTrigger(isOpen: $isOpen)).accessibilityHidden(true)
                }
            }
            .overlay(alignment: .leading) {
                if isAllowed, isOpen {
                    let shape = RoundedRectangle(cornerRadius: WindowLayout.radius, style: .continuous).inset(by: 4)
                    // As wide as when it stays, with everything at the same points: the button too.
                    Group { if model.settingsPage == nil { Sidebar() } else { SettingsSidebar() } }.frame(width: width).padding(.trailing, WindowLayout.gap + 4)
                        .background { shape.fill(Color(nsColor: .windowBackgroundColor)).shadow(color: .black.opacity(0.28), radius: 14, x: 2, y: 3) }
                        .overlay { shape.strokeBorder(.separator, lineWidth: 0.5).allowsHitTesting(false) }
                        .background(PeekWatch { isOpen = false })
                        .contentShape(.rect)
                        .transition(still ? .opacity : .move(edge: .leading).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.2), value: isOpen)
            .onChange(of: isAllowed) { isOpen = false }
    }
}

/// Opens after a moment, so that a pointer passing by does nothing.
struct PeekTrigger: ViewModifier {
    @Binding var isOpen: Bool
    @State private var wait: Task<Void, Never>?
    @State private var appeared = Date.distantPast

    func body(content: Content) -> some View {
        content.onHover { over in
            wait?.cancel()
            // Just hidden with a click, the sidebar would come back under the still pointer.
            guard over, Date.now.timeIntervalSince(appeared) > 0.5 else { return }
            wait = Task {
                try? await Task.sleep(for: .milliseconds(120))
                // With a button held, the user is selecting or dragging something.
                if !Task.isCancelled, NSEvent.pressedMouseButtons == 0 { isOpen = true }
            }
        }
        .onAppear { appeared = .now }
        .onDisappear { wait?.cancel() }
    }
}

/// Tells when the pointer has left. It asks where the pointer is, because what opens from
/// the sidebar (a menu, a sheet, a drag) takes the pointer away and must not close it.
private struct PeekWatch: NSViewRepresentable {
    let leave: () -> Void

    final class Watch: NSView {
        var leave: () -> Void = {}
        private var timer: Timer?
        private var away = 0

        override func hitTest(_: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            timer?.invalidate(); timer = nil
            guard window != nil else { return }
            // Not while a menu is open: its mode is another.
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        }
        private func look() {
            guard let window else { return }
            let busy = NSEvent.pressedMouseButtons != 0 || window.attachedSheet != nil || window.childWindows?.contains(where: \.isVisible) == true
            // A little past the edges too: a quick hand goes beyond the side of the window.
            let near = convert(bounds, to: nil).insetBy(dx: -12, dy: -12).union(convert(bounds, to: nil).offsetBy(dx: -48, dy: 0))
            away = busy || near.contains(window.mouseLocationOutsideOfEventStream) ? 0 : away + 1
            if away >= 3 { timer?.invalidate(); timer = nil; leave() }
        }
    }
    func makeNSView(context _: Context) -> Watch { let v = Watch(); v.leave = leave; return v }
    func updateNSView(_ v: Watch, context _: Context) { v.leave = leave }
}
