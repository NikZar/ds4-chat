import DS4Link
import SwiftUI

struct ChatView: View {
    @Environment(MacClient.self) private var mac
    let place: Place
    /// A new chat is on the Mac now.
    let started: (UUID) -> Void
    /// Nil until the user chooses: then the Mac's own holds.
    @State private var reasoning: Reasoning?
    @State private var showsSettings = false
    /// What is being written. Here, because a no to a command can take it along.
    @State private var text = ""
    @State private var dictation = Dictation()
    @Environment(\.scenePhase) private var phase

    private var chat: UUID? { if case .chat(let id) = place { id } else { nil } }
    private var project: String? {
        if case .new(let p) = place { p } else { mac.state.chats.first { $0.id == chat }?.project }
    }

    var body: some View {
        let title = mac.state.chats.first { $0.id == chat }?.title
        Transcript(chat: chat)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 10) {
                    if let q = mac.state.question, q.chat == chat { QuestionCard(question: q, project: mac.state.projects.first { $0.id == q.project }?.title ?? q.project, written: $text, dictation: dictation).id(q.id) }
                    Composer(chat: chat, project: project, reasoning: reasoning, started: started, text: $text, dictation: dictation)
                }
                .padding(.horizontal, 12).padding(.vertical, 8).background(.bar)
            }
            // The microphone never stays on behind another screen or another app.
            .onDisappear { dictation.leave(closing: true) }
            .onChange(of: phase) { _, p in if p == .background { dictation.leave(closing: false) } }
            .navigationTitle(title.map { Text(verbatim: $0) } ?? Text("New chat")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let new = mac.state.newReasoning {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showsSettings = true } label: {
                            if let p = mac.state.projects.first(where: { $0.id == project }) { ProjectMark(project: p) } else { Image(systemName: "slider.horizontal.3") }
                        }
                        .tint(.primary).accessibilityLabel("Chat settings")
                        .sheet(isPresented: $showsSettings) {
                            ChatSettingsView(chat: chat, project: project, reasoning: chat == nil ? Binding { reasoning ?? new } set: { reasoning = $0 } : nil)
                        }
                    }
                }
            }
    }
}

private struct Transcript: View {
    @Environment(MacClient.self) private var mac
    let chat: UUID?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if mac.hasEarlier { Text("Earlier messages are on the Mac").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
                ForEach(mac.messages) { MessageRow(message: $0) }
                LiveReply(chat: chat)
                ForEach(mac.state.waiting.filter { $0.chat == chat }) { w in
                    // Not read yet. A Mac from before does not say when it will be.
                    UserBubble(text: w.text, files: [], note: w.entersAtNextStep.map { enters in
                        !enters ? "In line: after this work" : mac.state.question?.chat == chat ? "Enters after your answer" : "Enters at the next step"
                    }).opacity(0.5)
                }
            }
            .padding()
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .overlay { if chat != nil, !mac.isLoaded, mac.messages.isEmpty { ProgressView() } }
    }
}

/// Alone, because it changes many times a second.
private struct LiveReply: View {
    @Environment(MacClient.self) private var mac
    let chat: UUID?

    var body: some View {
        if let l = mac.live { MarkdownText(text: l.text) }
        if chat != nil, mac.state.active == chat, mac.state.activity != .confirming, mac.state.question == nil {
            HStack(spacing: 8) { ProgressView(); Text(mac.state.activity.label) }.font(.footnote).foregroundStyle(.secondary)
        }
    }
}

extension MacState.Activity {
    var label: LocalizedStringResource {
        switch self {
        case .idle, .reading: "Reading"
        case .thinking: "Thinking"
        case .answering: "Answering"
        case .compacting: "Summarizing the chat"
        case .confirming: "Waiting for your answer"
        case .saving: "Saving a copy of the files"
        case .running: "Running a command"
        case .restoring: "Putting the files back"
        }
    }
}

private struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        switch message.kind {
        case .user: UserBubble(text: message.text, files: message.files, note: message.correction == true ? "Read by the agent while it worked" : nil)
        case .command: CommandRow(command: message.command ?? "", output: message.text, outcome: message.outcome ?? .notRun, exitCode: message.exitCode, skippedForCorrection: message.skippedForCorrection == true)
        case .model:
            VStack(alignment: .leading, spacing: 6) {
                if !message.text.isEmpty { MarkdownText(text: message.text) }
                if message.interrupted { Text("Stopped").font(.footnote).foregroundStyle(.secondary) }
                if message.truncated { Text("Cut short: there was no more room").font(.footnote).foregroundStyle(.secondary) }
                if let e = message.error { Text(verbatim: e).font(.footnote).foregroundStyle(.waiting) }
            }
        }
    }
}

