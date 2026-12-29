import DS4ChatCore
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
                    .background(.tint.opacity(0.15), in: .rect(cornerRadius: 12))
            }
            if let s = message.snapshot, let project {
                Button("Torna a prima di questa richiesta", jelly: .undo, plain: true, size: 13) { restoring = s }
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
                DisclosureGroup("Ragionamento") {
                    Text(reasoning).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            MarkdownView(text: incoming.text.isEmpty ? message.text : incoming.text)
            if message.interrupted { note("Risposta interrotta") }
            if message.truncated { note("Risposta troncata: lo spazio per questa risposta è finito") }
            if let e = message.error { Label(e, jelly: .warning).foregroundStyle(.red) }
            if !live, message.toolCalls == nil { footer }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ s: LocalizedStringKey) -> some View { Text(s).font(.callout).italic().foregroundStyle(.secondary) }

    private var footer: some View {
        HStack(spacing: 12) {
            if !message.text.isEmpty {
                Button("Copia", jelly: .copy, plain: true) { copy(message.text) }
            }
            if let regenerate { Button("Rigenera", jelly: .retry, plain: true) { regenerate() } }
            if let s = message.stats {
                Text("\(s.tokensPerSecond.formatted(.number.precision(.fractionLength(0)))) token/s · partita dopo \(s.firstTokenSeconds.formatted(.number.precision(.fractionLength(1)))) s")
                    .help("\(s.cachedTokens) token su \(s.promptTokens) già pronti nella cache")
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

struct MarkdownView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, b in
                BlockView(block: b).equatable()
            }
        }
        .textSelection(.enabled)
    }
}

/// While a reply arrives only its last block changes: the others stay as drawn.
private struct BlockView: View, Equatable {
    let block: MarkdownBlock

    nonisolated static func == (a: Self, b: Self) -> Bool { a.block == b.block }

    var body: some View {
        switch block {
        case .paragraph(let s): inline(s)
        case .heading(let n, let s): inline(s).font(n == 1 ? .title2 : n == 2 ? .title3 : .headline).bold()
        case .item(let marker, let indent, let s):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(marker).foregroundStyle(.secondary)
                inline(s)
            }
            .padding(.leading, CGFloat(indent) * 18)
        case .quote(let s):
            inline(s).foregroundStyle(.secondary).padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(.separator).frame(width: 2) }
        case .code(let language, let s): CodeView(language: language, code: s)
        case .table(let rows):
            Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 6) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, c in
                            inline(c).bold(i == 0).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if i == 0 { Divider() }
                }
            }
        case .rule: Divider()
        }
    }

    private func inline(_ s: String) -> Text {
        let o = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return Text((try? AttributedString(markdown: s, options: o)) ?? AttributedString(s))
    }
}

private struct CodeView: View {
    let language: String
    let code: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "codice" : language)
                Spacer()
                Button("Copia") { copy(code) }.buttonStyle(.plain)
            }
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 7)
            ScrollView(.horizontal) {
                Text(code).font(.system(.callout, design: .monospaced)).padding(10)
            }
        }
        .background(.background.secondary, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
    }
}
