# Doors

A door lets the agent of one project use a service that speaks [MCP](https://modelcontextprotocol.io), such as Notion or
Figma. You add its address in the project's "Doors"; the services that run on this Mac work too, if they already listen on an address
like `http://127.0.0.1:3845/mcp`. The app never starts a program for this.

```mermaid
sequenceDiagram
    participant M as Model
    participant A as Dwarfshell
    participant U as You
    participant S as Service
    Note over A,S: Once, when you add the door
    A->>S: which actions do you have?
    U->>S: you sign in, in your browser
    S-->>A: a token, kept in the Mac's Keychain
    U->>A: choose the actions that the agent knows
    Note over M,S: Each time
    M->>A: proposes an action, with its data
    A->>S: is the action still as you chose it?
    opt Not unlocked, or changed by the service
        A->>U: shows the service, the action and all the data
        U->>A: no, once, or always
    end
    A->>S: the action, with the token
    S-->>A: answer
    opt With images
        A->>A: saves them in the project, in "received"
    end
    A-->>M: answer, treated as data
```

- **Every action asks first**, in projects that work on their own too, until you choose "Always allow in the project" for that one. If the
  service later changes the name, the text or the data of an action, the permission ends and the app asks again.
- **The agent never sees the token.** The calls start from the app, not from the workshop or the fence. If the service repeats the token
  in an answer, the app covers it.
- A chat keeps the actions that were chosen when it began: they are part of what the model has already read. When a new door is missing, the chat says so and offers a new one. Taking an action away works at once
  everywhere.
- The model cannot see the images that a service sends: the app saves them in the folder `received` of the project, never over another file, and the agent
  tells you where. Only PNG, JPEG, GIF and WebP, 10 for each answer. They are written from inside the workshop or the fence, so a link put there by the agent cannot take them elsewhere.
- An action is never repeated by itself. If the service does not answer in time, the app says that it may have been done all the same.
- The app connects only over HTTPS, or to this Mac, follows no redirects, and stops a sign-in whose addresses do not match the service or lead into
  the local network.
- The questions appear only on the Mac: a paired iPhone cannot answer them. It can read the finished actions in the chat, like everything else there.

Limits: what the agent reads in a service enters the chat, so it could end up in the sites you have allowed. For this reason a project with doors cannot
have "Open web, not safe", and "Reads the whole web" shows a warning. The text of a service may have been written by others to deceive the agent: read what each
question sends. "It only reads" is the word of the service, and the app cannot check it. The app cannot undo what an action has done. Some
services let in only the apps they know: there you need a token, if they give one. MCP servers that are programs to start on the Mac do not work.
