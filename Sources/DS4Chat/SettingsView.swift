import DS4ChatCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Aspetto") {
                Picker("Tema", selection: $model.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                Picker(selection: $model.newConfirmsEverything) {
                    Text("Ai confini").tag(false)
                    Text("Ogni comando").tag(true)
                } label: {
                    Text("Conferme")
                    Text(model.newConfirmsEverything ? "Ogni comando aspetta il tuo sì." : "Chiede solo per siti nuovi e invii.")
                }
                Toggle(isOn: $model.newAllowsPackages) {
                    Text("Consenti i siti dei pacchetti")
                    Text("Sola lettura da Ubuntu, Python e JavaScript, per installare programmi. Se spento, chiede anche per questi.")
                }
            } header: { Text("Isolamento dei nuovi progetti") } footer: {
                Text("I progetti che hai già non cambiano: le conferme si scelgono sotto il messaggio, i siti nella scheda del progetto.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Isolamento di tutti i progetti") {
                Picker(selection: $model.commandsPerRequest) {
                    ForEach([10, 25, 50], id: \.self) { Text("\($0) comandi").tag($0) }
                } label: {
                    Text("Fermati e chiedi dopo")
                    Text("Vale per una singola richiesta, anche se i comandi girano da soli.")
                }
            }
            Section {
                LabeledContent("Cartella di ds4") {
                    HStack {
                        Text(model.folder.isEmpty ? "Non scelta" : model.folder).lineLimit(1).truncationMode(.middle)
                        Button("Scegli…") { model.chooseFolder() }
                    }
                }
                Picker("Contesto", selection: $model.context) {
                    ForEach([8192, 16_384, 32_768, 65_536], id: \.self) { Text("\($0) token").tag($0) }
                }
                Toggle("Generazione accelerata (MTP)", isOn: $model.mtp)
                HStack {
                    Text("Contesto e MTP cambiano al riavvio del modello. Un contesto più grande usa più memoria.")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Riavvia il modello") { model.restart() }
                }
            } header: { Text("Modello") }
        }
        .formStyle(.grouped)
        .frame(width: 540).fixedSize(horizontal: false, vertical: true)
    }
}
