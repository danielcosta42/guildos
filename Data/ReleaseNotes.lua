----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.3",
    lines = {
        "Fixed: whispering the invite keyword twice in a row no longer sends two /who back to back (\"You are doing that too fast\"). GuildOS now waits 6 seconds after any /who, yours, another addon's or its own."
    },
}
