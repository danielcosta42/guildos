-- What a boss dropped (the site's #1081: WoW: Forever's loot table from GuildOS users' drops), run against the
-- real Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Modules/CoreManager.lua, Modules/RaidTracker.lua and
-- Modules/CompanionExport.lua as WoW: Forever:
--   * the boss's loot window, opened within ten minutes of the kill, keeps the ids of what it holds (Uncommon
--     and up, sorted, each once) on that kill's encounter; reopened, it adds what was not seen and loses nothing;
--   * a window of another corpse (trash after the boss), of a bag's item, of a wipe, of a kill too long ago or
--     outside the raid adds nothing; on retail nothing is read;
--   * a merge of two copies of the kill keeps the drops of both;
--   * the export carries them as the encounter's `loot`, absent when none was read, and nobody's name with them.
--
--   luajit tools/boss-drops.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

local INSTANCE, NOW = { "Barrow Deeps", "raid", 9, "", 40, 0, false, 3001 }, 1791000000
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
function UnitFullName(u) if u == "player" then return "Lead", "Er" end end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function UnitName(u) if u == "player" then return "Lead", "Er" end end
function UnitIsUnit() return false end
function UnitExists() return true end
function UnitIsConnected() return true end
function UnitIsGroupLeader(u) return u == "player" end
function GetInstanceInfo() return unpack(INSTANCE) end
function GetRealmName() return "" end
function GetNormalizedRealmName() return "" end
function GetServerTime() return NOW end
function GetTime() return 1 end
time = os.time
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function GetGuildRosterInfo() return nil end
function IsInRaid() return true end
function GetNumGroupMembers() return 0 end
function UnitClass() return "Mage", "MAGE" end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end,
            NewTimer = function() return { Cancel = function() end } end }
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}
local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })

-- The corpse whose loot window is open: { source GUID, { { id, quality }, ... } }.
local corpse = { guid = nil, items = {} }
function GetNumLootItems() return #corpse.items end
function GetLootSlotLink(i)
  local it = corpse.items[i]
  return it and ("|cffa335ee|Hitem:" .. it[1] .. "::::::::60:::::|h[Item " .. it[1] .. "]|h|r") or nil
end
function GetLootSlotInfo(i)
  local it = corpse.items[i]
  if not it then return nil end
  return 133000, "Item " .. it[1], 1, nil, it[2], false
end
function GetLootSourceInfo() return corpse.guid, 1 end
local function open(guid, items)
  corpse.guid, corpse.items = guid, items
  GuildOS.RaidTracker:OnLootOpened()
