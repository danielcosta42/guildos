-- A site core's points settings survive (issue #724; dean8888, Forever, 2.17.0: "my EPGP settings
-- vanished once"), run against the real Core, Compat, Utils, CoreManager, RaidTracker and Points under a
-- stubbed client:
--   * an addon reload (CoreManager and Points Initialize) leaves a core's mode and settings as they were;
--   * the same site package again, and a package that renames the core (same tag), keep them;
--   * a settings snapshot from an older addon (no stamps) or with older stamps never reverts what an
--     officer set here; it only fills a key nobody ever set;
--   * outside the raid Accounts reads the guild's pool, whose settings are the guild's: the core's stay
--     where they are, and come back with the core;
--   * a site switch of the core to its elenco's pool shows the elenco's settings, and switching back shows
--     the core's own again: nothing is overwritten;
--   * `/gos points info` lists each pool with its saved mode and settings, `*` on what an officer set.
--
--   luajit -e 'ADDON="."' tools/points-config-keep.lua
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

local printed, sent, handlers, GROUP, NOW = {}, {}, {}, {}, 1790000000
local INSTANCE = { "Karazhan", "raid", 3, "", 10, 0, false, 532 }
local function load(game)
  printed, sent, handlers, GROUP, NOW = {}, {}, {}, {}, 1790000000
  DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
  function CreateFrame()
    local f = {}
    function f:RegisterEvent() end
    function f:UnregisterEvent() end
    function f:SetScript() end
    function f:Hide() end
    function f:Show() end
    return f
  end
  function hooksecurefunc() end
  C_InstanceEncounter = { IsEncounterInProgress = function() return false end }
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
    function UnitFullName() return "Lead", "Er" end
    C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
  else
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
    function UnitName() return "Leader" end
  end
  function GetRealmName() return "Firemaw" end
  function GetTime() return 1 end
  function GetServerTime() return NOW end
  time = os.time
  function IsInGuild() return true end
  function GetGuildInfo() return "Nucleo BR", "Rank", 1 end
  function GetNumGuildMembers() return 0 end
  function GetGuildRosterInfo() end
  function IsInRaid() return true end
  function GetInstanceInfo() return unpack(INSTANCE) end
  function GetNumGroupMembers() return #GROUP end
  function UnitExists(u) return u == "player" or GROUP[tonumber(u:match("%d+") or "")] ~= nil end
  function UnitIsConnected() return true end
  function UnitClass() return "Mage", "MAGE" end
  function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
  C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end,
              NewTimer = function() return { Cancel = function() end } end }
  Enum = { SendAddonMessageResult = {} }
  StaticPopupDialogs = {}
  LibStub = setmetatable({ NewLibrary = function() return {} end, GetLibrary = function() return {} end },
                         { __call = function() return {} end })
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  GuildOS.db = { settings = { companion = true, officerMaxRank = 1 }, members = {}, altLinks = {}, cores = {},
                 raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" },
                 points = { mode = "dkp", config = {}, standings = {}, log = {}, appliedOps = {}, appliedCount = 0 } }
  dofile(ADDON .. "/Modules/CoreManager.lua")
  dofile(ADDON .. "/Modules/RaidTracker.lua")
  dofile(ADDON .. "/Modules/Points.lua")
  GuildOS.SyncService = {
    On = function(_, domain, fn) handlers[domain] = fn end,
    Publish = function(_, domain, act, data) sent[#sent + 1] = { domain = domain, act = act, data = data } end,
    NextRevision = function() return 1 end,
  }
  GuildOS.IsOfficerByName = function() return true end
  local RT = GuildOS.RaidTracker
  RT.currentGroupTag = ""
  RT.CheckPlayerConsumes = function() return false end
  RT.BroadcastRaidData = function() end
  GuildOS.Compat.IsPlayer = function(u) return u == "player" end
  GuildOS.Compat.UnitIdentity = function(u) return GROUP[tonumber(u:match("%d+") or "")], nil, "MAGE" end
  GuildOS.Compat.PlayerName = function() return game == "forever" and "Lead Er" or "Leader" end
  GuildOS.LootMaster = { LoadCfg = function() end }
  GuildOS.CoreManager:Initialize()
  GuildOS.Points:Initialize()
  return GuildOS.CoreManager, RT, GuildOS.Points
end

local function people(names, slot)
  local out = {}
  for _, n in ipairs(names) do out[#out + 1] = { key = n .. "-Firemaw", name = n, class = "MAGE", slot = slot or "rdps" } end
  return out
end
local function names(prefix, from, to)
  local out = {}
  for i = from, to do out[#out + 1] = prefix .. i end
  return out
end
local function package(cores) return { guild = "Nucleo BR", realm = "Firemaw", unlinked = 0, at = NOW, cores = cores } end

local A = names("Aa", 1, 20)
local function raid40(over)
  over = over or {}
  return { tag = "raid40", name = over.name or "Raid 40", size = 20, members = people(A), parent = over.parent, pool = over.pool }
end

for _, game in ipairs({ "anniversary", "forever" }) do
  local function G(what) return game .. ": " .. what end
  local CM, RT, P = load(game)
  GuildOS.IsOfficer = function() return true end
  CM:ImportFromSite(package({ raid40() }))
  check(GuildOS.db.cores["Raid 40"] and GuildOS.db.cores["Raid 40"].discordTag == "raid40", G("the site core is here"))
  P:SetConfigKey("bossAward", 10, "")
  P:SetMode("epgp", "Raid 40")
  P:SetConfigKey("bossAward", 100, "Raid 40")
  P:SetConfigKey("baseGP", 100, "Raid 40")
  P:SetConfigKey("itemCost", 50, "Raid 40")
  local function kept(name, what)
    local pool = CM:GetPointsDB(name)
    check(pool and pool.mode == "epgp" and pool.config.bossAward == 100 and pool.config.baseGP == 100
      and pool.config.itemCost == 50, G(what))
  end
  kept("Raid 40", "the officer's EPGP settings sit on the core's pool")
  check(CM:GetPointsDB("").config.bossAward == 10 and CM:GetPointsDB("").mode == "dkp", G("the guild's pool keeps its own"))

  -- An addon update: the saved data loads again and both modules start over it.
  CM:Initialize()
  P:Initialize()
  kept("Raid 40", "an addon reload keeps the core's mode and settings")

  -- The site again: the same package, then the core renamed on the site (same tag).
  CM:ImportFromSite(package({ raid40() }))
  kept("Raid 40", "the same site package again keeps them")
  NOW = NOW + 60
  CM:ImportFromSite(package({ raid40({ name = "Raid Main" }) }), NOW)
  check(GuildOS.db.cores["Raid 40"] == nil and GuildOS.db.cores["Raid Main"], G("the site's rename renames the core"))
  kept("Raid Main", "and the settings go with it")

  -- Another officer's settings: an addon without stamps, and one whose edits are older than ours.
  local pool = CM:GetPointsDB("Raid Main")
  local seeded = pool.config.decayPct
  P:MergeConfig(pool, { bossAward = 25, baseGP = 0, itemCost = 0, decayPct = 7 }, nil, "dkp")
  kept("Raid Main", "a snapshot from an older addon never reverts what an officer set here")
  check(seeded == 0 and pool.config.decayPct == 7, G("it only fills a key nobody ever set here"))
  P:MergeConfig(pool, { bossAward = 25, baseGP = 0 }, { bossAward = 1, baseGP = 1, mode = 1 }, "dkp")
  kept("Raid Main", "nor does one with older edits")
  P:MergeConfig(pool, { bossAward = 30 }, { bossAward = NOW + 3600 }, nil)
  check(pool.config.bossAward == 30, G("a newer edit of a key wins, that key only"))
  P:SetConfigKey("bossAward", 100, "Raid Main")

  -- Outside the raid Accounts reads the guild's pool: the core's settings stay where they are.
  RT.currentGroupTag = ""
  P.scope = nil
  check(P:GetDB() == GuildOS.db.points and P:GetDB().config.bossAward == 10, G("with no raid core the guild's pool is the one read"))
  kept("Raid Main", "and the core's pool is untouched")

  -- The site points the core at an elenco's pool, then back to its own.
  NOW = NOW + 60
  CM:ImportFromSite(package({ { tag = "big", name = "Big", size = 20, members = people(A) },
    raid40({ name = "Raid Main", parent = "big", pool = "parent" }) }), NOW)
  check(CM:PoolOwner("Raid Main") == "Big" and P:GetDBForCore("Raid Main") == CM:GetPointsDB("Big"),
    G("a core on its elenco's pool reads the elenco's settings"))
  check(GuildOS.db.cores["Raid Main"].points.config.bossAward == 100, G("while its own stay in its table"))
  NOW = NOW + 60
  CM:ImportFromSite(package({ { tag = "big", name = "Big", size = 20, members = people(A) },
    raid40({ name = "Raid Main", parent = "big", pool = "own" }) }), NOW)
  check(CM:PoolOwner("Raid Main") == "Raid Main", G("back on its own pool"))
  kept("Raid Main", "its settings are there again")

  -- /gos points info
  local lines = P:InfoLines()
  local all = table.concat(lines, "\n")
  check(lines[1]:find("Accounts opens on the guild", 1, true), G("info says which pool Accounts opens on"))
  check(all:find("The guild: saved dkp, in force dkp", 1, true) and all:find("bossAward=10*", 1, true),
    G("info lists the guild's pool, `*` on what an officer set"))
  check(all:find("Core Raid Main (site raid40): saved epgp*, in force epgp", 1, true)
    and all:find("baseGP=100* bossAward=100*", 1, true) and all:find("itemCost=50*", 1, true),
    G("and each core's, with its site tag and saved mode"))
  check(all:find("Core Big (site big): saved dkp", 1, true) and not all:find("Big (site big): no pool", 1, true),
    G("an elenco with a pool is listed too"))
  local before = GuildOS.db.cores["Raid Main"].points.configAt.bossAward
  P:InfoLines()
  check(GuildOS.db.cores["Raid Main"].points.configAt.bossAward == before, G("info writes no stamp"))
  NOW = NOW + 60
  CM:ImportFromSite(package({ { tag = "big", name = "Big", size = 20, members = people(A) },
    raid40({ name = "Raid Main", parent = "big", pool = "parent" }) }), NOW)
  check(table.concat(P:InfoLines(), "\n"):find("Core Raid Main (site raid40): points in Big's pool", 1, true),
    G("info says when a core's points go to its elenco's pool"))
end

print(string.format("points-config-keep: %d checks passed", checks))
