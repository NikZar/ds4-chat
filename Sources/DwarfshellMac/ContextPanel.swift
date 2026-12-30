import DwarfshellCore
import SwiftUI

struct ContextGauge: View {
    @Environment(AppModel.self) private var model
    @State private var isOpen = false

    var body: some View {
        let ctx = model.engine.contextSize
        if let c = model.current, ctx > 0, c.contextUsed > 0 {
            let f = min(Double(c.contextUsed) / Double(ctx), 1)
            Button { isOpen.toggle() } label: {
                Capsule().fill(.primary.opacity(0.1)).frame(width: 32, height: 12)
                    .overlay(alignment: .leading) {
                        Capsule().fill(f > 0.85 ? Color.iconWaiting : .iconModel).frame(width: max(8, 28 * f), height: 8).padding(.leading, 2)
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Context used: \(Int(f * 100))%. Before it runs out, the conversation is summarized automatically.")
            .accessibilityLabel("Context used").accessibilityValue("\(Int(f * 100))%")
            .popover(isPresented: $isOpen, arrowEdge: .top) { ContextPanel(chat: c, size: ctx) { isOpen = false } }
        }
    }
}

/// What fills the context of a chat, by kind.
struct ContextPanel: View {
    @Environment(AppModel.self) private var model
    let chat: Conversation
    let size: Int
    let close: () -> Void

    var body: some View {
        let use = ContextUse(chat, size: size)
        VStack(alignment: .leading, spacing: 12) {
            Text("Context").font(.headline)
            VStack(spacing: 6) {
                HStack {
                    Text("\(Int((share(use.used) * 100).rounded()))% used")
                    Spacer()
                    Text(verbatim: "\(short(use.used)) / \(short(size))").foregroundStyle(.secondary)
                }
                bar(use)
            }
            VStack(spacing: 7) {
                ForEach(use.parts, id: \.kind) { p in row(p.kind.color, Text(p.kind.label), p.tokens) }
            }
            VStack(spacing: 7) {
                row(.secondary.opacity(0.6), Text("Kept for the reply and the summary"), use.reserved)
                row(.primary.opacity(0.1), Text("Free space"), use.free)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(short(use.free)) until the automatic summary")
                    if let d = chat.compaction?.date { Text("Summarized \(d.formatted(.relative(presentation: .named)))") }
                }
                .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Button("Summarize now") { model.engine.compactNow(chat.id); close() }
                    .disabled(model.engine.activity != .idle)
                    .help("Replaces the older messages with a summary, for the model only: you still see them all.")
            }
            Text("The total comes from the model. How it splits is an estimate.").font(.caption).foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(16)
        .frame(width: 340)
    }

    private func share(_ n: Int) -> Double { Double(n) / Double(max(size, 1)) }

    private func short(_ n: Int) -> String {
        n < 1000 ? "\(n)" : (Double(n) / 1000).formatted(.number.precision(.fractionLength(0...1))) + "K"
    }

    private func row(_ color: Color, _ name: Text, _ tokens: Int) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color).frame(width: 11, height: 11)
            name.foregroundStyle(.secondary)
            Spacer()
            Text(verbatim: short(tokens)).foregroundStyle(.secondary)
            Text(verbatim: share(tokens).formatted(.percent.precision(.fractionLength(1)))).frame(width: 48, alignment: .trailing)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    private func bar(_ use: ContextUse) -> some View {
        GeometryReader { g in
            HStack(spacing: 1) {
                ForEach(use.parts, id: \.kind) { p in
                    Rectangle().fill(p.kind.color).frame(width: max(1, g.size.width * share(p.tokens) - 1))
                }
                Spacer(minLength: 0)
                Rectangle().fill(.secondary.opacity(0.6)).frame(width: g.size.width * share(use.reserved))
            }
        }
        .frame(height: 6)
        .background(.primary.opacity(0.1))
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }
}

private extension ContextUse.Kind {
    var label: LocalizedStringResource {
        switch self {
        case .instructions: "App instructions"
        case .summary: "Earlier summary"
        case .user: "Your messages"
        case .attachments: "Attachments"
        case .notes: "Allowed sites and notices"
        case .replies: "Replies"
        case .reasoning: "Reasoning"
        case .commands: "Commands"
        case .results: "Command results"
        }
    }

    var color: Color {
        switch self {
        case .results: .iconModel
        case .instructions: Color(red: 0.91, green: 0.47, blue: 0.25)
        case .reasoning: .iconUnread
        case .commands: .iconCommand
        case .attachments: .purple
        case .summary: Color(red: 0.93, green: 0.56, blue: 0.72)
        case .replies: .indigo
        case .user: .teal
        case .notes: .gray
        }
    }
}
