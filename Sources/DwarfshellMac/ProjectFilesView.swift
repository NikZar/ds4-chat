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
            Text("These are copies, 1 GB at a time at most: the project cannot see the Mac's folders. The agent can read what you add and use the sites allowed for the project.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            FileTree(work: work) { ids in
                Button("Copy to Downloads and show in the Finder") { work.save(ids, to: .downloadsDirectory) }
                Button("Save to the Mac…") { save(ids) }
            }
            .overlay {
                if work.isEmpty, !work.isBusy {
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
                Button("Save to the Mac…") { save(work.selection) }.disabled(work.selection.isEmpty)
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

    private func save(_ ids: Set<ProjectItem.ID>) {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        p.message = String(localized: "Choose where to save the copies. Files already there are not replaced.")
        p.prompt = String(localized: "Save Here")
        guard p.runModal() == .OK, let folder = p.url else { return }
        work.save(ids, to: folder)
    }
}

/// Files and folders, opened one inside the other. The menu is for what the pointer is on, or for all the chosen ones.
struct FileTree<Actions: View>: View {
    @Bindable var work: FilesWork
    @ViewBuilder let actions: (Set<ProjectItem.ID>) -> Actions

    var body: some View {
        let rows = work.rows
        ScrollViewReader { scroll in
        list(rows)
            // A file shown from the chat may be far down. The panel may also open for it.
            // After the list has its new rows.
            .task(id: work.revealed?.count) {
                guard let r = work.revealed, work.selection == [r.id] else { return }
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { withAnimation { scroll.scrollTo(r.id, anchor: .center) } }
            }
        }
    }

    private func list(_ rows: [FilesWork.Row]) -> some View {
        List(rows, selection: $work.selection) { r in
            let isOpen = work.expanded.contains(r.id)
            HStack(spacing: 4) {
                Button(isOpen ? "Close “\(r.item.name)”" : "Open “\(r.item.name)”", systemImage: "chevron.right") { work.toggle(r.item) }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 14, height: 18).contentShape(.rect)
                    .opacity(r.item.isFolder ? 1 : 0).disabled(!r.item.isFolder).accessibilityHidden(!r.item.isFolder)
                Label(r.item.name, jelly: r.item.isFolder ? .folder : .file).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if !r.item.isFolder { Text(r.item.size.formatted(.byteCount(style: .file))).font(.callout).foregroundStyle(.secondary).lineLimit(1).fixedSize() }
            }
            .padding(.leading, CGFloat(r.depth) * 14)
            .help(r.item.name)
            .listRowSeparator(.hidden)
        }
        .contextMenu(forSelectionType: ProjectItem.ID.self) { ids in if !ids.isEmpty { actions(ids) } } primaryAction: { ids in
            if ids.count == 1, let r = rows.first(where: { ids.contains($0.id) }) { work.toggle(r.item) }
        }
        .onKeyPress(.rightArrow) { arrow(rows, true) }
        .onKeyPress(.leftArrow) { arrow(rows, false) }
    }

    private func arrow(_ rows: [FilesWork.Row], _ open: Bool) -> KeyPress.Result {
        guard work.selection.count == 1, let r = rows.first(where: { work.selection.contains($0.id) }), r.item.isFolder else { return .ignored }
        work.toggle(r.item, open)
        return .handled
    }
}

/// The files of a light project are the user's own, and the Finder can show each of them.
struct LightFolderView: View {
    @Environment(AppModel.self) private var model
    let project: String
    let folder: String
    private var work: FilesWork { model.filesWork(project) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("The project lives in this folder of the Mac. These are your real files, not copies: the agent can read, change and delete all of them, and nothing outside.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Label { Text(verbatim: (folder as NSString).abbreviatingWithTildeInPath).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) } icon: { Image(jelly: .folder, size: 20) }
            FileTree(work: work) { ids in Button("Show in the Finder") { work.reveal(ids) } }
                .overlay { if work.isEmpty, !work.isBusy { ContentUnavailableView("No files", jelly: .folder) } }
            if let p = work.problem { Label(p, jelly: .warning).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            VStack(alignment: .leading, spacing: 8) {
                Button("Show in the Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: folder)]) }
                Button("Choose another folder…") { model.changeFolder(of: project) }.disabled(!model.engine.isAtRest)
                    .help("If you have moved it. The files are not copied.")
            }
        }
        // Again when the agent has finished, and when the user comes back from the Finder.
        .task(id: "\(folder) \(model.engine.activity == .idle)") { work.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in work.refresh() }
    }
}
