import DS4Link
import DwarfshellCore
import SwiftUI

extension CommandName {
    var text: Text {
        switch self {
        case .python: Text("Python script")
        case .javaScript: Text("JavaScript script")
        case .shell: Text("Shell script")
        case .line(let l): Text(verbatim: VisibleText.of(l)).font(.system(.callout, design: .monospaced))
        }
    }
}

extension EnvironmentValues {
    /// Opens or closes something in the chat, and keeps under the pointer what the user clicked.
    @Entry var holdsScroll = HoldsScroll { $0() }
}

struct HoldsScroll: Sendable, Equatable {
    /// Two for the same chat do the same thing: a new one is no reason to draw every step again.
    var chat: UUID?
    let action: @MainActor @Sendable (_ change: @escaping @MainActor () -> Void) -> Void
    static func == (a: Self, b: Self) -> Bool { a.chat == b.chat }
    @MainActor func callAsFunction(_ change: @escaping @MainActor () -> Void) { action(change) }
}

/// The way to a reply, in one line. Who is curious opens it, and then each step.
struct StepsView: View, Equatable {
    @Environment(\.holdsScroll) private var holdsScroll
    let steps: [ChatStep]
    /// The reply they lead to is not there yet.
    let live: Bool
    @State private var isOpen = false

    nonisolated static func == (a: Self, b: Self) -> Bool { a.steps == b.steps && a.live == b.live }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { holdsScroll { isOpen.toggle() } } label: {
                HStack(spacing: 8) {
                    // Still also while it works: what turns has the whole window drawn again, many times a second.
                    Image(jelly: commands > 0 ? .activity : .brain, plain: true, size: 14).frame(width: 16)
                    if live { LiveStep(count: commands > 0 ? count : nil) } else { Text(count).lineLimit(1) }
                    Chevron(isOpen: isOpen)
                    if live { Elapsed() }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).help("Show or hide the details")
            .accessibilityValue(isOpen ? Text("Open") : Text("Closed"))
            if isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    // A thought alone has nothing to choose from.
                    if commands == 0 { ForEach(steps) { Reasoning(text: $0.reasoning) } } else { ForEach(steps) { StepRow(step: $0) } }
                    if live { LiveReasoning() }
                }
                .padding(.leading, 20)
                .overlay(alignment: .leading) { Rectangle().fill(.primary.opacity(0.12)).frame(width: 1.5).padding(.leading, 7) }
            }
        }
        .font(.callout).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var commands: Int { steps.count { $0.call != nil || $0.result != nil } }

    private var count: String {
        guard commands > 0 else { return String(localized: "Reasoning") }
        let all = String(localized: "\(commands) commands"), failed = steps.count { $0.failed }
        return failed == 0 ? all : all + ", " + String(localized: "\(failed) failed")
    }
}

private struct Chevron: View {
    let isOpen: Bool
    var body: some View {
        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
            .rotationEffect(.degrees(isOpen ? 90 : 0)).accessibilityHidden(true)
    }
}

/// What the agent is doing right now.
private struct LiveStep: View {
    @Environment(AppModel.self) private var model
    let count: String?
    var body: some View {
        if let now = ActivityLine.step(model.engine) {
            now.lineLimit(1).truncationMode(.tail)
            if let count { Text(count).foregroundStyle(.tertiary).fixedSize() }
        } else { Text(count ?? String(localized: "Reasoning")).lineLimit(1) }
    }
}

/// How long the agent has been at it: the only thing that moves by itself while it works, once a second.
struct Elapsed: View {
    @Environment(AppModel.self) private var model
    var body: some View { Clock().id(model.engine.activity) }

    private struct Clock: View {
        @State private var start = Date()
        var body: some View {
            TimelineView(.periodic(from: start, by: 1)) { t in
                let s = Int(t.date.timeIntervalSince(start).rounded())
                Text(verbatim: s < 60 ? "\(s) s" : "\(s / 60) min \(s % 60) s").monospacedDigit().foregroundStyle(.tertiary).fixedSize().opacity(s < 2 ? 0 : 1)
            }
            .accessibilityHidden(true)
        }
    }
}

/// What the model is thinking right now. Apart, because it changes at every word.
private struct LiveReasoning: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let r = model.engine.incomingReasoning
        if !r.isEmpty { Reasoning(text: r) }
    }
}

private struct Reasoning: View {
    let text: String
    var body: some View { Text(verbatim: text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
}

private struct StepRow: View {
    @Environment(\.holdsScroll) private var holdsScroll
    let step: ChatStep
    @State private var isOpen = false

    var body: some View {
        let record = step.result?.record, command = record?.command ?? step.call.map { $0.shown }
        VStack(alignment: .leading, spacing: 8) {
            Button { holdsScroll { isOpen.toggle() } } label: {
                HStack(spacing: 8) {
                    if let r = record {
                        ArrivingIcon(jelly: r.label.1, since: r.outcome == .finished && r.exitCode == 0 ? r.startedAt?.addingTimeInterval(r.seconds ?? 0) : nil)
                            .frame(width: 16).accessibilityLabel(r.label.0).help(r.label.0)
                    } else { Image(jelly: command == nil ? .brain : .clock, plain: true, size: 14).frame(width: 16) }
                    ((record?.session ?? step.call?.session).map(\.text) ?? record?.door.map(\.text) ?? command.map { CommandName($0).text } ?? Text("Reasoning")).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    Chevron(isOpen: isOpen)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityValue(isOpen ? Text("Open") : Text("Closed"))
            if isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    if !step.reasoning.isEmpty {
                        if command != nil { Text("Reasoning").font(.caption) }
                        Reasoning(text: step.reasoning)
                    }
                    if let command {
                        Text(record?.label.0 ?? String(localized: "Command")).font(.caption)
                        CommandText(command: command)
                        if let note = record?.limitNote { Text(note).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                    }
                    if let text = step.result?.text {
                        Text("Result read by the model").font(.caption)
                        ScrollView {
                            Text(verbatim: VisibleText.of(text)).font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 260)
                    }
                }
                .padding(.leading, 24).padding(.bottom, 6)
            }
        }
    }
}
