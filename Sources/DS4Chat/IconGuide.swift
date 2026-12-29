import DS4ChatCore
import SwiftUI

struct IconGuideButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button("Cosa dice l'icona") { openWindow(id: IconGuide.window) } }
}

/// The same drawing as in the Dock, moving as it does there.
struct LiveIcon: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    let state: IconState

    var body: some View {
        let pose = IconPose(state), rests = still || !pose.moves
        TimelineView(.animation(minimumInterval: 1 / 12, paused: rests)) { t in
            Canvas { c, size in
                c.withCGContext {
                    IconArt.draw(rests ? pose.still : pose, time: rests ? 0 : t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600),
                                 dark: scheme == .dark, size: size.width, in: $0)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// What the icon says, and where its colours come from.
struct IconGuide: View {
    static let window = "icon-guide"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Cosa dice l'icona").font(.largeTitle.bold())
                    Text("Il fuoco racconta il motore. Il monolite parla a te.").font(.title3).foregroundStyle(.secondary)
                }
                section("Il fuoco", "Quello interno si accende quando il modello è in memoria, quello esterno quando sta scrivendo.") {
                    StateRow(.init(fire: .off), "Spento", "Il modello non è in memoria, o non è riuscito ad avviarsi. È anche l'icona ad app chiusa.")
                    StateRow(.init(fire: .loading), "Carica", "Il modello sta entrando in memoria. Il fuoco interno si scalda dal rosso all'arancione e resta lì finché non è pronto.")
                    StateRow(.init(fire: .ready), "Pronto", "Il modello è in memoria e aspetta un messaggio. Tutto fermo.")
                    StateRow(.init(fire: .inference), "Inferenza", "Il modello legge, ragiona o risponde. Si accende anche il fuoco esterno, blu.")
                    StateRow(.init(fire: .command), "Comando", "L'agente lavora nel progetto, ma il modello non sta scrivendo. Si muove solo il fuoco interno.")
                }
                section("Il monolite", "Si illumina, con il riflesso a terra, solo quando c'è qualcosa per te.") {
                    StateRow(.init(fire: .ready, light: .unread), "Ha finito", "C'è una risposta che non hai ancora letto. La luce verde resta ferma finché non apri quella chat, segnata con un punto verde nella barra laterale.")
                    StateRow(.init(fire: .ready, light: .waiting), "Aspetta te", "L'agente è fermo finché non rispondi a una sua domanda. La luce arancione respira piano per due minuti, poi resta accesa. Ha la precedenza sul verde.")
                    StateRow(.init(fire: .inference, light: .unread), "Insieme", "Fuoco e monolite sono indipendenti: qui una chat ha finito mentre il modello lavora su un'altra.")
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text("La stella nana").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("Il motore si chiama Dwarf Star, stella nana. L'icona prende ispirazione dalle **nane bianche**: ciò che resta di una stella come il Sole quando ha finito il combustibile. Hanno una massa simile a quella del Sole in un volume simile a quello della Terra. Non bruciano più nulla: brillano per il calore rimasto, e in miliardi di anni si raffreddano.")
                    Text("Raffreddandosi cambiano colore, perché il colore di un corpo caldo dipende dalla sua temperatura. L'icona usa questa scala come un termometro.")
                    TemperatureScale()
                    Text("La sequenza, al contrario").font(.headline).padding(.top, 6).accessibilityAddTraits(.isHeader)
                    Text("Una nana bianca nasce caldissima e si spegne lentamente. L'icona percorre la stessa strada all'indietro quando il motore si accende, e nel verso giusto quando si raffredda.")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Dove l'icona si prende delle libertà").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    freedom("Una nana bianca isolata non si riscalda", "Può solo raffreddarsi. Il motore invece si riaccende ogni volta che serve.")
                    freedom("Il rosso è più freddo del vero", "Le nane bianche più fredde che conosciamo, intorno ai 3.000 gradi, sono arancioni. Il rosso serve a far vedere l'inizio del caricamento.")
                    freedom("Nessuna nana nera esiste ancora", "È una previsione: servirebbero almeno un milione di miliardi di anni, e l'universo ne ha circa 14 miliardi.")
                    freedom("Il verde e la luce arancione non sono astronomia", "Nessuna stella ci appare verde. Sono segnali per te, per questo stanno sul monolite e non nel fuoco.")
                    freedom("Le stelle non hanno fiamme", "Fiamme e monolite vengono dal logo di ds4, ridisegnati da zero.")
                }
                HStack(spacing: 14) {
                    Text("Per approfondire:").foregroundStyle(.secondary)
                    Link("Nane bianche", destination: URL(string: "https://en.wikipedia.org/wiki/White_dwarf")!)
                    Link("Nane nere", destination: URL(string: "https://en.wikipedia.org/wiki/Black_dwarf")!)
                    Link("Colori delle stelle", destination: URL(string: "https://en.wikipedia.org/wiki/Stellar_classification")!)
                }
                .font(.callout)
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity)
            .textSelection(.enabled)
        }
        .frame(minWidth: 480, minHeight: 420)
    }

    private func section(_ title: LocalizedStringResource, _ text: LocalizedStringResource, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(text).foregroundStyle(.secondary)
            }
            rows()
        }
    }

    private func freedom(_ title: LocalizedStringResource, _ text: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(text).foregroundStyle(.secondary)
        }
    }
}

