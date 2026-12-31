import DS4Link
import DwarfshellCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    @AppStorage("showsSidebar") private var showsSidebar = true
    @AppStorage("sidebarWidth") private var sidebarWidth = 240.0
    @AppStorage("activityWidth") private var panelWidth = 360.0
    @State private var peeks = false

    var body: some View {
        @Bindable var model = model
        Group { if let page = model.welcomePage { WelcomeView(page: page) } else { main } }
            .ignoresSafeArea(.container, edges: .top)
            .background(TallTitleBar())
            .tint(.iconModel)
            .navigationTitle(model.current.map { $0.title.isEmpty ? String(localized: "New chat") : $0.title } ?? "Dwarfshell")
            .sheet(isPresented: $model.namesFirstProject) { NewProjectSheet(opens: true) }
            .alert("Dwarfshell", isPresented: Binding { model.shownAlert != nil } set: { if !$0 { model.closeAlert() } }) {
                Button("OK") {}
            } message: { Text(model.shownAlert ?? "") }
    }

    private var main: some View {
        let page = model.settingsPage
        let panel = model.showsPanel && page == nil ? model.current?.project : nil
        // The settings are chosen there, even when the user keeps it hidden.
        let sidebar = showsSidebar || page != nil
        let range = WindowLayout.panel(beside: sidebar ? sidebarWidth : 0), width = min(max(panelWidth, range.lowerBound), range.upperBound)
        return HStack(spacing: 0) {
            if sidebar {
                Group { if page == nil { Sidebar() } else { SettingsSidebar() } }.frame(width: sidebarWidth).transition(.move(edge: .leading).combined(with: .opacity))
                WidthHandle(width: $sidebarWidth, range: 200...380)
            } else { Color.clear.frame(width: WindowLayout.gap) }
            ZStack {
                // It stays there, to be found at the same point.
                VStack(spacing: 0) {
                    ChatBar(showsSidebar: $showsSidebar, peeks: $peeks)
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
            if let panel {
                WidthHandle(width: Binding { width } set: { panelWidth = $0 }, range: range, trailing: true)
                // Another project starts anew: nothing typed for one ends up in the other.
                ProjectPanel(project: panel, chat: model.selection).id(panel).frame(maxHeight: .infinity, alignment: .top)
                    .frame(width: width).card().padding(.vertical, WindowLayout.gap)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            Color.clear.frame(width: WindowLayout.gap)
        }
        .modifier(SidebarPeek(isAllowed: !sidebar, width: sidebarWidth, isOpen: $peeks))
        .animation(.snappy(duration: 0.25), value: sidebar)
        .animation(.snappy(duration: 0.25), value: panel)
        .frame(minWidth: (sidebar ? sidebarWidth : 0) + (panel == nil ? 0 : width) + 430, minHeight: 420)
    }
}

/// The top of the chat's card. Dragging it moves the window.
private struct ChatBar: View {
    @Environment(AppModel.self) private var model
    @Binding var showsSidebar: Bool
    @Binding var peeks: Bool

    var body: some View {
        let title = model.current?.title ?? ""
        HStack(spacing: 8) {
            if !showsSidebar {
                BarButton(title: "Show Sidebar", icon: .sidebar) { showsSidebar = true }
                    .modifier(PeekTrigger(isOpen: $peeks))
                    .padding(.leading, WindowLayout.buttons - WindowLayout.gap)
            }
            Text(title.isEmpty ? String(localized: "New chat") : title).font(.headline).lineLimit(1).allowsHitTesting(false)
            Spacer(minLength: 8)
            PhoneBadge()
            // The sidebar has its own, and an empty chat is already new.
            if !showsSidebar, model.current?.messages.isEmpty == false {
                BarButton(title: "New chat", icon: .newChat, help: "New chat (⌘N)") { model.newChat() }
            }
            if let p = model.current?.project {
                let programs = model.engine.sessions.on(p).count
                BarButton(title: model.showsPanel ? "Hide the project" : "Show the project", icon: .activity, help: "The project: activity, files, sites and the rest (⌥⌘A)", colored: model.showsPanel) {
                    model.showsPanel.toggle()
                }
                .keyboardShortcut("a", modifiers: [.command, .option])
                // With the panel closed, a dot says that something is still on.
                .overlay(alignment: .topTrailing) {
                    if programs > 0, !model.showsPanel { Circle().fill(.green).frame(width: 7, height: 7).padding(4).allowsHitTesting(false) }
                }
                .accessibilityValue(programs > 0 ? Text("\(programs) running programs") : Text(verbatim: ""))
            }
        }
        .padding(.leading, showsSidebar ? 16 : 0).padding(.trailing, 10)
        .cardBar()
    }
}

private struct Transcript: View {
    @Environment(AppModel.self) private var model
    /// Every message on screen is measured exactly: a very long chat starts from its last ones.
    private static let page = 30
    @State private var shown = Transcript.page
    @State private var position = ScrollPosition(edge: .bottom)
    /// Where the chat is. Read only at a click: no view depends on it.
    @State private var offset = Offset()
    private final class Offset { var y = 0.0 }

    /// The steps whose reply has yet to come.
    private static func ongoing(_ parts: [ChatPart]) -> String? {
        for p in parts.reversed() {
            switch p {
            case .steps: return p.id
            case .reply(let m) where m.text.isEmpty && m.error == nil && !m.interrupted: continue
            default: return nil
            }
        }
        return nil
    }

    var body: some View {
        let engine = model.engine
        if let c = model.current, !c.messages.isEmpty {
            let live = engine.activeConversation == c.id
            SteadyScroll {
                VStack(alignment: .leading, spacing: 18) {
                    let parts = ChatPart.parts(of: c, live: live && ![.compacting, .restoring].contains(engine.activity)), first = max(0, parts.count - shown)
                    let last = c.messages.last?.id, steps = Self.ongoing(parts)
                    if first > 0 {
                        Button("Show earlier messages") { shown += Self.page }.buttonStyle(.link).font(.callout).frame(maxWidth: .infinity)
                    }
                    let plans = ReplyPart.plans(in: parts)
                    let told = Set(zip(parts, parts.dropFirst()).filter { $0.0.hasCommands }.map(\.1.id))
                    ForEach(parts.dropFirst(first)) { part in
                        switch part {
                        case .user(let m): MessageView(message: m, live: false, project: c.project, regenerate: nil).equatable()
                        case .steps(let s, _):
                            if let p = plans.above[part.id] { ShownPart(part: p, project: c.project, answers: false, plan: (true, live && plans.current == part.id)) }
                            StepsView(steps: s, live: live && part.id == steps).equatable()
                        // Nothing to say yet: it would take an empty space. The line of the steps speaks for it.
                        case .reply(let m) where live && m.id == last && m.text.isEmpty && engine.activity != .answering: EmptyView()
                        case .reply(let m):
                            MessageView(message: m, live: live && m.id == last, project: c.project, isLatest: m.id == last,
                                        plan: (!plans.hidden.contains(m.id), false),
                                        regenerate: m.id == last && engine.canRegenerate(c.id) ? { @MainActor in engine.regenerate(c.id) } : nil,
                                        recap: c.project != nil && told.contains(part.id) ? { @MainActor in recap(m.id, in: c.id) } : nil).equatable()
                        case .summary(let s): CompactionMark(summary: s)
                        }
                    }
                    if !live, let p = c.project, !model.isLight(p), c.lacksBrowser { BrowserOffer(project: p, chat: c.id) }
                    if !live, let p = c.project {
                        let doors = DoorTool.unknown(to: c, model.settings(p).doors, context: model.context)
                        if !doors.isEmpty { NewDoors(project: p, names: doors.map(\.title)) }
                    }
                    if let p = c.project, engine.sessions.on(p).contains(where: \.isBrowser) { SeeBrowser(project: p) }
                    if live { ActivityLine(afterSteps: steps != nil) }
                    // A command that runs on its own is in the line of the steps. It is shown whole when the user must decide.
                    if let p = engine.proposal, p.conversation == c.id, engine.activity != .running || !engine.siteRequests.isEmpty || p.addsBrowser {
                        if p.addsBrowser { BrowserCard(proposal: p) } else if let d = p.door { DoorCard(proposal: p, door: d) } else { ProposalCard(proposal: p) }
                        if let r = engine.siteRequests.first { SiteCard(request: r) }
                    }
                }
                // Narrower than the message bar, and as far from both sides.
                .padding(.leading, WindowLayout.messageMargin).padding(.trailing, WindowLayout.messageMargin - WindowLayout.scrollBar)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
            .scrollPosition($position)
            .onScrollGeometryChange(for: Double.self) { $0.contentOffset.y + $0.contentInsets.top } action: { offset.y = $1 }
            .environment(\.holdsScroll, HoldsScroll(chat: c.id) { change in
                // Otherwise the chat stays at its end, and what the user clicked runs away.
                position.scrollTo(y: offset.y)
                Task { try? await Task.sleep(for: .milliseconds(20)); change() }
            })
            .onChange(of: c.messages.last { $0.role == .user }?.id) { position.scrollTo(edge: .bottom) }
            .id(c.id)
            .onChange(of: c.id) { shown = Self.page; position = ScrollPosition(edge: .bottom) }
        } else {
            ContentUnavailableView("What shall we talk about?", jelly: .thread,
                                   description: Text("Everything stays on this Mac. You can drag text files, PDFs and images here."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension Transcript {
    /// Opens the panel on what came of the request that this reply answers, and has it written if it is missing.
    fileprivate func recap(_ reply: Message.ID, in id: UUID) {
        guard let c = model.engine.conversation(id), let asked = c.messages.prefix(while: { $0.id != reply }).last(where: \.isRequest) else { return }
        UserDefaults.standard.set(false, forKey: "activityWholeProject")
        UserDefaults.standard.set(true, forKey: "activity.recap")
        model.recapShown = asked.id == c.messages.last(where: \.isRequest)?.id ? nil : asked.id
        model.show(.activity)
        if asked.recap == nil { model.recap(asked.id, in: c.id) }
    }
}

struct ActivityLine: View {
    @Environment(AppModel.self) private var model
    /// The line of the steps already says what the agent is doing.
    var afterSteps = false

    /// What the line of the steps says while they go on.
    static func step(_ engine: ChatEngine) -> Text? {
        switch engine.activity {
        case .idle, .answering, .compacting: nil
        case .running where engine.proposal?.addsBrowser == true: Text("Adding the browser")
        case .running: (engine.proposal?.session.map(\.text) ?? engine.proposal?.door.map(\.text)) ?? Text("Running: \(CommandName(engine.proposal?.command ?? "").text)")
        case .confirming: Text("Waiting for your answer")
        default: words(engine).map { Text(verbatim: $0) }
        }
    }

    var body: some View {
        if let text = Self.words(model.engine), !afterSteps || model.engine.activity == .compacting {
            HStack(spacing: 8) { Image(jelly: .clock, plain: true, size: 14).frame(width: 16); Text(text); Elapsed() }.font(.callout).foregroundStyle(.secondary)
        }
    }

    private static func words(_ engine: ChatEngine) -> String? {
        switch engine.activity {
        case .idle, .answering, .confirming, .running: nil
        case .saving: String(localized: "Saving a copy of the project…")
        case .restoring: String(localized: "Restoring the project files to the chosen copy…")
        case .reading:
            engine.server.prefill.map { String(localized: "Reading the context… \(Int($0 * 100))%") } ?? String(localized: "Reading the context…")
        case .thinking: String(localized: "Reasoning…")
        case .compacting: String(localized: "Summarizing the conversation to free up space…")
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
        if short { Button(title, jelly: jelly, action: action).labelStyle(.iconOnly).buttonStyle(.jelly) }
        else { Button(title, jelly: jelly, action: action).labelStyle(.titleAndIcon).buttonStyle(.jelly).fixedSize() }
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
                // Still the user's: it can change, or wait for the end, until the agent reads it.
                let enters = engine.entersAtNextStep(q)
                HStack {
                    Label(q.text.isEmpty ? String(localized: "Attachment") : q.text, jelly: enters ? .send : .clock, plain: true).lineLimit(1)
                    Text(!busyHere ? "In line" : !enters ? "In line: after this work" : engine.waitsForUser(q.conversation) ? "Enters after your answer" : "Enters at the next step")
                        .font(.caption).lineLimit(1).fixedSize()
                    Spacer()
                    if busyHere {
                        Button(q.later ? "At the next step" : "After this work") { engine.setLater(!q.later, for: q.id) }.buttonStyle(.link)
                            .help(q.later ? "The agent reads it before its next step" : "It waits for the agent to finish, and starts a new request")
                    }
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
                                .labelStyle(.iconOnly).buttonStyle(.jelly)
                            }
                            .font(.callout)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.quaternary, in: .rect(cornerRadius: 6))
                        }
                    }
                }
                .scrollIndicators(.never)
            }
            if let p = model.attachmentProblem {
                HStack {
                    Label(p, jelly: .warning).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss", jelly: .close, plain: true, size: 12) { model.attachmentProblem = nil }.labelStyle(.iconOnly).buttonStyle(.jelly)
                }
                .barCard(.iconWaiting)
            }
            if let p = model.dictation.problem {
                HStack {
                    Label(p, jelly: .warning).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss", jelly: .close, plain: true, size: 12) { model.dictation.problem = nil }.labelStyle(.iconOnly).buttonStyle(.jelly)
                }
                .barCard(.iconWaiting)
            }
            // One field that never changes identity, or it would lose the cursor:
            // when the text wraps, it moves above the buttons.
            ZStack(alignment: .bottom) {
                TextField(speaking ? "Listening…" : busyHere ? "Correct it while it works: it reads you at its next step" : "Write a message",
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
                    .help(busyHere ? "Return to correct it at its next step, Command-Return to send when it has finished, Option-Return for a new line" : "Return to send, Option-Return for a new line")
                HStack(spacing: 6) {
                    Button("Attach files", jelly: .attach, plain: true, size: 18) { model.chooseFiles() }
                        .labelStyle(.iconOnly).buttonStyle(.jelly).frame(width: 28, height: 28)
                        .help("Attach text, PDFs or images")
                    if speaking { DictationWave().padding(.horizontal, 4) } else { Spacer(minLength: 0) }
                    DictationButton()
                    // One stop at a time: ⌘. still stops the reply.
                    if busyHere, !speaking {
                        Button("Stop", jelly: .stop, size: 28) { engine.stop() }
                            .labelStyle(.iconOnly).buttonStyle(.jelly).help("Stop (⌘.)")
                    }
                    let empty = model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.attachments.isEmpty
                    if busyHere {
                        // Has no place on screen: the line of the waiting message offers the same.
                        Button("Send when it has finished") { if !empty { sent += 1 }; model.send(later: true) }
                            .keyboardShortcut(.return, modifiers: .command).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
                    }
                    Button { send() } label: { MovingIcon(jelly: .send, size: 28, plays: sent) }
                        .buttonStyle(.jelly).help(busyHere ? "Send: it reads it at its next step" : "Send").accessibilityLabel("Send")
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
        .onChange(of: model.selection) { focused = true; model.dictation.stop(); model.attachmentProblem = nil }
        .onChange(of: model.proposals) { focused = true }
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
