# Measuring a change

How a change to what surrounds the model is tried, so that the answer can be trusted and the trial can be
done again. It goes with [How a change is judged](principles.md), which says what is done with the answer,
and with [What helps the agent](../architecture/agent-effectiveness.md), which keeps the answers found so far.

## The loop

```mermaid
flowchart LR
    R["Read the chats<br/>of the last runs"] --> H["Write the question<br/>and what would answer it"]
    H --> S["Put the change<br/>behind a switch"]
    S --> E["Run the experiment"]
    E --> C["Count, and say what<br/>could be chance"]
    C --> D["Keep, take away,<br/>or ask a person"]
    D --> L["Write it in the log"]
    L --> R
```

Every round starts from what the agent did in the last one, read by hand: the grades say that something
went wrong, the chats say what.

## Before running

1. **One question.** "Does the agent solve more with a tool to search?" Not three changes at once: when two
   things change together, nothing can be said of either.
2. **What would answer it, written first.** Which measure is looked at, and which result means keep and which
   means take away. Written before the runs, so that the result cannot choose its own reading.
3. **A switch, not a second program.** The change is in the code behind a switch, and the conditions differ
   only by it. All the runs are made by one copy of the program, from one commit.
4. **An exercise that can tell.** Tried first without the change: if the agent already solves it every time,
   or never, the exercise cannot show a difference, and another is needed. About half the runs solved is best,
   and two runs are too few to know: `tally` was solved once in two trial runs, and then in 14 runs of 15.
5. **A grader that was proven.** `prove.py` in the folder of the exercise shows that a right solution passes
   each check and that the starting files do not. The grader and the solution are never where the agent works.

## Running

```sh
Tests/Trials/run.sh ../ds4 Tests/Trials/tally ~/trials/files-1 5 nofiles files
```

The conditions are `nofiles` (commands only), `files` (the tools for files too, as in the app) and `carry` (also
the files used last, put back after each summary). The first one named is the one the others are held against.

- **At least five runs for each condition.** The model does not give the same answer twice: fewer runs find
  mistakes in the experiment, and nothing more.
- **The conditions take turns**, one run each, so that what changes during the hours of an experiment, such as
  the Mac getting warm, does not fall on one of them.
- **Nothing is touched meanwhile.** The exercise, the grader and the program stay as they were at the first
  run. Each run writes down which program and which exercise it used, and the summary refuses to compare runs
  that differ.
- **Every run is kept**, also the ones that went badly. A run is left out only when the experiment itself
  failed, such as the server not starting, and the log says so.

## What is counted, and what is read

Two kinds of finding, kept apart: in the log each has its own heading, and a reading is never written as if
it were a number.

### Counted by the program

The same for every run, with no person in between.

| Measure | What it says |
| --- | --- |
| **Solved**: runs where every check passes after the last request | The main one. Whether the work was done |
| Requests with full marks | Where on the way it went wrong |
| **Tokens written** by the model in the whole run, summaries included | The speed. Tokens and not seconds, which depend on the Mac |
| Steps, and steps that failed | How the agent worked; not good or bad in themselves |
| Pauses | How many times a person would have had to step in |
| Context used, summaries and the tokens they take | Whether the chat ran out of room |
| Files opened again after a summary, files carried over | What a summary costs afterwards. Files opened with a command are not seen |
| Tokens read anew | What the model had to read and ds4 did not still have in memory |
| Requests out of time, repeated steps | That something got stuck |

### Read by a person

What the numbers do not hold, taken from the chats of the runs:

- **Why a run failed**: the mistake, in a sentence, and whether the same one comes back in other runs.
- **How the steps read** in the chat: whether a person following along would understand what is being done.
- **How a tool is used**: as meant, around it, or not at all.
- **What the agent says at the end**: whether it matches what it did.

A reading is one person's, so it is written with what it rests on: which runs were read, how many showed the
thing, and a line from the chat. "The model wrote its plan and stopped, in 2 requests of 12
(`files-ledger-1` request 2, `files-ledger-3` request 3)" can be checked; "the model seems confused" cannot.
A reading can start the next question. It does not settle one by itself: when it matters, it is turned into
something the program counts, and measured.

## Reading the result

```sh
python3 Tests/Trials/summary.py ~/trials/files-1
```

- **Every run is shown**, then the middle value of each condition with the least and the most. No average
  without its spread.
- **Solved**: the summary says how often a split like the one found comes by chance alone (Fisher's exact
  test). Above 5 in 100 it is written as "could be chance", and nothing is claimed.
- **Tokens, and the other counts**: the summary says how often values set apart this much come by chance (the
  rank-sum test of Mann and Whitney, on every way to split the runs). Above 5 in 100, no difference is shown.
  Until the second experiment the rule was that the two ranges must not touch. It was changed before the third,
  because with more runs one odd run is enough to make ranges touch. What the older rule decided stays decided.
  For the tokens a run that was not solved is ranked after every solved one: it may have written less only because
  it did less. The middle value of the solved runs alone is printed too.
- **"No difference shown" is a result**, and it is not "no difference": with five runs only a large effect can
  be seen. The log says how many runs there were.

## After

The experiment is written in the log of [What helps the agent](../architecture/agent-effectiveness.md): the
date, the commit, the question, the conditions, the table, what was decided and why. A result that
disappoints is written like the others.

## What this cannot rule out

- **One model, few exercises.** What holds for these may not hold for other work or another model.
- **Exercises written by us**, after seeing earlier results. They may suit our changes without our meaning it.
  An exercise is frozen at its first measured run and gets a new name when it changes.
- **The same exercise, many times.** A change tuned on an exercise is then tried on one it has not seen.
- **One Mac.** See below.

## Where it was measured, and sending your runs

Everything in the log so far was measured on one Mac: a MacBook Pro with an M3 Max and 48 GB of memory, on
macOS 27. The grades and the tokens should not depend on the Mac; the seconds do, and what a smaller memory
does to a long chat is not known.

The whole suite, every exercise under the conditions you name, is one command:

```sh
Tests/Trials/run.sh ../ds4 all ~/trials/suite-1 5 nofiles files
```

It runs the model that the folder of ds4 is set up with, whichever that is, and each run writes its name
down: nothing in the suite is made for one model. Here it is always run with Mistral 5 Nano, the only one
this Mac holds. Five runs of `ledger`, `prefix` and `tally` under two conditions take about ten hours with it;
`folio` comes on top, up to an hour and twenty minutes a run,
and `folio-short`, its first two requests, up to forty minutes.

Runs from other Macs would help, and most of all runs with the larger models, which this Mac cannot hold or
runs too slowly to measure. What helps a small model may do nothing for a large one, or get in its way: a
tool that saves a small model from a quoting mistake is one more thing to read for a model that never makes
it. So every result in the log names its model, and a result is not carried from one model to another.

If the runs show that the models want different things, the app can give each its own: the switches the
experiments use, such as the tools for files, can be set model by model, as some settings of the engine
already are. Nothing is set that way today, because only one model was measured.

If you want to send some runs:

1. Run an experiment as above. It takes some hours, with the app closed.
2. Open an [issue on GitHub](https://github.com/NikZar/dwarfshell/issues) with what `summary.py` prints and
   the file `experiment.txt` of the folder, which names the commit, the model and the Mac.
3. If you can, attach the `trace.json` of each run. The `chat.json` files hold the whole chats: they contain
   the path of the folder on your Mac, so look at them before you share them.

A report that finds nothing, or that disagrees with the log, is as useful as one that agrees.
