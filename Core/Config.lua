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
-- When the addon's own files start loading (issue #484): /gos debug perf's "boot files" runs from here to the TOC's
-- last file (UI/Features.lua), and "boot SavedVariables" from there to ADDON_LOADED.
GuildOS._loadStart = debugprofilestop and debugprofilestop() or nil

-- ── Product identity ─────────────────────────────────────────────
GuildOS.ADDON_NAME        = "GuildOS"
GuildOS.NAMESPACE         = "GuildOS"

-- ── Version ───────────────────────────────────────────────────────
GuildOS.VERSION           = "2.9.19"  -- kept in sync with GuildOS.toc by the release workflow
GuildOS.COMM_VERSION      = 1

-- ── SavedVariables ────────────────────────────────────────────────
GuildOS.DB_GLOBAL         = "GuildOSDB"

-- ── Communication prefixes ────────────────────────────────────────
GuildOS.PREFIX            = "GUILDOS"

-- ── Slash commands ────────────────────────────────────────────────
GuildOS.SLASH_PRIMARY     = "/guildos"
