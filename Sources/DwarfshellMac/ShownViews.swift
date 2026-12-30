import Charts
import DwarfshellCore
import SwiftUI

/// One thing a reply asked the app to draw. The model chose what and where, perhaps led by
/// something it read: nothing here does more than show a part of the project or write in the
/// message box, and none looks like a question of the app.
struct ShownPart: View {
    let part: ReplyPart
    let project: String?
    /// The choices of an older reply answer a question that has passed.
    let answers: Bool
    /// A plan that a later one has replaced is not shown; the one the agent is working on moves.
    var plan: (shows: Bool, moves: Bool) = (true, false)

    var body: some View {
        switch part {
        case .text: EmptyView()
        case .link(let url, let title): ShownLink(url: url, title: title)
        case .chart(let title, let kind, let unit, let points): ShownChart(title: title, kind: kind, unit: unit, points: points)
        case .plan(let title, let steps): if plan.shows { ShownPlan(title: title, steps: steps, moves: plan.moves) }
        case .note(let kind, let text): ShownNote(kind: kind, text: text)
        case .choices(let all): if answers { ShownChoices(all: all) }
        case .image(let path, let caption): if let project { ShownImage(project: project, path: path, caption: caption) } else { unavailable(path) }
        case .file(let path): if let project { ShownFile(project: project, path: path) } else { unavailable(path) }
        case .program(let name): if let project { ShownProgram(project: project, name: name) } else { unavailable(name) }
        }
    }

    /// A chat without a project has no files to show.
    private func unavailable(_ name: String) -> some View {
        Label { Text(verbatim: name) } icon: { Image(jelly: .file, plain: true, size: 14) }.font(.callout).foregroundStyle(.secondary)
    }
}

/// The frame of every card: the same for all, and unlike the app's own notices.
private struct CardFrame: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, 12).padding(.vertical, 9)
            .background(.primary.opacity(0.045), in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
    }
}

private struct ShownPlan: View {
    let title: String
    let steps: [ReplyPart.PlanStep]
    let moves: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !title.isEmpty { Text(verbatim: title).fixedSize(horizontal: false, vertical: true).padding(.bottom, 2) }
            ForEach(Array(steps.enumerated()), id: \.offset) { _, s in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    mark(s.state).frame(width: 16, height: 16).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    Text(verbatim: s.text).foregroundStyle(s.state == .doing ? .primary : .secondary).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine).accessibilityValue(label(s.state))
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(.primary.opacity(0.03), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
    }

    private func label(_ s: ReplyPart.PlanStep.State) -> Text {
        switch s {
        case .done: Text("Done")
        case .doing: Text("In progress")
        case .todo: Text("To do")
        }
    }

    @ViewBuilder private func mark(_ s: ReplyPart.PlanStep.State) -> some View {
        switch s {
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary)
        case .doing:
            if moves { ProgressView().controlSize(.small).scaleEffect(0.8) }
            else { Circle().trim(from: 0.1, to: 0.8).stroke(.primary, style: .init(lineWidth: 1.6, lineCap: .round)).rotationEffect(.degrees(-60)).padding(2) }
        case .todo: Circle().strokeBorder(.tertiary, style: .init(lineWidth: 1.4, dash: [2.6, 2.6])).padding(1)
        }
    }
}

/// The model wrote the title, and may have been led to: the site and the whole address are always there to read.
private struct ShownLink: View {
    let url: URL
    let title: String

    var body: some View {
        let site = url.host(percentEncoded: true) ?? url.absoluteString
        Button { NSWorkspace.shared.open(url) } label: {
            HStack(spacing: 10) {
                Image(jelly: .globe, size: 22)
                VStack(alignment: .leading, spacing: 2) {
                    if !title.isEmpty { Text(verbatim: title).fontWeight(.medium).lineLimit(2).multilineTextAlignment(.leading) }
                    Text(verbatim: site).fontWeight(title.isEmpty ? .medium : .regular).lineLimit(1).truncationMode(.head)
                    Text(verbatim: url.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Text("Open in your browser").font(.callout).foregroundStyle(.secondary)
            }
            .modifier(CardFrame()).contentShape(.rect)
        }
        .buttonStyle(.plain).frame(maxWidth: 520, alignment: .leading)
        .help(Text(verbatim: url.absoluteString))
    }
}

private struct ShownChart: View {
    let title: String
    let kind: ReplyPart.ChartKind
    let unit: String
    let points: [ReplyPart.ChartPoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(verbatim: title).fontWeight(.medium).fixedSize(horizontal: false, vertical: true) }
            Chart(Array(points.enumerated()), id: \.offset) { _, p in
                if kind == .bar {
                    BarMark(x: .value("Label", p.label), y: .value("Value", p.value)).foregroundStyle(Color.iconModel).cornerRadius(3)
                } else {
                    LineMark(x: .value("Label", p.label), y: .value("Value", p.value)).foregroundStyle(Color.iconModel)
                    PointMark(x: .value("Label", p.label), y: .value("Value", p.value)).foregroundStyle(Color.iconModel)
                }
            }
            // In the order they were written, not in that of the alphabet.
            .chartXScale(domain: points.map(\.label))
            .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text(verbatim: number(n)) } } } }
            .frame(height: 190)
            .accessibilityElement().accessibilityLabel(title.isEmpty ? Text("Chart from the agent") : Text(verbatim: title))
            .accessibilityValue(Text(verbatim: points.map { "\($0.label): \(number($0.value))" }.joined(separator: ", ")))
            Text("Chart from the agent").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: 520, alignment: .leading)
        .modifier(CardFrame())
    }

    private func number(_ n: Double) -> String { n.formatted(.number.precision(.fractionLength(0...2))) + (unit.isEmpty ? "" : " " + unit) }
}

