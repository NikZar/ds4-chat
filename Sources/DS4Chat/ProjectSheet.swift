import DS4ChatCore
import SwiftUI

/// Everything about one project, in one place.
struct ProjectSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        var id: Self { self }
        case files, sites, versions, repository, keys
        var title: LocalizedStringResource {
            switch self {
            case .files: "File"
            case .sites: "Siti"
            case .versions: "Versioni"
            case .repository: "Repository"
            case .keys: "Chiavi"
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
    @Environment(\.dismiss) private var dismiss
    let project: String
    @State var tab = Tab.files

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(verbatim: project).font(.title2.bold()).lineLimit(1)
                Spacer()
                ConfirmationMenu(project: project)
            }
            HStack(spacing: 6) {
                ForEach(Tab.allCases, id: \.self) { t in
                    TabButton(tab: t, isSelected: tab == t) { tab = t }
                }
            }
            Group {
                switch tab {
                case .files: ProjectFilesView(project: project)
                case .sites: SitesView(project: project)
                case .versions: VersionsView(project: project)
                case .repository: RepositoryView(project: project)
                case .keys: KeysView(project: project)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack { Spacer(); Button("Chiudi") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20)
        .frame(width: 620, height: 560)
    }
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
        let title: LocalizedStringResource = all ? "Conferma ogni comando" : "Conferma ai confini"
        let icon = all ? Jelly.approval : .agent
        Menu {
            Picker("Conferme", selection: Binding { all } set: { v in model.change(project) { $0.confirmsEverything = v } }) {
                Text("Ai confini: chiede solo per siti nuovi e invii").tag(false)
                Text("Ogni comando: chiede sempre prima di eseguire").tag(true)
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            if short { Image(jelly: icon, plain: true) } else { Label(title, jelly: icon, plain: true).labelStyle(.titleAndIcon) }
        }
        .fixedSize().accessibilityLabel(Text(title))
        .help(all ? "Ogni comando aspetta il tuo sì" : "I comandi girano da soli nel workshop isolato. Prima di ogni richiesta l'app salva una copia dei file.")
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
            Text("Una copia dei file prima di ogni tua richiesta che usa comandi. Restano le ultime 20, al massimo 4 GB. Non comprendono i programmi installati nel sistema.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List(all ?? []) { s in
                HStack {
                    VStack(alignment: .leading) {
                        Text(s.date, format: .dateTime.weekday().day().month().hour().minute())
                        Text(label(s)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(s.bytes.formatted(.byteCount(style: .file))).foregroundStyle(.secondary)
                    Button("Ripristina…") { chosen = s.id }.disabled(busy)
                }
            }
            .overlay {
                if all?.isEmpty == true { ContentUnavailableView("Ancora nessuna copia", jelly: .history) }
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
            if let m = c.messages.first(where: { $0.snapshot == s.id }) { return String(localized: "Prima di: \(Conversation.title(from: m.text))") }
        }
        return String(localized: "Prima di un ripristino, o di una chat eliminata")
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
        content.confirmationDialog("Riportare i file a questa copia?", isPresented: Binding { id != nil } set: { if !$0 { id = nil } }, presenting: id) { s in
            Button("Ripristina") { model.restore(s, project: project) }
            Button("Annulla", role: .cancel) {}
        } message: { _ in
            Text("Tutti i file di «\(project)» tornano com'erano allora, anche quelli cambiati da altre chat. Prima l'app salva la versione attuale, così puoi ripensarci.")
        }
    }
}
