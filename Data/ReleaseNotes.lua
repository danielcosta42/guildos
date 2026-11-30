----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.8",
    lines = {
        "Removed: GuildOS's cross-guild network (ChehulNet) for now; features that relied on it are gone until it returns in a reworked form: the recruitment beacon, guild ads heard in the game, the realm-wide crafter search, sending join requests by whisper, and announcing your own campfires.",
        "Changed: with no guild, the guild finder shows the site's list of guilds as a link to copy (https://guildos.me/guilds) until the companion brings the list into the game; join requests made in the game reach the guild through the companion."
    },
}
