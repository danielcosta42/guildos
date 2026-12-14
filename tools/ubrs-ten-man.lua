-- Upper Blackrock Spire as its own 10-player entry on WoW: Forever (Data/GroupActivities.lua).
-- Forever's catalogue lists Lower (5) and Upper (10) apart, each by its journal wing id, with a
-- name and a short in the player's language and no map (both wings share 229, whose own name would read
-- the same); a listing from before the split ("blackrock-spire") reads as Lower. A group for Upper fills
-- to ten, becomes a raid, and its guild line says UBRS. Retail and Anniversary list neither.
--
--   luajit -e 'ADDON="."' tools/ubrs-ten-man.lua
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
UIParent = {}
RAID_CLASS_COLORS = {}

local function widget()
  local w = { scripts = {} }
  return setmetatable(w, { __index = function(_, k)
    if k == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
    return function() end
  end })
end
function CreateFrame() return widget() end
function hooksecurefunc() end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetRealmName() return "Realm" end
function UnitName(unit)
  if unit == "player" then return "Ana" end
  local i = tonumber(unit:match("^party(%d+)$"))
  return i and PARTY[i] or nil
end
function UnitClass() return "Warrior", "WARRIOR" end
local NOW, CLOCK = 1790000000, 1000
function GetServerTime() return NOW end
function GetTime() return CLOCK end
time = function() return NOW end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function tContains(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
C_Timer = { After = function() end, NewTicker = function() end }
function GetNumGuildMembers() return 0 end
function IsInGuild() return true end
function IsInRaid() return false end
PARTY = {}
function GetNumGroupMembers() return #PARTY > 0 and #PARTY + 1 or 0 end
local said, invited = {}, {}
function SendChatMessage(msg, chan) said[#said + 1] = { msg = msg, chan = chan } end
function InviteUnit(name) invited[#invited + 1] = name end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Data/GroupActivities.lua")

local passThrough = { Serialize = function(_, t) return t end, Deserialize = function(_, d) return true, d end }
LibStub = function() return passThrough end
dofile(ADDON .. "/Modules/LFGBoard.lua")
dofile(ADDON .. "/Modules/Groups.lua")

GuildOS.CommSystem = { MSG_TYPES = { LFG = "LG", LFG_GROUP = "GF", LFG_JOIN = "GJ" }, SendMessage = function() end }
GuildOS.Print = function() end
GuildOS.UI = { OpenWindow = function() return true end }
GuildOS.db = {}

-- Forever is the client with none of the other flags: the catalogue is read again as it would be there.
local realClient = GuildOS.Client
GuildOS.Client = {}
dofile(ADDON .. "/Data/GroupActivities.lua")
GuildOS.Client = realClient

local Cat, Board, Groups = GuildOS.GroupActivities, GuildOS.LFGBoard, GuildOS.Groups

-- Forever (the default client of this harness)
local lower, upper = Cat.byId["lower-blackrock-spire"], Cat.byId["upper-blackrock-spire"]
check(lower and upper, "Forever lists Lower and Upper Blackrock Spire apart")
check(upper.name == "Upper Blackrock Spire" and upper.short == "UBRS", "Upper is Upper Blackrock Spire, UBRS")
check(lower.name == "Lower Blackrock Spire" and lower.short == "LBRS", "Lower is Lower Blackrock Spire, LBRS")
check(upper.size == 10 and lower.size == 5, "Upper is a group of ten, Lower of five")
check(upper.map == nil and lower.map == nil, "neither wing carries the shared map 229, whose name would read the same")
check(Cat.byId["blackrock-spire"] == lower, "a listing from before the split reads as Lower")
check(Board:_SanitizeAct(upper.id) == upper.id, "the Upper id crosses the wire")
check(Groups:SizeOf("upper-blackrock-spire") == 10 and Groups:SizeOf("lower-blackrock-spire") == 5, "a group fills to its wing's size")
check(Groups:SizeOf("blackrock-spire") == 5, "an old Blackrock Spire listing fills to five")
check(Board:ActivityName("upper-blackrock-spire") == "Upper Blackrock Spire", "the board names Upper")
check(Board:ActivityShort("upper-blackrock-spire") == "UBRS", "the board shortens Upper to UBRS")
check(Board:ActivityShort("ragefire-chasm") == Board:ActivityName("ragefire-chasm"), "one with no short keeps its name")
check(Groups:FitsLevel("upper-blackrock-spire", 60) and not Groups:FitsLevel("upper-blackrock-spire", 40), "Upper fits a level 60 and not a 40")

local n = 0
for _, s in ipairs(Cat.sections) do
  for _, it in ipairs(s.items) do
    if it.id:find("blackrock%-spire") then n = n + 1 end
  end
end
check(n == 2, "Blackrock Spire is two entries and no third")

-- A ten-player group is a raid, and its guild line says UBRS.
local g = { act = "upper-blackrock-spire", max = 10, n = 2, need = { T = 1, H = 2, D = 5 } }
check(Groups:_GuildLine(g):find("UBRS (2/10)", 1, true), "the guild line names UBRS and ten places")
check(Groups:OpenSpots(Groups:_SanitizeNeed({ T = 2, H = 2, D = 5 }, 9)) == 9, "nine open spots beside the leader are kept")

-- The other clients list neither wing.
local function catalogue(client)
  local real = GuildOS
  GuildOS = { L = real.L, Client = client }
  dofile(ADDON .. "/Data/GroupActivities.lua")
  local cat = GuildOS.GroupActivities
  GuildOS = real
  return cat
end
for name, client in pairs({ anniversary = { isAnniversary = true }, retail = { isRetail = true } }) do
  local cat = catalogue(client)
  check(cat.byId["upper-blackrock-spire"] == nil and cat.byId["lower-blackrock-spire"] == nil
        and cat.byId["blackrock-spire"] == nil, name .. " lists no Blackrock Spire wing")
end
local fv = catalogue({})
check(fv.byId["upper-blackrock-spire"].size == 10, "a fresh Forever catalogue has Upper at ten")

print(checks .. " checks ok")
