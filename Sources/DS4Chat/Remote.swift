import CoreImage.CIFilterBuiltins
import DS4ChatCore
import DS4Link
import SwiftUI

/// All that a paired phone reaches. Anything else stays on the Mac.
extension AppModel: RemoteDesk {
    func remoteState() -> MacState {
        var s = MacState()
        s.name = Self.macName
        engine.fillRemote(&s)
        s.projects = projects.map { p in
            let l = look(p)
            return .init(id: p, title: l.title, emoji: l.icon.flatMap { $0.hasPrefix("jelly:") ? nil : $0 }, color: l.color?.hex)
        }
        return s
    }

    func remoteQuestion() -> (key: String, question: MacQuestion)? { engine.remoteQuestion }
    func remoteChat(_ id: UUID) -> Conversation? { engine.conversation(id) }
    func remoteLive() -> Live? { engine.remoteLive }

    func remoteAsk(_ text: String, chat: UUID?, project: String?) -> UUID? {
        if let project, !projects.contains(project) { return nil }
        let id: UUID
        if let chat {
            guard engine.conversation(chat) != nil else { return nil }
            id = chat
        } else {
            id = engine.newConversation(effort: effort)
            engine.setProject(project, for: id)
        }
        engine.send(text, to: id)
        return id
    }

    func remoteStop(_ chat: UUID) { engine.stop(chat) }

    func remoteAnswer(_ key: String, allows: Bool) -> Bool {
        guard engine.question?.id == key, let p = engine.proposal else { return false }
        if engine.activity == .confirming {
            if allows { engine.approve(p.id) } else { engine.refuse(p.id) }
        } else {
            guard let r = engine.siteRequests.first else { return false }
            answer(r, allows ? .once : .no)
        }
        return true
    }

    /// Like coming back to the window: a model that was resting returns.
    func remoteUsed() {
        used()
        // Without a folder the app would open a panel that nobody sees.
        if engine.server.state == .stopped, !folder.isEmpty { start() }
    }

    static var macName: String { Host.current().localizedName ?? "Mac" }

    func applyRemote() {
        if allowsPhones { if remote.status == .off { remote.start(self) } } else { remote.stop() }
        if allowsPhones, staysAwake {
            if awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiatedAllowingIdleSystemSleep], reason: "A phone may connect") }
        } else if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
    }
}

/// Says that a phone is connected, wherever the user is in the app.
struct PhoneBadge: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let names = model.remote.phones.filter { model.remote.connected.contains($0.id) }.map(\.name)
        if !names.isEmpty {
            SettingsLink { Image(systemName: "iphone.radiowaves.left.and.right").foregroundStyle(Color.iconUnread).frame(width: 28, height: 28).contentShape(.rect) }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { model.settingsPage = .phone })
                .help("Connected: \(names.joined(separator: ", "))").accessibilityLabel("Connected: \(names.joined(separator: ", "))")
        }
    }
}

struct PhoneSettings: View {
    @Environment(AppModel.self) private var model
    @State private var removing: PairedPhone?
    @State private var showsCode = false

