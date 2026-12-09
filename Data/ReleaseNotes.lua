----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.16.2",
    lines = {
        "The web companion's background export no longer freezes the game for seconds about half a minute after login in big guilds.",
        "/gos debug spikes, once typed, also records the next /reload's load: each step with its memory, long frames, timers and the calls that allocated most.",
        "New /gos debug svsize: how big each part of Guild OS's saved data is."
    },
}
