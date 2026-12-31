# Privacy

Dwarfshell has no accounts, no ads, no analytics and no server of its own. Its author receives nothing from
the apps, except what you choose to send. Last change: 31 December 2026.

## The iPhone app

- **It talks only to your Mac**, directly, with an encrypted connection: on your network, or through your own VPN.
- **On the iPhone** it keeps the pairing with your Mac, in the Keychain, and your choices about notifications. The
  chats are read from the Mac each time and are not saved.
- **The camera** only reads the code that pairs the two devices. No picture is kept.
- **The microphone** is used only while you dictate. The iPhone writes the text itself: the audio is not saved and does not
  leave it. iOS downloads the language from Apple the first time, if it is missing.
- **Face ID** is handled by iOS: the app learns only whether it was you.
- **The demo** is invented and sends nothing.
- "Unpair This Mac" deletes the pairing from the iPhone. "Remove", in the settings of the Mac, deletes it there.

**Notifications with the app closed** exist only in an app you build yourself with your own Apple developer account.
They go through your private iCloud, which the author cannot read, and say only that the agent waits or has finished.

**TestFlight** is Apple's. If you install the app from there, Apple gives the author crash reports, data about
the use of the test app and the kind of device. Feedback you send from TestFlight arrives too, and may carry your name and
email address. An invitation by email also shows them; a public link does not:
[TestFlight & Privacy](https://www.apple.com/legal/privacy/data/en/test-flight/).

## The Mac app

Chats, projects and the model stay on your Mac, and the model runs there. Dictation is done on the Mac too. The app uses
the Internet for what you ask it: downloading the model, Lima and the language of dictation, preparing the virtual machine,
copying a repository you connect, reading the sites you allow for a project, and using the services you connect to one as “doors”. By itself, while the virtual machine is on,
it only downloads a public list of dangerous sites from GitHub, about every 8 hours.
Those sites see your visit, as with a browser, and an allowed site could receive what the agent writes to it.
A service behind a door receives what each action sends: the app shows it to you before, until you unlock that action. Where
each thing is kept is in the [README](README.md#where-the-data-is).

## Questions

Open an [issue](https://github.com/NikZar/dwarfshell/issues). It is public: do not write private things there.
