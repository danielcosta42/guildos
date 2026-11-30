----------------------------------------------------------------------
-- GuildOS Lite - Identity (issue #480)
-- Read by Core/Config.lua, which keeps each value set here: the folder, the SavedVariable, the media folder, and the
-- flag the shared files read where Lite differs (IS_LITE). PREFIX, COMM_VERSION and VERSION are the full addon's:
-- a Lite user is a GuildOS user on the wire.
----------------------------------------------------------------------
if GuildOS and GuildOS.__yield then return end

_G.GuildOS = {
    ADDON_NAME = "GuildOSLite",
    DB_GLOBAL  = "GuildOSLiteDB",
    MEDIA      = "Interface\\AddOns\\GuildOSLite\\Media\\",
    IS_LITE    = true,
}
