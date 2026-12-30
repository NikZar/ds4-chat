import DS4Link
import DwarfshellCore
import SwiftUI

/// The services that the agent may use in one project, and what it may do there.
struct DoorsView: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var name = ""
    @State private var address = ""
    @State private var open: Door.ID?
    @State private var removing: Door?

    var body: some View {
        let doors = model.settings(project).doors, setup = model.doorSetup(project)
        VStack(alignment: .leading, spacing: 12) {
            Text("With a door the agent uses a service such as Notion or Figma, without ever seeing your password or token. You choose the actions it knows, and each one asks you first until you unlock it. New chats know them; those already started do not.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.webModes[project] == .read, !model.isLight(project) {
                Label("This project reads the whole web: a little at a time, what the agent reads in a service could leave in the addresses it opens. “Only chosen sites” is safer.", jelly: .warning)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(doors) { d in
                        DoorRow(project: project, door: d, isOpen: open == d.id, isBusy: setup.step != .idle) { open = open == d.id ? nil : d.id }
                            refresh: { setup.refresh(d) } access: { setup.askAccess(d) } remove: { removing = d }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay { if doors.isEmpty, setup.step == .idle { ContentUnavailableView("No doors", jelly: .puzzle) } }
            if let p = setup.problem { Label(p, jelly: .warning).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            switch setup.step {
            case .idle: form(setup)
            case .connecting: waiting("Connecting…", setup)
            case .signingIn(let d): waiting("Waiting for the sign-in to “\(d.title)”…", setup)
            case .needsAccess(let d, let c): DoorAccess(door: d) { setup.signIn(d, challenge: c) } token: { setup.use($0, d) } cancel: { setup.cancel() }.id(d.id)
            }
        }
        .task { await model.readWebMode(project) }
        // A new door shows its actions, to choose them.
        .onChange(of: doors.map(\.id)) { old, new in if let d = new.first(where: { !old.contains($0) }) { open = d } }
        .confirmationDialog("Close this door?", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, presenting: removing) { d in
            Button("Close the door", role: .destructive) { setup.remove(d) }
            Button("Cancel", role: .cancel) {}
        } message: { d in
            Text("The project can no longer use “\(d.title)”, and its token is deleted from this Mac. To take the permission back there too, look in the settings of the service.")
        }
    }

    private func form(_ setup: DoorSetup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, verticalSpacing: 8) {
                GridRow { Text("Name"); TextField("Name", text: $name, prompt: Text(verbatim: "Notion")).labelsHidden() }
                GridRow { Text("MCP address"); TextField("MCP address", text: $address, prompt: Text(verbatim: "https://mcp.notion.com/mcp")).labelsHidden() }
            }
            HStack {
                Text("Find the address in the help pages of the service, under “MCP”.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Connect") { setup.add(name, address) { [oldName = name, oldAddress = address] in if name == oldName, address == oldAddress { name = ""; address = "" } } }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || address.isEmpty)
            }
        }
    }

    private func waiting(_ text: LocalizedStringResource, _ setup: DoorSetup) -> some View {
        HStack(spacing: 8) { ProgressView().controlSize(.small); Text(text); Spacer(); Button("Cancel") { setup.cancel() } }
    }
}

/// How the service gets to know the user. Neither way passes through the agent.
struct DoorAccess: View {
    let door: Door
    let signIn: () -> Void
    let token: (String) -> Void
    let cancel: () -> Void
    @State private var value = ""
    @State private var hasToken = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("“\(door.title)” wants to know who you are", jelly: .key).font(.headline)
            Text("The sign-in opens in your browser. There you see what you give permission for, and you can take it back when you want.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            if hasToken { SecureField("The token that the service gave you: it stays in the Mac's keychain", text: $value).onSubmit { if !value.isEmpty { token(value) } } }
            if hasToken { Button("Use the token") { token(value) }.disabled(value.isEmpty) } else { Button("I have a token…") { hasToken = true } }
            HStack {
                Button("Cancel", action: cancel)
                Spacer()
                Button("Sign in…", action: signIn).buttonStyle(.borderedProminent).tint(.iconWaitingButton)
            }
        }
        .noticeCard(.iconWaiting)
    }
}

private struct DoorRow: View {
    @Environment(AppModel.self) private var model
    let project: String
    let door: Door
    let isOpen: Bool
    let isBusy: Bool
    let toggle: () -> Void
    let refresh: () -> Void
    let access: () -> Void
    let remove: () -> Void

