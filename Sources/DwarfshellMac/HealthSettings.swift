import AVFoundation
import DwarfshellCore
import SwiftUI

/// Whether everything works, and what to do where it does not. Opening it
/// only looks: things start or change with a button.
struct HealthSettings: View {
    @Environment(AppModel.self) private var model
    @State private var copied = false

    var body: some View {
        Form {
            Section {
                summary
                LabeledContent {
                    Button(copied ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.healthSummary, forType: .string)
                        copied = true
                    }
                    .task(id: copied) { if copied { try? await Task.sleep(for: .seconds(2)); copied = false } }
                } label: {
                    Text("Summary of the status")
                    Text("To ask for help: it has no chats, keys, names of projects or folders.")
                }
            }
            Section("Chat") {
                EngineSteps(tellsLimits: true)
                if model.setupStatus.engine != .ready { HStack { Spacer(); TerminalButton() } }
            }
            Section("Isolated projects") { ProjectsHealth() }
            Section("Optional") { OptionalHealth() }
        }
        .settingsForm()
        // The files change while the user works in the Terminal.
        .task {
            while !Task.isCancelled {
                model.lookAtSetup()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .task { await model.checkHealth() }
        // Lima has just been installed, or a preparation has ended.
        .onChange(of: model.setupStatus.hasLima) { check() }
        .onChange(of: model.setup.isPreparing) { _, busy in if !busy { check() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in check() }
    }

    private func check() { Task { await model.checkHealth() } }

    private var summary: some View {
        let n = model.faults, checking = model.health.isChecking
        return PageSummary(title: n == 0 ? Text("Everything works") : Text("\(n) things to fix")) {
            Image(jelly: n == 0 ? .check : .warning, size: 32)
        } detail: {
            RowDetail(n == 0 ? "What is gray rests, or is not set up: it is not a problem." : "The marks below say what to do.")
        } action: {
            HStack(spacing: 6) {
                if checking { ProgressView().controlSize(.small) }
                Button("Check Again") { check() }.disabled(checking)
            }
            .fixedSize()
        }
    }
}

private struct ProjectsHealth: View {
    @Environment(AppModel.self) private var model
    @State private var creating = false

    var body: some View {
        let health = model.health
        LimaStep()
        if model.setupStatus.hasLima {
            if let vm = health.vm { machine(vm) } else { Step(.working, "The virtual machine", nil) {} }
            if health.vm == .on {
                switch health.isolates {
                case true: Step(.done, "Network isolation", "The rules are active: the projects go out only through the site control.") {}
                case false:
                    Step(.attention, "Network isolation", "The rules are not active. Until they are, no command runs.") {} action: {
                        if let p = model.isolatedProjects.first { prepare(p) }
                    }
                default: EmptyView()
                }
            }
            if health.vm == .on || health.vm == .off { ForEach(model.isolatedProjects, id: \.self) { project($0) } }
        }
    }

    @ViewBuilder private func machine(_ vm: VMState) -> some View {
        switch vm {
        case .on: Step(.done, "The virtual machine", "Running") {}
        case .off: Step(.later, "The virtual machine", "Off, for example after restarting the Mac. It starts when you prepare a project.") {}
        case .missing where model.isolatedProjects.isEmpty:
            Step(.later, "The virtual machine", "Dwarfshell creates it with your first project, after your yes. It takes about 8 GB of disk and several minutes, only once.") {}
        case .missing:
            Step(.attention, "The virtual machine", "It is not there, and your projects need it.") {} action: {
                Button("Create the virtual machine…") { creating = true }.disabled(model.setup.isPreparing)
            }
            .confirmationDialog("Create the virtual machine?", isPresented: $creating) {
                Button("Create") { if let p = model.isolatedProjects.first { model.setup.prepare(p) } }
            } message: {
                Text("It is needed only once, for all projects. It downloads Ubuntu and Workshop, takes about 8 GB of disk and can take several minutes.")
            }
        case .exposed: Step(.attention, "The virtual machine", "It can read folders of the Mac, so Dwarfshell does not use it. Remove the shared folders in Lima.") {}
        case .noAnswer, .noLima: Step(.attention, "The virtual machine", "Lima does not answer. Try again in a moment, or restart the Mac.") {}
        }
    }

    @ViewBuilder private func project(_ p: String) -> some View {
        let title: LocalizedStringResource = "Project \(model.title(p))"
        switch model.setup.state(p) {
        case .preparing(let step): Step(.working, title, nil) { RowDetail(Text(verbatim: step + "…")) }
        case .queued: Step(.working, title, "In line: another project is being prepared") {}
        case .deleting: Step(.working, title, "Deleting the project…") {}
        default:
            switch model.health.projects[p] {
            case .ready: Step(.done, title, "The environment is ready") {}
            case nil where model.health.vm == .off: Step(.later, title, "It can be checked only with the virtual machine on.") {} action: { prepare(p) }
            case nil: Step(.working, title, nil) {}
            case .networkOpen: Step(.later, title, "It waits for the network isolation.") {}
            case .notPrepared: Step(.later, title, "Its environment has not been prepared yet.") {} action: { prepare(p) }
            case .stopped: Step(.later, title, "Its environment is off.") {} action: { prepare(p) }
            case .outdated: Step(.later, title, "An update is waiting. It installs by itself when you open the project.") {} action: { prepare(p) }
            case .noGuardian: Step(.attention, title, "The site control does not answer, so no command runs.") {} action: { prepare(p) }
            case .noAnswer: Step(.attention, title, "Its environment does not answer.") {} action: { prepare(p) }
            }
        }
    }

    private func prepare(_ p: String) -> some View {
        Button("Prepare the environment") { model.setup.prepare(p) }
            .help("Starts the virtual machine if needed and prepares the project's workshop")
    }
}

/// Nothing here stops the app: a no given to macOS is a choice.
private struct OptionalHealth: View {
    @Environment(AppModel.self) private var model
    @State private var notificationsDenied = false
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)

    var body: some View {
        Group {
            if !model.notifiesQuestions, !model.notifiesEnd { Step(.later, "Notifications", "Off") {} }
            else if notificationsDenied {
                Step(.later, "Notifications", "Notifications of Dwarfshell are off in the Mac's settings.") {} action: { Button("Open Settings…") { Notifier.openSystemSettings() } }
            } else { Step(.done, "Notifications", "On") {} }
            switch microphone {
            case .authorized: Step(.done, "Microphone", "Allowed, for dictation.") {}
            case .notDetermined: Step(.later, "Microphone", "macOS asks you the first time you dictate.") {}
            default:
                Step(.later, "Microphone", "Not allowed: you cannot dictate.") {} action: {
                    Button("Open Settings…") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!) }
                }
            }
            phone
        }
        .task { await read() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await read() } }
    }

    private func read() async {
        notificationsDenied = await Notifier.isDenied()
        microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    }

    @ViewBuilder private var phone: some View {
        let open = Button("iPhone Settings") { model.openSettings(.phone) }
        switch model.remote.status {
        case .off: Step(.later, "iPhone", "Off") {} action: { open }
        case .starting: Step(.working, "iPhone", nil) {}
        case .on where model.remote.phones.isEmpty: Step(.later, "iPhone", "On, but no iPhone is paired yet.") {} action: { open }
        case .on: Step(.done, "iPhone", "On") {}
        case .failed(let why):
            Step(.attention, "iPhone", nil) {
                RowDetail(Text(verbatim: why))
            } action: { open }
        }
    }
}
