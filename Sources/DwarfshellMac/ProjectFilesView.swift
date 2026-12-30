import AppKit
import DwarfshellCore
import SwiftUI

/// Copies files between the Mac and one project. Only the user can do this.
struct ProjectFilesView: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var items: [ProjectItem] = []
    @State private var selection: Set<ProjectItem.ID> = []
    @State private var status: String?
    @State private var problem: String?
    @State private var work: Task<Void, Never>?
    @State private var conflict: (names: [String], urls: [URL])?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("These are copies: the project cannot see the Mac's folders. The agent can read what you add and use the sites allowed for the project.").font(.callout).foregroundStyle(.secondary)
            List(items, selection: $selection) { i in
                HStack {
                    Label(i.name, jelly: i.isFolder ? .folder : .file).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(i.isFolder ? String(localized: "Folder") : i.size.formatted(.byteCount(style: .file))).foregroundStyle(.secondary)
                }
            }
            .overlay {
                if items.isEmpty, work == nil {
                    ContentUnavailableView("No files", jelly: .folder, description: Text("Drag files or folders here from the Mac."))
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                guard work == nil, !files.isEmpty else { return false }
                add(files, replacing: false)
                return true
            }
            if let problem { Label(problem, jelly: .warning).foregroundStyle(.red).textSelection(.enabled) }
            else if let status { Text(status).foregroundStyle(.secondary) }
            HStack {
                Button("Add from the Mac…") { choose() }.disabled(work != nil)
                Button("Save to the Mac…") { save() }.disabled(work != nil || selection.isEmpty)
                if work != nil {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { work?.cancel() }
                }
                Spacer()
            }
        }
        .onAppear { run(nil) {} }
        .onDisappear { work?.cancel() }
        .alert("Replace?", isPresented: Binding { conflict != nil } set: { if !$0 { conflict = nil } }, presenting: conflict) { c in
            Button("Replace", role: .destructive) { add(c.urls, replacing: true) }
            Button("Cancel", role: .cancel) {}
        } message: { c in
            Text("Already in the project: \(c.names.joined(separator: ", ")). The version in the project will be lost.")
        }
    }

    /// One job at a time, then the list is read again.
    private func run(_ doing: LocalizedStringResource?, _ job: @escaping @MainActor () async throws -> Void) {
        guard work == nil else { return }
        problem = nil
        status = doing.map { String(localized: $0) }
        work = Task {
            do {
                try await job()
                items = try await model.workshop.files(in: project)
                selection.formIntersection(items.map(\.id))
            } catch is CancellationError { status = String(localized: "Cancelled") } catch let c as NameConflict {
                conflict = (c.names, pendingURLs)
                status = nil
            } catch { problem = error.localizedDescription }
            work = nil
        }
    }

    @State private var pendingURLs: [URL] = []

    private func choose() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.message = String(localized: "They will be copied to the project")
        p.prompt = String(localized: "Copy to Project")
        if p.runModal() == .OK { add(p.urls, replacing: false) }
    }

    private func add(_ urls: [URL], replacing: Bool) {
        pendingURLs = urls
        run("Copying to the project…") {
            try await model.workshop.add(urls, to: project, replacing: replacing)
            status = urls.count == 1 ? String(localized: "Copied to the project: \(urls[0].lastPathComponent)") : String(localized: "\(urls.count) items copied to the project")
        }
    }

    private func save() {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        p.message = String(localized: "Choose where to save the copies. Files already there are not replaced.")
        p.prompt = String(localized: "Save Here")
        guard p.runModal() == .OK, let folder = p.url else { return }
        let chosen = items.filter { selection.contains($0.id) }
        run("Saving to the Mac…") {
            let r = try await model.workshop.save(chosen, from: project, to: folder)
            status = [String(localized: "\(r.saved.count) saved in \(folder.lastPathComponent)."),
                      r.skipped > 0 ? String(localized: "\(r.skipped) links or special files left out.") : nil].compactMap(\.self).joined(separator: " ")
            if !r.saved.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(r.saved) }
        }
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
            HStack {
                Button("Show in the Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: folder)]) }
                Button("Choose another folder…") { model.changeFolder(of: project) }.disabled(!model.engine.isAtRest)
                    .help("If you have moved it. The files are not copied.")
            }
        }
    }
}
