# Changelog

Versions follow [Semantic Versioning](https://semver.org): the last number grows for fixes, the middle
one for new features, the first for changes that break something you rely on. The current one is in `VERSION`.

## [Unreleased]

### Fixed
- The window no longer freezes while a reply arrives, when macOS always shows the scroll bars. Very long chats open on their last messages, with a button for the earlier ones.

### Changed
- Messages take the whole width of the chat, like the message bar.
- The window uses the colors of the icon: apricot for questions, warm yellow for a command that runs, blue for the model.

## [0.2.1] - 2026-12-29

### Added
- "Getting started" in the README, from an empty Mac to the first project.

### Changed
- The request to summarize a long chat is written from scratch.

## [0.2.0] - 2026-12-29

### Added
- A version number, this changelog, and the credits, all shown in "About DS4 Chat".
- The MIT License.

### Changed
- Documentation, code, scripts and their files are in English. The app still speaks the same five languages.
- In the virtual machine, folders and files have English names: `~/projects`, `~/copies`,
  `/var/lib/ds4-proxy/projects.json`, `/var/lib/ds4-proxy/log`. The first time a project is used, the app updates
  its environment and carries sites, passwords, logs and copies over. Chats and settings already saved still open.

## [0.1.0] - 2026-12-29

### Added
- Native chat for `ds4-server`, with context compaction, message queue and recovery from loops.
- Isolated projects: one virtual machine, one workshop for each project, commands never run on the Mac.
- Site by site control of the network, with separate permissions to read and to send.
- Copies of the files before each request, and a way back.
- Repositories, with changes sent only by hand; keys that the agent uses without seeing them.
- Activity panel: commands, network and changed files.
- Favorite projects, dictation, an icon that shows the state, settings, five languages.
