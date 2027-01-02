# Dwarfshell

**Chat with an AI that runs on your Mac, and let it work inside a closed box.**

Dwarfshell is a native macOS app for [ds4](https://github.com/antirez/ds4), the engine that runs language models on
your own computer. No account and no subscription: the model runs on the Mac, and chats work without the Internet too.
In a project the AI becomes an agent that runs commands and writes files, in a place where it cannot touch
the rest of your Mac.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/mac/hero-dark.png">
  <img src="docs/images/mac/hero.png" alt="A project in Dwarfshell: the chat with a chart drawn by the app, and the panel with what the agent did">
</picture>

**[Download Dwarfshell](https://github.com/NikZar/dwarfshell/releases/latest/download/Dwarfshell.dmg)** · [iPhone beta](https://testflight.apple.com/join/nwP9z3yB) · [Getting started](docs/guide/getting-started.md) · [User guide](docs/README.md) · [Architecture](docs/architecture/overview.md)

## What you can do

### Chat, on your Mac

Ask, attach a file, dictate. The model reads and writes text on your computer: nothing is sent to a service.

![A chat without a project](docs/images/mac/chat.png)

### Let an agent work, and see everything it does

In a project the agent proposes commands, and the app shows the exact text of each one. You choose, project by
project, whether it works on its own or asks every time.

![The app asks before a command](docs/images/mac/command.png)

### Decide what goes out

A project reaches only the sites you allow. For a new one the app asks you, and you answer once, always or never.

![The app asks before a new site](docs/images/mac/site-isolated.png)

### Go back

Before each request the app copies the files of the project, so every request can be undone. The panel on the
right shows the commands that ran, the sites they reached and the files that changed.

![The versions of a project](docs/images/mac/panel-versions.png)

### Follow it from an iPhone

A paired iPhone reads the chats, writes to the agent and answers its questions with Face ID. The two talk
directly, without a server. The app is a [beta on TestFlight](https://testflight.apple.com/join/nwP9z3yB), open to anyone.

<p>
  <img src="docs/images/iphone/home.png" alt="The chats of the Mac, on the iPhone" width="230">
  <img src="docs/images/iphone/chat.png" alt="A chat on the iPhone" width="230">
  <img src="docs/images/iphone/ask.png" alt="A command that waits for a yes, on the iPhone" width="230">
</p>

More in the [user guide](docs/README.md): [programs that stay on and the agent's browser](docs/guide/programs-and-browser.md),
[repositories](docs/guide/going-back.md), [keys and doors to other services](docs/guide/permissions.md),
[customization](docs/guide/customization.md).

## Getting started

You need a Mac with Apple silicon, macOS 15 or later, memory for the model (48 GB or more) and about 45 GB of free disk.

1. **[Download Dwarfshell](https://github.com/NikZar/dwarfshell/releases/latest/download/Dwarfshell.dmg)**, open the file
   and drag the app into Applications. It is signed and approved by Apple. ds4 is already inside.
2. **Download the model.** The first steps suggest the version that suits your Mac: press "Download the Model".
   It can take hours, and you can pause it. When the icon turns white, write a message.
3. **Make a project**, when you want an agent. "New project…" asks for a name and for the kind of project:

| | Isolated project | Light project |
| --- | --- | --- |
| Where the agent works | In a virtual machine, away from the Mac | On the Mac, in one folder that you choose |
| What it needs | About 8 GB, installed by the app | Nothing |
| How strong the wall is | Another computer | Only the rules of macOS |

A light project is a thinner wall, and never the starting choice.

The whole path, with pictures, is in [Getting started](docs/guide/getting-started.md). If something does not
work: [troubleshooting](docs/guide/troubleshooting.md). To build the app yourself: [Building](docs/development/building.md).

## How it protects you

The idea: the agent works freely inside a closed box, and everything that goes in or out passes
through a point that you control.

```mermaid
flowchart LR
    you(["You"]) <-->|"messages, and a yes or a no"| app["Dwarfshell"]
    app <-->|"text"| model["The model, on your Mac"]
    subgraph box["Closed box: a virtual machine, or a fence of macOS"]
        agent["The agent's commands<br/>and the files of one project"]
    end
    app -->|"commands"| agent
    agent -->|"results"| app
    agent -->|"the only way out"| guard["Site guardian"]
    guard -->|"asks about a new site"| app
    guard -->|"only the sites you allow"| internet(("Internet"))
```

| Layer | What it does | In depth |
| --- | --- | --- |
| A virtual machine | Keeps everything the agents run away from the Mac | [Isolated projects](docs/architecture/isolated-projects.md) |
| A workshop for each project | Keeps the projects away from each other | [Isolated projects](docs/architecture/isolated-projects.md) |
| A firewall and a filtering proxy | Leave one way out to the Internet, with the sites you choose | [How the guardian decides](docs/architecture/guardian.md) |
| A fence of macOS, for light projects | Holds the agent in one folder of the Mac. A thinner wall | [Light projects](docs/architecture/light-projects.md) |

A few things worth knowing, each with its own page:

- **The model runs nothing.** It proposes text; the app decides what runs, and where. → [A command, from proposal to result](docs/architecture/commands.md)
- **The agent never sees your keys.** A command gets a placeholder, replaced only on the way to the right site. → [Keys](docs/architecture/keys.md)
- **Services ask before every action.** Notion, Figma and other MCP services are used through doors that you open. → [Doors](docs/architecture/doors.md)
- **The agent has tools made for a small model.** It reads and changes files with tools that answer exactly, and the app stops it when it repeats itself. → [What helps the agent](docs/architecture/agent-effectiveness.md). Measured on one Mac so far: [runs from yours are welcome](docs/development/measuring.md#where-it-was-measured-and-sending-your-runs)
- **Every request can be undone**, and code goes to GitHub only when you send it. → [Going back, and repositories](docs/architecture/versions-and-repository.md)
- **An iPhone can allow, never widen.** Each yes is signed for one exact question. → [From an iPhone](docs/architecture/iphone.md)
- **Your data stays on the Mac.** → [Where the data is](docs/architecture/data.md) and [Privacy](PRIVACY.md)

The map of the whole system, and every other part, is in the [architecture overview](docs/architecture/overview.md).

**Its limits.** Dwarfshell is a first attempt: it is made with care, but it has not been reviewed by security
experts. The engine itself is not in the box: `ds4-server` runs on the Mac as a normal program, reachable only
from the Mac itself, and there by any program unless the ds4 in use can ask for a key (see
[Who can use the model](docs/architecture/engine.md#who-can-use-the-model)); it runs no commands, it only reads and writes text. A site you allow must be considered a
possible way out for the files of that project. Each page of the architecture says what that part cannot stop.

## The name

A Dyson shell is an imagined structure built around a star to use its energy. Here the star
is a dwarf, ds4 (DwarfStar), and Dwarfshell is what is built around it: the power comes from the engine,
the shell puts it to use and keeps what it feeds under control.

![The states of the icon, light and dark](icon/states.png)

The icon tells what the app is doing: the fire tells about the engine, the monolith speaks to you.
[The icon](docs/development/icon.md) explains each state.

## Documentation

| | |
| --- | --- |
| [User guide](docs/README.md#user-guide) | Getting started, chats, projects, permissions, programs, going back, iPhone, customization |
| [Architecture](docs/architecture/overview.md) | How each part works, and where its limits are |
| [Development](docs/README.md#development) | Building, tests, translations, the icon, the source files |
| [Changes](CHANGELOG.md) | What is new in each version |

The app speaks English, Spanish, French, Italian and German.

## The project

For now Dwarfshell is not affiliated with ds4, nor endorsed by its authors: it is an independent project with
a life of its own, and an open license, [MIT](LICENSE). The app has no package dependencies.

Projects, authors and licenses are in [CREDITS.md](CREDITS.md); the texts of the licenses of what the app
contains are in `licenses/`. The programs it works with keep their own
licenses: Lima, Workshop, LXD and mitmproxy are installed separately and are not distributed here. The same
goes for the model, whose license sets extra conditions for large companies and for those who sell access to it.
