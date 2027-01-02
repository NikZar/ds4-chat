import DwarfshellCore
import SwiftUI

// The rows that the first steps and the status page share, so that the two always agree.

/// What a chat needs, from the Mac to the model in memory.
struct EngineSteps: View {
    @Environment(AppModel.self) private var model
    /// Nil until the user prefers another.
    @State private var chosen: ModelVersion?
    /// The status page also says what is not wrong but is good to know, such as who else can use the model.
    /// The first steps do not: there is nothing to do about it there.
    var tellsLimits = false
    @Environment(\.isSettingsRow) private var isRow

    var body: some View {
        // In the settings each is a row of its group.
        if isRow { steps } else { VStack(alignment: .leading, spacing: 22) { steps } }
    }

    @ViewBuilder private var steps: some View {
        let s = model.setupStatus, version = chosen ?? unfinished ?? .suggested(memory: s.memory)
        mac(s, version)
        ds4(s)
        weights(s, version)
        if s.canChat { state }
    }

    private func mac(_ s: SetupStatus, _ v: ModelVersion) -> some View {
        let memory = s.memory / SetupStatus.gib, disk = s.freeDisk / SetupStatus.gib
        // The model, and the virtual machine for the projects.
        // What has already arrived does not count.
        let needed = v.size + 8 - ModelDownloader.partial(v.file, in: model.modelFolder) / SetupStatus.gib, fits = s.model > 0 || disk >= needed
        // A Mac with little memory where the model runs has no problem to show.
        let failed = if case .failed = model.engine.server.state { true } else { false }
        let short = DiskReading.isNeeded(bytes: v.inMemory, memory: s.memory), tight = short && (!s.canChat || failed)
        return Step(tight || !fits ? .attention : .done, "This Mac", "\(memory) GB of memory, \(disk) GB of free disk") {
            if tight { Note("The chosen model does not fit in the memory: part of it is read from the disk, which is slower and not tested yet.") }
            else if memory < 64, !s.canChat { Note("Enough for the chosen model. Close the programs that use a lot of memory while you use it.") }
            if !fits { Note("The model and the projects need about \(needed) GB of free disk.") }
        }
    }

    @ViewBuilder private func ds4(_ s: SetupStatus) -> some View {
        let folder = model.folder.isEmpty ? AppModel.stack.appending(path: "ds4").path : model.folder
        switch s.engine {
        case .ready where model.usesIncluded:
            Step(.done, "ds4", "The engine that runs the model. It is included in the app.") {
                if !model.folder.isEmpty { Label("ds4 is not in the folder \(model.folder)", jelly: .warning).font(.callout) }
            }
        case .ready: Step(.done, "ds4", "Installed") { PathText(model.folder) }
        case .source:
            Step(.todo, "ds4", "Downloaded: it still has to be built.") {
                CopyCommand("cd \(SetupStatus.quoted(folder))\nmake")
                choose
            }
        case .missing:
            let stack = SetupStatus.quoted(AppModel.stack.path)
            Step(.todo, "ds4", "The engine that runs the model. It is downloaded and built in a moment.") {
                if !model.folder.isEmpty { Label("ds4 is not in the folder \(model.folder)", jelly: .warning).font(.callout) }
                CopyCommand("mkdir -p \(stack)\ncd \(stack)\ngit clone https://github.com/antirez/ds4.git\ncd ds4 && make")
                choose
            }
        }
    }

    private var choose: some View {
        HStack { Note("Already have it?"); Button("Choose the folder…") { model.chooseFolder() }.buttonStyle(.link) }
    }

