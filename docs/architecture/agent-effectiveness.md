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
and again. ds4 reports a trial, with another model, where its agent went on for 449 rounds and ended repeating the same
listing of files. The app counts the calls that are the same as
the one before and give the same result: at the third a note after the result says that nothing changes by
repeating, at the fifth the work ends and you read why. ds4-agent compares the whole round, reasoning included,
and only when the reasoning is at least 128 tokens long; here only the call and its result are compared, so a
model that repeats itself without reasoning is caught too.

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

## The rule for keeping a change

A change is kept when it makes the agent do better, and also when the results are the same but the app is
better to use: easier to read, clearer in what it asks, with fewer fragile steps, faster. It is taken away
when the results get worse, or when it gives nothing to the user either. The whole rule is in
[How a change is judged](../development/principles.md).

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

## What the measure found

Three runs for each row, Mistral 5 Nano, on 31 December 2026, on a MacBook Pro with an M3 Max and 48 GB of
memory. These runs came before the method of [Measuring a change](../development/measuring.md) was written,
and do not follow all of it: three runs and not five, in blocks and not in turns. "Before" is the app without the tools for files
and without the stop for repeated steps. `prefix` was not measured with the tools and without the rule on
plans, described below.

| Exercise | Version | All checks passed at the end | Earlier requests with full marks | Steps per run | Tokens written per run |
| --- | --- | --- | --- | --- | --- |
| `ledger` (Python) | Before | 3 of 3 | 9 of 9 | 23 | 38,400 |
| `ledger` (Python) | With the tools for files | 3 of 3 | 6 of 9 | 41 | 35,800 |
| `ledger` (Python) | The same, after the rule on plans | 3 of 3 | 7 of 9 | 42 | 39,700 |
| `prefix` (C) | Before | 3 of 3 | 9 of 9 | 30 | 38,500 |
| `prefix` (C) | With the tools for files, after the rule on plans | 3 of 3 | 9 of 9 | 64 | 38,600 |

### Counted

What this says, plainly:

- **The tools for files did not raise the grades.** The model already reached full marks without them on both
  exercises, so these exercises could not show a gain. They are too easy for this model.
- **They did not lower the final grade either**, in nine runs. On `ledger` some grades on the way were lower:
  five requests of eighteen, against none of nine before. Two of the five had a cause that was found and
  corrected, below. The other three are the same mistake in the second request, where the model made its
  program refuse a field that the request had just added, and repaired it in the next request. Three of six
  against none of three can be chance; it is written here so that it is looked at again.
- **The model uses them, and they work.** With the tools it never changed a file of the project through a here-document,
  `sed` or a short program again (10 to 20 times a run before), and of 131 changes to files none was refused for a
  passage not found or found twice.
- **The steps double, the tokens do not.** The model reads files in parts, so there are more steps, each
  shorter: what it writes to finish the work is the same within a few in a hundred. Speed is counted in
  tokens and not in minutes, which depend on the Mac. In these runs reading counted towards the pause every 25
  commands, which so came once in nine runs; since then reading is not counted.
- **The stop for repeated steps never came into play.** No run had three identical steps in a row. It stays as
  a guard that costs nothing, and its effect is not measured.

### Read in the chats

In two requests the model sent its plan of steps alone, with no step, and a reply
without a step ends the work. The instructions said to write the plan "alone", and it did. They now say to
write it in the same reply as a step. In the six runs after the change, 24 requests, it did not happen again. Before, it
happened in two requests of twelve with the tools and in none of 24 without, so this is a good sign and not
a proof.

**So, for now:** the tools for files are kept on because they make each change exact and easy to read in the
chat, not because they were shown to make the agent better. `givesFileTools` in the engine switches them off.
The second experiment, below, asked again on a larger program.

## The second experiment: a larger program

Written on 31 December 2026, before the runs, as [Measuring a change](../development/measuring.md) asks.

**The exercise.** `Tests/Trials/tally` is ours: a command line tool for CSV files, 20 files and about 1,500
lines, with four requests. The first is a mistake to find by reading, the others add things that touch several
files. Its grader has 46 checks and is proven by `prove.py`. We wrote it after the first experiment, knowing
what that one could not show. In two runs to try it, without the tools for files, the agent solved it once and
not the other time, so it can tell a difference in either direction.

**The questions.**

1. Does the agent solve this exercise more often, or less, with the tools for files than without?
2. Does a fourth tool that searches the files, `search_files`, add anything to the three?

**The conditions**, five runs each, taking turns, from one program: `nofiles` (commands only), `files`
(the three tools), `search` (the three and the search).

