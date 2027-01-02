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
            Section { summary }
            Section("Chat") {
                VStack(alignment: .leading, spacing: 18) {
                    EngineSteps(tellsLimits: true)
                    if model.setupStatus.engine != .ready { TerminalButton() }
                }
                .padding(.vertical, 6)
            }
            Section("Isolated projects") { VStack(alignment: .leading, spacing: 18) { ProjectsHealth() }.padding(.vertical, 6) }
            Section("Optional") { VStack(alignment: .leading, spacing: 18) { OptionalHealth() }.padding(.vertical, 6) }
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
        return HStack(spacing: 14) {
            Image(jelly: n == 0 ? .check : .warning, size: 32).frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if n == 0 { Text("Everything works").font(.title3.bold()) } else { Text("\(n) things to fix").font(.title3.bold()) }
                Note(n == 0 ? "What is gray rests, or is not set up: it is not a problem." : "The marks below say what to do.")
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 6) {
                    if checking { ProgressView().controlSize(.small) }
                    Button("Check Again") { check() }.disabled(checking)
                }
                Button(copied ? "Copied" : "Copy the Summary") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.healthSummary, forType: .string)
                    copied = true
                }
                .help("To ask for help: it has no chats, keys, names of projects or folders")
                .task(id: copied) { if copied { try? await Task.sleep(for: .seconds(2)); copied = false } }
            }
            .fixedSize()
        }
        .padding(.vertical, 6)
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
                    Step(.attention, "Network isolation", "The rules are not active. Until they are, no command runs.") {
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
            Step(.attention, "The virtual machine", "It is not there, and your projects need it.") {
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
        case .preparing(let step): Step(.working, title, nil) { Text(verbatim: step + "…").font(.callout).foregroundStyle(.secondary) }
        case .queued: Step(.working, title, "In line: another project is being prepared") {}
        case .deleting: Step(.working, title, "Deleting the project…") {}
        default:
            switch model.health.projects[p] {
            case .ready: Step(.done, title, "The environment is ready") {}
            case nil where model.health.vm == .off: Step(.later, title, "It can be checked only with the virtual machine on.") { prepare(p) }
            case nil: Step(.working, title, nil) {}
            case .networkOpen: Step(.later, title, "It waits for the network isolation.") {}
            case .notPrepared: Step(.later, title, "Its environment has not been prepared yet.") { prepare(p) }
            case .stopped: Step(.later, title, "Its environment is off.") { prepare(p) }
            case .outdated: Step(.later, title, "An update is waiting. It installs by itself when you open the project.") { prepare(p) }
            case .noGuardian: Step(.attention, title, "The site control does not answer, so no command runs.") { prepare(p) }
            case .noAnswer: Step(.attention, title, "Its environment does not answer.") { prepare(p) }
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
                Step(.later, "Notifications", "Notifications of Dwarfshell are off in the Mac's settings.") { Button("Open Settings…") { Notifier.openSystemSettings() } }
            } else { Step(.done, "Notifications", "On") {} }
            switch microphone {
            case .authorized: Step(.done, "Microphone", "Allowed, for dictation.") {}
            case .notDetermined: Step(.later, "Microphone", "macOS asks you the first time you dictate.") {}
            default:
                Step(.later, "Microphone", "Not allowed: you cannot dictate.") {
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
        case .off: Step(.later, "iPhone", "Off") { open }
        case .starting: Step(.working, "iPhone", nil) {}
        case .on where model.remote.phones.isEmpty: Step(.later, "iPhone", "On, but no iPhone is paired yet.") { open }
        case .on: Step(.done, "iPhone", "On") {}
        case .failed(let why):
            Step(.attention, "iPhone", nil) {
                Text(verbatim: why).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                open
            }
        }
    }
}
