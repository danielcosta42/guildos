----------------------------------------------------------------------
-- GuildOS Lite - Gate (issue #480)
-- The Lite TOC's first file. GuildOS Lite is the full addon's own source under a second TOC, so both define
-- _G.GuildOS: when the full GuildOS is loaded (## OptionalDeps: GuildOS loads it first), Lite yields. It sets
-- GuildOS.__yield, and every shared file the Lite TOC lists returns at its first line while it is set; Lite/Done.lua
-- puts back what Lite's own Inbox.lua overwrote. One chat line asks the player to disable one of the two.
--
-- While it yields, Lite copies the full addon's database into its own (GuildOSLiteDB) at logout, at most once a day,
-- until Lite has run on its own once (Lite/Done.lua: Migrate), so turning the full addon off later starts Lite with
-- the guild's data.
----------------------------------------------------------------------
local full = GuildOS
if type(full) ~= "table" or full.IS_LITE then return end   -- Lite alone: nothing to yield to

full.__yield = true
-- The companion's drop box the full addon read: Lite's Inbox.lua (next in the TOC) assigns the same globals.
GuildOSLite_Gate = { inbox = GuildOSInbox, ack = GuildOSInboxAck }
