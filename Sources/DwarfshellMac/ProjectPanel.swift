import DS4Link
import DwarfshellCore
import SwiftUI

/// What the panel on the right can show of a project.
enum ProjectSection: String, CaseIterable, Identifiable {
    case activity, programs, browser, files, versions, repository, sites, doors, keys
    var id: Self { self }

    /// What happens now, what the project is made of, what it may do.
    static let groups: [[Self]] = [[.activity, .programs, .browser], [.files, .versions, .repository], [.sites, .keys, .doors]]
    /// A light project has neither a browser nor a repository or keys of its own.
    static func groups(isLight: Bool) -> [[Self]] { isLight ? [[.activity, .programs], [.files, .versions], [.sites, .doors]] : groups }

    var title: LocalizedStringResource {
        switch self {
        case .activity: "Activity"
        case .programs: "Programs"
        case .browser: "Browser"
        case .files: "Files"
        case .versions: "Versions"
        case .repository: "Repository"
        case .sites: "Sites"
        case .doors: "Doors"
        case .keys: "Keys"
        }
    }
    var icon: Jelly {
        switch self {
        case .activity: .activity
        case .programs: .terminal
        case .browser: .globe
        case .files: .files
        case .versions: .history
        case .repository: .repository
        case .sites: .guardrails
        case .doors: .puzzle
        case .keys: .key
        }
    }
    /// They need the environment. The code's address, the keys and the doors stay on the Mac and can change at any time.
    var needsEnvironment: Bool { [.files, .versions, .sites].contains(self) }
}

extension EnvironmentValues {
    /// In a column: what is side by side elsewhere goes one under the other.
    @Entry var isNarrow = false
}

/// Everything about one project, beside the chat. The icons on top choose what it shows.
struct ProjectPanel: View {
    @Environment(AppModel.self) private var model
    let project: String
    let chat: UUID?

    var body: some View {
        let section = model.section(of: project)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ProjectIcon(project: project, size: 16)
                Text(verbatim: model.title(project)).font(.headline).lineLimit(1).allowsHitTesting(false)
                Spacer(minLength: 4)
                ConfirmationMenu(project: project).buttonStyle(.plain).font(.callout).foregroundStyle(.secondary)
                BarButton(title: "Hide the project", icon: .close) { model.showsPanel = false }
            }
            .padding(.leading, 16).padding(.trailing, 10)
            .cardBar()
            SectionBar(project: project, selected: section)
            Text(section.title).font(.title3.weight(.semibold)).padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            if section == .activity { ActivityView(project: project, chat: chat) } else {
                GeometryReader { g in
                    // Lists take the room there is. In a low window all of it scrolls.
                    ScrollView {
                        content(section).padding(.horizontal, 16).padding(.bottom, 16)
                            .frame(width: g.size.width, height: max(g.size.height, 400), alignment: .topLeading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .environment(\.isNarrow, true)
        .task { await model.setup.refresh(project) }
    }

    @ViewBuilder private func content(_ section: ProjectSection) -> some View {
        if section.needsEnvironment, ![.ready, .unknown].contains(model.setup.state(project)) { EnvironmentCard(project: project) } else {
            switch section {
            case .activity: EmptyView()
            case .programs: SessionsView(project: project)
            case .browser: BrowserView(project: project)
            case .files: if let f = model.settings(project).lightFolder { LightFolderView(project: project, folder: f) } else { ProjectFilesView(project: project) }
            case .versions: VersionsView(project: project)
            case .repository: RepositoryView(project: project)
            case .sites: SitesView(project: project)
            case .doors: DoorsView(project: project)
            case .keys: KeysView(project: project)
            }
        }
    }
}

/// Only the icon of what is open has colours.
private struct SectionBar: View {
    @Environment(AppModel.self) private var model
    let project: String
    let selected: ProjectSection

    var body: some View {
        let groups = ProjectSection.groups(isLight: model.isLight(project))
        HStack(spacing: 0) {
            ForEach(groups, id: \.self) { g in
                if g != groups.first { Rectangle().fill(.separator).frame(width: 1, height: 16).padding(.horizontal, 3).accessibilityHidden(true) }
                ForEach(g) { s in SectionButton(section: s, isSelected: s == selected, mark: mark(s)) { model.show(s) } }
            }
        }
        .padding(3)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 11))
        .padding(.horizontal, 10).padding(.top, 10)
        .accessibilityElement(children: .contain).accessibilityLabel(Text("Sections of the project"))
    }

    private func mark(_ s: ProjectSection) -> SectionMark? {
        let on = model.engine.sessions.on(project)
        return switch s {
        case .programs: on.contains { !$0.isBrowser } ? .on : nil
        case .browser: on.contains(where: \.isBrowser) ? .on : nil
        case .files: model.filesWork(project).problem != nil || model.filesWork(project).conflict != nil ? .problem : nil
        case .repository: model.repositoryProblems[project] != nil || model.repositoryWork(project).problem != nil ? .problem : nil
        case .doors: model.settings(project).doors.contains(where: \.needsAccess) ? .problem : nil
        default: nil
        }
    }
}

private enum SectionMark {
    case on, problem
    var color: Color { self == .on ? .green : .orange }
    var words: Text { self == .on ? Text("On") : Text("Needs a look") }
}

private struct SectionButton: View {
    let section: ProjectSection
    let isSelected: Bool
    let mark: SectionMark?
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var isOver = false
    @State private var plays = 0

    var body: some View {
        Button(action: action) {
            MovingIcon(jelly: section.icon, plain: !isSelected, size: 18, plays: plays, isOver: isOver)
                .overlay(alignment: .topTrailing) { if let mark { Circle().fill(mark.color).frame(width: 6, height: 6).offset(x: 5, y: -2) } }
                .frame(maxWidth: .infinity).frame(height: 28)
                .background {
                    RoundedRectangle(cornerRadius: 8).fill(isSelected ? (scheme == .dark ? Color.white.opacity(0.16) : .white) : .primary.opacity(isOver ? 0.07 : 0))
                        .shadow(color: .black.opacity(isSelected ? 0.16 : 0), radius: 1.5, y: 0.5)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.jelly).foregroundStyle(.secondary)
        .onHover { isOver = $0; if $0 { plays += 1 } }
        .help(Text(section.title)).accessibilityLabel(Text(section.title))
        .accessibilityValue(mark?.words ?? Text(verbatim: "")).accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
