# What a reply can show

A reply is text, plus a few things the app draws when the model asks for them. The model asks with a block of code in the language `show`,
one `key: value` per line. The app knows eight forms and nothing else: whatever does not match one exactly stays a block of code. The iPhone shows it as code too.

```mermaid
flowchart LR
    M["Model<br>writes a show block"] --> P{"One of the<br>eight forms?"}
    P -- no --> C["Shown as code"]
    P -- yes --> K{"Which"}
    K --> N["Note, plan, chart<br>drawn from words and numbers"]
    K --> L["Link<br>opens your browser, on a click"]
    K --> Ch["Choices<br>write in the message box"]
    K --> F["File<br>opens Files, on that file"]
    K --> Pr["Program<br>opens Programs or Browser"]
    K --> I["Picture"]
    I --> R["The app reads the file<br>inside the project"]
    R --> D["Its own small PNG reader<br>draws it, or refuses"]
```

| Form | What you see | What a click does |
| --- | --- | --- |
| `note:` with `kind:` info, warning or done | A remark set apart, marked "Note from the agent" | Nothing |
| `plan:` and a line for each step: `todo:`, `doing:` or `done:` | The steps the agent means to take, and how far it is | Nothing |
| `chart:` with a title, `kind:` bar or line, then a label and a number on each line | A chart of 2 to 24 numbers, drawn by the app | Nothing |
| `link:` with `title:` | A card with the title, the site and the whole address | Opens the address in your browser |
| `choice:` on one to four lines | Buttons under the latest reply | Writes that text in the message box: you send it |
| `image:` with `caption:` | A picture among the files of the project | Its path shows it in "Files" |
| `file:` | A card with the name of a file or folder | Opens "Files" with its folders open and the file chosen |
| `program:` | A card with a running program | Opens "Programs", or "Browser" for the agent's browser |

- **The model may be led by what it read**, a page or the answer of a service, so every value is checked: plain words, short, without characters
  that hide or turn the text around.
- **The app fetches nothing.** A picture is a file of the project, never an address: a picture taken from an address the model wrote would carry data out
  with no click and past the guardian. Paths cannot go up or follow a link out of the project.
- **The big decoders of macOS never see the picture.** Only PNG in RGB or RGBA, 8 bits, not interlaced, up to 2000 points a side and 9 MB, read by the app's own
  small reader, the one of the browser's mirror. JPEG and the other kinds are refused: the agent can convert them.
- **Nothing here can look like a question of the app.** A note has no button. A choice shows the whole message it writes, and never sends it.
  A card opens a section of the panel and does nothing else: no file is opened with an app of the Mac.
- A picture is read again when the agent has finished, so an old reply shows the file as it is now. An isolated project shows it only while its
  virtual machine is on.
- **A link names its site.** The title is the model's words, so the card always shows the site and the whole address, read from the address itself. Only `https`, in plain letters,
  with no name before the site; an address of this Mac only in a light project, where your browser reaches it. The app fetches no title and no preview: nothing leaves until you click,
  and then the address goes to your browser as it is, with whatever the model wrote in it. Read it first.
- **A link inside the text shows its address too.** Markdown lets the model write words that lead somewhere else. The text shows
  the address after the words, in brackets, unless the words are the address; letters that look like others appear in their `xn--` form.
  It opens on a click only if it is `https`, in plain letters and with no name before the site: no `mailto`, no plain `http`,
  and no address of this Mac, which only a card of a light project opens.
  Open: the iPhone app still opens the links of the web as the model wrote them, without showing the address.
- **The plan** is written again by the agent as it goes on. Of each request the chat shows only the latest, and the step in progress turns only while the agent
  is at work. It is the agent's word, not a count of the app: "Activity" says what really ran.
- **A page as a picture.** In an isolated project the agent can show a page it made, or some HTML: it serves it on localhost, opens it in its browser, and `browser picture page.png` saves what its browser draws, from the
  top of the page and at most 2000 points down, and the reply shows that file like any other picture. The page is drawn in the workshop, by the agent's browser:
  the app has no web view, and nothing of the page runs on the Mac. A light project has no browser, so it has no such pictures: the agent is told so, and shows the running program with its address instead.
- Only new chats know these forms.
