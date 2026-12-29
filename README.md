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

## Lingue

L'app parla inglese, spagnolo, francese, italiano e tedesco. Segue la lingua del Mac; se non è
tra queste usa l'inglese. Nelle impostazioni, «Aspetto», «Lingua», se ne può scegliere un'altra: vale
dalla riapertura. Date, ore e numeri seguono sempre la regione del Mac.

I testi stanno in `traduzioni/Localizable.xcstrings`, il formato standard di Apple: si apre con Xcode.
**Per aggiungere una lingua** basta aggiungerla lì (in Xcode, «+» in basso) e in `InfoPlist.xcstrings`,
poi `./build.sh`: compare da sola anche nelle impostazioni e nella dettatura.

Nel codice i testi si scrivono in italiano, come sempre: `Text("…")`, oppure `String(localized: "…")` dove serve
una stringa. `./build.sh` (che richiede Xcode) aggiunge al catalogo quelli nuovi e segna quelli non più usati;
`swift test` fallisce finché manca una traduzione, un plurale o un valore da inserire.
Non si traducono le chat, i comandi con il loro risultato e le istruzioni per il modello.

## L'icona

![Gli stati dell'icona, in chiaro e in scuro](icona/stati.png)

Da sinistra: spento, carica, pronto, inferenza, comando, ha finito, ha finito mentre il
modello lavora su un'altra chat, aspetta te. **Il fuoco racconta il motore, il monolite parla
all'utente.** I colori del fuoco seguono la temperatura di una nana bianca, al contrario.
Nell'app, «Aiuto», «Cosa dice l'icona» spiega gli stati e l'astrofisica.

Nel Dock l'icona si muove solo quando serve: da ferma non consuma nulla. Con «Riduci
movimento» cambiano solo i colori. Il server non dice a che punto è il caricamento, quindi il
fuoco si ferma all'arancione finché il modello non è pronto.

Disegno e regole stanno in `IconArt.swift` e `IconState.swift`. Dopo una modifica,
`swift run ds4chat-check - icona` ridisegna i file in `icona`; per quella mostrata ad app chiusa serve anche
`iconutil -c icns icona/AppIcon.iconset -o icona/AppIcon.icns`.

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
    A->>W: copia i file, se è il primo della richiesta
    opt Conferma ogni comando
        A->>U: mostra il testo esatto
        U->>A: Esegui
    end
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
JavaScript. La scheda «Siti» del progetto mostra e cambia l'elenco. «Una volta» vale fino alla fine del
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
| Copie dei file | VM, `~/copie/NOME` | No |
| Repository, con la copia di Git | Mac, `Repositories` nella cartella dei dati | Solo il codice |
| Chiavi | Portachiavi del Mac | No, solo un segnaposto |
| Scelte del progetto | Mac, preferenze dell'app | No |
| Registro degli accessi al web | VM, `/var/lib/ds4-proxy/registro/NOME.jsonl`, al massimo circa 10 MB a progetto | No |

Il registro contiene ora, sito, indirizzo della pagina ed esito, anche delle
richieste bloccate.

### Quando chiede

Ogni progetto ha la sua scelta, salvata sul Mac:

| Scelta | L'app chiede |
| --- | --- |
| **Conferma ai confini** (di norma) | Per un sito nuovo o un invio. I comandi girano da soli |
| **Conferma ogni comando** | Anche prima di ogni comando |

Anche ai confini chiede conferma se non riesce a copiare i file, e ogni 25 comandi
della stessa richiesta (o 10, o 50). Una richiesta può fare al massimo 10 domande sui siti: dopo,
la risposta è no.

Nelle impostazioni (⌘,) scegli come partono i progetti nuovi: le conferme e se possono
leggere da subito i siti dei pacchetti. I progetti che hai già non cambiano. Se togli i siti
dei pacchetti, in un progetto nuovo nessun comando parte finché il guardiano non li ha chiusi.

### Tornare indietro

Prima del primo comando di ogni richiesta l'app copia i file del progetto fuori dal
workshop, in `~/copie/NOME` nella VM. «Torna a prima di questa richiesta», sotto il
messaggio, li riporta com'erano; «Versioni» elenca le copie. Anche il ripristino si può
annullare. Restano le ultime 20 copie, al massimo 4 GB; un progetto oltre 1 GB non
viene copiato. I programmi installati nel sistema del workshop non tornano indietro.

### Un repository

```mermaid
flowchart LR
    gh["GitHub"] -->|"clone con il tuo accesso"| copia["Copia sul Mac, mai toccata dall'agente"]
    copia -->|"solo il codice"| ws["Workshop"]
    ws -->|"modifiche, controllate da Git"| copia
    copia --> tu(["Tu leggi e decidi"])
    tu -->|"Invia"| ramo["Ramo ds4/NOME su GitHub"]
```

Nel workshop non entrano né l'accesso né l'indirizzo. Si invia esattamente ciò che è
stato letto, come un solo commit con il tuo nome, mai sul ramo principale. Se sul ramo
`ds4/NOME` c'è lavoro di altri, l'invio viene rifiutato; se è stato cancellato, per
esempio dopo una pull request, viene ricreato. L'app segnala i file che possono
far eseguire comandi altrove, come `.github/workflows`. Mancano: aggiornare il progetto
con le novità del repository, sottomoduli e Git LFS.

### Le chiavi

Una chiave vale per un progetto e un sito. Il valore sta nel Portachiavi del Mac. Ogni
comando trova in una variabile d'ambiente un segnaposto sempre diverso; il guardiano lo
sostituisce con la chiave solo in un'intestazione di autenticazione, solo via HTTPS e
solo verso quel sito, e la dimentica alla fine del comando. Se il sito ripete la chiave
nella risposta, il guardiano la copre; una risposta compressa, dove non potrebbe
riconoscerla, viene bloccata.

Limiti: l'agente può usare la chiave per tutto ciò che permette, e un sito che la
restituisse trasformata la rivelerebbe. Non funziona per chiavi scritte nell'indirizzo,
password di database e firme calcolate dal programma, come quelle di AWS.

### Attività

Il pannello a destra (⌥⌘A) riassume cosa ha fatto l'agente, in questa chat o in tutto il
progetto. Un clic su un comando mostra i dettagli e i siti che ha raggiunto o tentato.

| Sezione | Da dove vengono i dati |
| --- | --- |
| Comandi | Dalle chat: eliminando una chat spariscono |
| Rete | Dal registro del guardiano, che l'agente non può modificare |
| File cambiati | Dal confronto, fatto nella VM, tra il progetto e la copia presa prima della richiesta |

I file si aggiornano alla fine di ogni richiesta. Comprendono anche ciò che cambi tu nel
frattempo; non dicono quali file l'agente ha solo letto. Pacchetti installati e cache sono
contati, non elencati. Se torni a una versione precedente, i cambiamenti annullati spariscono.

### I file

| File | Compito |
| --- | --- |
| `Sources/DS4ChatCore/ChatEngine.swift` | Turni, conferme, domande sui siti |
| `Sources/DS4ChatCore/Workshop.swift` | Esegue e ferma i comandi nel workshop |
| `Sources/DS4ChatCore/ProjectFiles.swift` | Copie tra Mac e progetto |
| `Sources/DS4ChatCore/Sites.swift` | Parla con il guardiano |
| `Sources/DS4ChatCore/Snapshots.swift`, `workshop/copie.py` | Copie e ripristino |
| `Sources/DS4ChatCore/Repository.swift` | Clone, modifiche e invio |
| `Sources/DS4ChatCore/Keys.swift` | Chiavi e Portachiavi |
| `Sources/DS4ChatCore/Monitor.swift`, `Sources/DS4ChatCore/FileChanges.swift` | Attività: comandi, rete, file. Versione dell'ambiente |
| `Sources/DS4ChatCore/IconState.swift`, `Sources/DS4ChatCore/IconArt.swift`, `Sources/DS4Chat/DockIcon.swift` | L'icona: regole, disegno e Dock. Ispirata al logo di ds4, licenza MIT |
| `Sources/DS4Chat/IconGuide.swift` | La pagina che spiega l'icona |
| `Sources/DS4Chat/JellyIcons.swift`, `licenses/Jelly.txt` | Icone [Jelly](https://madeofjelly.com) di Minwook Shin, licenza MIT |
| `traduzioni/*.xcstrings`, `Sources/DS4Chat/AppLanguage.swift` | Testi nelle varie lingue e scelta della lingua |
| `Sources/DS4ChatCore/ScriptText.swift` | Traduce le frasi che arrivano dagli script della VM |
| `Sources/DS4ChatCore/Voice.swift`, `Sources/DS4Chat/Dictation.swift` | Dettatura |
| `workshop/prepara-*.sh` | Preparano VM, regole di rete e workshop |
| `workshop/guardiano.py` | Il guardiano, un'aggiunta a mitmproxy |
| `workshop/prova-rete.py` | I tentativi di aggirarlo, da dentro un workshop |

## Progetti isolati

Una chat nuova può essere «Solo chat» o lavorare in un progetto. In un progetto
il modello ha un solo strumento: proporre un comando Bash. L'app mostra sempre il
comando esatto e lo esegue solo nel workshop, mai sul Mac.

Il microfono (⇧⌘D) scrive nel messaggio quello che dici; l'invio resta tuo. La
trascrizione usa il modello vocale di macOS (dalla versione 26), che gira sul Mac: l'audio
non viene salvato e non esce. La prima volta l'app chiede di scaricare la lingua. Con un
clic destro sul microfono scegli la lingua: all'inizio è quella dell'app.

Un doppio clic sulla parte alta allarga la finestra a tutto lo schermo utile, il successivo
la riporta com'era.

I progetti preferiti stanno in alto nella barra laterale (⌘1…⌘9): un clic apre
l'ultima chat e mostra solo quelle del progetto. «Tutte le chat» (⌘0) torna all'elenco.
In basso ci sono «Nuova chat» e le impostazioni, con il tema chiaro o scuro.
Sotto il messaggio, il nome del progetto apre file, siti, versioni, repository e chiavi.

C'è una sola macchina virtuale Lima (`lab4`), condivisa da tutta l'app. Dentro,
ogni progetto ha un suo Canonical Workshop, che vede soltanto la cartella
`~/progetti/NOME` della VM, montata come `/project`. Un progetto nuovo viene preparato
subito; per gli altri c'è «Prepara l'ambiente», che accende quello che manca. Se
manca proprio la VM, l'app chiede conferma prima di scaricarla e crearla (circa
4 GB di disco). Serve Lima (`brew install lima`). Un
comando non accende mai niente: se l'ambiente è spento, l'app si ferma e lo dice.
Quando un aggiornamento dell'app cambia l'ambiente, un progetto già pronto si aggiorna da solo.

| Scelta | Perché |
| --- | --- |
| Comando su stdin | Diventa testo di shell solo dentro il workshop |
| Unità systemd per ogni comando | «Ferma» e il limite di 2 minuti chiudono anche i processi in sottofondo. Interrompere `limactl` non basterebbe |
| Regole di rete nella VM | Dal workshop si raggiunge solo il guardiano dei siti: né Internet, né DNS, né il Mac, la rete locale, la VM o gli altri progetti. L'agente è root nel workshop, quindi le regole stanno fuori. Senza regole non si esegue nulla |
| Risultato di 9 KB al massimo | Restano l'inizio e la fine, così il contesto non si riempie |
| Ragionamento rimandato al modello | Solo nei progetti: con uno strumento `ds4-server` riusa la cache soltanto così |

La scheda «File» copia file e cartelle tra Mac e progetto, al massimo 1 GB per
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
swift run ds4chat-check - voce         # dettatura, da una voce sintetica di macOS (it_IT per l'italiano)
swift run ds4chat-check - git          # repository, con un finto GitHub su disco; svuota il progetto prova-git
```
