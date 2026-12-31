# The engine

## How it starts

The app uses the ds4 folder chosen in the settings, or one with its model in a `ds4` folder next to the project or in
`~/ds4-stack`; otherwise the `ds4-server` inside the app, with the model in `Model` in the [data folder](data.md#the-data-folder). Without
a model the first steps open again. It starts the server on a free local port and closes it when it quits, even after a crash.
Only one ds4 can run at a time.

## The techniques of ds4-agent

| Technique | Here |
| --- | --- |
| Context reuse | The history only grows at the end. In plain chats the reasoning is not sent back: `ds4-server` recognizes the visible text and continues from the state in memory |
| Sessions | One file per chat, plus the server's KV cache on disk (4 GiB at most) |
| Compaction | A summary and the latest exchanges in full, as in the agent. It starts a little before 85% (at 74% with 64K, at 61% with 32K) because over HTTP the reasoning of the summary has no separate limit, so room is needed for that too, and for a whole reply. If a reply is cut short all the same, what comes before is summarized and the reply starts again, once. It runs after the reply, while the user reads |
| Room for the reply | Every reply leaves enough free for a summary |
| Message queue | You can write while the model works. In the chat it is working on, the agent reads you before its next step: see [Correcting the agent while it works](commands.md#correcting-the-agent-while-it-works). Elsewhere, and when you ask for it, waiting messages leave together when it has finished |
| Date and time | Only once, at the start of the chat |
| Reading progress | Taken from the server's log, because the API does not expose it |
| Freeing the memory | Without use for 5 minutes (the time is in the settings) the server quits and gives back about 36 GB; it starts again when the window comes to the front. On an M3 Max it takes about 1 second if macOS still has the file in memory, about 13 if it must read it all from disk. Chats continue from the cache on disk |
| Leaving loops | The same check, but on the text instead of the tokens. The agent closes the reasoning and goes on; over HTTP that is not possible, so the request starts again with a note (twice at most) |

| Tools for files | The agent has `read`, `more`, `write`, `edit`, `search` and `list` beside Bash. Here three: `read_file`, `edit_file`, `write_file`, carried out where the commands run. Searching and listing stay with `grep` and `ls`, in a command: see [The tools for files](commands.md#the-tools-for-files) |
| The same step again and again | The agent compares whole rounds, reasoning included, and only when the reasoning is long. Here the app compares the call and its result alone: a note at the third in a row, the end of the work at the fifth |

What was looked at in other harnesses, what was taken and what was left, with the measures: [What helps the agent](agent-effectiveness.md).

Not needed here: a tool grammar, repeating the instructions every 50,000 tokens (the largest context
here is 65,536 and compaction puts them back at the top), programming tips.

The reasoning level is chosen before the first message: it sits at the top of the prompt, and changing
it later would mean reading everything again. There is no "none" because Nano reasons anyway and the
server puts the reasoning in the reply.

## Advanced settings of the model

"Advanced", in the settings of the model, has what ds4 can change in how it runs a model. It holds for
every chat, because the server is one.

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
the same way. In a chat that goes on after the steering changed, a line says where: what the model had
already read of it stays as it was, also in the cache on disk. Nothing that asks for a yes or sets a
limit reads these settings.

Not tried with a model that ds4 steers: the Mac it was built on runs Mistral 5 Nano. There the app
was seen to learn the name of the model and to pass it nothing. The rest, the refusal of a wrong file
and the strength as ds4 wants it, is covered by the tests, which need no model.
