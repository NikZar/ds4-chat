import DwarfshellCore
import SwiftUI

/// One question at a time: how it looks, where the agent works, what is in it.
struct NewProjectSheet: View {
    enum Step: Int, CaseIterable { case look, place, start }

    var opens = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.look
    @State private var look = ProjectLook()
    @State private var isSearching = false
    @State private var isLight = false
    @State private var fromRepository = false
    @State private var url = ""
    @State private var folder: LightFolder?
    @State private var folderProblem: String?
    @FocusState private var typesAddress: Bool

    private var address: String { url.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var addressProblem: String? { address.isEmpty ? nil : Repository.problem(with: address) }
    private var isTaken: Bool { model.isTaken(look.cleanTitle) }

    private var canGoOn: Bool {
        switch step {
        case .look: !look.cleanTitle.isEmpty && !isTaken
        case .place: true
        case .start: isLight ? folder != nil : !fromRepository || !address.isEmpty && addressProblem == nil
        }
    }

    var body: some View {
        let slug = model.slug(for: look.cleanTitle)
        VStack(alignment: .leading, spacing: 16) {
            if step == .look { Text("New project").font(.title2.bold()) } else {
                HStack(spacing: 8) {
                    ProjectMark(look: look, slug: slug, size: 15).frame(width: 28, height: 28).background(look.tint(slug).opacity(0.2), in: .rect(cornerRadius: 7))
                    Text(verbatim: look.cleanTitle).foregroundStyle(.secondary).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
            switch step {
            case .look: appearance(slug)
            case .place: place
            case .start: if isLight { folderChoice } else { content }
            }
            Spacer(minLength: 0)
            buttons
        }
        // The same size at every step, so that the buttons stay where they are.
        .padding(20).frame(width: 480, height: 565)
    }

    private var buttons: some View {
        ZStack {
            HStack(spacing: 7) {
                ForEach(Step.allCases, id: \.self) { s in
                    Circle().fill(s == step ? AnyShapeStyle(Color.iconModel) : AnyShapeStyle(.quaternary)).frame(width: 7, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
            HStack {
                if let back = Step(rawValue: step.rawValue - 1) { Button("Back") { step = back } }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(step == .start ? "Create" : "Continue") { goOn() }
                    .keyboardShortcut(isSearching && step == .look ? nil : .defaultAction).disabled(!canGoOn)
            }
        }
    }

    private func goOn() {
        guard canGoOn else { return }
        if let next = Step(rawValue: step.rawValue + 1) { step = next } else { create() }
    }

    // MARK: Steps

    @ViewBuilder private func appearance(_ slug: String) -> some View {
        ProjectLookEditor(look: $look, slug: slug, isSearching: $isSearching)
        Text(isTaken ? "A project with this name already exists" : "Use the name you like: capitals, spaces and accents are fine.")
            .font(.callout).foregroundStyle(isTaken ? Color.red : .secondary)
    }

    @ViewBuilder private var place: some View {
        Text("Where does the agent work?").font(.title2.bold())
        ChoiceCard(title: "Isolated project", detail: "In a virtual machine, away from the Mac. The agent sees only the copies you give it. The safest choice.",
                   jelly: .package, isChosen: !isLight) { isLight = false }
        ChoiceCard(title: "Light project", detail: "On the Mac, in a folder you choose, with nothing to install. macOS keeps the agent inside the folder: a thinner wall than the virtual machine.",
                   jelly: .folder, isChosen: isLight) { isLight = true }
        Note("You cannot change this later.")
    }

    @ViewBuilder private var content: some View {
        Text("What does it start with?").font(.title2.bold())
        ChoiceCard(title: "Nothing, start from scratch", detail: "The project is empty. The agent creates the files, and you can add yours whenever you want.",
                   jelly: .sprout, isChosen: !fromRepository) { fromRepository = false }
        ChoiceCard(title: "The code of a repository", detail: "Copies code that already exists on GitHub or a similar site. The agent works on the copy, and you decide when to send the changes back.",
                   jelly: .repository, isChosen: fromRepository) { fromRepository = true; typesAddress = true }
        if fromRepository {
            VStack(alignment: .leading, spacing: 6) {
                Text("Address of the repository").font(.callout).foregroundStyle(.secondary)
                TextField("https://github.com/name/project", text: $url).textFieldStyle(.roundedBorder).controlSize(.large).focused($typesAddress)
                Text(addressProblem ?? String(localized: "The Mac downloads the code with your sign-in, which never enters the project."))
                    .font(.callout).foregroundStyle(addressProblem == nil ? Color.secondary : .red).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var folderChoice: some View {
        Text("In which folder?").font(.title2.bold())
        Text("The agent will be able to read, change and delete everything in this folder, and nothing outside it. Choose one that you have, or create a new one.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 12) {
            Image(jelly: .folder, size: 28).accessibilityHidden(true)
            if let folder {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: URL(filePath: folder.path).lastPathComponent).fontWeight(.medium).lineLimit(1)
                    Text(verbatim: (folder.path as NSString).abbreviatingWithTildeInPath).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(folder.path)
                }
            } else { Text("No folder chosen").foregroundStyle(.secondary) }
            Spacer(minLength: 8)
            Button(folder == nil ? "Choose the folder…" : "Change…") { choose() }
        }
        .padding(14).background(.primary.opacity(0.05), in: .rect(cornerRadius: 12))
        if let folderProblem { Label(folderProblem, jelly: .warning).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        if let folder, folder.items > 0 {
            Label("Already in this folder: \(folder.items) files or folders. The agent will be able to read, change and delete all of them.", jelly: .warning)
                .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        if folder?.isGuarded == true { Note("macOS may ask whether Dwarfshell can use this place: without your yes, commands do not see the files.") }
    }

    // MARK: Actions

    private func choose() {
        guard let u = model.askFolder() else { return }
        do { folder = try model.checkFolder(u); folderProblem = nil } catch { folder = nil; folderProblem = error.localizedDescription }
    }

    private func create() {
        var checked: LightFolder?
        // Something may have changed since it was chosen.
        if isLight, let folder { do { checked = try model.checkFolder(URL(filePath: folder.path)) } catch { self.folder = nil; folderProblem = error.localizedDescription; return } }
        model.createProject(look, repository: fromRepository && !isLight ? address : nil, folder: checked, opens: opens)
        dismiss()
    }
}

/// One of a few answers that matter, with what it means.
private struct ChoiceCard: View {
    let title: LocalizedStringResource
    let detail: LocalizedStringResource
    let jelly: Jelly
    let isChosen: Bool
    let action: () -> Void
    @State private var plays = 0

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 14) {
                MovingIcon(jelly: jelly, size: 30, plays: plays).frame(width: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").font(.system(size: 18))
                    .foregroundStyle(isChosen ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary)).accessibilityHidden(true)
            }
            .padding(14).contentShape(.rect)
            .background(isChosen ? AnyShapeStyle(Color.accentColor.opacity(0.08)) : AnyShapeStyle(.primary.opacity(0.03)), in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(isChosen ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator), lineWidth: isChosen ? 1.5 : 1) }
        }
        .buttonStyle(.plain).onHover { if $0 { plays += 1 } }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
