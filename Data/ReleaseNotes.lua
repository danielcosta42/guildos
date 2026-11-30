----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.5",
    lines = {
        "Fixed: the game no longer freezes for a moment about 45 seconds after an officer logs in. The member history scan is spread over frames, and sync replies and backfills go out paced instead of all at once.",
        "Fixed: trials sync only what changed, so officers online together stop resending the same trials to each other, and a decision still reaches an officer who missed it.",
        "Fixed: /gos commands now print their error instead of failing silently, and /gos debug mem warns before collecting garbage.",
        "Fixed: on WoW: Forever, guild messages from characters named First-Surname are matched to the right member."
    },
}
