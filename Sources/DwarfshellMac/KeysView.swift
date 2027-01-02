import DwarfshellCore
import SwiftUI

/// Keys that the agent uses without seeing them.
struct KeysView: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var name = ""
    @State private var host = ""
    @State private var value = ""
    @State private var header = ""
    @State private var problem: String?

    var body: some View {
        let keys = model.settings(project).keys
        VStack(alignment: .leading, spacing: 12) {
            Text("The agent finds an environment variable with a placeholder. The real key is added outside the project, only towards its own site. The agent can still use it for everything the key allows: create one with few permissions. It works where a key goes in an authentication header, as API tokens do: not in an address, nor as the password of a database.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List(keys) { k in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: k.name).font(.system(.body, design: .monospaced))
                        Text("only for \(k.host), in the header \(k.header)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Delete \(k.name)", jelly: .trash, plain: true) { remove(k) }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            .overlay { if keys.isEmpty { ContentUnavailableView("No keys", jelly: .key) } }
            Grid(alignment: .leading, verticalSpacing: 8) {
                GridRow { Text("Name"); TextField("FIGMA_TOKEN", text: $name) }
                GridRow { Text("Site"); TextField("api.figma.com", text: $host) }
                GridRow { Text("Header"); TextField(ProjectKey.usualHeader, text: $header).help("The header of a request where the site wants the key, such as Authorization or X-Api-Key. The key is put only there.") }
                GridRow { Text("Key"); SecureField("Stays in the Mac's keychain", text: $value) }
            }
            if let problem { Label(problem, jelly: .warning).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Text("The site must be allowed separately, when the app asks.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Add") { add() }.disabled(name.isEmpty || host.isEmpty || value.isEmpty)
            }
        }
    }

    private func add() {
        let n = name.trimmingCharacters(in: .whitespaces).uppercased(), v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ProjectKey.isValidName(n) else { problem = String(localized: "The name uses capital letters, digits and _, and cannot be one of the system's"); return }
        guard let h = Site.host(from: host) else { problem = String(localized: "Write the site like api.example.com"); return }
        guard ProjectKey.isValidValue(v) else { problem = String(localized: "The key must have at least 8 characters, without spaces or accented letters"); return }
        let written = header.trimmingCharacters(in: .whitespaces), w = written.isEmpty ? ProjectKey.usualHeader : written
        guard ProjectKey.isValidHeader(w) else { problem = String(localized: "Write the header like Authorization or X-Api-Key"); return }
        do {
            try model.setKey(ProjectKey(name: n, host: h, header: w), value: v, project: project)
            name = ""; host = ""; value = ""; header = ""; problem = nil
        } catch { problem = error.localizedDescription }
    }

    private func remove(_ k: ProjectKey) {
        do { try model.removeKey(k, project: project); problem = nil } catch { problem = error.localizedDescription }
    }
}
