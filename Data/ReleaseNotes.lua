----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.16.7",
    lines = {
        "Raid signups no longer show someone twice when they appear on both the website list and an allied list.",
        "New option keeps the recruitment popup quiet inside dungeons, raids and battlegrounds (on by default).",
        "Addon-only events no longer list a player twice when officers' clients sync with different realm names; existing duplicates are cleaned up."
    },
}
