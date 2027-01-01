import DS4Link
import SwiftUI

/// The window is the sidebar's surface. What the user works on lies on top of
/// it, as rounded cards.
enum WindowLayout {
    static let gap = 8.0
    static let radius = 12.0
    /// Height of the row that holds the window's own buttons.
    static let bar = 52.0
    /// Room for those buttons.
    static let buttons = 84.0
    /// From the sides of the chat's card to the message bar.
    static let chatMargin = 28.0
    /// From the same sides to the messages.
    static let messageMargin = 64.0
    /// The width of the panel on the right. A page of the agent's browser wants room, but the window must still fit the screen.
    @MainActor static func panel(beside sidebar: Double) -> ClosedRange<Double> {
        let least = 340.0, screen = Double(NSScreen.main?.visibleFrame.width ?? 1440)
        return least...max(least, min(900, screen - sidebar - 430))
    }
    /// What a scroll bar that is always there takes on the right: part of the margin, not more of it.
    @MainActor static var scrollBar: Double {
        NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
    }
}

/// An empty toolbar, only to have macOS place its three buttons lower, in line
/// with the titles of the cards.
struct TallTitleBar: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            guard let window, window.toolbar == nil else { return }
            window.toolbar = NSToolbar()
            window.toolbarStyle = .unified
            window.titlebarSeparatorStyle = .none
        }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_: Probe, context: Context) {}
}

extension View {
    func card() -> some View {
        let shape = RoundedRectangle(cornerRadius: WindowLayout.radius, style: .continuous)
        // The shadow is cast by a plain shape behind the card, not by the card. A shadow on the card makes the system put
        // all that is in it together again each time one thing in it changes, many times a second while something moves;
        // while a model holds the graphics memory of the Mac, some of those pictures came out broken.
        return background(Color(nsColor: .textBackgroundColor), in: shape)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.separator.opacity(0.6), lineWidth: 0.5) }
            .background { shape.fill(Color(nsColor: .textBackgroundColor)).shadow(color: .black.opacity(0.14), radius: 5, y: 1) }
    }
}

extension View {
    /// The top of a card, as high in all of them, with its content in the middle and in line
    /// with the window's own buttons. What scrolls goes behind it, out of sight.
    func cardBar() -> some View {
        frame(height: WindowLayout.bar - 2 * WindowLayout.gap)
            .titleArea()
            .background(Color(nsColor: .textBackgroundColor))
            .overlay(alignment: .bottom) { Rectangle().fill(.separator.opacity(0.6)).frame(height: 0.5) }
            .zIndex(1)
    }
}

/// The space between two cards, which also changes the width of one of them.
struct WidthHandle: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    /// True when dragging to the right makes the column narrower.
    var trailing = false
    @State private var start: Double?

    var body: some View {
        Color.clear.frame(width: WindowLayout.gap).contentShape(.rect)
            .pointerStyle(.columnResize)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { g in
                    let from = start ?? width
                    start = from
                    width = min(max(from + (trailing ? -1 : 1) * g.translation.width, range.lowerBound), range.upperBound)
                }
                .onEnded { _ in start = nil })
            .accessibilityHidden(true)
    }
}

/// A borderless icon that lights up under the pointer.
struct BarButton: View {
    let title: LocalizedStringResource
    let icon: Jelly
    var help: LocalizedStringResource?
    /// For a button that is on.
    var colored = false
    let action: () -> Void
    @State private var hovering = false
    @State private var plays = 0

    var body: some View {
        Button(action: action) {
            MovingIcon(jelly: icon, plain: !colored, size: 17, plays: plays, isOver: hovering).frame(width: 28, height: 26)
                .background(.primary.opacity(hovering ? 0.08 : 0), in: .rect(cornerRadius: 7))
                .contentShape(.rect)
        }
        .buttonStyle(.jelly).foregroundStyle(.secondary)
        .onHover { hovering = $0; if $0 { plays += 1 } }
        .help(Text(help ?? title)).accessibilityLabel(Text(title))
    }
}

/// Scrolls what always has the same width, with or without the scroll bar. When
/// macOS always shows the bars, one that comes and goes would wrap the text
/// differently, change its height, and so come and go again without end. For the
/// same reason use no lazy stack inside: it guesses the heights and corrects them.
struct SteadyScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { g in
            ScrollView { content.frame(width: max(0, g.size.width - WindowLayout.scrollBar)).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}
