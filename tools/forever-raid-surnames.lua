-- WoW: Forever raid units and the surname (issue #26), run against the real Core/Core.lua, Core/Compat.lua,
-- Core/Utils.lua, Modules/CoreManager.lua, Modules/RaidTracker.lua and Modules/Points.lua.
--
-- Nobody has seen whether UnitName("raidN") answers "Ana Lima" or "Ana", "Lima" there (docs/forever).
-- UnitName("player") answers the surname apart, and a raid unit that did the same keyed every raider
-- by the first name: the night read "less than 50% guild" and no attendance was kept. Both shapes
-- must key "Ana Lima" and make a guild raid. Anniversary keeps the realm in that slot.
--
--   luajit tools/forever-raid-surnames.lua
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

local GROUP, NOW
local ROSTER = { "Lead Er", "Ana Lima", "Bia Souza", "Caio Reis", "Duda Melo" }

local function load(game, apart)
  NOW = 1791000000
  GROUP = apart and { { "Lead", "Er" }, { "Ana", "Lima" }, { "Bia", "Souza" }, { "Caio", "Reis" }, { "Duda", "Melo" } }
    or { { "Lead Er" }, { "Ana Lima" }, { "Bia Souza" }, { "Caio Reis" }, { "Duda Melo" } }
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
  function hooksecurefunc() end
  WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_MAINLINE = 5, 1
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
    WOW_PROJECT_ID = 99
    C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
    function UnitFullName(u) if u == "player" then return "Lead", "Er" end end
    function GetRealmName() return "" end
  else
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_ID = 5
    C_PlayerInfo = nil
    GROUP = { { "Lead" }, { "Ana", "Other" }, { "Bia" }, { "Caio" }, { "Duda" } }
    function UnitFullName(u) if u == "player" then return "Lead", "Home" end end
    function GetRealmName() return "Home" end
  end
  function GetNormalizedRealmName() return GetRealmName() end
  function UnitName(u)
    if u == "player" then return GROUP[1][1], GROUP[1][2] end
    local m = GROUP[tonumber(tostring(u):match("%d+$") or "")]
    if m then return m[1], m[2] end
  end
  function UnitIsUnit(a, b) return (a == "raid1" or a == "player") and (b == "player" or b == "raid1") end
  function UnitExists(u) return GROUP[tonumber(tostring(u):match("%d+$") or "")] ~= nil end
  function UnitIsConnected() return true end
  function UnitIsGroupLeader(u) return u == "raid2" end
  function GetInstanceInfo() return "Onyxia's Lair", "raid", 9, "", 40, 0, false, 249 end
  function GetServerTime() return NOW end
  function GetTime() return 1 end
  time = os.time
  function IsInGuild() return true end
  function GetGuildInfo() return "Guild", "Officer", 1 end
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
  dofile(ADDON .. "/Modules/Points.lua")
  GuildOS.db = { settings = {}, members = {}, altLinks = {}, cores = {},
                 raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
  GuildOS.CommSystem = nil
  GuildOS.Points.OnRaidEnd = nil
  local RT = GuildOS.RaidTracker
  RT.CheckPlayerConsumes = function() return true end
  return RT
end

local function night(RT)
  RT:CheckZone()
  local leader = RT.currentRaid and RT.currentRaid.leader
  NOW = NOW + 3 * 3600
  RT:EndSession()
  local s = GuildOS.db.raidTracker.sessions[1791000000]
  return s, leader
end

local function has(list, v) for _, x in ipairs(list) do if x == v then return true end end return false end

for _, apart in ipairs({ true, false }) do
  local shape = apart and "a surname apart" or "a whole name"
  local RT = load("forever", apart)
  check(GuildOS.Client.has.surnames, "the harness runs as WoW: Forever, with surnames")
  local name, realm = GuildOS.Compat.UnitWholeName("raid2")
  check(name == "Ana Lima" and realm == nil, shape .. ": UnitWholeName gives the whole name and no realm")
  local s, leader = night(RT)
  check(s and s.players["Ana Lima"] and s.players["Bia Souza"] and s.players["Lead Er"] and not s.players.Ana,
    shape .. ": every raider is kept under the whole name")
  check(s.isGuildRaid == true, shape .. ": the night is a guild raid")
  check(leader == "Ana Lima", shape .. ": the raid's leader is keyed by the whole name")
  local keys = GuildOS.Points:RaidKeys()
  check(has(keys, "Ana Lima") and has(keys, "Duda Melo") and not has(keys, "Ana"),
    shape .. ": Points:RaidKeys gives the whole names")
  check(GuildOS.Compat.GroupUnits()[1].key == "Ana Lima", shape .. ": Compat.GroupUnits keys as before")
end

-- Anniversary: the second slot is a realm, kept apart.
load("anniversary")
check(not GuildOS.Client.has.surnames, "the harness runs as Anniversary")
local name, realm = GuildOS.Compat.UnitWholeName("raid2")
check(name == "Ana" and realm == "Other", "anniversary: the realm stays the realm")
name, realm = GuildOS.Compat.UnitWholeName("raid3")
check(name == "Bia" and realm == nil, "anniversary: a home-realm member has none")
check(GuildOS.Compat.UnitWholeName("raid9") == nil, "a unit that is nobody gives nothing")

print(("forever-raid-surnames: %d checks passed"):format(checks))
