import DwarfshellCore
import SwiftUI

struct MessageView: View {
    let message: Message
    @Environment(AppModel.self) private var model
    let live: Bool
    var project: String?
    @State private var restoring: String?
    let regenerate: (() -> Void)?

    var body: some View {
        switch message.role {
        case .user: user
        case .assistant: assistant
        case .tool: CommandResultView(message: message)
        }
    }

    private var user: some View {
        VStack(alignment: .trailing, spacing: 6) {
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
        let incoming = live ? model.engine.incoming : ChatEngine.Incoming()
        let reasoning = incoming.reasoning.isEmpty ? message.reasoning : incoming.reasoning
        return VStack(alignment: .leading, spacing: 8) {
            if !reasoning.isEmpty {
                DisclosureGroup("Reasoning") {
                    Text(reasoning).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            MarkdownView(text: incoming.text.isEmpty ? message.text : incoming.text)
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
