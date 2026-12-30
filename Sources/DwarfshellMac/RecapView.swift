import DwarfshellCore
import SwiftUI

/// What a request has led to, at the top of the activity of a chat. Written only when asked for.
struct RecapSection: View {
    @Environment(AppModel.self) private var model
    let chat: Conversation
    @AppStorage("activity.recap") private var isOpen = true
    @State private var plays = 0

    private var requests: [Message] { chat.messages.filter { $0.role == .user } }

    var body: some View {
        if let asked = requests.last(where: { $0.id == model.recapShown }) ?? requests.last {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button { isOpen.toggle() } label: {
                        HStack(spacing: 8) {
                            MovingIcon(jelly: .lightbulb, size: 18, plays: plays)
                            Text("Recap").fontWeight(.medium)
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0))
                            Spacer(minLength: 6)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.jelly).onHover { over in if over { plays += 1 } }
                    .accessibilityValue(isOpen ? "Open" : "Closed")
                    if isOpen, asked.recap != nil, !isWaiting(asked) {
                        Button("Write it again", jelly: .retry, plain: true, size: 14) { model.recap(asked.id, in: chat.id) }
                            .labelStyle(.iconOnly).buttonStyle(.jelly).foregroundStyle(.secondary).help("Write it again")
                    }
                }
                if isOpen {
                    VStack(alignment: .leading, spacing: 10) {
                        which(asked)
                        state(asked)
                        if let r = asked.recap { RecapView(recap: r, request: asked, chat: chat) }
                    }
                    .padding(.leading, 26)
                }
            }
            .animation(.snappy(duration: 0.2), value: isOpen)
        }
    }

    private func isWaiting(_ m: Message) -> Bool { model.engine.recaps.contains { $0.id == m.id } }

    private func name(_ m: Message) -> String {
        let t = Conversation.title(from: m.text)
        return t.isEmpty ? m.attachments.first?.name ?? "…" : t
    }

    /// The request it is about, which can be changed when there are others.
    @ViewBuilder private func which(_ asked: Message) -> some View {
        if requests.count > 1 {
            Menu {
                Picker("Request", selection: Binding { asked.id } set: { model.recapShown = $0 == requests.last?.id ? nil : $0 }) {
                    ForEach(requests.reversed()) { m in Text(verbatim: (m.recap == nil ? "" : "✓ ") + name(m)).tag(m.id) }
                }
                .pickerStyle(.inline).labelsHidden()
            } label: { Text(verbatim: name(asked)).lineLimit(1).truncationMode(.tail) }
            .menuStyle(.button).buttonStyle(.plain).font(.callout).foregroundStyle(.secondary)
            .help("Choose the request")
        } else {
            Text(verbatim: name(asked)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    @ViewBuilder private func state(_ asked: Message) -> some View {
        let engine = model.engine
        if isWaiting(asked) {
            let writes = engine.writingRecap == asked.id
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(writes ? "Writing the recap…" : "Waiting").font(.callout)
                    Text(writes ? "If you send a message it stops, and starts again later." : isReady ? "It starts when the agent has finished." : "It starts when the model is ready.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button("Cancel") { engine.cancelRecap(asked.id) }.controlSize(.small)
            }
        } else {
            if let why = engine.recapProblems[asked.id] { Label(why, jelly: .warning).font(.callout).foregroundStyle(.secondary) }
            if asked.recap == nil {
                Button("Tell me what was done") { model.recap(asked.id, in: chat.id) }
                    .controlSize(.small).help("The model reads the steps again and sums them up. The agent does not see it.")
            }
        }
    }

    private var isReady: Bool { if case .ready = model.engine.server.state { true } else { false } }
}

/// The words of the model first, then what the app has counted.
private struct RecapView: View {
    let recap: Recap
    let request: Message
    let chat: Conversation

    var body: some View {
        let files = request.changes?.listed ?? []
        VStack(alignment: .leading, spacing: 12) {
            if request.changes?.undone == true {
                Label("You went back to before these changes", jelly: .undo).font(.callout).foregroundStyle(.secondary)
            }
            MarkdownView(text: recap.result)
            if !recap.links.isEmpty { RecapDrawing(recap: recap, files: files.map(\.name)) }
            list("Choices it made", recap.choices)
            list("Worth a look", recap.checks)
            Text("Written by the model, which can be wrong.").font(.caption).foregroundStyle(.tertiary)
            VStack(alignment: .leading, spacing: 6) {
                Text("Counted by the app").font(.caption).foregroundStyle(.secondary)
                Text(verbatim: counted).font(.callout.monospacedDigit())
                ForEach(files.prefix(5)) { FileRow(file: $0) }
                if files.count > 5 { Text("and \(files.count - 5) more files").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.04), in: .rect(cornerRadius: 8))
        }
    }

    private var counted: String {
        let after = chat.messages.drop { $0.id != request.id }.dropFirst().prefix { $0.role != .user }
        let records = after.compactMap(\.record), failed = records.count(where: \.failed)
        return records.isEmpty ? String(localized: "No commands")
            : [String(localized: "\(records.count) commands"), failed > 0 ? String(localized: "\(failed) failed") : nil].compactMap(\.self).joined(separator: " · ")
    }

    @ViewBuilder private func list(_ title: LocalizedStringResource, _ items: [String]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.callout.weight(.medium))
                MarkdownView(text: items.map { "- " + $0 }.joined(separator: "\n"))
            }
        }
    }
}

