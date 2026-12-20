-- The GuildOS version column for your own row and for guildmates, run against the real Core/Compat.lua,
-- Core/Data.lua, Core/Utils.lua, Modules/SpecChecker.lua and Modules/DataCollector.lua under a stubbed client.
--
-- CollectMyData stored the player's own row without addonVersion (only the broadcast copy carried it), so
-- the roster read "?" for your own character. And a guildmate's known version must survive a later
-- partial update that does not carry it.
--
--   luajit -e 'ADDON="."' tools/own-row-version.lua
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

local LINKS = {}
local function load(game)
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
  function hooksecurefunc() end
  WOW_PROJECT_MAINLINE, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 1, 5
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "71037", "", 16001 end
    WOW_PROJECT_ID = 99
    GetNumTalentTabs, GetNumTalents, GetTalentInfo = nil, nil, nil
  elseif game == "anniversary" then
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_ID = 5
    function GetNumTalentTabs() return 3 end
    function GetNumTalents() return 0 end
    function GetTalentInfo() return nil end
  else
    function GetBuildInfo() return "12.1.5", "70448", "", 120105 end
    WOW_PROJECT_ID = 1
  end
  function GetServerTime() return 1791000000 end
  time = function() return 1791000000 end
  function GetRealmName() return "Classic Beta PvE 2" end
  function UnitName() return "Chehul" end
  function UnitFullName() return "Chehul", "Costa" end
  function UnitClass() return "Warrior", "WARRIOR" end
  strsplit = function(sep, s)
    local out = {}
    for piece in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
    return unpack(out)
  end
  tinsert = table.insert
  C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
  C_Item = {
    GetItemInfo = function(link) return link:match("%[(.-)%]"), link, 2, 50 end,
    GetItemInfoInstant = function(id) return id, "", "", "", 0, 4, 0 end,
  }
  function GetItemInfo(link) return C_Item.GetItemInfo(link) end
  function GetInventoryItemLink(_, slot) return LINKS[slot] end
  Enum = { SendAddonMessageResult = {} }
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "2.99.0",
              SelfTest = { Register = function() end } }
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Data.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  dofile(ADDON .. "/Modules/SpecChecker.lua")
  dofile(ADDON .. "/Modules/DataCollector.lua")
  GuildOS.db = { members = {} }
end


load("forever")
function UnitLevel() return 60 end
function UnitRace() return "Orc", "Orc" end
function UnitSex() return 2 end
local DC = GuildOS.DataCollector
GuildOS.RefreshRosterUI = function() end
DC.CollectStats = function() return {} end   -- the stat APIs are not the point here
local mine = DC:CollectMyData()
check(mine.addonVersion == GuildOS.VERSION, "CollectMyData stores the addon version on the own row")
check(GuildOS.db.members[GuildOS:GetPlayerKey("Chehul", GetRealmName())].addonVersion == "2.99.0",
  "the stored own row in db.members reads the version")

-- A guildmate: the known version survives a later update without it.
local k = "Friend-Realm"
check(DC:StoreReceivedData(k, { name = "Friend", class = "MAGE", lastUpdate = 10, addonVersion = "2.16.5" }) == true,
  "a guildmate's broadcast is stored")
check(GuildOS.db.members[k].addonVersion == "2.16.5", "its version is stored")
check(DC:StoreReceivedData(k, { name = "Friend", class = "MAGE", lastUpdate = 11, level = 60 }) == true,
  "a later update without a version is stored")
check(GuildOS.db.members[k].addonVersion == "2.16.5" and GuildOS.db.members[k].level == 60,
  "the last known version is kept, and the rest of the update applies")
check(DC:StoreReceivedData(k, { name = "Friend", class = "MAGE", lastUpdate = 12, addonVersion = "2.16.6" }) == true
  and GuildOS.db.members[k].addonVersion == "2.16.6", "a newer version still replaces it")

print("own-row-version: " .. checks .. " checks passed")
