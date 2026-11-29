----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.1",
    lines = {
        "Fixed: a member who leaves for another guild no longer brings that guild into your alliance or family chat. Their client stops using the old keys as soon as the guild changes, and leaves the old channels.",
        "Fixed: guilds that joined the alliance after the site's list was last read are still heard.",
        "New: /gos family status shows the family channel, key and link state, to diagnose a family chat that does not connect."
    },
}
