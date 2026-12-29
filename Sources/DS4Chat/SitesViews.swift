import DS4ChatCore
import SwiftUI

/// A running command wants a site. Like commands, no keyboard shortcut.
struct SiteCard: View {
    @Environment(AppModel.self) private var model
    let request: SiteRequest

    var body: some View {
        let sends = request.level == .send
        VStack(alignment: .leading, spacing: 10) {
            Label(sends ? "Il progetto vuole inviare dati a questo sito" : "Il progetto vuole leggere da questo sito",
                  systemImage: sends ? "arrow.up.circle" : "globe")
                .font(.headline)
            Text(verbatim: request.host).font(.system(.title3, design: .monospaced)).textSelection(.enabled)
            Text(verbatim: Workshop.visible("\(request.method) \(request.path)"))
                .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled)
            Text(sends ? "Potrà mandare a questo sito qualunque file del progetto." : "Potrà scaricare, ma non inviare file o moduli.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("No") { model.engine.answer(request.id, .no) }
                Spacer()
                Button("Consenti sempre nel progetto") { model.engine.answer(request.id, .always) }
                Button("Consenti una volta") { model.engine.answer(request.id, .once) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .background((sends ? Color.orange : .accentColor).opacity(0.08), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder((sends ? Color.orange : .accentColor).opacity(0.4)))
    }
}

/// The sites that one project may use without asking.
struct SitesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: String
    @State private var sites: [Site]?
    @State private var new = ""
    @State private var problem: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Siti del progetto «\(project)»").font(.headline)
            Text("Il progetto usa questi siti senza chiedere. Per gli altri l'app chiede a te. «Lettura e invio» permette anche di mandare fuori i file del progetto.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List(sites ?? []) { s in
                HStack {
                    Text(verbatim: s.host).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Picker("Permesso per \(s.host)", selection: Binding { s.level } set: { set(s.host, $0) }) {
                        Text("Solo lettura").tag(Site.Level.read)
                        Text("Lettura e invio").tag(Site.Level.send)
                    }
                    .labelsHidden().fixedSize()
                    Button("Togli \(s.host)", systemImage: "minus.circle") { set(s.host, nil) }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            .disabled(busy)
            .overlay {
                if sites?.isEmpty == true { ContentUnavailableView("Nessun sito consentito", systemImage: "globe") }
                if sites == nil, problem == nil { ProgressView() }
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            HStack {
                TextField("esempio.com", text: $new).onSubmit(add)
                Button("Aggiungi", action: add).disabled(busy || new.isEmpty)
                Button("Chiudi") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 460)
        .task { await run { try await model.workshop.sites(in: project) } }
    }

    private func add() {
        guard let h = Site.host(from: new) else { problem = "Scrivi un nome come esempio.com"; return }
        guard sites?.contains(where: { $0.host == h }) != true else { new = ""; return }
        new = ""
        set(h, .read)
    }

    private func set(_ host: String, _ level: Site.Level?) {
        Task { await run { try await model.workshop.setSite(host, level, in: project) } }
    }

    private func run(_ job: @escaping () async throws -> [Site]) async {
        guard !busy else { return }
        busy = true; problem = nil
        do { sites = try await job() } catch { problem = error.localizedDescription }
        busy = false
    }
}
