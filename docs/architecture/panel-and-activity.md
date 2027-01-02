# The panel of a project, and activity

## The panel of a project

The panel on the right (⌥⌘A) holds everything about the project of the open chat. The icons on top choose what it shows; the one
that is open has its colours, and the panel never changes section by itself.

| Group | Sections |
| --- | --- |
| What happens now | Activity, Programs, Browser |
| What the project is made of | Files, Versions, Repository |
| What it may do | Firewall, Keys, Doors |

Each section has its own colour (`ProjectSection.tint`), none of them orange, which says that something needs a look. Its icon takes it when
the section is open or under the pointer. A green dot means that something is on, an orange one that something needs a look. A light project has no Browser, Repository or Keys.

Two orange dots are news, not states: they tell what happened since the user last had that section in front of them, and go out when they look.

| Dot on | What lights it | Where it is counted |
| --- | --- | --- |
| Activity | A command that the app stopped for its time | `ActivityEntry.stoppedForTime`, from the chats, since "Activity" was last open. Counted when the engine passes from one step to the next, not at every word the model writes |
| Firewall | A site refused, but not by the user's own no or list, and not a part of a page from another site | `VisitedSites.refusedUnseen`, by the clock of the guardian's log, since "Activity" or "Firewall" was last open |

A command that ends with an error lights nothing: an agent meets many and tries again, and a dot that is almost always on says nothing.
The dot on "Firewall" comes from the list the panel already reads for "Activity" and for the drawing, and no more often than that: with the
drawing closed and another section open, a site refused shows when the list is next read. Both are kept in memory: a new start of the app begins without news.
The name of the project under the message opens the panel on "Files". What you start there, like a copy, a sign-in or a message for the repository,
goes on while you look at another section.

"Open in a window", in "Browser", moves the agent's page to a window of its own, also on another screen. Closing it brings the page back to the panel.
"Programs" and "Repository" have it too, beside their name (`SectionWindow`): what a program writes and the changes of a repository are wider than the panel.
Unlike the browser, whose picture is in one place at a time, these show the same thing in the window and in the panel, from the same state in `AppModel`.

The drawing of where the agent works keeps its size, and the section under it gives way and scrolls. Under 700 points of height the panel has no room for both:
the drawing does not show, and the line does not open and says why under the pointer, without looking switched off. The preference `showsIsolation` is not touched, so a taller window shows the drawing again.

## Where the agent works

Under the name of the project, `IsolationLine` says the kind of project and the state of its place, above a drawing of it that a click
on the line closes.
Both are drawn from one value, `IsolationStatus`, which `AppModel.isolation(of:)` builds from what the app already holds.
Nothing is asked of the virtual machine to draw them: when the drawing appears, and each time the agent comes to rest, it asks
once for the state of the environment and, with the agent at rest, for the space of the virtual machine.

| What is shown | Where it comes from |
| --- | --- |
| The state of the place | `WorkshopSetup`, the same that the card of the environment reads |
| "Ready" | Only when the environment is ready and the virtual machine was not found off at the last measure |
| The web | The choice read from the guardian; until it has answered, the tower says only its name, "Firewall" |
| Programs and browser | The running sessions of the project |
| Keys and doors | The settings of the project; a door that needs access has an orange dot |
| Versions, and how full the virtual machine is | The last measure of the space, so only with the virtual machine on |

The number of allowed sites is not shown: the app does not hold it outside "Firewall". The line has no button to prepare the
environment: the card of the environment is below it, once, in the sections that do not show it themselves.
A state that is not known is grey, never green.

### What happens now

While the agent works in the project, the drawing shows where. `AppModel.live(of:)` builds an `IsolationLive` from what the engine
holds: its activity, the project of the chat it works in, the command it asks about or runs, and the sites that wait for an answer.
It never reads what the model is writing, which changes at every word. The work of another project gives nothing.

| What the engine holds | What moves |
| --- | --- |
| Reading, reasoning, answering, summarizing | A dashed line runs around the app: the model runs on the Mac |
| Waiting for a yes to a command | The same line, still and orange |
| A command runs | The line runs around the workshop, or the folder of a light project |
| A program is started, read or stopped | Around its cube |
| A door is used | A stretch runs from the app to the Internet, never from the workshop |
| The files are copied or put back | Around the copies or the place, with a stretch between the two |
| A site waits for an answer | A still orange line around the way out, and its name in the note |
| A site was reached or refused | A stretch runs once from the way out to the Internet, or the way out lights in orange |

The last row is the only one that is late. The sites come from the list of the guardian, or of the filter of a light project,
which `VisitedSites` reads again and again. The panel owns one such list for "Activity" and for the drawing. It is read while
"Activity" shows, and while the agent works in the project with the drawing open: when a command starts, every two seconds
while it runs, when it ends, and every ten seconds otherwise. What the list holds at its first reading is the past: only an access later than those, by the clock of the list,
runs in the drawing.

