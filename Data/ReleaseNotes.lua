----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.15",
    lines = {
        "Cores that showed their tag (like \"momdwacht4\") now show their Discord name, and a core renamed on guildos.me is renamed in game too, keeping its attendance, nights and points.",
        "Cores now use their own tank, healer and DPS targets set on guildos.me, instead of the size's default.",
        "Fixed: GuildOS no longer takes your /1 and /2: its chat channels now join after General and Trade. If it took them before, they come back on your next login.",
        "Changed: GuildOS's artwork now ships as compressed BLP textures, so the download is about half the size (11 MB to about 6 MB) and the art takes less video memory.",
        "Fixed: custom attendance penalties set by officers now sync to the other officers and are no longer reset on the website by an officer with default settings."
    },
}
