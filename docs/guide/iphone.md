# From an iPhone

A paired iPhone is a second remote control for the app on the Mac. You follow what the agent does, write to
it, and answer when it asks. The two talk directly, on the local network or through a VPN of yours, without a
server or an account.

<img src="../images/iphone/home.png" alt="The chats of the Mac, on the iPhone" width="260"> <img src="../images/iphone/chat.png" alt="A chat on the iPhone" width="260"> <img src="../images/iphone/ask.png" alt="A command that waits for a yes" width="260">

## Getting the app

The app for the iPhone is not in the App Store yet. For now you install it from Xcode:
see [Building](../development/building.md#the-iphone-app).

**Without a Mac**, "Try Without a Mac" opens a demo: an invented Mac, with chats, a command to allow and the
settings of a project. No model answers there, and nothing leaves the iPhone.

## Pairing

1. On the Mac: settings (⌘,), "iPhone", "Allow control from an iPhone", then "Pair an iPhone…".
2. Frame the code with the app. It works once, for two minutes.

macOS and iOS ask to use the local network: allow it on both. If the firewall of the Mac asks about incoming
connections, allow them for Dwarfshell.

![The settings for the iPhone, on the Mac](../images/mac/settings-phone.png)

## What you can do

| An iPhone can | It cannot |
| --- | --- |
| Read the chats | See the keys, or the files of the projects |
| Write in a chat, or start one, also in a project | Make or delete projects, delete chats |
| Stop the reply | Change the settings of the app |
| Allow one command, or one site once, with Face ID or the passcode | Allow a site that is on the list of dangerous sites |
| Change the confirmations of a project | Choose the open web |

The commands of a light project are approved only on the Mac.

## Good to know

- The Mac must be awake with Dwarfshell open. "Keep the Mac awake" helps, but not with the lid closed.
- With a VPN that lets the iPhone reach the Mac, it works from anywhere. Do not open the port on the router.
- A lost iPhone: "Remove", on the Mac, closes its connection and forgets it.

How pairing works, and what stops who tries to get in, is in [From an iPhone](../architecture/iphone.md).
What the apps do with your data is in [Privacy](../../PRIVACY.md).