What moves is not drawn by the app at every moment. `IsolationDrawing.pulses` says which lines there are, as a list of `Pulse`, and
`PulseLayers` (`IsolationPulses.swift`) puts each on a layer of its own that the system animates by itself: the dash that runs, the
stretch along a line, the access that passes once. A line that goes on keeps its layer when the others change, so it keeps its pace.
At rest there are no such layers. A line that waits for the user has no animation; with reduced motion none has, and what would run
along a line stands halfway. A dash runs around the edge of a part in one line, so no side is drawn twice.
The colour of a part still means the pointer or the open section, so the work is told by a dashed line and
not by a colour: the line has the colours of the app's icon for the model, a command and a question.

The note under the drawing is a card. While the agent works its edge has the colour of the line that runs, and a large icon says what is
being done: reading, reasoning, writing, summing up, a yes to give, a command, a program, a door, the copies, a site (`IsolationLive.icon`).
For a part under the pointer the card has the icon and the colour of the section it opens, paler, and orange when the web is open.
Nothing in the card moves. It changes colour only when one thing gives way to another.

Two things were learned the hard way, with a model at work on the same Mac. While the model holds the graphics memory, a picture
of the window that the system has to put together again can come out broken: the whole panel in magenta, or in stripes, for one frame.

- **The shadow of a card is cast by a plain shape behind it** (`card()` in `WindowLayout.swift`), not by the card. A shadow on the
  card is worked out from all that is in it: the panel was one layer with a shadow and 107 layers inside, put together again each
  time one of them changed. With something that moves in it, that is many times a second. Measured on the same request, with
  the pointer moving over the panel: 8 broken pictures of 263 with the shadow on the card, none of 344 with the shadow behind it,
  apart from one black picture that may have been the taking of the picture itself. The card of the chat had the same shadow and
  was never seen broken, so the shadow is what the measure points at, not a proof of why.
- **Nothing in the panel is drawn again by the app many times a second.** The first form of these lines was, thirty times a second;
  it was moved to layers of the system first, which alone did not cure it.

To look for such a thing again: the layers of the window can be listed from `contentView`, with their shadows, masks and number of
layers inside, and the app can take pictures of its own window while the agent works. That is how these were found; neither is kept.

One layer above the drawing knows which part is under the pointer: the parts are a list of outlines, the ones in front first, and the
same list serves the note and the click. `note(of:)` writes the note of a part from the status alone: what the part is, in a sentence taken
from these pages, and what the app knows of it. A place that is not ready says why in the words of the place itself. A part is grey at
rest and takes the colour of its section under the pointer or while that section is open; the open web is orange whatever is lit.
The files are a part of their own inside the place, in front of it for the pointer. They show only when the place is ready: until then "Files" lights the place instead.
A drag to the side turns the scene around the middle of its plate, as far as the hand goes, and it stays as it is left:
`AppModel.drawingTurn` holds the turn for all the projects until the app is closed, and nothing of it is saved. Let go within 6 degrees of the
first view it goes back to it, and so it does, the short way, with the arrow at the top left.
It is no 3D engine: `Iso.point` turns each spot before it lays it on the page, `Iso.sides` takes the sides of a box that look at the
user, and `Iso.backToFront` says what to draw first, from where each box stands. The last one needs boxes that do not cut into each
other: a new part of the scene must stand clear of the others, or hold them as the workshop does. `IsoTurnTests` tries every degree.
The workshop is a box of glass, drawn in two halves with what is in it between them, so its files and programs are in sight from
every side; a light project keeps its dashed fence. The names go while the
scene moves; "Internet" and "Your Mac" are at the corners and stay. Up to 16 degrees the other names have the places chosen by hand for the
first view. Past that `IsoNames` finds them one, at the left or the right edge: never over another name, near their part, and off the
blocks where it can. It measures the words, because every language has its own, and it works only when the scene stands still. `Turning` draws the scene at each step of the way back; with
reduced motion it goes back at once. While the hand moves, and for about half a second after, the drawing is made again at each step: the
one exception to what was learned above, and only for as long as the user pulls. What runs keeps its layer and its pace, and takes the
turned path.
The names above the drawing carry the same note as a hint for VoiceOver, since pointing needs a pointer.

The drawing follows the architecture and not the other way round: one virtual machine for all the projects, one workshop for each,
the copies of the files outside the workshop, the keys at the way out and not inside, the doors from the app. A light project is
drawn without a virtual machine, with a dashed fence, because its separation is weaker. If one of these changes, the drawing changes with it.

## Activity

"Activity", the first section of the project's panel, sums up what the agent did, in this chat or in the whole project. Each row leads somewhere.

| Row | A click | What it must not do |
| --- | --- | --- |
| A command | Opens its details: the command, how it ended, the sites it reached or tried, and the result as the model read it, which is the text of its message in the chat (`ActivityEntry.result`, not a new field of what is saved) | |
| A site | Opens "Firewall". A site that was blocked is handed over through `AppModel.siteToAdd` and written in the field there | Allow anything: the user presses "Allow", and the alert for a dangerous site is there |
| A changed file | Chooses it in "Files" with its folders open, as a file card of the chat does (`AppModel.reveal`) | Anything for a deleted file, which has nowhere to go |

A command that the app stopped for its time says so in its details, here and in the chat: a command has two minutes in a workshop and in a light project alike, and longer work belongs in a program that stays on.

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
