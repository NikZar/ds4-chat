import DwarfshellCore
import SwiftUI

struct NewProjectSheet: View {
    var opens = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var look = ProjectLook()
    @State private var fromRepository = false
    @State private var url = ""
    /// The name taken from the address, until the user writes another.
    @State private var suggested = ""

    var body: some View {
        let address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let taken = model.isTaken(look.cleanTitle), slug = model.slug(for: look.cleanTitle)
        let problem = fromRepository && !address.isEmpty ? Repository.problem(with: address) : nil
        VStack(alignment: .leading, spacing: 14) {
            Text("New project").font(.title2.bold())
            Picker("Start from", selection: $fromRepository) { Text("Empty").tag(false); Text("From a repository").tag(true) }
                .pickerStyle(.segmented).labelsHidden()
            if fromRepository {
                TextField("https://github.com/name/project", text: $url)
                    .onChange(of: url) {
                        guard look.title.isEmpty || look.title == suggested else { return }
                        suggested = Self.name(from: url); look.title = suggested
                    }
                Text(problem ?? String(localized: "The Mac downloads the code with your sign-in, which never enters the project. You send the changes yourself, whenever you want."))
                    .font(.callout).foregroundStyle(problem == nil ? Color.secondary : .red).fixedSize(horizontal: false, vertical: true)
            }
            ProjectLookEditor(look: $look, slug: slug)
            Text(taken ? "A project with this name already exists" : look.cleanTitle.isEmpty ? "Use the name you like: capitals, spaces and accents are fine." : "Its folder will be called “\(slug)”.")
                .font(.callout).foregroundStyle(taken ? Color.red : .secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Create") { model.createProject(look, repository: fromRepository ? address : nil, opens: opens); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(look.cleanTitle.isEmpty || taken || (fromRepository && (address.isEmpty || problem != nil)))
            }
        }
        .padding(20).frame(width: 480)
    }

    static func name(from url: String) -> String {
        (url.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: { "/:".contains($0) }).last.map(String.init) ?? "").replacing(#/\.git$/#, with: "")
    }
}

/// The user reads the changes here, then decides whether to send them.
struct RepositoryView: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var changes: Changes?
    @State private var message = ""
    @State private var url = ""
    @State private var problem: String?
    @State private var working: String?
    @State private var confirming = false

    var body: some View {
        let link = model.settings(project).repository
        VStack(alignment: .leading, spacing: 12) {
            if let link, link.base != nil { review(link) }
            else if let link {
                Text("The code of \(link.url) is not in the project yet.").textSelection(.enabled)
                Button("Download the code") { download(link.url) }.disabled(working != nil)
                Button("Disconnect the repository") { model.change(project) { $0.repository = nil } }.buttonStyle(.link).disabled(working != nil)
            } else {
                Text("Connect a repository to this project. The project must be empty.").foregroundStyle(.secondary)
                HStack {
                    TextField("https://github.com/name/project", text: $url)
                    Button("Download the code") { download(url.trimmingCharacters(in: .whitespacesAndNewlines)) }.disabled(url.isEmpty || working != nil)
                }
            }
            if let working { HStack(spacing: 8) { ProgressView().controlSize(.small); Text(working).foregroundStyle(.secondary) } }
            if let p = problem ?? model.repositoryProblems[project] {
                Label(p, jelly: .warning).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { if link?.base != nil { await read() } }
    }

    @ViewBuilder private func review(_ link: RepositoryLink) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: link.url).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Text("Changes go to the branch “\(Repository.branch(for: project))”, never to “\(link.branch ?? "")”.").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if link.sent != nil, let u = Repository.page(for: link, project: project) { Link("Open on GitHub", destination: u) }
            Button("Read again", jelly: .retry, plain: true) { Task { await read() } }.labelStyle(.iconOnly).disabled(working != nil)
        }
        if let c = changes {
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
                    TextField("What has changed?", text: $message)
                    Button("Send…") { confirming = true }.buttonStyle(.borderedProminent)
                        .disabled(working != nil || message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .confirmationDialog("Send \(c.files.count) files to the branch “\(Repository.branch(for: project))”?", isPresented: $confirming) {
                    Button("Send") { send(c, link) }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("The changes you have read will be visible to anyone who can see \(link.url), under your name.") }
            }
        }
    }

    private func read() async {
        guard working == nil, let link = model.settings(project).repository else { return }
        working = String(localized: "Reading the changes…"); problem = nil
        do { changes = try await model.repository.changes(link, project: project) } catch { problem = error.localizedDescription; changes = nil }
        working = nil
    }

    private func download(_ url: String) {
        if let p = Repository.problem(with: url) { problem = p; return }
        working = String(localized: "Downloading the code…"); problem = nil
        Task {
            await model.download(url, project: project)
            working = nil
            if model.settings(project).repository?.base != nil { await read() }
        }
    }

    private func send(_ c: Changes, _ link: RepositoryLink) {
        guard working == nil else { return }
        working = String(localized: "Sending…"); problem = nil
        Task {
            do {
                let new = try await model.repository.send(c, message: message, link, project: project)
                model.change(project) { $0.repository = new }
                message = ""; working = nil
                await read()
            } catch { problem = error.localizedDescription; working = nil }
        }
    }
}
