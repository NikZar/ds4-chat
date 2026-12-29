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
| Regole di rete nella VM | Dal workshop si raggiunge Internet, ma non il Mac, la rete locale, la VM o gli altri progetti. L'agente è root nel workshop, quindi le regole stanno fuori. Senza regole non si esegue nulla |
| Risultato di 9 KB al massimo | Restano l'inizio e la fine, così il contesto non si riempie |
| Ragionamento rimandato al modello | Solo nei progetti: con uno strumento `ds4-server` riusa la cache soltanto così |

Limiti: l'accesso a Internet è tutto aperto. L'agente può diventare root nel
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
