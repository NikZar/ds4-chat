# The icon

![The states of the icon, light and dark](../../icon/states.png)

From left to right: off, loading, ready, inference, command, finished, finished while the model works
on another chat, waiting for you. **The fire tells about the engine, the monolith speaks to the
user.** The colors of the fire follow the temperature of a white dwarf, in reverse.
In the app, "Help", "What the Icon Says" explains the states and the astrophysics.

In the Dock the icon moves only when needed: when still, it uses nothing. With "Reduce motion" only
the colors change. The server does not say how far loading has gone, so the fire stops at orange until
the model is ready.

Drawing and rules are in `IconArt.swift` and `IconState.swift`. After a change,
`swift run dwarfshell-check - icon` draws the files in `icon` again; the one shown while the app is closed
also needs `iconutil -c icns icon/AppIcon.iconset -o icon/AppIcon.icns`.
