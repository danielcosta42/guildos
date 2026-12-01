----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.11",
    lines = {
        "Fewer stutters: profession, broadcast and audit sync now wait out combat and run in small pieces; the roster no longer redraws on every update.",
        "New /gos debug mem who shows which parts of GuildOS create the most memory churn."
    },
}
