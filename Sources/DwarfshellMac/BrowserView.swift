import DwarfshellCore
import SwiftUI

/// What the agent sees in its browser, in the panel or in a window of its own. Only to look at.
struct BrowserView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    let project: String

    var body: some View {
        let on = model.engine.sessions.on(project).first(where: \.isBrowser)
        VStack(alignment: .leading, spacing: 12) {
            if model.detachedBrowsers.contains(project) {
                ContentUnavailableView { Label("The browser is in its own window", jelly: .globe, size: 44) } actions: {
                    Button("Show the window") { openWindow(id: BrowserWindow.id, value: project) }
                    Button("Bring it back here") { dismissWindow(id: BrowserWindow.id, value: project) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let on {
                BrowserMirror(project: project)
                HStack {
                    Button("Open in a window") { openWindow(id: BrowserWindow.id, value: project) }
                    Spacer()
                    StopBrowser(session: on)
                }
            }
            if !model.detachedBrowsers.contains(project) {
                if on == nil, ![.ready, .unknown].contains(model.setup.state(project)) { EnvironmentCard(project: project) }
                else if on == nil, model.browser.state(project) == .unknown { ProgressView().controlSize(.small).frame(maxWidth: .infinity) }
                else { BrowserRow(project: project) }
            }
        }
        // Here and not in the row, which shows nothing until this has answered.
        .task(id: model.setup.state(project)) { await model.browser.refresh(project) }
    }
}

/// The same picture, as large as the user likes. Closing the window brings it back to the panel.
struct BrowserWindow: View {
    static let id = "agent-browser"
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    let project: String

    var body: some View {
        let on = model.engine.sessions.on(project).first(where: \.isBrowser)
        VStack(alignment: .leading, spacing: 10) {
            if let on {
                BrowserMirror(project: project)
                HStack {
                    Button("Bring it back to the panel") { model.show(.browser); dismissWindow(id: Self.id, value: project) }
                    Spacer()
                    StopBrowser(session: on)
                }
            } else {
                ContentUnavailableView("The browser is off", jelly: .globe, description: Text("When the agent turns it on again, the page appears here."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(14).frame(minWidth: 420, minHeight: 360).tint(.iconModel)
        .navigationTitle(Text("The agent's browser: \(model.title(project))"))
        .onAppear { model.detachedBrowsers.insert(project) }
        .onDisappear { model.detachedBrowsers.remove(project) }
        .onChange(of: model.projects.contains(project)) { _, isThere in if !isThere { dismissWindow(id: Self.id, value: project) } }
    }
}

private struct StopBrowser: View {
    @Environment(AppModel.self) private var model
    let session: Sessions.Session
    @State private var isStopping = false
    @State private var failed = false

    var body: some View {
        if failed { Label("There is no confirmation that it stopped: try again.", jelly: .warning).font(.callout).foregroundStyle(.orange) }
        Button("Stop", jelly: .stop) {
            isStopping = true
            Task { failed = await !model.engine.sessions.stop(session.id); isStopping = false }
        }
        .disabled(isStopping)
    }
}

/// Adds the browser that the agent uses to see the project's site. Once it is there, says how to see it.
private struct BrowserRow: View {
    @Environment(AppModel.self) private var model
    let project: String

    var body: some View {
        let state = model.browser.state(project), isOn = model.engine.sessions.on(project).contains(where: \.isBrowser)
        Group {
            switch state {
            case .unknown: EmptyView()
            case .ready:
                // The agent turns it on, and until then there is nothing to see.
                if !isOn {
                    Label("The browser is ready, but off. Ask the agent in the chat to try the site: the page appears here.", jelly: .globe)
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.04), in: .rect(cornerRadius: 10))
                }
            case .missing, .old, .failed, .adding:
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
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
                    if !model.browser.isAdding(project) {
                        Button(state == .old ? "Update the browser" : "Add the browser") { model.browser.add(to: project) }
                            .disabled(model.browser.isAdding || model.setup.isPreparing || isOn)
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
                if let a = picture?.address, !a.isEmpty { Text(verbatim: a).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            }
            ZStack {
                if let image, picture?.address.isEmpty == false {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                        .allowsHitTesting(false).accessibilityElement().accessibilityLabel(Text("The page the agent sees, as a picture"))
                } else { Text("No page is open yet.").font(.callout).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, minHeight: 120).padding(6)
            .background(.background.secondary, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            Spacer(minLength: 0)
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
