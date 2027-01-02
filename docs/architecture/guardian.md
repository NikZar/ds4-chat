# How the guardian decides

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

At first a project can only read from the package sites of Ubuntu, Python and JavaScript. The "Firewall"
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

"Site packs…", in the "Firewall" tab, adds the sites of one theme in one go, only to read. The names are in
sight before the click. The packs are in the app (`SitePacks.swift`): useful sites that answer to
programs, not a promise that they are safe. Removing a pack leaves the sites that may also receive data.

The app also notices habits: when you have allowed a site once for three of your messages in a project,
the next question says so. It only reminds you of "Always allow in the project": nothing is allowed on
its own, and the model neither sees nor makes the suggestion. Many questions for the same message count
once, so an insisting agent cannot build a habit. Sending is never suggested; "No" starts the count again.

Two lists come before everything else, in every project and with every choice:

- **Sites you block**, from the question ("Always block") or from the "Firewall" tab. Their subsites are blocked too.
- **Dangerous sites**, about scams and malware, from [HaGeZi](https://gitlab.com/hagezi/mirror) (the
  medium threat list). The guardian downloads it about every 8 hours, from the first that answers of the
  places where its author publishes it, and looks names up on its own, so the sites visited are told to nobody.
  Without a connection it keeps the last one. The "Firewall" tab shows its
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

**The log.** Every request that leaves is written down when its answer ends, and every refusal when it is refused. A refusal costs nothing to who asks, so a project gets sixty lines of them a minute and then one that says there were many; the app asks for the latest 400 requests that left and the latest 200 that did not, counted apart. The file keeps one older generation of 5 MB.