private struct UserBubble: View {
    let text: String
    let files: [String]
    /// When the agent reads it, or that it has, for a message written while it worked.
    var note: LocalizedStringResource?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(files.enumerated()), id: \.offset) { _, f in Label { Text(verbatim: f) } icon: { Image(systemName: "paperclip") }.font(.footnote) }
                if !text.isEmpty { Text(verbatim: text).textSelection(.enabled) }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(.accent.opacity(0.15), in: .rect(cornerRadius: 18))
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 40)
    }
}

private struct CommandRow: View {
    let command: String
    let output: String
    let outcome: ChatMessage.Outcome
    let exitCode: Int?
    var skippedForCorrection = false

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                CodeText(text: command)
                Text("Result read by the model").font(.caption)
                CodeText(text: String(output.prefix(8000)))
            }
            .padding(.top, 6)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                Text(verbatim: VisibleText.of(String(command.prefix(200)))).font(.system(.footnote, design: .monospaced)).lineLimit(1)
            }
        }
        .font(.footnote).foregroundStyle(.secondary)
    }

    private var label: LocalizedStringResource {
        if skippedForCorrection { return "Skipped for your correction" }
        return switch outcome {
        case .finished: exitCode == 0 ? "Ran" : "Finished with error \(exitCode ?? -1)"
        case .refused: "Declined"
        case .stopped: "Stopped"
        case .timedOut: "Timed out"
        case .notRun: "Not run"
        }
    }
}

/// It wraps, so nothing can hide off to the right.
struct CodeText: View {
    let text: String

    var body: some View {
        Text(verbatim: VisibleText.of(text)).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(.fill.tertiary, in: .rect(cornerRadius: 10))
    }
}

/// What the Mac asks, in full.
private struct QuestionCard: View {
    @Environment(MacClient.self) private var mac
    let question: MacQuestion
    let project: String
    /// What the user is writing below.
    @Binding var written: String
    let dictation: Dictation
    @State private var answering = false
    @State private var problem: String?
    @State private var seen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch question.subject {
            case .command(let c, let warning):
                CommandQuestion(command: c, project: project, warning: warning, seen: $seen)
            case .site(let host, let sends, let method, let path):
                Label { Text(sends ? "Send data to this site?" : "Read this site?") } icon: { Image(jelly: sends ? .upload : .globe) }.font(.headline)
                Text(verbatim: VisibleText.of(host)).font(.title3.bold())
                ScrollView { CodeText(text: "\(method) \(path)") }.frame(maxHeight: 120).fixedSize(horizontal: false, vertical: true)
                Text("Only this time. To always allow it, answer on the Mac.").font(.footnote).foregroundStyle(.secondary)
            }
            if let problem { Text(verbatim: problem).font(.footnote).foregroundStyle(.waiting) }
            HStack {
                Button("Decline") { answer(false) }.buttonStyle(.bordered)
                Spacer()
                if answering { ProgressView() }
                if case .site = question.subject { Button("Allow Once") { answer(true) }.buttonStyle(.borderedProminent) }
                else { Button("Run") { answer(true) }.buttonStyle(.borderedProminent).disabled(!seen) }
            }
            .controlSize(.large).tint(.waiting).disabled(answering)
            // Writing alone never answers. With a no, what is written can go along as what to do instead.
            if case .command = question.subject, mac.state.corrects == true, !correction.isEmpty, correction.utf8.count <= Link.longestText {
                Button("Decline and Send What You Wrote") { answer(false, correction: correction) }
                    .buttonStyle(.bordered).tint(.waiting).disabled(answering).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14).background(.waiting.opacity(0.12), in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.waiting.opacity(0.5)) }
    }

    private var correction: String { written.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func answer(_ yes: Bool, correction: String? = nil) {
        answering = true; problem = nil
        if correction != nil { dictation.cancel() }
        Task {
            do {
                try await mac.answer(question, allows: yes, correction: correction)
                if let correction, written.trimmingCharacters(in: .whitespacesAndNewlines) == correction { written = "" }
            } catch {
                answering = false
                if !error.isCancelled { problem = error is LinkError ? String(localized: "The Mac is no longer asking this.") : error.localizedDescription }
                return
            }
            // Normally the card goes away at once.
            try? await Task.sleep(for: .seconds(5))
            answering = false
        }
    }
}