end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/CoreManager.lua")
dofile(ADDON .. "/Modules/RaidTracker.lua")
GuildOS.db = { settings = {}, members = {}, altLinks = {}, cores = {},
               raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
GuildOS.CommSystem = nil
local RT = GuildOS.RaidTracker
check(not GuildOS.Client.isRetail, "the client is WoW: Forever")

local BOSS, TRASH = "Creature-0-1-3001-1-90001-0000000001", "Creature-0-1-3001-1-90444-0000000002"
local enc = { id = 3101, name = "Chillhowl", startTime = NOW - 300, endTime = NOW - 30, success = true }
RT.currentRaid = { instanceID = 3001, name = "Barrow Deeps", startTime = NOW - 3600, encounters = { enc } }

-- ── The boss's window ───────────────────────────────────────────────────
open(BOSS, { { 4000, 4 }, { 3000, 3 }, { 3000, 3 }, { 2500, 2 }, { 100, 0 }, { 101, 1 } })
check(type(enc.loot) == "table" and #enc.loot == 3, "three items of Uncommon and up, each once")
check(enc.loot[1] == 2500 and enc.loot[2] == 3000 and enc.loot[3] == 4000, "sorted by id")

-- Reopened after two were given: nothing is lost, a new one is added.
open(BOSS, { { 4000, 4 }, { 5000, 4 } })
check(#enc.loot == 4 and enc.loot[4] == 5000 and enc.loot[1] == 2500, "reopened: the union, nothing lost")

-- ── What is not the boss's ──────────────────────────────────────────────
open(TRASH, { { 6000, 3 } })
check(#enc.loot == 4, "another corpse within the window (trash) adds nothing")
open("Item-0-0-0-0000000003", { { 6001, 3 } })
check(#enc.loot == 4, "a bag's item adds nothing")
NOW = NOW + RT.BOSS_LOOT_WINDOW + 60
open(BOSS, { { 6002, 4 } })
check(#enc.loot == 4, "a kill too long ago adds nothing")
NOW = NOW - RT.BOSS_LOOT_WINDOW - 60

local wipe = { id = 3102, name = "Khalith", startTime = NOW - 200, endTime = NOW - 10, success = false }
RT.currentRaid.encounters[2] = wipe
open("Creature-0-1-3001-1-90002-0000000004", { { 7000, 4 } })
check(wipe.loot == nil, "a wipe keeps nothing")
RT.currentRaid.encounters[2] = nil

local second = { id = 3102, name = "Khalith", startTime = NOW - 200, endTime = NOW - 10, success = true }
RT.currentRaid.encounters[2] = second
INSTANCE[8] = 249
open("Creature-0-1-249-1-10184-0000000005", { { 7001, 4 } })
check(second.loot == nil, "outside the session's raid nothing is read")
INSTANCE[8] = 3001
open("GameObject-0-1-3001-1-180000-0000000006", { { 7002, 4 } })
check(second.loot and second.loot[1] == 7002, "an event's chest is a boss's loot")
-- A client without GetLootSourceInfo reads the window it has.
local had = GetLootSourceInfo
GetLootSourceInfo = nil
open(nil, { { 7003, 3 } })
check(#second.loot == 2 and second.loot[2] == 7003, "with no source to read, the window counts")
GetLootSourceInfo = had

-- ── Retail reads nothing ────────────────────────────────────────────────
GuildOS.Client.isRetail = true
local third = { id = 3103, name = "X", startTime = NOW - 100, endTime = NOW - 5, success = true }
RT.currentRaid.encounters[3] = third
open("Creature-0-1-3001-1-90003-0000000007", { { 8000, 4 } })
check(third.loot == nil, "on retail the window is personal loot: nothing is read")
GuildOS.Client.isRetail = false
RT.currentRaid.encounters[3] = nil

-- ── A merge keeps both copies' drops ────────────────────────────────────
local a, b = { id = 1, success = true, loot = { 10, 30 } }, { id = 1, success = true, loot = { 20, 30 } }
RT._KeepDrops(a, b)
check(#a.loot == 3 and a.loot[1] == 10 and a.loot[2] == 20 and a.loot[3] == 30, "a merge keeps the union")
local c = { id = 1, success = true }
RT._KeepDrops(c, { id = 1, success = true })
check(c.loot == nil, "nothing to keep: no list made")

-- ── The export ──────────────────────────────────────────────────────────
GuildOS.db.raidTracker.sessions[NOW - 3600] = {
  instanceID = 3001, name = "Barrow Deeps", size = 40, groupTag = "", startTime = NOW - 3600, endTime = NOW,
  isGuildRaid = true, players = {}, roll = { n = 1, people = {} },
  encounters = { enc, { id = 3102, name = "Khalith", startTime = NOW - 900, endTime = NOW - 800, success = false, loot = { 9 } },
                 { id = 3104, name = "Plain", startTime = NOW - 700, endTime = NOW - 600, success = true } },
}
dofile(ADDON .. "/Modules/CompanionExport.lua")
local Companion = GuildOS.Companion or GuildOS.CompanionExport
check(Companion and Companion._RaidSessions, "the export's sessions can be read")
local sessions = Companion._RaidSessions()
local got = sessions[1].encounters
check(got[1].loot and #got[1].loot == 4 and got[1].loot[4] == 5000, "a kill goes up with its drops")
check(got[2].loot == nil, "a wipe's list never goes up")
check(got[3].loot == nil, "a kill nobody's window read: absent, never an empty list")
for k in pairs(got[1]) do
  check(k == "id" or k == "name" or k == "start" or k == "end" or k == "success" or k == "loot", "only the encounter's fields: " .. k)
end

print(string.format("boss-drops: %d checks passed", checks))
