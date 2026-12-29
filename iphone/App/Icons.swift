import DS4Link
import SwiftUI

extension Jelly {
    private struct Key: Hashable { let icon: Jelly, color: String?, plain: Bool, size: Double }
    @MainActor private static var made: [Key: UIImage] = [:]

    /// The same drawings as on the Mac. Made once per size.
    @MainActor func image(size: Double, color: String? = nil, plain: Bool = false) -> UIImage {
        let key = Key(icon: self, color: color, plain: plain, size: size)
        if let i = Self.made[key] { return i }
        let f = UIGraphicsImageRendererFormat()
        f.scale = 3
        let i = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: f).image {
            VectorIcon.draw(drawing(color: color), in: $0.cgContext, side: size, plain: plain)
        }.withRenderingMode(plain ? .alwaysTemplate : .alwaysOriginal)
        Self.made[key] = i
        return i
    }
}

extension Image {
    @MainActor init(jelly: Jelly, color: String? = nil, plain: Bool = false, size: Double = 22) {
        self.init(uiImage: jelly.image(size: size, color: color, plain: plain))
    }
}

/// The icon the user gave to the project on the Mac, or its first letter.
struct ProjectMark: View {
    let project: MacState.Project
    var size = 22.0

    var body: some View {
        Group {
            if let j = Jelly.named(project.icon) { Image(jelly: j, color: project.color, size: size) }
            else if let e = project.emoji { Text(verbatim: e).font(.system(size: size * 0.87)) }
            else {
                Text(verbatim: project.title.trimmingCharacters(in: .whitespaces).prefix(1).uppercased())
                    .font(.system(size: size * 0.8, weight: .semibold, design: .rounded)).foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }

    /// The same as on the Mac, for a project without a colour.
    private var tint: Color {
        if let h = project.color, let v = Int(h, radix: 16) {
            return Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
        }
        let all: [Color] = [.blue, .purple, .pink, .orange, .green, .teal, .indigo, .red]
        return all[project.id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % all.count]
    }
}
