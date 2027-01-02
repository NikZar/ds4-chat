# Chats

## Writing

Write in the box at the bottom and press Return. You can go on writing while the model works: what you send
waits, and leaves when the reply has ended.

![A chat without a project](../images/mac/chat.png)

- **New chat**: ⌘N, or the button at the bottom of the sidebar.
- **Stop the reply**: ⌘. or the "Stop" button.
- **Attach a file**: drag a text file, a PDF or an image onto the window. Of a PDF the model reads the text; a scan, which has none,
  goes as pictures of its first pages, ten at most. When a file cannot be attached, the reason is above the message box.
- **Previous and next chat**: ⌥⌘↑ and ⌥⌘↓.

## How much it reasons

Before the first message you choose how much the model reasons. More reasoning gives better answers to hard
questions, and takes longer. The choice cannot change later in the same chat: the model would have to read
everything again. The value for new chats is in the settings, "Chats and projects".

## Dictation

The microphone (⇧⌘D) writes what you say into the message; sending stays yours. The transcription uses
the speech model of macOS (from version 26), which runs on the Mac: the audio is not saved and does not
leave. The first time, the app asks to download the language. Right-click the microphone to choose the
language: at first it is the app's. The iPhone app has its own: see [From an iPhone](iphone.md#dictation).

## What a reply shows

All that the agent does before a reply is one line, such as "16 commands, 3 failed". A click
opens the steps, another one the reasoning, the exact command and the result of a step. What asks for
an answer, the errors and what the agent writes on its way always stay in sight.

Now and then the model sends an empty reply. The app asks it again by itself, once. If it is empty again, the chat
says that the work may not be finished: write a message, such as "go on", and the agent continues.

A reply can also hold a few things that the app draws: a note, a plan with its steps, a chart, a card
for a link, a file or a running program, a picture, and buttons with the next things you may ask.

![A reply with a chart, a note and two choices](../images/mac/hero.png)

A choice only writes its text in the message box: you send it. Why each of these is safe to draw is in
[What a reply can show](../architecture/replies.md).

## Long chats

The small bar under the message box, on the right, shows how full the memory of the chat is; a click shows what fills it. When it is nearly full, the app
writes a summary of the older part by itself and goes on. You lose nothing in the window: the model
simply reads the summary in place of the old messages. If that happens in the middle of a request, the model also keeps
the request in your own words, with what you added while it worked; of a very long one, the start and the end.

## The sidebar

Pinned projects are at the top of the sidebar (⌘1…⌘9): a click opens the latest chat and shows only
those of the project. "All chats" (⌘0) goes back to the list. The other projects are under "Other projects",
closed until you open it. Drag one of the others onto the pinned projects to pin it, or drag a pinned one
away. At the bottom are "New chat" and the settings. The icons are gray, except that of what is open and the one under the pointer. When the sidebar is hidden (⌃⌘S), the pointer at the left edge of the window
or on the sidebar button brings it over the chat, until the pointer leaves.

A double click on the top of the window makes it fill the usable screen; the next one puts it back as it was.