/// Boxes and arrows, drawn by the app from the few lines the model writes.
struct RecapDrawing: View {
    let recap: Recap
    /// Names of the files the request changed: their boxes stand out.
    var files: [String] = []

    private struct Boxes: PreferenceKey {
        static let defaultValue: [String: Anchor<CGRect>] = [:]
        static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) { value.merge(nextValue()) { $1 } }
    }
    /// An arrow that does not go to the next row passes beside the boxes.
    private static let lane = 18.0

    var body: some View {
        let rows = recap.rows
        if rows.contains(where: { $0.count > 3 }) { lines } else { drawing(rows) }
    }

    /// Too wide for the panel: the same arrows, one under the other.
    private var lines: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(recap.links.enumerated()), id: \.offset) { _, l in
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: "\(l.from) → \(l.to)").font(.callout)
                    if !l.label.isEmpty { Text(verbatim: l.label).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private func beside(_ l: Recap.Link, _ row: [String: Int]) -> Bool { row[l.to] != (row[l.from] ?? 0) + 1 }

    private func drawing(_ rows: [[String]]) -> some View {
        let row = Dictionary(uniqueKeysWithValues: rows.enumerated().flatMap { i, r in r.map { ($0, i) } })
        let aside = recap.links.filter { beside($0, row) }
        return VStack(spacing: 36) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                HStack(spacing: 10) { ForEach(r, id: \.self) { box($0) } }.frame(maxWidth: .infinity)
            }
        }
        .padding(.trailing, Double(aside.count) * Self.lane)
        .backgroundPreferenceValue(Boxes.self) { found in
            GeometryReader { g in
                let at = found.mapValues { g[$0] }
                ForEach(Array(recap.links.enumerated()), id: \.offset) { _, l in
                    if let a = at[l.from], let b = at[l.to] {
                        if let n = aside.firstIndex(of: l) {
                            sideArrow(a, b, x: g.size.width - Double(aside.count - 1 - n) * Self.lane - 6, label: l.label)
                        } else {
                            let fans = recap.links.count { $0.from == l.from && !beside($0, row) } > 1, joins = recap.links.count { $0.to == l.to && !beside($0, row) } > 1
                            arrow(a, b, label: l.label, at: fans && !joins ? 0.6 : joins && !fans ? 0.34 : 0.46)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Drawing"))
        .accessibilityValue(Text(verbatim: recap.links.map { "\($0.from) → \($0.to)" + ($0.label.isEmpty ? "" : ", \($0.label)") }.joined(separator: ". ")))
    }

    private func box(_ name: String) -> some View {
        let isFile = files.contains { name.localizedCaseInsensitiveContains($0) }
        return Text(verbatim: name).font(.callout).multilineTextAlignment(.center).lineLimit(3)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(isFile ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(isFile ? Color.accentColor.opacity(0.5) : Color.primary.opacity(0.16)) }
            .anchorPreference(key: Boxes.self, value: .bounds) { [name: $0] }
    }

    private func label(_ s: String) -> some View {
        Text(verbatim: s).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            .padding(.horizontal, 4).background(Color(nsColor: .textBackgroundColor))
    }

    @ViewBuilder private func arrow(_ a: CGRect, _ b: CGRect, label s: String, at t: Double) -> some View {
        let from = CGPoint(x: a.midX, y: a.maxY), to = CGPoint(x: b.midX, y: b.minY - 1)
        Arrow(points: [from, to]).stroke(Color.secondary.opacity(0.7), style: .init(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        if !s.isEmpty { label(s).position(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t) }
    }

    @ViewBuilder private func sideArrow(_ a: CGRect, _ b: CGRect, x: Double, label s: String) -> some View {
        // Side by side with the box it leaves or reaches, a little apart from the arrows of the other lanes.
        Arrow(points: [CGPoint(x: a.maxX, y: a.midY), CGPoint(x: x, y: a.midY), CGPoint(x: x, y: b.midY), CGPoint(x: b.maxX + 1, y: b.midY)])
            .stroke(Color.secondary.opacity(0.7), style: .init(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        if !s.isEmpty {
            label(s).frame(maxWidth: max(abs(b.midY - a.midY) - 8, 20)).fixedSize(horizontal: false, vertical: true).rotationEffect(.degrees(90)).position(x: x, y: (a.midY + b.midY) / 2)
        }
    }
}

private struct Arrow: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard points.count > 1, let end = points.last else { return p }
        p.addLines(points)
        let before = points[points.count - 2], angle = atan2(end.y - before.y, end.x - before.x)
        for turn in [-0.5, 0.5] {
            p.move(to: end)
            p.addLine(to: CGPoint(x: end.x - 6 * cos(angle + turn), y: end.y - 6 * sin(angle + turn)))
        }
        return p
    }
}
