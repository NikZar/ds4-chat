import DS4Link
import AppKit
import DwarfshellCore
import Observation

/// The files of a project, folder by folder, and the copies between it and the Mac. Apart from its view: they go on while the panel shows something else.
@MainActor @Observable
final class FilesWork {
    struct Row: Identifiable { let item: ProjectItem, depth: Int; var id: ProjectItem.ID { item.id } }
    private var tree: ProjectTree = [:]
    private(set) var expanded: Set<ProjectItem.ID> = []
    var isEmpty: Bool { tree[Data()]?.isEmpty != false }
    var selection: Set<ProjectItem.ID> = []
    private(set) var status: String?
    private(set) var problem: String?
    private(set) var isBusy = false
    /// Names that are already in the project, and what the user wanted to copy.
    var conflict: (names: [String], urls: [URL])?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var pending: [URL] = []
    @ObservationIgnored private let workshop: Workshop
    @ObservationIgnored private let project: String
    /// Where a light project is on the Mac. Nil for an isolated one.
    @ObservationIgnored private let folder: @MainActor () -> String?

    init(_ workshop: Workshop, _ project: String, folder: @escaping @MainActor () -> String?) { self.workshop = workshop; self.project = project; self.folder = folder }

    /// What is on screen: the open folders have their files under them.
    var rows: [Row] {
        func under(_ f: Data, _ depth: Int) -> [Row] {
            (tree[f] ?? []).flatMap { i in [Row(item: i, depth: depth)] + (i.isFolder && expanded.contains(i.id) ? under(i.id, depth + 1) : []) }
        }
        return under(Data(), 0)
    }

    func toggle(_ i: ProjectItem, _ open: Bool? = nil) {
        guard i.isFolder, open ?? !expanded.contains(i.id) != expanded.contains(i.id) else { return }
        if expanded.remove(i.id) != nil {
            // What can no longer be seen must not be saved by mistake.
            selection = selection.filter { id in !ProjectItem(id: id, isFolder: false, size: 0).isInside(i.id) }
            return
        }
        expanded.insert(i.id)
        Task {
            do {
                let new = try await list([i.id])
                if let c = new[i.id] { tree[i.id] = c } else { refresh() }
            } catch { problem = error.localizedDescription; expanded.remove(i.id) }
        }
    }

    /// What a card of the chat points at, for the list to bring into view. The count tells one click from the next.
    private(set) var revealed: (id: ProjectItem.ID, count: Int)?

    /// Opens the folders down to a file or folder and chooses it. The model wrote the path, and the file may be new or gone:
    /// each folder is read again, and a name counts however macOS has stored its accents.
    func reveal(_ path: String) {
        Task {
            var folder = Data(), found: ProjectItem?
            let names = path.split(separator: "/").map(String.init)
            do {
                for (i, n) in names.enumerated() {
                    found = nil
                    guard let inside = try await list([folder])[folder] else { break }
                    tree[folder] = inside
                    guard let item = inside.first(where: { $0.id == (folder.isEmpty ? Data(n.utf8) : folder + [47] + Data(n.utf8)) })
                        ?? inside.first(where: { String(decoding: $0.id.dropFirst(folder.isEmpty ? 0 : folder.count + 1), as: UTF8.self).precomposedStringWithCanonicalMapping == n.precomposedStringWithCanonicalMapping }),
                        i == names.count - 1 || item.isFolder else { break }
                    found = item
                    if i < names.count - 1 { expanded.insert(item.id); folder = item.id }
                }
            } catch { problem = error.localizedDescription; return }
            guard let found else { problem = String(localized: "“\(VisibleText.of(path))” is not in the project any more."); return }
            problem = nil
            selection = [found.id]
            revealed = (found.id, (revealed?.count ?? 0) + 1)
        }
    }

    private func list(_ folders: [Data]) async throws -> ProjectTree {
        guard let f = folder() else { return try await workshop.files(in: project, folders: folders) }
        let t = await Task.detached { LightFiles.list(f, folders) }.value
        guard !folders.contains(Data()) || t[Data()] != nil else { throw ChatError("The project files cannot be read") }
        return t
    }

