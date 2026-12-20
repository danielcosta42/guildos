----------------------------------------------------------------------
-- Guild OS - Configuration
-- Single source of truth for all addon-wide constants.
-- This file is loaded first (before Core.lua) so every module can
-- safely reference GuildOS.* constants from the start.
----------------------------------------------------------------------

-- Create the primary namespace. Using "or {}" is idempotent — safe to
-- call even if a future loader has already created the table.
--
_G.GuildOS = _G.GuildOS or {}
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
-- When the addon's own files start loading (issue #484): /gos debug perf's "boot files" runs from here to the TOC's
-- last file (UI/Features.lua), and "boot SavedVariables" from there to ADDON_LOADED.
GuildOS._loadStart = debugprofilestop and debugprofilestop() or nil
-- The Lua heap (every addon's, in KB) at the same moment: /gos debug spikes shows what the load allocated and whether
-- the collector ran in between (a drop), the client's garbage collection being charged to whoever allocates.
GuildOS._loadStartKB = collectgarbage and collectgarbage("count") or nil

-- ── Product identity ─────────────────────────────────────────────
-- GuildOS Lite (issue #480) is the same source tree under a second TOC: its Lite/Identity.lua runs before this file
-- and sets these four first, so each is kept when already set. The full addon sets none of them there.
GuildOS.ADDON_NAME        = rawget(GuildOS, "ADDON_NAME") or "GuildOS"   -- the folder: AddOns\<ADDON_NAME>
GuildOS.NAMESPACE         = "GuildOS"
GuildOS.IS_LITE           = rawget(GuildOS, "IS_LITE") == true
-- Every texture and font the code names lives under this folder (no file extension: the client finds .blp or .tga).
GuildOS.MEDIA             = rawget(GuildOS, "MEDIA") or ("Interface\\AddOns\\" .. GuildOS.ADDON_NAME .. "\\Media\\")

-- ── Version ───────────────────────────────────────────────────────
GuildOS.VERSION           = "2.16.14"  -- kept in sync with GuildOS.toc by the release workflow
GuildOS.COMM_VERSION      = 1

-- ── SavedVariables ────────────────────────────────────────────────
-- The SavedVariable the TOC declares. GuildOSDB is the name the code reads everywhere: when this is another
-- (Lite's GuildOSLiteDB), GuildOS:Initialize points GuildOSDB at it.
GuildOS.DB_GLOBAL         = rawget(GuildOS, "DB_GLOBAL") or "GuildOSDB"

-- ── Communication prefixes ────────────────────────────────────────
GuildOS.PREFIX            = "GUILDOS"

-- ── Slash commands ────────────────────────────────────────────────
GuildOS.SLASH_PRIMARY     = "/guildos"
