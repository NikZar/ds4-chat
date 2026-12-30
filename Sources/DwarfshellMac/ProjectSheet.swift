import DwarfshellCore
import SwiftUI

/// Everything about one project, in one place.
struct ProjectSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        var id: Self { self }
        case files, sites, doors, sessions, versions, repository, keys
        var title: LocalizedStringResource {
            switch self {
            case .files: "Files"
            case .sites: "Sites"
            case .doors: "Doors"
            case .sessions: "Programs"
            case .versions: "Versions"
            case .repository: "Repository"
            case .keys: "Keys"
            }
        }
        var icon: Jelly {
            switch self {
            case .files: .files
            case .sites: .globe
            case .doors: .puzzle
            case .sessions: .terminal
            case .versions: .history
            case .repository: .repository
            case .keys: .key
            }
        }
    }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: String
    @State var tab = Tab.files
    /// The one to show first among the programs.
    var program: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(verbatim: model.title(project)).font(.title2.bold()).lineLimit(1)
                Spacer()
                ConfirmationMenu(project: project)
            }
            HStack(spacing: 6) {
                ForEach(model.isLight(project) ? [.files, .sites, .doors, .sessions, .versions] : Tab.allCases, id: \.self) { t in
                    TabButton(tab: t, isSelected: tab == t) { tab = t }
                }
            }
            Group {
                // The address of the code and the keys stay on the Mac: they can be changed at any time.
                if tab != .repository, tab != .keys, tab != .doors, tab != .sessions, !works { EnvironmentCard(project: project) } else { switch tab {
                case .files: if let f = model.settings(project).lightFolder { LightFolderView(project: project, folder: f) } else { ProjectFilesView(project: project) }
                case .sites: SitesView(project: project)
                case .doors: DoorsView(project: project)
                case .sessions: SessionsView(project: project, selected: program)
                case .versions: VersionsView(project: project)
                case .repository: RepositoryView(project: project)
                case .keys: KeysView(project: project)
                } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack { Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20)
        // The page that the agent sees needs room.
        .frame(width: 620, height: tab == .sessions && model.engine.sessions.on(project).contains(where: \.isBrowser) ? 740 : 560)
        .task { await model.setup.refresh(project) }
    }

    private var works: Bool { [.ready, .unknown].contains(model.setup.state(project)) }
}

private struct TabButton: View {
    let tab: ProjectSheet.Tab
    let isSelected: Bool
    let action: () -> Void
    @State private var plays = 0

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) { MovingIcon(jelly: tab.icon, size: 22, plays: plays); Text(tab.title).font(.callout) }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(.primary.opacity(isSelected ? 0.08 : 0), in: .rect(cornerRadius: 10))
                .contentShape(.rect)
        }
        .buttonStyle(.jelly).foregroundStyle(isSelected ? .primary : .secondary)
        .onHover { if $0 { plays += 1 } }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// How much the app asks in one project.
struct ConfirmationMenu: View {
    @Environment(AppModel.self) private var model
    let project: String
    var short = false
    @State private var isOpen = false
    @State private var explains = false

    var body: some View {
        let all = model.settings(project).confirmsEverything
        let title: LocalizedStringResource = all ? "Asks every time" : "Works on its own"
        let icon = all ? Jelly.approval : .agent
        Button { isOpen.toggle() } label: {
            if short { Image(jelly: icon, plain: true) } else { Label(title, jelly: icon, plain: true).labelStyle(.titleAndIcon) }
        }
        .fixedSize().accessibilityLabel(Text(title))
        .help("How much the agent does on its own")
        .popover(isPresented: $isOpen, arrowEdge: .top) {
            AutonomyChoice(asksAlways: all, isLight: model.isLight(project)) { v in
                model.change(project) { $0.confirmsEverything = v }
                isOpen = false
            } explain: { isOpen = false; explains = true }
        }
        .sheet(isPresented: $explains) { AutonomyGuide(limit: model.commandsPerRequest, isLight: model.isLight(project)) }
    }
}

