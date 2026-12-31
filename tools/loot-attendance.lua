-- The attendance a roll is judged by is the raid's own core's (issue #134), run against the real
-- Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Modules/CoreManager.lua, Modules/RaidTracker.lua and
-- Modules/LootMaster.lua, on a Forever build.
--
-- A raider can be on several cores (#132). The loot rules (minimum attendance for MS, the attendance
-- tiebreaker) are the raid's core's config, so the attendance compared to them is that core's too:
-- not the core where the raider has the most raids. A core none of whose nights count (nights an addon from before #90 recorded with no size,
-- or a core on its first raid) has no figure to judge by, and the raider keeps the old one.
--
--   luajit -e 'ADDON="."' tools/loot-attendance.lua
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

DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
function UnitFullName() return "Lead", "Er" end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function GetInstanceInfo() return "X", "raid", 14, "", 20, 0, false, 9001 end
function GetRealmName() return "Realm" end
local NOW = 1791000000
function GetServerTime() return NOW end
function GetTime() return 1 end
time = os.time
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function IsInRaid() return true end
function SendChatMessage() end
function GetLootMethod() return "master", 0 end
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
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/CoreManager.lua")
dofile(ADDON .. "/Modules/RaidTracker.lua")
-- Fixtures of a handful of raiders: the busiest-snapshot floor has its own harness (raid-small-visit.lua).
GuildOS.RaidTracker.PROGRESSION_MIN_PEOPLE = 1
dofile(ADDON .. "/Modules/LootRule.lua")
dofile(ADDON .. "/Modules/LootMaster.lua")
dofile(ADDON .. "/Modules/LootHandover.lua")
GuildOS.db = { settings = {}, members = {}, altLinks = {}, cores = {}, lootHistory = {},
  lootMaster = { minAttendancePct = 75, attTiebreaker = true },
  raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
local RT, CM, LM = GuildOS.RaidTracker, GuildOS.CoreManager, GuildOS.LootMaster
RT.currentGroupTag = ""
CM:Create("Twenty"); CM:Create("Other"); CM:Create("Old"); CM:Create("Fresh")

local WEEK, seq = 7 * 86400, 0
local function night(week, id, size, tag, players)
  local t = NOW - week * WEEK
  local members, set = {}, {}
  for _, p in ipairs(players) do
    local k = GuildOS:GetPlayerKey(p, GetRealmName())
    members[k] = { name = p, hasConsumes = true }
    set[k] = true
  end
  seq = seq + 1
  GuildOS.db.raidTracker.sessions[t + seq] = { instanceID = id, name = "R", size = size, groupTag = tag, startTime = t,
    endTime = t + 3 * 3600, isGuildRaid = true, players = set, encounters = {},
    snapshots = { { time = t, members = members }, { time = t + 3 * 3600, members = members } } }
end
-- Ana: both nights of the Twenty; half of the Other's six, so the Other is where she raids most;
-- the Old's two nights, recorded with no size, which never count on Forever (a 10 does since #321). Dee: both nights of the Old, one
-- of the Twenty's: the Old is where she raids most, and has no night that counts.
night(0, 9020, 20, "Twenty", { "Ana", "Bo" })
night(1, 9020, 20, "Twenty", { "Ana", "Bo", "Dee" })
for w = 0, 5 do
  night(w, 9021, 20, "Other", w % 2 == 0 and { "Ana", "Bo" } or { "Bo" })
end
night(0, 9010, nil, "Old", { "Ana", "Bo", "Dee", "Fay" })
night(1, 9010, nil, "Old", { "Ana", "Bo", "Dee", "Fay" })
-- Fay: a third Old night, and two 20s from before the guild had cores (no core at all).
night(2, 9010, nil, "Old", { "Fay" })
night(2, 9020, 20, "", { "Fay" })
night(3, 9020, 20, "", { "Fay" })
RT:RebuildAttendanceFromSessions()

-- The figure the roll is judged by, and what an MS roll becomes, with `tag` the raid's core.
local function roll(tag, who)
  who = who or "Ana"
  RT:SetGroupTag(tag)
  local att = LM:GetPlayerContext(who).att25
  LM.activeLoot, LM.rolls = {}, {}
  LM:RegisterRoll(who, "MS", 50)
  local r = LM.rolls[GuildOS:GetPlayerKey(who)]
  return att, r and r.rollType
end

local att, kind = roll("")
check(att == 50 and kind == "OS", "with no core active, as before: the Other, where Ana raids most, 50%, so her MS is OS")
att, kind = roll("Twenty")
check(att == 100 and kind == "MS", "in a raid of the Twenty, Ana is judged by the Twenty's 100%, and her MS stands")
att, kind = roll("Other")
check(att == 50 and kind == "OS", "in a raid of the Other, by the Other's 50%: below the 75% minimum, MS becomes OS")
att, kind = roll("Old")
check(att == 50, "a core none of whose nights count has no figure: Ana keeps the old one, not 0%")
att, kind = roll("Fresh")
check(att == 50, "and a core on its first raid the same")
att = roll("Old", "Dee")
check(att == 50, "the old figure is the core with the most nights that count: Dee's Twenty, 50%, not her Old's 0%")
check(RT:GetAttendance25ManPercent(GuildOS:GetPlayerKey("Dee")) == 50, "and the roster's figure is the same one")
dofile(ADDON .. "/Modules/LootTracker.lua")
local ROSTER = { "Dee-Realm", "Fay-Realm" }
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i) return ROSTER[i], "", 0, 60, "", "", "", "", true, 1, "PRIEST" end
local rows = {}
for _, r in ipairs(GuildOS.LootTracker:GetGuildLootEquity()) do rows[r.name] = r end
check(rows.Dee and rows.Dee.attendance == 50 and rows.Dee.raids == 1, "and loot equity's row reads both figures from that core: 50%, 1 raid")
check(RT:GetAttendance25ManPercent(GuildOS:GetPlayerKey("Fay")) == 100 and rows.Fay and rows.Fay.attendance == 100
  and rows.Fay.raids == 2, "nights with no core are a core of their own: Fay's two 20s, 100%, over her three unsized nights")

print(("loot-attendance: %d checks passed"):format(checks))
