----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.16",
    lines = {
        "Guild OS does less work in the background, especially in raids with its window closed: fewer roster reads on group and guild roster updates, no per-frame work for the minimap dots while they are off, and lighter Winter Veil snow.",
        "Big guilds no longer stutter on roster updates: the guild roster is read once per update instead of up to nine times, and the work after it is spread over several frames.",
        "Fixed: a points snapshot from an officer who missed some awards (after changing a setting, an item price or pressing Send to guild) no longer erases other officers' awards and charges.",
        "Fixed: a raid's loot rule set on guildos.me no longer applies while the raid group is in another raid or still in a city.",
        "Fixed: officers no longer record a second copy of each item the master looter gives, so the website shows each item once.",
        "Fixed: an item that reaches its winner more than 5 seconds after being given is now recorded instead of being lost.",
        "Fixed: when the master looter is not an officer, the officers in the raid now charge the item's points, and the master looter is told who charges them.",
        "Fixed: on WoW: Forever, the \"delivered\" and \"charged\" lines of an award are no longer lost silently.",
        "Fixed: a points snapshot from an officer who missed an award days ago, before a busy raid night, no longer erases that award.",
        "Fixed: on WoW: Forever, loot is given, recorded and charged under the winner's full name, so two raiders who share a first name are never mixed up.",
        "Fixed: when the master looter is not an officer, a lost message no longer skips the item's charge, and undoing the award gives the points back.",
        "Fixed: changing a points setting, an item price or a named reason no longer sends anyone's standings, so it can never erase points another officer awarded.",
        "Fixed: on WoW: Forever, a loot list that names a raider by first name only no longer matches them when another guildmate shares that first name, and records the full name when it does match.",
        "Fixed: an officer or member who missed points entries, even after several raid nights, now catches up from the other officers at login or on the next Send to guild.",
        "Fixed: an officer whose item prices or named reasons were out of date no longer reverts another officer's newer changes.",
        "Changed: receiving points updates from other officers no longer makes the game stutter while the points window is open.",
        "Fixed: two officers who each missed some of the other's points entries from the same few minutes no longer erase them when one presses Send to guild.",
        "Fixed: the on-time, stayed and raid-attended points given at a raid's end can no longer be erased by another officer's points snapshot.",
        "Fixed: a raid-end points award can no longer be paid twice to a player when its message arrives again much later.",
        "WoW: Forever: raid attendance is recorded with each raider's full name (first name and surname), so guild raids are no longer judged \"less than 50% guild\" and skipped.",
        "WoW: Forever: raid nights are named as the game names the instance, in your client's language.",
        "A short visit to a raid by a few guildmates no longer counts as a progression night, so it no longer lowers everyone's attendance. A night needs at least 10 people, or half the raid size, at its busiest.",
        "Turning the Raid tracker off no longer causes Lua errors when another officer's raid data arrives.",
        "Officers send raid attendance data to each other only when it has changed, instead of every five minutes.",
        "WoW: Forever: the raid tools and the group inspector show raiders by their full name instead of the first name alone."
    },
}
