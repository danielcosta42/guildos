-- A short visit is not a progression night, run against the real Core/Core.lua, Core/Compat.lua,
-- Core/Utils.lua, Modules/CoreManager.lua and Modules/RaidTracker.lua as WoW: Forever.
--
-- Three guildmates walking into Onyxia's Lair for a quarter of an hour made a night every raider of
-- the core had missed: a 100% raider read 50%. A night counts for progression only when its busiest
-- snapshot held 10 people, or half the raid's size where that is fewer.
--
--   luajit tools/raid-small-visit.lua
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

local INSTANCE, NOW = { "Onyxia's Lair", "raid", 9, "", 40, 0, false, 249 }, 1791000000
local GROUP = { "Lead Er", "Ana Lima", "Bia Souza" }
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
function UnitFullName(u) if u == "player" then return "Lead", "Er" end end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function UnitName(u)
  if u == "player" then return "Lead", "Er" end
  return GROUP[tonumber(tostring(u):match("%d+$") or "")]
end
function UnitIsUnit(a, b) return (a == "raid1" or a == "player") and (b == "player" or b == "raid1") end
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
local ROSTER = { "Lead Er", "Ana Lima", "Bia Souza" }
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i) return ROSTER[i], "Raider", 2, 60, "Mage", "", "", "", true end
function IsInRaid() return true end
function GetNumGroupMembers() return #GROUP end
function UnitClass() return "Mage", "MAGE" end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end,
            NewTimer = function() return { Cancel = function() end } end }
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}
local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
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
RT.CheckPlayerConsumes = function() return true end

-- ── The floor ────────────────────────────────────────────────────────────
check(RT:MinProgressionPeople(40) == 10 and RT:MinProgressionPeople(20) == 10, "a 40 and a 20 need 10")
check(RT:MinProgressionPeople(10) == 5, "a 10 needs half of it, 5")
check(RT:MinProgressionPeople(nil) == 10, "a size nobody gave needs 10")

-- ── A real 40 last week ──────────────────────────────────────────────────
local function fullNight(st, n)
  local mem = {}
  for i = 1, n do mem["P" .. i] = { name = "P" .. i, hasConsumes = true } end
  mem["Ana Lima"] = { name = "Ana Lima", hasConsumes = true }
  local set = {}
  for k in pairs(mem) do set[k] = true end
  return { instanceID = 249, name = "Ony", size = 40, groupTag = "", startTime = st, endTime = st + 10800,
    isGuildRaid = true, players = set, encounters = {},
    snapshots = { { time = st, members = mem }, { time = st + 10800, members = mem } } }
end
local S = GuildOS.db.raidTracker.sessions
S[NOW - 7 * 86400] = fullNight(NOW - 7 * 86400, 40)
RT:RebuildAttendanceFromSessions()
check(RT:GetTotal25ManSessions("") == 1 and RT:GetAttendance25ManPercent("P1") == 100, "before: one night, P1 at 100%")

-- ── Three guildmates look around for fifteen minutes ─────────────────────
RT:CheckZone()
NOW = NOW + 15 * 60
RT:EndSession()
local visit
for _, s in pairs(S) do if s.endTime and s.startTime >= 1791000000 then visit = s end end
check(visit and visit.isGuildRaid == true, "the visit is kept, a guild raid of three")
check(RT:PeakOf(visit) == 3, "its busiest snapshot held three")
check(not RT:IsProgressionNight(visit), "and it is no progression night")
check(RT:GetTotal25ManSessions("") == 1, "after the visit: still one progression night")
check(RT:GetAttendance25ManPercent("P1") == 100, "after the visit: P1 still at 100%")
check(#RT:GetRecentSessions(10, true) == 1, "the progression list leaves the visit out")
check(#RT:GetRecentSessions(10) == 2, "the raids list keeps it")

-- ── What counted before still counts ─────────────────────────────────────
local old = { instanceID = 249, size = 40, groupTag = "", startTime = 1, endTime = 2, isGuildRaid = true, encounters = {},
  players = {}, roll = { n = 3, people = {} } }
for i = 1, 12 do old.players["Q" .. i] = true end
check(RT:PeakOf(old) == 12 and RT:IsProgressionNight(old), "a night rolled up before the peak was kept counts by its players")
local relayed = { instanceID = 249, size = 40, startTime = 3, players = { A = true, B = true }, peak = 25 }
check(RT:PeakOf(relayed) == 25, "a night relayed with its peak counts by that peak")
local tenMan = fullNight(NOW + 86400, 4)
tenMan.size = 10
check(RT:PeakOf(tenMan) == 5 and RT:IsProgressionNight(tenMan), "a 10 with five in it counts")

-- ── Merging and compacting keep the peak ─────────────────────────────────
local roll = RT:RollUp(fullNight(NOW, 30))
check(roll.peak == 31, "a roll-up keeps its busiest snapshot")
check(RT:MergeRolls({ roll, RT:RollUp(visit) }).peak == 31, "merged rolls keep the busier one")

print(("raid-small-visit: %d checks passed"):format(checks))
