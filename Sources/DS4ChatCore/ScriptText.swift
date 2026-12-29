import Foundation

/// The scripts in the VM speak Italian. Here is what they can say to the user;
/// anything else, such as an error of a program, is shown as it is.
public enum ScriptText {
    public static func shown(_ s: String) -> String {
        switch s {
        // copie.py
        case "nome non valido": String(localized: "nome non valido")
        case "il progetto supera 1 GB": String(localized: "il progetto supera 1 GB")
        case "il progetto ha troppi file": String(localized: "il progetto ha troppi file")
        case "questa copia non c'è più": String(localized: "questa copia non c'è più")
        case "non riesco a leggere i file": String(localized: "non riesco a leggere i file")
        case "nella VM resta poco spazio": String(localized: "nella VM resta poco spazio")
        case "la copia non è riuscita": String(localized: "la copia non è riuscita")
        case "il ripristino non è riuscito": String(localized: "il ripristino non è riuscito")
        // guardiano.py
        case "indirizzo non pubblico": String(localized: "indirizzo non pubblico")
        case "porta non consentita": String(localized: "porta non consentita")
        case "nomi del sito diversi": String(localized: "nomi del sito diversi")
        case "richiesta non consentita": String(localized: "richiesta non consentita")
        case "lettura con dati da inviare": String(localized: "lettura con dati da inviare")
        case "indirizzo troppo lungo per una lettura": String(localized: "indirizzo troppo lungo per una lettura")
        case "negato": String(localized: "negato")
        case "nessuna risposta": String(localized: "nessuna risposta")
        case "troppe domande": String(localized: "troppe domande")
        // prepara-*.sh
        case "Controllo l'isolamento": String(localized: "Controllo l'isolamento")
        case "Installo LXD": String(localized: "Installo LXD")
        case "Installo Workshop": String(localized: "Installo Workshop")
        case "Installo il controllo dei siti": String(localized: "Installo il controllo dei siti")
        case "Il workshop non risponde": String(localized: "Il workshop non risponde")
        case "Il controllo dei siti non si avvia": String(localized: "Il controllo dei siti non si avvia")
        case "La cartella esiste già ma il suo workshop no: va controllata a mano": String(localized: "La cartella esiste già ma il suo workshop no: va controllata a mano")
        case "Isolamento della rete non attivo: esegui prepara-vm.sh": String(localized: "Le regole che isolano la rete non sono attive")
        default: withName(s)
        }
    }

    private static func withName(_ s: String) -> String {
        if s.hasPrefix("Creo la macchina virtuale ") { return String(localized: "Creo la macchina virtuale (solo la prima volta, può richiedere alcuni minuti)") }
        if s.hasPrefix("Accendo la macchina virtuale ") { return String(localized: "Accendo la macchina virtuale") }
        if s.hasPrefix("La VM "), s.hasSuffix(" può leggere cartelle del Mac: non la uso") { return String(localized: "La macchina virtuale può leggere cartelle del Mac: non la uso") }
        for (start, of) in named where s.hasPrefix(start) { return of(String(s.dropFirst(start.count))) }
        return s
    }

    private static let named: [(String, @Sendable (String) -> String)] = [
        ("Preparo il workshop del progetto ", { String(localized: "Preparo il workshop del progetto \($0)") }),
        ("Il workshop è in uno stato inatteso: ", { String(localized: "Il workshop è in uno stato inatteso: \($0)") }),
        ("Il workshop non è pronto: ", { String(localized: "Il workshop non è pronto: \($0)") }),
    ]
}
