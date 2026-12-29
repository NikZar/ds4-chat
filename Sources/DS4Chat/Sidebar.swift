import DS4ChatCore
import SwiftUI

/// Favourite projects on top, always at hand. Below, either every chat or the
/// chats of the project that is open.
struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @State private var deleting: UUID?

    var body: some View {
        @Bindable var model = model
        let chats = model.engine.conversations.sorted { $0.updatedAt > $1.updatedAt }
        VStack(spacing: 0) {
            if !model.favorites.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46, maximum: 72), spacing: 8)], spacing: 8) {
                    ForEach(model.favorites, id: \.self) { ProjectTile(project: $0) }
                }
                .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 10)
            }
            if let p = model.openProject { ProjectHeader(project: p) }
            List(selection: $model.selection) {
                if let p = model.openProject {
                    ForEach(chats.filter { $0.project == p }) { row($0, showsProject: false) }
                } else {
                    let others = model.projects.filter { !model.favorites.contains($0) }
                    if !others.isEmpty {
                        Section("Progetti") {
                            ForEach(others, id: \.self) { p in
                                Button { model.open(p) } label: {
                                    HStack { Label(p, systemImage: "shippingbox").lineLimit(1); Spacer(); Waiting(project: p) }
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .contextMenu { ProjectActions(project: p) }
                            }
                        }
                    }
                    Section("Tutte le chat") { ForEach(chats) { row($0, showsProject: true) } }
                }
            }
            .listStyle(.sidebar).scrollContentBackground(.hidden)
        }
        .confirmationDialog("Eliminare questa chat? Non si può annullare.",
                            isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }) {
            Button("Elimina", role: .destructive) { if let deleting { model.delete(deleting) } }
        }
    }

    private func row(_ c: Conversation, showsProject: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(c.title.isEmpty ? "Nuova chat" : c.title).lineLimit(1)
                if showsProject, let p = c.project { Text(p).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            if model.engine.waitsForUser(c.id) {
                Image(systemName: "hand.raised.fill").foregroundStyle(.tint).help("Aspetta una tua risposta")
            } else if model.engine.activeConversation == c.id { ProgressView().controlSize(.mini) }
        }
        .tag(c.id)
        .contextMenu { if !c.messages.isEmpty { Button("Elimina…", role: .destructive) { deleting = c.id } } }
    }
}

/// Shows that one of the project's chats needs the user, or is at work.
private struct Waiting: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        if let c = model.engine.conversation(model.engine.activeConversation), c.project == project {
            if model.engine.waitsForUser(c.id) {
                Image(systemName: "hand.raised.fill").foregroundStyle(.tint).accessibilityLabel("Aspetta una tua risposta")
            } else { ProgressView().controlSize(.mini) }
        }
    }
}

private struct ProjectTile: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        let isOpen = model.openProject == project
        Button { model.open(project) } label: {
            ProjectIcon(project: project, size: 22)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(ProjectIcon.color(project).opacity(isOpen ? 0.32 : 0.14), in: .rect(cornerRadius: 11))
                .overlay { if isOpen { RoundedRectangle(cornerRadius: 11).strokeBorder(ProjectIcon.color(project).opacity(0.8), lineWidth: 1.5) } }
                .overlay(alignment: .topTrailing) { Waiting(project: project).padding(4) }
                .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .help(project)
        .accessibilityLabel("Progetto \(project)")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .contextMenu { ProjectActions(project: project) }
    }
}

/// The chosen emoji, or the first letter in the project's own colour.
struct ProjectIcon: View {
    @Environment(AppModel.self) private var model
    let project: String
    let size: Double

    var body: some View {
        if let e = model.settings(project).emoji { Text(e).font(.system(size: size)) }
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
            Button("Tutte le chat", systemImage: "chevron.left") { model.openProject = nil }
                .buttonStyle(.plain).font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ProjectIcon(project: project, size: 16)
                Text(verbatim: project).font(.headline).lineLimit(1)
                Spacer()
                let star = model.settings(project).favoriteSince != nil
                Button(star ? "Togli dai preferiti" : "Aggiungi ai preferiti", systemImage: star ? "star.fill" : "star") {
                    model.change(project) { $0.favoriteSince = star ? nil : Date() }
                }
                .labelStyle(.iconOnly).buttonStyle(.plain).help(star ? "Togli dai preferiti" : "Tieni in alto nella barra laterale")
                Button("Nuova chat in \(project)", systemImage: "square.and.pencil") { model.newChat() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).help("Nuova chat in questo progetto")
                Menu("Altro", systemImage: "ellipsis") { ProjectActions(project: project) }
                    .labelStyle(.iconOnly).menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
}

private struct ProjectActions: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        let s = model.settings(project)
        Button(s.favoriteSince == nil ? "Aggiungi ai preferiti" : "Togli dai preferiti", systemImage: s.favoriteSince == nil ? "star" : "star.slash") {
            model.change(project) { $0.favoriteSince = s.favoriteSince == nil ? Date() : nil }
        }
        Menu("Icona") {
            Button("Iniziale del nome") { model.change(project) { $0.emoji = nil } }
            Divider()
            ForEach(["🎨", "🌐", "📱", "🧪", "📊", "📝", "🎬", "🛠️", "🚀", "🌱", "📦", "💡"], id: \.self) { e in
                Button(e) { model.change(project) { $0.emoji = e } }
            }
        }
    }
}
