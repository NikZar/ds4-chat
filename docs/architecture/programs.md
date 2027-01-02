# Running programs

Some programs must stay on: the preview of a site, a test runner that watches the files. The model has a second tool for
them, with which it starts, reads and stops a named program. In the code, and for the model, it is a "session": the app does not say so, because the word
makes one think of a conversation. A running program belongs to the project and not to the chat, and goes on
between one request and the next.

```mermaid
stateDiagram-v2
    [*] --> Asked: the model proposes it
    Asked --> [*]: Decline
    Asked --> On: Run, or at once if the project works on its own
    On --> On: the model or you read its output
    On --> On: a copy of the files (a light one waits meanwhile)
    On --> Ended: by itself
    On --> Ended: Stop, from you or the model
    On --> Ended: two hours without activity
    On --> Ended: files put back, project deleted, VM changed
    On --> Ended: Dwarfshell closes, or crashes
    Ended --> [*]
```

- "Running programs", in "Activity" in the panel on the right (⌥⌘A), lists them, with "Stop". With the panel
  closed, its button has a green dot. A click on one opens "Programs": what each one writes, as plain text. It is a mirror:
  nothing you type there reaches the program.
- Starting one asks like a command, and counts as one. Reading and stopping never ask.
- A project can have 3 running programs, and the app 8 in all. Of what they write the app keeps the latest part, in memory only.
- A running program gets no keys and does not ask for sites: it reaches only those already allowed. In an isolated project the guardian tells the projects apart, not their programs: while a command runs, it can also ask you about
  a new site that a running program wants.
- A note after your message tells the model which programs are running, only when something has changed.
- The program lives as long as a pipe to the app is open, so it ends even when the app has no time to close it.
- Chats begun before this tool existed do not have it: the instructions of a chat never change. Start a new one.

In an isolated project the commands of the agent reach a running program on `localhost`, while your browser does not. "Programs" says so under a program
that is on, and offers to write the request for the agent in the message box: a port opened from the workshop to the Mac would be a second way out, so there is none. For the port of a
light one see [Light projects](light-projects.md).
