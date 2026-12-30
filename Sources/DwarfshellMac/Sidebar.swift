import DwarfshellCore
import SwiftUI

/// Pinned projects on top, always at hand. Below, either every chat or the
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
            PinnedProjects().padding(.top, 4).padding(.bottom, 6)
            if let p = model.openProject { ProjectHeader(project: p) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if model.openProject == nil {
                        let others = model.projects.filter { !model.pinned.contains($0) }
                        if !others.isEmpty {
                            SidebarTitle("Projects")
                            ForEach(others, id: \.self) { ProjectRow(project: $0) }
                        }
                        SidebarTitle("Recent")
                    }
                    ForEach(model.listed) { c in ChatRow(chat: c, showsProject: model.openProject == nil) { deleting = c.id }
                        // Inside its project.
                        .padding(.leading, model.openProject == nil ? 0 : 14) }
                }
                .padding(.bottom, 10)
            }
            .scrollIndicators(.never)
            SidebarFooter()
        }
        .padding(.leading, 10)
        .sheet(item: Binding { model.customizing } set: { model.customizing = $0 }) { CustomizeProjectSheet(project: $0.id, look: model.look($0.id)) }
        .sheet(item: Binding { model.deletingProject } set: { model.deletingProject = $0 }) { DeleteProjectSheet(project: $0.id) }
        .confirmationDialog("Delete this chat? This cannot be undone.",
                            isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }) {
            Button("Delete", role: .destructive) { if let deleting { model.delete(deleting) } }
        }
    }
}

/// Always in reach, however long the list is.
private struct SidebarFooter: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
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
                    .padding(.leading, 10).padding(.trailing, 13).frame(height: 34)
                    // Without a colour: the icon has its own.
                    .background(.primary.opacity((scheme == .dark ? 0.12 : 0.07) + (overNewChat ? 0.05 : 0)), in: .rect(cornerRadius: 9))
                    .contentShape(.rect)
                }
                .buttonStyle(.jelly).fixedSize()
                .onHover { overNewChat = $0; if $0 { newChatPlays += 1 } }
                .help("New chat (⌘N)")
                Spacer(minLength: 0)
                SpaceGauge()
                Button { model.openSettings() } label: {
                    MovingIcon(jelly: .settings, plain: true, size: 18, plays: settingsPlays).frame(width: 34, height: 34)
                        .background(.primary.opacity(overSettings ? 0.08 : 0), in: .rect(cornerRadius: 9))
                        .contentShape(.rect)
                }
                .buttonStyle(.jelly).foregroundStyle(.secondary)
                .onHover { overSettings = $0; if $0 { settingsPlays += 1 } }
                .help("Settings (⌘,)").accessibilityLabel("Settings")
            }
        }
        .padding(.bottom, WindowLayout.gap)
    }
}

struct SidebarTitle: View {
    let text: LocalizedStringResource
    init(_ text: LocalizedStringResource) { self.text = text }
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).padding(.leading, 8).padding(.top, 12).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Behind what is open: a piece of the card.
private struct SelectedShape: View {
    @Environment(\.colorScheme) private var scheme
    let radius: Double
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(scheme == .dark ? Color.white.opacity(0.13) : .white.opacity(0.9))
            .shadow(color: .black.opacity(0.08), radius: 1.5, y: 0.5)
    }
}

