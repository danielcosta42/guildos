----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.18.0",
    lines = {
        "Officers now see a reminder when the guild is not on the guildos.me recruiting list, with the address of a page that is already filled in.",
        "Guild bank: Organize now works for officers and any rank that may deposit and has withdrawals left in the tab today; before, only the guild master could use it.",
        "Smoother after login and between pulls: the website export is prepared in much smaller steps.",
        "Family and allied chat: names keep their class colour when a guildmate's client passes the line on, and across logins.",
        "New /gos points info lists every points pool with its mode and settings, for support.",
        "The Accounts summary line now says which pool is open (the guild's or a core's) and when EPGP comes only from the loot rule.",
        "Loot table: a calmer look with item and class icons, a big clock, a roll time you pick with one click (10 to 60 seconds), +10 seconds while a roll is open, and the next item picked for you after Give.",
        "Officers' Room, Suggestions: \"Keep rank\" on a promotion candidate takes them off the list and off the red count until their rank changes. Officers share it, and Undo brings them back.",
        "Allied and family chat: names keep their class colour more often, with the guild tag shown or hidden.",
        "Soft reserves without softres.it: the raid leader or loot master opens a reserve window in game, raiders pick their items from the raid's loot list (/gos sr) or whisper !sr [item], and the reserves count for rolls and SR+.",
        "Answering a site raid's event in the game's calendar now signs you up on guildos.me (character linked on the site), and the event shows the raid's link.",
        "Guild chat: role tags [GM], [O] and [RL] before names (Settings › Chat).",
        "Raid › Raiders: filter by level range and group members by role.",
        "Allied and family chat: with the short tag, a guild shows the short name it chose on guildos.me (Config › Alliance) instead of its initials.",
        "Master loot: an officer can change who got an item after it was given (Delivered tonight > click the line); points, +1 and queue move with it."
    },
}
