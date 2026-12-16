# The loot table, one step at a time (issue #635; master loot redesign, slice 2)

## Why
The master looter's table showed everything at once: the items, the night's awards, "Answer for someone",
"Your roll", seven columns and six buttons. Loot masters could not tell what to click next. Gargul gets
this right with one obvious action at each moment (proposal https://claude.ai/artifact/TxjT6xvsK7Ttq1X99XuAX9,
approved by Daniel and the UX thread on 2026-12-16).

## What
- **Three steps** on the item's line, right side: 1 Pick item, 2 Rolling, 3 Give. The current one in gold,
  the done ones in green with a tick (never colour alone).
- **One button per step**, in one place: *Start roll*, *End roll now*, *Give to <name>* (the rule's winner,
  or the only one the lists name before a roll; a click on another row gives it to them instead).
- **More** holds the rest: *Roll anyway* (when the lists already name someone), *Disenchant*, *Cancel roll*,
  *Undo last award* and *Answer for someone* (toggles the strip to answer for a raider without GuildOS;
  a right-click on a row could not do it, since such a raider has no row).
- **Undo** sits beside the "Awarded to" line for 10 s after a give.
- **Columns**: #, Player, Answer, Why, Roll. The +1 and attendance move to the row's tooltip, after the
  score parts.
- **No "Your roll"**: the loot master answers in the raiders' popup (#633).
- **Not the master looter**: the line says "Only the master looter gives loot." (disabled-reason rule).
- **Alt+click** on a bag item still starts a roll; when Gargul, RCLootCouncil or LootReserve is loaded
  the first Alt+click says once that both would roll it.
- The words "Award" in the decision sentence, the rule's handover line and the chat tail become "Give",
  the button's name; translations keep each locale's own word.

## Kept on purpose
"Delivered tonight" stays in the left column: it lists the night's earlier bosses too, which the item
list does not. Giving still works with the boss loot window closed (trade path), so *Give* is never
disabled for it.

## Tests
`tools/loot-window.lua` (steps, one button per step, More's entries, Answer for someone toggle, Give and
Undo, Disenchant and Cancel roll by More, columns), `tools/loot-responses.lua` (Alt+click warning, the
chat tail), `tools/loot-rare.lua` (the tooltip), `tools/locales.lua`.

## ui-ux-pro-max conformance
- `primary-action`: one primary button per step.
- `progressive-disclosure`: rare actions behind More.
- `undo-support`: Undo beside the result for 10 s, and in More after.
- `color-not-only`: steps carry a tick and a number, not only a colour.
