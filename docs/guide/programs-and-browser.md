# Programs and the browser

## Programs that stay on

Some programs must stay on: the preview of a site, a test runner that watches the files. The agent can start
one, read what it writes and stop it. A running program belongs to the project and not to the chat, and goes on
between one request and the next.

![A running program, in the panel](../images/mac/panel-programs.png)

- "Programs", in the panel on the right (⌥⌘A), shows what each one writes, as plain text. It is a mirror:
  nothing you type there reaches the program.
- The field above the text finds the lines with the words you write, whatever their capitals and accents, and
  "Save…" writes a text file with all that the app still keeps: the latest 200,000 characters.
- "Open in a window", beside the name of the section, shows the same thing as large as you like.
- "Activity" lists the running programs, with "Stop". With the panel closed, its button has a green dot.
- Starting one asks like a command, in a project that asks every time. Reading and stopping never ask.
- A project can have 3 running programs, and the app 8 in all.
- A program ends by itself, when you or the agent stop it, after two hours without activity, and when
  Dwarfshell closes.

![The app asks before starting a program](../images/mac/program.png)

**Opening a preview.** In a light project each running program gets one port, which only this Mac can reach:
open it in your own browser. In an isolated project your browser does not reach the program: the agent looks
at it with its own browser, and you look at what the agent sees. "Programs" says so under a program that is on,
with a button that writes the request for the agent in the message box, for you to send.

How they work is in [Running programs](../architecture/programs.md).

## The browser of the agent

In an isolated project the agent can see and try the site it is making, and open pages of the Internet, with a
browser of its own: a Chromium without a window, inside the project. It is never your browser, and light
projects do not have it.

- **You add it.** The app asks when the agent first needs it. It is downloaded once, about 400 MB in each project.
- **The agent reads text**, not pictures. You see the page: "See the agent's browser" in the chat, or
  "Browser" in the panel, shows it at the size of a desktop, a tablet or a phone.
- **A new site asks.** A page of a site you have not allowed asks you first, and shows the address.
- **No login lasts.** Every start is without cookies.
- "Open in a window" moves the agent's page to a window of its own, also on another screen.

The rules for the pages of the Internet are in [The browser of the agent](../architecture/browser.md).
