# Getting started

From a Mac with nothing installed to the first reply, and then to the first project.

## What you need

- A Mac with Apple silicon and macOS 15 or later. Dictation, and Lima installed by the app, need macOS 26.
- Memory for the model. Dwarfshell is developed on a Mac with 48 GB, with the smallest file of Mistral 5 Nano, which
  takes about 34 GB. ds4 recommends 64 GB or more. A model that does not fit is read in part from the disk, and is slower.
- About 45 GB of free disk for that model and the virtual machine, which takes about 8 GB. Other models are larger.

## 1. Install the app

**[Download Dwarfshell](https://github.com/NikZar/dwarfshell/releases/latest/download/Dwarfshell.dmg)**, open the file and drag
the app into Applications. It is signed and approved by Apple, so it opens like any other. [ds4](https://github.com/antirez/ds4),
the engine that runs the model, is already inside.

To build it yourself instead, see [Building](../development/building.md).

## 2. The first steps

The first time it opens, the app says what it does, in four short steps.

![The first steps: why the app exists](../images/mac/welcome.png)

Right after the welcome it suggests the version of Mistral 5 Nano that suits the memory of the Mac. "Other models" lists
the rest, each with its size, whether it fits in the memory, and whether it was tested with Dwarfshell. Read the license,
linked there and in [CREDITS.md](../../CREDITS.md), then press "Download the Model".
Later you can add other models and change the one in use: see [The model](customization.md#the-model).

![The choice of the model](../images/mac/welcome-models.png)

- It can take hours. You can pause it: what has arrived stays, also if you quit.
- At the end the app checks the file against the fingerprint of the original, and loads it.
- When the icon turns white, the model is ready.

The "Help" menu shows the first steps again, whenever you want.

**With a ds4 of your own.** If the app finds one with its model in a folder next to it, or in `~/ds4-stack`, it uses that.
You can also choose the folder in the settings, "AI model", and go back to the included one there.

## 3. Your first chat

Write a message and press Return. For chats this is all: nothing else has to be installed.

![A chat without a project](../images/mac/chat.png)

More about chats is in [Chats](chats.md).

## 4. Your first project

In a chat the model only writes. In a project it becomes an agent: it runs commands, writes files and
shows you what it did. There are two kinds of project, and you choose when you make one.

| | Isolated project | Light project |
| --- | --- | --- |
| Where the agent works | In a virtual machine, away from the Mac | On the Mac, in one folder that you choose |
| What it needs | Lima and the virtual machine, about 8 GB, installed by the app | Nothing |
| How strong the wall is | Another computer | Only the rules of macOS |
| Good for | Code you do not trust, experiments, anything from the Internet | Your own files, quick jobs, the tools of the Mac |

![The step of the first steps about where the agent works](../images/mac/welcome-projects.png)

**An isolated project.** While the model downloads, the step "Where the agent works" can prepare the virtual
machine: "Prepare the Virtual Machine" installs [Lima](https://github.com/lima-vm/lima) and creates the machine in
one go, before any project exists. Then, in a new chat, open the menu under the message, choose "New project…",
give it a name and keep "Isolated project". If you did not prepare the virtual machine in the first steps, choose
"Create the virtual machine…" and confirm. Either way the app installs the rest by itself, inside the virtual
machine and not on the Mac: Ubuntu, LXD, Workshop and mitmproxy. It takes several minutes, only once.

Later, "Install Lima" is also in "Status" and under the message: the app downloads the official release, checks
its fingerprint and puts it in `Lima` in the [data folder](../architecture/data.md#the-data-folder), about 115 MB.
This needs macOS 26. On an older one use [Homebrew](https://brew.sh): `brew install lima`. A Lima from Homebrew
is always used first.

**A light project.** In "New project…" give it a name, choose "Light project", then a folder of the Mac. There is
nothing to install. Read [what holds the agent](../architecture/light-projects.md), and what does not, before you
choose a folder with files you care about.

![The window for a new project](../images/mac/new-project.png)

To check it, ask in the project: "Create a file hello.txt and show me what is in it". The command
appears in the chat and runs in the project.

## Where to go next

- [Projects](projects.md): what the panel on the right shows.
- [Permissions](permissions.md): when the app asks you, and how to change it.
- [If something does not work](troubleshooting.md).
