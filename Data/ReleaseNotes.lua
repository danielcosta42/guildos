----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.11.1",
    lines = {
        "Family chat channel: members now pass the family's channel on to each other, so a character joins it without an officer with the companion online.",
        "Family chat channel: a brief site hiccup no longer makes everyone leave the channel, and characters that were stuck outside it rejoin.",
        "Family chat channel: with no family known, Guild OS asks the guild again every 10 minutes and when an officer comes online."
    },
}
