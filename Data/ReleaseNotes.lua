----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.15.1",
    lines = {
        "With Chattynator, allied guild chat now goes to the tabs that show guild chat, in the chat window you pick (Settings > Chat or /gos ally gframe)",
        "Messages posted in your guild's linked Discord now show in the Guild OS chat (a Discord tab next to Guild, and the Hall's chat card)",
        "Your own companion upload now includes your dungeon clears, so they count on the site even when the guild export is off.",
        "Fixed a long freeze (up to about a second) when GuildOS moved its hidden channels after the game's channels: it now moves one channel at a time.",
        "WoW: Forever: the welcome popup now reaches another officer when the first officer is AFK or leaves the popup open without sending.",
        "The Inactivity screen keeps the number of days you set after a /reload; the digest and the Hall use it too."
    },
}
