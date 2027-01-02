# Customization

The settings (⌘,) take the place of the chats in the same window: the sidebar lists the pages.
The card shows the page you choose. "Back to the chats" (Esc) returns to the chat you left, as it was; a mark
next to it says when a chat waits for you or has an answer to read.

The button next to those of the window (⌃⌘S) hides the sidebar, here as with the chats. The choice is one: a hidden
sidebar stays hidden going from the chats to the settings and back. Then the pointer at the left edge of the window
brings it over the card, and the arrow next to the title, or Esc, goes back to the chats.

What you change holds at once. Only what needs a restart waits: then a bar at the bottom of the page says so, with "Undo
Changes" to go back and "Apply" to go on. It is there for the model, for the memory and the disk of the projects, and for the language.

```mermaid
flowchart LR
    chats["Sidebar: chats<br/>Card: the open chat"] -->|"gear or ⌘,"| settings["Sidebar: pages<br/>Card: the settings"]
    ring["Ring, Manage"] -->|"Memory and disk"| settings
    settings -->|"Back to the chats, or Esc"| chats
    settings -->|"⌘N, ⌘0…⌘9, a notification"| other["The chat you asked for"]
```

## Appearance and language

![Appearance and language](../images/mac/settings-look.png)

- **Theme**: three small windows show the choices: the same as the Mac, light, or dark.
- **Language**: English, Spanish, French, Italian or German. At first the app follows the language of the
  Mac, and uses English if that is not among these. A change applies the next time the app opens.
  Dates, times and numbers always follow the region of the Mac.

Chats, commands with their results and the instructions for the model are not translated.

## The look of a project

Right click on a project in the sidebar and choose "Customize…": you can change its name, its color and its
icon, an emoji or one of the app's own. Pinned projects stay at the top of the sidebar, in the order you give them by dragging.

## Chats and projects

![The starting values of chats and projects](../images/mac/settings-work.png)

The values that new chats and new projects start with:

- how much a new chat reasons;
- whether a new project asks before every command;
- its web: only chosen sites, or reading all of it;
- the package sites and the site packs it starts with;
- whether it is pinned;
- after how many commands of the same request the agent stops to ask.

## Notifications

The app can tell you when the agent waits for an answer and when it has finished. A notification shows only
the name of the chat, because it appears on the locked screen too.

## The model

![The settings of the model](../images/mac/settings-model.png)

- **Models on this Mac**: the one in use and those that wait. "Use This" changes the model as soon as the agent has
  finished; a chat that goes on says where, and the new model reads it again from the start. A model you no longer need
  can be deleted, but not in a ds4 folder of your own: there the app only adds.
- **Add a model**: what you can download, with the size, whether it fits in the memory of this Mac, and whether it was
  tested with Dwarfshell. One download at a time; you can pause it and it continues from where it stopped. Only the
  smallest Mistral 5 Nano was tested so far. If you try another, [tell us how it goes](https://github.com/NikZar/dwarfshell/issues).
- **Read the model from the disk**: for a model larger than the memory. Part of it stays on the disk, and replies are
  slower. "Automatic" does it only when it is needed.
- **Context**: how much the model can keep in mind in one chat. More context takes more memory.
- **Faster generation (MTP)**: the model guesses a few words ahead and then checks them. Not every model can: for the
  others the option is off.
- **Freeing the memory**: without use for 5 minutes the model leaves the memory of the Mac, and comes back when
  you return. You can change the time.
- **Power**: less keeps the Mac cooler and quieter, and the replies slower. Only for the models that ds4 can change this way.
- **Advanced**: the ds4 folder, which is the one included in the app or one of your own, and steering. See
  [The engine](../architecture/engine.md#advanced-settings-of-the-model).

![The models that can be added](../images/mac/add-model.png)

## Memory and disk

The model and the projects share your Mac. Isolated projects all work in one closed room inside it, the virtual
machine, and you choose how large it is. The drawing at the top shows what is where, and how full it is:

- **Memory** is the workbench: it serves while the commands work, then it is free again.
- **Disk** is the cupboard: files, saved versions and programs stay there, also when the Mac is off.
- **Installed programs** are a shelf of the cupboard, for what the agent installs.

Point at a part of the drawing, or at its row, to read what it is. Each row has its size in a menu: the memory can
also go back down, the disk and the programs only grow. A light project works in a folder of the Mac, and does not use
this space.

The ring next to the settings turns orange when one of the three is nearly full, and a click shows them. The details
are in [Space for the projects](../architecture/space.md).

![Memory and disk](../images/mac/settings-space.png)

## The icon

The icon in the Dock tells what the app is doing: the fire tells about the engine, the monolith speaks to you.
"Help", "What the Icon Says" explains every state.

![The states of the icon, light and dark](../../icon/states.png)
