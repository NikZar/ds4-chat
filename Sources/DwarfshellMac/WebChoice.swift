import DS4Link
import DwarfshellCore
import SwiftUI

extension WebMode {
    var title: LocalizedStringResource {
        switch self {
        case .chosen: "Only chosen sites"
        case .read: "Reads the whole web"
        case .open: "Open web, not safe"
        }
    }
    var detail: LocalizedStringResource {
        switch self {
        case .chosen: "Reads the sites you allow. Asks you for every new site and before sending data."
        case .read: "Reads any public site without asking. Still asks before sending data, and stops reads with too long an address."
        case .open: "Reads any public site and sends data to it without asking. The project's files can leave without you noticing."
        }
    }
    var jelly: Jelly {
        switch self {
        case .chosen: .guardrails
        case .read: .globe
        case .open: .warning
        }
    }
}

/// How far one project reaches into the web. The guardian keeps the choice, so
/// nothing is shown until it has answered.
struct WebMenu: View {
    @Environment(AppModel.self) private var model
    let project: String
    var short = false
    @State private var isOpen = false
    @State private var explains = false
    @State private var warns = false

    var body: some View {
        let ready = model.setup.state(project) == .ready
        Group {
            if ready, !model.isLight(project), let mode = model.webModes[project] {
                Button { isOpen.toggle() } label: {
                    // The unsafe one keeps its colour: it must not be forgotten.
                    if short { Image(jelly: mode.jelly, plain: mode != .open) }
                    else { Label(mode.title, jelly: mode.jelly, plain: mode != .open).labelStyle(.titleAndIcon) }
                }
                .fixedSize().accessibilityLabel(Text(mode.title))
                .help("How far the project reaches into the web")
                .popover(isPresented: $isOpen, arrowEdge: .top) {
                    WebChoice(mode: mode) { m in
                        isOpen = false
                        if m == .open, mode != .open { warns = true } else { set(m) }
                    } explain: { isOpen = false; explains = true }
                }
            } else {
                Color.clear.frame(width: 0, height: 0)
            }
        }
        .task(id: [project, "\(ready)"]) { if ready { await model.readWebMode(project) } }
        .sheet(isPresented: $explains) { AutonomyGuide(limit: model.commandsPerRequest) }
        .alert("Open the whole web to this project?", isPresented: $warns) {
            Button("Open the web", role: .destructive) { set(.open) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The agent will be able to send anything it finds in the project to any site, without asking. A page it reads could trick it into doing so. Use it only for projects without private data.")
        }
    }

    private func set(_ m: WebMode) { Task { await model.setWebMode(m, project) } }
}

struct WebChoice: View {
    let mode: WebMode
    let choose: (WebMode) -> Void
    let explain: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(WebMode.allCases, id: \.self) { m in
                ChoiceRow(title: m.title, detail: m.detail, jelly: m.jelly, isChosen: m == mode) { choose(m) }
            }
            Divider().padding(.vertical, 4)
            ChoiceFooter(text: "In every case the Mac and your local network stay out of reach, and the app records every access.", explain: explain)
        }
        .padding(8).frame(width: 360)
    }
}
