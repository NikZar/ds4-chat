import DS4ChatCore
import SwiftUI

/// What the agent did in one project: commands and web accesses, newest first.
struct ActivityPanel: View {
    enum Filter: String, CaseIterable { case all = "Tutto", web = "Web", blocked = "Bloccati" }
    @Environment(AppModel.self) private var model
    let project: String
    @State private var web: [WebAccess] = []
    @State private var problem: String?
    @State private var filter = Filter.all

    var body: some View {
        let all = ActivityEntry.entries(project: project, conversations: model.engine.conversations, web: web)
        let shown = all.filter { filter == .all || (filter == .web && !$0.web.isEmpty) || (filter == .blocked && $0.blocked) }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Attività di «\(project)»").font(.headline).lineLimit(1)
                Spacer()
                BarButton(title: "Chiudi Attività", icon: "xmark") { model.showsActivity = false }
            }
            Picker("Mostra", selection: $filter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).labelsHidden()
            if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary) }
            if shown.isEmpty {
                ContentUnavailableView("Ancora niente", systemImage: "list.bullet.rectangle",
                                       description: Text("Qui compaiono i comandi eseguiti e i siti raggiunti."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(shown) { e in ActivityRow(entry: e); Divider() }
                    }
                }
            }
        }
        .padding(14)
        .task(id: project) {
            web = []
            while !Task.isCancelled {
                do { web = try await model.workshop.accesses(in: project); problem = nil }
                catch { problem = "Accessi al web non disponibili ora" }
                try? await Task.sleep(for: .seconds(model.engine.activity == .running ? 2 : 10))
            }
        }
    }
}

private struct ActivityRow: View {
    let entry: ActivityEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                if let r = entry.record {
                    let (title, icon) = r.label
                    Label(title, systemImage: icon).foregroundStyle(r.outcome == .finished && r.exitCode == 0 ? Color.primary : .orange)
                } else { Label("Web, fuori da un comando", systemImage: "globe") }
                Spacer()
                if let s = entry.record?.seconds, s >= 1 { Text("\(Int(s)) s") }
                if let d = entry.date { Text(d, format: .dateTime.day().month(.abbreviated).hour().minute()) }
            }
            .font(.caption).foregroundStyle(.secondary)
            if let r = entry.record {
                Text(verbatim: Workshop.visible(r.command)).font(.system(.callout, design: .monospaced))
                    .lineLimit(4).textSelection(.enabled)
            }
            let shown = entry.web.prefix(20)
            ForEach(Array(shown.enumerated()), id: \.offset) { _, a in WebRow(access: a) }
            if entry.web.count > shown.count { Text("e altri \(entry.web.count - shown.count) accessi").font(.caption).foregroundStyle(.secondary) }
            if let c = entry.chat, !c.isEmpty { Text(c).font(.caption).foregroundStyle(.tertiary).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WebRow: View {
    let access: WebAccess

    var body: some View {
        let sends = !["GET", "HEAD"].contains(access.method)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: !access.allowed ? "hand.raised" : sends ? "arrow.up.circle" : "arrow.down.circle")
                .foregroundStyle(!access.allowed ? .red : sends ? .orange : .secondary)
                .accessibilityLabel(!access.allowed ? "Bloccato" : sends ? "Invio" : "Lettura")
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: Workshop.visible(access.host)).font(.callout)
                Text(verbatim: Workshop.visible("\(access.method) \(access.path)")).font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .help(Workshop.visible(access.path))
                if !access.allowed { Text("Bloccato: \(access.esito)").font(.caption).foregroundStyle(.red) }
                else if access.status == 0 { Text("Il sito non ha risposto").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}
