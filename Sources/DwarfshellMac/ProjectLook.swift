import DS4Link
import DwarfshellCore
import SwiftUI

/// The colours of the icons.
enum ProjectColor: String, CaseIterable {
    case blue, sky, purple, pink, red, orange, yellow, green

    var hex: String {
        switch self {
        case .blue: "339CFF"
        case .sky: "48B5FF"
        case .purple: "977AFF"
        case .pink: "FF7AC6"
        case .red: "FF4769"
        case .orange: "FF602D"
        case .yellow: "FFC544"
        case .green: "22CA91"
        }
    }
    var name: LocalizedStringResource {
        switch self {
        case .blue: "Blue"
        case .sky: "Light blue"
        case .purple: "Purple"
        case .pink: "Pink"
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        }
    }
    var color: Color { Color(hex: hex) ?? .blue }
}

/// What the user sees of a project. The rest of the app knows it by its slug,
/// which never changes.
struct ProjectLook: Equatable {
    var title = ""
    /// An emoji, or "jelly:" and the name of an icon. Otherwise the first letter.
    var icon: String?
    var color: ProjectColor?

    static let longest = 60
    /// Empty when the project cannot be called so.
    var cleanTitle: String { String(title.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(Self.longest)) }

    /// The same at every launch, unlike hashValue.
    @MainActor func tint(_ slug: String) -> Color {
        if let color { return color.color }
        if let t = Jelly.chosen(icon)?.tint { return t }
        let all: [Color] = [.blue, .purple, .pink, .orange, .green, .teal, .indigo, .red]
        return all[slug.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % all.count]
    }
}

extension ProjectSettings {
    func look(_ slug: String) -> ProjectLook { ProjectLook(title: title ?? slug, icon: emoji, color: color.flatMap(ProjectColor.init)) }
    mutating func take(_ look: ProjectLook) { title = look.cleanTitle; emoji = look.icon; color = look.color?.rawValue }
}

/// The chosen icon, or the first letter in the project's own colour.
struct ProjectMark: View {
    let look: ProjectLook
    let slug: String
    let size: Double
    /// Grows when the icon should move.
    var plays = 0
    /// Gray, for a project that is not the open one.
    var muted = false

    var body: some View {
        if let j = Jelly.chosen(look.icon) { MovingIcon(jelly: j, plain: muted, color: look.color, size: size * 1.15, plays: plays).foregroundStyle(.secondary) }
        else if let e = look.icon, !e.hasPrefix("jelly:") { Text(verbatim: e).font(.system(size: size)).grayscale(muted ? 1 : 0).opacity(muted ? 0.6 : 1) }
        else {
            Text(verbatim: look.title.trimmingCharacters(in: .whitespaces).prefix(1).uppercased())
                .font(.system(size: size * 0.9, weight: .semibold, design: .rounded)).foregroundStyle(muted ? AnyShapeStyle(.secondary) : AnyShapeStyle(look.tint(slug)))
        }
    }
}

struct ProjectIcon: View {
    @Environment(AppModel.self) private var model
    let project: String
    let size: Double
    var plays = 0
    var muted = false

    var body: some View { ProjectMark(look: model.look(project), slug: project, size: size, plays: plays, muted: muted) }
}

/// Name, colour and icon, for new projects and for those that exist.
struct ProjectLookEditor: View {
    @Binding var look: ProjectLook
    let slug: String
    /// Return chooses an emoji then, so it must not press the button of the window.
    @Binding var isSearching: Bool
    @State private var wanted = ""
    @State private var names: EmojiNames?
    @FocusState private var searches: Bool

    private static let emojis = ["🎨", "🖼️", "✏️", "📚", "🧪", "🔬", "🛠️", "🏗️", "🌱", "🌍", "🏔️", "🌊",
                                 "☀️", "🌙", "⭐️", "🔥", "🍕", "🍷", "🐱", "🐶", "🎬", "🎮", "🎯", "❤️"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 12)

