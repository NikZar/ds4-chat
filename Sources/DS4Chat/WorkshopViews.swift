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
                Label("Contiene caratteri invisibili, indicati con ⟨U+…⟩", jelly: .warning)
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
            Label(running ? "In esecuzione nel workshop «\(proposal.project)»" : "Eseguire questo comando?", jelly: .terminal)
                .font(.headline)
            CommandText(command: proposal.command)
            if let w = proposal.warning, !running { Label(w, jelly: .warning).font(.callout).foregroundStyle(.orange) }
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
                    Label { Text(title) } icon: {
                        ArrivingIcon(jelly: icon, since: r.outcome == .finished && r.exitCode == 0 ? r.startedAt?.addingTimeInterval(r.seconds ?? 0) : nil)
                    }
                    Text(verbatim: Workshop.visible(r.command.split(separator: "\n").first.map(String.init) ?? ""))
                        .font(.system(.callout, design: .monospaced)).lineLimit(1).truncationMode(.tail)
                }
            }
            .font(.callout).foregroundStyle(.secondary)
        }
    }
}

extension CommandRecord {
    var label: (String, Jelly) {
        switch outcome {
        case .finished: exitCode == 0 ? (String(localized: "Eseguito"), Jelly.check) : (String(localized: "Finito con errore \(exitCode ?? -1)"), .circleAlert)
        case .refused: (String(localized: "Rifiutato"), .block)
        case .stopped: (String(localized: "Fermato"), .stop)
        case .timedOut: (String(localized: "Tempo scaduto"), .alarm)
        case .notRun: (String(localized: "Non eseguito"), .circleX)
        }
    }
}

/// Fixed by the first message, like the effort.
/// The chat's project. It can change only before the first message.
struct ProjectPicker: View {
    @Environment(AppModel.self) private var model
    @State private var naming = false
    @State private var showing = false

    var body: some View {
        let project = model.current?.project, title = project ?? String(localized: "Solo chat")
        Group {
            if model.current?.messages.isEmpty == true {
                Menu {
                    Button("Solo chat") { model.setProject(nil) }
                    if !model.projects.isEmpty {
                        Section("Lavora in un progetto isolato") {
                            ForEach(model.projects, id: \.self) { p in Button(p) { model.setProject(p) } }
                        }
                    }
                    Divider()
                    Button("Nuovo progetto…") { naming = true }
                    if project != nil { Button("File, siti, versioni e chiavi…") { showing = true } }
                } label: {
                    Label(title, jelly: project == nil ? .thread : .package, plain: project == nil).labelStyle(.titleAndIcon)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("In un progetto il modello può proporre comandi, che girano solo nel suo workshop isolato")
            } else if project != nil {
                FooterButton(title: title, jelly: .package) { showing = true }
                    .help("File, siti, versioni, repository e chiavi di «\(title)»")
            } else {
                Label(title, jelly: .thread, plain: true).labelStyle(.titleAndIcon).foregroundStyle(.secondary).fixedSize()
            }
        }
        .accessibilityLabel(Text(verbatim: title))
        .sheet(isPresented: $naming) { NewProjectSheet() }
        .sheet(isPresented: $showing) { if let project { ProjectSheet(project: project) } }
    }
}

struct WorkshopBanner: View {
    @Environment(AppModel.self) private var model
    @State private var creating = false

    var body: some View {
        if let p = model.current?.project {
            Group {
                switch model.setup.state(p) {
                case .unknown: Text("Controllo l'ambiente isolato…").foregroundStyle(.secondary)
                case .ready:
                    if model.downloading.contains(p) { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Scarico il codice…").foregroundStyle(.secondary) } }
                    else if let why = model.repositoryProblems[p] { Label("Codice non scaricato", jelly: .warning).foregroundStyle(.orange).help(why) }
                case .preparing(let step):
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(step + "…").foregroundStyle(.secondary) }
                case .missingVM(let why):
                    HStack(alignment: .firstTextBaseline) {
                        Label(why, jelly: .shieldAlert)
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
                        Label(why, jelly: .shieldAlert).textSelection(.enabled)
                        Spacer()
                        Button("Prepara l'ambiente") { model.setup.prepare(p) }.disabled(model.setup.isPreparing)
                            .help("Accende la macchina virtuale se serve e prepara il workshop del progetto")
                    }
                }
            }
            .font(.callout)
        }
    }
}
