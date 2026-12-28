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
| Riuso del contesto | La cronologia cresce solo in coda. Il ragionamento non viene rimandato: `ds4-server` riconosce il testo visibile e continua dallo stato in memoria |
| Sessioni | Un file per chat, più la cache KV su disco del server (massimo 4 GiB) |
| Compattazione | Riassunto e ultimi scambi interi, come nell'agente. Scatta un po' prima dell'85% (al 74% con 32K) perché via HTTP il ragionamento del riassunto non ha un limite separato e va tenuto spazio anche per quello. Parte dopo la risposta, mentre l'utente legge |
| Spazio per la risposta | Ogni risposta lascia libero quanto serve per un riassunto |
| Coda dei messaggi | Si può scrivere mentre il modello lavora; i messaggi in attesa partono insieme |
| Data e ora | Una volta sola, all'inizio della chat |
| Avanzamento della lettura | Preso dal log del server, perché le API non lo espongono |
| Uscita dai cicli | Stesso controllo, ma sul testo e non sui token. L'agente chiude il ragionamento e prosegue; via HTTP non si può, quindi la richiesta riparte con una nota (al massimo due volte) |

Non servono in una chat senza strumenti: grammatica degli strumenti, richiamo
delle istruzioni ogni 50.000 token (il contesto massimo qui è 65.536 e la
compattazione le rimette in testa), suggerimenti di programmazione.

Il livello di ragionamento si sceglie prima del primo messaggio: sta in testa al
prompt e cambiarlo dopo costringerebbe a rileggere tutto. Manca "nessuno" perché
Nano ragiona comunque e il server mette il ragionamento nella risposta.

## Dati

Tutto sta in `~/Library/Application Support/DS4 Chat`, leggibile solo dall'utente
ma non cifrato. `Cache` contiene testo delle chat e si può cancellare ad app
chiusa. Eliminare una chat non svuota la cache.

## Prove

```sh
swift test
swift run ds4chat-check ../ds4   # con il modello vero, circa un minuto
```
