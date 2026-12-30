import DwarfshellCore
import SwiftUI

/// What the agent did, at a glance: commands, network, files. Every section
/// opens on the details.
struct ActivityPanel: View {
    @Environment(AppModel.self) private var model
    let project: String
    let chat: UUID?
    @AppStorage("activityWholeProject") private var whole = false
    @State private var web: [WebAccess] = []
    @State private var problem: String?
    @State private var showing: ProjectSheet.Tab?
    @State private var program: Sessions.Session?

    var body: some View {
        let s = ActivitySummary(project: project, chat: whole ? nil : chat, conversations: model.engine.conversations, web: web)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ProjectIcon(project: project, size: 16)
                Text(verbatim: model.title(project)).font(.headline).lineLimit(1).allowsHitTesting(false)
                Spacer(minLength: 4)
                BarButton(title: model.isLight(project) ? "Files, sites and versions" : "Files, sites, versions, repository and keys", icon: .tools) { showing = .files }
                BarButton(title: "Hide Activity", icon: .close) { model.showsActivity = false }
            }
            .padding(.leading, 16).padding(.trailing, 10)
            .cardBar()
            SteadyScroll {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Show", selection: $whole) { Text("This chat").tag(false); Text("Whole project").tag(true) }
                        .pickerStyle(.segmented).labelsHidden()
                    if ready, let problem { Label(problem, jelly: .warning).font(.callout).foregroundStyle(.secondary) }
                    if !whole, let c = model.engine.conversation(chat), c.messages.contains(where: { $0.role == .user }) {
                        RecapSection(chat: c)
                        Divider()
                    }
                    let programs = model.engine.sessions.on(project)
                    if !programs.isEmpty {
                        PanelSection(title: "Running programs", jelly: .terminal, summary: programs.count.formatted(), key: "programs",
                                     items: programs, empty: "No running programs") { s in ProgramRow(session: s) { program = s } }
                        Divider()
                    }
                    PanelSection(title: "Commands", jelly: .terminal, summary: commands(s), alarming: s.failed > 0, key: "commands",
                                 items: s.entries, empty: "No commands") { ActivityRow(entry: $0) }
                    Divider()
                    PanelSection(title: "Network", jelly: .globe, summary: network(s), alarming: s.blocked > 0, key: "network",
                                 items: s.hosts, empty: ready ? "No access" : "The web comes when the environment is ready") { HostRow(host: $0) }
                    Divider()
                    PanelSection(title: "Changed files", jelly: .files, summary: files(s), key: "files",
                                 items: s.files.listed, empty: "No changed files") { FileRow(file: $0) }
                    if s.files.others > 0 {
                        Text("Plus \(s.files.others) in installed packages, caches and the like").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 16)
            }
        }
        .sheet(item: $showing) { ProjectSheet(project: project, tab: $0) }
        .sheet(item: $program) { ProjectSheet(project: project, tab: .sessions, program: $0.id) }
        .task(id: [project, "\(ready)"]) {
            web = []; problem = nil
            while !Task.isCancelled {
                do {
                    // The same list again must not draw the panel again.
                    let new = try await model.places.accesses(in: project)
                    if new != web { web = new }
                    if problem != nil { problem = nil }
                }
                catch { problem = String(localized: "The list of visited sites cannot be read right now") }
                try? await Task.sleep(for: .seconds(model.engine.activity == .running ? 2 : 10))
            }
        }
    }

    private var ready: Bool { [.ready, .unknown].contains(model.setup.state(project)) }

    private func commands(_ s: ActivitySummary) -> String {
        guard s.commands > 0 else { return "" }
        let time = s.seconds < 1 ? nil : s.seconds < 90 ? String(localized: "\(Int(s.seconds)) s") : String(localized: "\(Int(s.seconds / 60)) min")
        return [s.commands.formatted(), s.failed > 0 ? String(localized: "\(s.failed) failed") : nil, time].compactMap(\.self).joined(separator: " · ")
    }

    private func network(_ s: ActivitySummary) -> String {
        guard !s.hosts.isEmpty else { return "" }
        let sends = s.hosts.reduce(0) { $0 + $1.sends }
        return [String(localized: "\(s.hosts.count) sites"), sends > 0 ? String(localized: "\(sends) sends") : nil, s.blocked > 0 ? String(localized: "\(s.blocked) blocked") : nil]
            .compactMap(\.self).joined(separator: " · ")
    }

    private func files(_ s: ActivitySummary) -> String {
        func n(_ k: FileChange.Kind) -> Int { s.files.listed.count { $0.kind == k } }
        return [("+", n(.added)), ("~", n(.changed)), ("−", n(.removed))].filter { $0.1 > 0 }.map { "\($0.0)\($0.1)" }.joined(separator: "  ")
    }
}

/// A title with its figures. It shows a few items, and all of them on request.
private struct PanelSection<Item: Identifiable, Row: View>: View {
    let title: LocalizedStringResource
    let jelly: Jelly
    let summary: String
    var alarming = false
    let items: [Item]
    let empty: LocalizedStringResource
    let row: (Item) -> Row
    @AppStorage private var isOpen: Bool
    @State private var all = false
    @State private var plays = 0

