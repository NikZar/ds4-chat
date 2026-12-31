import DwarfshellCore
import SwiftUI

struct MessageView: View, Equatable {
    let message: Message
    @Environment(AppModel.self) private var model
    let live: Bool
    var project: String?
    /// The reply the user would answer now.
    var isLatest = false
    /// Its plan is the latest of its request, and the agent is at work on it.
    var plan: (shows: Bool, moves: Bool) = (true, false)
    @State private var restoring: String?
    let regenerate: (@MainActor () -> Void)?
    /// For a reply that comes after some commands.
    var recap: (@MainActor () -> Void)?

    /// The messages of before stay as they are while the agent works: closures cannot be compared, and would have them all drawn again.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.message == b.message && a.live == b.live && a.project == b.project && a.isLatest == b.isLatest && a.plan == b.plan && (a.regenerate == nil) == (b.regenerate == nil) && (a.recap == nil) == (b.recap == nil)
    }

    var body: some View {
        if message.role == .user { user } else { assistant }
    }

    private var user: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if message.modelChanged == true {
                Text("From here on another model answers. It reads the chat again from the start.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .center).padding(.bottom, 4)
            }
            if message.steeringChanged == true {
                Text("From here on the model runs with another steering. What it had already read stays as it was.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .center).padding(.bottom, 4)
            }
            ForEach(message.attachments) { a in
                if a.kind == .image, let d = a.data, let i = NSImage(data: d) {
                    Image(nsImage: i).resizable().scaledToFit().frame(maxWidth: 260, maxHeight: 200)
                        .clipShape(.rect(cornerRadius: 8)).accessibilityLabel(a.name)
                } else {
                    Label(a.name, jelly: .file).font(.callout).foregroundStyle(.secondary)
                }
            }
            if !message.text.isEmpty {
                Text(message.text).textSelection(.enabled)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.primary.opacity(0.07), in: .rect(cornerRadius: 12))
            }
            if message.correction == true {
                Label("Read by the agent while it worked", jelly: .check, plain: true).font(.caption).foregroundStyle(.secondary)
                    .help("You wrote this while the agent was working. It read it before its next step.")
            }
            if let s = message.snapshot, let project {
                Button("Go back to before this request", jelly: .undo, plain: true, size: 13) { restoring = s }
                    .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
                    .disabled(model.engine.activity != .idle)
                    .restoreDialog($restoring, project: project)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 60)
    }

    private var assistant: some View {
        // Only the reply on its way follows every word.
        let incoming = live ? model.engine.incomingText : ""
        return VStack(alignment: .leading, spacing: 8) {
            let text = incoming.isEmpty ? message.text : LiveMarkdown.settled(incoming)
            // A block that is still being written is not a request yet.
            let parts = ReplyPart.parts(text, growing: !incoming.isEmpty, root: project.flatMap { model.settings($0).lightFolder })
            ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                if case .text(let t) = p { MarkdownView(text: t) } else { ShownPart(part: p, project: project, answers: isLatest && !live, plan: plan) }
            }
            if message.interrupted { note("Reply interrupted") }
            if message.truncated { note("Reply cut short: there was no more room for it") }
            if let e = message.error { Label(e, jelly: .warning).foregroundStyle(.red) }
            if !live, message.toolCalls == nil { footer }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ s: LocalizedStringKey) -> some View { Text(s).font(.callout).italic().foregroundStyle(.secondary) }

    private var footer: some View {
        HStack(spacing: 12) {
            if !message.text.isEmpty {
                Button("Copy", jelly: .copy, plain: true) { copy(message.text) }
            }
            if let regenerate { Button("Regenerate", jelly: .retry, plain: true) { regenerate() } }
            if let recap { Button("Recap", jelly: .lightbulb, plain: true) { recap() }.help("Tell me what was done") }
            if let s = message.stats {
                Text("\(s.tokensPerSecond.formatted(.number.precision(.fractionLength(0)))) tokens/s · started after \(s.firstTokenSeconds.formatted(.number.precision(.fractionLength(1)))) s")
                    .help("\(s.cachedTokens) of \(s.promptTokens) tokens already in the cache")
            }
        }
        .buttonStyle(.plain).labelStyle(.iconOnly)
        .font(.caption).foregroundStyle(.secondary)
    }
}

@MainActor func copy(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
}