/// The two ways of working, each with what it means, and what never changes.
struct AutonomyChoice: View {
    let asksAlways: Bool
    var isLight = false
    let choose: (Bool) -> Void
    let explain: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ChoiceRow(title: "Works on its own", detail: isLight ? "Runs commands and changes the files in your folder without asking. For every new site it still asks."
                      : "Runs commands and changes the project's files without asking. For the web, the choice beside this one holds.",
                   jelly: .agent, isChosen: !asksAlways) { choose(false) }
            ChoiceRow(title: "Asks every time", detail: "Waits for your yes before every command, even just to read a file.",
                   jelly: .approval, isChosen: asksAlways) { choose(true) }
            Divider().padding(.vertical, 4)
            ChoiceFooter(text: isLight ? "Either way the agent works on your real files, on the Mac: macOS keeps it inside the project's folder, and hides your other files from it."
                         : "Either way the agent is isolated from the Mac: it works only in the project's environment. It never touches the Mac's files, and sees only the copies you give it.", explain: explain)
        }
        .padding(8).frame(width: 360)
    }
}

/// What holds whatever the user picks, and the way to the full explanation.
struct ChoiceFooter: View {
    let text: LocalizedStringResource
    let explain: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(jelly: .package, size: 18).frame(width: 20)
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: explain) { Image(systemName: "info.circle").font(.system(size: 16)).contentShape(.rect) }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help("How it works and what the limits are").accessibilityLabel("How it works and what the limits are")
        }
        .padding(.horizontal, 10).padding(.bottom, 6)
    }
}

/// One choice, with what it means under its name.
struct ChoiceRow: View {
    let title: LocalizedStringResource
    let detail: LocalizedStringResource
    let jelly: Jelly
    let isChosen: Bool
    let action: () -> Void
    @State private var isOver = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(jelly: jelly, size: 18).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.medium)
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "checkmark").fontWeight(.semibold).opacity(isChosen ? 1 : 0).accessibilityHidden(true)
            }
            .padding(10).contentShape(.rect)
            .background(.primary.opacity(isOver ? 0.08 : 0), in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain).onHover { isOver = $0 }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Copies made before each request.
struct VersionsView: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var all: [Snapshot]?
    @State private var problem: String?
    @State private var chosen: String?

    var body: some View {
        let busy = model.engine.activity != .idle
        VStack(alignment: .leading, spacing: 12) {
            Text(model.isLight(project) ? "A copy of the folder before each of your requests that uses commands. The last 20 are kept. On the same disk, only what changes takes room."
                 : "A copy of the files before each of your requests that uses commands. The last 20 are kept, up to 4 GB. They do not include programs installed in the system.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List(all ?? []) { s in
                HStack {
                    VStack(alignment: .leading) {
                        Text(s.date, format: .dateTime.weekday().day().month().hour().minute())
                        Text(label(s)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(s.bytes.formatted(.byteCount(style: .file))).foregroundStyle(.secondary)
                    Button("Restore…") { chosen = s.id }.disabled(busy)
                }
            }
            .overlay {
                if all?.isEmpty == true { ContentUnavailableView("No copies yet", jelly: .history) }
                if all == nil, problem == nil { ProgressView() }
            }
            if let problem { Label(problem, jelly: .warning).foregroundStyle(.red) }
        }
        .task(id: busy) {
            guard !busy else { return }
            do { all = try await model.places.snapshots(of: project); problem = nil } catch { problem = error.localizedDescription }
        }
        .restoreDialog($chosen, project: project)
    }

    private func label(_ s: Snapshot) -> String {
        for c in model.engine.conversations where c.project == project {
            if let m = c.messages.first(where: { $0.snapshot == s.id }) { return String(localized: "Before: \(Conversation.title(from: m.text))") }
        }
        return String(localized: "Before a restore, or from a deleted chat")
    }
}

extension View {
    func restoreDialog(_ id: Binding<String?>, project: String) -> some View { modifier(RestoreDialog(id: id, project: project)) }
}

private struct RestoreDialog: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var id: String?
    let project: String

    func body(content: Content) -> some View {
        content.confirmationDialog("Restore the files to this copy?", isPresented: Binding { id != nil } set: { if !$0 { id = nil } }, presenting: id) { s in
            Button("Restore") { model.restore(s, project: project) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(model.isLight(project) ? "Everything in the folder of “\(model.title(project))” goes back to how it was then, including what you have changed yourself. The app saves the current version first, so you can change your mind."
                 : "All the files of “\(model.title(project))” go back to how they were then, including those changed by other chats. The app saves the current version first, so you can change your mind.")
        }
    }
}
