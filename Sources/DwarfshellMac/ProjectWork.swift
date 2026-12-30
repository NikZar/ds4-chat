import AppKit
import DwarfshellCore
import Observation

/// Copies between the Mac and a project. Apart from its view: they go on while the panel shows something else.
@MainActor @Observable
final class FilesWork {
    private(set) var items: [ProjectItem] = []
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

    init(_ workshop: Workshop, _ project: String) { self.workshop = workshop; self.project = project }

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
        items = try await workshop.files(in: project)
        selection.formIntersection(items.map(\.id))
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

    func save(to folder: URL) {
        let chosen = items.filter { selection.contains($0.id) }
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
