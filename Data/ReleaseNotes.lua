----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.2",
    lines = {
        "Fixed: stutter in big guilds. Checking whether a guild sync message comes from an officer no longer reads the whole roster for every message.",
        "Fixed: fewer roster reads while idle. With nothing on the group board, the roster is refreshed every 5 minutes instead of every minute."
    },
}