    var body: some View {
        let shown = door.actions.count(where: \.isShown)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button(action: toggle) {
                    HStack(spacing: 10) {
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: door.title).fontWeight(.medium).lineLimit(1)
                            Text(verbatim: door.place).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer(minLength: 4)
                        if shown == 0 { Text("Choose its actions").font(.callout).foregroundStyle(.orange) }
                        else { Text("\(shown) of \(door.actions.count) actions").font(.callout).foregroundStyle(.secondary) }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityValue(isOpen ? Text("Open") : Text("Closed"))
                Menu("More about \(door.title)", jelly: .more, plain: true) {
                    Button("Read its actions again", action: refresh)
                    if door.access != .none { Button("Sign in again…", action: access) }
                    Button("Close the door…", role: .destructive, action: remove)
                }
                .labelStyle(.iconOnly).menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden).fixedSize().disabled(isBusy)
            }
            if door.needsAccess { Button("Sign in again…", action: access).disabled(isBusy).padding(.leading, 20) }
            if isOpen { actions }
        }
        .padding(10).background(.primary.opacity(0.05), in: .rect(cornerRadius: 10))
    }

    private var used: Int { model.settings(project).doors.flatMap(\.actions).filter(\.isShown).reduce(0) { $0 + $1.bytes } }

    private var actions: some View {
        let room = Door.room(context: model.context), used = used
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("The chosen ones take \((used + room / 200) * 100 / room)% of the room for actions").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("None") { change { for i in $0.actions.indices { $0.actions[i].isShown = false } } }.buttonStyle(.link)
                Button("All") {
                    var left = room - used
                    change { d in for i in d.actions.indices where !d.actions[i].isShown && d.actions[i].bytes <= left { d.actions[i].isShown = true; left -= d.actions[i].bytes } }
                }
                .buttonStyle(.link)
            }
            ForEach(door.actions) { a in
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: Binding { a.isShown } set: { on in set(a) { $0.isShown = on; if !on { $0.isFree = false } } }) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: a.shownTitle).lineLimit(1)
                            Text(verbatim: a.detail.split(whereSeparator: \.isNewline).joined(separator: " ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    .toggleStyle(.checkbox).help(a.detail).disabled(!a.isShown && used + a.bytes > room)
                    if a.isShown {
                        Picker("Permission for \(a.shownTitle)", selection: Binding { a.isFree } set: { on in set(a) { $0.isFree = on } }) {
                            Text("Asks every time").tag(false)
                            Text("Never asks").tag(true)
                        }
                        .labelsHidden().fixedSize().padding(.leading, 20)
                    }
                }
            }
        }
        .padding(.leading, 20)
    }

    private func change(_ f: (inout Door) -> Void) {
        model.change(project) { s in if let i = s.doors.firstIndex(where: { $0.id == door.id }) { f(&s.doors[i]) } }
    }
    private func set(_ a: DoorAction, _ f: (inout DoorAction) -> Void) {
        change { d in if let i = d.actions.firstIndex(where: { $0.id == a.id }) { f(&d.actions[i]) } }
    }
}

/// A chat keeps the actions it began with. Without this, the agent would look for another way and nobody would know why.
struct NewDoors: View {
    @Environment(AppModel.self) private var model
    let project: String
    let names: [String]

    var body: some View {
        HStack(spacing: 10) {
            Label("This chat cannot use \(names.formatted(.list(type: .and))), because it started earlier. A new one can.", jelly: .puzzle)
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("New chat") { model.newChat(); model.setProject(project) }
        }
    }
}

/// The agent wants to do something in a service. Like commands, no keyboard shortcut.
struct DoorCard: View {
    @Environment(AppModel.self) private var model
    let proposal: ChatEngine.Proposal
    let door: DoorUse

    var body: some View {
        // The short ones first: a long text could hide the address it goes to.
        let fields = door.fields.sorted { $0.value.count < $1.value.count }
        VStack(alignment: .leading, spacing: 10) {
            Label("The agent wants to use “\(door.title)”", jelly: .puzzle).font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: door.action).font(.title3).textSelection(.enabled)
                Text(verbatim: door.place).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            }
            if fields.isEmpty { Text("It sends nothing else.").font(.callout).foregroundStyle(.secondary) } else {
                Text("What it sends").font(.caption).foregroundStyle(.secondary)
                ViewThatFits(in: .vertical) { sent(fields); ScrollView { sent(fields) }.scrollIndicators(.visible) }.frame(maxHeight: 260).fixedSize(horizontal: false, vertical: true)
            }
            if let w = proposal.warning { Label(w, jelly: .warning).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            Text(door.saysItReads ? "The service says that this action only reads. The app cannot check it." : "This action may change something in the service, and the app cannot undo it.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("No") { model.engine.refuse(proposal.id) }
                DeclineAndCorrect(proposal: proposal)
                Spacer()
                Button("Always allow in the project") { model.engine.approveAlways(proposal.id) }
                    .help("Only this action, whatever it sends. You can change it in the project's “Doors” tab.")
                Button("Allow once") { model.engine.approve(proposal.id) }.buttonStyle(.borderedProminent).tint(.iconWaitingButton)
            }
        }
        .noticeCard(.iconWaiting, strong: !door.saysItReads)
    }

    /// Each value in a box of its own: a long text cannot pass for the next one.
    private func sent(_ fields: [(name: String, value: String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(fields, id: \.name) { f in
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: VisibleText.of(f.name)).font(.caption.weight(.semibold))
                    Text(verbatim: VisibleText.of(f.value)).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                        .background(.background.secondary, in: .rect(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
                }
            }
        }
    }
}

extension DoorUse {
    var text: Text { Text("“\(action)” in “\(title)”") }
}
