# Isolated projects

A new chat can be "Chat only" or work in a project. In a project the model has two tools: proposing
a Bash command, and keeping a [program running](programs.md). The app always shows the exact command. In an isolated project it runs only in the workshop, never on the
Mac. In a [light](light-projects.md) one it runs on the Mac, in the folder of the project.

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
the VM, do not run `workshop refresh` or `git` on an existing project without looking at them first. The app itself
starts a workshop, new or turned off, only if `.workshop` holds the definition it wrote and nothing else, as plain files. The
VM stays on when the app closes: `limactl stop dwarfshell-linux`.

The same steps from the terminal: `workshop/prepare-environment.sh dwarfshell-linux NAME`. Without `NAME` it prepares only the VM.

How to use a project is in the [user guide](../guide/projects.md).