    @ViewBuilder private func weights(_ s: SetupStatus, _ v: ModelVersion) -> some View {
        let d = model.downloader
        if s.model > 0 {
            Step(.done, "The model", "Installed, \((s.model + SetupStatus.gib - 1) / SetupStatus.gib) GB") {}
        } else if s.engine != .ready {
            Step(.later, "The model", "After ds4.") {}
        } else if d.isBusy, d.state == .checking {
            Step(.working, "The model", "Checking that the file is intact…") {}
        } else if d.isBusy {
            Step(.working, "The model", "Downloading. You can use other apps, but keep Dwarfshell open.") {
                DownloadProgress()
            } action: { Button("Pause") { Task { await d.stop() } } }
        } else {
            let part = ModelDownloader.partial(v.file, in: model.modelFolder)
            Step(.todo, "The model", "A large file: the download can take hours. You can pause it, and it continues from where it stopped.") {
                if case .failed(let why) = d.state { Label(why, jelly: .warning).font(.callout) }
                ModelOffer(version: v)
                HStack(spacing: 14) {
                    if part > 0 { Button("Continue the Download") { d.start(v.file, in: model.modelFolder) } }
                    else { Button("Download the Model") { d.start(v.file, in: model.modelFolder) } }
                    if part >= SetupStatus.gib { Note("\(part / SetupStatus.gib) of \(v.size) GB are already here.") }
                }
                DisclosureGroup("Other models", isExpanded: Binding { model.showsOtherModels } set: { model.showsOtherModels = $0 }) {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(ModelVersion.allCases.filter { $0 != v }, id: \.self) { other in
                            Divider()
                            HStack(alignment: .top, spacing: 10) {
                                ModelOffer(version: other)
                                Spacer(minLength: 8)
                                Button("Choose") { chosen = other; model.showsOtherModels = false }
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                if model.usesIncluded { choose }
            }
        }
    }

    private var unfinished: ModelVersion? { ModelVersion.allCases.first { ModelDownloader.partial($0.file, in: model.modelFolder) > 0 } }

    @ViewBuilder private var state: some View {
        switch model.engine.server.state {
        case .ready:
            Step(.done, "Ready", "The model is in memory, waiting for a message.") {
                if tellsLimits, !model.engine.server.isKeyed { Note("Other programs on this Mac can use the model too: this ds4 cannot ask them for a key.") }
            }
        case .starting: Step(.working, "Loading the model…", "You can continue meanwhile.") {}
        case .stopping: Step(.working, "Closing the model…", nil) {}
        case .stopped: Step(.later, model.isResting ? "The model is resting" : "The model is off", nil) {} action: { Button("Start") { model.start() } }
        case .failed(let why):
            Step(.attention, "The model did not start", nil) {
                Text(verbatim: why).font(isRow ? .subheadline : .callout).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            } action: { Button("Try again") { model.start() } }
        }
    }
}

/// How much has arrived and how long is left.
struct DownloadProgress: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let d = model.downloader, gib = Double(SetupStatus.gib), one = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: d.fraction)
            HStack {
                Text("\((Double(d.received) / gib).formatted(one)) of \((Double(d.file?.bytes ?? 0) / gib).formatted(one)) GB")
                Spacer()
                if let s = d.secondsLeft { Text("About \(Duration.seconds(max(60, s)).formatted(.units(allowed: [.hours, .minutes], width: .wide, maximumUnitCount: 2))) left") }
            }
            .font(.callout).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

struct LimaStep: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.setupStatus.hasLima { Step(.done, "Lima", "Installed") {} }
        else if model.lima.state == .working { Step(.working, "Lima", "Downloading and installing…") {} }
        else if LimaInstaller.isSupported {
            Step(.todo, "Lima", "Runs the virtual machine. The app downloads the official version, about 50 MB, and keeps it with its own data.") {
                if case .failed(let why) = model.lima.state { Label(why, jelly: .warning).font(.callout) }
            } action: { LimaButton() }
        } else {
            Step(.todo, "Lima", "Runs the virtual machine.") {
                CopyCommand("brew install lima")
                BrewLink().font(.callout)
            }
        }
    }
}

struct LimaButton: View {
    @Environment(AppModel.self) private var model
    var body: some View { Button("Install Lima") { Task { await model.installLima() } }.disabled(model.lima.state == .working) }
}

struct Note: View {
    @Environment(\.isSettingsRow) private var isRow
    let text: LocalizedStringResource
    init(_ text: LocalizedStringResource) { self.text = text }
    var body: some View { Text(text).font(isRow ? .subheadline : .callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

/// One thing to have: whether it is there, and otherwise how to get it.
struct Step<Content: View, Action: View>: View {
    @Environment(\.isSettingsRow) private var isRow
    enum State { case done, todo, later, working, attention }
    let state: State, title: LocalizedStringResource, text: LocalizedStringResource?
    @ViewBuilder let content: Content
    /// The one thing to do about it: in the settings it is on the right, like the command of every row.
    @ViewBuilder let action: Action

    init(_ state: State, _ title: LocalizedStringResource, _ text: LocalizedStringResource?, @ViewBuilder content: () -> Content, @ViewBuilder action: () -> Action) {
        self.state = state; self.title = title; self.text = text; self.content = content(); self.action = action()
    }

    private var mark: Double { isRow ? 18 : 22 }

    var body: some View {
        HStack(alignment: .top, spacing: isRow ? 10 : 14) {
            Group {
                switch state {
                case .done: EnteringIcon(jelly: .check, size: mark).accessibilityLabel("Done")
                case .attention: EnteringIcon(jelly: .warning, size: mark).accessibilityLabel("Needs attention")
                case .working: ProgressView().controlSize(.small)
                case .todo: Circle().strokeBorder(Color.iconModel, lineWidth: 2).frame(width: mark - 2, height: mark - 2).accessibilityLabel("To do")
                case .later: Circle().strokeBorder(.quaternary, lineWidth: 2).frame(width: mark - 2, height: mark - 2).accessibilityLabel("Later")
                }
            }
            .frame(width: isRow ? 20 : 28, height: mark)
            VStack(alignment: .leading, spacing: isRow ? 6 : 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(isRow ? .body : .headline)
                    if let text { if isRow { RowDetail(text) } else { Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }
                }
                content
                if !isRow { action }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isRow { action.fixedSize() }
        }
    }
}

extension Step where Action == EmptyView {
    init(_ state: State, _ title: LocalizedStringResource, _ text: LocalizedStringResource?, @ViewBuilder content: () -> Content) {
        self.init(state, title, text, content: content) { EmptyView() }
    }
}

private struct PathText: View {
    @Environment(\.isSettingsRow) private var isRow
    let path: String
    init(_ path: String) { self.path = path }
    var body: some View { Text(verbatim: path).font(isRow ? .subheadline : .callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
}

/// Commands for the Terminal of the Mac. The user runs them: the app never does.
private struct CopyCommand: View {
    let text: String
    @State private var copied = false
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(verbatim: text).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Button(copied ? "Copied" : "Copy", jelly: copied ? .check : .copy) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = true
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
        .task(id: copied) { if copied { try? await Task.sleep(for: .seconds(2)); copied = false } }
        .onChange(of: text) { copied = false }
    }
}

struct TerminalButton: View {
    var body: some View {
        Button("Open the Terminal", jelly: .terminal) {
            NSWorkspace.shared.open(URL(filePath: "/System/Applications/Utilities/Terminal.app"))
        }
    }
}

struct BrewLink: View {
    var body: some View { Link("“brew” is not found? Install Homebrew", destination: URL(string: "https://brew.sh")!) }
}
