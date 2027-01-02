# The engine

## How it starts

The app uses the ds4 folder chosen in the settings, or one with its model in a `ds4` folder next to the project or in
`~/ds4-stack`; otherwise the `ds4-server` inside the app, with the model in `Model` in the [data folder](data.md#the-data-folder). Without
a model the first steps open again. It starts the server on a free local port and closes it when it quits, even after a crash.
Only one ds4 can run at a time.

## Who can use the model

`ds4-server` listens on `127.0.0.1`, which every program of the Mac reaches, and a page open in a browser too. They cannot
read the chats, which are not there, but they can use the model or keep it busy. Nothing put in front of the server closes
that: its own port stays open behind. So the closing is asked of `ds4-server` itself, with an option proposed to ds4,
`--api-key-file`: with it the server answers only the requests that carry the key of the file.

| Step | How |
| --- | --- |
| Does this ds4 have the option? | `ServerKey.isKnown` looks for its name among the bytes of the program. Nothing is run to find out |
| The key | 32 random bytes, new at each start of the model, in a file of the temporary folder that only the user reads. Not among the arguments, which every user of the Mac can list |
| The file | Deleted as soon as the server says it listens: ds4 reads it once, before that |
| The requests | `ChatClient` sends the key with each one, in `Authorization: Bearer` and in `x-api-key`: the option is a proposal, and the ds4 that arrives may read only one of the two |
| A key that is refused | The model does not start, and the reason says that `ds4-server` refused the key it was started with |
| Is it closed? | Before saying so, `ServerController` sends a request without the key and sees it refused: `isKeyed` |
| A ds4 without the option | The model starts as before, and the status page says under "Ready" that other programs can use it; the first steps do not, since there is nothing to do about it there. `dwarfshell-check` says it too |
| A key that cannot be written | The model does not start: a ds4 that could be closed is never started open |

The key stops web pages, apps that macOS keeps in a sandbox and the other users of the Mac. It does not stop a program that
runs as the same user: that one can read the memory and the files of the app, chats included.

## The techniques of ds4-agent

| Technique | Here |
| --- | --- |
| Context reuse | The history only grows at the end. In plain chats the reasoning is not sent back: `ds4-server` recognizes the visible text and continues from the state in memory |
| Sessions | One file per chat, plus the server's KV cache on disk (4 GiB at most) |
| Compaction | A summary and the latest exchanges in full, as in the agent. In the middle of a request its message is often too far back to be among them: then its words, and the corrections after it, come back beside the summary, up to an eighth of the context. They are saved with the summary (`Compaction.request`) and never change, and a finished request leaves with the rest. Compaction starts a little before 85% (at 74% with 64K, at 61% with 32K) because over HTTP the reasoning of the summary has no separate limit, so room is needed for that too, and for a whole reply. If a reply is cut short all the same, what comes before is summarized and the reply starts again, once. It runs after the reply, while the user reads |
| Room for the reply | Every reply leaves enough free for a summary |
| Message queue | You can write while the model works. In the chat it is working on, the agent reads you before its next step: see [Correcting the agent while it works](commands.md#correcting-the-agent-while-it-works). Elsewhere, and when you ask for it, waiting messages leave together when it has finished |
| Date and time | Only once, at the start of the chat |
| Reading progress | Taken from the server's log, because the API does not expose it |
| Freeing the memory | Without use for 5 minutes (the time is in the settings) the server quits and gives back about 36 GB; it starts again when the window comes to the front. On an M3 Max it takes about 1 second if macOS still has the file in memory, about 13 if it must read it all from disk. Chats continue from the cache on disk |
| Leaving loops | The same check, but on the text instead of the tokens. The agent closes the reasoning and goes on; over HTTP that is not possible, so the request starts again with a note (twice at most) |
| Empty replies | `ds4-server` can end a reply with a thought and nothing else, perhaps because it cannot read the call the model wrote. Taken as it is, that looks like finished work. The request starts again with a note, once; if it comes out empty again the turn ends with an error that says so, and the request stays in the history |

| Tools for files | The agent has `read`, `more`, `write`, `edit`, `search` and `list` beside Bash. Here three: `read_file`, `edit_file`, `write_file`, carried out where the commands run. Searching and listing stay with `grep` and `ls`, in a command: see [The tools for files](commands.md#the-tools-for-files) |
| The same step again and again | The agent compares whole rounds, reasoning included, and only when the reasoning is long. Here the app compares the call and its result alone: a note at the third in a row, the end of the work at the fifth |

What was looked at in other harnesses, what was taken and what was left, with the measures: [What helps the agent](agent-effectiveness.md).

Not needed here: a tool grammar, repeating the instructions every 50,000 tokens (the largest context
here is 65,536 and compaction puts them back at the top), programming tips.

The reasoning level is chosen before the first message: it sits at the top of the prompt, and changing
it later would mean reading everything again. There is no "none" because Nano reasons anyway and the
server puts the reasoning in the reply.

## Which model, and where it is read from

The models are files in `gguf`, inside the folder of ds4 or in the data folder of the app. As ds4 does, a link named
`ds4flash.gguf` points to the one in use. A finished download never moves that link, unless there was no model:
only "Use This" does, in one step, and then the model restarts when nothing is under way. A model saved under the
name of the link is the user's, and is never replaced.

```mermaid
flowchart LR
    D["Download, checked"] --> G["A file in gguf"]
    G -- "Use This" --> L["The link of ds4<br/>points to it"]
    L --> R{"Is the agent at rest?"}
    R -- no --> R2["Waits for it to finish"] --> R
    R -- yes --> F{"Does it leave 15%<br/>of the memory free?"}
    F -- yes --> M["ds4 keeps it whole in memory"]
    F -- no --> S["ds4 reads part of it<br/>from the disk"]
```

Reading from the disk is the [SSD streaming](https://github.com/antirez/ds4/blob/main/docs/SSD_STREAMING.md) of ds4,
with the budget it chooses by itself. The part of the model that every word needs must still fit in memory: ds4 says
so, and does not start, when it does not. The 15% is a rule of the app, set so that the models ds4 suggests for a Mac
stay in memory; "Always" and "Never" in the settings go around it. Tried on a Mac with 48 GB, one run each with the
smallest Nano: 33 tokens a second from the disk and 54 from memory, with the same answers. No model larger than the
memory was tried.

The app downloads eight files, each asked for at one commit and checked against its fingerprint. Before a start it reads
the head of the file in use, also when it is one that the app does not know, for two things:

| What the head says | What the app does |
| --- | --- |
| The model can guess the next words, and its family is one where ds4 uses that (Mistral 5, Qwen4, GLM) | Passes `--mtp`. For the others ds4 would refuse to start: the files of DeepSeek name that layer too, but ds4 does not use it there |
| It has tables that ds4 always leaves on the disk (Qwen4, DeepSeek V4.1) | Does not count them in the 15%: Qwen4 35B is a file of 62 GB, but takes 24 GB of memory |

The heads of the larger models were read from their real files. The models themselves were never started with Dwarfshell:
the Mac it was built on has 48 GB of memory and no room for them.

What one version of a model has read is not reused by another: the server starts with
`--kv-cache-reject-different-quant`. A chat that goes on with another model says where it changed.

## Advanced settings of the model

The settings of the model have what ds4 can change in how it runs a model: the power under "Performance", the steering
under "Advanced". It holds for every chat, because the server is one.

- **Steering.** ds4 calls it [directional steering](https://github.com/antirez/ds4/blob/main/dir-steering/README.md):
  a file of directions, made for one model with the tools of ds4, and a strength, to tone down or
  accentuate a trait, such as how much the model writes. You choose the file by hand.
- **Power.** How hard the GPU works: less keeps the Mac cooler and quieter, and the replies slower.

ds4 takes these options for any model, also where they do nothing. So the app passes them only to a
model that ds4 says it changes, and tells you when it does not:

| Model, as ds4 names it | Steering | Power |
| --- | --- | --- |
| `deepseek-v4-flash` | yes, a file of 43 × 4096 | yes |
| `deepseek-v4-pro` | no | yes |
| `deepseek-v4.1-flash` | yes, 40 × 5120 | no |
| `glm-5.3-flash` | yes, 45 × 4096 | no |
| `qwen3.8-flash-next` | yes, 48 × 2560 | no |
| `mistral-5-nano`, the one the app downloads, and the others | not yet | not yet |

The list is in `ModelTuning.swift`, taken from ds4 at the commit in `DS4_COMMIT`: when ds4 supports
another model, it changes there. A file of the wrong size for the model is not passed either. The app
learns which model a file is the first time ds4 loads it.

```mermaid
flowchart LR
    S["Settings: file, strength, power"] --> Q{"Does ds4 change<br/>this model with it?"}
    Q -- no --> N["Nothing is passed:<br/>the page says why"]
    Q -- yes --> P["Apply"]
    P --> R{"Is the agent at rest?"}
    R -- no --> T["Waits for it to finish"] --> R
    R -- yes --> L["The model restarts<br/>with the new settings"]
```

"Apply" never stops the agent: the model restarts when nothing is under way. The context and MTP change
the same way, and so does another ds4 folder while the model answers. Until then "Undo Changes" goes back to what the model
runs with: `ModelLife` keeps the choices of its last start, and the model it was started with. In a chat that goes on after the steering changed, a line says where: what the model had
already read of it stays as it was, also in the cache on disk. Nothing that asks for a yes or sets a
limit reads these settings.

Not tried with a model that ds4 steers: the Mac it was built on runs Mistral 5 Nano. There the app
was seen to learn the name of the model and to pass it nothing. The rest, the refusal of a wrong file
and the strength as ds4 wants it, is covered by the tests, which need no model.
