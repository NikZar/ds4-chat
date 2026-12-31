# Texts for TestFlight

To paste in App Store Connect, in the TestFlight page of the app. The build comes from `iphone/testflight.sh`.

**Privacy policy**: https://github.com/NikZar/dwarfshell/blob/main/PRIVACY.md

**Beta App Description**

> Dwarfshell is a native chat for the AI model that runs on your own Mac with ds4. From the iPhone you read the chats,
> write, stop, and allow or decline what the agent asks, with Face ID. The two devices talk directly, without accounts
> or servers. To use it you need Dwarfshell on a Mac: https://github.com/NikZar/dwarfshell. Without a Mac, choose
> "Try Without a Mac" to see a demo. This is a first proof of concept, not finished work.

**What to Test**

> Try the demo, or pair your Mac: on the Mac open the settings, "iPhone", then "Pair an iPhone…". Tell me what is
> unclear, above all when the agent asks for permission. Notifications arrive only for about half a minute after you
> leave the app. With iOS 26, try to dictate a message too: does it stop when it should, also with headphones or when a
> call comes in?

**Notes for the review** (sign-in is not required)

> This app is the remote control of a Mac app, Dwarfshell, which runs an AI model locally. The Mac needs about 48 GB of
> memory and a 34 GB download, so the app has a demo that needs no Mac, no account and no network:
>
> 1. Open the app and tap "Try Without a Mac".
> 2. Tap "Waiting for your answer". The agent asks to run "npm test". Tap "Run" and confirm with Face ID or the
>    passcode, or tap "Decline".
> 3. Write a message in any chat. The replies are written beforehand and say so. In the project "Website" a message
>    makes the agent ask for a command, then for a website.
> 4. The button at the top right of a chat opens its settings. "Leave" on the first page closes the demo.
>
> The commands of the demo are invented: the iPhone never runs code. With a real Mac, commands run in a virtual machine
> on that Mac. The camera is used only to read the pairing code, and the local network only to reach the user's Mac.
> The microphone is used only to dictate a message, with the on-device speech model of iOS: the audio is not saved or sent.
