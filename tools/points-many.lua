-- Points for several players at once (issue #738, the raid's list in Loot › Accounts), run against the real
-- Core/Core.lua, Modules/CoreManager.lua and Modules/Points.lua:
--   * the raid's list: who is in it now, who was at its start and left;
--   * the plan says what each would hold after and moves nothing; the change does exactly that, in one message;
--   * EP and GP are added and taken back each on its own side, never under their floor; the cap holds an award;
--   * in DKP it awards and charges the one balance;
--   * a reason is asked for, and only an officer does it.
--
--   luajit -e 'ADDON="."' tools/points-many.lua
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
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
local player = "Lead"
function UnitFullName() return player, "Er" end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function GetRealmName() return "Realm" end
local NOW = 1791000000
function GetServerTime() return NOW end
function GetTime() return 1 end
time = os.time
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function IsInRaid() return false end
function GetNumGroupMembers() return 0 end
function UnitClass() return "Mage", "MAGE" end
function UnitName() return player end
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
dofile(ADDON .. "/Modules/Points.lua")
GuildOS.db = { settings = { lootSystem = "epgp" }, members = {}, altLinks = {}, cores = {}, lootHistory = {},
  points = {}, raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
local P = GuildOS.Points
GuildOS.IsOfficer = function() return true end
GuildOS.IsOfficerByName = function() return true end
P:Initialize()
local function K(name) return GuildOS:GetPlayerKey(name) end

-- What the client tells the other officers.
local deltas, snaps, sentMany = {}, 0, 0
GuildOS.SyncService = { NextRevision = function() return 1 end, ShouldApply = function() return true end,
  SetRevision = function() end,
  Publish = function(_, _, act, data)
    if act == "delta" then sentMany = sentMany + 1 for _, e in ipairs(data.entries) do deltas[#deltas + 1] = e end end
    if act == "snapshot" then snaps = snaps + 1 end
  end }

local home = GuildOS.db.points
home.mode = "epgp"
local cfg = home.config
cfg.baseGP = 50
cfg.cap = 0
local function who(...)
  local out = {}
  for i, n in ipairs({ ... }) do out[i] = { key = K(n), class = "MAGE" } end
  return out
end

-- ── What is missing ─────────────────────────────────────────────────
local function missing(spec) local _, why = P:PlanMany(spec); return why end
check(missing({ who = {}, acct = "ep", amount = 10, note = "x" }) == "who", "nobody chosen")
check(missing({ who = who("Ana"), acct = "ep", amount = "", note = "x" }) == "amount", "no amount")
check(missing({ who = who("Ana"), acct = "ep", amount = -5, note = "x" }) == "amount", "nor a negative one")
check(missing({ who = who("Ana"), acct = "ep", amount = 10, note = "  " }) == "note", "no reason")
GuildOS.IsOfficer = function() return false end
check(missing({ who = who("Ana"), acct = "ep", amount = 10, note = "x" }) == "officer", "not an officer")
check(P:AdjustMany({ who = who("Ana"), acct = "ep", amount = 10, note = "x" }) == nil and P:EP(K("Ana")) == 0, "and nothing moves")
GuildOS.IsOfficer = function() return true end

-- ── EP and GP added ─────────────────────────────────────────────────
local spec = { who = who("Ana", "Bo", "Cy"), acct = "ep", amount = 40, note = "on time" }
local plan = P:PlanMany(spec)
check(#plan == 3 and plan[1].before == 0 and plan[1].after == 40, "the plan says 0 becomes 40")
check(P:EP(K("Ana")) == 0 and #deltas == 0, "and moves nothing")
sentMany = 0
check(P:AdjustMany(spec) == 3, "three players' EP")
check(P:EP(K("Ana")) == 40 and P:EP(K("Bo")) == 40 and P:EP(K("Cy")) == 40, "40 each")
check(sentMany == 1 and #deltas == 3, "one message with three entries")
check(deltas[1].reason == "on time" and deltas[1].class == "MAGE", "each with the reason: " .. tostring(deltas[1].reason))
check(P:AdjustMany({ who = who("Ana"), acct = "gp", amount = 30, note = "late loot" }) == 1, "GP added")
check(P:GP(K("Ana")) == 80 and P:EP(K("Ana")) == 40, "on the GP alone")

-- ── Taken back, to the floor ────────────────────────────────────────
P:AwardRow({ name = "Bo", amount = 100, note = "boss" })
spec = { who = who("Ana", "Bo", "Dee"), acct = "ep", take = true, amount = 60, note = "typo" }
plan = P:PlanMany(spec)
check(plan[1].moved == 40 and plan[1].why == "floor" and plan[1].after == 0, "Ana holds 40: 40 of the 60")
check(plan[2].moved == 60 and not plan[2].why and plan[2].after == 80, "Bo loses 60")
check(plan[3].moved == 0, "Dee has nothing to take")
check(P:AdjustMany(spec) == 2, "two moved")
check(P:EP(K("Ana")) == 0 and P:EP(K("Bo")) == 80 and P:GP(K("Bo")) == 50, "as the plan said, GP untouched")
check(deltas[#deltas].kind == "correct" and deltas[#deltas].acct == "ep", "a correction, as from /gos points correct")
check(P:AdjustMany({ who = who("Ana"), acct = "gp", take = true, amount = 500, note = "x" }) == 1 and P:GP(K("Ana")) == 50,
  "GP stops at the base")

-- Another officer's client ends at the same figures from the entries alone.
do
  local function now() return P:EP(K("Ana")) .. "/" .. P:GP(K("Ana")) .. " " .. P:EP(K("Bo")) .. "/" .. P:GP(K("Bo")) .. " " .. P:EP(K("Cy")) end
  local mine, all = now(), deltas
  wipe(home.standings)
  check(now() ~= mine, "a client that heard nothing")
  for _, e in ipairs(all) do P:ApplyEntry(e) end
  check(now() == mine, "the entries say it all: " .. now() .. " for " .. mine)
end

-- ── DKP: one balance ────────────────────────────────────────────────
wipe(home.standings)
home.mode = "dkp"
GuildOS.db.settings.lootSystem = "dkp"
check(P:GetMode() == "dkp", "DKP now")
local start = P:Get(K("Ana"))
check(P:AdjustMany({ who = who("Ana", "Bo"), amount = 25, note = "early" }) == 2 and P:Get(K("Ana")) == start + 25, "awarded")
check(P:AdjustMany({ who = who("Ana"), take = true, amount = 10, note = "fine" }) == 1 and P:Get(K("Ana")) == start + 15, "charged")

-- ── The raid's list ─────────────────────────────────────────────────
local list, saw = P:RaidPlayers()
check(#list == 0 and not saw, "out of a raid, nobody")
local raid = { "Ana", "Cy" }
function IsInRaid() return true end
function GetNumGroupMembers() return #raid end
function UnitExists(u) return raid[tonumber(u:match("%d+"))] ~= nil end
GuildOS.Compat.UnitWholeName = function(u) return raid[tonumber(u:match("%d+"))], nil, "MAGE" end
GuildOS.RaidTracker = { currentRaid = { snapshots = { { members = {
  [K("Ana")] = { name = "Ana", class = "MAGE" }, [K("Bo")] = { name = "Bo", class = "MAGE" } } } } } }
list, saw = P:RaidPlayers()
check(saw and #list == 3, "the raid and who left it: " .. #list)
check(list[1].name == "Ana" and list[1].start and not list[1].left, "Ana was there at the start and is")
check(list[2].name == "Bo" and list[2].left, "Bo left")
check(list[3].name == "Cy" and not list[3].start, "Cy came later")

print(string.format("points-many: %d checks passed", checks))
