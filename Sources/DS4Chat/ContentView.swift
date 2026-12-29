import DS4ChatCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    @AppStorage("showsSidebar") private var showsSidebar = true
    @AppStorage("sidebarWidth") private var sidebarWidth = 240.0
    @AppStorage("activityWidth") private var activityWidth = 340.0

    var body: some View {
        @Bindable var engine = model.engine
        let activity = model.showsActivity ? model.current?.project : nil
        HStack(spacing: 0) {
            if showsSidebar {
                Sidebar().frame(width: sidebarWidth).transition(.move(edge: .leading).combined(with: .opacity))
                WidthHandle(width: $sidebarWidth, range: 200...380)
            } else { Color.clear.frame(width: WindowLayout.gap) }
            VStack(spacing: 0) {
                ChatBar(showsSidebar: $showsSidebar)
                Transcript()
                Composer()
            }
            .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
            .card()
            .dropDestination(for: URL.self) { urls, _ in model.attach(urls); return true }
            .padding(.vertical, WindowLayout.gap)
            if let activity {
                WidthHandle(width: $activityWidth, range: 260...560, trailing: true)
                ActivityPanel(project: activity, chat: model.selection).frame(maxHeight: .infinity, alignment: .top)
                    .frame(width: activityWidth).card().padding(.vertical, WindowLayout.gap)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            Color.clear.frame(width: WindowLayout.gap)
        }
        .animation(.snappy(duration: 0.25), value: showsSidebar)
        .animation(.snappy(duration: 0.25), value: activity)
        .ignoresSafeArea(.container, edges: .top)
        .background(TallTitleBar())
        .frame(minWidth: (showsSidebar ? sidebarWidth : 0) + (activity == nil ? 0 : activityWidth) + 430, minHeight: 420)
        .navigationTitle(model.current.map { $0.title.isEmpty ? String(localized: "Nuova chat") : $0.title } ?? "DS4 Chat")
        .alert("DS4 Chat", isPresented: Binding { engine.alert != nil } set: { if !$0 { engine.alert = nil } }) {
            Button("OK") {}
        } message: { Text(engine.alert ?? "") }
    }
}

/// The top of the chat's card. Dragging it moves the window.
private struct ChatBar: View {
    @Environment(AppModel.self) private var model
    @Binding var showsSidebar: Bool

    var body: some View {
        let title = model.current?.title ?? ""
        HStack(spacing: 8) {
            if !showsSidebar {
                BarButton(title: "Mostra la barra laterale", icon: .sidebar) { showsSidebar = true }
                    .padding(.leading, WindowLayout.buttons - WindowLayout.gap)
            }
            Text(title.isEmpty ? String(localized: "Nuova chat") : title).font(.headline).lineLimit(1).allowsHitTesting(false)
            Spacer(minLength: 8)
            // The sidebar has its own, and an empty chat is already new.
            if !showsSidebar, model.current?.messages.isEmpty == false {
                BarButton(title: "Nuova chat", icon: .newChat, help: "Nuova chat (⌘N)") { model.newChat() }
            }
            if model.current?.project != nil {
                BarButton(title: model.showsActivity ? "Nascondi Attività" : "Mostra Attività", icon: .activity, help: "Attività: comandi, rete e file (⌥⌘A)", colored: model.showsActivity) {
                    model.showsActivity.toggle()
                }
                .keyboardShortcut("a", modifiers: [.command, .option])
            }
        }
        .padding(.leading, showsSidebar ? 16 : 0).padding(.trailing, 10)
        .frame(height: WindowLayout.bar - 2 * WindowLayout.gap)
        .padding(.bottom, 4)
        .titleArea()
    }
}

