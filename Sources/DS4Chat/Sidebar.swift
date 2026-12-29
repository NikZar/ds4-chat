import DS4ChatCore
import SwiftUI

/// Favourite projects on top, always at hand. Below, either every chat or the
/// chats of the project that is open.
struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @AppStorage("showsSidebar") private var showsSidebar = true
    @State private var deleting: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                BarButton(title: "Hide Sidebar", icon: .sidebar) { showsSidebar = false }
                Spacer()
            }
            .padding(.leading, WindowLayout.buttons)
            .frame(height: WindowLayout.bar)
            .titleArea()
            if !model.favorites.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4), spacing: 7) {
                    ForEach(model.favorites, id: \.self) { ProjectTile(project: $0) }
                }
                .padding(.top, 4).padding(.bottom, 6)
            }
            if let p = model.openProject { ProjectHeader(project: p) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if model.openProject == nil {
                        let others = model.projects.filter { !model.favorites.contains($0) }
                        if !others.isEmpty {
                            SidebarTitle("Projects")
                            ForEach(others, id: \.self) { ProjectRow(project: $0) }
                        }
                        SidebarTitle("Recent")
                    }
                    ForEach(model.listed) { c in ChatRow(chat: c, showsProject: model.openProject == nil) { deleting = c.id } }
                }
                .padding(.bottom, 10)
            }
            .scrollIndicators(.never)
            SidebarFooter()
        }
        .padding(.leading, 10)
        .confirmationDialog("Delete this chat? This cannot be undone.",
                            isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }) {
            Button("Delete", role: .destructive) { if let deleting { model.delete(deleting) } }
        }
    }
}

/// Always in reach, however long the list is.
private struct SidebarFooter: View {
    @Environment(AppModel.self) private var model
    @State private var newChatPlays = 0
    @State private var settingsPlays = 0
    @State private var overNewChat = false
    @State private var overSettings = false

    var body: some View {
        VStack(spacing: 8) {
            // Edge to edge, past the sidebar's own margin.
            Divider().padding(.leading, -10)
            HStack(spacing: 4) {
                Button { model.newChat() } label: {
                    HStack(spacing: 7) {
                        MovingIcon(jelly: .canvas, size: 20, plays: newChatPlays)
                        Text("New chat").fontWeight(.medium).lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 10).padding(.trailing, 13).frame(height: 34)
                    .background(Color.iconModelButton, in: .rect(cornerRadius: 9))
                    // All of it: the icon has the same blue inside.
                    .brightness(overNewChat ? -0.05 : 0)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).fixedSize()
                .onHover { overNewChat = $0; if $0 { newChatPlays += 1 } }
                .help("New chat (⌘N)")
                Spacer(minLength: 0)
                SettingsLink {
                    MovingIcon(jelly: .settings, plain: true, size: 18, plays: settingsPlays).frame(width: 34, height: 34)
                        .background(.primary.opacity(overSettings ? 0.08 : 0), in: .rect(cornerRadius: 9))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .onHover { overSettings = $0; if $0 { settingsPlays += 1 } }
                .help("Settings (⌘,)").accessibilityLabel("Settings")
            }
        }
        .padding(.bottom, WindowLayout.gap)
    }
}

private struct SidebarTitle: View {
    let text: LocalizedStringResource
    init(_ text: LocalizedStringResource) { self.text = text }
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).padding(.leading, 8).padding(.top, 12).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One line of the sidebar. The open one looks like a piece of the card.
private struct SidebarRow<Label: View>: View {
    @Environment(\.colorScheme) private var scheme
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { label }
                .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                    if isSelected { shape.fill(scheme == .dark ? Color.white.opacity(0.13) : .white.opacity(0.9)).shadow(color: .black.opacity(0.08), radius: 1.5, y: 0.5) }
                    else if hovering { shape.fill(.primary.opacity(0.05)) }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ProjectRow: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        SidebarRow(isSelected: false) { model.open(project) } label: {
            ProjectIcon(project: project, size: 15).frame(width: 20)
            Text(verbatim: project).fontWeight(.medium).lineLimit(1)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            Spacer(minLength: 0)
            Waiting(project: project)
        }
        .contextMenu { ProjectActions(project: project) }
    }
}

private struct ChatRow: View {
    @Environment(AppModel.self) private var model
    let chat: Conversation
    let showsProject: Bool
    let delete: () -> Void
    @State private var hovering = false