    /// In the Finder: a folder open, a file chosen in its own. Only in a light project, whose files are on the Mac.
    func reveal(_ ids: Set<ProjectItem.ID>) {
        guard let f = folder() else { return }
        let urls = ids.map { URL(filePath: f).appending(path: String(decoding: $0, as: UTF8.self)) }
        // An app is a folder too, and opening one made by the agent would start it.
        if urls.count == 1, let v = try? urls[0].resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]), v.isDirectory == true, v.isPackage != true, v.isSymbolicLink != true {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: urls[0].path)
        } else { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    func cancel() { work?.cancel() }

    /// The agent changes the files too. What the last copy said stays there.
    func refresh() {
        guard !isBusy else { return }
        isBusy = true
        work = Task {
            do { try await read(); if status == nil { problem = nil } } catch { if !Task.isCancelled { problem = error.localizedDescription } }
            isBusy = false
        }
    }

    private func read() async throws {
        let before = expanded
        let new = try await list([Data()] + before)
        // Those opened meanwhile read themselves.
        for f in before where new[f] == nil { expanded.remove(f); tree[f] = nil }
        tree.merge(new) { $1 }
        selection.formIntersection(rows.map(\.id))
    }

    /// One job at a time, then the list is read again.
    private func run(_ doing: LocalizedStringResource, _ job: @escaping @MainActor () async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        problem = nil
        status = String(localized: doing)
        work = Task {
            do {
                try await job()
                try await read()
            } catch is CancellationError { status = String(localized: "Cancelled") } catch let c as NameConflict {
                conflict = (c.names, pending)
                status = nil
            } catch { problem = error.localizedDescription }
            isBusy = false
        }
    }

    func add(_ urls: [URL], replacing: Bool) {
        pending = urls
        run("Copying to the project…") { [self] in
            try await workshop.add(urls, to: project, replacing: replacing)
            status = urls.count == 1 ? String(localized: "Copied to the project: \(urls[0].lastPathComponent)") : String(localized: "\(urls.count) items copied to the project")
        }
    }

    func save(_ ids: Set<ProjectItem.ID>, to folder: URL) {
        let all = rows.map(\.item).filter { ids.contains($0.id) }
        // A folder already brings what is in it.
        let chosen = all.filter { i in !all.contains { $0.isFolder && i.isInside($0.id) } }
        guard !chosen.isEmpty else { return }
        run("Saving to the Mac…") { [self] in
            let r = try await workshop.save(chosen, from: project, to: folder)
            status = [String(localized: "\(r.saved.count) saved in \(folder.lastPathComponent)."),
                      r.skipped > 0 ? String(localized: "\(r.skipped) links or special files left out.") : nil].compactMap(\.self).joined(separator: " ")
            if !r.saved.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(r.saved) }
        }
    }
}

/// The changes the user reads and sends, with the words they are writing about them.
@MainActor @Observable
final class RepositoryWork {
    private(set) var changes: Changes?
    var message = ""
    private(set) var problem: String?
    private(set) var working: String?
    private var readAt = Date.distantPast
    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private let project: String

    init(_ model: AppModel, _ project: String) { self.model = model; self.project = project }

    /// The agent has worked since they were read. They never change by themselves under the eyes of who is about to send them.
    var isOld: Bool {
        changes != nil && model.engine.conversations.contains { c in
            guard c.project == project, c.updatedAt > readAt, let r = c.messages.last(where: { $0.record != nil })?.record, let start = r.startedAt else { return false }
            return r.outcome != .notRun && r.outcome != .refused && start.addingTimeInterval(r.seconds ?? 0) > readAt
        }
    }

    func read() async {
        guard working == nil, let link = model.settings(project).repository, link.base != nil else { return }
        working = String(localized: "Reading the changes…"); problem = nil
        let now = Date()
        do { changes = try await model.repository.changes(link, project: project); readAt = now } catch { problem = error.localizedDescription; changes = nil }
        working = nil
    }

    func download(_ url: String) {
        guard working == nil else { return }
        if let p = Repository.problem(with: url) { problem = p; return }
        working = String(localized: "Downloading the code…"); problem = nil
        Task {
            await model.download(url, project: project)
            working = nil
            await read()
        }
    }

    func send(_ c: Changes, _ link: RepositoryLink) {
        guard working == nil else { return }
        working = String(localized: "Sending…"); problem = nil
        Task {
            do {
                let new = try await model.repository.send(c, message: message, link, project: project)
                model.change(project) { $0.repository = new }
                message = ""; working = nil
                await read()
            } catch { problem = error.localizedDescription; working = nil }
        }
    }
}