private struct ShownNote: View {
    let kind: ReplyPart.NoteKind
    let text: String

    private var color: Color { kind == .warning ? .iconWaiting : kind == .done ? .iconUnread : .iconModel }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(jelly: kind == .warning ? .circleAlert : kind == .done ? .check : .lightbulb, size: 18).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("Note from the agent").font(.caption).foregroundStyle(.secondary)
                Text(verbatim: text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 4).padding(.horizontal, 12).padding(.vertical, 9)
        .background(.primary.opacity(0.045))
        .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 4) }
        .clipShape(.rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
        .accessibilityElement(children: .combine)
    }
}

private struct ShownChoices: View {
    @Environment(AppModel.self) private var model
    let all: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("The agent suggests. A click writes it in the message box, and you send it.").font(.caption).foregroundStyle(.secondary)
            ForEach(all, id: \.self) { c in
                // The whole message is on the button: what is sent is what was read.
                Button { model.propose(c) } label: { Text(verbatim: c).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }
                    .buttonStyle(.bordered).controlSize(.large)
            }
        }
    }
}

private struct ShownFile: View {
    @Environment(AppModel.self) private var model
    let project: String
    let path: String

    var body: some View {
        let name = path.split(separator: "/").last.map(String.init) ?? path, folder = path.dropLast(name.count).dropLast()
        Button { model.reveal(path, in: project) } label: {
            HStack(spacing: 10) {
                Image(jelly: .file, size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    (folder.isEmpty ? Text("In the project") : Text(verbatim: String(folder))).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                }
                Spacer(minLength: 8)
                Text("Show in Files").font(.callout).foregroundStyle(.secondary)
            }
            .modifier(CardFrame()).contentShape(.rect)
        }
        .buttonStyle(.plain).frame(maxWidth: 460, alignment: .leading)
        .help(Text(verbatim: path))
    }
}

private struct ShownProgram: View {
    @Environment(AppModel.self) private var model
    let project: String
    let name: String

    var body: some View {
        let session = model.program(name, in: project), isOn = session?.isOn == true
        Button {
            guard let session else { return }
            if session.isBrowser, isOn { model.show(.browser) } else { model.show(.programs, program: session.id) }
        } label: {
            HStack(spacing: 10) {
                Image(jelly: session?.isBrowser == true ? .globe : .terminal, size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: name).fontWeight(.medium).lineLimit(1)
                    Text(isOn ? "Running now" : "Not running now").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if session != nil { Text(session?.isBrowser == true && isOn ? "Show the browser" : "Show the program").font(.callout).foregroundStyle(.secondary) }
            }
            .modifier(CardFrame()).contentShape(.rect)
        }
        .buttonStyle(.plain).frame(maxWidth: 460, alignment: .leading).disabled(session == nil)
    }
}

private struct ShownImage: View {
    @Environment(AppModel.self) private var model
    let project: String
    let path: String
    let caption: String
    @State private var image: CGImage?
    @State private var isRead = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let image {
                // Never larger than it is, nor than a part of the chat.
                Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                    .frame(maxWidth: min(560, Double(image.width)), maxHeight: min(420, Double(image.height)), alignment: .leading)
                    .clipShape(.rect(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
                    .accessibilityElement().accessibilityLabel(caption.isEmpty ? Text("Picture from the project: \(path)") : Text(verbatim: caption))
            } else if isRead {
                Label("This picture cannot be shown here. Only PNG files of the project, up to 2000 points a side.", jelly: .image).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else { ProgressView().controlSize(.small).frame(height: 60) }
            HStack(spacing: 8) {
                if !caption.isEmpty { Text(verbatim: caption).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
                Button { model.reveal(path, in: project) } label: { Text(verbatim: path).lineLimit(1).truncationMode(.middle) }
                    .buttonStyle(.link).font(.caption).help("Show in Files")
            }
        }
        .task(id: path) { await read() }
        // Again when the agent has finished: it may have drawn it anew.
        .onChange(of: model.engine.activity == .idle) { _, idle in if idle { Task { await read() } } }
    }

    private func read() async {
        if image == nil { image = model.knownPicture(path, in: project)?.cgImage }
        image = await model.picture(path, in: project)?.cgImage
        isRead = true
    }
}
