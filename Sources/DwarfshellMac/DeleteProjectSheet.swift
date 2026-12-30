import DwarfshellCore
import SwiftUI

/// Nothing can bring a project back, so the user writes its slug first. Return
/// never deletes: only a click on the button does.
struct DeleteProjectSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: String
    @State private var typed = ""
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        let chats = model.engine.conversations.count { $0.project == project && !$0.messages.isEmpty }
        let folder = model.settings(project).lightFolder, isLight = folder != nil
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ProjectIcon(project: project, size: 24).frame(width: 44, height: 44)
                    .background(model.look(project).tint(project).opacity(0.2), in: .rect(cornerRadius: 11)).accessibilityHidden(true)
                Text("Delete “\(model.title(project))”?").font(.title2.bold()).lineLimit(2)
            }
            Text("This cannot be undone. These will be deleted:")
            VStack(alignment: .leading, spacing: 6) {
                if !isLight { Label("The isolated environment, with all its files", jelly: .package) }
                Label("The saved versions", jelly: .history)
                if chats > 0 { Label("Its chats: \(chats)", jelly: .thread) }
                Label(isLight ? "The allowed sites" : "The allowed sites and the keys", jelly: isLight ? .globe : .key)
            }
            if let folder {
                Label("Your folder stays where it is, with all its files: \(folder)", jelly: .folder)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if let link = model.settings(project).repository {
                Label("The changes you have not sent to \(link.url) will be lost. What is already there stays.", jelly: .warning)
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("To confirm, type \(Text(verbatim: project).font(.system(.body, design: .monospaced).bold()))")
                TextField(text: $typed) { Text("Slug of the project") }.textFieldStyle(.roundedBorder).labelsHidden()
                    .font(.system(.body, design: .monospaced)).autocorrectionDisabled().disabled(working)
            }
            if let problem { Label(problem, jelly: .warning).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if working { ProgressView().controlSize(.small); Text("Deleting the project…").foregroundStyle(.secondary) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
                Button("Delete the project", role: .destructive) { delete() }.buttonStyle(.borderedProminent).tint(.red)
                    .disabled(working || typed.trimmingCharacters(in: .whitespaces) != project)
            }
        }
        .padding(20).frame(width: 440)
        .interactiveDismissDisabled(working)
    }

    private func delete() {
        working = true; problem = nil
        Task {
            do { try await model.deleteProject(project); dismiss() } catch { problem = error.localizedDescription }
            working = false
        }
    }
}
