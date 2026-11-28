----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.6.0",
    lines = {
        "Guild families: a guild that overflows the game's member cap into branch guilds (set up on guildos.me) works as one community. Guild chat is shared between the family's guilds, and when the main guild is full, newcomers are routed to the branch that takes them, invited by a branch officer with a click.",
        "The Members tile shows your guild's family, and a member's card lists their characters in the other family guilds.",
        "A new privacy switch, \"Tell the family which characters are mine\", is off by default.",
        "/gos family shows the family channel's status; /gos family gchat on|off shows or hides the family's shared chat."
    },
}
