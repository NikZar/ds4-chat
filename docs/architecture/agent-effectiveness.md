# What helps the agent

Dwarfshell runs a small model on your Mac. How well such a model works as an agent depends a lot on what is
built around it: the tools it is given, what it reads back, and what stops it when it goes wrong. This page
says what was changed for that, where each idea comes from, how it was measured and what was left out.

## Where the ideas come from

Other open source harnesses were read for techniques that fit here: a harness that isolates its agents and
runs one small local model, with a context of 65,536 tokens at most, one chat at a time, and a history that may
only grow at its end, or ds4 reads it all again.

| Project | What it does | Taken here |
| --- | --- | --- |
| [ds4-agent](https://github.com/antirez/ds4), the agent of ds4 itself | Tools for files beside Bash: `read`, `more`, `write`, `edit`, `search`, `list`. An edit must match once. It stops a round that repeats | The tools for files, fewer of them. The stop for repeated steps, counted in another way |
| [SWE-agent](https://github.com/SWE-agent/SWE-agent) | Its paper measures the tools one by one with a large model: without an edit tool, and with a file shown whole instead of in parts, fewer tasks are solved | A file is read in parts, and an edit answers with the lines as they are afterwards |
| [little-coder](https://github.com/itayinbarr/little-coder) | A harness for small local models: a new file never replaces one, the same call three times is noticed, hints are added at the end of the chat | A new file never replaces one. The note at the third identical call, added at the end so that nothing already read changes |
| [Aider](https://aider.chat) | Chooses how a model writes its changes, model by model: search and replace blocks for most | Search and replace as the one way to change a file |
| [mini-swe-agent](https://github.com/SWE-agent/mini-swe-agent), [Pi](https://github.com/badlogic/pi-mono) | Very few tools and a short prompt, which is enough for the largest models | Few tools: three, not six |

None of these numbers was measured on a small quantized model like the one here, so each idea was taken as a
guess to try, not as a fact.

## The three changes

**Tools for files.** Before, the agent had Bash for everything: it read a file with `cat` and changed it with
`sed`, a here-document or a short program. A small model often gets the quoting wrong, or rewrites a whole file
to change a line. Now a chat of a project has `read_file`, `edit_file` and `write_file`. The app answers
exactly: the lines with their numbers, or why a change was not made and at which lines the passage is. How they
run, and what they refuse, is in [The tools for files](commands.md#the-tools-for-files).

Two small things go with them. If the model copies the line numbers of a read into the passage to replace, the
app takes them away and tries again. And when the middle of a long output is left out, a note says how to see
the rest, which the model was not told before.

**A stop for repeated steps.** A model that is stuck asks for the same thing and reads the same answer, again
and again. ds4 reports a trial, with another model, where its agent did so for 449 rounds. The app counts the calls that are the same as
the one before and give the same result: at the third a note after the result says that nothing changes by
repeating, at the fifth the work ends and you read why. ds4-agent compares the whole round, reasoning included,
and only when the reasoning is at least 128 tokens long; here only the call and its result are compared, so a
model that repeats itself without thinking is caught too. That reading of why its check missed the 449 rounds
is ours, from its code.

**A measure.** `dwarfshell-check` has a mode that is a measure and not a check, described below. Without it
there would be no way to tell a change that helps from one that only looks tidy.

```mermaid
flowchart LR
    M["Model asks for a step"] --> K{"Which tool?"}
    K -- "read_file, edit_file,<br/>write_file" --> F["The app counts and matches,<br/>a fixed script reads or writes<br/>in the workshop or the fence"]
    K -- "run_in_workshop,<br/>session" --> C["The command runs<br/>in the workshop or the fence"]
    F --> R["Result"]
    C --> R
    R --> S{"Same call and same result<br/>as the one before?"}
    S -- "no, or fewer than 3 in a row" --> M
    S -- "3 in a row" --> N["A note after the result"] --> M
    S -- "5 in a row" --> E["The work ends,<br/>and you read why"]
```

## How it is measured

```sh
swift run dwarfshell-check ../ds4 trial ledger ~/trials/one
```

The trial takes an exercise from the tests of ds4 (`tests/qwen4_agent_qa`): a small program, and four requests
that build on each other. `ledger` is an inventory tool in Python, `prefix` a parser in C. The requests are
sent one after the other in the same chat of a light project, with the real model, working on its own. After
each reply the files are copied aside and the grader of ds4 checks them, in a sandbox without the network: the
agent never sees the grader, and each grade includes what the earlier requests asked. The exercise and the
grader are read from the folder of ds4 when the trial runs, and are not copied here.

What is kept, in the folder you name: the files after each request, the grades, the whole chat, and for each
request the number of calls, how many failed, how many repeated the one before, the summaries, the time and
the tokens. A request has 20 minutes; a pause every 25 commands is answered with a yes and counted.

RESULTS

## What was left out, and why

| Idea | Why not, for now |
| --- | --- |
| Dropping old command outputs from the history, as some harnesses do | The history may only grow at its end: changing what was already read makes ds4 read everything again. Compaction already does this job, once, when room is needed |
| Agents working side by side, or a second model that reviews | `ds4-server` holds one chat at a time. A second chat means saving and loading the first |
| A map of the repository in the prompt, as Aider does | It changes as the files change, and the head of the prompt must stay the same. The agent can list and search with commands |
| A check of the syntax after every edit, as SWE-agent does | It needs to know the language of each file and to have its tools in the workshop. Worth trying next, with this measure |
| A limit on the reasoning of each step | The API of `ds4-server` has one limit for reasoning and reply together |
| A check by the app before the agent says it is done | It costs a second pass of the model on every request. Worth trying next |
| A tool to search, as in ds4-agent | `grep` in a command does it, and every tool takes room at the head of each chat |

## What this does not tell

The measure uses two exercises, a few runs of each, and one model. It says nothing about work of another kind,
such as a site with a browser, or about isolated projects, where the same tools run but were not measured.
The same exercise can go well or badly from one run to the next, so a small difference means nothing.
