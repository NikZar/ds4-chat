import DS4Link
import DwarfshellCore
import SwiftUI

/// The programs of a project that stay on: what they write, and a way to end them.
/// Only to look at: nothing typed here reaches a program.
struct SessionsView: View {
    @Environment(AppModel.self) private var model
    let project: String
    var body: some View {
        let newest = model.engine.sessions.of(project).filter { !$0.isBrowser || !$0.isOn }.reversed(), all = newest.filter(\.isOn) + newest.filter { !$0.isOn }, shown = all.first { $0.id == model.shownProgram } ?? all.first { $0.isOn } ?? all.first
        VStack(alignment: .leading, spacing: 12) {
            Text("Running programs: the agent leaves them on between one request and the next, such as the preview of a site. They end when you stop them, when Dwarfshell closes, or after two hours without activity. A project has three at most.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let shown {
                if all.count > 1 {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) { ForEach(all) { s in SessionChip(session: s, isSelected: s.id == shown.id) { model.shownProgram = s.id } } }
                    }
                    .scrollIndicators(.never)
                }
                SessionMirror(session: shown).id(shown.id)
            } else {
                ContentUnavailableView { Label("No running programs", jelly: .terminal) } description: {
                    Text(model.isLight(project) ? "Ask the agent, for example, to keep a preview of the site on while you work."
                         : "Ask the agent, for example, to keep the site or its tests on while it works.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

private struct SessionChip: View {
    let session: Sessions.Session
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { SessionDot(isOn: session.isOn); Text(verbatim: session.name).lineLimit(1) }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.primary.opacity(isSelected ? 0.1 : 0.03), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SessionDot: View {
    let isOn: Bool
    var body: some View {
        Circle().fill(isOn ? Color.green : Color.secondary.opacity(0.4)).frame(width: 8, height: 8)
            .accessibilityLabel(isOn ? Text("On") : Text("Ended"))
    }
}

private struct SessionMirror: View {
    @Environment(AppModel.self) private var model
    let session: Sessions.Session
    @State private var text = ""
    @State private var seen = -1
    @State private var isStopping = false
    @State private var failed = false
    @State private var words = ""
    @State private var found: (text: String, count: Int)?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) { SessionDot(isOn: session.isOn); Text(verbatim: session.name).font(.headline).lineLimit(1) }
                    Text(verbatim: VisibleText.of(session.command)).font(.system(.callout, design: .monospaced)).lineLimit(2).textSelection(.enabled).help(Text(verbatim: VisibleText.of(session.command)))
                    status.font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if session.isOn {
                    Button("Stop", jelly: .stop) { stop() }.disabled(isStopping)
                }
            }
            if session.isOn, let u = address { Button("Open in the browser") { NSWorkspace.shared.open(u) }.help(Text(verbatim: u.absoluteString)) }
            else if session.isOn, !model.isLight(session.project) { Unreachable(session: session) }
            HStack(spacing: 8) {
                TextField("Find in what it wrote", text: $words).textFieldStyle(.roundedBorder)
                if let found { Text("Lines found: \(found.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize() }
                Button("Save…") { save() }.help("All that the app still keeps of what it wrote, as a text file")
            }
            if let problem { Label(problem, jelly: .warning).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            if failed { Label("There is no confirmation that it stopped: try again.", jelly: .warning).font(.callout).foregroundStyle(.orange) }
            ScrollView {
                Text(verbatim: shown.isEmpty ? (found == nil ? String(localized: "It has not written anything yet.") : String(localized: "No line has these words.")) : shown)
                    .font(.system(.caption, design: .monospaced)).foregroundStyle(shown.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            // The latest lines, but a short text begins at the top.
            .defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment)
            .frame(maxHeight: .infinity)
            .background(.background.secondary, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            .accessibilityLabel(Text("What the program has written"))
        }
        // Again when the words change, and as the program writes.
        .task(id: words) {
            seen = -1
            while !Task.isCancelled {
                let sessions = model.engine.sessions, n = sessions.written(session.id)
                if n != seen {
                    seen = n; text = VisibleText.of(String(sessions.output(session.id).suffix(20_000)))
                    let f = Sessions.lines(of: sessions.kept(session.id), with: words)
                    found = words.trimmingCharacters(in: .whitespaces).isEmpty ? nil : (VisibleText.of(f.lines.joined(separator: "\n")), f.found)
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// The latest part, or only the lines with the words looked for.
    private var shown: String { found?.text ?? text }

    private func save() {
        let p = NSSavePanel()
        p.nameFieldStringValue = "\(session.name).log"
        p.message = String(localized: "What the program has written, as far as the app still keeps it")
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try Data(model.engine.sessions.kept(session.id).utf8).write(to: url); problem = nil } catch { problem = error.localizedDescription }
    }

    private var address: URL? { session.port.flatMap { URL(string: "http://127.0.0.1:\($0)") } }

    private var status: Text {
        switch session.end {
        case nil: Text("On since \(session.startedAt.formatted(date: .omitted, time: .shortened))")
        case .finished(let c): c == 0 ? Text("It ended by itself") : Text("It ended by itself, with error \(c)")
        case .byUser: Text("You stopped it")
        case .byAgent: Text("The agent stopped it")
        case .idle: Text("Dwarfshell stopped it after two hours without activity")
        case .byApp: Text("Dwarfshell stopped it")
        }
    }

    private func stop() {
        isStopping = true
        Task { failed = await !model.engine.sessions.stop(session.id); isStopping = false }
    }
}

/// A program in a workshop listens where the Mac does not reach. The agent's browser does, and it is the agent that opens a page in it.
private struct Unreachable: View {
    @Environment(AppModel.self) private var model
    let session: Sessions.Session

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("If it shows pages, your browser cannot open them: the program is in the workshop. The agent's browser can, and you see the page in “Browser”.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Write the request to the agent") { model.propose(String(localized: "Open the program “\(session.name)” in your browser and tell me what you see.")) }
                    .help("It goes in the message box: you send it")
                Button("Open “Browser”") { model.show(.browser) }.buttonStyle(.link)
            }
        }
    }
}

/// In the panel on the right: one program that is on.
struct ProgramRow: View {
    @Environment(AppModel.self) private var model
    let session: Sessions.Session
    let open: () -> Void
    @State private var isStopping = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: open) {
                HStack(spacing: 8) {
                    Image(jelly: session.isBrowser ? .globe : .terminal, size: 14)
                    Text(verbatim: session.name).font(.callout).lineLimit(1)
                    Text(verbatim: session.command).font(.system(.caption, design: .monospaced)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).help("Programs that stay on: look at what they write, or stop them")
            Button("Stop") {
                isStopping = true
                // Not confirmed: "Programs" is where it is told, and tried again.
                Task { if await !model.engine.sessions.stop(session.id) { open() }; isStopping = false }
            }
            .controlSize(.small).disabled(isStopping)
        }
    }
}
