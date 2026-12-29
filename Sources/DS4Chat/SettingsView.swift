import DS4ChatCore
import SwiftUI

enum SettingsPage { case general, space, phone }

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsPage) {
            Tab("General", systemImage: "gearshape", value: SettingsPage.general) { GeneralSettings() }
            Tab("Project space", systemImage: "internaldrive", value: SettingsPage.space) { SpaceSettings() }
            Tab("iPhone", systemImage: "iphone", value: SettingsPage.phone) { PhoneSettings() }
        }
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var language = AppLanguage.chosen
    @State private var notificationsDenied = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $model.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker(selection: $language) {
                    Text("Same as Mac (\(AppLanguage.name(AppLanguage.ofTheMac)))").tag(String?.none)
                    Divider()
                    ForEach(AppLanguage.all, id: \.self) { Text(verbatim: AppLanguage.name($0)).tag(String?.some($0)) }
                } label: {
                    Text("Language")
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
            }
            Section("Notifications while you are in another app") {
                Toggle("When the agent waits for your answer", isOn: $model.notifiesQuestions)
                Toggle("When the agent has finished", isOn: $model.notifiesEnd)
                if notificationsDenied, model.notifiesQuestions || model.notifiesEnd {
                    HStack {
                        Text("Notifications of DS4 Chat are off in the Mac's settings.").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Settings…") { Notifier.openSystemSettings() }
                    }
                }
            }
            .task(id: [model.notifiesQuestions, model.notifiesEnd]) {
                if model.notifiesQuestions || model.notifiesEnd { await Notifier.askPermission() }
                notificationsDenied = await Notifier.isDenied()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { notificationsDenied = await Notifier.isDenied() }
            }
            Section {
                Picker(selection: $model.newConfirmsEverything) {
                    Text("Works on its own").tag(false)
                    Text("Asks every time").tag(true)
                } label: {
                    Text("Confirmations")
                    Text(model.newConfirmsEverything ? "Waits for your yes before every command, even just to read a file." : "Runs commands and changes the project's files without asking. It still asks for new sites and before sending data.")
                }
                Toggle(isOn: $model.newAllowsPackages) {
                    Text("Allow package sites")
                    Text("Read-only from Ubuntu, Python and JavaScript, to install programs. When off, it asks for these too.")
                }
            } header: { Text("Isolation of new projects") } footer: {
                Text("Projects you already have do not change: choose confirmations under the message, sites in the project's window.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Isolation of all projects") {
                Picker(selection: $model.commandsPerRequest) {
                    ForEach([10, 25, 50], id: \.self) { Text("\($0) commands").tag($0) }
                } label: {
                    Text("Stop and ask after")
                    Text("Applies to a single request, even when commands run on their own.")
                }
            }
            Section {
                LabeledContent("ds4 folder") {
                    HStack {
                        (model.folder.isEmpty ? Text("Not chosen") : Text(verbatim: model.folder)).lineLimit(1).truncationMode(.middle)
                        Button("Choose…") { model.chooseFolder() }
                    }
                }
                Picker("Context", selection: $model.context) {
                    ForEach([8192, 16_384, 32_768, 65_536], id: \.self) { Text("\($0) tokens").tag($0) }
                }
                Toggle("Faster generation (MTP)", isOn: $model.mtp)
                Picker(selection: $model.unloadAfter) {
                    ForEach([5.0, 15, 30, 60], id: \.self) { Text("\(Int($0)) minutes").tag($0) }
                    Divider()
                    Text("Never").tag(0.0)
                } label: {
                    Text("Free the memory after")
                    Text("When nobody uses the app, the model leaves the memory. It comes back when you return to the window.")
                }
                HStack {
                    Text("Context and MTP change when the model restarts. A larger context uses more memory.")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Restart the Model") { model.restart() }
                }
            } header: { Text("Model") }
        }
        .formStyle(.grouped)
        .frame(width: 540).fixedSize(horizontal: false, vertical: true)
    }
}
