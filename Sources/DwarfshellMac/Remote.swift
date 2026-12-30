import CoreImage.CIFilterBuiltins
import DwarfshellCore
import DS4Link
import SwiftUI

/// All that a paired phone reaches. Anything else stays on the Mac.
extension AppModel: RemoteDesk {
    func remoteState() -> MacState {
        var s = MacState()
        s.name = Self.macName
        s.newReasoning = Reasoning(rawValue: newEffort.rawValue)
        s.cloudUser = notifiesPhones && cloud?.status == .on ? cloud?.user : nil
        engine.fillRemote(&s)
        let all = projects, first = pinned.filter(all.contains)
        s.projects = (first + all.filter { !first.contains($0) }).map { p in
            let l = look(p), jelly = l.icon?.hasPrefix("jelly:") == true
            return .init(id: p, title: l.title, emoji: jelly ? nil : l.icon, color: l.color?.hex, icon: jelly ? l.icon : nil, pinned: first.contains(p))
        }
        return s
    }

    func remoteQuestion() -> (key: String, question: MacQuestion)? { engine.remoteQuestion }
    func remoteChat(_ id: UUID) -> Conversation? { engine.conversation(id) }
    func remoteLive() -> Live? { engine.remoteLive }

    func remoteAsk(_ text: String, chat: UUID?, project: String?, reasoning: Reasoning?, later: Bool) -> UUID? {
        if let project, !projects.contains(project) { return nil }
        let id: UUID
        if let chat {
            guard engine.conversation(chat) != nil else { return nil }
            id = chat
        } else {
            id = engine.newConversation(effort: reasoning.flatMap { Effort(rawValue: $0.rawValue) } ?? newEffort)
            engine.setProject(project, for: id)
        }
        engine.send(text, to: id, later: later)
        return id
    }

    func remoteStop(_ chat: UUID) { engine.stop(chat) }

    func remoteAnswer(_ key: String, allows: Bool, correction: String?) -> Bool {
        guard engine.question?.id == key, let p = engine.proposal else { return false }
        if engine.activity == .confirming {
            guard !isLight(p.project), !p.addsBrowser, p.door == nil else { return false }
            if allows { engine.approve(p.id) } else if let correction { engine.refuse(p.id, correcting: correction) } else { engine.refuse(p.id) }
        } else {
            guard let r = engine.siteRequests.first else { return false }
            answer(r, allows ? .once : .no)
        }
        return true
    }

    func remoteSettings(_ project: String) async -> ProjectPage? {
        guard projects.contains(project) else { return nil }
        await setup.refresh(project)
        var rules: WebRules?
        if setup.state(project) == .ready {
            await readWebMode(project)
            rules = try? await places.web(in: project)
        }
        return ProjectPage(project, asksEverything: settings(project).confirmsEverything, rules: rules)
    }

    func remoteChange(_ c: ProjectChange, in project: String) async -> ChangeProblem? {
        guard projects.contains(project), c.isAllowed else { return .refused }
        // More freedom for commands that run on the Mac is given only on the Mac.
        if isLight(project), c == .asksEverything(false) { return .refused }
        if case .asksEverything(let all) = c {
            change(project) { $0.confirmsEverything = all }
            return nil
        }
        guard setup.state(project) == .ready else { return .unavailable }
        // What the agent reads in a service could leave without a question.
        if c == .web(.open), !settings(project).doors.isEmpty { return .refused }
        // The user's choice comes after the starting one, and replaces it.
        await readWebMode(project)
        if case .web = c { change(project) { $0.startsReading = false } }
        // No alert here: nobody may be at the Mac.
        guard let problem = try? await places.change(c, in: project) else { return .unavailable }
        await readWebMode(project)
        return problem
    }

    /// Like coming back to the window: a model that was resting returns.
    func remoteUsed() {
        used()
        // Without a folder the app would open a panel that nobody sees.
        if engine.server.state == .stopped, setupStatus.canChat { start() }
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
            Button { model.openSettings(.phone) } label: { Image(systemName: "iphone.radiowaves.left.and.right").foregroundStyle(Color.iconUnread).frame(width: 28, height: 28).contentShape(.rect) }
                .buttonStyle(.plain)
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
                    Text("Only from the iPhones you pair, on the same network as this Mac or through your VPN. The two talk directly, without a server.")
                }
                if model.allowsPhones {
                    Toggle(isOn: $model.staysAwake) {
                        Text("Keep the Mac awake")
                        Text("A sleeping Mac cannot answer. The display can still turn off; closing the lid still puts it to sleep.")
                    }
                }
                if model.allowsPhones, let cloud = model.cloud {
                    Toggle(isOn: $model.notifiesPhones) {
                        Text("Notify the iPhone also when its app is closed")
                        Text("Through your private iCloud, with the same Apple Account on both. It says only that the agent is waiting or has finished: no messages, commands or names.")
                    }
                    if model.notifiesPhones {
                        switch cloud.status {
                        case .noAccount: Text("This Mac is not signed in to iCloud.").font(.callout).foregroundStyle(.orange)
                        case .failed: Text("iCloud does not answer. The app tries again at the next notice.").font(.callout).foregroundStyle(.orange)
                        case .checking, .on: EmptyView()
                        }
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
                    Text("An iPhone can read the chats, write, stop, and allow or decline what the agent asks, one thing at a time. It can also change the confirmations, the web and the sites of a project. To allow or change, it asks for Face ID or the passcode. It cannot see the keys, open the whole web, let a site receive data, delete, or send code.")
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
        .settingsForm()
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
        case .changedConfirmations: "Changed the confirmations"
        case .changedWeb: "Changed the choice for the web"
        case .addedSite: "Allowed a site, only to read"
        case .removedSite: "Removed a site"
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
                Text("Open Dwarfshell on the iPhone and frame this code. Do not show it to others: whoever frames it can control this app.")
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
