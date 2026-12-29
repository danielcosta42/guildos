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
  and Maintenance (bulk, presets, audit, former).
- **Folding groups** (progressive disclosure): a side bar's heading is a button with a +/− that folds or opens
  its group, remembered per room in the window's saved state (`sideFolded`). By default the Officers' Room's
  Maintenance and Guild start folded (`folded` in `UI.ROOMS`). A folded heading shows the sum of its entries'
  counts. The open entry's group is always open; a window too short for the rest folds the other groups from
  the last, for that layout only. A click on a heading always opens it (#745): the group just opened keeps its rows,
  the others fold for it, the open entry's too when both do not fit (its heading then carries a 2px gold bar on the left, so the bar still says
  where the player is), until an entry of another group opens. The side
  bar shows while its longest group fits open; shorter, the room folds into the row of pills. Rows and headings are 24px (WCAG 2.2 target
  size): the Officers' Room's default (15 open rows with Absences, 5 headings) needs 512px of the 516px the default 620px
  window leaves.
- **Switched-off entries stay, dimmed** (ui-ux-pro-max `empty-nav-state`): an entry whose module is off in
  Settings › Modules is drawn at 45% with a tooltip "X is off. Turn it on in Settings › Modules."; a click says
  so and opens Settings › Modules. Entries hidden by rank, by the client or by an absent module (`cond`) stay
  hidden. A room whose every screen is off is still not drawn.

## 3. Tests
`tools/rooms.lua` (every minimap menu function has a room entry, Groups room, headings, actions, dimmed
entries), `tools/groups-panel.lua`, `tools/window-shell.lua`, `tools/roster-table.lua`, `tools/search-strip.lua`,
`tools/onboarding.lua`, `tools/locales.lua`.