    var body: some View {
        let title = chat.title.isEmpty ? String(localized: "New chat") : chat.title
        let canDelete = hovering && !chat.messages.isEmpty
        SidebarRow(isSelected: model.selection == chat.id) { model.selection = chat.id } label: {
            Group {
                if showsProject, let p = chat.project { ProjectIcon(project: p, size: 15) }
                else { Image(jelly: .thread, plain: true).foregroundStyle(.secondary) }
            }
            .frame(width: 20)
            Text(verbatim: title).lineLimit(1)
            Spacer(minLength: canDelete ? 24 : 0)
            if canDelete { EmptyView() }
            else if model.engine.waitsForUser(chat.id) {
                Image(jelly: .circleAlert).accessibilityLabel("Waiting for your answer")
            } else if model.engine.activeConversation == chat.id { ProgressView().controlSize(.mini) }
            else if model.unread.contains(chat.id) { UnreadDot() }
        }
        .overlay(alignment: .trailing) {
            if canDelete {
                Button("Delete…", jelly: .trash, plain: true) { delete() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(width: 24, height: 24).background(.primary.opacity(0.07), in: .rect(cornerRadius: 6))
                    .padding(.trailing, 5).help("Delete This Chat…")
            }
        }
        .onHover { hovering = $0 }
        .help(chat.project.map { "\(title) — \($0)" } ?? title)
        .contextMenu { if !chat.messages.isEmpty { Button("Delete…", role: .destructive, action: delete) } }
    }
}

/// The green of the lit monolith in the app's icon.
private struct UnreadDot: View {
    var body: some View {
        Circle().fill(Color.iconUnread).frame(width: 8, height: 8).frame(width: 16)
            .accessibilityLabel("Unread reply")
    }
}

/// Shows that one of the project's chats needs the user, is at work, or has an answer to read.
private struct Waiting: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        if let c = model.engine.conversation(model.engine.activeConversation), c.project == project {
            if model.engine.waitsForUser(c.id) {
                Image(jelly: .circleAlert).accessibilityLabel("Waiting for your answer")
            } else { ProgressView().controlSize(.mini) }
        } else if model.engine.conversations.contains(where: { $0.project == project && model.unread.contains($0.id) }) { UnreadDot() }
    }
}

private struct ProjectTile: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var plays = 0

    var body: some View {
        let isOpen = model.openProject == project
        let tint = Jelly.chosen(model.settings(project).emoji)?.tint ?? ProjectIcon.color(project)
        Button { model.open(project) } label: {
            ProjectIcon(project: project, size: 22, plays: plays)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(isOpen ? AnyShapeStyle(tint.opacity(0.2)) : AnyShapeStyle(.primary.opacity(0.06)), in: .rect(cornerRadius: 11))
                .overlay { if isOpen { RoundedRectangle(cornerRadius: 11).strokeBorder(tint.opacity(0.7), lineWidth: 1.5) } }
                .overlay(alignment: .topTrailing) { Waiting(project: project).padding(4) }
                .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .onHover { if $0 { plays += 1 } }
        .help(project)
        .accessibilityLabel("Project \(project)")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .contextMenu { ProjectActions(project: project) }
    }
}

/// The chosen icon, or the first letter in the project's own colour.
struct ProjectIcon: View {
    @Environment(AppModel.self) private var model
    let project: String
    let size: Double
    /// Grows when the icon should move.
    var plays = 0

    var body: some View {
        let chosen = model.settings(project).emoji
        if let j = Jelly.chosen(chosen) { MovingIcon(jelly: j, size: size * 1.15, plays: plays) }
        else if let e = chosen, !e.hasPrefix("jelly:") { Text(e).font(.system(size: size)) }
        else {
            Text(project.prefix(1).uppercased()).font(.system(size: size * 0.9, weight: .semibold, design: .rounded))
                .foregroundStyle(Self.color(project))
        }
    }

    /// The same at every launch, unlike hashValue.
    static func color(_ project: String) -> Color {
        let all: [Color] = [.blue, .purple, .pink, .orange, .green, .teal, .indigo, .red]
        return all[project.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % all.count]
    }
}

private struct ProjectHeader: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("All chats", systemImage: "chevron.left") { model.openProject = nil }
                .buttonStyle(.plain).font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ProjectIcon(project: project, size: 16)
                Text(verbatim: project).font(.headline).lineLimit(1)
                Spacer()
                let star = model.settings(project).favoriteSince != nil
                Button(star ? "Remove from Favorites" : "Add to Favorites", jelly: .star, plain: !star) {
                    model.change(project) { $0.favoriteSince = star ? nil : Date() }
                }
                .labelStyle(.iconOnly).buttonStyle(.plain).help(star ? "Remove from Favorites" : "Keep at the Top of the Sidebar")
                Menu("More", jelly: .more, plain: true) { ProjectActions(project: project) }
                    .labelStyle(.iconOnly).menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 8)
    }
}

private struct ProjectActions: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        let s = model.settings(project)
        Button(inMenu: s.favoriteSince == nil ? "Add to Favorites" : "Remove from Favorites", jelly: .star, plain: s.favoriteSince != nil) {
            model.change(project) { $0.favoriteSince = s.favoriteSince == nil ? Date() : nil }
        }
        Menu("Icon") {
            Button("Initial of the name") { model.change(project) { $0.emoji = nil } }
            Divider()
            ForEach(Jelly.forProjects, id: \.0) { icon, name in
                Button(inMenu: name, jelly: icon) { model.change(project) { $0.emoji = "jelly:\(icon)" } }
            }
        }
    }
}
