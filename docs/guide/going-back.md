# Going back

## Versions

Before the first command of each request the app copies the project's files to a place that the agent cannot
reach. So every request can be undone.

![The versions of a project](../images/mac/panel-versions.png)

- "Go back to before this request", under your message, puts the files back as they were.
- "Versions", in the panel on the right, lists the copies and says how many there are, while the agent works too. "Restore…" waits for the agent to finish.
- Restoring can be undone too.
- The latest 20 copies are kept. In an isolated project they take 4 GB at most, and a project over 1 GB is
  not copied.

What does not go back: programs that the agent installed in the system of an isolated project, and anything it
sent to a site.

In a light project restoring puts back everything in the folder, your own changes too.

## A repository

An isolated project can start from a repository on GitHub. In "New project…" choose to start from a repository
and give its address.

- The app clones it on the Mac, with your access. Only the code enters the project: neither the access nor the
  address does.
- "Repository", in the panel, shows what the agent changed. You read it and decide.
- "Send" puts the changes on a branch `ds4/NAME` on GitHub, as a single commit with your name. Never on the
  main branch.
- The app points out files that can make commands run elsewhere, such as `.github/workflows`.

Missing for now: updating the project with news from the repository, submodules and Git LFS.
In a light project the agent can commit in a repository that is already in the folder; sending is yours.
The details are in [Going back, and repositories](../architecture/versions-and-repository.md).
