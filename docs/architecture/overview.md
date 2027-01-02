# Architecture

The idea: the agent works freely inside a closed box, and everything that goes in or out passes
through a point that the user controls.

## Where everything is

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
    app <-->|"text, with a key<br/>if ds4 can ask for one"| model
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

## Each part, in depth

| Part | What it explains |
| --- | --- |
| [Isolated projects](isolated-projects.md) | The virtual machine, a workshop for each project, and why commands run the way they do |
| [Light projects](light-projects.md) | The fence of macOS, the filter for the web, and what they cannot stop |
| [A command, from proposal to result](commands.md) | The path of a command, corrections while the agent works, and when the app asks |
| [How the guardian decides](guardian.md) | Which sites pass, the lists of blocked sites, and the attempts to get around it |
| [Keys](keys.md) | How a command uses a key without ever seeing it |
| [Doors](doors.md) | Services that speak MCP, and the question before each action |
| [Running programs](programs.md) | Programs that stay on between one request and the next |
| [The browser of the agent](browser.md) | A Chromium inside the workshop, and the pages of the Internet |
| [What a reply can show](replies.md) | Notes, plans, charts, cards and pictures, and why they are safe to draw |
| [The panel of a project, and activity](panel-and-activity.md) | What the panel shows, where its data comes from, and the recap |
| [Going back, and repositories](versions-and-repository.md) | Copies of the files before each request, and code sent to GitHub |
| [Space for the projects](space.md) | Memory and disk of the virtual machine, and how they grow |
| [From an iPhone](iphone.md) | Pairing, what an iPhone can do, and notifications |
| [What helps the agent](agent-effectiveness.md) | The tools for files, the stop for repeated steps, how they were measured and what was left out |
| [The engine](engine.md) | How ds4 starts, the techniques taken from ds4-agent, and the advanced settings |
| [Where the data is](data.md) | Every kind of data, where it is kept, and whether the agent sees it |

For the code, see [The source files](../development/source-files.md).
