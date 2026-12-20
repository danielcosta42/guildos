# Safe dialogs (issue #596)

Addon UX review of 2026-12-15, items 1, 2 and 10.

## Why

A dialog that removes members, deletes data or resets counters looked like any other question: the same
crimson confirm button, sometimes labelled "Yes", and two Data audit buttons acted with no question at all.

## What

1. **Danger dialogs.** A definition in `GuildOS.Dialogs` takes `danger = true`, or a function of the dialog's
   data that answers it (bulk actions ask the same question for promote, demote and remove: only remove is
   danger). Its confirm button gets the `danger` variant (`Helpers:SetButtonVariant`) and says the verb, with
   the count where there are several ("Remove 12"). `button1` may be a function `(data, textArg1, textArg2)`
   that returns that label. A danger confirm never reads "OK" or "Yes".
2. **Which.** Every dialog that removes, deletes, bans or resets: bulk remove, calendar delete and end
   series, ban a former member, forget a former member, delete a guild's data, erase guild data, restore a
   backup, clear the watch-words, trim the group to the plan, and the two below.
3. **Data audit asks first.** "Zero the counters" and "Merge duplicate sessions" open a danger dialog. The
   merge dialog says how many sessions it will fold (`RaidTracker:CountDuplicateSessions`, a dry run of
   `MergeDuplicateSessions` that changes nothing); with none, it says so in chat and asks nothing.
4. **Keys.** Enter confirms a dialog with no `danger`. On a danger dialog Enter does nothing to it (the key
   goes on to the game, which opens the chat box). Escape keeps closing both, as a cancel. An edit box keeps
   its own Enter (`EditBoxOnEnterPressed`); with none, Enter in the box confirms only a non-danger dialog. In
   combat the keys pass on to the game untouched (`SetPropagateKeyboardInput` is protected there).

5. **ui-ux-pro-max** (mandatory for UI work, 2026-12-15). `destructive-emphasis`: a danger confirm stands apart
   from Cancel (confirm on the left, Cancel on the right as in every dialog, with a wider gap), and is never the
   default (Enter does not confirm it). `undo-support`: a definition takes `irreversible` (true, or a function of
   the data), which adds "This cannot be undone." under its text: bulk remove, end series, clear watch-words, zero
   the counters; the other irreversible ones already say it. A ban (Lift), a group trim (invite again) and Forget
   (a sync brings part back, as its text says) are not flagged. The "Undo" on the success status line belongs to
   the status line itself (PR 3, item 4).

## Tests

`tools/dialog.lua`: the danger variant and the verb label; a non-danger dialog back to primary; Enter accepts
a plain dialog and not a danger one; Escape still cancels. Every danger definition the addon loads has a verb
label. `tools/audit-confirm.lua`: both Data audit buttons open a dialog and act only on its confirm; the merge
count is a dry run.
