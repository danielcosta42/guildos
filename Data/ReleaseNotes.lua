----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.7.0",
    lines = {
        "WoW: Forever: an older copy of your guild's data left under an empty realm name is labelled \"Older copy of this guild\" and can be merged safely: only what the data in use lacks is added (members, history, trials, raid nights), nothing in use is changed or removed, and only a merged copy can be deleted; Erase now names exactly what it erases (thanks 71CK70CK).",
        "Only one officer sends the welcome to a new member; members never do, and the other officers' popup goes away (thanks Daniel).",
        "Each officer can keep their own welcome messages; the guild's list stays the default and only the Guild Master or the recruitment ranks edit it (thanks Ley).",
        "What's new opens on its own only for a new major or minor version, and \"Show What's new after updates\" in Settings › Interface turns it off (thanks Xinta).",
        "Join dates take the earliest evidence, and the founding Guild Master's is the founding day (thanks chioku_k).",
        "\"Edit public note\" in the roster menu, for ranks that may edit notes (thanks chioku_k).",
        "Raiders: choose which ranks count as raiders; cores show guests and reserves beside the count (thanks Yazrakh).",
        "Raids from guildos.me show on everyone's calendar, read-only, and the Web tab says why non-officers don't add them to the guild calendar (thanks Brakk).",
        "WoW: Forever: Guild OS's own /who lookups no longer open the Who or LFG window (thanks Justice).",
        "The bulk remove \"Next\" button shows reliably (thanks Wasabi).",
        "The Post to channel popup wraps a long channel list instead of covering the ad (thanks Ley).",
        "The compact bar can be moved on its own, apart from the window (thanks Max).",
        "Dates can be shown as dd/mm/yyyy (thanks S4ro), and the UI scale goes up to 150% with the window kept on screen (thanks Einstorm)."
    },
}
