import DS4Link
import DwarfshellCore
import SwiftUI

/// The exact command. It wraps, so no part of it can hide off to the right.
struct CommandText: View {
    let command: String

    var body: some View {
        let shown = VisibleText.of(command)
        let lines = command.split(separator: "\n", omittingEmptySubsequences: false).count
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .vertical) {
                text(shown)
                // The bar always shows: without it a long line that wraps looks like the whole command.
                ScrollView { text(shown) }.scrollIndicators(.visible)
            }
            .frame(maxHeight: 260)
            .fixedSize(horizontal: false, vertical: true)
            .background(.background.secondary, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            if lines > 12 { Text("\(lines) lines: scroll to read all of it").font(.caption).foregroundStyle(.secondary) }
            // Few lines can still be long ones: what counts is whether all of it is in sight.
            else if command.count > 600 { Label("A long command: scroll to read all of it", jelly: .warning).font(.caption).foregroundStyle(.orange) }
            if shown != command {
                Label("Contains invisible characters, shown as ⟨U+…⟩", jelly: .warning)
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
        let running = model.engine.activity != .confirming, isLight = model.isLight(proposal.project)
        VStack(alignment: .leading, spacing: 10) {
            Label(!running && proposal.session?.action == .start ? "Start the program “\(proposal.session?.name ?? "")”?" : !running ? "Run this command?" : isLight ? "Running on the Mac, in the folder of “\(model.title(proposal.project))”" : "Running in the workshop “\(proposal.project)”", jelly: .terminal)
                .font(.headline)
            CommandText(command: proposal.command)
            if let w = proposal.warning, !running { Label(w, jelly: .warning).font(.callout).foregroundStyle(.orange) }
            if proposal.session?.action == .start, !running {
                Label("It stays on after the reply, until you or the agent stop it, or after two hours without activity. It reaches only the sites already allowed.", jelly: .clock)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if running {
                    ProgressView().controlSize(.small)
                    Button("Stop") { model.engine.stop() }
                } else {
                    Text(isLight ? "On the Mac, only in the folder of “\(model.title(proposal.project))”" : "Only in the workshop “\(proposal.project)”, never on the Mac").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Decline") { model.engine.refuse(proposal.id) }
                    DeclineAndCorrect(proposal: proposal)
                    Button(proposal.session?.action == .start ? "Start" : "Run") { model.engine.approve(proposal.id) }.buttonStyle(.borderedProminent).tint(.iconWaitingButton)
                }
            }
        }
        .noticeCard(running ? .iconCommand : .iconWaiting)
    }
}

/// A no with what the user has written as what to do instead. It comes only when something
/// is written: writing alone never answers a question, neither with a yes nor with a no.
struct DeclineAndCorrect: View {
    @Environment(AppModel.self) private var model
    let proposal: ChatEngine.Proposal

    var body: some View {
        if model.hasDraft, proposal.conversation == model.selection {
            Button("Decline and Send What You Wrote") { model.declineAndCorrect(proposal) }
                .help("The agent does not do this, and reads what you wrote instead")
        }
    }
}

/// Asks for the browser at the moment the agent needs it, and shows it on its way.
struct BrowserCard: View {
    @Environment(AppModel.self) private var model
    let proposal: ChatEngine.Proposal

