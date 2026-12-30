import DwarfshellCore
import SwiftUI

/// The programs of a project that stay on: what they write, and a way to end them.
/// Only to look at: nothing typed here reaches a program.
struct SessionsView: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State var selected: String?

    var body: some View {
        let newest = model.engine.sessions.of(project).reversed(), all = newest.filter(\.isOn) + newest.filter { !$0.isOn }, shown = all.first { $0.id == selected } ?? all.first { $0.isOn && $0.isBrowser } ?? all.first { $0.isOn } ?? all.first
        VStack(alignment: .leading, spacing: 12) {
            if shown?.isBrowser != true || shown?.isOn != true { Text("Running programs: the agent leaves them on between one request and the next, such as the preview of a site. They end when you stop them, when Dwarfshell closes, or after two hours without activity.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if let shown {
                if all.count > 1 {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) { ForEach(all) { s in SessionChip(session: s, isSelected: s.id == shown.id) { selected = s.id } } }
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
            if !model.isLight(project) { BrowserRow(project: project) }
        }
        // Here and not in the row, which shows nothing until this has answered.
        .task(id: model.setup.state(project)) { if !model.isLight(project) { await model.browser.refresh(project) } }
    }
}

/// Adds the browser that the agent uses to see the project's site. Once it is there, says how to see it.
private struct BrowserRow: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        let state = model.browser.state(project)
        Group {
            switch state {
            case .unknown: EmptyView()
            case .ready:
                // The agent turns it on, and until then there is nothing to see.
                if !model.engine.sessions.on(project).contains(where: \.isBrowser) {
                    Label("The browser is ready, but off. Ask the agent in the chat to try the site: the page appears here.", jelly: .globe)
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.04), in: .rect(cornerRadius: 10))
                }
            case .missing, .old, .failed, .adding:
                HStack(alignment: .top, spacing: 12) {
                    Image(jelly: .globe, size: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("A browser for the agent").fontWeight(.medium)
                        Text("The agent opens the site it is making, reads it and tries it, and here you see what it sees. It can open pages of the Internet too, but the app asks you for every new site. It stays in the isolated environment.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if case .failed(let why) = state { Label(why, jelly: .warning).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                        if case .adding(let step) = state {
                            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(verbatim: step).font(.callout) }
                        } else {
                            BrowserSize()
                        }
                    }
                    Spacer(minLength: 0)
                    if !model.browser.isAdding(project) {
                        Button(state == .old ? "Update the browser" : "Add the browser") { model.browser.add(to: project) }
                            .disabled(model.browser.isAdding || model.setup.isPreparing || model.engine.sessions.on(project).contains(where: \.isBrowser))
                    }
                }
                .padding(12).background(.primary.opacity(0.04), in: .rect(cornerRadius: 10))
            }
        }
    }
}

/// The latest picture of the agent's browser. A picture, not a page: a click does nothing.
private struct BrowserMirror: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var picture: BrowserPicture?
    @State private var image: CGImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("What the agent sees").font(.caption.weight(.medium))
                if let a = picture?.address, !a.isEmpty { Text(verbatim: a).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            }
            ZStack {
                if let image, picture?.address.isEmpty == false {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                        .allowsHitTesting(false).accessibilityElement().accessibilityLabel(Text("The page the agent sees, as a picture"))
                } else { Text("No page is open yet.").font(.callout).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).padding(6)
            .background(.background.secondary, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
        }
        .task {
            while !Task.isCancelled {
                if let new = await model.workshop.browserPicture(in: project), new != picture { image = new.image.cgImage; picture = new }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

extension PlainPNG {
    var cgImage: CGImage? {
        guard let p = CGDataProvider(data: pixels as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) { SessionDot(isOn: session.isOn); Text(verbatim: session.name).font(.headline).lineLimit(1) }
                    if !session.isBrowser { Text(verbatim: Workshop.visible(session.command)).font(.system(.callout, design: .monospaced)).lineLimit(2).textSelection(.enabled).help(Text(verbatim: Workshop.visible(session.command))) }
                    status.font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if session.isOn {
                    if let u = address { Button("Open in the browser") { NSWorkspace.shared.open(u) }.help(Text(verbatim: u.absoluteString)) }
                    Button("Stop", jelly: .stop) { stop() }.disabled(isStopping)
                }
            }
            if failed { Label("There is no confirmation that it stopped: try again.", jelly: .warning).font(.callout).foregroundStyle(.orange) }
            if session.isBrowser, session.isOn { BrowserMirror(project: session.project) }
            ScrollView {
                Text(verbatim: text.isEmpty ? String(localized: "It has not written anything yet.") : text)
                    .font(.system(.caption, design: .monospaced)).foregroundStyle(text.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            // The latest lines, but a short text begins at the top.
            .defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment)
            .frame(maxHeight: session.isBrowser && session.isOn ? 60 : .infinity)
            .background(.background.secondary, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            .accessibilityLabel(Text("What the program has written"))
        }
        .task {
            while !Task.isCancelled {
                let sessions = model.engine.sessions, n = sessions.written(session.id)
                if n != seen { seen = n; text = Workshop.visible(String(sessions.output(session.id).suffix(20_000))) }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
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
