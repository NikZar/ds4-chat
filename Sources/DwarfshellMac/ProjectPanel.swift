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
        case .sites: "Firewall"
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
    /// Its own colour, unlike that of every other section: the icon takes it when the section is open or under the pointer,
    /// and so does its part in the drawing of where the agent works. No orange, which says that something needs a look.
    var tint: String {
        switch self {
        case .activity: "FF6F9F"
        case .programs: "339CFF"
        case .browser: "17C3D6"
        case .files: "6470FF"
        case .versions: "93D24A"
        case .repository: "A86BFF"
        case .sites: "22CA91"
        case .keys: "FFC544"
        case .doors: "E667E0"
        }
    }
    var color: Color { Color(hex: tint) ?? .accentColor }
    /// For its icon: nothing to change where the icon already has that colour, so that it keeps the colours of its own movement.
    var ink: String? { icon.mainColor == tint ? nil : tint }
    /// They need the environment. The code's address, the keys and the doors stay on the Mac and can change at any time.
    var needsEnvironment: Bool { [.files, .versions, .sites].contains(self) }
    /// They say themselves that the environment is not ready.
    var showsEnvironmentCard: Bool { needsEnvironment || self == .browser }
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
    /// The sites the project went to: one list for "Activity" and for the drawing of the place.
    @State private var visited = VisitedSites()
    @AppStorage("showsIsolation") private var showsDrawing = true
    /// When "Activity" was last in front of the user, and the commands stopped for their time since then.
    @State private var looked = Date()
    @State private var stopped = 0
    /// Whether the panel is at least `roomy` high. Under that the drawing would leave the section too little room, so it does not show.
    @State private var isRoomy = true
    static let roomy = 680.0

    var body: some View {
        let section = model.section(of: project)
        let ready = [.ready, .unknown].contains(model.setup.state(project)), worksHere = model.live(of: project).work != nil
        let runs = model.engine.activity == .running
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
            // The drawing keeps its size: what gives way in a low window is the section, which scrolls.
            IsolationLine(project: project, visited: visited, fits: isRoomy).layoutPriority(1)
            // Once in every section: those that need the environment show the card in place of what they hold.
            if !section.showsEnvironmentCard, ![.ready, .unknown].contains(model.setup.state(project)) {
                EnvironmentCard(project: project).padding(.horizontal, 12).padding(.top, 10)
            }
            SectionBar(project: project, selected: section, stopped: stopped > 0, refused: visited.refusedUnseen > 0)
            HStack(alignment: .firstTextBaseline) {
                Text(section.title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if SectionWindow.has(section) { SectionWindowButton(section: section, project: project) }
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
            if section == .activity { ActivityView(project: project, chat: chat, visited: visited) } else {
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
        .onGeometryChange(for: Bool.self) { $0.size.height >= Self.roomy } action: { isRoomy = $0 }
        .task { await model.setup.refresh(project) }
        // What happened since the user last looked lights a dot on its section. Counted when the agent passes from one step to the
        // next, not at every word it writes.
        .onChange(of: model.engine.activity) {
            stopped = section == .activity ? 0 : ActivityEntry.stoppedForTime(in: model.engine.conversations, project: project, since: looked)
        }
        .onChange(of: section, initial: true) { old, new in
            if old == .activity || new == .activity { looked = Date(); stopped = 0 }
            if [old, new].contains(where: { [.activity, .sites].contains($0) }) { visited.looked() }
        }
        .onChange(of: visited.web) { if [.activity, .sites].contains(section) { visited.looked() } }
        .onChange(of: project) { looked = Date(); stopped = 0 }
        // Read while "Activity" shows it, and while the agent works here under the drawing: otherwise nobody looks and little changes.
        // It starts anew when a command starts and when it ends, so that what a command reached is read then, not a pause later.
        .task(id: [project, "\(ready)", "\(worksHere)", "\(showsDrawing)", "\(section == .activity)", "\(runs)"]) {
            await visited.watch(project, in: model.places) { model.section(of: project) == .activity || (showsDrawing && worksHere) }
                pause: { .seconds(model.engine.activity == .running ? 2 : 10) }
        }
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

/// The icon of what is open has its colour, and so has the one under the pointer. Each section has its own.
private struct SectionBar: View {
    @Environment(AppModel.self) private var model
    let project: String
    let selected: ProjectSection
    /// Since the user last looked: a command stopped for its time, a site refused.
    let stopped: Bool
    let refused: Bool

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
        case .activity: stopped && selected != .activity ? .news("A command was stopped for its time") : nil
        case .sites: refused && ![.activity, .sites].contains(selected) ? .news("A site was refused") : nil
        case .programs: on.contains { !$0.isBrowser } ? .on : nil
        case .browser: on.contains(where: \.isBrowser) ? .on : nil
        case .files: model.filesWork(project).problem != nil || model.filesWork(project).conflict != nil ? .problem : nil
        case .repository: model.repositoryProblems[project] != nil || model.repositoryWork(project).problem != nil ? .problem : nil
        case .doors: model.settings(project).doors.contains(where: \.needsAccess) ? .problem : nil
        default: nil
        }
    }
}

private enum SectionMark: Equatable {
    case on, problem
    /// Something happened there since the user last looked: it goes out when they look.
    case news(LocalizedStringResource)
    var color: Color { self == .on ? .green : .orange }
    var words: Text {
        switch self {
        case .on: Text("On")
        case .problem: Text("Needs a look")
        case .news(let what): Text(what)
        }
    }
}

private struct SectionButton: View {
    let section: ProjectSection
    let isSelected: Bool
    let mark: SectionMark?
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var isOver = false
    @State private var plays = 0

    /// The name, and what is new there if the dot says so.
    private var help: Text {
        if case .news(let what) = mark { Text(verbatim: "\(String(localized: section.title)): \(String(localized: what))") } else { Text(section.title) }
    }

    var body: some View {
        Button(action: action) {
            MovingIcon(jelly: section.icon, plain: !isSelected && !isOver, hex: section.ink, size: 18, plays: plays, isOver: isOver)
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
        .help(help).accessibilityLabel(Text(section.title))
        .accessibilityValue(mark?.words ?? Text(verbatim: "")).accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
