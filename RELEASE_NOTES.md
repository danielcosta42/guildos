## [2.13.2] - 2026-12-07

### Fixed
- GuildOS's right-click and filter menus use the game's own menu system where the client has it, so they no longer taint the shared drop-down lists other addons and the game use.
- Chat Tweaks and the main window's title read the whole guild roster far less often in big guilds (fewer frames over 1 ms).
- Allied and family guild chat lines show again with Chattynator and Ellesmere Chat.
- New setting to choose the chat window for allied guild chat (Settings > Chat, /gos ally gframe).

### Changed
- /reload and logging out no longer freeze for ~2 seconds in big guilds: the companion export is compressed over several frames.
