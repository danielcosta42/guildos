# Bulk actions by rules, one member per click (issue #420)

## Why

Officers asked (Discord, suggestions) for bulk promote, demote and remove on the guild roster, from
simple rules, as other addons do from a button or a macro. The game protects `GuildPromote`,
`GuildDemote` and `GuildUninvite`: an addon cannot run the list by itself (ADR-0010). The safe way is
to prepare the list and act on **one member per click** of the officer.

## What

**Leadership > Bulk actions** (a sub-tab of the Leadership tab, next to Presets).

1. **Action:** Promote, Demote or Remove.
2. **Rules** (all optional, every rule set must hold; with none, nobody is picked):
   - Offline at least N days (an online member never matches).
   - Seen in the last N days (online now counts; an unknown last visit never matches).
   - Current rank: any number of ranks (any while none is picked).
   - Characters: mains (a group's main, or a character with no alts linked) or alts.
   - Level from / to.
   - Raid attendance from / to, in % (25-man attendance from the raid tracker). Shown only where the
     raid tracker runs; a member whose group has no tracked raid has no attendance and matches no
     attendance rule (never "0%"). With **Attendance over the last N days** the same two bounds read only the guild's
     raid nights of those days: the nights that count (as everywhere else), of the member's own core, the raids of one
     evening once, each night whole (no points off for lateness). A night missed on a declared absence, or
     before the member joined, is left out. With the Inactivity screen's "count alts" on (it is by default) a player's
     linked characters are judged together, as for the days offline: a raider's alt has the raider's attendance, and
     **Mains only** keeps the alts out of a promotion. The screen says so beside the field.
     A member with fewer such nights than **With at least (raids)** matches no attendance rule.
   - Without GuildOS only (members whose GuildOS this client never heard).
   **Move to** (a promotion or a demotion, #732): one rank, or a rank to go on to. Only who still has a step to go
   there is listed. Each press moves a member one rank, and who has further to go is queued again once the roster shows
   it. Before those later steps every rule is read again but the ones on the rank and the time in it, which the first
   step ended: a member who logs in halfway through a demotion stays where they are.
3. **Who is never picked**, whatever the rules: yourself, members at or above your rank, a promotion
   that would reach your own rank, a demotion below the lowest rank.
4. **Preview** lists who the rules pick now (name, rank, level, days offline, attendance, no GuildOS),
   longest offline first.
5. **Start** makes the queue from the live roster. **Remove asks first**, listing who (ten names and
   "and N more"); the queue starts only on Start in that dialog, with exactly the members it listed.
6. **Next** acts on one member per click. The button says the action and the member ("Promote Bob");
   the line beside it says who is next and "3 of 12". Before each click the member is read again from
   the roster (by the whole name, realm included): who left the guild, whose rank changed or who no
   longer meets the rules (logged in since, say) is skipped, with the reason in the list. A clicked
   member is "sent" until the roster shows the change ("done"); with no change 15 s later it reads
   "not confirmed, check it" and is never sent again. **Skip** passes over the current member; **Stop** drops the queue.
7. **Macro:** `/click GuildOSBulkNext` presses the same button, one member per press (the panel shows
   it; with the game's "cast on key down" option on it is `/click GuildOSBulkNext LeftButton 1`). `/gos bulk` opens the tab; `/gos bulk next` says who is next and the macro; `/gos bulk skip`
   and `/gos bulk stop` do what the buttons do. A typed command is addon code and never runs the
   protected command.
8. **Permission:** Preview, Start and every click need the rank's right in the game
   (`CanGuildPromote` / `CanGuildDemote` / `CanGuildRemove`). Nothing runs in combat.
9. **Roster Log:** each change the roster then shows is logged (promote and demote with the new rank,
   a removal as the game's "kick"), once, even when the game's own guild message logs it too.

## How it acts (ADR-0038)

- Next is a secure action button. Its PreClick writes, for that click only, the game's own
  `/gpromote`, `/gdemote` or `/gremove` for one member; the game runs it; PostClick clears it.
- **WoW: Forever** runs `/gpromote`, `/gdemote` and `/gremove` from the secure button (secure slash
  commands there; measured in game 2026-12-06, ADR-0046). Each press packs as many members as fit in one
  macrotext (255 characters), one line and one rank step each; members advance as the roster shows the
  change. While a queue waits, a key (F8 by default; F6 to F12 or off in the panel) clicks Next as an
  override binding, dropped on stop, at the end and as combat starts. A surname goes with its space, as
  the roster spells it (`/gpromote Chehul Druida`). `/ginvite` stays typed there (#256).
- **The copy box** (ADR-0046) is the fallback: on any client where the game blocks the click while it
  runs (a blocked-action event for a rank function between PreClick and PostClick), the session switches
  to it. A small window shows the member and the line selected to copy (Ctrl+C, Enter, Ctrl+V, Enter),
  and moves on to the next member by itself once the roster shows the change; Skip, Stop, Copy again.
  No member of the blocked press is marked sent. Opt-in, GuildOS labels mark the queue beside the game's
  own guild panel, offered only where its rows are known (not Forever's Blizzard_Communities).
- A user macro `/click GuildOSBulkNext` is still offered; on Forever it is not verified (one macro may
  not /click a button that runs another there).
- Retail acts on the press or the release by the game's "cast on key down" option; both are handled.

## Saved presets (ADR-0070)

- **Save as preset** keeps the rules on screen and their action under a name (40 bytes). The same name replaces that
  saved preset, never a ready one. It joins the ready presets in the Presets sub-tab, which says its rules in this
  screen's words. **Edit** opens it here; **Move up** changes the order; the two Inactivity settings (alts count, whole
  group) stay the guild's and are never kept in a preset.
- **Apply** asks this screen's own question, with who, and its yes starts the same confirmed queue: the rules are
  checked again before each press, and "Move to" goes on to its rank. A ready preset's Apply is as it was.
- **When**, for every preset: by hand (the default), at login (not after a /reload), or every 1 to 168 hours while the
  officer is on. Then it either says in the chat how many match, or asks (Apply's question, behind the login's other
  windows, never in combat). It never starts a queue. Presets due together go in the list's order, and a member is
  told of by the first that picks them. One question at a time; with a queue running, the chat line instead.
- **Preview** lists who matches and why, **Skip 30 days** leaves a member out of that preset (Bring back undoes it),
  and names who could not be judged because GuildOS does not know (last visit, days in rank or guild, attendance).
- **Share** gives a line of text (`GOSPRE1:`), **Import** takes one: name, action and rules, the ranks by name. A rank
  the guild does not have refuses the import: it must never read as "any rank". When a preset looks and whom it leaves
  out are never shared.
- Kept in this client's saved variables (`db.modPresets`), as the ready ones are. Not synced.

## Out of scope

- Setting an exact rank in one press (the game's commands move one step: "Move to" takes as many presses as it needs).
- Syncing the queue to other officers.
