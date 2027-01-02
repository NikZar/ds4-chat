import DwarfshellCore
import SwiftUI

/// The themes as small windows of the app, as macOS shows its own.
struct ThemeChoice: View {
    @Binding var theme: Appearance

    var body: some View {
        LabeledContent("Theme") {
            HStack(alignment: .top, spacing: 14) {
                ForEach(Appearance.allCases, id: \.self) { a in
                    Button { theme = a } label: { ThemePicture(theme: a, isChosen: theme == a) }.buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
        // For VoiceOver it is the list it was.
        .accessibilityRepresentation {
            Picker("Theme", selection: $theme) { ForEach(Appearance.allCases, id: \.self) { Text($0.label).tag($0) } }
        }
    }
}

private struct ThemePicture: View {
    let theme: Appearance
    let isChosen: Bool
    @State private var isOver = false

    /// The drawing is made on this size, and shown a little smaller.
    private static let drawn = CGSize(width: 104, height: 70)
    private static let width = 94.0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(spacing: 7) {
            Canvas { c, size in
                c.scaleBy(x: size.width / Self.drawn.width, y: size.height / Self.drawn.height)
                Self.window(theme == .dark ? .dark : .light, in: c)
                if theme == .system {
                    // Half and half: it changes with the Mac.
                    c.clip(to: Path(CGRect(x: Self.drawn.width / 2, y: 0, width: Self.drawn.width / 2, height: Self.drawn.height)))
                    Self.window(.dark, in: c)
                }
            }
            .frame(width: Self.width, height: Self.width * Self.drawn.height / Self.drawn.width)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.gray.opacity(0.45), lineWidth: 0.5) }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous).inset(by: -4)
                    .strokeBorder(isChosen ? Color.iconModel : .gray.opacity(isOver ? 0.35 : 0), lineWidth: 2.5)
            }
            Text(theme.label).font(.callout).fontWeight(isChosen ? .medium : .regular).foregroundStyle(isChosen ? .primary : .secondary)
                .lineLimit(1).fixedSize()
        }
        .frame(width: Self.width)
        .contentShape(.rect)
        .onHover { isOver = $0 }
        .animation(.easeOut(duration: 0.15), value: isChosen)
        .animation(.easeOut(duration: 0.15), value: isOver)
    }

    private struct Tones {
        let side, card, ink, bubble, line: Color
        static let light = Tones(side: .hex(0xEEE7E7), card: .hex(0xFFFFFF), ink: .hex(0x4A4A4A), bubble: .hex(0xE3E1E1), line: .hex(0xCFCBCB))
        static let dark = Tones(side: .hex(0x352C2C), card: .hex(0x1E1E1E), ink: .hex(0xD8D8D8), bubble: .hex(0x3A3A3A), line: .hex(0x4C4646))
    }

    /// The sidebar with its buttons, and the chat with a request, a reply and the message bar.
    private static func window(_ t: Tones, in c: GraphicsContext) {
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Path { Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r) }
        func dot(_ x: Double, _ y: Double, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        c.fill(box(0, 0, drawn.width, drawn.height, 0), with: .color(t.side))
        for (x, color) in [(8.0, 0xFF5F57), (15, 0xFEBC2E), (22, 0x28C840)] { c.fill(dot(x, 8, 2.2), with: .color(.hex(color))) }
        c.fill(box(5, 17, 20, 8, 2.5), with: .color(t.card))
        c.fill(dot(9.5, 21, 1.8), with: .color(.hex(0x8B6CF6)))
        c.fill(box(7, 31, 15, 2.4, 1.2), with: .color(t.line))
        c.fill(box(7, 37, 12, 2.4, 1.2), with: .color(t.line))
        c.fill(box(30, 4, 70, 62, 5), with: .color(t.card))
        c.fill(box(66, 12, 28, 9, 4), with: .color(t.bubble))
        c.fill(box(37, 27, 40, 2.6, 1.3), with: .color(t.ink.opacity(0.75)))
        c.fill(box(37, 33, 31, 2.6, 1.3), with: .color(t.ink.opacity(0.45)))
        c.stroke(box(36, 49, 58, 11, 4), with: .color(t.line), lineWidth: 1)
        c.fill(dot(88, 54.5, 3), with: .color(.iconModel))
    }
}

private extension Color {
    static func hex(_ v: Int) -> Color { Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
}
