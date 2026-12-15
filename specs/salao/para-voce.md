# For you counts more (issue #602; rooms review item D, brief R3)

Approved by Daniel on 2026-12-15. The Salão's **For you** card is the one place that says what waits on this
player. Four kinds of work were only visible inside their own screens; they now get a line each.

## Lines (UI/Agora.lua `Agora:NeedsMe`)

| Line | Who | Urgent | Count from | Opens |
|---|---|---|---|---|
| `%d join request(s) waiting` | officer (`JoinRequests:CanDecide`) | yes | `JoinRequests:OpenCount` | the join requests' window (`GuildOS:ShowJoinRequests`), via the line's `run` |
| `%d chat alert(s) not seen` | officer | yes | `ModAlerts:UnseenCount` | Leadership › Chat alerts (`management:alerts`) |
| `%d bank request(s) open` | officer (only an officer fills one) | no | `GuildBank:OpenRequestCount` | Workshop › Bank › Requests (`bank:requests`) |
| `%d craft order(s) you can make` | anyone | no | `CraftOrders:InboxCount` (the minimap's) | Crafts › For me (`recipes:forme`) |

- A line shows only when its count is above zero and the player may open its screen.
- **Seen** chat alert: its window showed it, or the Chat alerts panel drew it (`ModAlerts:MarkFeedSeen`). Kept on
  the alert (`viewed`), so it lasts as long as the feed (two hours, this client).
- A bank request of the officer's own is not counted: they asked, someone else fills it.
- The card still holds three lines at most (`Salao.MAX_FOR_YOU`), urgent first.
- An unanswered in-game raid within a week (`You have not answered: %s`) is now urgent and leads: it is the
  player's own and time-bound, and an officer's three urgent kinds of work would otherwise push it off the card
  (UX review of #608).

## Officers' counts (`Agora:OfficerCounts`)

- The officer lines add to the Officers' Room door's total and to `by[feature:sub]` as before.
- Craft orders are not officers' work: `officer = false`, never on the door.
- The join requests line is a window, not a screen: its count is also under `by.joinrequests`. A room entry that
  runs the window names it with `count = "joinrequests"` (UI/Window.lua `countOf`).

## Tests

`tools/window-shell.lua` (each line, its place, a member's view, the counts), `tools/salao-layout.lua` (three
lines, urgent first, the join requests' button), `tools/mod-alerts.lua` (seen), `tools/guild-bank.lua` (open
requests an officer may fill).
