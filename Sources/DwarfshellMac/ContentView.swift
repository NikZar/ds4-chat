import DwarfshellCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    @AppStorage("showsSidebar") private var showsSidebar = true
    @AppStorage("sidebarWidth") private var sidebarWidth = 240.0
    @AppStorage("activityWidth") private var activityWidth = 340.0

    var body: some View {
        @Bindable var model = model
        @Bindable var engine = model.engine
        Group { if let page = model.welcomePage { WelcomeView(page: page) } else { main } }
            .ignoresSafeArea(.container, edges: .top)
            .background(TallTitleBar())
            .tint(.iconModel)
            .navigationTitle(model.current.map { $0.title.isEmpty ? String(localized: "New chat") : $0.title } ?? "Dwarfshell")
            .sheet(isPresented: $model.namesFirstProject) { NewProjectSheet(opens: true) }
            .alert("Dwarfshell", isPresented: Binding { engine.alert != nil } set: { if !$0 { engine.alert = nil } }) {
                Button("OK") {}
            } message: { Text(engine.alert ?? "") }
    }

    private var main: some View {
        let page = model.settingsPage
        let activity = model.showsActivity && page == nil ? model.current?.project : nil
        // The settings are chosen there, even when the user keeps it hidden.
        let sidebar = showsSidebar || page != nil
        return HStack(spacing: 0) {
            if sidebar {
                Group { if page == nil { Sidebar() } else { SettingsSidebar() } }.frame(width: sidebarWidth).transition(.move(edge: .leading).combined(with: .opacity))
                WidthHandle(width: $sidebarWidth, range: 200...380)
            } else { Color.clear.frame(width: WindowLayout.gap) }
            ZStack {
                // It stays there, to be found at the same point.
                VStack(spacing: 0) {
                    ChatBar(showsSidebar: $showsSidebar)
                    Transcript()
                    Composer()
                }
                .opacity(page == nil ? 1 : 0).disabled(page != nil).allowsHitTesting(page == nil).accessibilityHidden(page != nil)
                if let page { SettingsView(page: page) }
            }
            .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
            .card()
            .dropDestination(for: URL.self) { urls, _ in
                guard model.settingsPage == nil else { return false }
                model.attach(urls)
                return true
            }
            .padding(.vertical, WindowLayout.gap)
            if let activity {
                WidthHandle(width: $activityWidth, range: 260...560, trailing: true)
                ActivityPanel(project: activity, chat: model.selection).frame(maxHeight: .infinity, alignment: .top)
                    .frame(width: activityWidth).card().padding(.vertical, WindowLayout.gap)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            Color.clear.frame(width: WindowLayout.gap)
        }
        .animation(.snappy(duration: 0.25), value: sidebar)
        .animation(.snappy(duration: 0.25), value: activity)
        .frame(minWidth: (sidebar ? sidebarWidth : 0) + (activity == nil ? 0 : activityWidth) + 430, minHeight: 420)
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
                BarButton(title: "Show Sidebar", icon: .sidebar) { showsSidebar = true }
                    .padding(.leading, WindowLayout.buttons - WindowLayout.gap)
            }
            Text(title.isEmpty ? String(localized: "New chat") : title).font(.headline).lineLimit(1).allowsHitTesting(false)
            Spacer(minLength: 8)
            PhoneBadge()
            // The sidebar has its own, and an empty chat is already new.
            if !showsSidebar, model.current?.messages.isEmpty == false {
                BarButton(title: "New chat", icon: .newChat, help: "New chat (⌘N)") { model.newChat() }
            }
            if model.current?.project != nil {
                BarButton(title: model.showsActivity ? "Hide Activity" : "Show Activity", icon: .activity, help: "Activity: commands, network and files (⌥⌘A)", colored: model.showsActivity) {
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
    /// Every message on screen is measured exactly: a very long chat starts from its last ones.
    private static let page = 30
    @State private var shown = Transcript.page

    var body: some View {
        let engine = model.engine
        if let c = model.current, !c.messages.isEmpty {
            let live = engine.activeConversation == c.id
            SteadyScroll {
                VStack(alignment: .leading, spacing: 18) {
                    let first = max(0, c.messages.count - shown)
                    if first > 0 {
                        Button("Show earlier messages") { shown += Self.page }.buttonStyle(.link).font(.callout).frame(maxWidth: .infinity)
                    }
                    ForEach(Array(c.messages.enumerated().dropFirst(first)), id: \.element.id) { i, m in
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
                // Narrower than the message bar, and as far from both sides.
                .padding(.leading, WindowLayout.messageMargin).padding(.trailing, WindowLayout.messageMargin - WindowLayout.scrollBar)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
            .id(c.id)
            .onChange(of: c.id) { shown = Self.page }
        } else {
            ContentUnavailableView("What shall we talk about?", jelly: .thread,
                                   description: Text("Everything stays on this Mac. You can drag text files and images here."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct ActivityLine: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let text: String? = switch model.engine.activity {
        case .idle, .answering, .confirming, .running: nil
        case .saving: String(localized: "Saving a copy of the project…")
        case .restoring: String(localized: "Restoring the project files to the chosen copy…")
        case .reading:
            model.engine.server.prefill.map { String(localized: "Reading the context… \(Int($0 * 100))%") } ?? String(localized: "Reading the context…")
        case .thinking: String(localized: "Reasoning…")
        case .compacting: String(localized: "Summarizing the conversation to free up space…")
        }
        if let text {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(text).foregroundStyle(.secondary) }
        }
    }
}

private struct CompactionMark: View {
    let summary: String
    var body: some View {
        DisclosureGroup("Earlier messages have been summarized for the model") {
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
                ConfirmationMenu(project: p, short: short).buttonStyle(.plain)
                WebMenu(project: p, short: short).buttonStyle(.plain)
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
                    Picker("Reasoning", selection: Binding { c.effort } set: { model.setEffort($0) }) {
                        ForEach(Effort.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: { text }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("How much it reasons before answering. It stays the same for the whole chat.")
            } else { text.fixedSize().help("How much it reasons. Choose it before the first message.") }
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
        let speaking = model.dictation.isOpen, tall = tall || speaking
        VStack(alignment: .leading, spacing: 8) {
            ServerBanner()
            WorkshopBanner()
            ForEach(engine.queue.filter { $0.conversation == model.selection }) { q in
                HStack {
                    Label(q.text.isEmpty ? String(localized: "Attachment") : q.text, jelly: .clock, plain: true).lineLimit(1)
                    Spacer()
                    Button("Edit") { model.editQueued(q.id) }.buttonStyle(.link)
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
                                Button("Remove \(a.name)", jelly: .close, plain: true) {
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
                HStack {
                    Label(p, jelly: .warning).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss", jelly: .close, plain: true, size: 12) { model.dictation.problem = nil }.labelStyle(.iconOnly).buttonStyle(.plain)
                }
                .barCard(.iconWaiting)
            }
            // One field that never changes identity, or it would lose the cursor:
            // when the text wraps, it moves above the buttons.
            ZStack(alignment: .bottom) {
                TextField(speaking ? "Listening…" : busyHere ? "Keep writing: it will be sent when this one ends" : "Write a message",
                          text: $model.draft, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...12)
                    // Still being heard: the last words may change.
                    .font(speaking ? .system(size: 14).italic() : .system(size: 14))
                    .foregroundStyle(speaking ? .secondary : .primary)
                    .focused($focused)
                    .onSubmit { send(); focused = true }
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { if $0 > 26 { self.tall = true } }
                    .onChange(of: model.draft) { _, d in if d.count < 20, !d.contains("\n") { self.tall = false } }
                    .padding(.vertical, 5.5)
                    .padding(.leading, tall ? 6 : 34).padding(.trailing, tall ? 6 : busyHere ? 102 : 68)
                    .padding(.bottom, tall ? 34 : 0)
                    .help("Return to send, Option-Return for a new line")
                HStack(spacing: 6) {
                    Button("Attach files", jelly: .attach, plain: true, size: 18) { model.chooseFiles() }
                        .labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 28, height: 28)
                        .help("Attach text or images")
                    if speaking { VoiceWave().padding(.horizontal, 4) } else { Spacer(minLength: 0) }
                    DictationButton()
                    // One stop at a time: ⌘. still stops the reply.
                    if busyHere, !speaking {
                        Button("Stop", jelly: .stop, size: 28) { engine.stop() }
                            .labelStyle(.iconOnly).buttonStyle(.plain).help("Stop (⌘.)")
                    }
                    let empty = model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.attachments.isEmpty
                    Button { send() } label: { MovingIcon(jelly: .send, size: 28, plays: sent) }
                        .buttonStyle(.plain).help("Send").accessibilityLabel("Send")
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
        .padding(.horizontal, WindowLayout.chatMargin).padding(.top, 10).padding(.bottom, 10)
        .onAppear { focused = true }
        .onChange(of: model.selection) { focused = true; model.dictation.stop() }
        .onChange(of: model.settingsPage == nil) { _, back in focused = back }
    }
}

private struct ServerBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.downloader.isBusy {
            StatusCard(title: String(localized: "Downloading the model… \(model.downloader.fraction.formatted(.percent.precision(.fractionLength(0))))"),
                       detail: String(localized: "You can already write: the message leaves on its own when the model is ready."), color: .iconModel) {
                Button("Show") { model.openSettings(.health) }
            }
        } else { server }
    }

    @ViewBuilder private var server: some View {
        switch model.engine.server.state {
        case .ready: EmptyView()
        case .starting:
            StatusCard(title: String(localized: "Loading the model…"),
                       detail: String(localized: "You can already write: the message leaves on its own when the model is ready."), color: .iconModel)
        case .stopping where model.isResting, .stopped where model.isResting:
            StatusCard(title: String(localized: "The model is resting"),
                       detail: String(localized: "It has freed the Mac's memory. It comes back on its own when you return here."), jelly: .clock, color: .iconModel)
        case .stopping: StatusCard(title: String(localized: "Closing the model…"), color: .iconModel)
        case .stopped:
            StatusCard(title: String(localized: "The model is off"),
                       detail: String(localized: "You can write, but the messages wait until you start it."), jelly: .warning, color: .iconWaiting) {
                Button("Start") { model.start() }
            }
        case .failed(let why):
            StatusCard(title: why, detail: String(localized: "You can write, but the messages wait until the model starts."), jelly: .warning, color: .iconWaiting) {
                HStack {
                    Button("Folder…") { model.chooseFolder() }
                    Button("Try again") { model.start() }
                }
            }
        }
    }
}

extension Effort {
    var label: String {
        switch self {
        case .low: String(localized: "Quick")
        case .high: String(localized: "Thorough")
        case .max: String(localized: "Maximum")
        }
    }
}
