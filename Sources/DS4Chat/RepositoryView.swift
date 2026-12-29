import DS4ChatCore
import SwiftUI

struct NewProjectSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var fromRepository = false
    @State private var url = ""

    var body: some View {
        let address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let taken = model.projects.contains(name)
        let problem = fromRepository && !address.isEmpty ? Repository.problem(with: address) : nil
        VStack(alignment: .leading, spacing: 14) {
            Text("Nuovo progetto").font(.title2.bold())
            Picker("Partenza", selection: $fromRepository) { Text("Vuoto").tag(false); Text("Da un repository").tag(true) }
                .pickerStyle(.segmented).labelsHidden()
            if fromRepository {
                TextField("https://github.com/nome/progetto", text: $url)
                    .onChange(of: url) { if name.isEmpty || !Workshop.isValidName(name) { name = Self.name(from: url) } }
                Text(problem ?? "Il Mac scarica il codice con il tuo accesso, che non entra nel progetto. Le modifiche le invii tu, quando vuoi.")
                    .font(.callout).foregroundStyle(problem == nil ? Color.secondary : .red).fixedSize(horizontal: false, vertical: true)
            }
            TextField("nome-progetto", text: $name)
            Text(taken ? "Esiste già un progetto con questo nome" : "Lettere minuscole, cifre e trattini.")
                .font(.callout).foregroundStyle(taken ? Color.red : .secondary)
            HStack {
                Spacer()
                Button("Annulla", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Crea") { model.createProject(name, repository: fromRepository ? address : nil); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!Workshop.isValidName(name) || taken || (fromRepository && (address.isEmpty || problem != nil)))
            }
        }
        .padding(20).frame(width: 440)
    }

    static func name(from url: String) -> String {
        let last = url.split(whereSeparator: { "/:".contains($0) }).last.map(String.init) ?? ""
        let s = last.replacing(#/\.git$/#, with: "").lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }
        return String(String(s).trimmingCharacters(in: ["-"]).prefix(40))
    }
}

/// The user reads the changes here, then decides whether to send them.
struct RepositoryView: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var changes: Changes?
    @State private var message = ""
    @State private var url = ""
    @State private var problem: String?
    @State private var working: String?
    @State private var confirming = false

    var body: some View {
        let link = model.settings(project).repository
        VStack(alignment: .leading, spacing: 12) {
            if let link, link.base != nil { review(link) }
            else if let link {
                Text("Il codice di \(link.url) non è ancora nel progetto.").textSelection(.enabled)
                Button("Scarica il codice") { download(link.url) }.disabled(working != nil)
                Button("Scollega il repository") { model.change(project) { $0.repository = nil } }.buttonStyle(.link).disabled(working != nil)
            } else {
                Text("Collega un repository a questo progetto. Deve essere vuoto.").foregroundStyle(.secondary)
                HStack {
                    TextField("https://github.com/nome/progetto", text: $url)
                    Button("Scarica il codice") { download(url.trimmingCharacters(in: .whitespacesAndNewlines)) }.disabled(url.isEmpty || working != nil)
                }
            }
            if let working { HStack(spacing: 8) { ProgressView().controlSize(.small); Text(working).foregroundStyle(.secondary) } }
            if let p = problem ?? model.repositoryProblems[project] {
                Label(p, systemImage: "exclamationmark.triangle").foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { if link?.base != nil { await read() } }
    }

    @ViewBuilder private func review(_ link: RepositoryLink) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: link.url).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Text("Le modifiche vanno sul ramo «\(Repository.branch(for: project))», mai su «\(link.branch ?? "")».").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if link.sent != nil, let u = Repository.page(for: link, project: project) { Link("Apri su GitHub", destination: u) }
            Button("Rileggi", systemImage: "arrow.clockwise") { Task { await read() } }.labelStyle(.iconOnly).disabled(working != nil)
        }
        if let c = changes {
            if c.files.isEmpty {
                ContentUnavailableView(link.sent == nil ? "Nessuna modifica" : "Tutto inviato", systemImage: "checkmark.circle")
            } else {
                let risky = c.files.filter(\.needsCare)
                if !risky.isEmpty {
                    Label("Guarda bene \(risky.map(\.shown).joined(separator: ", ")): questi file possono far eseguire comandi su altri computer, con accesso al repository.",
                          systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(c.files) { f in
                            HStack {
                                Text(verbatim: f.shown).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                if let a = f.added, let r = f.removed {
                                    Text("+\(a)").foregroundStyle(.green); Text("−\(r)").foregroundStyle(.red)
                                } else { Text("non è testo").foregroundStyle(.secondary) }
                            }
                            .font(.callout)
                        }
                        Divider().padding(.vertical, 6)
                        ForEach(Array(c.patch.split(separator: "\n", omittingEmptySubsequences: false).enumerated()), id: \.offset) { _, l in
                            Text(verbatim: String(l)).font(.system(.caption, design: .monospaced))
                                .foregroundStyle(l.hasPrefix("+") ? Color.green : l.hasPrefix("-") ? .red : .secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }
                .background(.background.secondary, in: .rect(cornerRadius: 8))
                if c.isPartial { Text("Le modifiche sono molte: qui ne vedi solo l'inizio e la fine, ma verranno inviate tutte.").font(.callout).foregroundStyle(.orange) }
                HStack {
                    TextField("Che cosa è cambiato?", text: $message)
                    Button("Invia…") { confirming = true }.buttonStyle(.borderedProminent)
                        .disabled(working != nil || message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .confirmationDialog("Inviare \(c.files.count == 1 ? "un file" : "\(c.files.count) file") sul ramo «\(Repository.branch(for: project))»?", isPresented: $confirming) {
                    Button("Invia") { send(c, link) }
                    Button("Annulla", role: .cancel) {}
                } message: { Text("Le modifiche che hai letto saranno visibili a chi può vedere \(link.url), con il tuo nome.") }
            }
        }
    }

    private func read() async {
        guard working == nil, let link = model.settings(project).repository else { return }
        working = "Leggo le modifiche…"; problem = nil
        do { changes = try await model.repository.changes(link, project: project) } catch { problem = error.localizedDescription; changes = nil }
        working = nil
    }

    private func download(_ url: String) {
        if let p = Repository.problem(with: url) { problem = p; return }
        working = "Scarico il codice…"; problem = nil
        Task {
            await model.download(url, project: project)
            working = nil
            if model.settings(project).repository?.base != nil { await read() }
        }
    }

    private func send(_ c: Changes, _ link: RepositoryLink) {
        guard working == nil else { return }
        working = "Invio…"; problem = nil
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
