import DwarfshellCore
import SwiftUI

/// One page of the settings, in the place of the chat.
struct SettingsView: View {
    let page: SettingsPage

    var body: some View {
        VStack(spacing: 0) {
            HStack { Text(page.title).font(.headline).lineLimit(1).allowsHitTesting(false); Spacer() }
                .padding(.horizontal, 16)
                .cardBar()
                .accessibilityAddTraits(.isHeader)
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

extension View {
    /// As wide as it reads well, in the middle of the card.
    func settingsForm() -> some View {
        formStyle(.grouped).scrollContentBackground(.hidden).frame(maxWidth: 680).frame(maxWidth: .infinity)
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
                Picker("Theme", selection: $model.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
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
                if (language ?? AppLanguage.ofTheMac) != AppLanguage.running {
                    HStack {
                        Text("The language changes the next time the app opens.").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Reopen Now") { AppLanguage.restart() }.disabled(model.engine.activity != .idle)
                    }
                }
                Picker(selection: $dictation.language) {
                    ForEach(Dictation.languages, id: \.0) { Text(verbatim: $0.1).tag($0.0) }
                } label: {
                    Text("Language of dictation")
                    Text("You can also change it with a right click on the microphone.")
                }
            }
        }
        .settingsForm()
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
                    HStack {
                        Text("Notifications of Dwarfshell are off in the Mac's settings.").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Settings…") { Notifier.openSystemSettings() }
                    }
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
            Section {
                LabeledContent("ds4 folder") {
                    HStack {
                        (model.usesIncluded ? Text("Included in the app") : model.folder.isEmpty ? Text("Not chosen") : Text(verbatim: model.folder)).lineLimit(1).truncationMode(.middle)
                        if AppModel.included != nil, !model.usesIncluded { Button("Use the Included One") { model.useIncluded() } }
                        Button("Choose…") { model.chooseFolder() }
                    }
                }
            }
            Section {
                Picker("Context", selection: $model.context) {
                    ForEach([8192, 16_384, 32_768, 65_536], id: \.self) { Text("\($0) tokens").tag($0) }
                }
                if model.guessesAhead || model.library.current == nil { Toggle("Faster generation (MTP)", isOn: $model.mtp) }
                else {
                    Toggle(isOn: .constant(false)) {
                        Text("Faster generation (MTP)")
                        Text("The model in use does not have it.")
                    }
                    .disabled(true)
                }
                Text("A larger context uses more memory.").font(.callout).foregroundStyle(.secondary)
            }
            AdvancedModelSettings()
            Section {
                HStack {
                    // Never in the middle of the agent's work: the model restarts when nothing is under way.
                    Text(model.appliesAtRest ? "It will apply as soon as the agent has finished." : model.needsApply ? "The changes on this page hold when the model restarts, for every chat." : "What is on this page holds for every chat, from when the model starts.")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    if model.appliesAtRest { Button("Cancel") { model.cancelApply() } }
                    else { Button("Apply") { model.apply() }.buttonStyle(.borderedProminent).disabled(!model.needsApply) }
                }
            }
            Section {
                Picker(selection: $model.unloadAfter) {
                    ForEach([5.0, 15, 30, 60], id: \.self) { Text("\(Int($0)) minutes").tag($0) }
                    Divider()
                    Text("Never").tag(0.0)
                } label: {
                    Text("Free the memory after")
                    Text("When nobody uses the app, the model leaves the memory. It comes back when you return to the window.")
                }
            }
        }
        .settingsForm()
        .task { model.lookAtSetup() }
    }
}

/// What ds4 changes in how it runs the model. It shows as active only what ds4 really does for
/// the model that is loaded: for the others ds4 would take the option and do nothing.
private struct AdvancedModelSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let name = model.modelName, server = model.engine.server
        let running = server.state == .stopped ? [] : server.config?.tuning ?? []
        Section("Advanced") {
            LabeledContent("Model loaded") { name.map { Text(verbatim: $0) } ?? Text("Not loaded yet") }
            LabeledContent {
                HStack {
                    if let f = model.tuning.steeringFile {
                        Text(verbatim: URL(filePath: f).lastPathComponent).lineLimit(1).truncationMode(.middle).help(f)
                        Button("Remove") { model.tuning.steeringFile = nil }
                    }
                    Button("Choose…") { model.chooseSteeringFile() }
                }
            } label: {
                Text("Steering")
                Text("A file of directions tones down or accentuates a trait of the model, such as how much it writes. Each file is made for one model.")
            }
            if model.tuning.steeringFile != nil {
                Slider(value: $model.tuning.steering, in: ModelTuning.steeringRange, step: 0.25) { Text("Strength") } minimumValueLabel: { Text("Tone down") } maximumValueLabel: { Text("Accentuate") }
            }
            let steering = model.tuning.steering(for: name)
            if steering != .off || model.tuning.steeringFile != nil { status(steering, isOn: !ModelTuning.steeringMark(running).isEmpty) }
            Link("How steering works and how to make a file, in the guide of ds4", destination: ModelTuning.guide).font(.callout)
            Slider(value: Binding { Double(model.tuning.power) } set: { model.tuning.power = Int($0) }, in: Double(ModelTuning.powerRange.lowerBound)...Double(ModelTuning.powerRange.upperBound), step: 10) {
                Text("Power")
                Text("Less keeps the Mac cooler and quieter, and the replies slower.")
            } minimumValueLabel: { Text("Quieter") } maximumValueLabel: { Text("Faster") }
            switch model.tuning.power(for: name) {
            case .full: EmptyView()
            case .unknownModel: note("The model has not been loaded yet. Load it once: then the app knows whether ds4 can do this for it.", warns: false)
            case .unsupported(let m): note("ds4 does not support this for \(m) yet: nothing changes. It will work when ds4 does.", warns: true)
            case .ready(let p): note(running.contains("--power") ? "Active: \(p)% of the power." : "Ready: \(p)% of the power, when you apply.", warns: false)
            }
        }
    }

    @ViewBuilder private func status(_ s: ModelTuning.Steering, isOn: Bool) -> some View {
        switch s {
        case .off: note("Not active: the strength is at zero.", warns: false)
        case .unknownModel: note("The model has not been loaded yet. Load it once: then the app knows whether ds4 can do this for it.", warns: false)
        case .unsupported(let m): note("ds4 does not support this for \(m) yet: nothing changes. It will work when ds4 does.", warns: true)
        case .missingFile: note("The file is not there any more.", warns: true)
        case .wrongFile(let m): note("This file is not for \(m): it has another size. Nothing changes.", warns: true)
        // The number of ds4, for who follows its guide: there a positive one takes the direction away.
        case .ready(_, let ffn): note(isOn ? "Active. For ds4 the strength is \(ffn.formatted(.number.precision(.fractionLength(2))))." : "Ready, when you apply. For ds4 the strength is \(ffn.formatted(.number.precision(.fractionLength(2)))).", warns: false)
        }
    }

    private func note(_ text: LocalizedStringResource, warns: Bool) -> some View {
        Group { if warns { Label(text, jelly: .warning).foregroundStyle(.orange) } else { Text(text).foregroundStyle(.secondary) } }.font(.callout)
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
                note("Under the message you can change it for one chat, before you write.")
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
                note("Projects you already have do not change: choose confirmations under the message, sites in the project's window.")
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

    private func note(_ t: LocalizedStringKey) -> some View {
        Text(t).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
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
