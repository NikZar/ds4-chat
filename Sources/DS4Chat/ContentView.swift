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
                ActivityPanel(project: activity).frame(maxHeight: .infinity, alignment: .top)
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
        .navigationTitle(model.current.map { $0.title.isEmpty ? "Nuova chat" : $0.title } ?? "DS4 Chat")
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
            Text(title.isEmpty ? "Nuova chat" : title).font(.headline).lineLimit(1)
            Spacer(minLength: 8)
            ContextGauge()
            BarButton(title: "Nuova chat", icon: .newChat, help: "Nuova chat (⌘N)") { model.newChat() }
        }
        .padding(.leading, showsSidebar ? 16 : 0).padding(.trailing, 10)
        .frame(height: WindowLayout.bar - 2 * WindowLayout.gap)
        .padding(.bottom, 4)
        .background { Color.clear.contentShape(.rect).gesture(WindowDragGesture()) }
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
        case .saving: "Salvo una copia del progetto…"
        case .restoring: "Riporto i file del progetto alla copia scelta…"
        case .reading:
            model.engine.server.prefill.map { "Leggo il contesto… \(Int($0 * 100))%" } ?? "Leggo il contesto…"
        case .thinking: "Sto ragionando…"
        case .compacting: "Riassumo la conversazione per liberare spazio…"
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

private struct ContextGauge: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let ctx = model.engine.contextSize
        if let c = model.current, ctx > 0, c.contextUsed > 0 {
            let f = min(Double(c.contextUsed) / Double(ctx), 1)
            Menu("Contesto \(Int(f * 100))%") {
                Text("\(c.contextUsed) token su \(ctx)")
                Button("Compatta adesso") { model.engine.compactNow(c.id) }
                    .disabled(model.engine.activity != .idle)
            }
            .menuStyle(.borderlessButton).fixedSize().foregroundStyle(.secondary)
            .help("Prima che lo spazio finisca, la conversazione viene riassunta da sola")
        }
    }
}

private struct Composer: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool
    /// How many messages have left, to move the button.
    @State private var sent = 0

    private func send() {
        if !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.attachments.isEmpty { sent += 1 }
        model.send()
    }

    var body: some View {
        @Bindable var model = model
        let engine = model.engine
        let busyHere = engine.activeConversation != nil && engine.activeConversation == model.selection
        VStack(alignment: .leading, spacing: 8) {
            ServerBanner()
            WorkshopBanner()
            ForEach(engine.queue.filter { $0.conversation == model.selection }) { q in
                HStack {
                    Label(q.text.isEmpty ? "Allegato" : q.text, jelly: .clock, plain: true).lineLimit(1)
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
            HStack(alignment: .bottom, spacing: 10) {
                Button("Allega file", jelly: .attach, plain: true) { model.chooseFiles() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).padding(.bottom, 5)
                    .help("Allega testi o immagini")
                TextField(busyHere ? "Scrivi intanto: lo invio appena finisce" : "Scrivi un messaggio",
                          text: $model.draft, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...10).font(.body)
                    .focused($focused)
                    .onSubmit { send(); focused = true }
                    .padding(.vertical, 5)
                    .help("Invio per spedire, Opzione-Invio per andare a capo")
                if model.current?.messages.isEmpty == true {
                    ProjectPicker()
                    Picker("Ragionamento", selection: Binding { model.current?.effort ?? .low } set: { model.setEffort($0) }) {
                        ForEach(Effort.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    .help("Quanto ragiona prima di rispondere. Resta fisso per tutta la chat.")
                }
                if busyHere {
                    Button("Interrompi", jelly: .stop, size: 26) { engine.stop() }
                        .labelStyle(.iconOnly).buttonStyle(.plain).help("Interrompi (⌘.)")
                }
                let empty = model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.attachments.isEmpty
                Button { send() } label: { MovingIcon(jelly: .send, size: 26, plays: sent) }
                    .buttonStyle(.plain).help("Invia").accessibilityLabel("Invia")
                    .opacity(empty ? 0.35 : 1).disabled(empty)
                    .animation(.easeOut(duration: 0.25).delay(empty ? 0.3 : 0), value: empty)
            }
            .padding(10)
            .background(.background.secondary, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
        }
        .frame(maxWidth: 800)
        .padding(.horizontal, 20).padding(.vertical, 12)
        .onAppear { focused = true }
        .onChange(of: model.selection) { focused = true }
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
        case .low: "Rapido"
        case .high: "Approfondito"
        case .max: "Massimo"
        }
    }
}
