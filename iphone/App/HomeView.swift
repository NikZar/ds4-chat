import DS4Link
import SwiftUI

/// What is on screen besides the list: a project, a chat the Mac has, or one
/// that is about to start.
enum Place: Hashable {
    case project(String)
    case chat(UUID)
    case new(project: String?)
}

struct HomeView: View {
    @Environment(MacClient.self) private var mac
    @Environment(Phone.self) private var phone
    @State private var path: [Place] = []
    @State private var showsSettings = false

    var body: some View {
        let pinned = mac.state.projects.filter { $0.pinned == true }, others = mac.state.projects.filter { $0.pinned != true }
        NavigationStack(path: $path) {
            List {
                if mac.isDemo { DemoRow() }
                ConnectionRow()
                if let q = mac.state.question { WaitingRow(chat: q.chat, title: mac.state.chats.first { $0.id == q.chat }?.title ?? "") }
                if !pinned.isEmpty {
                    Section("Pinned") {
                        PinnedGrid(projects: pinned) { path.append(.project($0)) }
                            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    }
                }
                if !others.isEmpty {
                    Section("Projects") { ForEach(others) { p in NavigationLink(value: Place.project(p.id)) { ProjectRow(project: p) } } }
                }
                if !mac.state.chats.isEmpty {
                    Section("Recent") {
                        ForEach(mac.state.chats) { c in
                            NavigationLink(value: Place.chat(c.id)) { ChatRow(chat: c, project: mac.state.projects.first { $0.id == c.project }) }
                        }
                    }
                }
            }
            .navigationTitle(Text(verbatim: mac.paired.name))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Settings", systemImage: "gearshape") { showsSettings = true }.tint(.primary) }
                ToolbarItem(placement: .topBarTrailing) { NewChatMenu { path.append(.new(project: $0)) }.tint(.primary) }
            }
            .overlay {
                if mac.status == .connected, mac.state.chats.isEmpty, mac.state.projects.isEmpty {
                    ContentUnavailableView { Label { Text("No chats yet") } icon: { Image(jelly: .thread, size: 44) } } description: { Text("Start one with the button at the top.") }
                }
            }
            .navigationDestination(for: Place.self) { p in
                if case .project(let id) = p { ProjectView(project: id) }
                else { ChatView(place: p) { id in if !path.isEmpty { path[path.count - 1] = .chat(id) } }.id(p) }
            }
        }
        .sheet(isPresented: $showsSettings) { PhoneSettingsView() }
        .onChange(of: path) { _, p in
            if case .chat(let id) = p.last { mac.open(id) } else { mac.open(nil) }
        }
        // From a notification.
        .onChange(of: phone.wanted, initial: true) { _, id in
            if let id { showsSettings = false; path = [.chat(id)]; phone.wanted = nil }
        }
        .task { if !mac.isDemo { await PhoneNotifier.askPermission() } }
        // The Mac may have just turned them on.
        .task(id: mac.state.cloudUser) { phone.updateNotices() }
    }
}

private struct NewChatMenu: View {
    @Environment(MacClient.self) private var mac
    let start: (String?) -> Void

    var body: some View {
        Menu {
            Button { start(nil) } label: { Label { Text("Chat only") } icon: { Image(jelly: .thread) } }
            if !mac.state.projects.isEmpty {
                Section("In a project") {
                    ForEach(mac.state.projects) { p in
                        Button { start(p.id) } label: {
                            Label { Text(verbatim: [p.emoji, p.title].compactMap(\.self).joined(separator: " ")) } icon: { if let j = Jelly.named(p.icon) { Image(jelly: j, color: p.color) } }
                        }
                    }
                }
            }
        } label: { Label("New chat", systemImage: "square.and.pencil") }
        .disabled(mac.status != .connected)
    }
}

private struct DemoRow: View {
    @Environment(Phone.self) private var phone

    var body: some View {
        HStack(spacing: 12) {
            Image(jelly: .puzzle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("This is a demo").bold()
                Text("The Mac, the chats and the answers are invented. Nothing leaves this iPhone.").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Leave") { phone.forget() }.buttonStyle(.bordered)
        }
    }
}

/// Only when there is something to say.
private struct ConnectionRow: View {
    @Environment(MacClient.self) private var mac

