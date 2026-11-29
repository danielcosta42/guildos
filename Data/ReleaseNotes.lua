----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.4",
    lines = {
        "Fixed: on WoW: Forever, \"You are doing that too fast\" after a loading screen (like the Deeprun Tram into Ironforge). GuildOS now waits a few seconds after each loading screen before sending its guild sync, and loot messages still go first."
    },
}
