import AppKit
import DS4ChatCore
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
            Text("Sono copie: il progetto non vede le cartelle del Mac. L'agente può leggere quello che aggiungi e usare i siti consentiti al progetto.").font(.callout).foregroundStyle(.secondary)
            List(items, selection: $selection) { i in
                HStack {
                    Label(i.name, jelly: i.isFolder ? .folder : .file).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(i.isFolder ? String(localized: "Cartella") : i.size.formatted(.byteCount(style: .file))).foregroundStyle(.secondary)
                }
            }
            .overlay {
                if items.isEmpty, work == nil {
                    ContentUnavailableView("Nessun file", jelly: .folder, description: Text("Trascina qui file o cartelle dal Mac."))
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
                Button("Aggiungi dal Mac…") { choose() }.disabled(work != nil)
                Button("Salva sul Mac…") { save() }.disabled(work != nil || selection.isEmpty)
                if work != nil {
                    ProgressView().controlSize(.small)
                    Button("Annulla") { work?.cancel() }
                }
                Spacer()
            }
        }
        .onAppear { run(nil) {} }
        .onDisappear { work?.cancel() }
        .alert("Sostituire?", isPresented: Binding { conflict != nil } set: { if !$0 { conflict = nil } }, presenting: conflict) { c in
            Button("Sostituisci", role: .destructive) { add(c.urls, replacing: true) }
            Button("Annulla", role: .cancel) {}
        } message: { c in
            Text("Nel progetto c'è già: \(c.names.joined(separator: ", ")). La versione nel progetto andrà persa.")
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
            } catch is CancellationError { status = String(localized: "Annullato") } catch let c as NameConflict {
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
        p.message = String(localized: "Verranno copiati nel progetto")
        p.prompt = String(localized: "Copia nel progetto")
        if p.runModal() == .OK { add(p.urls, replacing: false) }
    }

    private func add(_ urls: [URL], replacing: Bool) {
        pendingURLs = urls
        run("Copio nel progetto…") {
            try await model.workshop.add(urls, to: project, replacing: replacing)
            status = urls.count == 1 ? String(localized: "Copiato nel progetto: \(urls[0].lastPathComponent)") : String(localized: "Copiati nel progetto \(urls.count) elementi")
        }
    }

    private func save() {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        p.message = String(localized: "Scegli dove salvare le copie. I file già presenti non vengono sostituiti.")
        p.prompt = String(localized: "Salva qui")
        guard p.runModal() == .OK, let folder = p.url else { return }
        let chosen = items.filter { selection.contains($0.id) }
        run("Salvo sul Mac…") {
            let r = try await model.workshop.save(chosen, from: project, to: folder)
            status = [String(localized: "Salvati in \(folder.lastPathComponent): \(r.saved.count)."),
                      r.skipped > 0 ? String(localized: "Lasciati fuori \(r.skipped) collegamenti o file speciali.") : nil].compactMap(\.self).joined(separator: " ")
            if !r.saved.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(r.saved) }
        }
    }
}
