-- Form a group's raids on WoW: Forever take their real sizes (issue #670, Data/GroupActivities.lua).
-- Every raid card said "group of 40"; Barrow Deeps is ten and Hyjal Summit twenty. The sizes must match
-- the ones Modules/Readiness.lua counts with (guildos.me's catalogue, packages/wow/src/forever.ts),
-- and a group fills to its raid's size.
--
--   luajit -e 'ADDON="."' tools/forever-raid-sizes.lua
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

local Cat, Groups = GuildOS.GroupActivities, GuildOS.Groups

local WANT = { ["onyxias-lair"] = 40, ["barrow-deeps"] = 10, ["forever-hyjal-summit"] = 20 }
for id, size in pairs(WANT) do
  local it = Cat.byId[id]
  check(it ~= nil, id .. " is in Forever's catalogue")
  check(it.size == size, id .. " is a group of " .. size .. " (was " .. tostring(it.size) .. ")")
  check(Groups:SizeOf(id) == size, "a group for " .. id .. " fills to " .. size)
end

-- The same sizes as the readiness card's raids, read by name from Modules/Readiness.lua's source.
local f = assert(io.open(ADDON .. "/Modules/Readiness.lua"))
local src = f:read("*a")
f:close()
local seen = 0
for name, size in src:gmatch('name = "([^"]+)", size = (%d+)') do
  seen = seen + 1
  local match
  for _, it in pairs(Cat.byId) do
    if it.name == name and it.min == 60 and WANT[it.id] then match = it end
  end
  check(match ~= nil, name .. " (readiness) is a raid of Form a group")
  check(match.size == tonumber(size), name .. ": Form a group and readiness agree on " .. size)
end
check(seen == 3, "readiness lists Forever's three raids")

print(("forever-raid-sizes: %d checks passed"):format(checks))