    var body: some View {
        let running = model.engine.activity != .confirming
        VStack(alignment: .leading, spacing: 10) {
            Label(running ? "Adding the browser" : "Add a browser for the agent?", jelly: .globe).font(.headline)
            Text("The agent wants to use a browser, and this project has none yet. It stays in the isolated environment, apart from yours. With it the agent tries the site it is making and can open pages of the Internet: the app asks you for every new site. You will see the page with a button here in the chat.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            if !running { BrowserSize() }
            HStack {
                if running {
                    ProgressView().controlSize(.small)
                    if case .adding(let step) = model.browser.state(proposal.project) { Text(verbatim: step).font(.callout).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Stop") { model.engine.stop() }
                } else {
                    Spacer()
                    Button("Not now") { model.engine.refuse(proposal.id) }
                    Button("Add the browser") { model.engine.approve(proposal.id) }.buttonStyle(.borderedProminent).tint(.iconWaitingButton)
                }
            }
        }
        .noticeCard(running ? .iconCommand : .iconWaiting)
    }
}

/// Under a reply that had to do without the browser.
struct BrowserOffer: View {
    @Environment(AppModel.self) private var model
    let project: String
    let chat: UUID

    var body: some View {
        let state = model.browser.state(project)
        VStack(alignment: .leading, spacing: 6) {
            switch state {
            case .adding(let step):
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Adding the browser"); Text(verbatim: step).foregroundStyle(.secondary) }.font(.callout)
            case .ready, .old:
                Button("Try the site in the browser", jelly: .globe) { model.engine.send(String(localized: "The browser is there now: try the site."), to: chat) }
            case .unknown: EmptyView()
            case .missing, .failed:
                if case .failed(let why) = state { Label(why, jelly: .warning).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                Button("Add the browser", jelly: .globe) { model.browser.add(to: project) }
                    .disabled(model.browser.isAdding || model.setup.isPreparing)
                BrowserSize()
            }
        }
        .task(id: model.setup.state(project)) { await model.browser.refresh(project) }
    }
}

/// While the browser is on, also as the agent uses it.
struct SeeBrowser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let project: String

    var body: some View {
        Button("See the agent's browser", jelly: .globe) {
            // Already in its own window: that one comes to the front.
            if model.detachedBrowsers.contains(project) { openWindow(id: BrowserWindow.id, value: project) } else { model.show(.browser) }
        }
    }
}

struct BrowserSize: View {
    var body: some View {
        Text("It is Google's Chrome for tests. It downloads \(Int64(AgentBrowser.bytes).formatted(.byteCount(style: .file))) once for all projects, from Google, and takes about 400 MB in each project that has it.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

extension SessionUse {
    var text: Text {
        switch action {
        case .start: Text("Start the program “\(name)”")
        case .read: Text("Read the program “\(name)”")
        case .stop: Text("Stop the program “\(name)”")
        }
    }
}

extension CommandRecord {
    var label: (String, Jelly) {
        if skippedForCorrection == true { return (String(localized: "Skipped for your correction"), .circleX) }
        if let unanswered { return (String(localized: "Permission not given in time: \(unanswered.joined(separator: ", "))"), .clock) }
        return switch outcome {
        case .finished: exitCode == 0 ? (String(localized: "Ran"), Jelly.check) : (String(localized: "Finished with error \(exitCode ?? -1)"), .circleAlert)
        case .refused: (String(localized: "Declined"), .block)
        case .stopped: (String(localized: "Stopped"), .stop)
        case .timedOut: (String(localized: "Timed out"), .alarm)
        case .notRun: (String(localized: "Not run"), .circleX)
        }
    }

    /// Said where the limit bites: a command has two minutes, in a workshop and in a light project alike.
    var limitNote: LocalizedStringResource? {
        outcome == .timedOut && door == nil && session == nil ? "A command stops after two minutes. For longer work, ask the agent to start it as a program that stays on." : nil
    }
}

/// Fixed by the first message, like the effort.
/// The chat's project. It can change only before the first message.
struct ProjectPicker: View {
    @Environment(AppModel.self) private var model
    @State private var naming = false

    var body: some View {
        let project = model.current?.project, title = project.map(model.title) ?? String(localized: "Chat only")
        Group {
            if model.current?.messages.isEmpty == true {
                Menu {
                    Button("Chat only") { model.setProject(nil) }
                    let isolated = model.isolatedProjects, light = model.projects.filter(model.isLight)
                    if !isolated.isEmpty { Section("Work in an isolated project") { choices(isolated) } }
                    if !light.isEmpty { Section("Work in a folder of the Mac") { choices(light) } }
                    Divider()
                    Button("New project…") { naming = true }
                    if project != nil { Button(project.map(model.isLight) == true ? "Files, sites and versions…" : "Files, sites, versions and keys…") { model.show(.files) } }
                } label: {
                    Label(title, jelly: project == nil ? .thread : .package, plain: project == nil).labelStyle(.titleAndIcon)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("In a project the model can propose commands, which run only in its isolated workshop or in the folder you chose")
            } else if project != nil {
                FooterButton(title: title, jelly: .package) { model.show(.files) }
                    .help(project.map(model.isLight) == true ? "Files, sites, doors, programs and versions of “\(title)”" : "Files, sites, doors, programs, versions, repository and keys of “\(title)”")
            } else {
                Label(title, jelly: .thread, plain: true).labelStyle(.titleAndIcon).foregroundStyle(.secondary).fixedSize()
            }
        }
        .accessibilityLabel(Text(verbatim: title))
        .sheet(isPresented: $naming) { NewProjectSheet() }
    }

    private func choices(_ projects: [String]) -> some View {
        ForEach(projects, id: \.self) { p in Button { model.setProject(p) } label: { Text(verbatim: model.title(p)) } }
    }
}

/// The state of the project's environment and what works meanwhile, in its own box above the field.
struct WorkshopBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let p = model.current?.project {
            Group {
                switch model.setup.state(p) {
                case .unknown: if !model.isLight(p) { Checking().id(p) }
                case .ready:
                    if model.downloading.contains(p) {
                        StatusCard(title: String(localized: "Downloading the code…"), detail: String(localized: "You can chat already. The agent sees the code when the download ends."), color: .iconCommand)
                    } else if let why = model.repositoryProblems[p] {
                        StatusCard(title: String(localized: "The code was not downloaded"), detail: why, jelly: .warning, color: .iconWaiting) {
                            Button("Repository…") { model.show(.repository) }
                        }
                    } else if model.setup.fresh.contains(p) {
                        StatusCard(title: String(localized: "The environment is ready"), detail: String(localized: "The agent can now run commands, work on files and use the web."), jelly: .check, color: .iconUnread)
                            .task { do { try await Task.sleep(for: .seconds(6)); model.setup.seen(p) } catch {} }
                    }
                default: EnvironmentCard(project: p, chatting: model.engine.server.client != nil)
                }
            }
        }
    }

    /// The answer usually comes at once: a box that only flashes would disturb.
    private struct Checking: View {
        @State private var slow = false
        var body: some View {
            Group {
                if slow { StatusCard(title: String(localized: "Checking the isolated environment…"), color: .iconCommand) }
                else { Color.clear.frame(height: 0).padding(.bottom, -8) }
            }
            .task { try? await Task.sleep(for: .seconds(1)); slow = !Task.isCancelled }
        }
    }
}

/// An environment that is not ready: why, what still works and what to do.
struct EnvironmentCard: View {
    @Environment(AppModel.self) private var model
    let project: String
    /// The chat works meanwhile, and it is worth saying.
    var chatting = false
    @State private var creating = false

    private var later: String {
        chatting ? String(localized: "You can chat already. Commands, files and the web come when the environment is ready.")
            : String(localized: "Commands, files and the web come when the environment is ready.")
    }
    private var without: String {
        chatting ? String(localized: "You can chat, but the agent cannot run commands, work on files or use the web.")
            : String(localized: "For now the agent cannot run commands, work on files or use the web.")
    }

    private var limaProblem: String {
        if case .failed(let why) = model.lima.state { why } else { String(localized: "Lima is not installed") }
    }

    var body: some View {
        if let folder = model.settings(project).lightFolder { light(folder) } else { isolated }
    }

    /// The folder has gone, or macOS does not keep commands in as it should.
    @ViewBuilder private func light(_ folder: String) -> some View {
        switch model.setup.state(project) {
        case .off(let why):
            let isThere = FileManager.default.fileExists(atPath: folder)
            StatusCard(title: why, detail: without, jelly: .shieldAlert, color: .iconWaiting) {
                if isThere { Button("Try again") { Task { await model.setup.refresh(project) } } }
                else { Button("Choose the folder…") { model.changeFolder(of: project) }.disabled(!model.engine.isAtRest) }
            }
        case .deleting: StatusCard(title: String(localized: "Deleting the project…"), color: .iconCommand)
        default: EmptyView()
        }
    }

    @ViewBuilder private var isolated: some View {
        switch model.setup.state(project) {
        case .unknown, .ready: EmptyView()
        case .queued: StatusCard(title: String(localized: "In line: another project is being prepared"), detail: later, jelly: .clock, color: .iconCommand)
        case .preparing(let step): StatusCard(title: step + "…", detail: later, color: .iconCommand)
        case .deleting: StatusCard(title: String(localized: "Deleting the project…"), color: .iconCommand)
        case .missingVM(let why):
            StatusCard(title: why, detail: without, jelly: .shieldAlert, color: .iconWaiting) {
                Button("Create the virtual machine…") { creating = true }.disabled(model.setup.isPreparing)
            }
            .confirmationDialog("Create the virtual machine?", isPresented: $creating) {
                Button("Create") { model.setup.prepare(project) }
            } message: {
                Text("It is needed only once, for all projects. It downloads Ubuntu and Workshop, takes about 8 GB of disk and can take several minutes.")
            }
        case .off where !model.workshop.hasLima && LimaInstaller.isSupported:
            if model.lima.state == .working { StatusCard(title: String(localized: "Installing Lima…"), detail: later, color: .iconCommand) } else {
                StatusCard(title: limaProblem, detail: String(localized: "It runs the virtual machine of the projects. The app downloads the official version, about 50 MB."), jelly: .shieldAlert, color: .iconWaiting) { LimaButton() }
            }
        case .off(let why):
            StatusCard(title: why, detail: without, jelly: .shieldAlert, color: .iconWaiting) {
                Button("Prepare the environment") { model.setup.prepare(project) }
                    .help("Starts the virtual machine if needed and prepares the project's workshop")
            }
        }
    }
}
