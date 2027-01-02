import DS4Link
import DwarfshellCore
import SwiftUI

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
                 : "A copy of the files before each of your requests that uses commands. The last 20 are kept, up to 4 GB, and a project over 1 GB is not copied. They do not include programs installed in the system.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let all, !all.isEmpty {
                HStack { Text("Saved versions"); Spacer(minLength: 8); Text("\(all.count) of \(Space.versionsKept)").foregroundStyle(.secondary).monospacedDigit() }
                    .font(.callout).accessibilityElement(children: .combine)
            }
            List(all ?? []) { s in
                HStack {
                    VStack(alignment: .leading) {
                        Text(s.date, format: .dateTime.weekday().day().month().hour().minute()).lineLimit(1)
                        Text(label(s)).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(label(s))
                        Text(s.bytes.formatted(.byteCount(style: .file))).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Restore…") { chosen = s.id }.disabled(busy)
                }
            }
            .overlay {
                if all?.isEmpty == true { ContentUnavailableView("No copies yet", jelly: .history) }
                if all == nil, problem == nil { ProgressView() }
            }
            if let problem { Label(problem, jelly: .warning).foregroundStyle(.red) }
        }
        // Read while the agent works too: the list is only read, and it waits by itself for a copy that is being made.
        // Again when the agent has made its copy, and when it has finished.
        .task(id: [busy, model.engine.activity == .saving]) {
            do { all = try await model.places.snapshots(of: project); problem = nil } catch { if !Task.isCancelled { problem = error.localizedDescription } }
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
