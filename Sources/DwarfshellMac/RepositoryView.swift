import DwarfshellCore
import SwiftUI

/// The user reads the changes here, then decides whether to send them.
struct RepositoryView: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var url = ""
    @State private var confirming = false
    private var work: RepositoryWork { model.repositoryWork(project) }

    var body: some View {
        let link = model.settings(project).repository, working = work.working
        VStack(alignment: .leading, spacing: 12) {
            if let link, link.base != nil { review(link) }
            else if let link {
                Text("The code of \(link.url) is not in the project yet.").textSelection(.enabled)
                Button("Download the code") { work.download(link.url) }.disabled(work.working != nil)
                Button("Disconnect the repository") { model.change(project) { $0.repository = nil } }.buttonStyle(.link).disabled(work.working != nil)
            } else {
                Text("Connect a repository to this project. The project must be empty.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    TextField("https://github.com/name/project", text: $url)
                    Button("Download the code") { work.download(url.trimmingCharacters(in: .whitespacesAndNewlines)) }.disabled(url.isEmpty || work.working != nil)
                }
            }
            if let working { HStack(spacing: 8) { ProgressView().controlSize(.small); Text(working).foregroundStyle(.secondary) } }
            if let p = work.problem ?? model.repositoryProblems[project] {
                Label(p, jelly: .warning).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
        // Kept while the user looks at something else, also half written.
        .task { if work.changes == nil || work.isOld && work.message.isEmpty { await work.read() } }
    }

    @ViewBuilder private func review(_ link: RepositoryLink) -> some View {
        @Bindable var work = work
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: link.url).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Text("Changes go to the branch “\(Repository.branch(for: project))”, never to “\(link.branch ?? "")”.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if link.sent != nil, let u = Repository.page(for: link, project: project) { Link("Open on GitHub", destination: u) }
            }
            Spacer()
            Button("Read again", jelly: .retry, plain: true) { Task { await work.read() } }.labelStyle(.iconOnly).disabled(work.working != nil)
        }
        if work.isOld {
            Label("The agent has worked since you read these changes. Read them again to send the latest ones.", jelly: .clock).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        if let c = work.changes {
            if c.files.isEmpty {
                ContentUnavailableView(link.sent == nil ? "No changes" : "Everything sent", jelly: .check)
            } else {
                let risky = c.files.filter(\.needsCare)
                if !risky.isEmpty {
                    Label("Look closely at \(risky.map(\.shown).joined(separator: ", ")): these files can make other computers run commands, with access to the repository.",
                          jelly: .warning).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(c.files) { f in
                            HStack {
                                Text(verbatim: f.shown).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                if let a = f.added, let r = f.removed {
                                    Text("+\(a)").foregroundStyle(.green); Text("−\(r)").foregroundStyle(.red)
                                } else { Text("not text").foregroundStyle(.secondary) }
                            }
                            .font(.callout)
                        }
                        Divider().padding(.vertical, 6)
                        ForEach(Array(c.patch.split(separator: "\n", omittingEmptySubsequences: false).enumerated()), id: \.offset) { _, l in
                            Text(verbatim: String(l)).font(.system(.caption, design: .monospaced))
                                .foregroundStyle(l.hasPrefix("+") ? Color.green : l.hasPrefix("-") ? .red : .secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }
                .background(.background.secondary, in: .rect(cornerRadius: 8))
                if c.isPartial { Text("There are many changes: here you see only the beginning and the end, but all of them will be sent.").font(.callout).foregroundStyle(.orange) }
                HStack {
                    TextField("What has changed?", text: $work.message)
                    Button("Send…") { confirming = true }.buttonStyle(.borderedProminent)
                        .disabled(work.working != nil || work.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .confirmationDialog("Send \(c.files.count) files to the branch “\(Repository.branch(for: project))”?", isPresented: $confirming) {
                    Button("Send") { work.send(c, link) }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("The changes you have read will be visible to anyone who can see \(link.url), under your name.") }
            }
        }
    }
}
