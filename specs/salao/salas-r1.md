# Rooms reorganized, R1 (#599)

Approved by the maintainer on 2026-12-15 (addon rooms review, items A, C, E). Brief: the project's
`ux/addon-rooms-specs.md`. Everything is `UI.ROOMS` (`UI/Rooms.lua`) and what follows from it.

## 1. Problem
Six functions were in no room: only the minimap menu, a command or the gear reached them, and the window's
search (which reads the rooms) found none. Groups hid as the seventh entry of Raids. The Workshop mixed crafts
and the bank in one row; the Officers' Room's Members group held nine entries of two kinds.

## 2. What changes
- **Groups is a room** (E), second after the Salão: All, Dungeons, Raids, Quests and more (the Groups panel's
  sub-tabs `active`, `dungeon`, `raid`, `other`, each its filter). Raids no longer lists it. The panel's own
  filter chips give way to the room's row (`SetSubBarShown`); a chip picked on the panel marks its entry
  (`OnSubChanged`). The Salão's Groups now, the bar's Groups tool, the minimap's Groups, `/gos avail` and
  `/gos open groups` open it. The minimap menu lists Groups once.
- **Actions as entries** (A), like Core Sign-up (`run`): Members › Guild Map, Members › Do I know this pug?,
  Officers' Room › Recruitment › Join requests (first; officers; `count = "joinrequests"` for R3's count).
  The roster's entry is "List". An action is never where a room opens (`RoomDefault`) and a room of actions
  alone is not drawn (`RoomAllowed`).
- **Export** at the top of the members list and of Raids › Sessions opens the export chooser (it stays in
  Settings › Data and support).
- **Groups in the long rooms** (C): the Workshop has a side bar, Crafts (crafts, realm) and Bank (inventory,
  tabs, ledger, needs, requests, cleanup). The Officers' Room: Members (suggest, ranks, inactive, remind, marks)
  and Maintenance (bulk, presets, audit, former). The side bar's rows (20px) and headings (16px) fit the
  default 620px window with the Officers' Room's twenty entries and five headings.
- **Switched-off entries stay, dimmed** (ui-ux-pro-max `empty-nav-state`): an entry whose module is off in
  Settings › Modules is drawn at 45% with a tooltip "X is off. Turn it on in Settings › Modules."; a click says
  so and opens Settings › Modules. Entries hidden by rank, by the client or by an absent module (`cond`) stay
  hidden. A room whose every screen is off is still not drawn.

## 3. Tests
`tools/rooms.lua` (every minimap menu function has a room entry, Groups room, headings, actions, dimmed
entries), `tools/groups-panel.lua`, `tools/window-shell.lua`, `tools/roster-table.lua`, `tools/search-strip.lua`,
`tools/onboarding.lua`, `tools/locales.lua`.

## 4. Known exception
ui-ux-pro-max `web-target-size` asks for 24px targets; the side bar's rows are 20px (19 before) so the
Officers' Room fits the default window. A mouse UI in the game, like the default UI's own lists.
