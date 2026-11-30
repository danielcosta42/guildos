----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.7",
    lines = {
        "Fixed: a big guild's login no longer freezes for a moment while GuildOS reads the website's raids: they are read a little at a time right after you log in.",
        "Fixed: the member history now stays within its limit of 1500 members at all times, instead of growing past it until the next roster check.",
        "Added: if your account still has an older copy of your guild's GuildOS data (for example from before a realm name change), GuildOS tells you once in chat and points you to Settings › Data and support to merge it.",
        "Added: /gos debug perf now shows where the time went while GuildOS loaded, under \"Since load\", even after resetting the counters."
    },
}