private struct Transcript: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let engine = model.engine
        if let c = model.current, !c.messages.isEmpty {
            let live = engine.activeConversation == c.id
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(Array(c.messages.enumerated()), id: \.element.id) { i, m in
                        if let k = c.compaction, k.tailStart == i { CompactionMark(summary: k.summary) }
                        let last = i == c.messages.count - 1
                        MessageView(message: m, live: live && last, project: c.project,
                                    regenerate: last && engine.canRegenerate(c.id) ? { engine.regenerate(c.id) } : nil)
                    }
                    if let k = c.compaction, k.tailStart == c.messages.count { CompactionMark(summary: k.summary) }
                    if live { ActivityLine() }
                    if let p = engine.proposal, p.conversation == c.id {
                        ProposalCard(proposal: p)
                        if let r = engine.siteRequests.first { SiteCard(request: r) }
                    }
                }
                .padding(20)
                .frame(maxWidth: 800)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
            .id(c.id)
        } else {
            ContentUnavailableView("Di cosa parliamo?", jelly: .thread,
                                   description: Text("Tutto resta su questo Mac. Puoi trascinare qui testi e immagini."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct ActivityLine: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let text: String? = switch model.engine.activity {
        case .idle, .answering, .confirming, .running: nil
        case .saving: String(localized: "Salvo una copia del progetto…")
        case .restoring: String(localized: "Riporto i file del progetto alla copia scelta…")
        case .reading:
            model.engine.server.prefill.map { String(localized: "Leggo il contesto… \(Int($0 * 100))%") } ?? String(localized: "Leggo il contesto…")
        case .thinking: String(localized: "Sto ragionando…")
        case .compacting: String(localized: "Riassumo la conversazione per liberare spazio…")
        }
        if let text {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(text).foregroundStyle(.secondary) }
        }
    }
}

private struct CompactionMark: View {
    let summary: String
    var body: some View {
        DisclosureGroup("I messaggi precedenti sono stati riassunti per il modello") {
            Text(summary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
        }
        .font(.callout).foregroundStyle(.secondary)
    }
}

/// Where the chat works and how, in one quiet line under the message.
private struct ComposerFooter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ViewThatFits(in: .horizontal) { line(short: false); line(short: true) }
            .font(.callout).padding(.horizontal, 10)
    }

    private func line(short: Bool) -> some View {
        HStack(spacing: 16) {
            ProjectPicker()
            if let p = model.current?.project {
                ConfirmationMenu(project: p, short: short).menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            }
            Spacer(minLength: 0)
            EffortMenu()
            ContextGauge()
        }
    }
}

struct FooterButton: View {
    let title: String
    let jelly: Jelly
    var short = false
    let action: @MainActor () -> Void

    var body: some View {
        if short { Button(title, jelly: jelly, action: action).labelStyle(.iconOnly).buttonStyle(.plain) }
        else { Button(title, jelly: jelly, action: action).labelStyle(.titleAndIcon).buttonStyle(.plain).fixedSize() }
    }
}

/// Can change only before the first message: then it stays for the whole chat.
private struct EffortMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let c = model.current {
            let text = Text("DS4  ") + Text(c.effort.label).foregroundStyle(.secondary)
            if c.messages.isEmpty {
                Menu {
                    Picker("Ragionamento", selection: Binding { c.effort } set: { model.setEffort($0) }) {
                        ForEach(Effort.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: { text }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("Quanto ragiona prima di rispondere. Resta fisso per tutta la chat.")
            } else { text.fixedSize().help("Quanto ragiona. Si sceglie prima del primo messaggio.") }
        }
    }
}

private struct ContextGauge: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let ctx = model.engine.contextSize
        if let c = model.current, ctx > 0, c.contextUsed > 0 {
            let f = min(Double(c.contextUsed) / Double(ctx), 1)
            Menu {
                Text("Contesto usato: \(Int(f * 100))%")
                Text("\(c.contextUsed) token su \(ctx)")
                Button("Compatta adesso") { model.engine.compactNow(c.id) }
                    .disabled(model.engine.activity != .idle)
            } label: {
                Capsule().fill(.primary.opacity(0.1)).frame(width: 32, height: 12)
                    .overlay(alignment: .leading) {
                        Capsule().fill(f > 0.85 ? Color.orange : .accentColor).frame(width: max(8, 28 * f), height: 8).padding(.leading, 2)
                    }
                    .contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Contesto usato: \(Int(f * 100))%. Prima che finisca, la conversazione viene riassunta da sola.")
            .accessibilityLabel("Contesto usato").accessibilityValue("\(Int(f * 100))%")
        }
    }
}

