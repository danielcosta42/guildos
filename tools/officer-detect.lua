-- Who reads as an officer (Core/Core.lua's GuildOS:IsOfficer and IsOfficerByName), on each client and on retail in
-- particular (Discord, Brakk): the guild master (rank 0) always, a rank up to the guild's officer threshold
-- (db.settings.officerMaxRank, 1 unless an officer changed it), nobody while the game has not given the rank yet,
-- and on retail a namesake of another realm never.
--
--   luajit -e 'ADDON="."' tools/officer-detect.lua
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

local rank, inGuild = 0, true
local ROSTER = { { "Chefe-Azralon", 0 }, { "Ofi-Azralon", 1 }, { "Raider-Azralon", 3 }, { "Chefe-Nemesis", 5 } }
for _, game in ipairs({ "retail", "forever", "anniversary" }) do
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
  function hooksecurefunc() end
  WOW_PROJECT_MAINLINE, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 1, 5
  if game == "retail" then
    function GetBuildInfo() return "12.1.5", "70448", "", 120105 end
    WOW_PROJECT_ID = 1
  elseif game == "forever" then
    function GetBuildInfo() return "1.60.1", "70450", "", 16001 end
    WOW_PROJECT_ID = 99
  else
    function GetBuildInfo() return "2.5.6", "70006", "", 20506 end
    WOW_PROJECT_ID = 5
  end
  function GetRealmName() return "Azralon" end
  function GetNormalizedRealmName() return "Azralon" end
  function GetServerTime() return 1791000000 end
  function UnitName() return "Chefe" end
  function IsInGuild() return inGuild end
  function GetGuildInfo() return "Guild", "Rank", rank end
  function GetNumGuildMembers() return #ROSTER end
  function GetGuildRosterInfo(i) local r = ROSTER[i]; if r then return r[1], "Rank", r[2] end end
  Enum = { SendAddonMessageResult = {} }
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  GuildOS.db = { settings = {} }
  rank, inGuild = 0, true
  check(GuildOS:IsOfficer(), game .. ": the guild master (rank 0) is an officer")
  rank = 1
  check(GuildOS:IsOfficer(), game .. ": rank 1 is, by the default threshold")
  rank = 2
  check(not GuildOS:IsOfficer(), game .. ": rank 2 is not, by default")
  GuildOS.db.settings.officerMaxRank = 2
  check(GuildOS:IsOfficer(), game .. ": the guild's threshold read from db.settings.officerMaxRank")
  GuildOS.db.settings.officerMaxRank = 0
  rank = 0
  check(GuildOS:IsOfficer(), game .. ": the GM still is with the threshold at 0")
  rank = nil
  check(not GuildOS:IsOfficer(), game .. ": no rank from the game yet: not an officer (yet)")
  rank, inGuild = 0, false
  check(not GuildOS:IsOfficer(), game .. ": no guild: nobody")
  inGuild = true
  GuildOS.db.settings.officerMaxRank = 1
  check(GuildOS:IsOfficerByName("Chefe-Azralon") and GuildOS:IsOfficerByName("Ofi-Azralon")
    and not GuildOS:IsOfficerByName("Raider-Azralon"), game .. ": by name, from the roster's rank")
  if game == "retail" then
    check(not GuildOS:IsOfficerByName("Chefe-Nemesis"), "retail: a namesake of another realm is not the GM")
  end
end

io.write(string.format("officer-detect: %d checks passed\n", checks))
