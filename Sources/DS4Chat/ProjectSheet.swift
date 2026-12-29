import DS4ChatCore
import SwiftUI

/// Everything about one project, in one place.
struct ProjectSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        var id: Self { self }
        case files, sites, versions, repository, keys
        var title: LocalizedStringResource {
            switch self {
            case .files: "Files"
            case .sites: "Sites"
            case .versions: "Versions"
            case .repository: "Repository"
            case .keys: "Keys"
            }
        }
        var icon: Jelly {
            switch self {
            case .files: .files
            case .sites: .globe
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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(verbatim: model.title(project)).font(.title2.bold()).lineLimit(1)
                Spacer()
                ConfirmationMenu(project: project)
            }
            HStack(spacing: 6) {
                ForEach(Tab.allCases, id: \.self) { t in
                    TabButton(tab: t, isSelected: tab == t) { tab = t }
                }
            }
            Group {
                // The address of the code and the keys stay on the Mac: they can be changed at any time.
                if tab != .repository, tab != .keys, !works { EnvironmentCard(project: project) } else { switch tab {
                case .files: ProjectFilesView(project: project)
                case .sites: SitesView(project: project)
                case .versions: VersionsView(project: project)
                case .repository: RepositoryView(project: project)
                case .keys: KeysView(project: project)
                } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack { Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20)
        .frame(width: 620, height: 560)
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
        .buttonStyle(.plain).foregroundStyle(isSelected ? .primary : .secondary)
        .onHover { if $0 { plays += 1 } }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// How much the app asks in one project.
struct ConfirmationMenu: View {
    @Environment(AppModel.self) private var model
    let project: String
    var short = false

    var body: some View {
        let all = model.settings(project).confirmsEverything
        let title: LocalizedStringResource = all ? "Confirm every command" : "Confirm at the boundaries"
        let icon = all ? Jelly.approval : .agent
        Menu {
            Picker("Confirmations", selection: Binding { all } set: { v in model.change(project) { $0.confirmsEverything = v } }) {
                Text("At the boundaries: asks only for new sites and for sending").tag(false)
                Text("Every command: always asks before running").tag(true)
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            if short { Image(jelly: icon, plain: true) } else { Label(title, jelly: icon, plain: true).labelStyle(.titleAndIcon) }
        }
        .fixedSize().accessibilityLabel(Text(title))
        .help(all ? "Every command waits for your yes" : "Commands run on their own in the isolated workshop. Before each request the app saves a copy of the files.")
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
            Text("A copy of the files before each of your requests that uses commands. The last 20 are kept, up to 4 GB. They do not include programs installed in the system.")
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
            do { all = try await model.workshop.snapshots(of: project); problem = nil } catch { problem = error.localizedDescription }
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
            Text("All the files of “\(model.title(project))” go back to how they were then, including those changed by other chats. The app saves the current version first, so you can change your mind.")
        }
    }
}
