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

![An isolated project, after a request](../images/mac/isolated.png)

A project never changes from one kind to the other. The details are in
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
| What it may do | Sites, Keys, Doors |

A green dot means that something is on, an orange one that something needs a look. A light project has no
Browser, Repository or Keys.

### Activity

What the agent did, in this chat or in the whole project: the commands, the sites it reached or tried, and the
files that changed. Click a command to see its details.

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
