# If something does not work

## The status page

Open "Help", "Check the Status": it shows what is missing and what to do.

![The status page](../images/mac/settings-status.png)

## Common problems

| What you see | What to do |
| --- | --- |
| "ds4-server was not found" | Choose the ds4 folder in the settings (⌘,), or "Use the Included One" |
| The model does not start | Close other programs that use a lot of memory, and any other ds4; or choose a smaller context in the settings |
| "Lima is not installed" | "Install Lima", or `brew install lima` before macOS 26 |
| The environment is off, for example after restarting the Mac | "Prepare the environment", in the project |
| No command runs in a light project | The app tests the fence of macOS at each launch: if the test fails, nothing runs, and the chat says so. Quit the app and open it again |
| A program says that its port is in use | In a light project a running program can listen only on the port in `PORT`: Vite needs `--strictPort` |
| The iPhone does not find the Mac | Allow the local network on both, and keep the Mac awake with Dwarfshell open |
| In the status page, under "Ready": "Other programs on this Mac can use the model too" | Nothing is broken. The ds4 in use cannot ask who calls it for a key, so a program on your Mac, or a page open in your browser, could use the model or keep it busy; they cannot read your chats. With a ds4 that has the option `--api-key-file` the app closes this by itself, and the line goes away |

Problems while building from the source are in [Building](../development/building.md).

## Where your data is

Everything is in `~/Library/Application Support/Dwarfshell`, readable only by you but not encrypted.
The files of isolated projects are in the virtual machine. [Where the data is](../architecture/data.md) lists
every kind of data.

## Removing everything

1. Delete the app.
2. Delete `~/Library/Application Support/Dwarfshell`. The model is there.
3. Delete the virtual machine: `limactl delete --force dwarfshell-linux`. This also deletes the files of
   the isolated projects.

In older versions the virtual machine was called `lab4`: if `limactl list` still shows it and you made it with
Dwarfshell, delete it the same way. The folders of light projects are yours and stay where they are.
