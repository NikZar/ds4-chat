# Building

## The Mac app, from the source

This needs [Xcode](https://apps.apple.com/app/xcode/id497799835) 26 or later, opened once to finish its
installation, and so macOS 15.6.

```sh
git clone https://github.com/NikZar/dwarfshell.git
cd dwarfshell
./build.sh
open "build/Dwarfshell.app"
```

The build also downloads ds4 from its own repository, at the commit written in `DS4_COMMIT`, builds it and puts it in the app.
None of its code is in this repository. `release.sh` makes the file of the download.

| What you see | What to do |
| --- | --- |
| `./build.sh` cannot find the tools | `sudo xcode-select -s /Applications/Xcode.app`, then open Xcode once |
| "Built without ds4", from `./build.sh` | It could not be downloaded or built: check the connection and repeat |

The app has no package dependencies; what it works with is listed in [CREDITS.md](../../CREDITS.md).

## The iPhone app

To only use the app, install the [beta from TestFlight](https://testflight.apple.com/join/nwP9z3yB). To build it yourself,
you install it from Xcode, with your Apple Account. With a free account it stops opening after 7 days, until you
install it again. It takes the place of the beta on that iPhone, and the other way round, if the bundle identifier is the same.

1. Open `iphone/Dwarfshell.xcodeproj`, connect the iPhone and choose it at the top.
2. In "Signing & Capabilities" choose your team and, if Xcode asks, another bundle identifier. To keep them out
   of Git, write them in `iphone/Local.xcconfig` instead: `iphone/Signing.xcconfig` says how.
3. Press Run. The iPhone may ask to turn on Developer Mode and to trust you as a developer.

Then pair it with the Mac: see [From an iPhone](../guide/iphone.md).

To try the iPhone app without the model: `swift run dwarfshell-check - phone`. In the simulator there are no camera
and no Secure Enclave: paste the code that it prints. After adding a file to the iPhone app, run `xcodegen` in `iphone`.

`iphone/testflight.sh` sends the app to TestFlight, without the notices through iCloud: they need a Mac app built with the
same developer account. `iphone/testflight.sh --test` only builds it. The texts for App Store Connect are in `iphone/TESTFLIGHT.md`.

## Notifications with the iPhone app closed

They are optional and need a paid Apple developer account, with the same Apple
Account in iCloud on the Mac and on the iPhone. Write the container in `iphone/Local.xcconfig`, as
`iphone/Signing.xcconfig` says, then run `./sign-setup.sh` once a year and `./build.sh`. The script adds the app, the
container and this Mac to your developer account; a container can never be deleted. Without it everything else works.

The download does not have them: it does not notify the iPhone while the app there is closed.
How they work is in [From an iPhone](../architecture/iphone.md).

## Versions

The version is in `VERSION`; `./build.sh` writes it into the app, and "About Dwarfshell" and "Info" in the settings show it
with the credits. What changes in each version is in [CHANGELOG.md](../../CHANGELOG.md). For a new version: move the
entries out of "Unreleased", update `VERSION`, and tag the commit `vX.Y.Z`. `swift test` fails if the two
do not match.

## From the terminal

The steps that prepare an isolated project, without the app: `workshop/prepare-environment.sh dwarfshell-linux NAME`.
Without `NAME` it prepares only the virtual machine. See [Isolated projects](../architecture/isolated-projects.md).
