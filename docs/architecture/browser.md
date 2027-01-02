# The browser of the agent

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

## Pages of the Internet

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
one of the "Firewall" tab. A project that "Reads the whole web" opens every page, with all its parts, without asking. The two lists of blocked sites and the 4 KB limit hold here too.

What it cannot stop: what the agent writes in a page, or in its address, can reach the owner of a site you allowed, as with every read. Many pages look bare, because their style comes from
another site, and some sites refuse automatic browsers: the agent is not made to get around that. Every start is without cookies, so no login lasts.
