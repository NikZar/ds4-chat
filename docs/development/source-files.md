# The source files

Where each part of Dwarfshell is in the code.

| File | Task |
| --- | --- |
| `Sources/DwarfshellMac/ProjectPanel.swift`, `Sources/DwarfshellMac/ActivityView.swift`, `Sources/DwarfshellMac/ProjectWork.swift` | The panel of a project: its sections, the activity, and the work that goes on when another section is open |
| `Sources/DwarfshellCore/IsolationStatus.swift`, `Sources/DwarfshellMac/IsolationViews.swift` | Where the agent works: the line under the name of the project, the drawing of its place, and what happens in it now |
| `Sources/DwarfshellMac/SectionWindow.swift` | "Programs" and "Repository" in a window of their own, as large as the user likes |
| `Sources/DwarfshellMac/IsolationPulses.swift` | What moves in that drawing while the agent works, on layers that the system animates by itself |
| `Sources/DwarfshellMac/BrowserView.swift` | What the agent sees in its browser, in the panel or in a window |
| `Sources/DwarfshellMac/SettingsSidebar.swift`, `Sources/DwarfshellMac/SettingsView.swift` | The settings, page by page |
| `Sources/DwarfshellMac/ThemeChoice.swift` | The three small windows that choose the theme |
| `Sources/DwarfshellMac/SettingsRows.swift` | What all those pages are made of: the row, its warnings, the note under a group, and the bar of what waits for a restart |
| `Sources/DwarfshellCore/ChatParts.swift`, `Sources/DwarfshellMac/StepsView.swift` | The steps before a reply, gathered in one line |
| `Sources/DwarfshellCore/Recap.swift`, `Sources/DwarfshellMac/RecapView.swift` | The recap of a request: what the model reads, what it answers, and the drawing |
| `Sources/DwarfshellCore/SetupStatus.swift`, `Sources/DwarfshellMac/WelcomeView.swift`, `Sources/DwarfshellMac/SetupSteps.swift` | The first steps, and the rows they share with the status page |
| `bundle-ds4.sh`, `DS4_COMMIT` | Builds ds4 and puts it in the app |
| `Sources/DwarfshellCore/LimaInstaller.swift` | Installs the official Lima for who does not have it |
| `Sources/DwarfshellCore/ModelLibrary.swift`, `Sources/DwarfshellMac/ModelsView.swift` | The models on the Mac: which one is in use, how another takes its place, which can be deleted, when they are read from the disk. And their part of the settings |
| `Sources/DwarfshellCore/ModelFacts.swift` | What the head of a model's file says: whether it can guess the next words, and which tables stay on the disk |
| `Sources/DwarfshellCore/ModelDownloader.swift` | Downloads the model, continues after a stop, checks the file |
| `Sources/DwarfshellCore/Health.swift`, `Sources/DwarfshellMac/HealthSettings.swift` | The status page: what is broken, what only rests. It only looks |
| `Sources/DwarfshellCore/ProjectSettings.swift` | What the Mac remembers of a project, and how new ones start |
| `Sources/DwarfshellCore/ProjectStore.swift` | Keeps the projects, their settings and the pinned ones in the preferences, and is the only one that tells the light projects where their folder is |
| `Sources/DwarfshellCore/ProjectLife.swift` | A project from when it is created to when it is deleted: its name, the values it starts with, the code it begins with, and everything that goes when it goes |
| `Sources/DwarfshellCore/AppParts.swift` | The parts that work without a window, joined as they must be: the two places of a project, the projects, the engine. The app and `dwarfshell-check` both start from it |
| `Sources/DwarfshellMac/AppModel.swift` | What the views know of the app: which chat and which project are on screen, the message being written, and the way to everything else |
| `Sources/DwarfshellCore/Preferences.swift`, `Sources/DwarfshellMac/AppearanceLook.swift` | What the user chose for the whole app and what the window was showing, under the names they have always had in the preferences of macOS. The second says what macOS calls the light and the dark look |
| `Sources/DwarfshellCore/ModelLife.swift`, `Sources/DwarfshellCore/EngineFolders.swift` | The model in memory: with what it starts, when it starts again, when it rests and comes back. And where ds4 and its model are on the Mac |
| `Sources/DwarfshellCore/SitesWork.swift`, `Sources/DwarfshellMac/BrowserMirrorWork.swift` | The work behind the views of the web of a project, apart from them: the sites and what the user changes in them, the site packs, the list of the visited sites. The second keeps the picture of the agent's browser, which only the Mac app draws |
| `Sources/DwarfshellMac/AttachedFile.swift` | Reads a file to send with a message: the text whole, the text of a PDF or the pictures of its pages, an image made small enough |
| `Sources/DwarfshellCore/ChatEngine.swift` | Turns, confirmations, questions about sites |
| `Sources/DwarfshellCore/ReplyReader.swift` | Puts one reply of the model together from the pieces the server sends: thought, text, calls, tokens, and the thought that goes round in circles |
| `Sources/DwarfshellCore/RecapQueue.swift` | The recaps the window asked for: one at a time, when nothing else needs the model, giving way to a message of the user |
| `Sources/DwarfshellCore/GuardianMessages.swift` | What the app and `control.py` say to each other, one line of JSON each way: the requests, the answer about the web of a project, what the guardian asks while a command runs |
| `Sources/DwarfshellCore/AgentScripts.swift` | The small shell programs the app writes itself and runs inside a workshop, each with a name: listing, copying and reading files, the repository, the browser |
| `Sources/DwarfshellCore/Problem.swift` | The error every part of the app throws when something goes wrong: it carries the words for the user |
| `Sources/DwarfshellCore/ChatHost.swift` | What the engine asks about a project each time it needs it, in one protocol: who keeps the projects answers. And a host of fixed answers for the checks and the tests |
| `Sources/DwarfshellCore/SystemPrompt.swift`, `Sources/DwarfshellCore/ToolSchemas.swift`, `Sources/DwarfshellCore/ModelNotes.swift`, `Sources/DwarfshellCore/ToolResults.swift` | What the model reads, in English: the system prompt of each kind of chat, the tools, the notes after a message of the user, and what the app answers in place of a command or of a service |
| `Sources/DwarfshellCore/FileTools.swift` | The three tools for files: what a call asks, the page of a file as the model reads it, the replacement of a passage that must be there once, and the scripts that read and write the file where the commands of the project run |
| `Sources/DwarfshellCore/LoopDetector.swift` | Finds a thought that goes round in circles. The same call repeated with the same result is counted by `ChatEngine.swift` |
| `Sources/dwarfshell-check/trial.swift` | The measure of the agent on an exercise of ds4: see [What helps the agent](../architecture/agent-effectiveness.md) |
| `Sources/DwarfshellCore/Models.swift` | A chat and its messages, as they are saved and as they are sent to the model |
| `Sources/DS4Link` | What the Mac and the iPhone say to each other: messages, keys and signatures, connection. And what they both have: the icons, the dictation. The only part that runs on both |
| `Sources/DwarfshellCore/RemoteHost.swift`, `Sources/DwarfshellCore/RemoteDesk.swift`, `Sources/DwarfshellCore/RemoteStore.swift` | The Mac's side: who comes in, what they see and do, what is remembered |
| `Sources/DwarfshellMac/Remote.swift` | Settings of the iPhones, the code, the sign that one is connected |
| `Sources/DS4Link/JellyIcons.swift`, `Sources/DS4Link/JellyColor.swift` | The [Jelly](https://madeofjelly.com) icons, and the colour the user gives to one. Here because the Mac and the iPhone show the same ones |
| `Sources/DS4Link/VectorIcon.swift` | Draws the Mac's icons on the iPhone, which cannot read them. A test compares each with the Mac's |
| `Sources/DS4Link/DemoMac.swift`, `iphone/App/Demo.swift` | The invented Mac of the demo. It takes the place of the connection, so the screens are the real ones |
| `Sources/DS4Link/Notice.swift` | The little that goes to iCloud |
| `Sources/DwarfshellMac/PhoneNotices.swift`, `CloudNotices.swift` | When to tell an iPhone through iCloud, and how |
| `iphone/` | The iPhone app |
| `Sources/DwarfshellCore/ContextUse.swift`, `Sources/DwarfshellMac/ContextPanel.swift` | What fills the context, by kind. The total comes from the model, the split is an estimate |
| `Sources/DwarfshellCore/IdleTimer.swift` | When the unused model leaves the memory |
| `Sources/DwarfshellCore/Workshop.swift` | Runs and stops commands in the workshop |
| `Sources/DwarfshellCore/Commands.swift`, `Sources/DwarfshellCore/Subprocess.swift` | What a command is wherever it runs: the approved command, how it ended, the contract of who runs it, the clock that leaves out the time spent waiting for the user, and the child process with its bounded output |
| `Sources/DwarfshellCore/WorkshopSetup.swift` | What the window shows while the place of a project is prepared, one project at a time |
| `Sources/DwarfshellCore/Sessions.swift`, `Sources/DwarfshellMac/SessionsView.swift` | Programs that stay on: their list, their output, their end and the port of the light ones |
| `Sources/DwarfshellCore/Browser.swift`, `workshop/browser.py`, `workshop/add-browser.sh` | The browser of the agent: its picture, what drives it from inside the workshop, how it gets there |
| `Sources/DwarfshellCore/ProjectPlace.swift` | Sends each project to its own place: the VM, or the Mac |
| `Sources/DwarfshellCore/LightMode.swift` | Light projects: runs and stops commands on the Mac |
| `Sources/DwarfshellCore/Fence.swift`, `Sources/CFence` | The rules of the fence, its test, and how to find what runs in it |
| `Sources/DwarfshellCore/LightFolder.swift` | Which folders can become a light project |
| `Sources/DwarfshellCore/LightFilter.swift`, `Sources/DwarfshellCore/LightSites.swift` | The way out to the web of light projects, their sites and their log |
| `Sources/DwarfshellCore/LightCopies.swift` | Copies and restoring of light projects |
| `Sources/DwarfshellCore/ProjectFiles.swift` | Copies between Mac and project |
| `Sources/DwarfshellCore/Sites.swift` | Talks to the guardian |
| `Sources/DwarfshellCore/SitePacks.swift` | The packs of sites by theme |
| `Sources/DwarfshellCore/Space.swift`, `Sources/DwarfshellMac/SpaceViews.swift`, `Sources/DwarfshellMac/SpaceDrawing.swift`, `workshop/usage.py` | How full the VM is, its drawing, and how it grows |
| `Sources/DwarfshellMac/IsoDrawing.swift` | The pieces of the drawings seen from a corner: of a project, and of the memory and the disk |
| `Sources/DwarfshellMac/IsoNames.swift` | Finds room for the names of a drawing that was turned |
| `Sources/DwarfshellCore/Snapshots.swift`, `workshop/copies.py` | Copies and restoring |
| `Sources/DwarfshellCore/Repository.swift` | Clone, changes and sending |
| `Sources/DwarfshellCore/Keys.swift` | Keys and Keychain |
| `Sources/DwarfshellCore/Doors.swift`, `Sources/DwarfshellMac/DoorSetup.swift`, `Sources/DwarfshellMac/DoorsView.swift` | The services of a project, their actions and permissions, the question before each one |
| `Sources/DwarfshellCore/DoorClient.swift`, `Sources/DwarfshellCore/DoorLogin.swift`, `Sources/DwarfshellCore/DoorKeeper.swift` | Speaks MCP with a service, signs in through the browser, keeps and renews the token |
| `Sources/DwarfshellCore/Monitor.swift`, `Sources/DwarfshellCore/FileChanges.swift` | Activity: commands, network, files. Version of the environment |
| `Sources/DwarfshellCore/IconState.swift`, `Sources/DwarfshellCore/IconArt.swift`, `Sources/DwarfshellMac/DockIcon.swift` | The icon: rules, drawing and Dock. Inspired by the logo of ds4 |
| `Sources/DwarfshellMac/IconGuide.swift` | The page that explains the icon |
| `Sources/DwarfshellMac/PinnedProjects.swift`, `Sources/DwarfshellCore/PinnedOrder.swift` | Pinned projects, their order and the button for a new one |
| `Sources/DwarfshellMac/ProjectLook.swift` | Name, color and icon of a project |
| `Sources/DwarfshellMac/DeleteProjectSheet.swift`, `workshop/delete-project.sh` | Deletes a project for good, after its slug has been typed |
| `Sources/DwarfshellMac/JellyFilm.swift`, `Sources/DwarfshellMac/JellyMoves.swift` | Their original movements, and what plays them. The second is written by `icon/jelly-moves.mjs`, which runs the code of Jelly and records it |
| `translations/*.xcstrings`, `Sources/DwarfshellMac/AppLanguage.swift` | Texts in the various languages and choice of the language |
| `Sources/DwarfshellCore/ScriptText.swift` | Translates the sentences that come from the VM's scripts |
| `Sources/DwarfshellMac/Notifier.swift` | Notifications: only the chat's name, because they show on the locked screen too. Commands are approved only in the window, where they are seen in full |
| `Sources/DS4Link/Voice.swift`, `Sources/DS4Link/VoiceWave.swift`, `Sources/DwarfshellMac/Dictation.swift`, `iphone/App/Dictation.swift` | Dictation: the model that listens, the microphone, the text that grows in the message and the drawing of the voice, the same on the Mac and on the iPhone. Then the button of each app |
| `Sources/DwarfshellMac/About.swift`, `VERSION`, `CREDITS.md`, `licenses/` | Version and credits |
| `workshop/prepare-*.sh` | Prepare VM, network rules and workshop |
| `workshop/migrate.sh` | Updates a VM prepared by version 0.1 |
| `workshop/check.sh` | Verifies the environment before every command |
| `workshop/guardian.py` | The guardian, a mitmproxy addon |
| `workshop/test-network.py` | The attempts to get around it, from inside a workshop |
