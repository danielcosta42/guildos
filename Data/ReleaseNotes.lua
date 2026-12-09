----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.16.1",
    lines = {
        "/reload and logout no longer freeze in big guilds: the companion export is prepared in the background and the logout only saves it",
        "/gos debug spikes also says how the last logout saved the companion export (reused, kept)"
    },
}