    init(title: LocalizedStringResource, jelly: Jelly, summary: String, alarming: Bool = false, key: String, items: [Item], empty: LocalizedStringResource, @ViewBuilder row: @escaping (Item) -> Row) {
        self.title = title; self.jelly = jelly; self.summary = summary; self.alarming = alarming
        self.items = items; self.empty = empty; self.row = row
        _isOpen = AppStorage(wrappedValue: true, "activity.\(key)")
    }

    private var shown: [Item] { all ? items : Array(items.prefix(5)) }
    private var more: String { all ? String(localized: "Show less") : String(localized: "Show all (\(items.count))") }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { isOpen.toggle() } label: {
                HStack(spacing: 8) {
                    MovingIcon(jelly: jelly, size: 18, plays: plays)
                    Text(title).fontWeight(.medium)
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0))
                    Spacer(minLength: 6)
                    Text(summary).font(.callout.monospacedDigit()).foregroundStyle(alarming ? Color.orange : Color.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.jelly).onHover { over in if over { plays += 1 } }
            .accessibilityValue(isOpen ? "Open" : "Closed")
            if isOpen {
                if items.isEmpty { Text(empty).font(.callout).foregroundStyle(.tertiary).padding(.leading, 26) }
                VStack(alignment: .leading, spacing: 10) { ForEach(shown) { item in row(item) } }.padding(.leading, 26)
                if items.count > 5 {
                    Button { all.toggle() } label: { Text(verbatim: more) }.buttonStyle(.link).font(.callout).padding(.leading, 26)
                }
            }
        }
        .animation(.snappy(duration: 0.2), value: isOpen)
    }
}

private struct HostRow: View {
    let host: ActivitySummary.Host

    var body: some View {
        HStack(spacing: 8) {
            Image(jelly: host.blocked > 0 ? .block : host.sends > 0 ? .upload : .download, size: 14)
            Text(verbatim: Workshop.visible(host.host)).font(.callout).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            Text([host.reads > 0 ? String(localized: "\(host.reads) reads") : nil, host.sends > 0 ? String(localized: "\(host.sends) sends") : nil,
                  host.blocked > 0 ? String(localized: "\(host.blocked) blocked") : nil].compactMap(\.self).joined(separator: " · "))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
        }
    }
}

struct FileRow: View {
    let file: FileChange

    private var kind: (sign: String, color: Color, word: String) {
        switch file.kind {
        case .added: ("+", .green, String(localized: "New"))
        case .changed: ("~", .orange, String(localized: "Changed"))
        case .removed: ("−", .red, String(localized: "Deleted"))
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(kind.sign).font(.system(.callout, design: .monospaced).bold()).foregroundStyle(kind.color).frame(width: 14).accessibilityLabel(kind.word)
            Text(verbatim: file.name).font(.callout).lineLimit(1).truncationMode(.middle).strikethrough(file.kind == .removed)
            Text(verbatim: file.folder).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
            Spacer(minLength: 4)
            if file.kind != .removed { Text(Int64(file.bytes), format: .byteCount(style: .file)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize() }
        }
        .help("\(kind.word): \(Workshop.visible(file.path))")
    }
}

private struct ActivityRow: View {
    let entry: ActivityEntry
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { isOpen.toggle() } label: {
                HStack(spacing: 8) {
                    Image(jelly: entry.record?.label.1 ?? .globe, size: 14).accessibilityLabel(entry.record?.label.0 ?? String(localized: "Web, outside a command"))
                    Text(verbatim: Workshop.visible(entry.record.map { $0.command.split(separator: "\n").first.map(String.init) ?? "" } ?? entry.web.first?.host ?? ""))
                        .font(.system(.callout, design: .monospaced)).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    if let d = entry.date {
                        Text(d, format: Calendar.current.isDateInToday(d) ? .dateTime.hour().minute() : .dateTime.day().month(.abbreviated))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).help("Show or hide the details")
            if isOpen { details.padding(.leading, 22) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let r = entry.record {
                Text(verbatim: Workshop.visible(r.command)).font(.system(.caption, design: .monospaced)).lineLimit(12).textSelection(.enabled)
                Text((r.seconds ?? 0) >= 1 ? String(localized: "\(r.label.0) in \(Int(r.seconds ?? 0)) s") : r.label.0).font(.caption).foregroundStyle(.secondary)
            }
            let shown = entry.web.prefix(20)
            ForEach(Array(shown.enumerated()), id: \.offset) { _, a in WebRow(access: a) }
            if entry.web.count > shown.count { Text("and \(entry.web.count - shown.count) more accesses").font(.caption).foregroundStyle(.secondary) }
            if let c = entry.chat, !c.isEmpty { Text(c).font(.caption).foregroundStyle(.tertiary).lineLimit(1) }
        }
    }
}

private struct WebRow: View {
    let access: WebAccess

    var body: some View {
        let sends = !["GET", "HEAD"].contains(access.method)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(jelly: !access.allowed ? .block : sends ? .upload : .download, size: 14)
                .foregroundStyle(!access.allowed ? .red : sends ? .orange : .secondary)
                .accessibilityLabel(!access.allowed ? "Blocked" : sends ? "Sending" : "Read")
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: Workshop.visible(access.host)).font(.callout)
                Text(verbatim: Workshop.visible("\(access.method) \(access.path)")).font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .help(Workshop.visible(access.path))
                if !access.allowed { Text("Blocked: \(ScriptText.shown(access.outcome))").font(.caption).foregroundStyle(.red) }
                else if access.status == 0 { Text("The site did not answer").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}
