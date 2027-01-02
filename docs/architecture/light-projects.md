# Light projects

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
port (only a program that stays on can, on one), look up names on the network or ask macOS to start a helper service by name: a helper
is started by macOS, so it would be outside the fence. Apple calls `sandbox-exec` deprecated, though macOS itself still relies on
the same mechanism. So at each launch, before any command, the app tries to read, write and connect outside a fence: if
anything passes, light projects stop working instead of working without it.

**The end of a command.** Each fence carries a name that no program can take off, not even one that detaches itself. The app
finds by that name all that a command has started, and closes it when the command ends, when you press "Stop",
after 2 minutes, and when the app closes or opens.

**The port of a running program.** Each [running program](programs.md) gets one port, in the variable `PORT`, and can listen nowhere else. Your browser and the commands of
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