private struct Composer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool
    /// How many messages have left, to move the button.
    @State private var sent = 0
    /// The text takes more than one line.
    @State private var tall = false

    private func send() {
        if !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.attachments.isEmpty { sent += 1 }
        model.send()
    }

    var body: some View {
        @Bindable var model = model
        let engine = model.engine
        let project = model.current?.project
        let busyHere = engine.activeConversation != nil && engine.activeConversation == model.selection
        VStack(alignment: .leading, spacing: 8) {
            ServerBanner()
            WorkshopBanner()
            ForEach(engine.queue.filter { $0.conversation == model.selection }) { q in
                HStack {
                    Label(q.text.isEmpty ? String(localized: "Allegato") : q.text, jelly: .clock, plain: true).lineLimit(1)
                    Spacer()
                    Button("Modifica") { model.editQueued(q.id) }.buttonStyle(.link)
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            if !model.attachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(model.attachments) { a in
                            HStack(spacing: 4) {
                                Image(jelly: a.kind == .image ? .image : .file)
                                Text(a.name).lineLimit(1)
                                Button("Rimuovi \(a.name)", jelly: .close, plain: true) {
                                    model.attachments.removeAll { $0.id == a.id }
                                }
                                .labelStyle(.iconOnly).buttonStyle(.plain)
                            }
                            .font(.callout)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.quaternary, in: .rect(cornerRadius: 6))
                        }
                    }
                }
                .scrollIndicators(.never)
            }
            if let p = model.dictation.problem {
                HStack(alignment: .firstTextBaseline) {
                    Label(p, jelly: .warning).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Chiudi avviso", jelly: .close, plain: true, size: 12) { model.dictation.problem = nil }.labelStyle(.iconOnly).buttonStyle(.plain)
                }
                .font(.callout)
            }
            // One field that never changes identity, or it would lose the cursor:
            // when the text wraps, it moves above the buttons.
            ZStack(alignment: .bottom) {
                TextField(model.dictation.state == .listening ? "Ti ascolto…" : busyHere ? "Scrivi intanto: lo invio appena finisce" : "Scrivi un messaggio",
                          text: $model.draft, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...12).font(.system(size: 14))
                    .focused($focused)
                    .onSubmit { send(); focused = true }
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { if $0 > 26 { tall = true } }
                    .onChange(of: model.draft) { _, d in if d.count < 20, !d.contains("\n") { tall = false } }
                    .padding(.vertical, 5.5)
                    .padding(.leading, tall ? 6 : 34).padding(.trailing, tall ? 6 : busyHere ? 102 : 68)
                    .padding(.bottom, tall ? 34 : 0)
                    .help("Invio per spedire, Opzione-Invio per andare a capo")
                HStack(spacing: 6) {
                    Button("Allega file", jelly: .attach, plain: true, size: 18) { model.chooseFiles() }
                        .labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 28, height: 28)
                        .help("Allega testi o immagini")
                    Spacer(minLength: 0)
                    DictationButton()
                    if busyHere {
                        Button("Interrompi", jelly: .stop, size: 28) { engine.stop() }
                            .labelStyle(.iconOnly).buttonStyle(.plain).help("Interrompi (⌘.)")
                    }
                    let empty = model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.attachments.isEmpty
                    Button { send() } label: { MovingIcon(jelly: .send, size: 28, plays: sent) }
                        .buttonStyle(.plain).help("Invia").accessibilityLabel("Invia")
                        .opacity(empty ? 0.35 : 1).disabled(empty)
                        .animation(.easeOut(duration: 0.25).delay(empty ? 0.3 : 0), value: empty)
                }
            }
            .padding(9)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(scheme == .dark ? Color(white: 0.17) : .white)
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
            }
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.separator) }
            ComposerFooter()
        }
        .task(id: project) { if let project { await model.setup.refresh(project) } }
        .onChange(of: engine.activity) { _, a in if a == .idle, let project { Task { await model.setup.refresh(project) } } }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 10)
        .onAppear { focused = true }
        .onChange(of: model.selection) { focused = true; model.dictation.stop() }
    }
}

private struct ServerBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.engine.server.state {
        case .ready: EmptyView()
        case .starting:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Carico il modello in memoria. Puoi già scrivere.").foregroundStyle(.secondary)
            }
        case .stopping: Text("Chiudo il modello…").foregroundStyle(.secondary)
        case .stopped:
            HStack { Text("Il modello non è in memoria."); Button("Avvia") { model.start() } }
        case .failed(let why):
            HStack(alignment: .firstTextBaseline) {
                Label(why, jelly: .warning).textSelection(.enabled)
                Spacer()
                Button("Riprova") { model.start() }
                Button("Cartella…") { model.chooseFolder() }
            }
        }
    }
}

extension Effort {
    var label: String {
        switch self {
        case .low: String(localized: "Rapido")
        case .high: String(localized: "Approfondito")
        case .max: String(localized: "Massimo")
        }
    }
}
