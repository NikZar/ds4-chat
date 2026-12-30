import DS4Link
import DwarfshellCore
import SwiftUI

/// A running command wants a site. Like commands, no keyboard shortcut.
struct SiteCard: View {
    @Environment(AppModel.self) private var model
    let request: SiteRequest

    var body: some View {
        let sends = request.level == .send, isLight = model.isLight(request.project), opens = request.page != nil && !sends
        VStack(alignment: .leading, spacing: 10) {
            Label(isLight ? "The project wants to use this site" : opens ? "The agent wants to open this site in its browser" : sends ? "The project wants to send data to this site" : "The project wants to read from this site",
                  jelly: sends && !isLight ? .upload : .globe)
                .font(.headline)
            Text(verbatim: request.host).font(.system(.title3, design: .monospaced)).textSelection(.enabled)
            // Of an encrypted connection the filter of a light project knows only the name.
            if !request.path.isEmpty {
                Text(verbatim: VisibleText.of(opens ? "https://\(request.page ?? "")\(request.path)" : "\(request.method) \(request.path)"))
                    .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled)
            }
            Text(isLight ? "It will be able to download from this site and to send it any file of the folder. Say yes only to sites you trust." : opens ? "It will be able to read its pages and to click in them, but not to send forms. The parts that come from other sites stay blocked." : sends ? "It will be able to send any project file to this site." : "It will be able to download, but not to send files or forms.")
                .font(.callout).foregroundStyle(.secondary)
            if let n = model.settings(request.project).suggestion(for: request) {
                Label("You have already allowed this site for \(n) of your messages in this project. If you trust it, you can choose “Always allow in the project”.", jelly: .lightbulb)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            Text(opens ? "Until the browser goes off, the permission is for the whole site and for the other commands of the project too." : isLight ? "The permission is only for this exact name. You can take it back in the project's “Sites” tab." : "“Always” also lets the project read its subsites. You can change this in the project's “Sites” tab.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("No") { model.answer(request, .no) }
                Button("Always block") { model.answer(request, .block) }
                    .help(isLight ? "In every light project. You can undo it in the “Sites” tab." : "In every project. You can undo it in the “Sites” tab.")
                Spacer()
                Button("Always allow in the project") { model.answer(request, .always) }
                Button(opens ? "Allow for now" : "Allow once") { model.answer(request, opens ? .page : .once) }.buttonStyle(.borderedProminent).tint(.iconWaitingButton)
            }
        }
        // Sending is the choice to weigh more.
        .noticeCard(.iconWaiting, strong: sends)
    }
}

