----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.21",
    lines = {
        "WoW: Forever: family officers can send a player to another guild of the family again (right-click, join requests' Send, /gos family send); the send now always goes from a timer, with a hidden-channel fallback where the channel takes no addon messages",
        "Family send: failure messages say the real reason, and a successful send no longer claims no officer is online when the addon cannot know"
    },
}