    var body: some View {
        @Bindable var model = model
        let remote = model.remote
        Form {
            Section {
                Toggle(isOn: $model.allowsPhones) {
                    Text("Allow control from an iPhone")
                    Text("Only from the iPhones you pair, on the same network as this Mac or through your VPN. Nothing goes through a server.")
                }
                if model.allowsPhones {
                    Toggle(isOn: $model.staysAwake) {
                        Text("Keep the Mac awake")
                        Text("A sleeping Mac cannot answer. The display can still turn off; closing the lid still puts it to sleep.")
                    }
                }
                if case .failed(let why) = remote.status { Text(verbatim: why).font(.callout).foregroundStyle(.orange) }
            }
            if model.allowsPhones {
                Section {
                    ForEach(remote.phones) { p in
                        LabeledContent {
                            Button("Remove") { removing = p }
                        } label: {
                            Text(verbatim: p.name)
                            if remote.connected.contains(p.id) { Text("Connected").foregroundStyle(Color.iconUnread) }
                            else if let d = p.lastSeen { Text("Last seen \(d.formatted(.relative(presentation: .named)))") }
                            else { Text("Never connected") }
                        }
                    }
                    Button("Pair an iPhone…") { showsCode = true }.disabled(remote.status == .starting)
                } header: { Text("Paired iPhones") } footer: {
                    Text("An iPhone can read the chats, write, stop, and allow or decline what the agent asks, one thing at a time. To allow, it asks for Face ID or the passcode. It cannot see the keys, change sites or settings, delete, or send code.")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                }
                if let port = remote.openPort {
                    Section {
                        LabeledContent("Port") { Text(verbatim: "\(port)").textSelection(.enabled) }
                    } footer: {
                        Text("With a VPN, write the Mac's address in the settings of the iPhone app.")
                            .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if !remote.events.isEmpty {
                    Section("Latest activity") {
                        ForEach(remote.events.suffix(8).reversed()) { e in
                            LabeledContent {
                                Text(e.date.formatted(date: .abbreviated, time: .shortened))
                            } label: {
                                Text(e.kind.label)
                                Text(verbatim: [e.phone, e.detail ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540).frame(maxHeight: 640).fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $showsCode) { PairingSheet() }
        .confirmationDialog("Remove “\(removing?.name ?? "")”? It will no longer connect to this Mac.",
                            isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }) {
            Button("Remove", role: .destructive) { if let removing { model.remote.remove(removing.id) } }
        }
    }
}

extension RemoteEvent.Kind {
    var label: LocalizedStringResource {
        switch self {
        case .paired: "Paired"
        case .connected: "Connected"
        case .asked: "Sent a message"
        case .stopped: "Stopped the reply"
        case .allowedCommand: "Allowed a command"
        case .allowedSite: "Allowed a site once"
        case .refused: "Declined"
        case .rejected: "Attempt turned away"
        case .removed: "Removed"
        }
    }
}

/// The code is there only while this is open, for two minutes at most.
struct PairingSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let remote = model.remote
        VStack(spacing: 16) {
            if let p = remote.newest {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(Color.iconUnread)
                Text("“\(p.name)” is paired").font(.headline)
                Text("If this is not your iPhone, remove it now.").foregroundStyle(.secondary)
                HStack {
                    Button("Remove") { remote.remove(p.id); dismiss() }
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                }
            } else {
                Text("Pair an iPhone").font(.headline)
                Text("Open DS4 Chat on the iPhone and frame this code. Do not show it to others: whoever frames it can control this app.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let c = remote.code, let i = QRCode.image(c.text) {
                    // Always dark on white: many cameras do not read the opposite.
                    Image(nsImage: i).interpolation(.none).resizable().frame(width: 260, height: 260)
                        .padding(14).background(.white, in: .rect(cornerRadius: 12)).accessibilityLabel("Pairing code")
                    Text("It works once, until \(c.expires.formatted(date: .omitted, time: .shortened)).").font(.callout).foregroundStyle(.secondary)
                } else if case .failed(let why) = remote.status {
                    Text(verbatim: why).multilineTextAlignment(.center).foregroundStyle(.orange).frame(width: 288, height: 288)
                } else if remote.isPairing { ProgressView().frame(width: 288, height: 288) }
                else { Button("Show a New Code") { remote.beginPairing(name: AppModel.macName) }.frame(width: 288, height: 288) }
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(24).frame(width: 380)
        .onAppear { remote.beginPairing(name: AppModel.macName) }
        .onDisappear { remote.endPairing() }
    }
}

enum QRCode {
    static func image(_ text: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let i = f.outputImage?.transformed(by: .init(scaleX: 8, y: 8)), let c = CIContext().createCGImage(i, from: i.extent) else { return nil }
        return NSImage(cgImage: c, size: i.extent.size)
    }
}
