# Screenshots

The pictures of this documentation are made by the app itself, so they can be made again whenever the
interface changes.

## The Mac

```sh
./build.sh
docs/shots/shots.sh        # chats, a light project, the settings
docs/shots/shots.sh vm     # also an isolated project, in the virtual machine
```

`DWARFSHELL_SHOTS_CHECKS=1` before the command makes, in place of the pictures of the guide, a few in `.build/shots/checks`:
the panel of the project in lower windows, to look at after a change of its layout. The app draws them itself, so they come out
also with the screen locked, which the pictures of the guide do not: those need the Mac unlocked and its screen on.
With `DWARFSHELL_SHOTS_CHECKS=settings` they are the pages of the settings, with the bar of what waits for a restart.

The script builds the app once more with `Shots.swift` in it, opens it for a few minutes and writes the
pictures in `docs/images/mac`. `Shots.swift` is compiled only here (`-DSHOTS`): the app that people download
does not have it.

| What | Real or invented |
| --- | --- |
| The app, its windows, its stores of chats and settings | Real |
| The commands, the fence, the filter, the copies of the files, the virtual machine | Real: the commands run |
| The model | A stand-in, `docs/shots/ds4-server`, which answers from `docs/shots/replies.json` |
| The chats and the project | Invented, and made again at every run |

Nothing of yours is read or changed. That app has another bundle identifier, so its preferences are its own;
its data, the stand-in and the folder of the light project are in `/Users/Shared/Dwarfshell Demo`, deleted at
the end, so that no picture shows the name of a person. With `vm` it makes the project "Trip to Lisbon" in the
virtual machine and deletes it at the end. One command of the light project asks for `fonts.googleapis.com`,
and one of the isolated project for `en.wikipedia.org`: they are really fetched.

The app saves its own window, which needs no permission to record the screen. The texts are in English
because the script starts the app in English.

**To add a picture**: add a scene in `Shots.swift`, and a reply in `replies.json` if the scene asks the model
something. A reply is chosen by words of the request (`when`), and has one step for each result that came back
before it: `think`, `say`, `run` for a command, `session` for a program that stays on.

## The iPhone

The pictures in `docs/images/iphone` come from the iOS Simulator, with the demo of the app ("Try Without a
Mac"): an invented Mac, with no model and no connection.

```sh
xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100
xcrun simctl io booted screenshot docs/images/iphone/home.png
```
