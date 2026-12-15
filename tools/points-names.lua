-- A name that is no player's in the Accounts tab (#630, benneh79 on 2.16.14), run against the real
-- Core/Core.lua, Modules/CoreManager.lua, Modules/Points.lua and Modules/CompanionExport.lua's check:
--   * "*" typed as everyone, or any string no WoW name can be, is refused with "badname": nothing is
--     applied or told to the other officers;
--   * a "*" standing already saved goes from the standings the first time they are read;
--   * an entry for "*" from an older officer's client leaves its history line and no standing;
--   * a snapshot carrying "*" is taken without it;
--   * real names, accented and two-word (WoW: Forever) ones too, still get their points;
--   * the Accounts tab says to use Award Raid, in every language.
--
--   luajit -e 'ADDON="."' tools/points-names.lua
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
GuildOS.db = { settings = { lootSystem = "dkp" }, members = {}, altLinks = {}, cores = {}, lootHistory = {},
  points = {}, raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
local P = GuildOS.Points
GuildOS.IsOfficer = function() return true end
GuildOS.IsOfficerByName = function() return true end
P:Initialize()
local function K(name) return GuildOS:GetPlayerKey(name) end

-- What the client tells the other officers.
local deltas, snaps = {}, 0
GuildOS.SyncService = { NextRevision = function() return 1 end, ShouldApply = function() return true end,
  SetRevision = function() end,
  Publish = function(_, _, act, data)
    if act == "delta" then for _, e in ipairs(data.entries) do deltas[#deltas + 1] = e end end
    if act == "snapshot" then snaps = snaps + 1 end
  end }
local function lastDelta() return deltas[#deltas] end

local home = GuildOS.db.points
home.mode = "dkp"

-- ── Refused when typed ──────────────────────────────────────────────
for _, typed in ipairs({ "*", " * ", "**", "?", "%", "all,", "@raid", "123*", "-", "<all>" }) do
  local before = #deltas
  local e, why = P:AwardRow({ name = typed, amount = 10, note = "boss" })
  check(e == nil and why == "badname", ("%q is refused as a name: %s"):format(typed, tostring(why)))
  check(#deltas == before and next(home.standings) == nil, ("%q: nothing applied, nothing told"):format(typed))
end
local e, why = P:AwardRow({ name = "", amount = 10 })
check(e == nil and why == "name", "an empty box still says to type who")
check(P:Adjust("*-Realm", 10, "x", "award") == nil and home.standings["*-Realm"] == nil, "nor does Adjust make one")

-- ── Real names still work ───────────────────────────────────────────
for _, typed in ipairs({ "Ana", "Zoë", "Ánjo", "Two Words", "Тень" }) do
  e = P:AwardRow({ name = typed, amount = 5, note = "boss" })
  check(e and e.delta == 5, typed .. " gets their points")
end
check(P.IsName("Ana-Realm") and P.IsName("Ana") and not P.IsName("*-Realm") and not P.IsName(nil) and not P.IsName(""),
  "IsName reads the name before the realm")

-- ── A "*" already saved goes ────────────────────────────────────────
home.standings["*-Realm"] = { current = 50, earned = 50, spent = 0, name = "*", class = "" }
home.standings["*"] = { current = 50, earned = 50, spent = 0, name = "*", class = "" }
local listed = P:GetStandings()
for _, r in ipairs(listed) do check(r.name ~= "*", "the standings list no \"*\"") end
check(home.standings["*-Realm"] == nil and home.standings["*"] == nil, "and the saved \"*\" is gone from the pool")
check(home.standings[K("Ana")] and home.standings[K("Ana")].current == 5, "the real players stay as they were")

-- ── From an older officer's client ──────────────────────────────────
local logBefore = #home.log
P:ApplyEntry({ op = "6AC07D00-0001.0002.1", key = "*-Realm", name = "*", class = "", delta = 10,
  reason = "boss", kind = "award", ts = NOW })
check(home.standings["*-Realm"] == nil, "an entry for \"*\" from a client before this makes no standing")
check(#home.log == logBefore + 1, "and keeps its history line")

-- ── A snapshot carrying "*" ─────────────────────────────────────────
local fresh = { mode = "dkp", config = {}, standings = {}, log = {}, appliedOps = {}, appliedCount = 0 }
GuildOS.db.points = fresh
P:TakeSnapshot(fresh, { kind = "send", standings = {
  ["*-Realm"] = { current = 50, earned = 50, spent = 0, name = "*" },
  [K("Bo")] = { current = 20, earned = 20, spent = 0, name = "Bo" } } }, "points", 1)
check(fresh.standings["*-Realm"] == nil and fresh.standings[K("Bo")] and fresh.standings[K("Bo")].current == 20,
  "a snapshot is taken without its \"*\"")
GuildOS.db.points = home

-- ── The site never gets one ─────────────────────────────────────────
local exp = assert(io.open(ADDON .. "/Modules/CompanionExport.lua", "rb")):read("*a")
check(exp:find("P.IsName(key)", 1, true), "the companion export skips a key no player has")

-- ── The Accounts tab's words ────────────────────────────────────────
local panel = assert(io.open(ADDON .. "/UI/PointsPanel.lua", "rb")):read("*a")
check(panel:find('why == "badname"', 1, true)
  and panel:find("Type one player's name. For the whole raid, use Award Raid.", 1, true),
  "the Accounts tab says to type one player and points to Award Raid")

print(("points-names: %d checks passed"):format(checks))
