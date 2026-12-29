import DS4ChatCore
import SwiftUI

/// The exact command. It wraps, so no part of it can hide off to the right.
struct CommandText: View {
    let command: String

    var body: some View {
        let shown = Workshop.visible(command)
        let lines = command.split(separator: "\n", omittingEmptySubsequences: false).count
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .vertical) {
                text(shown)
                ScrollView { text(shown) }
            }
            .frame(maxHeight: 260)
            .fixedSize(horizontal: false, vertical: true)
            .background(.background.secondary, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            if lines > 12 { Text("\(lines) righe: scorri per leggerlo tutto").font(.caption).foregroundStyle(.secondary) }
            if shown != command {
                Label("Contiene caratteri invisibili, indicati con ⟨U+…⟩", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
            }
        }
    }

    private func text(_ s: String) -> some View {
        Text(verbatim: s).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
    }
}

/// Asks before a command, and shows the one that runs. No keyboard shortcut, so that Return pressed
/// while writing a message can never approve one.
struct ProposalCard: View {
    @Environment(AppModel.self) private var model
    let proposal: ChatEngine.Proposal

    var body: some View {
        let running = model.engine.activity != .confirming
        VStack(alignment: .leading, spacing: 10) {
            Label(running ? "In esecuzione nel workshop «\(proposal.project)»" : "Eseguire questo comando?", systemImage: "terminal")
                .font(.headline)
            CommandText(command: proposal.command)
            if let w = proposal.warning, !running { Label(w, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange) }
            HStack {
                if running {
                    ProgressView().controlSize(.small)
                    Button("Ferma") { model.engine.stop() }
                } else {
                    Text("Solo nel workshop «\(proposal.project)», mai sul Mac").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Rifiuta") { model.engine.refuse(proposal.id) }
                    Button("Esegui") { model.engine.approve(proposal.id) }.buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(14)
        .background(.tint.opacity(0.08), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.tint.opacity(0.4)))
    }
}

struct CommandResultView: View {
    let message: Message

    var body: some View {
        if let r = message.record {
            let (title, icon) = r.label
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    CommandText(command: r.command)
                    Text("Risultato letto dal modello").font(.caption).foregroundStyle(.secondary)
                    ScrollView {
                        Text(verbatim: Workshop.visible(message.text)).font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 260)
                }
                .padding(.top, 6)
            } label: {
                HStack(spacing: 8) {
                    Label(title, systemImage: icon)
                    Text(verbatim: Workshop.visible(r.command.split(separator: "\n").first.map(String.init) ?? ""))
                        .font(.system(.callout, design: .monospaced)).lineLimit(1).truncationMode(.tail)
                }
            }
            .font(.callout).foregroundStyle(.secondary)
        }
    }
}

extension CommandRecord {
    var label: (String, String) {
        switch outcome {
        case .finished: exitCode == 0 ? ("Eseguito", "checkmark.circle") : ("Finito con errore \(exitCode ?? -1)", "exclamationmark.circle")
        case .refused: ("Rifiutato", "hand.raised")
        case .stopped: ("Fermato", "stop.circle")
        case .timedOut: ("Tempo scaduto", "clock.badge.exclamationmark")
        case .notRun: ("Non eseguito", "minus.circle")
        }
    }
}

/// Fixed by the first message, like the effort.
struct ProjectPicker: View {
    @Environment(AppModel.self) private var model
    @State private var naming = false

    var body: some View {
        let project = model.current?.project
        Menu(project ?? "Solo chat", systemImage: project == nil ? "bubble.left" : "shippingbox") {
            Button("Solo chat") { model.setProject(nil) }
            if !model.projects.isEmpty {
                Section("Lavora in un progetto isolato") {
                    ForEach(model.projects, id: \.self) { p in Button(p) { model.setProject(p) } }
                }
            }
            Divider()
            Button("Nuovo progetto…") { naming = true }
        }
        .labelStyle(.titleAndIcon).fixedSize()
        .help("In un progetto il modello può proporre comandi, che girano solo nel suo workshop isolato")
        .sheet(isPresented: $naming) { NewProjectSheet() }
    }
}

struct WorkshopBanner: View {
    @Environment(AppModel.self) private var model
    @State private var creating = false
    @State private var showing = false

    var body: some View {
        if let p = model.current?.project {
            Group {
                switch model.setup.state(p) {
                // Not an EmptyView: the check below would never start.
                case .unknown: Text("Controllo l'ambiente isolato…").foregroundStyle(.secondary)
                case .ready:
                    HStack {
                        Label(p, systemImage: "checkmark.shield").foregroundStyle(.secondary).lineLimit(1)
                            .help("Ambiente isolato pronto")
                        if model.downloading.contains(p) { ProgressView().controlSize(.small); Text("Scarico il codice…").foregroundStyle(.secondary) }
                        else if let why = model.repositoryProblems[p] { Label("Codice non scaricato", systemImage: "exclamationmark.triangle").foregroundStyle(.orange).help(why) }
                        Spacer()
                        ConfirmationMenu(project: p)
                        Button("Attività", systemImage: "list.bullet.rectangle") { model.showsActivity.toggle() }
                            .help("Comandi eseguiti e accessi al web")
                        Button("Progetto…", systemImage: "shippingbox") { showing = true }
                            .help("File, siti, versioni, repository e chiavi del progetto")
                    }
                case .preparing(let step):
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(step + "…").foregroundStyle(.secondary) }
                case .missingVM(let why):
                    HStack(alignment: .firstTextBaseline) {
                        Label(why, systemImage: "shield.slash")
                        Spacer()
                        Button("Crea la macchina virtuale…") { creating = true }.disabled(model.setup.isPreparing)
                    }
                    .confirmationDialog("Creare la macchina virtuale?", isPresented: $creating) {
                        Button("Crea") { model.setup.prepare(p) }
                    } message: {
                        Text("Serve una volta sola, per tutti i progetti. Scarica Ubuntu e Workshop, occupa circa 4 GB di disco e può richiedere diversi minuti.")
                    }
                case .off(let why):
                    HStack(alignment: .firstTextBaseline) {
                        Label(why, systemImage: "shield.slash").textSelection(.enabled)
                        Spacer()
                        Button("Prepara l'ambiente") { model.setup.prepare(p) }.disabled(model.setup.isPreparing)
                            .help("Accende la macchina virtuale se serve e prepara il workshop del progetto")
                    }
                }
            }
            .font(.callout)
            .sheet(isPresented: $showing) { ProjectSheet(project: p) }
            .task(id: p) { await model.setup.refresh(p) }
            .onChange(of: model.engine.activity) { _, a in if a == .idle { Task { await model.setup.refresh(p) } } }
        }
    }
}
