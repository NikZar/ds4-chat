import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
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
        }
        .formStyle(.grouped)
        .frame(width: 520)
    }
}