/// One line of the sidebar. The open one looks like a piece of the card, and only its icon has colours.
/// The label receives a number for its icon, which grows when the pointer arrives.
struct SidebarRow<Label: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let label: (Int) -> Label
    @State private var hovering = false
    @State private var plays = 0

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { label(plays) }
                .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .background {
                    if isSelected { SelectedShape(radius: 9) }
                    else if hovering { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(0.05)) }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.jelly)
        .onHover { hovering = $0; if $0 { plays += 1 } }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ProjectRow: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        SidebarRow(isSelected: false) { model.open(project) } label: { plays in
            ProjectIcon(project: project, size: 15, plays: plays, muted: true).frame(width: 20)
            Text(verbatim: model.title(project)).fontWeight(.medium).lineLimit(1)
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
        let isSelected = model.selection == chat.id
        SidebarRow(isSelected: isSelected) { model.selection = chat.id } label: { plays in
            Group {
                if showsProject, let p = chat.project { ProjectIcon(project: p, size: 15, plays: plays, muted: !isSelected) }
                else { MovingIcon(jelly: .thread, plain: !isSelected, plays: plays).foregroundStyle(.secondary) }
            }
            .frame(width: 20)
            Text(verbatim: title).lineLimit(1)
            Spacer(minLength: canDelete ? 24 : 0)
            if canDelete { EmptyView() }
            else if model.engine.waitsForUser(chat.id) {
                Image(jelly: .circleAlert).accessibilityLabel("Waiting for your answer")
            } else if model.engine.activeConversation == chat.id { AtWork() }
            else if model.unread.contains(chat.id) { UnreadDot() }
        }
        .overlay(alignment: .trailing) {
            if canDelete {
                Button("Delete…", jelly: .trash, plain: true) { delete() }
                    .labelStyle(.iconOnly).buttonStyle(.jelly).font(.system(size: 12)).foregroundStyle(.secondary)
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
struct UnreadDot: View {
    var body: some View {
        Circle().fill(Color.iconUnread).frame(width: 8, height: 8).frame(width: 16)
            .accessibilityLabel("Unread reply")
    }
}

/// The agent is at work in a chat. Still, like everything the model does not need while it runs.
private struct AtWork: View {
    var body: some View { Image(jelly: .more, size: 14).frame(width: 16).accessibilityLabel("At work") }
}

/// Shows that one of the project's chats needs the user, is at work, or has an answer to read.
private struct Waiting: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        if let c = model.engine.conversation(model.engine.activeConversation), c.project == project {
            if model.engine.waitsForUser(c.id) {
                Image(jelly: .circleAlert).accessibilityLabel("Waiting for your answer")
            } else { AtWork() }
        } else if model.engine.conversations.contains(where: { $0.project == project && model.unread.contains($0.id) }) { UnreadDot() }
    }
}

struct ProjectTile: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var plays = 0

    var body: some View {
        let isOpen = model.openProject == project
        Button { model.open(project) } label: {
            ProjectIcon(project: project, size: 22, plays: plays, muted: !isOpen)
                .frame(maxWidth: .infinity, minHeight: PinnedLayout.height)
                .background { if isOpen { SelectedShape(radius: 11) } else { RoundedRectangle(cornerRadius: 11).fill(.primary.opacity(0.06)) } }
                .overlay(alignment: .topTrailing) { Waiting(project: project).padding(4) }
                .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.jelly)
        .onHover { if $0 { plays += 1 } }
        .help(model.title(project))
        .accessibilityLabel("Project \(model.title(project))")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .contextMenu { ProjectActions(project: project) }
    }
}

private struct ProjectHeader: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Like the way back from the settings, with its words above those of the rows.
            SidebarRow(isSelected: false) { model.openProject = nil } label: { _ in
                Image(systemName: "chevron.left").font(.caption.weight(.semibold)).frame(width: 20)
                Text("All chats").lineLimit(1)
            }
            .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ProjectIcon(project: project, size: 16).frame(width: 20)
                Text(verbatim: model.title(project)).font(.title3.weight(.semibold)).lineLimit(1)
                Spacer()
                let pinned = model.pinned.contains(project)
                Button(pinned ? "Remove from Pinned" : "Add to Pinned", jelly: .pin, plain: !pinned) { model.pin(project, !pinned) }
                    .labelStyle(.iconOnly).buttonStyle(.jelly).help(pinned ? "Remove from Pinned" : "Keep at the Top of the Sidebar")
                Menu("More", jelly: .more, plain: true) { ProjectActions(project: project) }
                    .labelStyle(.iconOnly).menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            .padding(.horizontal, 8).frame(minHeight: 34)
        }
        .padding(.top, 8).padding(.bottom, 6)
    }
}

private struct ProjectActions: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        let pinned = model.pinned.contains(project)
        Button(inMenu: pinned ? "Remove from Pinned" : "Add to Pinned", jelly: .pin, plain: pinned) { model.pin(project, !pinned) }
        Button(inMenu: "Customize…", jelly: .palette) { model.customizing = ChosenProject(id: project) }
        Divider()
        Button(inMenu: "Delete the project…", jelly: .trash) { model.deletingProject = ChosenProject(id: project) }
    }
}
