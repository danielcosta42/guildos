----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.11.4",
    lines = {
        "GuildOS's hidden channels no longer take /2 or /3 from Trade, LocalDefense or General after entering a city or a loading screen; they are moved after the game's channels automatically.",
        "The channel probe no longer leaves a saved channel behind that could come back first at the next login."
    },
}
