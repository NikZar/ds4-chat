import DwarfshellCore
import SwiftUI

/// One page of the settings, in the place of the chat.
struct SettingsView: View {
    let page: SettingsPage
    /// The sidebar over the card, while it is hidden.
    @Binding var peeks: Bool
    @Environment(AppModel.self) private var model
    @AppStorage("showsSidebar") private var showsSidebar = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if !showsSidebar {
                    BarButton(title: "Show Sidebar", icon: .sidebar) { showsSidebar = true }
                        .modifier(PeekTrigger(isOpen: $peeks))
                        .padding(.leading, WindowLayout.buttons - WindowLayout.gap)
                    // The row that goes back is hidden with the pages.
                    Button { model.closeSettings() } label: {
                        Image(systemName: "chevron.left").font(.callout.weight(.semibold)).frame(width: 22, height: 26).contentShape(.rect)
                    }
                    .buttonStyle(.jelly).foregroundStyle(.secondary).keyboardShortcut(.cancelAction)
                    .help("Back to the chats (Esc)").accessibilityLabel("Back to the chats")
                }
                Text(page.title).font(.headline).lineLimit(1).allowsHitTesting(false).accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(.leading, showsSidebar ? 16 : 0).padding(.trailing, 16)
            .cardBar()
            switch page {
            case .look: LookSettings()
            case .notifications: NotificationSettings()
            case .model: ModelSettings()
            case .space: SpaceSettings()
            case .phone: PhoneSettings()
            case .health: HealthSettings()
            case .info: InfoSettings()
            case .work: WorkSettings()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct LookSettings: View {
    @Environment(AppModel.self) private var model
    @State private var language = AppLanguage.chosen

    var body: some View {
        @Bindable var model = model
        @Bindable var dictation = model.dictation
        Form {
            Section("Appearance") {
                ThemeChoice(theme: $model.appearance)
            }
            Section("Language") {
                Picker(selection: $language) {
                    Text("Same as Mac (\(AppLanguage.name(AppLanguage.ofTheMac)))").tag(String?.none)
                    Divider()
                    ForEach(AppLanguage.all, id: \.self) { Text(verbatim: AppLanguage.name($0)).tag(String?.some($0)) }
                } label: {
                    Text("Language of the app")
                    Text("Dates and numbers follow the Mac's region.")
                }
                .onChange(of: language) { _, l in AppLanguage.chosen = l }
                Picker(selection: $dictation.language) {
                    ForEach(Dictation.languages, id: \.0) { Text(verbatim: $0.1).tag($0.0) }
                } label: {
                    Text("Language of dictation")
                    Text("You can also change it with a right click on the microphone.")
                }
            }
        }
        .settingsForm()
        .settingsBar(isShown: (language ?? AppLanguage.ofTheMac) != AppLanguage.running) {
            PendingBar(text: "The language changes the next time the app opens.") {
                Button("Reopen Now") { AppLanguage.restart() }.buttonStyle(.borderedProminent).disabled(model.engine.activity != .idle)
            }
        }
    }
}

private struct NotificationSettings: View {
    @Environment(AppModel.self) private var model
    @State private var isDenied = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Notifications while you are in another app") {
                Toggle("When the agent waits for your answer", isOn: $model.notifiesQuestions)
                Toggle("When the agent has finished", isOn: $model.notifiesEnd)
                if isDenied, model.notifiesQuestions || model.notifiesEnd {
                    LabeledContent { Button("Open Settings…") { Notifier.openSystemSettings() } } label: { RowWarning("Notifications of Dwarfshell are off in the Mac's settings.") }
                }
            }
        }
        .settingsForm()
        .task(id: [model.notifiesQuestions, model.notifiesEnd]) {
            if model.notifiesQuestions || model.notifiesEnd { await Notifier.askPermission() }
            isDenied = await Notifier.isDenied()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { isDenied = await Notifier.isDenied() }
        }
    }
}

