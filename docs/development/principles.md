# How a change is judged

These are the rules by which a change to Dwarfshell is kept or taken away. They are ours: ds4 does not
state them.

## A change is kept when

1. **It makes the agent do better**, as far as a measure can show: see
   [What helps the agent](../architecture/agent-effectiveness.md) for how that is measured.
2. **Or the results are the same and the app is better to use.** A change does not have to raise a grade
   to stay.

## What "better to use" means

Some of these are counted and some are read by a person in the chats of the runs:
[Measuring a change](measuring.md) keeps the two apart.

- **Easier to read.** The steps in the chat say what is done, in few words.
- **Clearer questions.** When the app asks before a step, you see exactly what will change.
- **Fewer fragile steps.** Less of what fails for a quote in the wrong place.
- **Faster.** What counts is how many tokens the model writes to finish the work, and how many times you
  have to step in. Tokens are counted and not seconds, because seconds depend on the Mac the model runs on:
  the same work takes the same tokens everywhere. A change that makes the model write more has to give
  something back for it.

## A change is taken away when

- the results get worse, or
- it gives nothing to the agent and nothing to the person using the app.

When a change helps on one side and costs on another, such as clearer steps for more tokens, the numbers of
both are written down and the choice is made by a person, not by the rule.
