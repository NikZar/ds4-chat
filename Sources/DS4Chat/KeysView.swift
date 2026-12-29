import DS4ChatCore
import SwiftUI

/// Keys that the agent uses without seeing them.
struct KeysView: View {
    @Environment(AppModel.self) private var model
    let project: String
    @State private var name = ""
    @State private var host = ""
    @State private var value = ""
    @State private var problem: String?

    var body: some View {
        let keys = model.settings(project).keys
        VStack(alignment: .leading, spacing: 12) {
            Text("L'agente trova una variabile d'ambiente con un segnaposto. La chiave vera viene aggiunta fuori dal progetto, solo verso il suo sito. Può comunque usarla per tutto ciò che la chiave permette: creane una con pochi permessi.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List(keys) { k in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: k.name).font(.system(.body, design: .monospaced))
                        Text("solo per \(k.host)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Elimina \(k.name)", jelly: .trash, plain: true) { remove(k) }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            .overlay { if keys.isEmpty { ContentUnavailableView("Nessuna chiave", jelly: .key) } }
            Grid(alignment: .leading, verticalSpacing: 8) {
                GridRow { Text("Nome"); TextField("FIGMA_TOKEN", text: $name) }
                GridRow { Text("Sito"); TextField("api.figma.com", text: $host) }
                GridRow { Text("Chiave"); SecureField("Resta nel Portachiavi del Mac", text: $value) }
            }
            if let problem { Label(problem, jelly: .warning).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Text("Il sito va consentito a parte, quando l'app lo chiede.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Aggiungi") { add() }.disabled(name.isEmpty || host.isEmpty || value.isEmpty)
            }
        }
    }

    private func add() {
        let n = name.trimmingCharacters(in: .whitespaces).uppercased(), v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ProjectKey.isValidName(n) else { problem = String(localized: "Il nome usa lettere maiuscole, cifre e _, e non può essere uno di quelli del sistema"); return }
        guard let h = Site.host(from: host) else { problem = String(localized: "Scrivi il sito come api.esempio.com"); return }
        guard ProjectKey.isValidValue(v) else { problem = String(localized: "La chiave deve avere almeno 8 caratteri, senza spazi né lettere accentate"); return }
        do {
            try model.setKey(ProjectKey(name: n, host: h), value: v, project: project)
            name = ""; host = ""; value = ""; problem = nil
        } catch { problem = error.localizedDescription }
    }

    private func remove(_ k: ProjectKey) {
        do { try model.removeKey(k, project: project); problem = nil } catch { problem = error.localizedDescription }
    }
}