/// The sites that one project may use without asking.
struct SitesView: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var rules: WebRules?
    @State private var new = ""
    @State private var problem: String?
    @State private var busy = false
    @State private var doubtful: String?
    @State private var showsPacks = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !isLight {
                ViewThatFits(in: .horizontal) {
                    HStack { WebMenu(project: project); Spacer(); packs }
                    VStack(alignment: .leading, spacing: 8) { WebMenu(project: project); packs }
                }
            }
            Text(explanation)
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List {
                Section("Allowed in this project") {
                    ForEach(rules?.sites ?? []) { row($0) }
                    if rules?.sites.isEmpty == true { Text("No allowed sites").foregroundStyle(.tertiary) }
                }
                if let blocked = rules?.blocked, !blocked.isEmpty {
                    Section(isLight ? "Blocked by you, in every light project" : "Blocked by you, in every project") {
                        ForEach(blocked, id: \.self) { h in
                            HStack {
                                Label { Text(verbatim: h).lineLimit(1).truncationMode(.middle) } icon: { Image(jelly: .block, size: 16) }
                                Spacer()
                                Button("Unblock") { run { try await model.places.block(h, false, in: project) } }.buttonStyle(.link)
                            }
                        }
                    }
                }
            }
            .disabled(busy)
            .overlay { if rules == nil, problem == nil { ProgressView() } }
            if let problem { Label(problem, jelly: .warning).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            TextField("example.com", text: $new).onSubmit(add)
            HStack {
                Spacer()
                Button("Block", action: block).disabled(busy || new.isEmpty).help(isLight ? "In every light project" : "In every project, whatever the choice for the web")
                Button("Allow", action: add).disabled(busy || new.isEmpty)
            }
            if let rules, !isLight { DangerousList(rules: rules) }
        }
        // Again when an answer in the chat, or the agent's work, may have changed them.
        .task(id: [model.engine.siteRequests.isEmpty, model.engine.activity == .idle]) { if !busy { await reload() } }
        .sheet(isPresented: $showsPacks) { SitePacksView(project: project, rules: $rules) }
        .alert("This site is on the list of dangerous sites", isPresented: Binding { doubtful != nil } set: { if !$0 { doubtful = nil } }, presenting: doubtful) { h in
            Button("Allow it anyway", role: .destructive) { run { try await model.places.add(h, trust: true, in: project) } }
            Button("Cancel", role: .cancel) {}
        } message: { h in
            Text("\(h) is reported for scams, malware or similar. Lists can be wrong, but allow it only if you know the site.")
        }
    }

    private var isLight: Bool { model.isLight(project) }
    private var packs: some View { Button("Site packs…") { showsPacks = true }.disabled(rules == nil || busy) }

    /// In silence, and without touching what the user is writing.
    private func reload() async {
        do {
            let new = try await model.places.web(in: project)
            if !busy, new != rules { rules = new }
            if rules != nil { problem = nil }
        } catch { if rules == nil, !Task.isCancelled { problem = error.localizedDescription } }
    }

    private func row(_ s: Site) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: s.host).lineLimit(1).truncationMode(.middle).help(s.host)
                Spacer()
                Button("Remove \(s.host)", jelly: .trash, plain: true) { set(s.host, nil) }.labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            if isLight { Text("Read and send").font(.callout).foregroundStyle(.secondary) } else { ViewThatFits(in: .horizontal) { HStack { rights(s) }; VStack(alignment: .leading, spacing: 4) { rights(s) } } }
        }
    }

    @ViewBuilder private func rights(_ s: Site) -> some View {
        Picker("Permission for \(s.host)", selection: Binding { s.level } set: { set(s.host, $0) }) {
            Text("Read only").tag(Site.Level.read)
            Text("Read and send").tag(Site.Level.send)
        }
        .labelsHidden().fixedSize()
        if let all = s.subsites {
            Toggle("Subsites too", isOn: Binding { all } set: { set(s.host, s.level, subsites: $0) })
                .toggleStyle(.checkbox).font(.callout).fixedSize()
                .help("Also read the sites under this one, like www.\(s.host). Sending always needs its own permission.")
        }
    }

    private var explanation: LocalizedStringResource {
        if isLight { return "The commands use these sites without asking, to read and to send. For every other one the app asks you. Here the list of dangerous sites does not apply." }
        return switch model.webModes[project] {
        case .read: "The project reads every public site. This list matters only for sending: “Read and send” lets it send without asking."
        case .open: "The project reads every public site and sends to it. This list matters again when you go back to a safer choice."
        case .chosen, nil: "The project uses these sites without asking. For the others the app asks you. “Read and send” also lets the project's files be sent out."
        }
    }

    private func typed() -> String? {
        let h = Site.host(from: new)
        if h == nil { problem = String(localized: "Write a name like example.com") }
        return h
    }

    private func add() {
        guard let h = typed() else { return }
        guard rules?.sites.contains(where: { $0.host == h }) != true else { new = ""; return }
        run {
            let r = try await model.places.add(h, in: project)
            switch r.refused {
            case .list: doubtful = h
            case .user: throw ChatError("You have blocked this site: unblock it first")
            case nil: break
            }
            return r
        }
    }

    private func block() {
        guard let h = typed() else { return }
        run { try await model.places.block(h, true, in: project) }
    }

    private func set(_ host: String, _ level: Site.Level?, subsites: Bool? = nil) {
        run {
            _ = try await model.places.setSite(host, level, subsites: subsites, in: project)
            return try await model.places.web(in: project)
        }
    }

    private func run(_ job: @escaping @MainActor () async throws -> WebRules) {
        guard !busy else { return }
        busy = true; problem = nil
        Task {
            do { rules = try await job(); new = "" } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}

/// The public list the guardian keeps, and how fresh it is.
struct DangerousList: View {
    let rules: WebRules

    var body: some View {
        HStack(spacing: 6) {
            Image(jelly: rules.updated == nil ? .warning : .guardrails, size: 14)
            Group {
                if let d = rules.updated {
                    Text("\(rules.dangerous) dangerous sites are always blocked. List updated \(d.formatted(.relative(presentation: .named))).")
                } else { Text("The list of dangerous sites has not been downloaded yet. The app keeps trying.") }
            }
            Link(destination: URL(string: "https://github.com/hagezi/dns-blocklists")!) { Text(verbatim: "HaGeZi") }
        }
        .font(.caption).foregroundStyle(.secondary)
    }
}
