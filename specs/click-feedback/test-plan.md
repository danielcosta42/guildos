# Feedback where you clicked: test plan (issue #597)

Automated: `luajit -e 'ADDON="."' tools/status-feedback.lua` (the line's colours, timer, rows and the screens
that use it; "x of y"; the empty states). `tools/recruiting-layout.lua` and `tools/room-cards.lua` keep
Recruitment's layout and every room's cards inside the spacing standard.

In game (TBC Anniversary, an officer):

1. **Roster invite.** Members, Invite with the box empty: a red line where "N of M" was, it stays. Type a name,
   Invite: green "Guild invite sent to …", gone after 4 s, "N of M" back. Both lines are also in chat.
2. **Recruitment.** Save a message over 255 characters: red under Save. Save a good one: green, gone after 4 s,
   and the cards under it move back up. Add a channel already on the list: red on the Channels card.
3. **Ban list.** Temporary days "-1": red. Ban a name: green "Banned Name".
4. **Presets.** Apply a preset nobody matches: red over the list. Start one, Stop: green "Bulk action stopped.".
5. **Bulk actions.** Start with no rule: red under Start. Preview: "3 of 120".
6. **Sessions** on a character with no raid: the empty card with All; All shows the same card without it.
7. **Points** with no balance and **Craft orders** For me with nothing: the empty card; Craft orders' button
   opens Open.
8. Check the same screens with the dark paper (Settings) and in ptBR.
