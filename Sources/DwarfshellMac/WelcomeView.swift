import DwarfshellCore
import SwiftUI

enum WelcomePage: Int, CaseIterable {
    case why, parts, engine, projects, ready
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
/// install. It installs nothing itself: it shows the commands and notices when they are done.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    let page: WelcomePage

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: WindowLayout.bar - WindowLayout.gap).titleArea()
            VStack(spacing: 0) {
                SteadyScroll {
                    VStack(alignment: .leading, spacing: 24) {
                        switch page {
                        case .why: WhyPage()
                        case .parts: PartsPage()
                        case .engine: EnginePage()
                        case .projects: ProjectsPage()
                        case .ready: ReadyPage()
                        }
                    }
                    .frame(maxWidth: 640, alignment: .leading)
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
        // Something may be installed in the Terminal at any moment.
        .task {
            while !Task.isCancelled {
                model.checkSetup()
                try? await Task.sleep(for: .seconds(2))
            }
        }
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
    }
}

private extension View {
    func prominent() -> some View { buttonStyle(.borderedProminent).tint(.iconModelButton).keyboardShortcut(.defaultAction) }
}

// MARK: Pages

private struct WhyPage: View {
    var body: some View {
        HStack(spacing: 20) {
            LiveIcon(state: .init(fire: .inference)).frame(width: 104, height: 104)
            Heading("Welcome to Dwarfshell", "Chat with an AI that runs on your Mac, and let it work inside a closed box.")
        }
        VStack(alignment: .leading, spacing: 18) {
            Fact(.brain, "The AI is on your Mac", "No account and no subscription: the model runs here, and chats work without the Internet too.")
            Fact(.package, "The agent works in a closed box", "Each project has its own environment, inside a virtual machine. The agent never touches the Mac's files, and sees only the copies you give it.")
            Fact(.globe, "You decide what goes out", "One guarded way leads to the Internet. The agent reads the sites you allow, and asks for the others.")
            Fact(.history, "You can go back", "Before each request that uses commands, the app copies the project's files.")
        }
        VStack(alignment: .leading, spacing: 6) {
            Note("Dwarfshell is a first attempt: it is made with care, but no security expert has reviewed it. Its code is open, so anybody can look inside.")
            Link("Dwarfshell on GitHub", destination: URL(string: "https://github.com/NikZar/dwarfshell")!).font(.callout)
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
            Project("Threat Intelligence Feeds", "https://github.com/hagezi/dns-blocklists", "HaGeZi", "The list of dangerous sites, always blocked.")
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
        if model.usesIncluded { Heading("The engine", "It is already in the app: only the model is missing, and it is all you need to chat. You can continue while it downloads.") }
        else { Heading("The engine", "This is all you need to chat. Copy each command into the Terminal: this page notices by itself when it is done.") }
        EngineSteps()
        if model.setupStatus.engine != .ready { TerminalButton() }
    }
}

private struct ProjectsPage: View {
    @Environment(AppModel.self) private var model
    @State private var hasVM = false

    var body: some View {
        let lima = model.setupStatus.hasLima
        Heading("Isolated projects", "Optional, and you can do it later. In a project the AI becomes an agent: it runs commands, works on files and reads the web, inside the closed box.")
        VStack(alignment: .leading, spacing: 22) {
            LimaStep()
            if hasVM { Step(.done, "The virtual machine", "Already there, for all projects.") {} } else {
                Step(.later, "The virtual machine", "Dwarfshell creates it with your first project, after your yes. It takes about 8 GB of disk and several minutes, only once.") {}
            }
        }
        .task(id: lima) { let s = await model.workshop.vmState(); hasVM = s == .on || s == .off }
        if !lima, !LimaInstaller.isSupported { TerminalButton() }
        Divider()
        VStack(alignment: .leading, spacing: 18) {
            Fact(.folder, "Or without a virtual machine", "A light project works on the Mac, in a folder you choose, and needs nothing of the above. macOS keeps the agent inside the folder: it is quicker to start, and a thinner wall.")
            Fact(.approval, "As free as you want", "In each project you choose whether the agent works on its own or asks before every command, and which sites it can read.")
            Fact(.key, "Your keys stay outside", "The agent can use a key without seeing it, and only with its own site.")
        }
    }
}

private struct ReadyPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let ready = model.setupStatus.canChat
        HStack(spacing: 20) {
            LiveIcon(state: model.iconState).frame(width: 104, height: 104)
            if ready { Heading("You are ready", "Write your first message. If the model is still loading, the message leaves by itself as soon as it can.") }
            else { Heading("Almost there", "The engine is still missing: you can look around, but nobody answers yet.") }
        }
        if !ready { Button("Back to the engine") { model.openWelcome(.engine) } }
        VStack(alignment: .leading, spacing: 18) {
            Fact(.thread, "Chat only, or in a project", "Choose it under the message, before you write the first one.")
            Fact(.flame, "The icon speaks", "The fire tells you about the engine. The monolith speaks to you.")
            Fact(.smartphone, "Also from an iPhone", "You can follow the chats and answer the agent from your iPhone. Turn it on in the settings.")
            Fact(.settings, "Everything can change", "The settings (⌘,) hold the model, how new projects start and the language.")
        }
        Note("You find the first steps again in the Help menu.")
    }
}

// MARK: Pieces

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
            Image(jelly: jelly, size: 24).frame(width: 28)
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
