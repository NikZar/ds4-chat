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
            if lines > 12 { Text("\(lines) lines: scroll to read all of it").font(.caption).foregroundStyle(.secondary) }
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
        let running = model.engine.activity != .confirming
        VStack(alignment: .leading, spacing: 10) {
            Label(running ? "Running in the workshop “\(proposal.project)”" : "Run this command?", jelly: .terminal)
                .font(.headline)
            CommandText(command: proposal.command)
            if let w = proposal.warning, !running { Label(w, jelly: .warning).font(.callout).foregroundStyle(.orange) }
            HStack {
                if running {
                    ProgressView().controlSize(.small)
                    Button("Stop") { model.engine.stop() }
                } else {
                    Text("Only in the workshop “\(proposal.project)”, never on the Mac").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Decline") { model.engine.refuse(proposal.id) }
                    Button("Run") { model.engine.approve(proposal.id) }.buttonStyle(.borderedProminent).tint(.iconWaitingButton)
                }
            }
        }
        .noticeCard(running ? .iconCommand : .iconWaiting)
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
                    Text("Result read by the model").font(.caption).foregroundStyle(.secondary)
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
        if let unanswered { return (String(localized: "Permission not given in time: \(unanswered.joined(separator: ", "))"), .clock) }
        return switch outcome {
        case .finished: exitCode == 0 ? (String(localized: "Ran"), Jelly.check) : (String(localized: "Finished with error \(exitCode ?? -1)"), .circleAlert)
        case .refused: (String(localized: "Declined"), .block)
        case .stopped: (String(localized: "Stopped"), .stop)
        case .timedOut: (String(localized: "Timed out"), .alarm)
        case .notRun: (String(localized: "Not run"), .circleX)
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
        let project = model.current?.project, title = project.map(model.title) ?? String(localized: "Chat only")
        Group {
            if model.current?.messages.isEmpty == true {
                Menu {
                    Button("Chat only") { model.setProject(nil) }
                    if !model.projects.isEmpty {
                        Section("Work in an isolated project") {
                            ForEach(model.projects, id: \.self) { p in Button { model.setProject(p) } label: { Text(verbatim: model.title(p)) } }
                        }
                    }
                    Divider()
                    Button("New project…") { naming = true }
                    if project != nil { Button("Files, sites, versions and keys…") { showing = true } }
                } label: {
                    Label(title, jelly: project == nil ? .thread : .package, plain: project == nil).labelStyle(.titleAndIcon)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("In a project the model can propose commands, which run only in its isolated workshop")
            } else if project != nil {
                FooterButton(title: title, jelly: .package) { showing = true }
                    .help("Files, sites, versions, repository and keys of “\(title)”")
            } else {
                Label(title, jelly: .thread, plain: true).labelStyle(.titleAndIcon).foregroundStyle(.secondary).fixedSize()
            }
        }
        .accessibilityLabel(Text(verbatim: title))
        .sheet(isPresented: $naming) { NewProjectSheet() }
        .sheet(isPresented: $showing) { if let project { ProjectSheet(project: project) } }
    }
}

/// What the project's environment needs, in its own box above the field.
struct WorkshopBanner: View {
    @Environment(AppModel.self) private var model
    @State private var creating = false

    var body: some View {
        if let p = model.current?.project {
            switch model.setup.state(p) {
            case .unknown: Checking().id(p)
            case .ready:
                if model.downloading.contains(p) { progress(Text("Downloading the code…")) }
                else if let why = model.repositoryProblems[p] { Label("Code not downloaded", jelly: .warning).help(why).barCard(.iconWaiting) }
            case .preparing(let step): progress(Text(step + "…"))
            case .missingVM(let why):
                HStack {
                    Label(why, jelly: .shieldAlert).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Create the virtual machine…") { creating = true }.disabled(model.setup.isPreparing)
                }
                .barCard(.iconWaiting)
                .confirmationDialog("Create the virtual machine?", isPresented: $creating) {
                    Button("Create") { model.setup.prepare(p) }
                } message: {
                    Text("It is needed only once, for all projects. It downloads Ubuntu and Workshop, takes about 4 GB of disk and can take several minutes.")
                }
            case .off(let why):
                HStack {
                    Label(why, jelly: .shieldAlert).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Prepare the environment") { model.setup.prepare(p) }
                        .help("Starts the virtual machine if needed and prepares the project's workshop")
                }
                .barCard(.iconWaiting)
            }
        }
    }

    private func progress(_ t: Text) -> some View {
        HStack(spacing: 8) { ProgressView().controlSize(.small); t }.barCard(.iconCommand)
    }

    /// The answer usually comes at once: a box that only flashes would disturb.
    private struct Checking: View {
        @State private var slow = false
        var body: some View {
            Group {
                if slow { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Checking the isolated environment…") }.barCard(.iconCommand) }
                else { Color.clear.frame(height: 0).padding(.bottom, -8) }
            }
            .task { try? await Task.sleep(for: .seconds(1)); slow = !Task.isCancelled }
        }
    }
}