/// "Run" wakes up only when the end of the command has been on screen.
private struct CommandQuestion: View {
    let command: String
    let project: String
    let warning: String?
    @Binding var seen: Bool

    var body: some View {
        Label { Text("Run this command?") } icon: { Image(jelly: .terminal) }.font(.headline)
        ScrollView { CodeText(text: command) }
            .frame(maxHeight: 220).fixedSize(horizontal: false, vertical: true)
            .onScrollGeometryChange(for: Bool.self) { $0.visibleRect.maxY >= $0.contentSize.height - 12 } action: { _, end in if end { seen = true } }
        if !seen { Text("Scroll to the end to read all of it").font(.footnote).foregroundStyle(.secondary) }
        if VisibleText.of(command) != command { Label("Contains invisible characters, shown as ⟨U+…⟩", systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.waiting) }
        if let warning { Label { Text(verbatim: warning) } icon: { Image(systemName: "exclamationmark.triangle") }.font(.footnote).foregroundStyle(.waiting) }
        Text("Only in the workshop “\(project)”, never on the Mac").font(.footnote).foregroundStyle(.secondary)
    }
}

private struct Composer: View {
    @Environment(MacClient.self) private var mac
    let chat: UUID?
    let project: String?
    let reasoning: Reasoning?
    let started: (UUID) -> Void
    @Binding var text: String
    let dictation: Dictation
    @State private var sending = false
    @State private var failed = false
    /// Kept when sending fails, so that trying again cannot ask twice.
    @State private var last: PhoneRequest.Ask?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if failed { Text("The Mac did not confirm. Your message is still here: try again.").font(.footnote).foregroundStyle(.waiting) }
            if mac.status != .connected { Text("Not connected to the Mac").font(.footnote).foregroundStyle(.secondary) }
            DictationProblem(dictation: dictation)
            HStack(alignment: .bottom, spacing: 8) {
                HStack(alignment: .bottom, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        TextField(corrects ? "Correct it while it works" : "Message", text: $text, axis: .vertical).lineLimit(1...6).padding(.vertical, 9)
                        if dictation.isOpen { DictationWave(dictation: dictation).padding(.bottom, 10) }
                    }
                    .padding(.leading, 14).padding(.trailing, Dictation.isOffered ? 0 : 14)
                    if Dictation.isOffered { DictationButton(dictation: dictation, text: $text) }
                }
                .background(.fill.tertiary, in: .rect(cornerRadius: 20))
                if let chat, mac.state.active == chat {
                    Button("Stop", systemImage: "stop.circle.fill") { mac.stopReply(chat) }.foregroundStyle(.red).font(.system(size: 32))
                }
                let off = sending || mac.status != .connected || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.utf8.count > Link.longestText
                if corrects {
                    // A touch sends it for the agent's next step. Holding offers to wait for the end.
                    Menu {
                        Button("Send when it has finished", systemImage: "clock") { Task { await send(later: true) } }
                        Button("Send for its next step", systemImage: "arrow.up") { Task { await send() } }
                    } label: { Label("Send", systemImage: "arrow.up.circle.fill") } primaryAction: { Task { await send() } }
                        .foregroundStyle(.tint).font(.system(size: 32)).disabled(off)
                } else {
                    Button("Send", systemImage: "arrow.up.circle.fill") { Task { await send() } }
                        .foregroundStyle(.tint).font(.system(size: 32)).disabled(off)
                }
            }
            .labelStyle(.iconOnly).buttonStyle(.plain)
        }
    }

    /// The agent is at work on this chat, on a Mac that reads what is written before its next step.
    private var corrects: Bool { chat != nil && mac.state.active == chat && mac.state.corrects == true }

    private func send(later: Bool = false) async {
        dictation.cancel()
        sending = true; failed = false
        defer { sending = false }
        var a = PhoneRequest.Ask(chat: chat, project: chat == nil ? project : nil, text: text, reasoning: chat == nil ? reasoning : nil, later: later && corrects ? true : nil)
        if let last, last.text == a.text, last.chat == a.chat, last.reasoning == a.reasoning, last.later == a.later { a = last }
        last = a
        guard let id = await mac.ask(a) else { failed = true; return }
        last = nil
        if text == a.text { text = "" }
        if chat == nil { started(id) }
    }
}
