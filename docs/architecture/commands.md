# A command, from proposal to result

```mermaid
sequenceDiagram
    participant M as Model
    participant A as Dwarfshell
    participant U as You
    participant W as Workshop
    participant G as Guardian
    M->>A: proposes a command
    A->>W: copies the files, if it is the first of the request
    opt Asks every time
        A->>U: shows the exact text
        U->>A: Run
    end
    A->>W: starts the command
    W->>G: asks for a site
    alt Blocked by you, or dangerous
        G-->>W: block, without asking
    else Within the project's choice for the web
        G-->>W: page
    else To be decided
        G->>A: may I?
        A->>U: shows the site, the kind of access and whether you often allow it
        U->>A: once, always, no or always block
        A->>G: answer
        G-->>W: page, or block
    end
    W-->>A: result
    A-->>M: result, treated as data
```

In a light project the workshop is the fence, and the guardian is the filter inside the app: see [Light projects](light-projects.md).

## Correcting the agent while it works

What you write in a chat while its agent works is a correction: "use blue, not green". The agent reads it
before its next step, without stopping and starting again. Command-Return, or "After this work" on the
waiting message, keeps it for the end instead, as a new request. "Stop" still ends everything at once.

```mermaid
sequenceDiagram
    participant U as You
    participant A as Dwarfshell
    participant M as Model
    participant W as Workshop
    M->>A: asks for three commands
    A->>W: starts the first
    U->>A: writes a correction
    Note over A: waits: "Enters at the next step"
    W-->>A: result of the first
    A-->>M: result of the first
    A-->>M: the other two: not executed, the user wrote a correction
    A->>M: the correction, at the end of the chat
    M->>A: goes on, knowing it
```

- **When it enters.** The command that is running ends first. The others of the same reply do not start,
  and each gets its result, "Skipped for your correction". While the model thinks or writes, the
  correction enters when that reply ends. Nothing is cut short: for that there is "Stop".
- **Nothing is read again.** The correction is added at the end of the chat, as a message of yours, so
  the model keeps all it has already read.
- **Never a yes, never a no.** While a command or a site waits for your answer, what you write waits
  too: "Enters after your answer". Only the buttons answer. When something is written, the question
  about a command offers "Decline and Send What You Wrote": a no, with what to do instead.
- **The same request.** A correction does not start a request: the copy of the files, the recap, the
  limit of commands and the limit of sites stay with the message that started the work.
- **In the chat.** Until the agent reads it, the message waits above the box, where you can still edit
  it or keep it for later. Then it takes its place among the commands, where it entered, marked
  "Read by the agent while it worked".

From an iPhone it is the same: a touch on "Send" corrects, holding it offers to wait for the end, and
the question about a command has "Decline and Send What You Wrote". The Mac and the iPhone still speak
version 1: these are values that may be missing, so an iPhone app 0.1.0 goes on working with a new Mac.
From there a message sent while the agent works is a correction too, shown as an ordinary message.

## When it asks

Each project has its own choice, saved on the Mac:

| Choice | The app asks |
| --- | --- |
| **Works on its own** (default) | For the web, as chosen for the project, and for the actions of the [doors](doors.md) you have not unlocked. Commands run on their own |
| **Asks every time** | Before every command too |

A light project starts with "Asks every time", whatever the starting values.

Either way the agent of an isolated project never touches the Mac, and that of a light one stays in its folder. On its own, it also asks when it cannot copy the files, and every 25 commands of the same request
(or 10, or 50). A request can ask 10 questions about sites at most: after that, the answer is no.

In the settings (⌘,), "Chats and projects" holds all the starting values. For a chat, how much it
reasons. For a project: the confirmations, the web (only chosen sites, or reading all of it), the
package sites, the site packs and whether it is pinned. Chats and projects you already have do not
change. "Open web, not safe" cannot be a starting value: you choose it in one project, after its warning.

If you take the package sites away, no command runs in a new project until the guardian has closed
them. What gives more access does not hold commands back: if it fails, the app tries again later.

```mermaid
flowchart LR
    start[("Starting values,<br/>kept on the Mac")] -->|"reasoning"| chat["New chat"]
    start -->|"confirmations, pin"| project["New project"]
    start -->|"web, package sites,<br/>site packs"| guardian["Site guardian"]
    guardian -->|"once the project is ready"| project
    you(["You"]) -->|"change one later"| chat
    you -->|"change one later"| project
```