private struct StateRow: View {
    let state: IconState, name: LocalizedStringResource, text: LocalizedStringResource
    init(_ state: IconState, _ name: LocalizedStringResource, _ text: LocalizedStringResource) { self.state = state; self.name = name; self.text = text }

    var body: some View {
        HStack(spacing: 16) {
            LiveIcon(state: state).frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.headline)
                Text(text).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Surface temperatures of white dwarfs, next to the icon's use of them.
private struct TemperatureScale: View {
    @Environment(\.colorScheme) private var scheme
    private struct Step: Identifiable {
        let id: Int
        let heat: LocalizedStringResource
        let color: Color
        let star: LocalizedStringResource, icon: LocalizedStringResource
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }
    private let steps = [
        Step(id: 0, heat: "Oltre 30.000 °C", color: rgb(0x33, 0x9C, 0xFF), star: "Nana bianca giovane, bianco azzurra. Le più calde superano i 150.000 gradi.", icon: "Inferenza. Il blu è più carico del vero."),
        Step(id: 1, heat: "Circa 10.000 °C", color: rgb(0xDD, 0xF3, 0xFF), star: "Bianca, come dice il nome.", icon: "Il fuoco interno durante l'inferenza."),
        Step(id: 2, heat: "Circa 6.000 °C", color: rgb(0xFF, 0xE0, 0x8F), star: "Bianco caldo, vicino alla temperatura del Sole.", icon: "Pronto"),
        Step(id: 3, heat: "Circa 4.000 °C", color: rgb(0xFF, 0x8A, 0x3D), star: "Arancione: antica, tra le più fredde osservate.", icon: "Carica"),
        Step(id: 4, heat: "Fredda", color: rgb(0x16, 0x16, 0x16), star: "Nana nera: non emette più luce visibile. Per ora solo una teoria.", icon: "Spento"),
    ]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 12) {
            GridRow {
                Color.clear.frame(width: 22, height: 1)
                Text("Superficie"); Text("La stella"); Text("L'icona")
            }
            .font(.callout).foregroundStyle(.secondary)
            ForEach(steps) { s in
                GridRow {
                    Circle().fill(s.color).overlay { Circle().strokeBorder(.primary.opacity(0.25), lineWidth: 1) }.frame(width: 22, height: 22)
                    Text(s.heat).fontWeight(.medium).monospacedDigit().fixedSize()
                    Text(s.star).fixedSize(horizontal: false, vertical: true)
                    Text(s.icon).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .background(Color(white: scheme == .dark ? 0.17 : 0.95), in: .rect(cornerRadius: 12))
    }
}
