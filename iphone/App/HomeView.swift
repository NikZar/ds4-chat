import DS4Link
import SwiftUI

/// Which chat is on screen: one the Mac has, or one that is about to start.
enum Place: Hashable {
    case chat(UUID)
    case new(project: String?)
}

struct HomeView: View {
    @Environment(MacClient.self) private var mac
    @State private var place: Place?
    @State private var showsSettings = false

    var body: some View {
        NavigationSplitView {
            List(selection: $place) {
                ConnectionRow()
                if let q = mac.state.question { WaitingRow(chat: q.chat, title: mac.state.chats.first { $0.id == q.chat }?.title ?? "") }
                Section {
                    ForEach(mac.state.chats) { c in
                        NavigationLink(value: Place.chat(c.id)) {
                            ChatRow(title: c.title, project: mac.state.projects.first { $0.id == c.project }, date: c.updatedAt, isWorking: mac.state.active == c.id)
                        }
                    }
                }
            }
            .navigationTitle(Text(verbatim: mac.paired.name))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Settings", systemImage: "gearshape") { showsSettings = true } }
                ToolbarItem(placement: .topBarTrailing) { NewChatMenu(place: $place) }
            }
            .overlay {
                if mac.status == .connected, mac.state.chats.isEmpty { ContentUnavailableView("No chats yet", systemImage: "bubble.left", description: Text("Start one with the button at the top.")) }
            }
        } detail: {
            if let place { ChatView(place: $place).id(place) } else { ContentUnavailableView("Choose a chat", systemImage: "bubble.left.and.bubble.right") }
        }
        .sheet(isPresented: $showsSettings) { PhoneSettingsView() }
        .onChange(of: place) { _, p in
            if case .chat(let id) = p { mac.open(id) } else { mac.open(nil) }
        }
    }
}

private struct NewChatMenu: View {
    @Environment(MacClient.self) private var mac
    @Binding var place: Place?

    var body: some View {
        Menu {
            Button("Chat only", systemImage: "bubble.left") { place = .new(project: nil) }
            if !mac.state.projects.isEmpty {
                Section("In a project") {
                    ForEach(mac.state.projects) { p in
                        Button { place = .new(project: p.id) } label: { Text(verbatim: [p.emoji, p.title].compactMap(\.self).joined(separator: " ")) }
                    }
                }
            }
        } label: { Label("New chat", systemImage: "square.and.pencil") }
        .disabled(mac.status != .connected)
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
                    Text("It must be awake, with DS4 Chat open, on this Wi-Fi network or in your VPN.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        case .refused(.version): Label("The Mac and the iPhone have different versions of DS4 Chat. Update both.", systemImage: "exclamationmark.triangle").foregroundStyle(.waiting)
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
            } icon: { Image(systemName: "hand.raised.fill") }
        }
        .foregroundStyle(.waiting)
    }
}

private struct ChatRow: View {
    let title: String
    let project: MacState.Project?
    let date: Date
    let isWorking: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).lineLimit(2)
                HStack(spacing: 6) {
                    if let project { Text(verbatim: [project.emoji, project.title].compactMap(\.self).joined(separator: " ")).lineLimit(1) }
                    Text(date, format: .relative(presentation: .named)).layoutPriority(1)
                }
                .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if isWorking { ProgressView() }
        }
    }
}

struct PhoneSettingsView: View {
    @Environment(Phone.self) private var phone
    @Environment(MacClient.self) private var mac
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var unpairs = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Mac") { Text(verbatim: mac.paired.name) }
                    LabeledContent("Status") { mac.status == .connected ? Text("Connected") : Text("Not connected") }
                }
                Section {
                    TextField(text: $address) { Text(verbatim: "100.64.0.1") }
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Address of the Mac, with a VPN") } footer: {
                    if address.isEmpty || PairedMac.isAddress(address) { Text("Not needed on the same Wi-Fi network. If your VPN joins the iPhone to the Mac, write here the Mac's address in the VPN.") }
                    else { Text("This is not an address").foregroundStyle(.waiting) }
                }
                Section { Button("Unpair This Mac", role: .destructive) { unpairs = true } }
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
