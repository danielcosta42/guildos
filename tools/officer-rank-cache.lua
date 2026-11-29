-- The officer check off a map of the roster (issue #473), run against the real Core/Core.lua, Core/Compat.lua and
-- Core/Utils.lua under stubbed Anniversary, retail and WoW: Forever clients.
--
-- HasRankUpToByName (IsOfficerByName, MayCreateEventsByName) read the whole roster on every call, and every officer
-- write that arrives asks it: in a guild of 1000 one officer's answer to a login was hundreds of thousands of roster
-- reads. It now reads a map of the roster's ranks, made on the first ask after a roster event. Each answer here is
-- checked against the old scan, kept below as it was: the same names, the same realms, Forever's surnames, a rank
-- that changed, a member who left, a name that is on no roster.
--
--   luajit -e 'ADDON="."' tools/officer-rank-cache.lua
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

local roster, reads = {}, 0
local inGuild = true

local function load(game)
  if game == "retail" then
    function GetBuildInfo() return "12.1.5", "70448", "", 120105 end
    WOW_PROJECT_ID = 1
    C_PlayerInfo = nil
  elseif game == "anniversary" then
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_ID = 5
    C_PlayerInfo = nil
  else
    function GetBuildInfo() return "1.60.1", "70450", "", 16001 end
    WOW_PROJECT_ID = 99
    C_PlayerInfo = { ShouldDisplaySurname = function() return true end }   -- what makes Compat know surnames
  end
  WOW_PROJECT_MAINLINE, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 1, 5
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
  function hooksecurefunc() end
  function GetServerTime() return 1791000000 end
  function GetTime() return 1000 end
  function IsInGuild() return inGuild end
  function GetGuildInfo() return "Ordem", "Officer", 1, nil end
  function GetRealmName() return "Azralon" end
  function GetNormalizedRealmName() return "Azralon" end
  function UnitName() return "Ana" end
  function UnitFullName() return "Ana", "Lima" end
  function GetNumGuildMembers() return #roster end
  function GetGuildRosterInfo(i)
    reads = reads + 1
    local r = roster[i]
    if r then return r[1], "Rank", r[2] end
  end
  C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
  Enum = { SendAddonMessageResult = {} }
  local registry = {}
  LibStub = setmetatable({
    NewLibrary = function(_, k) registry[k] = registry[k] or {}; return registry[k] end,
    GetLibrary = function(_, k) return registry[k] end,
  }, { __call = function(_, k) registry[k] = registry[k] or {}; return registry[k] end })
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  GuildOS.db = { settings = { officerMaxRank = 1, eventMaxRank = 3 } }
  -- The roster event's coalesced pass is the rest of the addon's: only its first line is under test here.
  GuildOS.Coalesce = function() end
end

-- The check as it was before #473: a read of the whole roster per call.
local function oldScan(fullName, maxRank)
  local self = GuildOS
  if not IsInGuild() or not fullName then return false end
  if GuildOS.Client and GuildOS.Client.isRetail then
    local key = self:KeyOfRosterName(fullName)
    for i = 1, GetNumGuildMembers() or 0 do
      local name, _, rankIndex = GetGuildRosterInfo(i)
      if name and self:KeyOfRosterName(name) == key then
        return rankIndex ~= nil and rankIndex <= maxRank
      end
    end
    return false
  end
  local shortName = self:ShortName(fullName)
  for i = 1, GetNumGuildMembers() or 0 do
    local name, _, rankIndex = GetGuildRosterInfo(i)
    if name then
      if self:ShortName(name) == shortName and rankIndex and rankIndex <= maxRank then return true end
    end
  end
  return false
end

-- Every name against every threshold: the map's answer is the scan's.
local function same(names, label)
  for _, name in ipairs(names) do
    for maxRank = 0, 6 do
      local want = oldScan(name, maxRank)
      local got = GuildOS:HasRankUpToByName(name, maxRank)
      check(got == want, label .. ": " .. tostring(name) .. " up to rank " .. maxRank .. " is " .. tostring(want)
        .. ", the map says " .. tostring(got))
    end
    check(GuildOS:IsOfficerByName(name) == oldScan(name, 1), label .. ": IsOfficerByName " .. tostring(name))
    check(GuildOS:MayCreateEventsByName(name) == oldScan(name, 3), label .. ": MayCreateEventsByName " .. tostring(name))
  end
end

local function rosterEvent() GuildOS:OnGuildRosterUpdate() end

for _, game in ipairs({ "anniversary", "retail", "forever" }) do
  load(game)
  roster = {
    { "Bruno", 0 }, { "Carla", 1 }, { "Dani", 2 }, { "Eva", 5 },
    { "Fabio-Gallywix", 1 },          -- a namesake of Fabio on another realm (retail keeps them apart)
    { "Fabio", 6 },
    { "Gil", nil },                   -- a line the client gave no rank
    { "Hugo", 5 }, { "Hugo", 1 },     -- the same name twice: the scan's own order decides
    { "Ivo-Azralon", 4 },             -- this client's realm spelled on the line
    { "Bruno Reis", 0 }, { "Bruno Melo", 5 }, { "Ana Lima", 6 }, { "Ana Souza", 1 },
    { "Caio Reis-Azralon", 2 },
  }
  local names = { "Bruno", "Bruno-Azralon", "Bruno-Gallywix", "Carla", "Dani", "Eva", "Fabio", "Fabio-Gallywix",
    "Fabio-Azralon", "Gil", "Hugo", "Ivo", "Ivo-Azralon", "Bruno-Reis", "Bruno Reis", "Bruno-Melo", "Ana-Lima",
    "Ana Lima", "Ana-Souza", "Ana", "Caio-Reis", "Caio Reis", "Caio Reis-Azralon", "Zed", "Zed-Fora", "", "-" }
  rosterEvent()
  same(names, game)

  -- One read of the roster for every ask until the next roster event.
  rosterEvent()
  reads = 0
  for _ = 1, 50 do GuildOS:IsOfficerByName("Carla"); GuildOS:IsOfficerByName("Zed") end
  check(reads == #roster, game .. ": a hundred asks read the roster once: " .. reads)

  -- A rank that changed: the next roster event reads it again.
  roster[2][2] = 5                     -- Carla is no officer any more
  roster[4][2] = 0                     -- and Eva is now
  rosterEvent()
  check(not GuildOS:IsOfficerByName("Carla"), game .. ": a demoted officer is refused after the roster event")
  check(GuildOS:IsOfficerByName("Eva"), game .. ": a promoted member is an officer after it")
  same(names, game .. ", ranks changed")

  -- A member who left: gone from the map, whether or not the count moved.
  table.remove(roster, 1)              -- Bruno left
  check(not GuildOS:IsOfficerByName("Bruno") and not GuildOS:HasRankUpToByName("Bruno", 6),
    game .. ": who left the guild is no officer, the event not yet in")
  rosterEvent()
  same(names, game .. ", Bruno left")
  roster[1] = { "Zed", 1 }             -- Carla's line is Zed's: the count stays, the event reads it again
  rosterEvent()
  check(GuildOS:IsOfficerByName("Zed") and not GuildOS:IsOfficerByName("Carla"), game .. ": a line replaced")
  same(names, game .. ", a line replaced")

  -- A guild left, and no roster loaded yet.
  inGuild = false
  check(not GuildOS:IsOfficerByName("Zed"), game .. ": out of a guild nobody is an officer")
  inGuild = true
  local saved = roster
  roster = {}
  rosterEvent()
  same(names, game .. ", empty roster")
  roster = saved
  rosterEvent()
  same(names, game .. ", the roster back")
  check(GuildOS:HasRankUpToByName(nil, 6) == false, game .. ": no name, no rank")

  -- Many random rosters, names drawn from one small pool so that namesakes and doubles are common.
  local pool = { "Ana", "Bia", "Caio", "Ana Lima", "Ana-Lima", "Bia Reis", "Caio-Gallywix", "Ana-Gallywix", "Bia-Azralon",
    "Caio Reis-Azralon", "Dora Melo" }
  math.randomseed(473)
  for round = 1, 60 do
    roster = {}
    for i = 1, math.random(0, 14) do
      local rank = math.random(0, 7)
      roster[i] = { pool[math.random(#pool)], rank < 7 and rank or nil }
    end
    rosterEvent()
    local asked = {}
    for i, p in ipairs(pool) do asked[i] = p end
    asked[#asked + 1] = "Zed"
    asked[#asked + 1] = "Bia-Reis"
    asked[#asked + 1] = "Dora-Melo-Azralon"
    same(asked, game .. ", random roster " .. round)
  end
end

print(string.format("officer-rank-cache: %d checks passed", checks))
