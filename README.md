# DS4 Chat

Una chat nativa per macOS che usa `ds4-server` in locale. Nessuna dipendenza esterna.

```sh
./build.sh
open "build/DS4 Chat.app"
```

L'app cerca `ds4-server` in una cartella `ds4` accanto al progetto; altrimenti
la si sceglie nelle impostazioni. Avvia il server su una porta locale libera e
lo chiude quando esce, anche dopo un crash. Può girare un solo ds4 alla volta.

## Le tecniche di ds4-agent

| Tecnica | Qui |
| --- | --- |
| Riuso del contesto | La cronologia cresce solo in coda. Nelle chat semplici il ragionamento non viene rimandato: `ds4-server` riconosce il testo visibile e continua dallo stato in memoria |
| Sessioni | Un file per chat, più la cache KV su disco del server (massimo 4 GiB) |
| Compattazione | Riassunto e ultimi scambi interi, come nell'agente. Scatta un po' prima dell'85% (al 74% con 32K) perché via HTTP il ragionamento del riassunto non ha un limite separato e va tenuto spazio anche per quello. Parte dopo la risposta, mentre l'utente legge |
| Spazio per la risposta | Ogni risposta lascia libero quanto serve per un riassunto |
| Coda dei messaggi | Si può scrivere mentre il modello lavora; i messaggi in attesa partono insieme |
| Data e ora | Una volta sola, all'inizio della chat |
| Avanzamento della lettura | Preso dal log del server, perché le API non lo espongono |
| Uscita dai cicli | Stesso controllo, ma sul testo e non sui token. L'agente chiude il ragionamento e prosegue; via HTTP non si può, quindi la richiesta riparte con una nota (al massimo due volte) |

Non servono qui: grammatica degli strumenti, richiamo
delle istruzioni ogni 50.000 token (il contesto massimo qui è 65.536 e la
compattazione le rimette in testa), suggerimenti di programmazione.

Il livello di ragionamento si sceglie prima del primo messaggio: sta in testa al
prompt e cambiarlo dopo costringerebbe a rileggere tutto. Manca "nessuno" perché
Nano ragiona comunque e il server mette il ragionamento nella risposta.

## Dati

Tutto sta in `~/Library/Application Support/DS4 Chat`, leggibile solo dall'utente
ma non cifrato. `Cache` contiene testo delle chat e si può cancellare ad app
chiusa. Eliminare una chat non svuota la cache.

## Architettura

L'idea: l'agente lavora libero dentro una scatola chiusa, e ogni cosa che entra o
esce passa da un punto che controlla l'utente.

### Dove sta ogni cosa

```mermaid
flowchart TB
    subgraph mac["Mac"]
        utente(["Tu"])
        app["DS4 Chat"]
        modello["ds4-server: il modello"]
        file["I tuoi file"]
    end
    subgraph vm["Macchina virtuale lab4"]
        guardiano["Guardiano dei siti"]
        subgraph a["Workshop del progetto A"]
            ca["Comandi e /project"]
        end
        subgraph b["Workshop del progetto B"]
            cb["Comandi e /project"]
        end
    end
    internet(("Internet"))
    utente <-->|"messaggi e conferme"| app
    app <-->|"testo"| modello
    file <-->|"solo copie, avviate da te"| app
    app -->|"comandi e copie"| ca
    app -->|"comandi e copie"| cb
    ca --> guardiano
    cb --> guardiano
    guardiano -->|"solo siti consentiti"| internet
```

Il modello non esegue niente: propone testo. I workshop non vedono il Mac né si
vedono tra loro. Il guardiano sta nella VM ma fuori dai workshop, così l'agente
non può modificarlo.

### Un comando, dalla proposta al risultato

```mermaid
sequenceDiagram
    participant M as Modello
    participant A as DS4 Chat
    participant U as Tu
    participant W as Workshop
    participant G as Guardiano
    M->>A: propone un comando
    A->>U: mostra il testo esatto
    U->>A: Esegui
    A->>W: avvia il comando
    W->>G: chiede un sito nuovo
    G->>A: posso?
    A->>U: mostra sito e tipo di accesso
    U->>A: una volta, sempre o no
    A->>G: risposta
    G-->>W: pagina, oppure blocco
    W-->>A: risultato
    A-->>M: risultato, trattato come dato
```

### Come decide il guardiano

```mermaid
flowchart TD
    r["Richiesta dal workshop"] --> p{"Sito pubblico, web normale?"}
    p -->|"no"| blocco["Bloccata"]
    p -->|"sì"| t{"Legge o invia?"}
    t -->|"legge: GET, HEAD"| l{"Sito consentito?"}
    t -->|"invia: tutto il resto"| i{"Invio consentito per il sito?"}
    l -->|"sì"| ok["Passa"]
    i -->|"sì"| ok
    l -->|"no"| d{"L'app chiede a te"}
    i -->|"no"| d
    d -->|"sì"| ok
    d -->|"no, o nessuna risposta"| blocco
```

All'inizio un progetto può solo leggere dai siti dei pacchetti di Ubuntu, Python e
JavaScript. «Siti» mostra e cambia l'elenco. «Una volta» vale fino alla fine del
comando, che può fare al massimo 5 domande. Mentre l'app aspetta la risposta, il limite di 2 minuti è fermo.

| Tentativo di aggirarlo | Cosa succede |
| --- | --- |
| File hosts falso, indirizzo IP scritto a mano | Il nome del sito lo cerca il guardiano, fuori dal workshop, e verifica il certificato del sito |
| Un altro server DNS, anche via HTTPS | Dal workshop non esce DNS; quello via HTTPS è un sito come gli altri |
| Un sito consentito che punta al Mac o alla rete locale | Il guardiano non può collegarsi a indirizzi privati |
| Collegarsi senza passare dal guardiano | Le regole di rete della VM scartano tutto il resto |
| POST camuffato da GET, dati nella richiesta, websocket | Rifiutati senza il permesso di invio |
| Usare i permessi di un altro progetto | Ogni progetto ha una sua password verso il guardiano |

