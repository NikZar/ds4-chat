import DS4Link
import DwarfshellCore
import SwiftUI

enum WelcomePage: Int, CaseIterable {
    case why, engine, projects, ready
    var next: Self? { Self(rawValue: rawValue + 1) }
    var previous: Self? { Self(rawValue: rawValue - 1) }
}

/// In the Help menu, for who wants to see the first steps again.
struct WelcomeButton: View {
    @Environment(\.openWindow) private var openWindow
    let model: AppModel
    var body: some View { Button("First Steps") { openWindow(id: "main"); model.openWelcome() } }
}

/// The first steps: why the app exists, what it stands on, and what is still to
/// install. It downloads the model, Lima and the virtual machine only after a click; for the
/// rest it shows the commands and notices when they are done.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    let page: WelcomePage

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: WindowLayout.bar - WindowLayout.gap).titleArea()
            VStack(spacing: 0) {
                SteadyScroll {
                    VStack(alignment: .leading, spacing: 24) { Staggered { Self.content(of: page) } }
                    .frame(maxWidth: Self.width, alignment: .leading)
                    .padding(.horizontal, 32).padding(.vertical, 36)
                    .frame(maxWidth: .infinity)
                }
                .id(page)
                Divider()
                controls
            }
            .card()
            .padding([.horizontal, .bottom], WindowLayout.gap)
        }
        .frame(minWidth: 620, minHeight: 480)
        .background { if follows { measure } }
        .background { WindowReader { window = $0; fit(animated: false) } }
        .onAppear { follows = model.welcomeIsFirst }
        .onChange(of: tallest) { fit(animated: fitted) }
        .onChange(of: controlsHeight) { fit(animated: fitted) }
        .onDisappear { if follows, model.welcomePage == nil, let window { WindowFill.fill(window) } }
        // Something may be installed in the Terminal at any moment.
        .task {
            while !Task.isCancelled {
                model.checkSetup()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private static let width = 640.0
    /// On a new Mac the window is as large as the richest step, then takes the screen.
    @State private var follows = false
    @State private var window: NSWindow?
    @State private var tallest = 0.0
    @State private var controlsHeight = 0.0
    @State private var fitted = false

    @ViewBuilder private static func content(of page: WelcomePage) -> some View {
        switch page {
        case .why: WhyPage()
        case .engine: EnginePage()
        case .projects: ProjectsPage()
        case .ready: ReadyPage()
        }
    }

    /// All the steps, out of sight, to know the height of the tallest.
    private var measure: some View {
        ZStack(alignment: .top) {
            ForEach(WelcomePage.allCases, id: \.self) { p in
                VStack(alignment: .leading, spacing: 24) { Self.content(of: p) }.frame(width: Self.width, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onGeometryChange(for: Double.self) { $0.size.height } action: { tallest = $0 }
        .hidden().allowsHitTesting(false).accessibilityHidden(true)
    }

    private func fit(animated: Bool) {
        guard follows, let window, tallest > 0, controlsHeight > 0 else { return }
        // The card, its margins, the row of the window's buttons and the line above the controls.
        let height = WindowLayout.bar + tallest + 72 + 1 + controlsHeight
        WindowFill.hug(window, NSSize(width: Self.width + 64 + WindowLayout.scrollBar + 2 * WindowLayout.gap, height: height.rounded(.up)), animated: animated)
        fitted = true
    }

    private var controls: some View {
        ZStack {
            HStack(spacing: 7) {
                ForEach(WelcomePage.allCases, id: \.self) { p in
                    Circle().fill(p == page ? AnyShapeStyle(Color.iconModel) : AnyShapeStyle(.quaternary)).frame(width: 7, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(page.rawValue + 1) of \(WelcomePage.allCases.count)")
            HStack {
                if let previous = page.previous { Button("Back") { model.openWelcome(previous) } }
                else { Button("Skip") { model.endWelcome() }.help("You find the first steps again in the Help menu") }
                // The chat is out of sight: what it needs is not.
                if model.engine.waitsForUser {
                    Button("Waiting for your answer", jelly: .circleAlert) { model.endWelcome() }
                }
                Spacer()
                if let next = page.next {
                    Button("Continue") { model.openWelcome(next) }.prominent()
                } else {
                    Button("New project…") { model.endWelcome(namingProject: true) }
                    Button("Start Chatting") { model.endWelcome() }.prominent()
                }
            }
        }
        .controlSize(.large).padding(.horizontal, 20).padding(.vertical, 14)
        .onGeometryChange(for: Double.self) { $0.size.height } action: { controlsHeight = $0 }
    }
}

private extension View {
    func prominent() -> some View { buttonStyle(.borderedProminent).tint(.iconModelButton).keyboardShortcut(.defaultAction) }
}

// MARK: Pages

private struct WhyPage: View {
    @State private var showsParts = false

    var body: some View {
        HStack(spacing: 20) {
            LiveIcon(state: .init(fire: .inference)).frame(width: 104, height: 104)
            Heading("Welcome to Dwarfshell", "Chat with an AI that runs on your Mac, and let it work inside a closed box.")
        }
        VStack(alignment: .leading, spacing: 18) {
            Staggered(from: 2) {
            Fact(.brain, "The AI is on your Mac", "No account and no subscription: the model runs here, and chats work without the Internet too.")
            Fact(.package, "The agent works in a closed box", "Each project has its own environment, inside a virtual machine. The agent never touches the Mac's files, and sees only the copies you give it.")
            Fact(.globe, "You decide what goes out", "One guarded way leads to the Internet. The agent reads the sites you allow, and asks for the others.")
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            Note("Dwarfshell is a first attempt: it is made with care, but no security expert has reviewed it. Its code is open, so anybody can look inside.")
            HStack(spacing: 16) {
                Link("Dwarfshell on GitHub", destination: URL(string: "https://github.com/NikZar/dwarfshell")!)
                Button("What it stands on") { showsParts = true }.buttonStyle(.link)
            }
            .font(.callout)
        }
        .sheet(isPresented: $showsParts) {
            VStack(spacing: 0) {
                ScrollView { VStack(alignment: .leading, spacing: 24) { PartsPage() }.padding(28) }
                Divider()
                HStack { Spacer(); Button("Done") { showsParts = false }.keyboardShortcut(.defaultAction) }.padding(14)
            }
            .frame(width: 640, height: 600)
        }
    }
}

private struct PartsPage: View {
    var body: some View {
        Heading("What it stands on", "Dwarfshell brings together open projects made by others. It is independent, and none of them endorses it.")
        part("The engine", AppModel.included == nil ? "You install it, in the next step." : "ds4 is in the app. You download the model in the next step.") {
            Project("ds4", "https://github.com/antirez/ds4", "Salvatore Sanfilippo", "Runs the model on your Mac.")
            Project("Mistral 5 Nano", "https://huggingface.co/mistralai/NemoChonk-Nano-95B-A7B-Preview", "Mistral", "The model: it reads, reasons and writes.")
        }
        part("The closed box", "Only for projects. Lima goes on the Mac, everything else inside the virtual machine.") {
            Project("Lima", "https://github.com/lima-vm/lima", nil, "Runs the virtual machine.")
            Project("Ubuntu", "https://ubuntu.com", "Canonical", "The system inside it.")
            Project("Workshop", "https://github.com/canonical/workshop", "Canonical", "Gives each project its own environment.")
            Project("LXD", "https://github.com/canonical/lxd", "Canonical", "Keeps the environments apart.")
        }
        part("The guarded way out", "It comes with the virtual machine.") {
            Project("mitmproxy", "https://github.com/mitmproxy/mitmproxy", nil, "Lets through only the sites you choose.")
            Project("Threat Intelligence Feeds", "https://gitlab.com/hagezi/mirror", "HaGeZi", "The list of dangerous sites, always blocked.")
        }
        Note("Licenses and thanks are in “About Dwarfshell”.")
    }

    private func part(_ title: LocalizedStringResource, _ text: LocalizedStringResource, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Note(text)
            }
            VStack(alignment: .leading, spacing: 9) { rows() }
                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
        }
    }
}

private struct EnginePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.usesIncluded { Heading("The model", "The engine is already in the app: only the model is missing, and it is all you need to chat. It is the longest wait, so start it now: you can continue while it downloads.") }
        else if model.setupStatus.engine == .ready { Heading("The model", "The engine is already on this Mac: only the model is missing, and it is all you need to chat. It is the longest wait, so start it now: you can continue while it downloads.") }
        else { Heading("The engine", "This is all you need to chat. Copy each command into the Terminal: this page notices by itself when it is done.") }
        EngineSteps()
        if model.setupStatus.engine != .ready { TerminalButton() }
    }
}

private struct ProjectsPage: View {
    var body: some View {
        Heading("Where the agent works", "Optional, and you can do it later. In a project the AI becomes an agent: it runs commands, works on files and reads the web. You choose the place for each project.")
        Place(.package, "Isolated, in a virtual machine", "The thickest wall, and the starting choice. The agent never touches the Mac's files, and sees only the copies you give it.") { VMStep() }
        Place(.folder, "Light, in a folder of the Mac", "Nothing to install. macOS keeps the agent inside the folder you choose: it is quicker to start, and a thinner wall.") {}
        VStack(alignment: .leading, spacing: 18) {
            Staggered(from: 2) {
            Fact(.approval, "As free as you want", "In each project you choose whether the agent works on its own or asks before every command, and which sites it can read.")
            Fact(.history, "You can go back", "Before each request that uses commands, the app copies the project's files.")
            Fact(.key, "Your keys stay outside", "The agent can use a key without seeing it, and only with its own site.")
            }
        }
    }
}

/// One of the two places of a project, with what it needs.
private struct Place<Content: View>: View {
    let jelly: Jelly, title: LocalizedStringResource, text: LocalizedStringResource
    @ViewBuilder let content: Content
    init(_ jelly: Jelly, _ title: LocalizedStringResource, _ text: LocalizedStringResource, @ViewBuilder content: () -> Content) {
        self.jelly = jelly; self.title = title; self.text = text; self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Fact(jelly, title, text)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
    }
}

/// Lima and the virtual machine as one thing to do, with one button.
private struct VMStep: View {
    @Environment(AppModel.self) private var model
    @State private var hasVM = false
    private let title: LocalizedStringResource = "The virtual machine"

    var body: some View {
        let lima = model.setupStatus.hasLima, step = model.setup.vm
        Group {
            if hasVM { Step(.done, title, "Ready, for all projects.") {} }
            else if model.lima.state == .working { Step(.working, title, "Downloading and installing Lima…") { Note("You can continue meanwhile.") } }
            else if case .working(let s) = step { Step(.working, title, nil) { Text(verbatim: s + "…").foregroundStyle(.secondary); Note("It takes several minutes. You can continue meanwhile.") } }
            else if !lima, !LimaInstaller.isSupported {
                LimaStep()
                Step(.later, title, "After Lima.") {}
                TerminalButton()
            } else {
                let text: LocalizedStringResource = lima ? "It is needed only once, for all projects. It downloads Ubuntu and Workshop, takes about 8 GB of disk and can take several minutes."
                    : "The app downloads Lima, which runs it, then Ubuntu and Workshop. It takes about 8 GB of disk and several minutes, only once."
                Step(.todo, title, text) {
                    if case .failed(let why) = model.lima.state { Label(why, jelly: .warning).font(.callout) }
                    if case .failed(let why) = step { Label(why, jelly: .warning).font(.callout) }
                    Button("Prepare the Virtual Machine") { Task { await model.prepareVM() } }.disabled(model.setup.isPreparing)
                    Note("Or later: the app offers it again with your first isolated project.")
                }
            }
        }
        .task(id: "\(lima) \(step.isWorking)") { hasVM = await model.hasVM() }
    }
}

private struct ReadyPage: View {
    @Environment(AppModel.self) private var model
    @State private var hasVM = false

    var body: some View {
        let ready = model.setupStatus.canChat, d = model.downloader
        HStack(spacing: 20) {
            LiveIcon(state: model.iconState).frame(width: 104, height: 104)
            if ready { Heading("You are ready", "Write your first message. If the model is still loading, the message leaves by itself as soon as it can.") }
            else if d.isBusy { Heading("Almost there", "The model is still downloading: you can look around, and the first answer comes when it is here.") }
            else { Heading("Almost there", "The engine is still missing: you can look around, but nobody answers yet.") }
        }
        VStack(alignment: .leading, spacing: 14) {
            if ready { Step(.done, "The model", "Installed") {} }
            else if d.isBusy { Step(.working, "The model", "Downloading. You can use other apps, but keep Dwarfshell open.") { if d.state != .checking { DownloadProgress() } } }
            else { Step(.todo, "The model", "Still missing.") { Button("Back to the engine") { model.openWelcome(.engine) } } }
            if hasVM { Step(.done, "The virtual machine", "Ready, for all projects.") {} }
            else if model.setup.vm.isWorking || model.lima.state == .working { Step(.working, "The virtual machine", "Still being prepared. You can start meanwhile.") {} }
            else { Step(.later, "The virtual machine", "Not prepared. The app offers it again with your first isolated project.") {} }
        }
        .task(id: model.setup.vm.isWorking) { hasVM = await model.hasVM() }
        Divider()
        VStack(alignment: .leading, spacing: 18) {
            Staggered(from: 2) {
            Fact(.thread, "Chat only, or in a project", "Choose it under the message, before you write the first one.")
            Fact(.flame, "The icon speaks", "The fire tells you about the engine. The monolith speaks to you.")
            Fact(.smartphone, "Also from an iPhone", "You can follow the chats and answer the agent from your iPhone. Turn it on in the settings.")
            Fact(.settings, "Everything can change", "The settings (⌘,) hold the model, how new projects start and the language.")
            }
        }
        Note("You find the first steps again in the Help menu.")
    }
}

// MARK: Pieces

extension EnvironmentValues {
    /// Seconds before a piece of the first steps comes in. Nil where nothing comes in.
    @Entry var entrance: Double?
}

/// Moves once, as its piece comes in.
struct EnteringIcon: View {
    @Environment(\.entrance) private var entrance
    let jelly: Jelly, size: Double
    @State private var plays = 0

    var body: some View {
        MovingIcon(jelly: jelly, size: size, plays: plays)
            .task {
                guard let entrance else { return }
                try? await Task.sleep(for: .seconds(entrance + 0.2))
                if !Task.isCancelled { plays += 1 }
            }
    }
}

/// Lets its pieces come in one after the other, when the page appears.
private struct Staggered<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    let first: Int
    @ViewBuilder let content: Content
    init(from first: Int = 0, @ViewBuilder content: () -> Content) { self.first = first; self.content = content() }

    var body: some View {
        Group(subviews: content) { pieces in
            ForEach(Array(pieces.enumerated()), id: \.element.id) { i, piece in
                piece
                    .environment(\.entrance, reduceMotion ? nil : Double(first + i) * 0.09)
                    .opacity(shown ? 1 : 0)
                    .animation(reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 0.45).delay(Double(first + i) * 0.09), value: shown)
            }
        }
        .onAppear { shown = true }
    }
}

private struct Heading: View {
    let title: LocalizedStringResource, text: LocalizedStringResource
    init(_ title: LocalizedStringResource, _ text: LocalizedStringResource) { self.title = title; self.text = text }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text(text).font(.title3).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct Fact: View {
    let jelly: Jelly, title: LocalizedStringResource, text: LocalizedStringResource
    init(_ jelly: Jelly, _ title: LocalizedStringResource, _ text: LocalizedStringResource) { self.jelly = jelly; self.title = title; self.text = text }
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            EnteringIcon(jelly: jelly, size: 24).frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One of the projects of others, with a link to it.
private struct Project: View {
    let name: String, address: String, author: String?, text: LocalizedStringResource
    init(_ name: String, _ address: String, _ author: String?, _ text: LocalizedStringResource) {
        self.name = name; self.address = address; self.author = author; self.text = text
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Link(destination: URL(string: address)!) { Text(verbatim: name).fontWeight(.medium) }.help(Text(verbatim: address))
                if let author { Text(verbatim: author).font(.caption).foregroundStyle(.secondary) }
            }
            .frame(width: 190, alignment: .leading)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}
