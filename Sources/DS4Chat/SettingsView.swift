import DS4ChatCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var language = AppLanguage.chosen

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Aspetto") {
                Picker("Tema", selection: $model.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker(selection: $language) {
                    Text("Come il Mac (\(AppLanguage.name(AppLanguage.ofTheMac)))").tag(String?.none)
                    Divider()
                    ForEach(AppLanguage.all, id: \.self) { Text(verbatim: AppLanguage.name($0)).tag(String?.some($0)) }
                } label: {
                    Text("Lingua")
                    Text("Date e numeri seguono la regione del Mac.")
                }
                .onChange(of: language) { _, l in AppLanguage.chosen = l }
                if (language ?? AppLanguage.ofTheMac) != AppLanguage.running {
                    HStack {
                        Text("La lingua cambia alla prossima apertura.").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Riapri adesso") { AppLanguage.restart() }.disabled(model.engine.activity != .idle)
                    }
                }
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
                        (model.folder.isEmpty ? Text("Non scelta") : Text(verbatim: model.folder)).lineLimit(1).truncationMode(.middle)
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