private struct ModelSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            ModelsSections()
            Section("Performance") {
                Picker(selection: $model.context) {
                    ForEach([8192, 16_384, 32_768, 65_536], id: \.self) { Text("\($0) tokens").tag($0) }
                } label: {
                    Text("Context")
                    Text("How much the model keeps in mind in one chat. A larger one uses more memory.")
                }
                if model.guessesAhead || model.library.current == nil {
                    Toggle(isOn: $model.mtp) {
                        Text("Faster generation (MTP)")
                        Text("The model guesses a few words ahead and then checks them.")
                    }
                } else {
                    Toggle(isOn: .constant(false)) {
                        Text("Faster generation (MTP)")
                        Text("The model in use does not have it.")
                    }
                    .disabled(true)
                }
                Picker(selection: $model.diskReading) {
                    Text("Automatic").tag(DiskReading.automatic)
                    Text("Always").tag(DiskReading.always)
                    Text("Never").tag(DiskReading.never)
                } label: {
                    Text("Read the model from the disk")
                    Text("For models larger than the memory: part of the model stays on the disk, and replies are slower. Automatic does it only when it is needed.")
                }
                Picker(selection: $model.tuning.power) {
                    ForEach(powers, id: \.self) { Text(verbatim: (Double($0) / 100).formatted(.percent.precision(.fractionLength(0)))).tag($0) }
                } label: {
                    Text("Power")
                    Text("Less keeps the Mac cooler and quieter, and the replies slower.")
                    switch model.tuning.power(for: model.modelName) {
                    case .full, .ready: EmptyView()
                    case .unknownModel: RowDetail(unknownModel)
                    case .unsupported(let m): RowWarning("ds4 does not support this for \(m) yet: nothing changes. It will work when ds4 does.")
                    }
                }
            }
            Section("Memory") {
                Picker(selection: $model.unloadAfter) {
                    ForEach([5.0, 15, 30, 60], id: \.self) { Text("\(Int($0)) minutes").tag($0) }
                    Divider()
                    Text("Never").tag(0.0)
                } label: {
                    Text("Free the memory after")
                    Text("When nobody uses the app, the model leaves the memory. It comes back when you return to the window.")
                }
            }
            AdvancedModelSettings()
        }
        .settingsForm()
        .settingsBar(isShown: model.appliesAtRest || model.needsApply) {
            // Never in the middle of the agent's work: the model restarts when nothing is under way.
            PendingBar(text: model.appliesAtRest ? "It will apply as soon as the agent has finished." : "These changes need the model to restart, and hold for every chat.") {
                if model.appliesAtRest { Button("Cancel") { model.cancelApply() } } else {
                    if model.canUndoModel { Button("Undo Changes") { model.undoModel() } }
                    Button("Apply") { model.apply() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .task { model.lookAtSetup() }
    }

    /// From the most, and with the one in use even if it was chosen on a slider with other steps.
    private var powers: [Int] { Set(stride(from: ModelTuning.powerRange.lowerBound, through: ModelTuning.powerRange.upperBound, by: 10)).union([model.tuning.power]).sorted(by: >) }
}

private let unknownModel: LocalizedStringResource = "The model has not been loaded yet. Load it once: then the app knows whether ds4 can do this for it."

/// Where ds4 is, and what it changes in how the model writes. It shows as active only what ds4 really does for
/// the model that is loaded: for the others ds4 would take the option and do nothing.
private struct AdvancedModelSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let name = model.modelName, server = model.engine.server, file = model.tuning.steeringFile
        let running = server.state == .stopped ? [] : server.config?.tuning ?? []
        Section("Advanced") {
            LabeledContent("Model loaded") { name.map { Text(verbatim: $0) } ?? Text("Not loaded yet") }
            LabeledContent {
                HStack {
                    if AppModel.included != nil, !model.usesIncluded { Button("Use the Included One") { model.useIncluded() } }
                    Button("Choose…") { model.chooseFolder() }
                }
            } label: {
                Text("ds4 folder")
                (model.usesIncluded ? Text("Included in the app") : model.folder.isEmpty ? Text("Not chosen") : Text(verbatim: model.folder)).lineLimit(1).truncationMode(.middle).help(model.folder)
            }
            LabeledContent {
                HStack {
                    if file != nil { Button("Remove") { model.tuning.steeringFile = nil } }
                    Button("Choose…") { model.chooseSteeringFile() }
                }
            } label: {
                Text("Steering")
                Text("A file of directions tones down or accentuates a trait of the model, such as how much it writes. Each file is made for one model.")
                Link("How steering works and how to make a file, in the guide of ds4", destination: ModelTuning.guide).font(.subheadline)
            }
            if let file {
                Slider(value: $model.tuning.steering, in: ModelTuning.steeringRange, step: 0.25) {
                    Text("Strength")
                    Text(verbatim: URL(filePath: file).lastPathComponent).lineLimit(1).truncationMode(.middle).help(file)
                    status(model.tuning.steering(for: name), isOn: !ModelTuning.steeringMark(running).isEmpty)
                } minimumValueLabel: { Text("Tone down") } maximumValueLabel: { Text("Accentuate") }
            }
        }
    }

    @ViewBuilder private func status(_ s: ModelTuning.Steering, isOn: Bool) -> some View {
        switch s {
        case .off: RowDetail("Not active: the strength is at zero.")
        case .unknownModel: RowDetail(unknownModel)
        case .unsupported(let m): RowWarning("ds4 does not support this for \(m) yet: nothing changes. It will work when ds4 does.")
        case .missingFile: RowWarning("The file is not there any more.")
        case .wrongFile(let m): RowWarning("This file is not for \(m): it has another size. Nothing changes.")
        // The number of ds4, for who follows its guide: there a positive one takes the direction away.
        case .ready(_, let ffn): RowDetail(isOn ? "Active. For ds4 the strength is \(ffn.formatted(.number.precision(.fractionLength(2))))." : "Ready, when you apply. For ds4 the strength is \(ffn.formatted(.number.precision(.fractionLength(2)))).")
        }
    }
}

