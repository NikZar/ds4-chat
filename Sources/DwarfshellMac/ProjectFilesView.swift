import AppKit
import DwarfshellCore
import SwiftUI

/// Copies files between the Mac and one project. Only the user can do this.
struct ProjectFilesView: View {
    @Environment(AppModel.self) private var model
    let project: String
    private var work: FilesWork { model.filesWork(project) }

    var body: some View {
        @Bindable var work = work
        VStack(alignment: .leading, spacing: 12) {
            Text("These are copies: the project cannot see the Mac's folders. The agent can read what you add and use the sites allowed for the project.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List(work.items, selection: $work.selection) { i in
                HStack {
                    Label(i.name, jelly: i.isFolder ? .folder : .file).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(i.isFolder ? String(localized: "Folder") : i.size.formatted(.byteCount(style: .file))).foregroundStyle(.secondary)
                }
            }
            .overlay {
                if work.items.isEmpty, !work.isBusy {
                    ContentUnavailableView("No files", jelly: .folder, description: Text("Drag files or folders here from the Mac."))
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                guard !work.isBusy, !files.isEmpty else { return false }
                work.add(files, replacing: false)
                return true
            }
            if let p = work.problem { Label(p, jelly: .warning).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            else if let s = work.status { Text(verbatim: s).foregroundStyle(.secondary) }
            HStack {
                Button("Add from the Mac…") { choose() }
                Button("Save to the Mac…") { save() }.disabled(work.selection.isEmpty)
            }
            .disabled(work.isBusy)
            if work.isBusy, work.status != nil {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Button("Cancel") { work.cancel() } }
            }
        }
        // Again when the agent has finished: it may have changed them.
        .task(id: model.engine.activity == .idle) { work.refresh() }
        .alert("Replace?", isPresented: Binding { work.conflict != nil } set: { if !$0 { work.conflict = nil } }, presenting: work.conflict) { c in
            Button("Replace", role: .destructive) { work.add(c.urls, replacing: true) }
            Button("Cancel", role: .cancel) {}
        } message: { c in
            Text("Already in the project: \(c.names.joined(separator: ", ")). The version in the project will be lost.")
        }
    }

    private func choose() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.message = String(localized: "They will be copied to the project")
        p.prompt = String(localized: "Copy to Project")
        if p.runModal() == .OK { work.add(p.urls, replacing: false) }
    }

    private func save() {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        p.message = String(localized: "Choose where to save the copies. Files already there are not replaced.")
        p.prompt = String(localized: "Save Here")
        guard p.runModal() == .OK, let folder = p.url else { return }
        work.save(to: folder)
    }
}

/// The files of a light project are the user's own: the Finder shows them better.
struct LightFolderView: View {
    @Environment(AppModel.self) private var model
    let project: String
    let folder: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("The project lives in this folder of the Mac. These are your real files, not copies: the agent can read, change and delete all of them, and nothing outside.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Label { Text(verbatim: (folder as NSString).abbreviatingWithTildeInPath).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) } icon: { Image(jelly: .folder, size: 20) }
            VStack(alignment: .leading, spacing: 8) {
                Button("Show in the Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: folder)]) }
                Button("Choose another folder…") { model.changeFolder(of: project) }.disabled(!model.engine.isAtRest)
                    .help("If you have moved it. The files are not copied.")
            }
        }
    }
}
