-- One attendance figure on every screen (#795), run against the real Core, Compat, Utils, CoreManager, Absences'
-- rule and RaidTracker.
--
-- The Members list showed the player's best core and never said which, Raids > Sessions a row per core: 100% in one,
-- 63% in the other. This holds the figure both read, the lines that name each core, the tie, the excused nights, the
-- lockout judged whole, and the list redrawn when attendance changes.
--
--   luajit tools/attendance-figure.lua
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
local RAIDS = GuildOS.db.raidTracker
local WEEK, ME = 7 * 86400, "Yaz"

-- A night `weeks` ago: 20 people, and ME when `came`.
local function night(weeks, tag, came, over)
  local st = NOW - weeks * WEEK
  local s = { instanceID = 249, name = "Ony", size = 20, groupTag = tag, startTime = st, endTime = st + 3600,
    isGuildRaid = true, players = {}, encounters = {}, peak = 20 }
  for i = 1, 20 do s.players["P" .. i] = true end
  if came then s.players[ME] = true end
  for k, v in pairs(over or {}) do s[k] = v end
  while RAIDS.sessions[st] do st = st + 1 end
  s.startTime = st
  RAIDS.sessions[st] = s
  return s
end
local function reset() RAIDS.sessions = {}; RT:TotalsChanged() end
local function fig(tag) local f = RT:AttendanceFigure(ME, tag); return f.pct .. "% " .. f.raids .. "/" .. f.of end

-- ── yazrakh's case: 5 of 8 nights with no core, 6 of 6 with one ──────────
for i = 1, 8 do night(i, "", i <= 5) end
for i = 1, 6 do night(i, "Core 1", true) end
RT:RebuildAttendanceFromSessions()
check(RT:GetAttendance25ManPercent(ME) == 100, "the roster's column is the core with the most nights")
check(fig() == "100% 6/6" and RT:AttendanceFigure(ME).group == "Core 1", "and its figure names that core")
check(fig("") == "63% 5/8", "the nights with no core are their own figure, Raids > Sessions' row")
local all = RT:AttendanceFigures(ME)
check(#all == 2 and all[1].group == "Core 1" and all[2].group == "", "both are listed, the column's first")
check(RT:AttendanceLine(all[1], true):find("[Core 1] · 100% (6/6 raids, 10+ man)", 1, true), "the first line names its core")
check(RT:AttendanceLine(all[2], true):find("attendance  (no group) · 63% (5/8 raids, 10+ man)", 1, true), "the second says it has none")
check(not RT:AttendanceLine(all[2]):find("no group", 1, true), "alone, nights with no core say nothing of it")
check(#RT:AttendanceFigures("Nobody") == 0, "a player with no night has no line")

night(9, "Alfa", true)
RT:RebuildAttendanceFromSessions()
all = RT:AttendanceFigures(ME)
check(all[2].group == "" and all[3].group == "Alfa", "the other cores go by nights, not by name")

-- ── A tie always picks the same core ─────────────────────────────────────
reset()
for _, tag in ipairs({ "Zeta", "Beta", "Alfa", "Mid" }) do night(1, tag, true); night(2, tag, true) end
night(3, "Alfa", false)
RT:RebuildAttendanceFromSessions()
check(RT:GetPlayerGroup(ME, "raids25") == "Alfa" and RT:GetPlayerGroup(ME) == "Alfa", "a tie goes to the name that sorts first")
-- Whatever order `pairs` walks the cores in.
local realPairs = pairs
function pairs(t)
  if t ~= RAIDS.attendance then return realPairs(t) end
  local keys, i = {}, 0
  for k in realPairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return a > b end)
  return function() i = i + 1; return keys[i], t[keys[i]] end
end
check(RT:GetPlayerGroup(ME, "raids25") == "Alfa", "and the order the cores are walked in does not change it")
pairs = realPairs

-- ── A night an absence excuses leaves the count beside the percentage too ─
reset()
for i = 1, 4 do night(i, "", i ~= 1) end
RT:RebuildAttendanceFromSessions()
check(fig() == "75% 3/4", "three of four")
GuildOS.Absences = { SpansOf = function(_, k) return k == ME and { {} } or {} end,
  Excused = function(list) local n = 0; for _, l in ipairs(list) do if not l.present then n = n + 1 end end; return n end }
check(fig() == "100% 3/3", "the excused night is in neither number")
GuildOS.Absences = nil

-- ── One lockout is judged whole, by the count and by the players' ────────
reset()
night(1, "", true)
-- A 10 of five people and a 20 of five, same raid and week: the lockout is a 20 with five, no night for anybody.
night(2, "", true, { size = 10, peak = 5 })
night(2, "", true, { size = 20, peak = 5 })
RT:RebuildAttendanceFromSessions()
check(fig() == "100% 1/1", "a lockout nobody gets marked for is not counted against them")
reset()
night(1, "", true)
-- The size came with one recording and the crowd with the other.
night(2, "", true, { size = 20, peak = 3 })
night(2, "", true, { peak = 12 }).size = nil
RT:RebuildAttendanceFromSessions()
check(fig() == "100% 2/2", "a lockout everybody gets marked for is counted")

-- ── The Members list follows ─────────────────────────────────────────────
local drawn = 0
GuildOS.RefreshRosterUI = function() drawn = drawn + 1 end
RT:RebuildAttendanceFromSessions()
check(drawn == 1, "attendance made again redraws the Members list")

print(("attendance-figure: %d checks passed"):format(checks))
