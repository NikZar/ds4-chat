# Tests

```sh
swift test
swift run dwarfshell-check ../ds4         # with the real model, about a minute
swift run dwarfshell-check ../ds4 test    # real commands in the project "test", approved automatically
swift run dwarfshell-check ../ds4 light   # a light project, with the real model and no VM
swift run dwarfshell-check ../ds4 sessions # only the running programs of a light project, with the real model
swift run dwarfshell-check ../ds4 correct  # a correction written while the agent works, in a light project, with the real model
swift run dwarfshell-check ../ds4 show     # only what a reply asks the app to draw, in a light project, with the real model
swift run dwarfshell-check ../ds4 doors   # the doors, with the real model and a stand-in service; "doors real" also asks DeepWiki, on the Internet; "doors figma" the Figma open on this Mac
swift run dwarfshell-check - test files   # only the files that come and go in an isolated project, without a model
swift run dwarfshell-check - test sessions # only the running programs of an isolated project, without a model
swift run dwarfshell-check - test browser # only the browser of the agent, without a model; ../ds4 instead of - for the model too
swift run dwarfshell-check - test         # only the workshop, without a model
swift run dwarfshell-check - voice        # dictation, from a synthetic macOS voice (it_IT for Italian)
swift run dwarfshell-check - delete       # makes the project test-delete and deletes it
swift run dwarfshell-check - space        # makes a VM of its own, changes its space and deletes it
swift run dwarfshell-check - git          # repositories, with a fake GitHub on disk; empties the project test-git
swift run dwarfshell-check ../ds4 trial ledger ~/trials/one   # a measure, not a check: four requests of an exercise of ds4, graded by ds4; up to 80 minutes
```

`ModelTextTests.swift` and `SavedFormatTests.swift` compare what the app writes with the files in `Tests/Pinned`: the system prompts, the tools, a whole chat as the model reads it and the other texts for the model, then a chat and the settings of the projects as they are saved, and the names of the preferences. A model that has started a chat, and whoever already uses the app, go on reading those. When one changes on purpose, `DWARFSHELL_PIN=1 swift test` writes the files again, except the two in `Tests/Pinned/saved`: read the difference before keeping it.
The checks on a light project (`light`, `sessions`, `correct`, `show`, `doors`) start from `AppParts`, the same joints as the app, with folders and settings of their own; `AppPartsTests.swift` tries those joints without a model. The checks in the VM give the engine fixed answers about the project instead, because each tries one answer at a time.

The tests that need preferences of their own take them from `TestDefaults.swift`, which keeps them in a temporary folder: nothing is left among the preferences of the Mac.

`PreferencesTests.swift` reads the preferences as a new Mac has them, as the user leaves them and as older versions wrote them. `ProjectLifeTests.swift` creates and deletes projects without a VM: a stand-in takes the place of the guardian for the values a project starts with, and a light project is deleted for real, in a temporary folder.
`SitesWorkTests.swift` allows, blocks and removes sites as the "Firewall" tab does, on a light project.
`GuardianTests.swift` puts a small script in place of `limactl` and keeps in `Tests/Pinned/guardian` every line the app sends to `control.py`; it also reads the answers as the guardian writes them, with what an older one leaves out. `AgentScriptsTests.swift` keeps in `Tests/Pinned/scripts` the text of the shell programs the app runs inside a workshop. Both change only on purpose, and a change is tried in a real VM with `dwarfshell-check`, because a VM prepared by another version of the app must go on working.

`EngineResultTests.swift` goes through every way a command can end in the engine, against a stand-in model that calls what the message lists: the result the model reads, the question and its warning, the notice for the user. With the transcripts of the tests on the services and on the browser, they are kept in `Tests/Pinned/engine`.
`FileToolsTests.swift` tries the three tools for files: the matching and the pages by hand, the scripts with a real Bash and inside the fence of a light project, where they must not get out, and every way a call can end in the engine, kept in `Tests/Pinned/engine/files.txt`. `dwarfshell-check - test files` runs the same scripts in a real workshop.
The measure `trial` is described in [What helps the agent](../architecture/agent-effectiveness.md): it needs the folder of ds4 with its tests, Python and Git, and it writes its results in a new folder that you name.
`ReplyReaderTests.swift` gives the reader of a reply its pieces by hand: calls that arrive in parts, a reply cut short, a thought that repeats itself.
`SourceFilesTests.swift` fails when [the list of the source files](source-files.md) names a file that is not there, or when `ScriptText.swift` translates a sentence that no script says any longer.
`ServerKeyTests.swift` starts a stand-in `ds4-server` that asks for the key of `--api-key-file` as the option proposed to ds4 does, and one without the option: the first must serve the app only, the second must start as before.
`DoorTests.swift` talks to `service.py`, a stand-in for the services behind a door, with sign-in, renewals and deceptions.
`LightTests.swift` tries to get out of the fence and around the filter, with real commands on this Mac.

The project `test` must have been prepared first, from the app or with `prepare-environment.sh`.
