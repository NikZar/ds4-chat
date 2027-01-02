# Changelog

Versions follow [Semantic Versioning](https://semver.org): the last number grows for fixes, the middle
one for new features, the first for changes that break something you rely on. The current one is in `VERSION`.

## [Unreleased]

## [0.24.0] - 2027-01-02

### Added
- Drag the drawing of a project to the side to turn it, all the way around. It stays as you leave it, the names find their place, and an arrow takes it back to the first view. The workshop is now a box of glass, so what is in it shows from every side.

### Changed
- The note under the drawing of a project is a card. While the agent works its edge has the colour of what is happening, blue for the model, yellow for a command, orange when it waits for you, and a large icon says what it is. For a part under the pointer it has the icon and the colour of its section.
- In the drawing of a project the block of the files is a part of its own: point at it to read what it is, click it to open "Files". While "Files" is open the block has the colour, and no longer the whole workshop or folder. Before, it looked like a part but said nothing.
- The section "Sites" of a project is now "Firewall", and so is its block in the drawing, with the choice for the web written under the name. The section also holds the sites you block and the list of the dangerous ones, and the block is what decides what passes.

## [0.23.0] - 2027-01-02

### Changed
- In the sidebar an icon takes its colours under the pointer too, not only when what it stands for is open: the chats, the projects, the pinned ones, the pages of the settings, and the button of the settings.
- The pages of the settings are made of one kind of row: a title, a line that says what it does, one command on the right. Every group has a title, notes and warnings have one form each, and "App status" has the same rows as the others.
- In the settings what you change holds at once. Only what needs a restart waits, and then a bar at the bottom of the page says so, with "Undo Changes" and "Apply": for the model, for the space of the virtual machine and, with "Reopen Now", for the language.
- "Memory and disk" begins with a drawing of the Mac, in the style of the one of a project: the model, the room of the projects, and its memory, disk and installed programs as glass boxes that fill up. Point at a part, or at its row, to read what it is in common words. Each part has one row, with how much is used and the menu of its size, where before it was in two groups.
- "Versions" says how many of the 20 copies there are. The settings no longer say it for the open project.
- The theme is chosen from three small windows of the app, one light, one dark and one half and half, which follows the Mac.
- The button that hides the sidebar (⌃⌘S) is there in the settings too, and the choice is one: a hidden sidebar stays hidden going from the chats to the settings and back. With the pages hidden, the pointer at the left edge brings them over the card, as with the chats, and an arrow next to the title goes back to the chats.
- "AI model" is in four groups: the models, performance, memory and advanced. The power is chosen from a list instead of a slider.
- Choosing another ds4 folder, or going back to the included one, no longer stops a model that is answering: it changes when the agent has finished.

### Fixed
- The panel of the ring always said that a light project had no saved versions. It counts them now, also while the virtual machine is off.

## [0.22.0] - 2027-01-02

### Security
- In a light project, a program can no longer ask macOS to start a helper service by name. macOS starts a helper by itself, so one made by the agent could have been born outside the fence. Whether that could be done was not tried; the way is closed.
- A key goes in one header, which you choose with it in "Keys": `Authorization` unless you write another. The guardian refuses a request that carries the placeholder in any other header or inside a longer value, and tells the agent which header is the right one. Before, the agent chose the header, and a command could have left your key where somebody else's account on the same service would show it. Keys you already have keep working in `Authorization`.
- A link inside the text of a reply shows its address after its words, and opens only an `https` address: no `mailto`, no plain `http`, no address of this Mac. Before, the words could name one site and lead to another, with data in the address.
- A stream of refused requests can no longer empty the log of the sites: refusals are limited to sixty lines a minute for each project, and "Activity" counts what left apart from what was refused.
- A workshop that was turned off starts again only with the definition the app wrote. Before, this was checked only for a new one.
- The card that asks to run a command always shows its scroll bar, and warns when a command of few lines is a long one.
- An address that only starts with `127.` is no longer taken for this Mac.
- With a ds4 that can ask for a key, the model answers this app only. The app writes a new key at each start of the model, in a file only you can read, and sends it with its requests; other programs of the Mac and pages open in a browser are refused. The option is one proposed to ds4 (`--api-key-file`): with a ds4 that does not have it, the one inside the app included, the model starts as before and the status page says that other programs on the Mac can use it.

## [0.21.0] - 2027-01-02

### Added
- The rows of "Activity" lead somewhere. A command opens on what it answered, as the model read it. A site opens "Sites", and one that was blocked is written in the field there, for you to allow or not. A changed file is chosen in "Files".
- "Programs" finds the lines with the words you write, and "Save…" writes what a program wrote in a text file. Under a program of an isolated project it says why your browser cannot open it, with a button that writes the request for the agent.
- "Programs" and "Repository" open in a window of their own, as large as you like.
- Two orange dots in the panel tell what happened since you last looked: a command stopped after its two minutes, on "Activity", and a site refused without your saying so, on "Sites".

### Changed
- The limits are said where they bite. A command stopped for its time says that it had two minutes and where longer work goes. "Versions" says that a project over 1 GB is not copied, "Files" that a copy carries 1 GB at most, "Programs" that a project has three, and "Keys" that a key works in an authentication header and not in an address.
- The drawing of where the agent works keeps its size in a low window, and the section under it scrolls. In a window too low for both it does not show, and the line says why.

## [0.20.0] - 2027-01-02

### Added
- The panel of a project says where the agent works. A line under the name of the project tells whether it is isolated or light and the state of its place, with the programs that are on, the keys and the doors. Under it is a drawing of the place, which a click on the line closes: your Mac, the virtual machine, the workshop of the project, the copies of the files outside it and the only way to the Internet, each leading to its section. Pointing at a part says what it is and what the app knows of it. What is off or missing is a dashed outline, and a light project is drawn with its weaker fence.
- While the agent works in a project, the drawing of its place shows where: a dashed line runs around the app while the model reasons or writes, around the workshop while a command runs, and around the copies while the files are copied. A site that waits for your answer holds the way out in orange, and a site that a command reaches runs along the way to the Internet within two seconds. The note under the drawing says what is happening. Nothing moves when motion is reduced, or for the work of another project.

### Changed
- The shadow of the cards of the window is cast by a shape behind them. Before, a change anywhere in a card made the system put the whole card together again, and with a model at work the panel could show a broken picture for a moment.
- "Versions" lists the copies while the agent works too, and shows the new copy as soon as the agent has made it. Before, it showed only a wheel until the agent had finished. "Restore…" still waits for the agent.
- Each section of the panel of a project has a colour of its own. Its icon takes it when the section is open or under the pointer, and so does its part in the drawing of where the agent works.
- When a long request fills the chat and its first part becomes a summary, the agent keeps your request word for word, with what you added while it worked, and not only the summary of it. A very long one keeps its start and its end.

### Fixed
- The agent could stop in the middle of its work without a word, when the model sent an empty reply. Now it is asked again, once, and if the reply is empty again the chat says that the work may not be finished.

## [0.19.0] - 2026-12-31

### Added
- Dictation in the iPhone app, from iOS 26: the microphone in the message box writes what you say and shows your voice as it goes by. The transcription is made on the iPhone, so only the text you send reaches the Mac. The language is in the settings of the app, or under a long touch of the microphone.
- PDFs can be attached: the model reads their text, and the limit is on the text, not on the size of the file. A scan goes as pictures of its first pages.

### Changed
- In the iPhone app the icons of the buttons at the top are black, or white in the dark look, instead of blue. The icon of a project keeps its color.
- In the new chats of a light project the agent knows that no browser can start there: asked for a picture of a page, it starts the program and gives you its address, instead of downloading a browser that the fence then stops.
- When a file cannot be attached, the reason is above the message box instead of in a window to close.

## [0.18.0] - 2026-12-31

### Added
- "AI model" in the settings manages the models: it shows the one in use and those that wait, changes the one in use when the agent has finished, adds others with pause and continue, and deletes those that the app downloaded in its own folder. Each says whether it was tested with Dwarfshell.
- Five more models to download, besides the three versions of Mistral 5 Nano: Qwen4 35B, DeepSeek V4 Flash, GLM 5.3 Flash, Mistral 5 Flash and DeepSeek V4.1 Flash. None of them was tried with Dwarfshell yet, and the app says so. Each shows its size, its license, whether it fits in the memory of this Mac and which Macs the guide of ds4 names for it.
- The first steps let you choose among all the models. The suggested one is the first.
- A model larger than the memory can be read from the disk while it works, with the SSD streaming of ds4. By itself the app does it only when it is needed, and says before the download that replies are slower.
- A chat that goes on with another model says from where.

### Changed
- Starting the download of another model no longer deletes the unfinished one, and a finished download no longer changes the model in use.

### Fixed
- A model without the weights for the faster generation (MTP), such as DeepSeek V4 Flash, did not start until you turned that option off. Now the app reads in the file whether the model has them. `dwarfshell-check` does the same.
- The warning that little memory is left for the model did not appear with the ds4 included in the app.

## [0.17.0] - 2026-12-31

### Added
- Three tools for files, in the new chats of a project: the agent reads a file a part at a time with its line numbers, replaces one passage of it with another, which must be there exactly once, and makes a new file without replacing one that is there. They run where the commands of the project run, inside the same workshop or fence. Reading never asks; a change asks when the project asks for every command, and shows the lines that go and those that come. Chats you already have keep the tools they started with. Why, and what was measured: [What helps the agent](docs/architecture/agent-effectiveness.md).
- An agent that asks for the same thing again and again is stopped: the third time in a row that the same call gives the same result the model is told, after the result, and the fifth time the work ends and you read why. Reading a running program does not count.
- When the middle of a long output is left out, the model is told how to see the rest.
- `swift run dwarfshell-check ../ds4 trial ledger NEW_FOLDER`: a measure of the agent with the real model, on the four requests of an exercise of ds4, graded by the grader of ds4. Both are read from the folder of ds4.
- `swift test` now also fails when the app writes for the model something other than the texts kept in `Tests/Pinned`, when a chat or the settings of the projects saved today no longer open as they were, when a preference changes its name, when the list of the source files names a file that is not there, or when a sentence of the scripts that the app translates is no longer said.
- A user guide with pictures, in `docs/guide`: getting started, chats, projects, permissions, programs and the browser, going back, the iPhone, customization and what to do when something does not work. The README is shorter and starts from what the app does; each part of the architecture has its own page in `docs/architecture`, with the same content as before.
- `docs/shots/shots.sh` makes the pictures of the Mac app again: the real app with invented chats, real commands and a stand-in for the model. `swift test` fails when a link or a picture of the documentation leads nowhere.
- Correct the agent while it works: what you write in the chat it is working on is read before its next step, without stopping. The command that is running ends, the others of the same reply are skipped and say so, and the correction is added at the end of the chat, so nothing is read again. Command-Return, or "After this work" on the waiting message, keeps it for the end as a new request. What you write never answers a question about a command or a site: it waits for your answer, and the question about a command offers "Decline and Send What You Wrote". The limits, the copy of the files and the recap stay with the request under way. "Correcting the agent while it works" in the README says the rest.
- The same from an iPhone: a touch on "Send" corrects, holding it offers to wait for the end. The Mac and the iPhone still speak version 1, so the iPhone app 0.1.0 goes on working.
- "Advanced" in the settings of the model: a file of directions and a strength for the directional steering of ds4, and the power of the GPU. The app passes them only to a model that ds4 changes with them, and says so for the others, such as Mistral 5 Nano today. "Apply" restarts the model when the agent is at rest, never in the middle of its work, also for the context and MTP.
- A reply can show more than text: a note set apart, a picture among the files of the project, a card for a file, which opens "Files" on it with its folders open, a card for a running program, a chart of a few numbers, a link set apart, which always shows its site and its whole address, the plan of a longer work, with its steps ticked off as the agent goes on, and choices, buttons that write the next message in the box for you to send. The model asks for them in a few fixed forms and anything else stays text. The app never fetches a picture from an address, and reads only plain PNG files inside the project. In an isolated project the agent can also show a page it made as a still picture, drawn by its own browser (`browser picture`). Only new chats know them. "What a reply can show" in the README says what each one can and cannot do.
- Doors: the agent of a project can use services that speak MCP, such as Notion or Figma, and apps of the Mac that already listen on an address. You sign in in your browser, or paste a token: it stays in the Keychain, and the agent never sees it. You choose the actions it knows, and each one asks first, showing all that it sends, until you unlock it in that project. If the service changes an action, the app asks again. A project with doors cannot have the open web. The images that a service sends are saved in the project. A chat that started before a door says that it cannot use it, and offers a new one.
- "Files" shows the folders of a project one inside the other, in light projects too. A right click shows a file or a folder in the Finder; from an isolated project it first puts a copy in Downloads.
- With the sidebar hidden, the pointer at the left edge of the window or on the sidebar button brings it over the chat, without moving anything. It goes when the pointer leaves; a click on the button makes it stay.
- A browser for the agent, in isolated projects: it opens the site it is making, reads it as text, clicks, writes and sees the errors. "Browser", in the panel of the project, shows you the page as it sees it, or moves it to a window of its own. The app asks to add it when the agent first needs it, project by project; after a "Not now" the button stays under the reply. It opens pages of the Internet too, through the site guardian: the app asks for every new site, and a yes lasts until the browser goes off. The parts that a page takes from other sites are not loaded, forms are asked about apart, and a page of the Internet never reaches the project's own site. Only new chats know it.
- Running programs: the agent can keep a program on between one request and the next, such as the preview of a site or tests that watch the files (in a light project, only with tools that can check them every now and then). The project's "Programs" shows what each one writes and stops it. In a light project your browser reaches it too, but no other device can. They end when Dwarfshell closes or after two hours without activity. Only new chats have them.
- Light projects: the agent works on the Mac, in a folder you choose, without a virtual machine and with nothing to install. macOS keeps each command inside that folder, the web goes through a filter in the app that asks for every new site, and the folder is copied before each request. It is a thinner wall than the virtual machine, so isolated projects stay the starting choice. "Light projects" in the README says what it cannot stop.
- "Try Without a Mac" in the iPhone app: a demo with an invented Mac, to see the app before installing anything. No model answers there.
- A page about privacy, also in the settings of the iPhone app.
- The iPhone app is a public beta on TestFlight: the link is in the README and in the guide.
- "Info" in the settings of the Mac: the version, and the projects Dwarfshell stands on, with their authors, licenses and links.
- The icons of the sidebar, in the chats and in the settings, move when the pointer arrives. With "Reduce motion" they stay still.
- In the sidebar only the icon of what is open has colours: the chat, the page of the settings, the pinned project. The others are gray, and so are the menu of the open project and its pin, when it is not pinned, until the pointer is over them.
- "New chat" is gray, and its icon has the colours of Jelly.
- The open project is white like the open chat, without a colour of its own, and its chats are a little further in.
- "Recap", at the top of the activity panel and under a reply that used commands: on request, the model tells what a request has led to, with a drawing, the choices the agent made and what is worth a look. Commands and files are counted by the app. It is written only while the agent has nothing to do, stops as soon as you send a message, and the agent never reads it.
- All the icons move as their author made them, part by part, and give under a click.
- In the sidebar a project dragged from "Other projects" onto the pinned ones is pinned there, and one dragged away from them is no longer pinned. Held over "Other projects", it opens the list.

### Changed
- Two notices that arrive together, one from the app and one from a chat, are shown one after the other: the second used to take the place of the first.
- In the sidebar, the line of a project shows its options when the pointer is over it: a new chat in that project, the pin and the rest. The menu of the right click has "New chat in this project" too.
- The first steps are four instead of five, and you do things sooner: the model starts downloading at the second step, and "Where the agent works" shows the two places of a project side by side. "Prepare the Virtual Machine" there installs Lima and creates the virtual machine in one go, while the model downloads, so the first isolated project does not start with a long wait. The last step shows how far the model and the virtual machine are. "What it stands on" is now a link in the welcome. The pieces of each step fade in one after the other, and their icons move as they come in. On a new Mac the window is as large as the richest step, and fills the screen when the first steps end.
- The virtual machine of the isolated projects is now called `dwarfshell-linux`, no longer `lab4`. The app prepares a new, empty one with your next isolated project: the files of the projects in the old one are not carried over, so copy out what you need first. `limactl delete --force lab4` then frees its disk.
- The panel on the right holds everything about a project: activity, programs, the agent's browser, files, versions, repository, sites, keys and doors, each with its icon on top. It takes the place of the window that covered the chat. A copy, a sign-in or a half-written message goes on while you look at another section.
- Dwarfshell opens again on the chat and the project you left open. If you left a new, empty chat, it starts with a new one.
- In the sidebar the projects that are not pinned are under "Other projects", closed until you open it, and the chats under "Recent conversations". Each title has a "+". When the pinned projects fill their rows, the "+" below them appears only with the pointer over them.
- "New project" asks one thing at a time: name, color and icon, then where the agent works, then what the project starts with. Emojis are searched by name in the same window, in the language of the app or in English.
- When a folder cannot become a light project, "New project" says why and what to do. If another project uses it, a button opens that project.
- In the chat, the reasoning and the commands before a reply take one line, which also says what the agent is doing now. A click opens the steps, each with its reasoning, command and result.
- A script is called "Python script" and not `python3 - <<'PY'`: the exact command is one click away, and whole when it needs your yes.
- The settings are in three groups, "General", "Agent" and "Support", with simpler names: "AI model", "Chats and projects", "Memory and disk" (it was "Project space") and "App status". "Isolation" had one choice, now in "Chats and projects".

### Fixed
- The list of dangerous sites is downloaded again. The account of its author on GitHub was suspended, so a new virtual machine started without the list: now the guardian tries the author's other addresses too. A virtual machine you already have gets the fix the next time you use a project.
- A reply no longer stops in the middle because the chat is long: the older messages are summarized before the room for a reply gets short. "Regenerate" no longer counts the reply it replaces.
- While a reply arrives, its text no longer shows the signs of Markdown before they take effect, tables grow by whole rows, and the lines about the reasoning no longer appear and disappear.
- The window flickers less while the model works. The model takes most of the graphics memory, and when it runs out macOS throws frames away: now only the line that says what the agent is doing is drawn again, once a second, and no wheel turns. The reasoning follows the model only when it is open.
- The tops of the chat, of the activity panel and of the settings have the same height, with the title in the middle.
- The messages no longer show through the title of the chat while they scroll.
- A command no longer waits to start when many others are running at the same moment: each could be left without its input until a time limit ended the wait.

## [0.16.0] - 2026-12-30

### Added
- A download for everybody, signed and approved by Apple: no Xcode needed.
- The first time it opens, the app shows its first steps: why it exists, the projects of others it stands on, with their links, and what is still to install. It shows the commands to copy, suggests the model for the memory of the Mac and notices by itself when each part is ready. "Help", "First Steps" shows them again.
- ds4 is inside the app: nothing to download and build by hand. A ds4 of your own still works.
- "Download the Model": with pause, and it continues from where it stopped, also after quitting. The file is checked before it is used.
- "Install Lima": projects no longer need Homebrew and the Terminal, on macOS 26 or later. A Lima from Homebrew still comes first.
- "Status" in the settings, also under "Help", shows whether everything works: the model, the virtual machine, the network isolation, each project, and the optional parts. What is broken comes with the command or the button that fixes it, and is told apart from what only rests. Opening it changes nothing. "Copy the Summary" makes a text to ask for help with, without chats, keys or names.
- With a paid developer account, the iPhone is notified also when its app is closed, through your private iCloud. Only that the agent waits or has finished goes there: no messages, commands or names.
- Control from an iPhone, on the same network or through your own VPN, without accounts or servers. The app is in `iphone`: it reads the chats, writes, stops, and allows or declines what the agent asks, one thing at a time and with Face ID. Pair it from "iPhone" in the settings of the Mac. It is off until you turn it on.
- On the iPhone, the pinned projects come first, then the others, with the same icons as on the Mac. Each opens its own chats.
- The iPhone changes the confirmations, the web and the sites of a project, always after Face ID or the passcode, and chooses how much a new chat reasons. Opening the whole web and letting a site receive data stay on the Mac.
- The iPhone tells you when the agent waits for an answer or has finished, for about half a minute after you leave the app.
- A ring next to the settings shows how full the space of the projects is: memory, disk and installed programs. A click opens the details, with the saved versions of the project and the free disk of the Mac.
- "Project space" in the settings gives the projects more memory, disk or space for programs. It offers only what fits on the Mac, and restarts the virtual machine only after you confirm.
- "New chats and projects" in the settings holds all the starting values. New ones are the reasoning of new chats and, for new projects, the web, the site packs and whether they are pinned.
- The language of dictation is in the settings too.

### Changed
- The app is now called Dwarfshell, and so are its repository, code and data folder. It starts anew: chats, settings and keys of DS4 Chat are not carried over, and stay in `~/Library/Application Support/DS4 Chat`, in the old preferences and in the Keychain until you delete them. macOS asks again for its permissions, and a paired iPhone needs the new app and a new pairing.
- The settings open in the main window: the sidebar lists the pages, and "Back to the chats" or Esc returns to where you were.
- Changing how much a chat reasons counts only for that chat. New ones start from the level in the settings.
- The chat has wider margins at its sides, and the messages are narrower than the message bar. The space on their left and right is the same even when the Mac always shows the scroll bars.

## [0.15.0] - 2026-12-29

### Added
- When a project asks to read a site you have already allowed for three of your messages, the question says so and reminds you of "Always allow in the project". The count stays on the Mac, never covers sending, and starts again when you say no.

## [0.14.0] - 2026-12-29

### Added
- Site packs, in the "Sites" tab: programming, encyclopedias, travel, scientific research, public data and design. Each shows its sites first, then adds them in one click, only to read.

## [0.13.0] - 2026-12-29

### Added
- Dangerous sites are always blocked, in every project and with every choice for the web, from the public list of HaGeZi. The virtual machine downloads it and keeps it fresh, so nobody learns which sites are visited.
- "Always block" when a project asks for a site, and "Block" in the "Sites" tab: they hold for every project.

## [0.12.0] - 2026-12-29

### Added
- The web of a project can be widened, under the message: "Reads the whole web" reads every public site without asking, "Open web, not safe" sends data too. The default stays "Only chosen sites". The Mac and the local network are never reachable, and every access is recorded.

## [0.11.0] - 2026-12-29

### Changed
- The confirmations of a project are now called "Works on its own" and "Asks every time", each with what it means, and the menu says that the agent is always isolated from the Mac. Its (i) opens a table with the limits of both.

## [0.10.0] - 2026-12-29

### Changed
- Every state of the model and of a project's environment now says what works meanwhile and what does not, and the app tells when an environment has become ready.
- The project window explains why files, sites and versions are missing when the environment is not ready, instead of showing an error.

## [0.9.0] - 2026-12-29

### Added
- A button for a new project, next to the pinned ones.
- The pinned projects can be dragged into another order.

### Changed
- Favorites are now called "Pinned", and new projects are pinned from the start.
- Messages about the model and the environment have their own box above the field.

### Fixed
- Projects created one right after the other are all prepared, each in its turn: before, only the first was.

## [0.8.0] - 2026-12-29

### Added
- "Delete the project…", with a right click on a project: it deletes environment, files, copies, chats, sites and keys, after you type its slug.

## [0.7.0] - 2026-12-29

### Added
- A project can have any name, with capitals, spaces and accents: the app makes its technical name, the slug, by itself.
- Color and icon of a project, chosen when it is created or later with "Customize…": 36 Jelly icons, or any emoji.

### Fixed
- The microphone moves under the pointer, like the other icons.

## [0.6.0] - 2026-12-29

### Added
- A click on the context gauge shows what fills it: command results, instructions, reasoning, messages, attachments and so on, with the room kept for the summary and what is left before it starts.

### Changed
- "New chat" is a colored button with a sheet and a pencil, as wide as its words.

## [0.5.1] - 2026-12-29

### Changed
- While you dictate, the message bar shows your voice as it goes by, the words still being heard in italics, and a clear button to stop.

## [0.5.0] - 2026-12-29

### Added
- Notifications while you are in another app: when the agent waits for your answer and when it has finished. A click opens the chat. Each can be turned off in the settings.

## [0.4.0] - 2026-12-29

### Added
- The model leaves the memory after 5 minutes without use, and comes back when you return to the window. The time is in the settings.

## [0.3.1] - 2026-12-29

### Fixed
- After quitting, the Dock no longer keeps a blank icon of the app while the virtual machine is still on.

## [0.3.0] - 2026-12-29

### Fixed
- A likely cause of the window freezing while a reply arrives, when macOS always shows the scroll bars. Very long chats open on their last messages, with a button for the earlier ones.
- The model knows which sites the user has allowed, and looks there before asking for others.
- A command that ends while the app is asking about a site says so, instead of "Finished with error 28".
- A command with a time limit added by the model runs, instead of being refused.

### Added
- An allowed site covers its subsites too, only to read. It can be turned off for each site.

### Changed
- A reply can be selected as one text, across paragraphs, lists, code and tables.
- Messages take the whole width of the chat, like the message bar.
- The window uses the colors of the icon: apricot for questions, warm yellow for a command that runs, blue for the model.

## [0.2.1] - 2026-12-29

### Added
- "Getting started" in the README, from an empty Mac to the first project.

### Changed
- The request to summarize a long chat is written from scratch.

## [0.2.0] - 2026-12-29

### Added
- A version number, this changelog, and the credits, all shown in "About DS4 Chat".
- The MIT License.

### Changed
- Documentation, code, scripts and their files are in English. The app still speaks the same five languages.
- In the virtual machine, folders and files have English names: `~/projects`, `~/copies`,
  `/var/lib/ds4-proxy/projects.json`, `/var/lib/ds4-proxy/log`. The first time a project is used, the app updates
  its environment and carries sites, passwords, logs and copies over. Chats and settings already saved still open.

## [0.1.0] - 2026-12-29

### Added
- Native chat for `ds4-server`, with context compaction, message queue and recovery from loops.
- Isolated projects: one virtual machine, one workshop for each project, commands never run on the Mac.
- Site by site control of the network, with separate permissions to read and to send.
- Copies of the files before each request, and a way back.
- Repositories, with changes sent only by hand; keys that the agent uses without seeing them.
- Activity panel: commands, network and changed files.
- Favorite projects, dictation, an icon that shows the state, settings, five languages.
