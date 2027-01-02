# Projects

A project is where an agent works. It has its own files, its own chats and its own permissions.
The model has two tools there: proposing a command, and keeping a [program running](programs-and-browser.md).
The app always shows the exact command.

![A project: the chat, and the panel on the right](../images/mac/project.png)

## Isolated or light

| | Isolated project | Light project |
| --- | --- | --- |
| Where commands run | In the project's own workshop, inside a virtual machine | On the Mac, each inside a fence of macOS |
| What the agent sees | Only the folder of the project, in the virtual machine | Only the folder you chose, and macOS to read |
| The web | Through the site guardian, which tells reading from sending | Through a filter in the app: a yes covers both |
| It starts with | "Works on its own" | "Asks every time" |
| It also has | The agent's browser, repositories, keys, site packs | The tools already on your Mac |
| A command has | Two minutes, then the app stops it | The same |

![An isolated project, after a request](../images/mac/isolated.png)

An isolated project has no graphics card: the virtual machine does not see the one of the Mac, so what runs
there computes on the processor. A project never changes from one kind to the other. The details are in
[Isolated projects](../architecture/isolated-projects.md) and [Light projects](../architecture/light-projects.md).

## Making one

In a new chat, open the menu under the message and choose "New project…". Or use the button next to the pinned
projects in the sidebar.

![The window for a new project](../images/mac/new-project.png)

The window asks in three short steps.

1. Give it a name. You can also choose a color and an icon.
2. Choose "Isolated project" or "Light project".
3. For a light one, choose a folder. The app refuses folders that are too wide, such as the whole
   Documents, and says why.
4. For an isolated one, you can start from a repository on GitHub: see [Going back](going-back.md).

## The panel on the right

The panel (⌥⌘A) holds everything about the project of the open chat. The icons on top choose what it shows.
The name of the project under the message opens it on "Files". The panel never changes section by itself.

| Group | Sections |
| --- | --- |
| What happens now | Activity, Programs, Browser |
| What the project is made of | Files, Versions, Repository |
| What it may do | Firewall, Keys, Doors |

Each section has a colour of its own: its icon takes it when the section is open, or under the pointer.
A green dot means that something is on, an orange one that something needs a look. Two orange dots tell what
happened since you last looked, and go out when you look: on "Activity", a command that the app stopped after
its two minutes; on "Firewall", a site that was refused without your saying so, such as a question that nobody
answered in time. A command that ends with an error lights nothing: an agent meets many, and tries again.
A light project has no Browser, Repository or Keys.

"Programs" and "Repository" have "Open in a window" beside their name: the same thing in a window as large as
you like, for what a program writes and for the changes of a repository, which are wider than the panel.

### Where the agent works

Under the name of the project a line says which kind of project it is and the state of its place.

| The line says | It means |
| --- | --- |
| Ready | The place is there: the agent can work |
| Checking… | The app has not looked yet |
| In line, Preparing… | The environment is being prepared, after another one or now |
| Off | The environment must be prepared, or the folder of a light project is not found |
| No virtual machine | The virtual machine does not exist yet |

On the right of the line are the programs that are on, the keys and the doors of the project: a click opens
their section. In a narrow panel the keys and the doors give way to what is on. When the place is not ready,
the card to put it right is just below, in every section.

Under the line is a drawing of the place. A click on the line closes it, and opens it again.

![The drawing of an isolated project](../images/mac/isolated-status.png)

For an isolated project it shows your Mac with the app on it, the virtual machine, and in it the workshop of
the project with its files and what is on. The copies of the files stand outside the workshop, where the agent
cannot reach them. The tower in the wall is the firewall, the only way to the Internet, and the keys stay there; it is green,
or orange when the web is open. The doors start from the app, not from the workshop. What is off or missing is
a dashed outline.

![The drawing of a light project](../images/mac/panel-status.png)

A light project has no virtual machine: the folder is on the Mac itself, with the fence of macOS drawn as a
dashed line around it and the filter of the app beside it. It is a weaker separation, and the drawing shows it.

Point at a part, or at its name: under the drawing a note says what it is and what the app knows of it, such
as how the project reaches the web or how full the virtual machine is. A click opens its section. The parts
are grey; a part takes the colour of its section under the pointer, and keeps it while that section is open,
so the drawing also says where you are. The small block inside the workshop, or inside the folder of a light
project, is its files: with "Files" open it is the block that has the colour, not the place
around it. The open web stays orange whatever you point at.

Drag the drawing to the side to turn it, all the way around if you like. The names go while it turns, and find
their place when you let go. It stays as you leave it, for every project, until you close the app. The arrow at
the top left takes it back to the first view.

While the agent works in the project, the drawing also shows where the work is. A dashed line runs around the
part that is busy: Dwarfshell while the model reads, reasons or writes, the workshop while a command runs, a
program while the agent starts or reads it, the copies while the files are copied or put back. A short stretch
runs from Dwarfshell to the Internet while a door is used, and from the way out to the Internet when a site is
reached; a site that is refused lights the way out in orange for a moment. A dashed line that stands still, in
orange, waits for you: around Dwarfshell for a command, around the way out for a site. With nothing under the
pointer, the card under the drawing says what is happening, in the words of the chat, with an icon for each kind
of work: its edge is blue while the model works, yellow for a command, a program, a door or the copies, and orange
when it waits for you. The work of another
project does not move this drawing.

What the app does itself shows at once. The sites reached show a little late, because their list is read
again and again: a site that a command reaches shows within two seconds, and one that a program left on
reaches while the model thinks, within ten. All of them stay in "Activity". With "Reduce motion" on in the
settings of the Mac nothing runs: the lines stand still.

The drawing keeps its size. In a window too low to hold it and the section under it, it does not show, and the
line says so when you point at it: make the window taller to see it again. Your choice to keep it open stays.

### Activity

What the agent did, in this chat or in the whole project: the commands, the sites it reached or tried, and the
files that changed. Each row leads somewhere:

- **A command** opens on its details: the whole command, how it ended, the sites it reached and what it answered,
  as the model read it. One that the app stopped says why: a command has two minutes, and longer work goes in a
  [program that stays on](programs-and-browser.md).
- **A site** opens "Firewall". A site that was blocked is written in the field there, and you choose whether to
  allow it: nothing is allowed by the click.
- **A file** is chosen in "Files", with its folders open. A deleted one has nowhere to go.

At the top of "Activity", or from the light bulb under a reply, you can ask for a recap of a request: the
result, a drawing of how its parts fit together, the choices the agent made and what is worth a look.
The model writes it, so it can be wrong; the commands and the changed files below it are counted by the app.

### Files

![The files of a project](../images/mac/panel-files.png)

The folders of the project, one inside the other.

- In a light project the files are on your Mac: a right click shows one in the Finder.
- In an isolated project they are in the virtual machine. The section copies files and folders between Mac and
  project, 1 GB at a time at most, and a right click can put a copy in Downloads. No folder of the Mac is
  shared with the virtual machine, and only you can start a copy.

### Versions

![The versions of a project](../images/mac/panel-versions.png)

A copy of the files, taken before each request. See [Going back](going-back.md).

## The look of a project

Right click on a project in the sidebar: "Customize…" changes its name, color and icon, "Add to Pinned" keeps it
at the top, and "New chat in this project" starts a chat there.
Drag a project onto the pinned ones to pin it, or drag a pinned one away.

## Deleting a project

Right click on it, "Delete the project…", and type its name to confirm. Its environment, files, copies, chats,
sites and keys go for good; a repository on the Internet stays as it is. Of a light project the app deletes
its copies, the sites and the caches: your folder stays as it is.
