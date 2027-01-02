# Permissions

The agent works freely inside its project. Everything that goes in or out passes through a point that you control.

## Commands

Each project has its own choice:

| Choice | The app asks |
| --- | --- |
| **Works on its own** | For the web, and for the actions of the doors you have not unlocked. Commands run on their own |
| **Asks every time** | Before every command too |

An isolated project starts with "Works on its own": its commands cannot touch the Mac. A light project starts
with "Asks every time". You change it in the menu under the message.

![The app asks before a command](../images/mac/command.png)

The question shows the exact text of the command. "Run" starts it, "Decline" tells the agent that you do not
want it. If you have written something in the message box, "Decline and Send What You Wrote" says no and tells
the agent what to do instead.

Working on its own, the agent still stops every 25 commands of the same request to ask whether to go on.
Reading a file is not counted among them.
If it asks for the same thing five times in a row and gets the same answer each time, the app stops it and says so: tell it what to do differently.

Reading a file of the project never asks. A change to a file asks like a command, and shows the lines that go, marked with "-", and those that come, marked with "+".
The number is in the settings.

## Correcting the agent while it works

What you write in a chat while its agent works is a correction: "use blue, not green". The agent reads it
before its next step, without stopping and starting again. Command-Return keeps the message for the end
instead, as a new request. "Stop" still ends everything at once.

## Sites

A project reaches only the sites you allow. When a command wants a new one, the app asks.

![The app asks before a new site](../images/mac/site-isolated.png)

| Answer | What it does |
| --- | --- |
| Allow once | Until the end of this command |
| Always allow in the project | Adds the site to the list of the project |
| No | The command goes on without it |
| Always block | In every project, also in the future |

The firewall is the one place where a project and the Internet meet: the requests start from the project, and the
answers come back the same way. The "Firewall" section of the panel shows its list of sites, allowed and blocked, and changes it.

![The sites of a project](../images/mac/isolated-sites.png)

In an isolated project the guardian tells reading from sending, so a site can be allowed only to read.
In a light project the filter cannot tell them apart, and a yes covers both: the question says so.

![The question about a site, in a light project](../images/mac/site.png)

Under the message you can also give a project a wider web:

| Web | Reading | Sending |
| --- | --- | --- |
| **Only chosen sites** (default) | The sites on the list; asks for the others | Asks, unless allowed for that site |
| **Reads the whole web** | Every public site | Asks, unless allowed for that site |
| **Open web, not safe** | Every public site | Every public site, without asking |

"Site packs…" adds the sites of one theme in one go, only to read. A public list of dangerous sites, about
scams and malware, is always blocked.

An allowed site must be considered a possible way out: even a read can carry data, written in the address of
the page. [How the guardian decides](../architecture/guardian.md) explains what it stops and what it cannot.

## Keys

Some services want a key, such as a token for an API. In "Keys", in an isolated project, you add one for one
site. The agent never sees it: its commands get a placeholder, and the guardian puts the real key in its
place only towards that site, in one header of the request: `Authorization`, or the one you write in "Header" if the
site wants another, such as `X-Api-Key`. This is how API tokens travel, while a key that goes
in an address, or the password of a database, does not work this way. See [Keys](../architecture/keys.md) for the limits.

![The keys of a project](../images/mac/isolated-keys.png)

## Doors

A door lets the agent of one project use a service that speaks [MCP](https://modelcontextprotocol.io), such
as Notion or Figma. You add its address in "Doors", sign in from your browser, and choose which actions the
agent knows.

Every action asks first, in projects that work on their own too, until you choose "Always allow in the project"
for that one. The question shows the service, the action and all the data it would send. See
[Doors](../architecture/doors.md).

## Starting values

In the settings (⌘,), "Chats and projects" holds the values that new chats and new projects start with:
the confirmations, the web, the package sites, the site packs and whether a new project is pinned.
Chats and projects you already have do not change.

![The starting values](../images/mac/settings-work.png)
