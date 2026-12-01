-- A peer's attendance never sticks over this client's own (re-review of #517), run against the real
-- Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Modules/CoreManager.lua and Modules/RaidTracker.lua.
--
-- HandleIncoming ran no merge pass when no session changed, so an attendance record taken from an
-- officer on an older client (raids25 9 where this client's sessions give 1) was never rebuilt over.
-- Taking a record counts as a change: the merge pass runs, and the rebuild from this client's own
-- sessions puts the number back.
--
--   luajit tools/raid-sticky-attendance.lua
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
local GROUP = { {"Lead","Er"}, {"Ana","Lima"}, {"Bia","Souza"}, {"Caio","Reis"}, {"Duda","Melo"} }
local printed = {}  -- luacheck: ignore
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = tostring(m) end }
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
function UnitFullName(u) if u == "player" then return "Lead", "Er" end end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function UnitName(u)
  if u == "player" then return "Lead", "Er" end
  local i = tonumber(tostring(u):match("%d+$") or "") ; local m = GROUP[i]; if m then return m[1], m[2] end
end
function UnitIsUnit(a, b) return (a == "raid1" or a == "player") and (b == "player" or b == "raid1") end
function UnitExists(u) return true end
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
local ROSTER = { "Lead Er", "Ana Lima", "Bia Souza", "Caio Reis", "Duda Melo" }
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
GuildOS.IsOfficer = function() return true end
GuildOS.LocalMemberKey = GuildOS.LocalMemberKey or function(_, k) return k end
local timers = 0
local pending
C_Timer.NewTimer = function(_, f) timers = timers + 1; pending = f; return { Cancel = function() end } end
local store = {}
local LS = LibStub("GuildOS-LibSerialize")
LS.Serialize = function(_, t) store[#store+1] = t; return "#"..#store end
LS.Deserialize = function(_, s) local t = store[tonumber(s:match("%d+"))]; return t ~= nil, t end
local st0 = NOW - 86400
local mem = {} for i = 1, 20 do mem["P"..i] = { name = "P"..i, hasConsumes = true } end
local set = {} for k in pairs(mem) do set[k] = true end
GuildOS.db.raidTracker.sessions[st0] = { instanceID = 249, name = "Ony", size = 40, groupTag = "", startTime = st0, endTime = st0+10800,
  isGuildRaid = true, players = set, encounters = {}, snapshots = { { time = st0, members = mem }, { time = st0+10800, members = mem } } }
RT:RebuildAttendanceFromSessions()
check(GuildOS.db.raidTracker.attendance[""].P1.raids25 == 1 and RT:GetAttendance25ManPercent("P1") == 100,
  "before: P1 has the one progression night this client recorded")
-- an officer on an older addon (or a different session view) sends attendance with more raids, same sessions
local peerSess = { [st0] = { instanceID = 249, name = "Ony", size = 40, groupTag = "", startTime = st0, endTime = st0+10800, isGuildRaid = true, players = set, encounters = {} } }
local data = LS:Serialize({ attendance = { [""] = { P1 = { raids = 9, raids25 = 9, totalScore = 900, totalScore25 = 900, lastRaid = NOW } } }, sessions = peerSess, deletedSessions = {} })
RT:HandleIncoming(data)
check(timers == 1 and pending, "a peer's record taken over this client's schedules the merge pass")
pending()
check(GuildOS.db.raidTracker.attendance[""].P1.raids25 == 1 and RT:GetTotal25ManSessions("") == 1,
  "and the rebuild from this client's sessions puts P1 back at one progression night")
timers, pending = 0, nil
RT:HandleIncoming(LS:Serialize({ attendance = { [""] = { P1 = GuildOS.db.raidTracker.attendance[""].P1 } },
  sessions = peerSess, deletedSessions = {} }))
check(timers == 0, "a peer whose attendance and sessions match this client's schedules nothing")

print(("raid-sticky-attendance: %d checks passed"):format(checks))

