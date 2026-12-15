# Feedback where the player clicked (issue #597)

Addon UX review, items 4, 5 and 11 (PR 3 of 5), approved by Daniel on 2026-12-15.

## Why

An action's result showed only in chat, far from the button that made it. An empty list was a blank area or a
grey line in a corner. A filtered list did not always say how many it showed.

## What

1. **Result line (item 4).** `UI:CreateStatusLine` (UI/Helpers.lua): green on success, gone after 4 s; red on an
   error, kept until the next result. Both are still printed: the chat stays the history. On a board's card,
   `card:Status()` (UI/Forms.lua) adds it as a row only while it shows, and the board lays itself out again.
   First where results matter most:
   - Roster: the invite and an officer note added from a row. The line takes the place of "N of M" while it
     shows.
   - Recruitment: the Post, Message, Channels, Welcome and Auto-invite cards.
   - Officers' Room: the ban form, the Presets screen (Apply refused, Stop), and Bulk actions (why Start did
     not start).
   Not moved: messages that are not an action's result ("could not start on this client", "type /reload").
2. **Empty states (item 5).** `UI:CreateEmptyState` with its one line and, where one fits, one action:
   - Sessions: "No raid recorded here yet…", and **All** while only the 25-man ones show (the default).
   - Points: the existing "No points recorded yet." / "Nobody on this account yet.".
   - Craft orders: the existing lines of each view, and the **Open** tab from "For me".
   - Groups: already had them (#449). Absences: wait for #585, which adds that screen.
3. **"x of y" (item 11).** `UI:CountOf(shown, total, surface)`: the roster's count, in the strong ink of the wood
   or of the paper. The roster and Bulk actions' preview (picked of the whole guild) use it. Data audit
   already said "x of y member(s) with something to fix". Absences wait for #585.

## Not in scope

The other 102 `Print` calls in `UI/`, and the other empty lists: later PRs, the same components.