Per distinguere lettura e invio il guardiano apre le connessioni cifrate dei
workshop, con un certificato installato solo lì: mai sul Mac. I programmi che non
lo accettano, o che non usano l'intermediario, restano senza rete.

**Cosa non può fermare.** Anche una lettura può portare fuori dati, scritti
nell'indirizzo della pagina. Il guardiano limita a 4 KB indirizzo e intestazioni di
ogni lettura, ma non il numero di letture: un sito consentito va considerato
un'uscita possibile. Se il guardiano o la VM avessero una falla, la scatola non
sarebbe più chiusa.

### Dove sono i dati

| Dato | Dove | L'agente lo vede? |
| --- | --- | --- |
| Chat | Mac, `~/Library/Application Support/DS4 Chat` | Solo la chat in corso |
| File del progetto | VM, `~/progetti/NOME` | Sì, solo del suo progetto |
| Siti consentiti | VM, `/var/lib/ds4-proxy/progetti.json` | No |
| Registro degli accessi al web | VM, `/var/lib/ds4-proxy/registro/NOME.jsonl`, al massimo circa 10 MB a progetto | No |

Il registro contiene ora, sito, indirizzo della pagina ed esito, anche delle
richieste bloccate.

### Cosa c'è e cosa manca

| Parte | Stato |
| --- | --- |
| Workshop per progetto, comandi con conferma, copia dei file, controllo dei siti | C'è |
| Pannello di monitoraggio: comandi e accessi al web | Previsto; il registro degli accessi c'è già |
| Comandi liberi nel progetto, con conferma solo ai confini e «torna indietro» | Previsto. Oggi ogni comando va confermato |
| Progetto da repository, con l'accesso a GitHub fuori dal workshop | Previsto |
| Chiavi usate dal guardiano senza mostrarle all'agente | Previsto |
| Progetti preferiti nella barra laterale | Previsto |

### I file

| File | Compito |
| --- | --- |
| `Sources/DS4ChatCore/ChatEngine.swift` | Turni, conferme, domande sui siti |
| `Sources/DS4ChatCore/Workshop.swift` | Esegue e ferma i comandi nel workshop |
| `Sources/DS4ChatCore/ProjectFiles.swift` | Copie tra Mac e progetto |
| `Sources/DS4ChatCore/Sites.swift` | Parla con il guardiano |
| `workshop/prepara-*.sh` | Preparano VM, regole di rete e workshop |
| `workshop/guardiano.py` | Il guardiano, un'aggiunta a mitmproxy |
| `workshop/prova-rete.py` | I tentativi di aggirarlo, da dentro un workshop |

## Progetti isolati

Una chat nuova può essere «Solo chat» o lavorare in un progetto. In un progetto
il modello ha un solo strumento: proporre un comando Bash. L'app mostra il
comando esatto e lo esegue solo dopo «Esegui», ogni volta, e mai sul Mac.

C'è una sola macchina virtuale Lima (`lab4`), condivisa da tutta l'app. Dentro,
ogni progetto ha un suo Canonical Workshop, che vede soltanto la cartella
`~/progetti/NOME` della VM, montata come `/project`. Un progetto nuovo viene preparato
subito; per gli altri c'è «Prepara l'ambiente», che accende quello che manca. Se
manca proprio la VM, l'app chiede conferma prima di scaricarla e crearla (circa
4 GB di disco). Serve Lima (`brew install lima`). Un
comando non accende mai niente: se l'ambiente è spento, l'app si ferma e lo dice.

| Scelta | Perché |
| --- | --- |
| Comando su stdin | Diventa testo di shell solo dentro il workshop |
| Unità systemd per ogni comando | «Ferma» e il limite di 2 minuti chiudono anche i processi in sottofondo. Interrompere `limactl` non basterebbe |
| Regole di rete nella VM | Dal workshop si raggiunge solo il guardiano dei siti: né Internet, né DNS, né il Mac, la rete locale, la VM o gli altri progetti. L'agente è root nel workshop, quindi le regole stanno fuori. Senza regole non si esegue nulla |
| Risultato di 9 KB al massimo | Restano l'inizio e la fine, così il contesto non si riempie |
| Ragionamento rimandato al modello | Solo nei progetti: con uno strumento `ds4-server` riusa la cache soltanto così |

«File del progetto» copia file e cartelle tra Mac e progetto, al massimo 1 GB per
volta. Sono copie: nessuna cartella del Mac è condivisa con la VM, e solo tu puoi
avviarle. In arrivo dal progetto passano solo file e cartelle normali, segnati
come scaricati da Internet; i collegamenti restano fuori e sul Mac non si
sostituisce nulla. Se un nome esiste già nel progetto, l'app chiede prima.

Limiti: l'agente può diventare root nel
workshop e avviare servizi a parte, che «Ferma» non chiude: per quelli serve
`workshop stop agent` nella VM. Può anche modificare `.workshop` e `.git`:
nella VM non lanciare `workshop refresh` o `git` su un progetto esistente senza
averli guardati. La VM resta accesa quando l'app si chiude: `limactl stop lab4`.

Gli stessi passaggi da terminale: `workshop/prepara-ambiente.sh lab4 NOME`.

## Prove

```sh
swift test
swift run ds4chat-check ../ds4   # con il modello vero, circa un minuto
swift run ds4chat-check ../ds4 prova   # comandi veri nel progetto di prova, approvati da soli
swift run ds4chat-check - prova        # solo il workshop, senza modello
```
