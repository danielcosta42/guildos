----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.15.2",
    lines = {
        "/reload and logout no longer freeze for most of a second in big guilds (the companion export at logout is up to 6x faster)",
        "The Raids tab opens without a multi-second freeze in guilds with many raid nights",
        "New /gos debug spikes: records GuildOS's 5 slowest calls this session, to tell us exactly what stutters"
    },
}