    var body: some View {
        let tint = look.tint(slug)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ProjectMark(look: look.cleanTitle.isEmpty && look.icon == nil ? ProjectLook(title: "?", color: look.color) : look, slug: slug, size: 28)
                    .frame(width: 52, height: 52).background(tint.opacity(0.2), in: .rect(cornerRadius: 13))
                    .accessibilityHidden(true)
                TextField("Project name", text: $look.title).textFieldStyle(.roundedBorder).controlSize(.large)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Color").font(.callout).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button { look.color = nil } label: {
                        Text("Auto").font(.callout).padding(.horizontal, 9).frame(height: 24)
                            .background(.primary.opacity(look.color == nil ? 0.12 : 0.05), in: .capsule).contentShape(.capsule)
                    }
                    .buttonStyle(.plain).help("The icon's own color").accessibilityAddTraits(look.color == nil ? .isSelected : [])
                    ForEach(ProjectColor.allCases, id: \.self) { c in
                        Button { look.color = c } label: {
                            Circle().fill(c.color).frame(width: 20, height: 20).padding(3)
                                .overlay { if look.color == c { Circle().strokeBorder(c.color, lineWidth: 1.5) } }
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain).help(Text(c.name)).accessibilityLabel(Text(c.name))
                        .accessibilityAddTraits(look.color == c ? .isSelected : [])
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Icon").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Use the initial") { look.icon = nil }.buttonStyle(.link).font(.callout).opacity(look.icon == nil ? 0 : 1).disabled(look.icon == nil)
                }
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(Jelly.forProjects, id: \.0) { icon, name in
                        Choice(isSelected: look.icon == "jelly:\(icon)", tint: tint, name: Text(name)) { look.icon = "jelly:\(icon)" } label: { plays in
                            MovingIcon(jelly: icon, color: look.color, size: 21, plays: plays)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Emoji").font(.callout).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Search all the emojis", text: $wanted).textFieldStyle(.plain).focused($searches)
                        .onSubmit { if let e = found.first { look.icon = e } }
                    if !wanted.isEmpty {
                        Button { wanted = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).contentShape(.rect) }
                            .buttonStyle(.plain).help("Clear").accessibilityLabel("Clear")
                    }
                }
                .padding(.horizontal, 9).frame(height: 28)
                .background(.primary.opacity(0.06), in: .rect(cornerRadius: 8))
                // Always two rows, so that nothing moves while the user types.
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(found, id: \.self) { e in
                            Choice(isSelected: look.icon == e, tint: tint, name: Text(verbatim: e)) { look.icon = e } label: { _ in Text(verbatim: e).font(.system(size: 19)) }
                        }
                    }
                }
                .frame(height: 68).scrollIndicatorsFlash(trigger: wanted)
                .overlay { if found.isEmpty, names != nil { Text("No emoji with this name").font(.callout).foregroundStyle(.secondary) } }
            }
        }
        .onChange(of: searches) { isSearching = searches }
        .task { names = await Task.detached { [l = AppLanguage.running] in EmojiNames(language: l) }.value }
    }

    /// Without a search, some to start from. One chosen elsewhere comes first.
    private var found: [String] {
        guard wanted.allSatisfy(\.isWhitespace) else { return names?.find(wanted) ?? [] }
        let other = look.icon.flatMap { $0.hasPrefix("jelly:") || Self.emojis.contains($0) ? nil : $0 }
        return (other.map { [$0] } ?? []) + Self.emojis.prefix(other == nil ? 24 : 23)
    }
}

private struct Choice<Label: View>: View {
    let isSelected: Bool
    let tint: Color
    let name: Text
    let action: () -> Void
    @ViewBuilder let label: (Int) -> Label
    @State private var plays = 0
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label(plays).frame(maxWidth: .infinity, minHeight: 33)
                .background(isSelected ? AnyShapeStyle(tint.opacity(0.22)) : AnyShapeStyle(.primary.opacity(hovering ? 0.06 : 0)), in: .rect(cornerRadius: 8))
                .overlay { if isSelected { RoundedRectangle(cornerRadius: 8).strokeBorder(tint.opacity(0.7), lineWidth: 1.5) } }
                .contentShape(.rect)
        }
        .buttonStyle(.jelly)
        .onHover { hovering = $0; if $0 { plays += 1 } }
        .help(name).accessibilityLabel(name).accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The project a window of the sidebar is about.
struct ChosenProject: Identifiable { let id: String }

/// Changes how an existing project looks. Its files and its slug stay the same.
struct CustomizeProjectSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: String
    @State var look: ProjectLook
    @State private var isSearching = false

    var body: some View {
        let taken = model.isTaken(look.cleanTitle, except: project)
        VStack(alignment: .leading, spacing: 14) {
            Text("Customize the project").font(.title2.bold())
            ProjectLookEditor(look: $look, slug: project, isSearching: $isSearching)
            Text(taken ? "A project with this name already exists" : "Its folder and its branch keep the name “\(project)”.")
                .font(.callout).foregroundStyle(taken ? Color.red : .secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { model.change(project) { $0.take(look) }; dismiss() }.keyboardShortcut(isSearching ? nil : .defaultAction)
                    .disabled(look.cleanTitle.isEmpty || taken)
            }
        }
        .padding(20).frame(width: 480)
    }
}

extension Color {
    init?(hex: String) {
        guard hex.count == 6, let v = Int(hex, radix: 16) else { return nil }
        self.init(red: Double(v >> 16) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}
