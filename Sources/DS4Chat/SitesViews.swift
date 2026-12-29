import DS4ChatCore
import SwiftUI

/// A running command wants a site. Like commands, no keyboard shortcut.
struct SiteCard: View {
    @Environment(AppModel.self) private var model
    let request: SiteRequest

    var body: some View {
        let sends = request.level == .send
        VStack(alignment: .leading, spacing: 10) {
            Label(sends ? "The project wants to send data to this site" : "The project wants to read from this site",
                  jelly: sends ? .upload : .globe)
                .font(.headline)
            Text(verbatim: request.host).font(.system(.title3, design: .monospaced)).textSelection(.enabled)
            Text(verbatim: Workshop.visible("\(request.method) \(request.path)"))
                .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled)
            Text(sends ? "It will be able to send any project file to this site." : "It will be able to download, but not to send files or forms.")
                .font(.callout).foregroundStyle(.secondary)
            Text("“Always” also lets the project read its subsites. You can change this in the project's “Sites” tab.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("No") { model.engine.answer(request.id, .no) }
                Spacer()
                Button("Always allow in the project") { model.engine.answer(request.id, .always) }
                Button("Allow once") { model.engine.answer(request.id, .once) }.buttonStyle(.borderedProminent).tint(.iconWaitingButton)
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
    @State private var sites: [Site]?
    @State private var new = ""
    @State private var problem: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WebMenu(project: project)
            Text(explanation)
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List(sites ?? []) { s in
                HStack {
                    Text(verbatim: s.host).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if let all = s.subsites {
                        Toggle("Subsites too", isOn: Binding { all } set: { set(s.host, s.level, subsites: $0) })
                            .toggleStyle(.checkbox).font(.callout).fixedSize()
                            .help("Also read the sites under this one, like www.\(s.host). Sending always needs its own permission.")
                    }
                    Picker("Permission for \(s.host)", selection: Binding { s.level } set: { set(s.host, $0) }) {
                        Text("Read only").tag(Site.Level.read)
                        Text("Read and send").tag(Site.Level.send)
                    }
                    .labelsHidden().fixedSize()
                    Button("Remove \(s.host)", jelly: .trash, plain: true) { set(s.host, nil) }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            .disabled(busy)
            .overlay {
                if sites?.isEmpty == true { ContentUnavailableView("No allowed sites", jelly: .globe) }
                if sites == nil, problem == nil { ProgressView() }
            }
            if let problem { Label(problem, jelly: .warning).foregroundStyle(.red) }
            HStack {
                TextField("example.com", text: $new).onSubmit(add)
                Button("Add", action: add).disabled(busy || new.isEmpty)
            }
        }
        .task { await run { try await model.workshop.sites(in: project) } }
    }

    private var explanation: LocalizedStringResource {
        switch model.webModes[project] {
        case .read: "The project reads every public site. This list matters only for sending: “Read and send” lets it send without asking."
        case .open: "The project reads every public site and sends to it. This list matters again when you go back to a safer choice."
        case .chosen, nil: "The project uses these sites without asking. For the others the app asks you. “Read and send” also lets the project's files be sent out."
        }
    }

    private func add() {
        guard let h = Site.host(from: new) else { problem = String(localized: "Write a name like example.com"); return }
        guard sites?.contains(where: { $0.host == h }) != true else { new = ""; return }
        new = ""
        set(h, .read)
    }

    private func set(_ host: String, _ level: Site.Level?, subsites: Bool? = nil) {
        Task { await run { try await model.workshop.setSite(host, level, subsites: subsites, in: project) } }
    }

    private func run(_ job: @escaping () async throws -> [Site]) async {
        guard !busy else { return }
        busy = true; problem = nil
        do { sites = try await job() } catch { problem = error.localizedDescription }
        busy = false
    }
}
