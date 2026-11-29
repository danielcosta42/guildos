----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.8.1",
    lines = {
        "WoW: Forever: chat no longer fills with \"That operation is not permitted in this channel.\" and \"The number of messages that can be sent to this channel is limited\" from GuildOS's hidden alliance and family channels: the alliance map and the family's background messages stay off those channels unless /gos debug probe channel measured them working (thanks Veni).",
        "When the server refuses or throttles one of GuildOS's hidden channels, its background messages pause for a minute, then longer each time it happens again (up to 15 minutes), and those server notices are hidden from chat; your own typed lines are never affected (thanks Veni).",
        "WoW: Forever: /gos family status, /gos ally status and the alliance screen say that background messages on the hidden channels are off, and that /gos debug probe channel turns them on when its timer message comes back on your current game build (thanks Veni)."
    },
}