    var body: some View {
        switch mac.status {
        case .connected: ModelRow(model: mac.state.model)
        case .off, .looking:
            HStack(spacing: 10) {
                ProgressView()
                VStack(alignment: .leading) {
                    Text("Looking for the Mac…")
                    Text("It must be awake, with Dwarfshell open, on this Wi-Fi network or in your VPN.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        case .refused(.version): Label("The Mac and the iPhone have different versions of Dwarfshell. Update both.", systemImage: "exclamationmark.triangle").foregroundStyle(.waiting)
        case .refused: Label("This Mac no longer knows this iPhone. Unpair it in the settings, then pair it again.", systemImage: "exclamationmark.triangle").foregroundStyle(.waiting)
        }
    }
}

private struct ModelRow: View {
    let model: MacState.Model

    var body: some View {
        switch model {
        case .ready: EmptyView()
        case .loading: HStack(spacing: 10) { ProgressView(); Text("The model is loading") }
        case .off: Label("The model is resting. It comes back with your next message.", systemImage: "moon").foregroundStyle(.secondary)
        case .failed(let why): Label { Text(verbatim: why) } icon: { Image(systemName: "exclamationmark.triangle") }.foregroundStyle(.waiting)
        }
    }
}

private struct WaitingRow: View {
    let chat: UUID
    let title: String

    var body: some View {
        NavigationLink(value: Place.chat(chat)) {
            Label {
                Text("Waiting for your answer").bold()
                Text(verbatim: title).foregroundStyle(.secondary).lineLimit(1)
            } icon: { Image(jelly: .circleAlert) }
        }
        .foregroundStyle(.waiting)
    }
}

struct ChatRow: View {
    @Environment(MacClient.self) private var mac
    let chat: MacState.Chat
    /// Nil inside the project, where it would only repeat.
    let project: MacState.Project?

    var body: some View {
        HStack(spacing: 12) {
            if let project { ProjectMark(project: project) } else { Image(jelly: .thread).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: chat.title).lineLimit(2)
                HStack(spacing: 6) {
                    if let project { Text(verbatim: project.title).lineLimit(1) }
                    Text(chat.updatedAt, format: .relative(presentation: .named)).layoutPriority(1)
                }
                .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if mac.state.question?.chat == chat.id { Image(jelly: .circleAlert, size: 18).accessibilityLabel("Waiting for your answer") }
            else if mac.state.active == chat.id { ProgressView() }
        }
    }
}

struct PhoneSettingsView: View {
    @Environment(Phone.self) private var phone
    @Environment(MacClient.self) private var mac
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var unpairs = false
    @State private var isDenied = false
    @AppStorage(PhoneNotifier.questions) private var notifiesQuestions = true
    @AppStorage(PhoneNotifier.end) private var notifiesEnd = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Mac") { Text(verbatim: mac.paired.name) }
                    LabeledContent("Status") { mac.status == .connected ? Text("Connected") : Text("Not connected") }
                }
                if !mac.isDemo { Section {
                    TextField(text: $address) { Text(verbatim: "100.64.0.1") }
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Address of the Mac, with a VPN") } footer: {
                    if address.isEmpty || PairedMac.isAddress(address) { Text("Not needed on the same Wi-Fi network. If your VPN joins the iPhone to the Mac, write here the Mac's address in the VPN.") }
                    else { Text("This is not an address").foregroundStyle(.waiting) }
                } }
                if !mac.isDemo { Section {
                    Toggle("When the agent waits for your answer", isOn: $notifiesQuestions)
                    Toggle("When the agent has finished", isOn: $notifiesEnd)
                    if isDenied, notifiesQuestions || notifiesEnd {
                        Button("Turn on the notifications in Settings") { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(u) } }
                    }
                } header: { Text("Notifications while you are in another app") } footer: {
                    if let cloud = phone.cloud, let there = mac.state.cloudUser {
                        if cloud.user == nil { Text("Sign in to iCloud on this iPhone to receive them also with the app closed.") }
                        else if cloud.user != there { Text("With the app closed they do not arrive: the Mac uses another Apple Account.") }
                        else if cloud.isReady { Text("They arrive also with the app closed, through your private iCloud, without messages, commands or names.") }
                        else { Text("iCloud does not answer. With the app closed they may not arrive.") }
                    } else { Text("They arrive for about half a minute after you leave the app. Then iOS closes the connection to the Mac.") }
                }
                .task(id: [notifiesQuestions, notifiesEnd]) { await PhoneNotifier.askPermission(); phone.updateNotices(); isDenied = await PhoneNotifier.isDenied() } }
                if Dictation.isOffered { Section { DictationLanguage() } footer: { Text("Dictation happens on this iPhone. The audio is not saved and does not leave it.") } }
                Section {
                    Link("Privacy", destination: URL(string: "https://github.com/NikZar/dwarfshell/blob/main/PRIVACY.md")!)
                    NavigationLink("Credits") { CreditsView() }
                }
                Section {
                    if mac.isDemo { Button("Leave the Demo", role: .destructive) { dismiss(); phone.forget() } }
                    else { Button("Unpair This Mac", role: .destructive) { unpairs = true } }
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { save(); dismiss() }.disabled(!address.isEmpty && !PairedMac.isAddress(address)) } }
            .confirmationDialog("Unpair this Mac? To come back you will need a new code.", isPresented: $unpairs, titleVisibility: .visible) {
                Button("Unpair This Mac", role: .destructive) { dismiss(); phone.forget() }
            }
            .onAppear { address = mac.paired.ownHost ?? "" }
        }
    }

    private func save() {
        let a = address.trimmingCharacters(in: .whitespaces)
        guard a != mac.paired.ownHost ?? "" else { return }
        mac.paired.ownHost = a.isEmpty ? nil : a
        if mac.status != .connected { mac.stop(); mac.start() }
    }
}

private struct CreditsView: View {
    var body: some View {
        ScrollView {
            Text(verbatim: "Icons: madeofjelly.com\n\n" + ((try? String(contentsOf: Bundle.main.url(forResource: "Jelly", withExtension: "txt")!, encoding: .utf8)) ?? ""))
                .font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding()
        }
        .navigationTitle("Credits")
    }
}
