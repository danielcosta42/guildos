# The loot popup shows the whole roll (issue #633; master loot redesign, slice 1)

## Why
A raider answered in the GuildOS loot popup and it closed. They only ever saw their own roll, never the
others', and on WoW: Forever the end-of-roll line reached only the loot master (`SafeSendChatAuto`). Players
could not tell who was winning or why, and loot masters explained the rule by hand. Daniel asked for a
simpler master loot, Gargul-style (proposal https://claude.ai/artifact/TxjT6xvsK7Ttq1X99XuAX9, approved by
the UX thread with adjustments).

## What
- **It stays open.** After an answer (a button, a bid or Pass) the popup keeps the item and swaps the
  buttons for the list of answers. *Change answer* (a link, 24 high) brings the buttons back while the
  roll is open. One `/roll` an item: a changed answer rolls no second time (the loot master keeps the
  first number anyway, `KeepRoll`).
- **How it is decided.** One sentence under the item from the rule's order (`LootRule:Describe`, first
  three entries), the answers by the loot master's button labels: "Decided by: The answer: Main spec >
  Off spec; Who holds less +1; The higher roll."
- **The list.** Rank, class icon and class colour, the name ("You" for the raider, highlighted), the
  answer and a few words of why ("reserved", "wishlist #2", "already won 1"), the number. Passes last.
  Eight rows at once; the wheel scrolls the rest, with "Scroll for N more." The line under the status
  says "You are #2 of 5."
- **The end.** "Ana wins: Main spec 88, reserved." (or "The council votes on it."), the winner's row
  marked, *Change answer* gone, the clock "done"; it closes itself after 8 s. Answered but no result
  15 s after the time ran out: it closes. A cancelled roll closes it at once. Not answered when the
  time runs out: it closes, as before.
- **Out of the way.** Movable, its position kept (`db.lootMaster.popupPos`), clamped to the screen;
  Escape closes it (`UISpecialFrames`); it never takes the keyboard.
- **The loot master wants the item too.** On an announce the loot master gets the same popup
  (`ShowMyPopup`); its answer is entered as its own (`EnterAnswer`, its own `/roll`), and its list is
  read from what its client sends (`SendEcho`), never off the wire. Not in Settings' loot test.

## The message
The loot master's client sends the standing after answers settle (0.5 s), after each `/roll` read from
chat, when the roll ends and when it is cancelled:

    STAND|sid|version|part|parts|state|winner|name~KEY~value~why^...

`state` o open, e ended (`winner` won), c a council votes, x cancelled. Each message stays under 250
bytes; up to 8 parts. A raider reads only the raid's loot master whose roll it answers, only newer
versions, and only a whole standing. Older clients ignore the command; from a loot master on an older
version the list falls back to the echoes (`ROLL`/`BID`/`ACK`), by answer then number.

What the raid's chat may not hear is never in it: a sealed bid has no value until the end, and then only
the winner's; while tonight's priorities or reserves are hidden (R12, R21) the rows come by answer and
roll with no reasons, so the rule's order does not leak them.

## The item at the top (issue #656)
Daniel 2026-12-17: in the popup "you can't see which item it is" (a small purple link, font 13). Now:
- the item's icon, 40 px, framed in its quality's colour (Lite: the game's action-button glow tinted in
  that colour, no painted texture);
- the name at 15 in the quality's colour, without brackets, and "slot · type · item level" at 11 beside
  the icon;
- hovering the icon or the name shows the game's tooltip (Shift: comparison); Shift-click links it in
  chat, Ctrl-click tries it on (`HandleModifiedItemClick`), as the game's loot window;
- hovering the worn item under *You wear* shows its tooltip.
- UX review (#657): a long name wraps (never cut) and the item line hangs under it; the whole block
  beside the icon is one target, at least 40 tall; the worn item's target is at least 24 tall.
Tests: `tools/loot-window.lua` (icon, border colour, name, tooltips, click), `tools/lite-boot.lua`.

## Not changed
The loot master's table (slice 2), the chat lines (slice 3: only the item and a 5-3-2-1 countdown in /rw,
Daniel 2026-12-16), the rules, awards and the council's own window.

