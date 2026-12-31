# From an iPhone

A paired iPhone is a second remote control for the same app. The two talk directly, on the local network
or through a VPN of yours, without a server or an account. It is off until you turn it on in the settings.

```mermaid
sequenceDiagram
    participant U as You
    participant P as iPhone
    participant A as Dwarfshell on the Mac
    U->>A: Pair an iPhone
    A-->>U: a code on the screen, for two minutes
    U->>P: frames it
    P->>P: makes two keys in the Secure Enclave
    P->>A: proves it has seen the code, gives the public keys
    A-->>P: a secret for this iPhone only. The code is now worth nothing
    Note over P,A: From now on
    P->>A: opens an encrypted connection with the secret
    A->>P: a random challenge
    P->>A: the challenge, signed with the first key
    A-->>P: chats, and what the agent asks
    U->>P: Run
    P->>U: Face ID or passcode
    P->>A: yes to this exact question, signed with the second key
    A->>A: is it what I am asking now?
    A-->>P: the result
    U->>P: changes a setting of a project
    P->>A: asks for the settings
    A-->>P: their values, with a new random number
    P->>U: Face ID or passcode
    P->>A: this value, for this project, signed with the second key
    A->>A: is it on the short list below?
    A-->>P: the values as they are now
```

| An iPhone can | It cannot |
| --- | --- |
| Read the chats, without the reasoning; files show only their names | See the keys, or the files of the projects |
| Write in a chat, or start one, also in a project that exists, and choose how much it reasons | Make or delete projects, delete chats |
| Stop the reply | Change the settings of the app |
| Allow one command, or one site once, with Face ID or the passcode | Block a site, or allow one that is on the list of dangerous sites |
| Change the confirmations of a project, and choose between chosen sites and reading the whole web, with Face ID or the passcode | Choose the open web, which also sends data |
| Allow a site for good, only to read, or remove one, with Face ID or the passcode | Let a site receive data |
| Decline | Go back to a version, send code to a repository |

The Mac enforces the list: a request for anything else does not exist in the protocol (`Wire.swift`).
In a project that "Works on its own" a message is enough to make commands run, as on the Mac: an unlocked
iPhone can do that without Face ID. "Asks every time" asks for each command.

| Attempt to get in | What happens |
| --- | --- |
| Somebody on the same Wi-Fi network | Without the secret the connection does not open, nor can they pretend to be the Mac. Each connection has its own keys, so traffic recorded today stays closed even if the secret leaks later |
| A photo of the code | It works once, for two minutes, while it is on screen. The Mac shows who has paired |
| A copy of the data of the iPhone app | The private keys cannot leave the Secure Enclave of that iPhone |
| An old yes, or a yes for another command | The signature covers the whole question and a random number used once |
| A change of the settings that the user did not make | It is signed too, for that project and that value, and can never be taken from a yes to a command |
| A lost iPhone | "Remove" on the Mac closes its connection and forgets it. Until then the passcode of the iPhone protects it |

**Dictation.** The iPhone transcribes by itself, with the model of iOS (from version 26), which runs on it. The Mac takes no
part and does not know whether a message was spoken or typed. An iPhone that cannot run the newer model of Apple uses the one of
the keyboard's dictation, also on the device. The microphone is open only while the wave is on screen: it closes with the
message, the chat or the app.

```mermaid
flowchart LR
    voice["Your voice"] --> model["Speech model of iOS,<br/>on the iPhone"]
    model --> box["Message box"]
    box -->|"only when you send it"| mac["Dwarfshell on the Mac"]
    apple["Apple"] -.->|"the language, once"| model
```

**VPN.** If your VPN lets the iPhone reach the Mac, it works from anywhere. The addresses the Mac has while the
code is shown, and at every connection, are remembered, the VPN's too. Otherwise write the Mac's address in the
settings of the iPhone app; the port is 47474. Do not open that port on the router.

**Limits.** The Mac must be awake with Dwarfshell open: "Keep the Mac awake" helps, but not with the lid closed.
While control from an iPhone is on, closing the window does not quit the app. Only the latest 80 messages of a chat are shown, and
files cannot be attached. If the environment of a project is off, prepare it on the Mac.

**Notifications.** For about half a minute after you leave the iPhone app it still listens, and tells you itself, with
the names of the chat and the project. After that, with the [setup for notifications](../development/building.md#notifications-with-the-iphone-app-closed):

```mermaid
sequenceDiagram
    participant A as Dwarfshell on the Mac
    participant C as Your private iCloud
    participant P as iPhone
    P->>C: tell me of new notices (once)
    A->>A: the agent waits or has finished,<br/>and a paired iPhone is not connected
    A->>C: which of the two, and the random number of the chat
    C-->>P: Apple's notification, with a fixed text
    Note over P: a tap opens the app
    P->>A: connects directly, as always
```

The notice has no messages, commands or names, and allows nothing: a yes still needs the direct connection and Face
ID. Apple may deliver it late or not at all. Each notice deletes the one before. Turn it off in "iPhone" on the Mac.
