# Going back, and repositories

## Going back

Before the first command of each request the app copies the project's files out of the workshop, into
`~/copies/NAME` in the VM. "Go back to before this request", under the message, puts them back as they
were; "Versions" lists the copies. Restoring can be undone too. The latest 20 copies are kept, 4 GB at
most; a project over 1 GB is not copied. Programs installed in the workshop's system do not go back.

A light project is copied in the same way, on the Mac: see [Light projects](light-projects.md).

## A repository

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
