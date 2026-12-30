# The panel of a project, and activity

## The panel of a project

The panel on the right (⌥⌘A) holds everything about the project of the open chat. The icons on top choose what it shows; the one
that is open has its colours, and the panel never changes section by itself.

| Group | Sections |
| --- | --- |
| What happens now | Activity, Programs, Browser |
| What the project is made of | Files, Versions, Repository |
| What it may do | Sites, Keys, Doors |

A green dot means that something is on, an orange one that something needs a look. A light project has no Browser, Repository or Keys.
The name of the project under the message opens the panel on "Files". What you start there, like a copy, a sign-in or a message for the repository,
goes on while you look at another section.

"Open in a window", in "Browser", moves the agent's page to a window of its own, also on another screen. Closing it brings the page back to the panel.

## Activity

"Activity", the first section of the project's panel, sums up what the agent did, in this chat or in the whole project. Click a
command to see its details and the sites it reached or tried.

| Section | Where the data comes from |
| --- | --- |
| Running programs | From the app, for the whole project, only while some are on |
| Commands | From the chats: deleting a chat removes them |
| Network | From the guardian's log, which the agent cannot change |
| Changed files | From the comparison, made in the VM, between the project and the copy taken before the request |

Files are updated at the end of each request. They also include what you change in the meantime; they do
not say which files the agent only read. Installed packages and caches are counted, not listed. If you
go back to an earlier version, the undone changes disappear.

**The recap.** At the top of "Activity", or from the light bulb under a reply, you can ask what a request has led to: the
result, a drawing of how its parts fit together, the choices the agent made and what is worth a look. The model writes it from the
request, the reasoning, the commands with their results and the reply, shortened when they are long, so it can be wrong. The commands and
the changed files below it are counted by the app.

`ds4-server` holds one conversation at a time, so `ChatEngine` has two lanes. Messages, commands and compaction come first. A
recap starts only when they have nothing to do, stops when you send a message, and starts again from the beginning later. It is a separate request
without tools: the agent never reads it, and it takes no room in the context of the chat. The server puts the chat
aside on the disk and takes it back at the next message, in about a second. For the drawing the model writes lines such as `orders page -> export.py: filters`,
and the app draws them; a line that it cannot read is left out.