/// How new chats and new projects start, and what counts for all of them.
private struct WorkSettings: View {
    @Environment(AppModel.self) private var model
    @State private var choosesPacks = false

    var body: some View {
        @Bindable var model = model
        let new = model.newProject
        Form {
            Section {
                Picker(selection: $model.newEffort) {
                    ForEach(Effort.allCases, id: \.self) { Text($0.label).tag($0) }
                } label: {
                    Text("Reasoning")
                    Text("How much it reasons before answering. It stays the same for the whole chat.")
                }
            } header: { Text("Every new chat") } footer: {
                GroupNote("Under the message you can change it for one chat, before you write.")
            }
            Section {
                Picker(selection: $model.newProject.confirmsEverything) {
                    Text("Works on its own").tag(false)
                    Text("Asks every time").tag(true)
                } label: {
                    Text("Confirmations")
                    Text(new.confirmsEverything ? "Waits for your yes before every command, even just to read a file." : "Runs commands and changes the project's files without asking.")
                }
                Picker(selection: $model.newProject.readsWeb) {
                    Text(WebMode.chosen.title).tag(false)
                    Text(WebMode.read.title).tag(true)
                } label: {
                    Text("Web")
                    Text((new.readsWeb ? WebMode.read : .chosen).detail)
                }
                Toggle(isOn: $model.newProject.allowsPackages) {
                    Text("Allow package sites")
                    Text("Read-only from Ubuntu, Python and JavaScript, to install programs. When off, it asks for these too.")
                }
                .disabled(new.readsWeb)
                LabeledContent {
                    Button("Choose…") { choosesPacks = true }
                } label: {
                    Text("Site packs")
                    if new.packs.isEmpty { Text("None: you add sites project by project.") }
                    else { Text(verbatim: new.packs.map { String(localized: $0.title) }.formatted(.list(type: .and))) }
                }
                Toggle(isOn: $model.newProject.pins) {
                    Text("Add to Pinned")
                    Text("Keeps the project at the top of the sidebar.")
                }
            } header: { Text("Every new project") } footer: {
                GroupNote("Projects you already have do not change: choose confirmations under the message, sites in the project's window.")
            }
            Section("All projects") {
                Picker(selection: $model.commandsPerRequest) {
                    ForEach([10, 25, 50], id: \.self) { Text("\($0) commands").tag($0) }
                } label: {
                    Text("Stop and ask after")
                    Text("Applies to a single request, even when commands run on their own.")
                }
            }
        }
        .settingsForm()
        .sheet(isPresented: $choosesPacks) { StartingPacks() }
    }
}

/// The site packs that every new project receives.
private struct StartingPacks: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Site packs for new projects").font(.title2.bold())
            Text("Every new project can read these sites, subsites included. They are useful sites, not guaranteed ones: even a read can carry some data out.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(SitePack.allCases) { p in
                        if p != SitePack.allCases.first { Divider() }
                        Toggle(isOn: isOn(p)) {
                            HStack(alignment: .top, spacing: 12) {
                                Image(jelly: p.jelly, size: 22).frame(width: 24)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(p.title).fontWeight(.medium)
                                    Text(verbatim: p.hosts.joined(separator: ", ")).font(.callout).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 8)
                            }
                        }
                        .toggleStyle(.switch).controlSize(.small).padding(.vertical, 12)
                    }
                }
                .padding(.trailing, 14)
            }
            HStack { Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 560, height: 560)
    }

    private func isOn(_ p: SitePack) -> Binding<Bool> {
        Binding { model.newProject.packs.contains(p) } set: { on in
            // Always in the same order, whatever the clicks.
            model.newProject.packs = SitePack.allCases.filter { $0 == p ? on : model.newProject.packs.contains($0) }
        }
    }
}
