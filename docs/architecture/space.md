# Space for the projects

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