## Tests
`tools/loot-window.lua` (the popup stays, the sentence, the list, parts, scrolling, the end, the next
item, cancel), `tools/loot-responses.lua` (the payloads: order, passes, hidden prios, sealed bids, 40
answers in parts under 255 bytes, the loot master's own popup), `tools/loot-council.lua`,
`tools/locales.lua`.

## ui-ux-pro-max conformance
- `submit-feedback` / `success-feedback`: an answer shows what was sent and where the raider stands,
  instead of the window vanishing.
- `color-not-only`: every row says its answer and why in words; class colour comes with the class icon.
- `progressive-disclosure`: the list replaces the buttons; *Change answer* brings them back on demand.
- Addon minimums kept (UX review): font 11+, hit area 24+.

## O preço em GP no popup (#674)

Pedido do Daniel (card, 19/12), depois do #672: sob EPGP o popup do raider dizia só "Points: N.", sem o preço do item.

- Sob uma regra EPGP (`LootRule:SystemOf` = epgp), a linha de pontos vira duas, no mesmo lugar e tamanho (10, textSoft):
  `EP 300 · GP 140 · PR 2.14` e `This item: MS +75 GP · OS free`.
- `LootMaster:GPPrices(link, rule)`: o preço da regra (tabela = `Points:PriceOf` com o padrão do #672, ou fixo) vezes o
  `cost` de cada resposta. Preço por lance ou fração não é conhecido antes: sem a segunda linha.
- `LootMaster:EPGPLines(e)` monta o texto. Altura reservada igual à de antes (28): nada abaixo se move.
- Mock antes/depois, claro e escuro: /mnt/project-files/ux/popup-gp-674/antes-depois.png.
- Testes: tools/loot-window.lua (bloco #674), tools/locales.lua, tools/lite-locales.lua.

## Why somebody won, and the switches of a saved rule (#778)

A guild on MS > OS with an answer of its own (sell) and the attendance tiebreaker off saw a main spec 31 beat a 55.
Attendance had decided: adding the answer had saved the rule with its order written out, the switches kept writing
loot settings that rule never reads, and nothing on screen named attendance.

**Loot > Rule, with a saved rule** (`LootRule:IsSaved`: the guild's, a core's, or the guild's a core follows)
- *Attendance tiebreaker*, *Penalize Players Who Received Items* and *Min attendance %* show what the rule does and
  change the rule itself (`LootMaster:SetLootSetting` -> `LootRule:SetTiebreaker` / `SetMinAttendance`). The loot
  settings get the same value, for when the loot system's rule comes back.
- A rule saved before is never changed by itself. Where it counts what this client's setting had turned off, a line
  under the switch says so. (Unticking on its own was not chosen: the settings are each client's, the rule is the
  guild's, so an update could have changed who wins for a guild whose officers disagree on the switch.)
- A switch the loot system never reads (`LootRule:SettingCounts`: DKP, EPGP, +1, SK, karma, council) is not drawn, nor
  are the settings' roll time and bids beside the rule's own.

**The popup**
- Every step of the order, in short names (`LootRule:OrderText`), and the loot master's order, not the raider's copy:
  `RULE|sid|core|model|step;step=l<name>...` after ASK, up to 250 bytes. No RULE: this client's own rule, as before.
- At the end, when neither the answer, the roll nor the bid decided: "Kordel wins: MS 31. Why: attendance 92%, over
  Selwyn's 80%." `WHY|sid|text` before the ending STAND, in the loot master's language as the rows' reasons are.
  Never a hidden priority or reserve, nor anything beside a sealed bid (`LootMaster:WhyWon`).
- `WhyHere` names attendance ("att. 92%") where the rule orders by it: the table's column and the popup's rows.
- A row's reasons go whole or not at all, the attendance last to go (`WhyFor`): up to 96 bytes, fewer only when forty
  rows would not fit eight messages. They take the width the number leaves, and a rule note of two lines or more
  makes the window taller under the list too (layout review).

Clients from before ignore RULE and WHY. Tests: `tools/loot-rule-saved.lua`, `tools/loot-window.lua`,
`tools/loot-responses.lua`.
ui-ux-pro-max: the state shown is the state in force; the reason sits beside the result, in words and not in colour alone.
