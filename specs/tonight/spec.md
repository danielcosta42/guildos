# Tonight in Raids (issue #604; the addon rooms review, item B / brief R2)

## Why
The addon rooms review (approved by Daniel on 2026-12-15) found the night's raid spread over four places:
the calendar (my answer), Settings › Web (the planned raid), the Raid plan window (my tasks) and the Loot
room (the rule), with Core Sign-up as the last entry of Raids. A raider asks one thing before a raid:
what is on tonight, and what is mine in it.

## What
- **The entry.** Raids' first entry is *Tonight* (`raids` sub-tab `tonight`, `UI/TonightPanel.lua`). The
  Core Sign-up entry leaves the room; its action is the screen's *Sign up to a core* button. `/gos signup`
  and the hub's sub-tab bar button keep opening it.
- **The raid.** The site's planned raid (`CompanionImport:ActiveRoster`, the roster Iniciar raide acts on),
  unless it started over six hours ago (last night's); the calendar's next raid (`Agora:NextRaid`) when
  there is no site raid, or when the calendar's comes first and is not the site raid's own copy.
- **The Tonight card.** The raid's name, when it starts and the countdown; my answer (site: my row in the
  sign-ups, read as `Calendar:SiteRaidsToShow` reads them; calendar: `Calendar:MyRsvp`), in the warning
  ink when I have not answered, said no or wait for approval; *Your tasks*: one line a boss with my task
  (`RaidPlan:MyTasks`, `TaskLine`), six at most and "+N in the raid plan"; the loot rule line
  (`RaidPlan:LootRuleLine`, else the rule in force for the guild); buttons *Sign up to a core*, *Raid plan*
  (with a plan) and *Open calendar* (a calendar raid, answered there).
- **The Planned raid card** moves from Settings › Web, whole, beside Tonight (under it when narrow), while a
  roster of the site is in hand: how many are coming, the roles, who declined, Iniciar raide and its
  reason line, Bring roster, Fit to plan, Standby and Needs a look. Web keeps Publishing and First time?.
- **No raid.** An empty state: one sentence (or the site's raids-all-another-guild's line) and *Open
  calendar*; under it *Sign up to a core*, and *Bring roster* while publishing is on.

## Not changed
The stepper (`UI:CreateRaidStepper`), the owner's prompt and the Salão's button stay in `UI/WebPanel.lua`.
`/gos open raids` still lands on Sessions (`ROOM_PREFERRED`); the room opens on its first entry, Tonight.

## Tests
`tools/tonight.lua` (the data half: which raid, my answer, my tasks, the loot line, the empty text);
`tools/rooms.lua` (Tonight first, no Core Sign-up entry); `tools/raid-start-ui.lua` (the button on the
Tonight screen, in place of the Web tab); `tools/locales.lua` (eleven locales).

## ui-ux-pro-max conformance (mandatory since 2026-12-15)
- `empty-states`: no raid shows one sentence and one action (Open calendar), never a blank card. Sign up to a
  core (and Bring roster while publishing is on) sit under the card as quiet links, so the room's core
  sign-up is never lost with no raid.
- `nav-hierarchy`: the planned raid leaves the gear (Settings › Web) for the room, since it is used every raid night.
- `primary-action`: one primary a screen: Iniciar raide beside the planned raid, else Sign up to a core.
- `submit-not-pre-disabled`: Bring roster and Fit to plan stay on and say at the click what stands in the way.
  The Iniciar raide stepper keeps its greyed state and reason line: it is shared with the prompt and the Salão
  and changing it is outside this item.
- Tour: the Core sign-up step points at Tonight's button (`tonight.signup`).
- UX review (2026-12-15): a raid of the guild's own calendar is answered on the card (Going, Tentative, Absent,
  `Calendar:Rsvp`), Going the primary while unanswered, the answer given marked after. Text sizes use `UI.SP`
  tokens. After #606: Bring roster and Fit to plan say their refusal on the card's status line (`UI:CreateStatusLine`), not in chat.
