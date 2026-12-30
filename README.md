# Dwarfshell

A native macOS chat for [ds4](https://github.com/antirez/ds4), the engine that runs language models on
your own computer, with agents that work inside a closed box.

**The name.** A Dyson shell is an imagined structure built around a star to use its energy. Here the star
is a dwarf, ds4 (DwarfStar), and Dwarfshell is what is built around it: the power comes from the engine,
the shell puts it to use and keeps what it feeds under control.

**The aim.** This is a first attempt at using the engine, and the agents that rely on it, in a safe and
isolated way. It combines three layers:

| Layer | What it does |
| --- | --- |
| A virtual machine | Keeps everything the agents run away from the Mac |
| System containers, one for each project | Keep the projects away from each other |
| A firewall and a filtering proxy | Leave one way out to the Internet, with the sites you choose |

For who does not want a virtual machine there are also [light projects](#light-projects): the agent works on the
Mac, in one folder, and only macOS holds it there. It is a thinner wall, and never the starting choice.

The engine itself is not in the box yet: `ds4-server` runs on the Mac as a normal program, reachable only
from the Mac itself. It runs no commands, it only reads and writes text. As a first attempt, it has not
been reviewed by security experts: [Architecture](#architecture) explains how it works and where its limits are.

**The project.** For now Dwarfshell is not affiliated with ds4, nor endorsed by its authors: it is an
independent project with a life of its own, and an open license, [MIT](LICENSE). The app has no package
dependencies; what it works with is listed in [CREDITS.md](CREDITS.md).

## Getting started

From a Mac with nothing installed to the first isolated project.

### What you need

- A Mac with Apple silicon and macOS 15 or later. Dictation, and Lima installed by the app, need macOS 26.
- Memory for the model. The smallest file of Mistral 5 Nano takes about 34 GiB: Dwarfshell is developed
  on a Mac with 48 GB, while ds4 recommends 64 GB or more.
- About 45 GB of free disk: the model, and about 8 GB for the virtual machine.

### 1. Dwarfshell

**[Download Dwarfshell](https://github.com/NikZar/dwarfshell/releases/latest/download/Dwarfshell.dmg)**, open the file and drag
the app into Applications. It is signed and approved by Apple, so it opens like any other. [ds4](https://github.com/antirez/ds4)
is already inside.

The download does one thing less than an app built with your own paid developer account: it does not notify the iPhone while
the app there is closed.

**From the source.** This needs [Xcode](https://apps.apple.com/app/xcode/id497799835) 26 or later, opened once to finish its
installation, and so macOS 15.6.

```sh
git clone https://github.com/NikZar/dwarfshell.git
cd dwarfshell
./build.sh
open "build/Dwarfshell.app"
```

The build also downloads ds4 from its own repository, at the commit written in `DS4_COMMIT`, builds it and puts it in the app.
None of its code is in this repository. `release.sh` makes the file of the download.

### 2. The model

The first time it opens, the app says what it does, in four short steps, and right after the welcome suggests the version of
the model that suits the memory of the Mac: read its license, linked there and in [CREDITS.md](CREDITS.md), then press "Download the
Model". It can take hours. You can pause it: what has arrived stays, also if you quit. At the end the app checks the file
against the fingerprint of the original, and loads it. When the icon turns white, write a message. For chats this is all.
While it downloads, the next step, "Where the agent works", can prepare the virtual machine of the isolated projects.
The "Help" menu shows the first steps again.

**With a ds4 of your own.** If the app finds one with its model in a folder next to it, or in `~/ds4-stack`, it uses that.
You can also choose the folder in the settings, "AI model", and go back to the included one there.

### 3. Isolated projects

Projects need [Lima](https://github.com/lima-vm/lima), which runs the virtual machine. "Prepare the Virtual Machine" in the
first steps installs Lima and creates the virtual machine in one go, before any project exists. Later, press "Install Lima" in
"Status" or under the message: the app downloads the official release, checks its fingerprint and puts it
in `Lima` in the [data folder](#data), about 115 MB. This needs macOS 26. On an older one use
[Homebrew](https://brew.sh): `brew install lima`. A Lima from Homebrew is always used first.

In a new chat, open the menu under the message, choose "New project…", give it a name and keep "Isolated project". If you
did not prepare the virtual machine in the first steps, choose "Create the virtual machine…" and confirm. Either way the app
installs the rest by itself, inside the virtual machine and not on the Mac: Ubuntu, LXD, Workshop and mitmproxy. It takes
several minutes, only once.

To check it, ask in the project: "Create a file hello.txt and show me what is in it". The command
appears in the chat and runs in the workshop.

### Or a light project, without a virtual machine

In "New project…" give it a name, choose "Light project", then a folder of the Mac. There is nothing to install. Read [what holds
the agent](#light-projects), and what does not, before you choose a folder with files you care about.

### If something does not work

Open "Help", "Check the Status": it shows what is missing and what to do.

| What you see | What to do |
| --- | --- |
| `./build.sh` cannot find the tools | `sudo xcode-select -s /Applications/Xcode.app`, then open Xcode once |
| "Built without ds4", from `./build.sh` | It could not be downloaded or built: check the connection and repeat |
| "ds4-server was not found" | Choose the ds4 folder in the settings (⌘,), or "Use the Included One" |
| The model does not start | Close other programs that use a lot of memory, and any other ds4; or choose a smaller context in the settings |
| "Lima is not installed" | "Install Lima", or `brew install lima` before macOS 26 |
| The environment is off, for example after restarting the Mac | "Prepare the environment", in the project |

### 4. From an iPhone

The app for the iPhone is in this repository and is not in the App Store: you install it from Xcode, with
your Apple Account. With a free account it stops opening after 7 days, until you install it again.

1. Open `iphone/Dwarfshell.xcodeproj`, connect the iPhone and choose it at the top.
2. In "Signing & Capabilities" choose your team and, if Xcode asks, another bundle identifier. To keep them out
   of Git, write them in `iphone/Local.xcconfig` instead: `iphone/Signing.xcconfig` says how.
3. Press Run. The iPhone may ask to turn on Developer Mode and to trust you as a developer.
4. On the Mac: settings (⌘,), "iPhone", "Allow control from an iPhone", "Pair an iPhone…". Frame the code with the app.

**Notifications with the app closed** are optional and need a paid Apple developer account, with the same Apple
Account in iCloud on the Mac and on the iPhone. Write the container in `iphone/Local.xcconfig`, as
`iphone/Signing.xcconfig` says, then run `./sign-setup.sh` once a year and `./build.sh`. The script adds the app, the
container and this Mac to your developer account; a container can never be deleted. Without it everything else works.

macOS and iOS ask to use the local network: allow it on both. If the firewall of the Mac asks about incoming
connections, allow them for Dwarfshell. How it works is in [From an iPhone](#from-an-iphone).

**Without a Mac**, "Try Without a Mac" opens a demo: an invented Mac, with chats, a command to allow and the settings of a
project. No model answers there, and nothing leaves the iPhone. What the apps do with your data is in [Privacy](PRIVACY.md).

To delete one project: right click on it, "Delete the project…". Its environment, files, copies, chats, sites and
keys go for good; a repository on the Internet stays as it is.

To remove everything: delete the two folders and `~/Library/Application Support/Dwarfshell`, then
`limactl delete --force dwarfshell-linux`. This also deletes the files of the projects. In older versions the
virtual machine was called `lab4`: if `limactl list` still shows it, delete it the same way.

## How it starts

The app uses the ds4 folder chosen in the settings, or one with its model in a `ds4` folder next to the project or in
`~/ds4-stack`; otherwise the `ds4-server` inside the app, with the model in `Model` in the [data folder](#data). Without
a model the first steps open again. It starts the server on a free local port and closes it when it quits, even after a crash.
Only one ds4 can run at a time.

## The techniques of ds4-agent

| Technique | Here |
| --- | --- |
| Context reuse | The history only grows at the end. In plain chats the reasoning is not sent back: `ds4-server` recognizes the visible text and continues from the state in memory |
| Sessions | One file per chat, plus the server's KV cache on disk (4 GiB at most) |
| Compaction | A summary and the latest exchanges in full, as in the agent. It starts a little before 85% (at 74% with 64K, at 61% with 32K) because over HTTP the reasoning of the summary has no separate limit, so room is needed for that too, and for a whole reply. If a reply is cut short all the same, what comes before is summarized and the reply starts again, once. It runs after the reply, while the user reads |
| Room for the reply | Every reply leaves enough free for a summary |
| Message queue | You can write while the model works. In the chat it is working on, the agent reads you before its next step: see [Correcting the agent while it works](#correcting-the-agent-while-it-works). Elsewhere, and when you ask for it, waiting messages leave together when it has finished |
| Date and time | Only once, at the start of the chat |
| Reading progress | Taken from the server's log, because the API does not expose it |
| Freeing the memory | Without use for 5 minutes (the time is in the settings) the server quits and gives back about 36 GB; it starts again when the window comes to the front. On an M3 Max it takes about 1 second if macOS still has the file in memory, about 13 if it must read it all from disk. Chats continue from the cache on disk |
| Leaving loops | The same check, but on the text instead of the tokens. The agent closes the reasoning and goes on; over HTTP that is not possible, so the request starts again with a note (twice at most) |

Not needed here: a tool grammar, repeating the instructions every 50,000 tokens (the largest context
here is 65,536 and compaction puts them back at the top), programming tips.

The reasoning level is chosen before the first message: it sits at the top of the prompt, and changing
it later would mean reading everything again. There is no "none" because Nano reasons anyway and the
server puts the reasoning in the reply.

## Data

Everything is in `~/Library/Application Support/Dwarfshell`, readable only by the user but not encrypted.
`Model` holds the downloaded model, which backups skip. `Lima` holds the Lima that the app installed: the virtual machine is not
there, but in `~/.lima`. `Cache` contains text of the chats and can be deleted while the app is closed. Deleting a chat does not
empty the cache.

## Languages

The app speaks English, Spanish, French, Italian and German. It follows the language of the Mac, and
uses English if that is not among these. In the settings, "Appearance and language", you can choose
another one: it applies the next time the app opens. Dates, times and numbers always follow the region
of the Mac.

The texts of the iPhone app are in `iphone/Localizable.xcstrings`. Those of the Mac are in `translations/Localizable.xcstrings`, Apple's standard format: it opens with Xcode.
**To add a language**, just add it there (in Xcode, "+" at the bottom) and in `InfoPlist.xcstrings`,
then run `./build.sh`: it appears by itself in the settings and in the dictation too.

In the code, texts are written in English: `Text("…")`, or `String(localized: "…")` where a string is
needed. `./build.sh` (which needs Xcode) adds the new ones to the catalog and marks those no longer
used; `swift test` fails while a translation, a plural or a value to fill in is missing.
Chats, commands with their results and the instructions for the model are not translated.

## The icon

![The states of the icon, light and dark](icon/states.png)

From left to right: off, loading, ready, inference, command, finished, finished while the model works
on another chat, waiting for you. **The fire tells about the engine, the monolith speaks to the
user.** The colors of the fire follow the temperature of a white dwarf, in reverse.
In the app, "Help", "What the Icon Says" explains the states and the astrophysics.

In the Dock the icon moves only when needed: when still, it uses nothing. With "Reduce motion" only
the colors change. The server does not say how far loading has gone, so the fire stops at orange until
the model is ready.

Drawing and rules are in `IconArt.swift` and `IconState.swift`. After a change,
`swift run dwarfshell-check - icon` draws the files in `icon` again; the one shown while the app is closed
also needs `iconutil -c icns icon/AppIcon.iconset -o icon/AppIcon.icns`.

## Architecture

The idea: the agent works freely inside a closed box, and everything that goes in or out passes
through a point that the user controls.

### Where everything is

```mermaid
flowchart TB
    phone["Dwarfshell on your iPhone"]
    subgraph mac["Mac"]
        user(["You"])
        app["Dwarfshell"]
        model["ds4-server, included in the app:<br/>the model"]
        files["Your files"]
        subgraph fence["Fence of macOS, one for each command<br/>or running program of a light project"]
            cl["Commands and running programs,<br/>in the folder you chose"]
        end
        filter["Site filter, inside the app"]
        doors["Doors, inside the app:<br/>actions of the services you connect"]
    end
    subgraph vm["Virtual machine dwarfshell-linux"]
        guardian["Site guardian"]
        rules[("Choices for each project,<br/>sites you block,<br/>dangerous sites")]
        room[("Memory, disk and<br/>space for installed programs,<br/>shared by all projects")]
        subgraph a["Workshop of project A"]
            ca["Commands, running programs, /project<br/>and, if you add it, a browser<br/>for its own site or the Internet"]
        end
        subgraph b["Workshop of project B"]
            cb["Commands, running programs and /project"]
        end
    end
    internet(("Internet"))
    icloud(("Your private iCloud,<br/>optional"))
    user <-->|"messages and confirmations"| app
    phone <-->|"same network or your VPN, encrypted:<br/>chats, messages, one yes at a time"| app
    app -.->|"only: it waits, or has finished"| icloud
    icloud -.->|"Apple's notification"| phone
    app <-->|"text"| model
    app <-->|"what the agent asks to do,<br/>your yes, the answer"| doors
    doors <-->|"only the addresses you add,<br/>with your token"| internet
    files <-->|"only copies, started by you"| app
    app -->|"commands and copies"| ca
    app -->|"commands and copies"| cb
    app -->|"commands, start and stop of the programs"| cl
    cl -->|"what the programs write"| app
    user -->|"your browser, on one port<br/>that only this Mac can reach"| cl
    cl -->|"the only way out"| filter
    app <-->|"your sites, questions, log"| filter
    filter -->|"only the sites you allow"| internet
    ca --> guardian
    cb --> guardian
    app <-->|"your choices, site packs, questions, log"| guardian
    rules --- guardian
    a --- room
    b --- room
    room -->|"how full it is"| app
    app -->|"more space, only after your yes"| room
    guardian -->|"public sites, as chosen for the project"| internet
    internet -.->|"list of dangerous sites, about every 8 hours"| guardian
    internet -.->|"the agent's browser, once, when you press the button"| room
    internet -.->|"the model and Lima, once, when you press the button"| app
```

The model runs nothing: it proposes text. The workshops see neither the Mac nor each other. The
guardian is in the VM but outside the workshops, so the agent cannot change it. A light project uses none
of the VM: its commands run on the Mac, each inside a fence.

### From an iPhone

A paired iPhone is a second remote control for the same app. The two talk directly, on the local network
or through a VPN of yours, without a server or an account. It is off until you turn it on in the settings.

```mermaid
sequenceDiagram
    participant U as You
    participant P as iPhone
    participant A as Dwarfshell on the Mac
    U->>A: Pair an iPhone
    A-->>U: a code on the screen, for two minutes
    U->>P: frames it
    P->>P: makes two keys in the Secure Enclave
    P->>A: proves it has seen the code, gives the public keys
    A-->>P: a secret for this iPhone only. The code is now worth nothing
    Note over P,A: From now on
    P->>A: opens an encrypted connection with the secret
    A->>P: a random challenge
    P->>A: the challenge, signed with the first key
    A-->>P: chats, and what the agent asks
    U->>P: Run
    P->>U: Face ID or passcode
    P->>A: yes to this exact question, signed with the second key
    A->>A: is it what I am asking now?
    A-->>P: the result
    U->>P: changes a setting of a project
    P->>A: asks for the settings
    A-->>P: their values, with a new random number
    P->>U: Face ID or passcode
    P->>A: this value, for this project, signed with the second key
    A->>A: is it on the short list below?
    A-->>P: the values as they are now
```

| An iPhone can | It cannot |
| --- | --- |
| Read the chats, without the reasoning; files show only their names | See the keys, or the files of the projects |
| Write in a chat, or start one, also in a project that exists, and choose how much it reasons | Make or delete projects, delete chats |
| Stop the reply | Change the settings of the app |
| Allow one command, or one site once, with Face ID or the passcode | Block a site, or allow one that is on the list of dangerous sites |
| Change the confirmations of a project, and choose between chosen sites and reading the whole web, with Face ID or the passcode | Choose the open web, which also sends data |
| Allow a site for good, only to read, or remove one, with Face ID or the passcode | Let a site receive data |
| Decline | Go back to a version, send code to a repository |

The Mac enforces the list: a request for anything else does not exist in the protocol (`Wire.swift`).
In a project that "Works on its own" a message is enough to make commands run, as on the Mac: an unlocked
iPhone can do that without Face ID. "Asks every time" asks for each command.

| Attempt to get in | What happens |
| --- | --- |
| Somebody on the same Wi-Fi network | Without the secret the connection does not open, nor can they pretend to be the Mac. Each connection has its own keys, so traffic recorded today stays closed even if the secret leaks later |
| A photo of the code | It works once, for two minutes, while it is on screen. The Mac shows who has paired |
| A copy of the data of the iPhone app | The private keys cannot leave the Secure Enclave of that iPhone |
| An old yes, or a yes for another command | The signature covers the whole question and a random number used once |
| A change of the settings that the user did not make | It is signed too, for that project and that value, and can never be taken from a yes to a command |
| A lost iPhone | "Remove" on the Mac closes its connection and forgets it. Until then the passcode of the iPhone protects it |

**VPN.** If your VPN lets the iPhone reach the Mac, it works from anywhere. The addresses the Mac has while the
code is shown, and at every connection, are remembered, the VPN's too. Otherwise write the Mac's address in the
settings of the iPhone app; the port is 47474. Do not open that port on the router.

**Limits.** The Mac must be awake with Dwarfshell open: "Keep the Mac awake" helps, but not with the lid closed.
While control from an iPhone is on, closing the window does not quit the app. Only the latest 80 messages of a chat are shown, and
files cannot be attached. If the environment of a project is off, prepare it on the Mac.

**Notifications.** For about half a minute after you leave the iPhone app it still listens, and tells you itself, with
the names of the chat and the project. After that, with the setup above:

```mermaid
sequenceDiagram
    participant A as Dwarfshell on the Mac
    participant C as Your private iCloud
    participant P as iPhone
    P->>C: tell me of new notices (once)
    A->>A: the agent waits or has finished,<br/>and a paired iPhone is not connected
    A->>C: which of the two, and the random number of the chat
    C-->>P: Apple's notification, with a fixed text
    Note over P: a tap opens the app
    P->>A: connects directly, as always
```

The notice has no messages, commands or names, and allows nothing: a yes still needs the direct connection and Face
ID. Apple may deliver it late or not at all. Each notice deletes the one before. Turn it off in "iPhone" on the Mac.

To try the iPhone app without the model: `swift run dwarfshell-check - phone`. In the simulator there are no camera
and no Secure Enclave: paste the code that it prints. After adding a file to the iPhone app, run `xcodegen` in `iphone`.

`iphone/testflight.sh` sends the app to TestFlight, without the notices through iCloud: they need a Mac app built with the
same developer account. `iphone/testflight.sh --test` only builds it. The texts for App Store Connect are in `iphone/TESTFLIGHT.md`.

### Space for the projects

All projects share the memory and the disk of the VM. The ring next to the settings follows the fullest
of the three parts below and turns orange above 85%; a click shows them all. It is measured when the app
opens, when the agent or a preparation ends, and when you look at it. Measuring never starts the VM.

| Part | At first | If it runs out |
| --- | --- | --- |
| Memory | 4 GB | Commands become slow or are closed |
| Disk: files, versions, programs and the system of the VM | 30 GB | With less than 3 GB free, versions are no longer saved |
| Space for installed programs, a part of the same disk | 12 GB | The agent cannot install more |

The panel also shows how many of the 20 versions of the open project are saved, and the free disk of the
Mac. That one does not move the ring: the disk of the VM takes room on the Mac only as it fills up.

"Manage" opens "Memory and disk" in the settings, where each part can grow. The app offers only what the
Mac could hold with 5 GB to spare, and warns when the memory left for the model is little. Disk and
programs can never shrink. Memory and disk need the VM to restart: the app asks first, waits until no
project is at work, never forces the VM to stop, and prepares again the projects that were ready. A
command asked for during the restart does not run, and the chat says so.

```mermaid
flowchart LR
    pick["You choose the sizes"] --> fits{"Do they fit<br/>on the Mac?"}
    fits -->|"no"| never["Not offered"]
    fits -->|"yes"| yes{"You confirm, and<br/>nothing is at work?"}
    yes -->|"no"| same["Nothing changes"]
    yes -->|"memory or disk"| restart["The VM stops, changes and starts"]
    yes -->|"only programs"| grow["They grow at once"]
    restart --> ready["The projects are ready again"]
    grow --> ready
```

### A command, from proposal to result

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

In a light project the workshop is the fence, and the guardian is the filter inside the app: see [Light projects](#light-projects).

### Correcting the agent while it works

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

### Advanced settings of the model

"Advanced", in the settings of the model, has what ds4 can change in how it runs a model. It holds for
every chat, because the server is one.

- **Steering.** ds4 calls it [directional steering](https://github.com/antirez/ds4/blob/main/dir-steering/README.md):
  a file of directions, made for one model with the tools of ds4, and a strength, to tone down or
  accentuate a trait, such as how much the model writes. You choose the file by hand.
- **Power.** How hard the GPU works: less keeps the Mac cooler and quieter, and the replies slower.

ds4 takes these options for any model, also where they do nothing. So the app passes them only to a
model that ds4 says it changes, and tells you when it does not:

| Model, as ds4 names it | Steering | Power |
| --- | --- | --- |
| `deepseek-v4-flash` | yes, a file of 43 × 4096 | yes |
| `deepseek-v4-pro` | no | yes |
| `deepseek-v4.1-flash` | yes, 40 × 5120 | no |
| `glm-5.3-flash` | yes, 45 × 4096 | no |
| `qwen3.8-flash-next` | yes, 48 × 2560 | no |
| `mistral-5-nano`, the one the app downloads, and the others | not yet | not yet |

The list is in `ModelTuning.swift`, taken from ds4 at the commit in `DS4_COMMIT`: when ds4 supports
another model, it changes there. A file of the wrong size for the model is not passed either. The app
learns which model a file is the first time ds4 loads it.

```mermaid
flowchart LR
    S["Settings: file, strength, power"] --> Q{"Does ds4 change<br/>this model with it?"}
    Q -- no --> N["Nothing is passed:<br/>the page says why"]
    Q -- yes --> P["Apply"]
    P --> R{"Is the agent at rest?"}
    R -- no --> T["Waits for it to finish"] --> R
    R -- yes --> L["The model restarts<br/>with the new settings"]
```

"Apply" never stops the agent: the model restarts when nothing is under way. The context and MTP change
the same way. In a chat that goes on after the steering changed, a line says where: what the model had
already read of it stays as it was, also in the cache on disk. Nothing that asks for a yes or sets a
limit reads these settings.

Not tried with a model that ds4 steers: the Mac it was built on runs Mistral 5 Nano. There the app
was seen to learn the name of the model and to pass it nothing. The rest, the refusal of a wrong file
and the strength as ds4 wants it, is covered by the tests, which need no model.

### Running programs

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

In an isolated project the commands of the agent reach a running program on `localhost`, while your browser does not. For the port of a
light one see [Light projects](#light-projects).

### The browser of the agent

In an isolated project the agent can see and try the site it is making, and open pages of the Internet, with a browser of its own: a Chromium without a window, in the
project's workshop. It is never your browser, and light projects do not have it.

```mermaid
flowchart LR
    model["The model"] -->|"proposes: browser open, click 3, type 2 …"| app["Dwarfshell"]
    you(["You"]) -->|"yes to the browser, once for each project"| app
    google(("Google")) -->|"one version, checked by its SHA-256"| store["Virtual machine:<br/>the download"]
    subgraph w["Workshop of the project"]
        cli["The command browser"] <-->|"local socket"| serve["The program browser serve"]
        serve <-->|"two pipes, no port"| chromium["Chromium"]
        chromium -->|"on the project's side:<br/>only localhost"| site["The site, another running program"]
    end
    chromium -->|"on the side of the Internet:<br/>only the guardian"| guardian["Site guardian"]
    guardian -->|"a new site: may it open?"| app
    guardian -->|"the sites you allow"| internet(("Internet"))
    store --> chromium
    app -->|"ordinary commands"| cli
    cli -->|"the page as text"| model
    serve -->|"a picture, every two seconds,<br/>only while you look"| app
```

- **You add it.** The app asks when the agent first needs it, and with a yes the agent waits for it and goes on. After a "Not now" the agent does without, and
  the button stays under its reply; it is also in "Browser" in the panel of the project. An iPhone is not asked. The VM downloads it, not the project, and throws it away unless it is exactly the file that was
  tried with this version of the app. The libraries come from Ubuntu, through the guardian. It takes about 400 MB in each project.
- **It is a running program**, so it starts, stops and expires like the others and is one of the three of the project. Its commands are ordinary ones: they ask when the project
  asks, and a copy of the files comes first.
- **The model reads text**, not pictures: titles, texts, and a number for each thing it can use, 6,000 characters at a time, with the errors of the page. It does not know how the page
  looks. You do: "See the agent's browser" in the chat, or "Browser" in the panel, shows it, at the size of a desktop, a tablet or a phone.
- **One side at a time.** On the project's side it reaches only `localhost`, without the guardian: fonts and scripts that come from other sites are missing, and the answer says
  which. On the side of the Internet it reaches only the guardian, which refuses `localhost`. To change side it starts again empty, so a page of the Internet finds neither the
  project's site nor its cookies.
- **On the Internet it can reach nothing that the project's other commands could not.** So a command that pretends to be the browser gains nothing. See
  [Pages of the Internet](#pages-of-the-internet).
- **The picture is only looked at.** The agent is root in its workshop and could put anything there, so the app does not give it to the decoders of macOS: a small one of its own
  reads the one kind of PNG that Chromium makes, up to 2,000 points a side, and refuses the rest.
- Chromium keeps its own sandbox on. Its profile is in `/tmp`, new at every start: no cookies or logins remain, and nothing of it enters `/project` or the copies.
- It is Google's build, "Chrome for Testing", under Google's terms. It is not in this repository nor in the app.

#### Pages of the Internet

| What the browser asks for | What happens |
| --- | --- |
| A page of a new site, also when a link, a script or a redirect leads there | The app asks you and shows the address. The command waits up to 5 minutes |
| A page while no command of the agent is running | Refused: nobody is asked out of the blue |
| A form, or anything else that sends data | Asked apart, for that exact name, when a page opens with it. When a script does it, it is refused, and the agent can ask with `browser ask HOST send`. A yes lasts for one command |
| The parts of a page from other sites: styles, fonts, images, statistics, frames | Refused without asking. If the page is no use without them, the agent asks with `browser ask HOST` |
| `http://` | Becomes `https://`, or fails |
| `localhost`, the Mac, the local network, other ports, websockets | Refused, as for every command |

"Allow for now", on a page, covers the whole site, only to read: the question shows `example.org` for a page of `www.example.org`. Meanwhile the other commands of the project can read
that site too. It ends when the browser goes off, changes side, or is not used for two hours. The app tells the guardian whether the browser is on, and
the workshop is not believed: with it off, a command that pretends to be the browser gets the ordinary questions. A yes from the iPhone lasts for one command only. "Always allow in the project" is the
one of the "Sites" tab. A project that "Reads the whole web" opens every page, with all its parts, without asking. The two lists of blocked sites and the 4 KB limit hold here too.

What it cannot stop: what the agent writes in a page, or in its address, can reach the owner of a site you allowed, as with every read. Many pages look bare, because their style comes from
another site, and some sites refuse automatic browsers: the agent is not made to get around that. Every start is without cookies, so no login lasts.

### How the guardian decides

```mermaid
flowchart TD
    r["Request from the workshop"] --> p{"Public site, ordinary web?"}
    p -->|"no: the Mac, the local network, other ports"| block["Blocked"]
    p -->|"yes"| b{"Blocked by you, or<br/>on the dangerous list?"}
    b -->|"yes"| block
    b -->|"no"| w{"Web of the project?"}
    w -->|"Open web, not safe"| ok["Passes"]
    w -->|"Reads the whole web"| t1{"Reads or sends?"}
    w -->|"Only chosen sites"| t2{"Reads or sends?"}
    t1 -->|"reads: GET, HEAD"| size{"Address and headers<br/>within 4 KB?"}
    t1 -->|"sends"| i{"Sending allowed for the site?"}
    t2 -->|"reads: GET, HEAD"| l{"Site allowed?"}
    t2 -->|"sends: everything else"| i
    l -->|"yes"| size
    l -->|"no"| part{"A part of a page in<br/>the agent's browser?"}
    part -->|"yes"| block
    part -->|"no"| d{"The app asks you"}
    size -->|"yes"| ok
    size -->|"no"| block
    i -->|"yes"| ok
    i -->|"no"| part
    d -->|"once, while the browser<br/>is on, always"| ok
    d -->|"no, always block, or no answer"| block
```

A read you allow from the question must also be within 4 KB, unless sending to that site is allowed.

At first a project can only read from the package sites of Ubuntu, Python and JavaScript. The "Sites"
tab of the project shows and changes the list. An allowed site covers its subsites too, only to read:
`example.org` also opens `www.example.org`. "Subsites too" turns this off, site by site. It never applies to
services where anybody can open a subsite, like `github.io` (from the Public Suffix List). "Allow once" lasts until the end of the command, which can ask
5 questions at most. While the app waits for the answer, the 2 minute limit stands still.

Under the message, each project can also be given a wider web. The guardian keeps the choice; no project
starts with it:

| Web | Reading | Sending |
| --- | --- | --- |
| **Only chosen sites** (default) | The sites on the list; asks for the others | Asks, unless allowed for that site |
| **Reads the whole web** | Every public site, with the 4 KB limit on each read | Asks, unless allowed for that site |
| **Open web, not safe** | Every public site, without the limit | Every public site, without asking |

Even the open web goes through the guardian. Without it a workshop could reach the Mac and the local
network, the accesses would not be recorded, and the keys could not be used. So only public sites are
reachable, on the ordinary ports of the web, and websockets are not. With the open web nothing holds
data back: a page with hidden instructions could make the agent send out the project's files.

"Site packs…", in the "Sites" tab, adds the sites of one theme in one go, only to read. The names are in
sight before the click. The packs are in the app (`SitePacks.swift`): useful sites that answer to
programs, not a promise that they are safe. Removing a pack leaves the sites that may also receive data.

The app also notices habits: when you have allowed a site once for three of your messages in a project,
the next question says so. It only reminds you of "Always allow in the project": nothing is allowed on
its own, and the model neither sees nor makes the suggestion. Many questions for the same message count
once, so an insisting agent cannot build a habit. Sending is never suggested; "No" starts the count again.

Two lists come before everything else, in every project and with every choice:

- **Sites you block**, from the question ("Always block") or from the "Sites" tab. Their subsites are blocked too.
- **Dangerous sites**, about scams and malware, from [HaGeZi](https://github.com/hagezi/dns-blocklists) (the
  medium threat list). The guardian downloads it about every 8 hours and looks names up on its own, so the
  sites visited are told to nobody. Without a connection it keeps the last one. The "Sites" tab shows its
  age, and lets you allow a site in one project although it is on the list. The package sites are never
  blocked by it.

A list stops known dangers. It does not stop data sent to an ordinary site.

| Attempt to get around it | What happens |
| --- | --- |
| Fake hosts file, IP address written by hand | The guardian looks up the name of the site, outside the workshop, and verifies the site's certificate |
| Another DNS server, even over HTTPS | No DNS leaves the workshop; DNS over HTTPS is a site like any other |
| An allowed site that points to the Mac or the local network | The guardian cannot connect to private addresses |
| Connecting without going through the guardian | The network rules of the VM drop everything else |
| POST disguised as GET, data in the request, websocket | Refused without permission to send |
| Using the permissions of another project | Each project has its own password for the guardian |

To tell reading from sending, the guardian opens the encrypted connections of the workshops, with a
certificate installed only there: never on the Mac. Programs that do not accept it, or that do not use
the proxy, have no network.

**What it cannot stop.** Even a read can carry data out, written in the address of the page. The
guardian limits address and headers of each read to 4 KB, but not the number of reads: an allowed site
must be considered a possible way out. If the guardian or the VM had a flaw, the box would no longer
be closed.

### Where the data is

| Data | Where | Can the agent see it? |
| --- | --- | --- |
| Chats | Mac, `~/Library/Application Support/Dwarfshell` | Only the current chat |
| Project files | VM, `~/projects/NAME` | Yes, only of its own project |
| Allowed sites | VM, `/var/lib/ds4-proxy/projects.json` | No |
| Blocked sites and the public list | VM, `/var/lib/ds4-proxy/blocked.json` and `dangerous.txt` | No |
| Copies of the files | VM, `~/copies/NAME` | No |
| Light projects: files | Mac, the folder you chose | Yes, all of it |
| Light projects: copies, sites, log of web accesses | Mac, `Light` in the data folder | No |
| Light projects: caches of the programs | Mac, `~/Library/Caches/Dwarfshell/Light/NAME` | Yes, only of its own project |
| Repository, with Git's copy | Mac, `Repositories` in the data folder | Only the code |
| Keys | The Mac's Keychain | No, only a placeholder |
| Doors: tokens | The Mac's Keychain | No |
| Project choices, and how often you allowed a site once | Mac, app preferences | No |
| Paired iPhones: names, public keys and the secret of each connection | Mac, `phones.json` in the data folder, readable only by the user | No |
| What the iPhones did, without texts | Mac, `phones-log.json` in the data folder, the latest 200 | No |
| Log of web accesses | VM, `/var/lib/ds4-proxy/log/NAME.jsonl`, about 10 MB per project at most | No |

The log contains time, site, page address and outcome, of blocked requests too.

A VM prepared by version 0.1 had Italian names. `workshop/migrate.sh` carries everything over the first
time a project is used. There, `~/projects` is a link to the old folder, because a workshop belongs to
the path where it was created.

### When it asks

Each project has its own choice, saved on the Mac:

| Choice | The app asks |
| --- | --- |
| **Works on its own** (default) | For the web, as chosen for the project, and for the actions of the [doors](#doors) you have not unlocked. Commands run on their own |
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

### Going back

Before the first command of each request the app copies the project's files out of the workshop, into
`~/copies/NAME` in the VM. "Go back to before this request", under the message, puts them back as they
were; "Versions" lists the copies. Restoring can be undone too. The latest 20 copies are kept, 4 GB at
most; a project over 1 GB is not copied. Programs installed in the workshop's system do not go back.

A light project is copied in the same way, on the Mac: see [Light projects](#light-projects).

### A repository

```mermaid
flowchart LR
    gh["GitHub"] -->|"clone with your access"| copy["Copy on the Mac, never touched by the agent"]
    copy -->|"only the code"| ws["Workshop"]
    ws -->|"changes, checked by Git"| copy
    copy --> you(["You read and decide"])
    you -->|"Send"| branch["Branch ds4/NAME on GitHub"]
```

Neither the access nor the address enters the workshop. Exactly what was read is sent, as a single
commit with your name, never to the main branch. If the branch `ds4/NAME` holds work by others, sending
is refused; if it was deleted, for example after a pull request, it is made again. The app points out
files that can make commands run elsewhere, such as `.github/workflows`. Missing: updating the project
with news from the repository, submodules and Git LFS.

### Keys

A key is for one project and one site. The value is in the Mac's Keychain. Every command finds an
always different placeholder in an environment variable; the guardian replaces it with the key only in
an authentication header, only over HTTPS and only towards that site, and forgets it at the end of the
command. If the site repeats the key in its answer, the guardian covers it; a compressed answer, where
it could not recognize the key, is blocked.

Limits: the agent can use the key for everything the key allows, and a site that returned it in another
form would reveal it. It does not work for keys written in the address, database passwords and
signatures computed by the program, such as those of AWS.

### Doors

A door lets the agent of one project use a service that speaks [MCP](https://modelcontextprotocol.io), such as Notion or
Figma. You add its address in the project's "Doors"; the services that run on this Mac work too, if they already listen on an address
like `http://127.0.0.1:3845/mcp`. The app never starts a program for this.

```mermaid
sequenceDiagram
    participant M as Model
    participant A as Dwarfshell
    participant U as You
    participant S as Service
    Note over A,S: Once, when you add the door
    A->>S: which actions do you have?
    U->>S: you sign in, in your browser
    S-->>A: a token, kept in the Mac's Keychain
    U->>A: choose the actions that the agent knows
    Note over M,S: Each time
    M->>A: proposes an action, with its data
    A->>S: is the action still as you chose it?
    opt Not unlocked, or changed by the service
        A->>U: shows the service, the action and all the data
        U->>A: no, once, or always
    end
    A->>S: the action, with the token
    S-->>A: answer
    opt With images
        A->>A: saves them in the project, in "received"
    end
    A-->>M: answer, treated as data
```

- **Every action asks first**, in projects that work on their own too, until you choose "Always allow in the project" for that one. If the
  service later changes the name, the text or the data of an action, the permission ends and the app asks again.
- **The agent never sees the token.** The calls start from the app, not from the workshop or the fence. If the service repeats the token
  in an answer, the app covers it.
- A chat keeps the actions that were chosen when it began: they are part of what the model has already read. When a new door is missing, the chat says so and offers a new one. Taking an action away works at once
  everywhere.
- The model cannot see the images that a service sends: the app saves them in the folder `received` of the project, never over another file, and the agent
  tells you where. Only PNG, JPEG, GIF and WebP, 10 for each answer. They are written from inside the workshop or the fence, so a link put there by the agent cannot take them elsewhere.
- An action is never repeated by itself. If the service does not answer in time, the app says that it may have been done all the same.
- The app connects only over HTTPS, or to this Mac, follows no redirects, and stops a sign-in whose addresses do not match the service or lead into
  the local network.
- The questions appear only on the Mac: a paired iPhone cannot answer them. It can read the finished actions in the chat, like everything else there.

Limits: what the agent reads in a service enters the chat, so it could end up in the sites you have allowed. For this reason a project with doors cannot
have "Open web, not safe", and "Reads the whole web" shows a warning. The text of a service may have been written by others to deceive the agent: read what each
question sends. "It only reads" is the word of the service, and the app cannot check it. The app cannot undo what an action has done. Some
services let in only the apps they know: there you need a token, if they give one. MCP servers that are programs to start on the Mac do not work.

### What a reply can show

A reply is text, plus a few things the app draws when the model asks for them. The model asks with a block of code in the language `show`,
one `key: value` per line. The app knows eight forms and nothing else: whatever does not match one exactly stays a block of code. The iPhone shows it as code too.

```mermaid
flowchart LR
    M["Model<br>writes a show block"] --> P{"One of the<br>eight forms?"}
    P -- no --> C["Shown as code"]
    P -- yes --> K{"Which"}
    K --> N["Note, plan, chart<br>drawn from words and numbers"]
    K --> L["Link<br>opens your browser, on a click"]
    K --> Ch["Choices<br>write in the message box"]
    K --> F["File<br>opens Files, on that file"]
    K --> Pr["Program<br>opens Programs or Browser"]
    K --> I["Picture"]
    I --> R["The app reads the file<br>inside the project"]
    R --> D["Its own small PNG reader<br>draws it, or refuses"]
```

| Form | What you see | What a click does |
| --- | --- | --- |
| `note:` with `kind:` info, warning or done | A remark set apart, marked "Note from the agent" | Nothing |
| `plan:` and a line for each step: `todo:`, `doing:` or `done:` | The steps the agent means to take, and how far it is | Nothing |
| `chart:` with a title, `kind:` bar or line, then a label and a number on each line | A chart of 2 to 24 numbers, drawn by the app | Nothing |
| `link:` with `title:` | A card with the title, the site and the whole address | Opens the address in your browser |
| `choice:` on one to four lines | Buttons under the latest reply | Writes that text in the message box: you send it |
| `image:` with `caption:` | A picture among the files of the project | Its path shows it in "Files" |
| `file:` | A card with the name of a file or folder | Opens "Files" with its folders open and the file chosen |
| `program:` | A card with a running program | Opens "Programs", or "Browser" for the agent's browser |

- **The model may be led by what it read**, a page or the answer of a service, so every value is checked: plain words, short, without characters
  that hide or turn the text around.
- **The app fetches nothing.** A picture is a file of the project, never an address: a picture taken from an address the model wrote would carry data out
  with no click and past the guardian. Paths cannot go up or follow a link out of the project.
- **The big decoders of macOS never see the picture.** Only PNG in RGB or RGBA, 8 bits, not interlaced, up to 2000 points a side and 9 MB, read by the app's own
  small reader, the one of the browser's mirror. JPEG and the other kinds are refused: the agent can convert them.
- **Nothing here can look like a question of the app.** A note has no button. A choice shows the whole message it writes, and never sends it.
  A card opens a section of the panel and does nothing else: no file is opened with an app of the Mac.
- A picture is read again when the agent has finished, so an old reply shows the file as it is now. An isolated project shows it only while its
  virtual machine is on.
- **A link names its site.** The title is the model's words, so the card always shows the site and the whole address, read from the address itself. Only `https`, in plain letters,
  with no name before the site; an address of this Mac only in a light project, where your browser reaches it. The app fetches no title and no preview: nothing leaves until you click,
  and then the address goes to your browser as it is, with whatever the model wrote in it. Read it first.
- **The plan** is written again by the agent as it goes on. Of each request the chat shows only the latest, and the step in progress turns only while the agent
  is at work. It is the agent's word, not a count of the app: "Activity" says what really ran.
- **A page as a picture.** In an isolated project the agent can show a page it made, or some HTML: it serves it on localhost, opens it in its browser, and `browser picture page.png` saves what its browser draws, from the
  top of the page and at most 2000 points down, and the reply shows that file like any other picture. The page is drawn in the workshop, by the agent's browser:
  the app has no web view, and nothing of the page runs on the Mac. A light project has no browser, so it has no such pictures.
- Only new chats know these forms.

### The panel of a project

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

### Activity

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

### The files

| File | Task |
| --- | --- |
| `Sources/DwarfshellMac/ProjectPanel.swift`, `Sources/DwarfshellMac/ActivityView.swift`, `Sources/DwarfshellMac/ProjectWork.swift` | The panel of a project: its sections, the activity, and the work that goes on when another section is open |
| `Sources/DwarfshellMac/BrowserView.swift` | What the agent sees in its browser, in the panel or in a window |
| `Sources/DwarfshellMac/SettingsSidebar.swift`, `Sources/DwarfshellMac/SettingsView.swift` | The settings, page by page |
| `Sources/DwarfshellCore/ChatParts.swift`, `Sources/DwarfshellMac/StepsView.swift` | The steps before a reply, gathered in one line |
| `Sources/DwarfshellCore/Recap.swift`, `Sources/DwarfshellMac/RecapView.swift` | The recap of a request: what the model reads, what it answers, and the drawing |
| `Sources/DwarfshellCore/SetupStatus.swift`, `Sources/DwarfshellMac/WelcomeView.swift`, `Sources/DwarfshellMac/SetupSteps.swift` | The first steps, and the rows they share with the status page |
| `bundle-ds4.sh`, `DS4_COMMIT` | Builds ds4 and puts it in the app |
| `Sources/DwarfshellCore/LimaInstaller.swift` | Installs the official Lima for who does not have it |
| `Sources/DwarfshellCore/ModelDownloader.swift` | Downloads the model, continues after a stop, checks the file |
| `Sources/DwarfshellCore/Health.swift`, `Sources/DwarfshellMac/HealthSettings.swift` | The status page: what is broken, what only rests. It only looks |
| `Sources/DwarfshellCore/ProjectSettings.swift` | What the Mac remembers of a project, and how new ones start |
| `Sources/DwarfshellCore/ChatEngine.swift` | Turns, confirmations, questions about sites |
| `Sources/DS4Link` | What the Mac and the iPhone say to each other: messages, keys and signatures, connection. The only part that runs on both |
| `Sources/DwarfshellCore/RemoteHost.swift`, `Sources/DwarfshellCore/RemoteDesk.swift`, `Sources/DwarfshellCore/RemoteStore.swift` | The Mac's side: who comes in, what they see and do, what is remembered |
| `Sources/DwarfshellMac/Remote.swift` | Settings of the iPhones, the code, the sign that one is connected |
| `Sources/DS4Link/VectorIcon.swift` | Draws the Mac's icons on the iPhone, which cannot read them. A test compares each with the Mac's |
| `Sources/DS4Link/DemoMac.swift`, `iphone/App/Demo.swift` | The invented Mac of the demo. It takes the place of the connection, so the screens are the real ones |
| `Sources/DS4Link/Notice.swift` | The little that goes to iCloud |
| `Sources/DwarfshellMac/PhoneNotices.swift`, `CloudNotices.swift` | When to tell an iPhone through iCloud, and how |
| `iphone/` | The iPhone app |
| `Sources/DwarfshellCore/ContextUse.swift`, `Sources/DwarfshellMac/ContextPanel.swift` | What fills the context, by kind. The total comes from the model, the split is an estimate |
| `Sources/DwarfshellCore/IdleTimer.swift` | When the unused model leaves the memory |
| `Sources/DwarfshellCore/Workshop.swift` | Runs and stops commands in the workshop |
| `Sources/DwarfshellCore/Sessions.swift`, `Sources/DwarfshellMac/SessionsView.swift` | Programs that stay on: their list, their output, their end and the port of the light ones |
| `Sources/DwarfshellCore/Browser.swift`, `workshop/browser.py`, `workshop/add-browser.sh` | The browser of the agent: its picture, what drives it from inside the workshop, how it gets there |
| `Sources/DwarfshellCore/ProjectPlace.swift` | Sends each project to its own place: the VM, or the Mac |
| `Sources/DwarfshellCore/LightMode.swift` | Light projects: runs and stops commands on the Mac |
| `Sources/DwarfshellCore/Fence.swift`, `Sources/CFence` | The rules of the fence, its test, and how to find what runs in it |
| `Sources/DwarfshellCore/LightFolder.swift` | Which folders can become a light project |
| `Sources/DwarfshellCore/LightFilter.swift`, `Sources/DwarfshellCore/LightSites.swift` | The way out to the web of light projects, their sites and their log |
| `Sources/DwarfshellCore/LightCopies.swift` | Copies and restoring of light projects |
| `Sources/DwarfshellCore/ProjectFiles.swift` | Copies between Mac and project |
| `Sources/DwarfshellCore/Sites.swift` | Talks to the guardian |
| `Sources/DwarfshellCore/SitePacks.swift` | The packs of sites by theme |
| `Sources/DwarfshellCore/Space.swift`, `Sources/DwarfshellMac/SpaceViews.swift`, `workshop/usage.py` | How full the VM is, and how it grows |
| `Sources/DwarfshellCore/Snapshots.swift`, `workshop/copies.py` | Copies and restoring |
| `Sources/DwarfshellCore/Repository.swift` | Clone, changes and sending |
| `Sources/DwarfshellCore/Keys.swift` | Keys and Keychain |
| `Sources/DwarfshellCore/Doors.swift`, `Sources/DwarfshellMac/DoorSetup.swift`, `Sources/DwarfshellMac/DoorsView.swift` | The services of a project, their actions and permissions, the question before each one |
| `Sources/DwarfshellCore/DoorClient.swift`, `Sources/DwarfshellCore/DoorLogin.swift`, `Sources/DwarfshellCore/DoorKeeper.swift` | Speaks MCP with a service, signs in through the browser, keeps and renews the token |
| `Sources/DwarfshellCore/Monitor.swift`, `Sources/DwarfshellCore/FileChanges.swift` | Activity: commands, network, files. Version of the environment |
| `Sources/DwarfshellCore/IconState.swift`, `Sources/DwarfshellCore/IconArt.swift`, `Sources/DwarfshellMac/DockIcon.swift` | The icon: rules, drawing and Dock. Inspired by the logo of ds4 |
| `Sources/DwarfshellMac/IconGuide.swift` | The page that explains the icon |
| `Sources/DwarfshellMac/PinnedProjects.swift`, `Sources/DwarfshellCore/PinnedOrder.swift` | Pinned projects, their order and the button for a new one |
| `Sources/DwarfshellMac/ProjectLook.swift` | Name, color and icon of a project |
| `Sources/DwarfshellMac/DeleteProjectSheet.swift`, `workshop/delete-project.sh` | Deletes a project for good, after its slug has been typed |
| `Sources/DwarfshellMac/JellyIcons.swift` | [Jelly](https://madeofjelly.com) icons |
| `Sources/DwarfshellMac/JellyFilm.swift`, `Sources/DwarfshellMac/JellyMoves.swift` | Their original movements, and what plays them. The second is written by `icon/jelly-moves.mjs`, which runs the code of Jelly and records it |
| `translations/*.xcstrings`, `Sources/DwarfshellMac/AppLanguage.swift` | Texts in the various languages and choice of the language |
| `Sources/DwarfshellCore/ScriptText.swift` | Translates the sentences that come from the VM's scripts |
| `Sources/DwarfshellMac/Notifier.swift` | Notifications: only the chat's name, because they show on the locked screen too. Commands are approved only in the window, where they are seen in full |
| `Sources/DwarfshellCore/Voice.swift`, `Sources/DwarfshellMac/Dictation.swift` | Dictation |
| `Sources/DwarfshellMac/About.swift`, `VERSION`, `CREDITS.md`, `licenses/` | Version and credits |
| `workshop/prepare-*.sh` | Prepare VM, network rules and workshop |
| `workshop/migrate.sh` | Updates a VM prepared by version 0.1 |
| `workshop/check.sh` | Verifies the environment before every command |
| `workshop/guardian.py` | The guardian, a mitmproxy addon |
| `workshop/test-network.py` | The attempts to get around it, from inside a workshop |

## Isolated projects

A new chat can be "Chat only" or work in a project. In a project the model has two tools: proposing
a Bash command, and keeping a [program running](#running-programs). The app always shows the exact command. In an isolated project it runs only in the workshop, never on the
Mac. In a [light](#light-projects) one it runs on the Mac, in the folder of the project.

The microphone (⇧⌘D) writes what you say into the message; sending stays yours. The transcription uses
the speech model of macOS (from version 26), which runs on the Mac: the audio is not saved and does not
leave. The first time, the app asks to download the language. Right-click the microphone to choose the
language: at first it is the app's.

A double click on the top makes the window fill the usable screen, the next one puts it back as it was.

Pinned projects are at the top of the sidebar (⌘1…⌘9): a click opens the latest chat and shows only
those of the project. "All chats" (⌘0) goes back to the list. The others are under "Other projects",
closed until you open it. Drag one of the others onto the pinned projects to pin it, or drag a pinned one
away. At the bottom are "New chat" and the settings. When the sidebar is hidden, the pointer at the left
edge of the window or on the sidebar button brings it over the chat, until the pointer leaves.

The settings (⌘,) take the place of the chats in the same window: the sidebar lists the pages, the card
shows the one you choose. "Back to the chats" (Esc) returns to the chat you left, as it was; a mark
next to it says when a chat waits for you or has an answer to read.

```mermaid
flowchart LR
    chats["Sidebar: chats<br/>Card: the open chat"] -->|"gear or ⌘,"| settings["Sidebar: pages<br/>Card: the settings"]
    ring["Ring, Manage"] -->|"Memory and disk"| settings
    settings -->|"Back to the chats, or Esc"| chats
    settings -->|"⌘N, ⌘0…⌘9, a notification"| other["The chat you asked for"]
```

In the chat, all that the agent does before a reply is one line, such as "16 commands, 3 failed". A click
opens the steps, another one the reasoning, the exact command and the result of a step. What asks for
an answer, the errors and what the agent writes on its way always stay in sight.

Under the message, the name of the project opens the panel on the right, with files, sites, doors,
programs, versions, repository and keys.

There is a single Lima virtual machine (`dwarfshell-linux`), shared by the whole app. Inside, each project has its
own Canonical Workshop, which sees only the folder `~/projects/NAME` of the VM, mounted as `/project`.
A new project is prepared right away; for the others there is "Prepare the environment", which starts
what is missing. If the VM itself is missing, the app asks before downloading and creating it (about
8 GB of disk); the first steps can create it earlier, with no project yet. Lima is needed: the app can install it. A command never starts anything: if the
environment is off, the app stops and says so. When an update of the app changes the environment, a
project that was ready updates itself.

| Choice | Why |
| --- | --- |
| Command on stdin | It becomes shell text only inside the workshop |
| A systemd unit for each command | "Stop" and the 2 minute limit close background processes too. Interrupting `limactl` would not be enough |
| Network rules in the VM | From the workshop only the site guardian can be reached: not the Internet, DNS, the Mac, the local network, the VM or other projects. The agent is root in the workshop, so the rules are outside. Without rules nothing runs |
| Result of 9 KB at most | The start and the end remain, so the context does not fill up |
| Reasoning sent back to the model | Only in projects: with a tool, `ds4-server` reuses the cache only this way |

The "Files" tab shows the folders of the project, one inside the other. In a light project, a right click shows a file or a folder in the Finder.
In an isolated one the files are not on the Mac: the tab copies files and folders between Mac and project, 1 GB at a time at most, and a right click
can put a copy in Downloads and show it. They are
copies: no folder of the Mac is shared with the VM, and only you can start them. Only ordinary files
and folders come out of the project, marked as downloaded from the Internet; links stay out, and nothing
on the Mac is replaced. If a name already exists in the project, the app asks first.

Limits: the agent can become root in the workshop and start separate services, which "Stop" does not
close: for those you need `workshop stop agent` in the VM. It can also change `.workshop` and `.git`: in
the VM, do not run `workshop refresh` or `git` on an existing project without looking at them first. The
VM stays on when the app closes: `limactl stop dwarfshell-linux`.

The same steps from the terminal: `workshop/prepare-environment.sh dwarfshell-linux NAME`. Without `NAME` it prepares only the VM.

## Light projects

A light project lives in a folder of the Mac that you choose, and its commands run on the Mac itself. There is
nothing to download, it starts at once and it uses the tools of the Mac. In exchange the wall is thinner: a
virtual machine is another computer, here only the rules of macOS hold the agent. For code you do not trust,
use an isolated project. A project never changes from one kind to the other.

```mermaid
flowchart TD
    c["Command of the agent"] --> t{"Has the fence passed<br/>its test since the launch?"}
    t -->|"no"| stop["Nothing runs"]
    t -->|"yes"| f{"Is the folder still<br/>the one you chose?"}
    f -->|"no"| stop
    f -->|"yes"| k["Copy of the folder,<br/>if it is the first of the request"]
    k --> run["Runs in the fence"]
    run -->|"the project's folder and its caches"| ok["Reads and writes"]
    run -->|"macOS and its developer tools"| read["Only reads"]
    run -->|"everything else on the Mac"| no["Refused by macOS"]
    run -->|"the web"| w{"Site allowed?"}
    w -->|"yes"| out["Connects"]
    w -->|"no"| ask{"The app asks you"}
    ask -->|"once, always"| out
    ask -->|"no, or no answer"| no
    run --> fin["At the end, or with Stop:<br/>all that it started is closed"]
    run -->|"a running program"| port["Stays on, with one port<br/>that only this Mac can reach"]
    port --> fin
```

**The fence.** `sandbox-exec`, which is part of macOS, starts each command with everything forbidden except what
is listed in `Fence.swift`. The command does not see your other files, the names in your home folder, your Keychain, the other
programs that are running or the environment of the app. It cannot open programs, control other apps, use `sudo`, start by itself later, listen on a
port (only a program that stays on can, on one) or look up names on the network. Apple calls `sandbox-exec` deprecated, though macOS itself still relies on
the same mechanism. So at each launch, before any command, the app tries to read, write and connect outside a fence: if
anything passes, light projects stop working instead of working without it.

**The end of a command.** Each fence carries a name that no program can take off, not even one that detaches itself. The app
finds by that name all that a command has started, and closes it when the command ends, when you press "Stop",
after 2 minutes, and when the app closes or opens.

**The port of a running program.** Each [running program](#running-programs) gets one port, in the variable `PORT`, and can listen nowhere else. Your browser and the commands of
the same project reach it, those of the other projects do not. macOS cannot limit a fenced program to this Mac alone: a server told to
listen on every address would show your files to the whole network. So before the program starts the app takes that port on every
address but `127.0.0.1` and `::1`, and once a second on those of a network joined later. If it cannot, the program is stopped. Some tools then say that
the port is in use and look for another, which is refused: Vite needs `--strictPort`. Any program on this Mac, and any page open in
your browser, can try to reach that port, as with every development server.

**Watching the files.** macOS tells who asks about changes anywhere on the Mac, so the fence refuses that service. Tools that can look at the files by themselves
every now and then work when they stay on: Vite does, tried with version 8. Those that cannot, such as `node --watch`, stop with an error. In an isolated project they all work as usual.

**The folder.** Not the home folder, Desktop, Documents, Downloads or a disk as a whole, but any folder inside them. Not where macOS and the apps keep
their settings, nor where Dwarfshell or its model are. Two light projects cannot share files.

**Git.** The agent can commit in a repository that is already there. It cannot create one, nor write the
settings and the hooks of Git: the Git you use yourself would run them, outside the fence.

**The web.** The only way out is a filter inside the app. It asks you for every new site, starting from the package
sites. It does not open encrypted connections and installs no certificate, so it cannot tell reading from sending:
a yes covers both, for that exact name. It connects only to public addresses that it looked up itself, on the ordinary
ports, and checks that the name inside the connection is the one you allowed. Each command has its own
password for the filter, which is worth nothing afterwards. Sites you block here are blocked in all light projects.

**Going back.** Before the first command of each request the app copies the folder to its own data, where the agent
cannot reach. On the same disk macOS shares what has not changed, so a copy is quick and takes little room; on another disk
the limit is 1 GB. The latest 20 are kept. Restoring puts back everything in the folder, your own changes too, and can be undone.

**Deleting.** The app deletes its copies, the sites and the caches. Your folder stays as it is.

**From an iPhone.** A light project can be followed, and a site allowed once. Its commands are approved only on the Mac.

**What it cannot stop**

- What you open or run yourself is outside the fence. A script, a `Makefile` or a settings file of an editor changed by the agent does what it says once
  you use it: look at the changes first.
- A site you allow can receive any file of the folder. The public list of dangerous sites does not apply here.
- Some services put many sites behind one address. A program made for it could hide a second name from the filter, and reach
  another site of the same service as the one you allowed.
- A folder made to look like a Git repository, even without the name `.git`, can make your own Git run what its settings say if you
  use Git inside it. The fence protects the ordinary `.git`, not such a trap.
- A command can use all the processor, the memory and the disk of the Mac until it ends.
- If the app crashes, a running program that had detached itself stays on, in its fence, until Dwarfshell opens again. Meanwhile nobody guards its port.
- A flaw in macOS would open the fence.

Not there, compared with an isolated project: repositories sent from the app, keys, site packs, reading the whole web, and installing
programs for the whole system.

## Tests

```sh
swift test
swift run dwarfshell-check ../ds4         # with the real model, about a minute
swift run dwarfshell-check ../ds4 test    # real commands in the project "test", approved automatically
swift run dwarfshell-check ../ds4 light   # a light project, with the real model and no VM
swift run dwarfshell-check ../ds4 sessions # only the running programs of a light project, with the real model
swift run dwarfshell-check ../ds4 correct  # a correction written while the agent works, in a light project, with the real model
swift run dwarfshell-check ../ds4 show     # only what a reply asks the app to draw, in a light project, with the real model
swift run dwarfshell-check ../ds4 doors   # the doors, with the real model and a stand-in service; "doors real" also asks DeepWiki, on the Internet; "doors figma" the Figma open on this Mac
swift run dwarfshell-check - test files   # only the files that come and go in an isolated project, without a model
swift run dwarfshell-check - test sessions # only the running programs of an isolated project, without a model
swift run dwarfshell-check - test browser # only the browser of the agent, without a model; ../ds4 instead of - for the model too
swift run dwarfshell-check - test         # only the workshop, without a model
swift run dwarfshell-check - voice        # dictation, from a synthetic macOS voice (it_IT for Italian)
swift run dwarfshell-check - delete       # makes the project test-delete and deletes it
swift run dwarfshell-check - space        # makes a VM of its own, changes its space and deletes it
swift run dwarfshell-check - git          # repositories, with a fake GitHub on disk; empties the project test-git
```

`DoorTests.swift` talks to `service.py`, a stand-in for the services behind a door, with sign-in, renewals and deceptions.
`LightTests.swift` tries to get out of the fence and around the filter, with real commands on this Mac.

The project `test` must have been prepared first, from the app or with `prepare-environment.sh`.

## Versions, credits and license

The version is in `VERSION`; `./build.sh` writes it into the app, and "About Dwarfshell" and "Info" in the settings show it
with the credits. What changes in each version is in [CHANGELOG.md](CHANGELOG.md). For a new version: move the
entries out of "Unreleased", update `VERSION`, and tag the commit `vX.Y.Z`. `swift test` fails if the two
do not match.

Projects, authors and licenses are in [CREDITS.md](CREDITS.md); the texts of the licenses of what the app
contains are in `licenses/`.

Dwarfshell is under the [MIT License](LICENSE). The programs it works with keep their own: Lima, Workshop,
LXD and mitmproxy are installed separately and are not distributed here. The same goes for the model,
whose license sets extra conditions for large companies and for those who sell access to it.
