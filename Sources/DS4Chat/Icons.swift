import SwiftUI

/// Colour is for what things are: projects, states, sections. Commands that
/// repeat are plain, and take the colour of the text around them.
@MainActor
extension Jelly {
    /// What the user can give to a project.
    static let forProjects: [(Jelly, LocalizedStringResource)] = [
        (.palette, "Palette"), (.globe, "Site"), (.smartphone, "App"), (.code, "Code"), (.lineChart, "Data"), (.test, "Experiment"),
        (.edit, "Writing"), (.presentation, "Presentation"), (.camera, "Photo"), (.music, "Music"), (.shoppingBag, "Shop"), (.map, "Map"),
        (.knowledge, "Research"), (.tools, "Tools"), (.rocket, "Launch"), (.sprout, "Growth"), (.lightbulb, "Idea"), (.gem, "Gem"),
        (.briefcase, "Work"), (.home, "Home"), (.heartPulse, "Health"), (.graduationCap, "Study"), (.plane, "Travel"), (.car, "Car"),
        (.coffee, "Coffee"), (.puzzle, "Puzzle"), (.trophy, "Goal"), (.gift, "Gift"), (.paintbrush, "Painting"), (.coin, "Money"),
        (.mail, "Mail"), (.headphones, "Audio"), (.brain, "Intelligence"), (.flame, "Fire"), (.announce, "Promotion"), (.partyPopper, "Party"),
    ]

    static func chosen(_ setting: String?) -> Jelly? { forProjects.first { "jelly:\($0.0)" == setting }?.0 }

    /// The one of most of it, which the user can change.
    private var mainColor: String? {
        switch self {
        case .graduationCap: "977AFF"
        case .lightbulb, .trophy: "FFC544"
        case .rocket: "339CFF"
        case .sprout: "22CA91"
        // Elsewhere, the first.
        default: rawValue.firstMatch(of: #/#(?!FFFFFF)([0-9A-F]{6})/#).map { String($0.1) }
        }
    }
    var tint: Color? { mainColor.flatMap(Color.init(hex:)) }

    private struct Key: Hashable { let icon: Jelly; let plain: Bool; let color: ProjectColor?; let size: Double }
    private static var made: [Key: NSImage] = [:]

    /// Made once per size: menus and system buttons need a real image.
    func image(size: Double, plain: Bool, color: ProjectColor? = nil) -> NSImage {
        let key = Key(icon: self, plain: plain, color: color, size: size)
        if let i = Self.made[key] { return i }
        let image = (plain ? shape() : nil) ?? drawing(color.flatMap { c in mainColor.map { rawValue.replacing("#\($0)", with: "#\(c.hex)") } } ?? rawValue)
        image.size = NSSize(width: size, height: size)
        image.isTemplate = plain
        Self.made[key] = image
        return image
    }

    private func drawing(_ content: String) -> NSImage {
        NSImage(data: Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="-12 -12 24 24">\#(content)</svg>"#.utf8)) ?? NSImage()
    }

    /// The white details become holes, so that any background shows through.
    private func shape() -> NSImage? {
        let side = 128
        guard let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                       isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32),
              let context = NSGraphicsContext(bitmapImageRep: r), let p = r.bitmapData else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        drawing(rawValue.replacing(#/#(?!FFFFFF)[0-9A-F]{6}/#, with: "#000000")).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        for i in stride(from: 0, to: side * side * 4, by: 4) {
            // Colours are multiplied by alpha: what is left is the dark part.
            p[i + 3] = p[i + 3] - min(p[i], p[i + 3])
            p[i] = 0; p[i + 1] = 0; p[i + 2] = 0
        }
        let image = NSImage(size: NSSize(width: side, height: side))
        image.addRepresentation(r)
        return image
    }
}

extension Image {
    @MainActor init(jelly: Jelly, plain: Bool = false, color: ProjectColor? = nil, size: Double = 16) { self.init(nsImage: jelly.image(size: size, plain: plain, color: color)) }
}

// Each comes twice: words of the app, which are translated, and text that is
// shown as it is. Literals choose the first.

extension Label where Title == Text, Icon == Image {
    @MainActor init(_ title: LocalizedStringResource, jelly: Jelly, plain: Bool = false, size: Double = 16) {
        self.init(String(localized: title), jelly: jelly, plain: plain, size: size)
    }
    @_disfavoredOverload
    @MainActor init(_ title: String, jelly: Jelly, plain: Bool = false, size: Double = 16) {
        self.init { Text(verbatim: title) } icon: { Image(jelly: jelly, plain: plain, size: size) }
    }
}

extension Button where Label == MovingLabel {
    @MainActor init(_ title: LocalizedStringResource, jelly: Jelly, plain: Bool = false, size: Double = 16, action: @escaping @MainActor () -> Void) {
        self.init(String(localized: title), jelly: jelly, plain: plain, size: size, action: action)
    }
    @_disfavoredOverload
    @MainActor init(_ title: String, jelly: Jelly, plain: Bool = false, size: Double = 16, action: @escaping @MainActor () -> Void) {
        self.init(action: action) { MovingLabel(title: title, jelly: jelly, plain: plain, size: size) }
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    /// Menus take only a still image.
    @MainActor init(inMenu title: LocalizedStringResource, jelly: Jelly, plain: Bool = false, action: @escaping @MainActor () -> Void) {
        self.init(inMenu: String(localized: title), jelly: jelly, plain: plain, action: action)
    }
    @_disfavoredOverload
    @MainActor init(inMenu title: String, jelly: Jelly, plain: Bool = false, action: @escaping @MainActor () -> Void) {
        self.init(action: action) { SwiftUI.Label(title, jelly: jelly, plain: plain) }
    }
}

extension Menu where Label == SwiftUI.Label<Text, Image> {
    @MainActor init(_ title: LocalizedStringResource, jelly: Jelly, plain: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SwiftUI.Label(title, jelly: jelly, plain: plain) }
    }
    @_disfavoredOverload
    @MainActor init(_ title: String, jelly: Jelly, plain: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SwiftUI.Label(title, jelly: jelly, plain: plain) }
    }
}

extension ContentUnavailableView where Label == SwiftUI.Label<Text, Image>, Description == Text?, Actions == EmptyView {
    @MainActor init(_ title: LocalizedStringResource, jelly: Jelly, description: Text? = nil) {
        self.init { SwiftUI.Label(title, jelly: jelly, size: 44) } description: { description }
    }
}