**What is looked at.** First the runs solved; then the tokens written. By the
[rule](../development/principles.md): the tools for files stay unless they solve fewer runs and chance does
not explain it; the search is switched on only if it solves more, or solves the same with fewer tokens and
ranges that do not touch. Otherwise it stays off and is taken out of the code.

**The runs.** Fifteen, on 31 December 2026, all from one program (commit `48f09b8`), with Mistral 5 Nano on the
same Mac as above. The experiment was stopped three times so that the Mac could be used, and went on from where
it was; the two runs that a stop had cut short were done again from the start.

### The second experiment: counted

| Condition | Solved | Tokens written: middle (least to most) | Steps | Reads of files | Summaries |
| --- | --- | --- | --- | --- | --- |
| `nofiles` | 5 of 5 | 39,008 (33,797 to 44,501) | 63 (39 to 79) | by command | 8 (5 to 8) |
| `files` | 4 of 5 | 48,828 (34,718 to 62,339) | 168 (122 to 243) | 102 (81 to 166) | 10 (6 to 15) |
| `search` | 5 of 5 | 34,194 (31,392 to 43,351) | 128 (118 to 147) | 65 (60 to 90) | 6 (5 to 8) |

The summaries are the times the chat was shortened to make room. The program wrote down only whether a request
had one, so here they were counted afterwards, from the drops in the size of what the model was sent; it now
counts each.

- **Solved: no difference shown.** Fourteen runs of fifteen were solved. The one that was not, `files-3`, ran out
  of time with 45 checks of 46. A split of 4 and 5 is what chance gives. The two trial runs had promised an
  exercise solved half the time, and it is not: it is too easy to answer the first question.
- **Tokens: no difference shown**, by the rule written before. The ranges touch in every pair.
- **The steps with the tools for files are more than without**, and here the ranges do not touch.

### The second experiment: read in the chats

- **What makes a run long is reading again after a summary.** In the last request of `files-3` the chat was
  shortened eleven times. After most of them the agent opened the same files again, one after the other
  (`aggregate.py`, `evaluate.py`, `parser.py`, `table.py`, `cli.py`, `test_cli.py`, `README.md`), and that
  filled the room for the next summary. The first change to a file came after the fifth. `files-4` went the same way, with
  nine in the last request, and was solved. The summaries say well what was done and what is left; what is lost is
  the text of the files.
- **With the search the agent looked for names** (`order_key`, `Summary(`, `def round`), 6 to 11 times a run, and
  almost never used `grep`.

### The second experiment: what was decided

- **The tools for files stay on.** They did not solve fewer runs beyond chance, and they make each change exact
  and easy to read. What they may cost is written here too: the middle run wrote a quarter more than without them,
  with ranges that touch.
- **The search is taken out of the code**, as the rule says: it did not solve more, and the ranges of the tokens
  touch.
- **The next question.** The search had the lowest middle value of the three, and 23 of the 25 pairs of one `search`
  run and one `files` run favor it; by chance that happens about 3 times in 100. This was looked at after seeing the
  numbers, among several things that could have been looked at, so it is a reason to ask again and not an answer.
  Asking again means a new experiment with that question alone, on an exercise the search has not seen. The code
  is in commit `48f09b8`. The other question is how to keep the agent from reading everything again after a summary.

## What was left out, and why

| Idea | Why not, for now |
| --- | --- |
| Dropping old command outputs from the history, as some harnesses do | The history may only grow at its end: changing what was already read makes ds4 read everything again. Compaction already does this job, once, when room is needed |
| Agents working side by side, or a second model that reviews | `ds4-server` holds one chat at a time. A second chat means saving and loading the first |
| A map of the repository in the prompt, as Aider does | It changes as the files change, and the head of the prompt must stay the same. The agent can list and search with commands |
| A check of the syntax after every edit, as SWE-agent does | It needs to know the language of each file and to have its tools in the workshop. Worth trying next, with this measure |
| A limit on the reasoning of each step | The API of `ds4-server` has one limit for reasoning and reply together |
| A check by the app before the agent says it is done | It costs a second pass of the model on every request. Worth trying next |
| A tool to search, as in ds4-agent | Tried in the second experiment, above, and taken out: `grep` in a command does it, and a gain was not shown. Worth asking again |

## What this does not tell

The measure uses three exercises, a few runs of each, and one model. It says nothing about work of another kind,
such as a site with a browser, or about isolated projects, where the same tools run but were not measured.
The same exercise can go well or badly from one run to the next, so a small difference means nothing.
