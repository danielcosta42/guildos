----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.6",
    lines = {
        "Fixed: on WoW: Forever, professions, recipes, raid core sign-ups, journal entries, founding dates, LFG listings, groups, birthdays, event RSVPs, poll votes, craft orders and Winter Veil sign-ups from characters with a surname are now filed under the right member instead of being lost or mixed up with a guildmate of the same first name.",
        "Fixed: on WoW: Forever, an officer with a surname can undo a loot award and their awards are recorded in the loot history.",
        "Fixed: on WoW: Forever, the guild bank keeps each member's requests apart from a guildmate of the same first name, and crafter lookups no longer answer your own search or merge two crafters who share a first name.",
        "Known issue: on WoW: Forever, entries saved before this update under a first name alone (an old poll vote or event sign-up, for example) may stay behind as orphans; new ones go to the right member."
    },
}
