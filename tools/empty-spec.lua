-- A talent reading with no point spent names no tree (issue #651), run against the real Core/Compat.lua,
-- Core/Data.lua, Core/Utils.lua, Modules/SpecChecker.lua, Modules/CoreManager.lua and
-- Modules/DataCollector.lua under a stubbed WoW: Forever client, then an Anniversary one.
--
-- An Enhancement shaman on Forever read 0 points and Elemental, so the core seated them as ranged:
-- a record of { 0, 0, 0 } (or a lone { 0 }) still said tree 1, the core's role fell back to its
-- treeIndex, and nothing ever replaced it. The trait tree also counted ranksPurchased only.
--
--   luajit -e 'ADDON="."' tools/empty-spec.lua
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

-- Shaman bands as on Forever 1.60 (tools/forever-spec.lua): Elemental 1020–2820, Enhancement
-- 5020–6820, Restoration 9080–10880. Four nodes a band are enough for the layout.
local TREE = {
  [1] = 1020, [2] = 1620, [3] = 2220, [4] = 2820,
  [5] = 5020, [6] = 5620, [7] = 6220, [8] = 6820,
  [9] = 9080, [10] = 9680, [11] = 10280, [12] = 10880,
}
local ranks, field = {}, "currentRank"
local function useTraits()
  C_ClassTalents = { GetActiveConfigID = function() return 7 end }
  C_Traits = {
    GetConfigInfo = function(id) return { ID = id, treeIDs = { 1082 } } end,
    GetTreeNodes = function()
      local ids = {}
      for id in pairs(TREE) do ids[#ids + 1] = id end
      return ids
    end,
    GetNodeInfo = function(_, id) return { ID = id, posX = TREE[id], [field] = ranks[id] or 0 } end,
  }
end

local function load(game)
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
  function hooksecurefunc() end
  WOW_PROJECT_MAINLINE, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 1, 5
  C_ClassTalents, C_Traits = nil, nil
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "71037", "", 16001 end
    WOW_PROJECT_ID = 99
    GetNumTalentTabs, GetNumTalents, GetTalentInfo = nil, nil, nil
    useTraits()
  else
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_ID = 5
    function GetNumTalentTabs() return 3 end
    function GetNumTalents() return 5 end
    function GetTalentInfo(tab, i) return "T" .. tab .. i, "icon", i, 1, ranks[tab * 10 + i] or 0, 5 end
  end
  function GetServerTime() return 1791000000 end
  time = function() return 1791000000 end
  function GetRealmName() return "Classic Beta PvE 2" end
  function UnitName() return "Arxos" end
  function UnitFullName() return "Arxos", "Costa" end
  function UnitClass() return "Shaman", "SHAMAN" end
  tinsert = table.insert
  C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
  Enum = { SendAddonMessageResult = {} }
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "2.99.0",
              SelfTest = { Register = function() end } }
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Data.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  dofile(ADDON .. "/Modules/SpecChecker.lua")
  dofile(ADDON .. "/Modules/CoreManager.lua")
  dofile(ADDON .. "/Modules/DataCollector.lua")
  GuildOS.db = { members = {}, cores = {} }
  GuildOS.RefreshRosterUI = function() end
  return GuildOS.SpecChecker, GuildOS.CoreManager, GuildOS.DataCollector
end

local EMPTY = { tree = "Elemental", treeIndex = 1, points = { 0, 0, 0 }, names = { "Elemental", "Enhancement", "Restoration" } }
local LONE = { tree = "Elemental", treeIndex = 1, points = { 0 }, names = { "Elemental" } }
local ENH = { tree = "Enhancement", treeIndex = 2, points = { 0, 31, 5 }, names = { "Elemental", "Enhancement", "Restoration" } }

-- ── WoW: Forever ────────────────────────────────────────────────────────
local SC, CM, DC = load("forever")

-- The empty record names nothing.
check(SC.IsEmptyReading(EMPTY) and SC.IsEmptyReading(LONE), "0/0/0 and a lone 0 are empty readings")
check(not SC.IsEmptyReading(ENH), "a spec with points is not empty")
check(not SC.IsEmptyReading({ specID = 263, tree = "Enhancement" }), "a retail record is never empty")
check(SC:SpecName(EMPTY) == nil, "an empty reading has no name")
check(CM:TreeRole("SHAMAN", EMPTY) == nil, "an empty reading has no role, not ranged")
check(CM:TreeRole("SHAMAN", LONE) == nil, "a lone 0 has no role")
check(CM:TreeRole("SHAMAN", ENH) == "mdps", "Enhancement is melee")
check(CM:TreeRole("SHAMAN", { tree = "Enhancement", treeIndex = 2 }) == "mdps", "a record with no points still goes by its treeIndex")

-- The trait tree counts currentRank, the field the talent export reads.
field = "currentRank"
ranks = { [5] = 5, [6] = 5, [7] = 3, [9] = 2 }
local spec, why = SC:CollectOwnSpec()
check(spec and spec.tree == "Enhancement", "a Forever shaman with the middle band read by currentRank is Enhancement, got " .. tostring(spec and spec.tree or why))
check(spec.points[1] == 0 and spec.points[2] == 13 and spec.points[3] == 2, "the points land per band")
field = "ranksPurchased"
spec = SC:CollectOwnSpec()
check(spec and spec.tree == "Enhancement", "ranksPurchased still reads too")

-- An empty kept record is dropped by the next collect, even when the tree reads nothing.
function UnitLevel() return 60 end
function UnitRace() return "Orc", "Orc" end
function UnitSex() return 2 end
DC.CollectStats = function() return {} end
function GetInventoryItemLink() return nil end
local own = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName(), GetRealmName())
GuildOS.db.members[own] = { spec = EMPTY }
ranks = {}
local mine = DC:CollectMyData()
check(mine.spec == nil, "no point read: the kept Elemental 0/0/0 is dropped, not broadcast")
GuildOS.db.members[own].spec = LONE
C_ClassTalents.GetActiveConfigID = function() return nil end   -- the tree not loaded yet
mine = DC:CollectMyData()
check(mine.spec == nil, "an empty kept record goes even while the tree has not loaded")
GuildOS.db.members[own].spec = ENH
mine = DC:CollectMyData()
check(mine.spec == ENH, "a real kept spec stays while the tree has not loaded")
C_ClassTalents.GetActiveConfigID = function() return 7 end
ranks = { [5] = 5, [6] = 5 }
mine = DC:CollectMyData()
check(mine.spec and mine.spec.tree == "Enhancement", "the next reading replaces it")

-- A guildmate's empty spec, sent or kept, is dropped on receipt.
local mate = "Other-Classic Beta PvE 2"
GuildOS.db.members[mate] = { name = "Other", class = "SHAMAN", spec = ENH, lastUpdate = 1 }
DC:StoreReceivedData(mate, { name = "Other", class = "SHAMAN", spec = EMPTY, lastUpdate = 2 })
check(GuildOS.db.members[mate].spec == nil, "a received 0/0/0 is not kept as Elemental")
GuildOS.db.members[mate].spec = LONE
DC:StoreReceivedData(mate, { name = "Other", class = "SHAMAN", lastUpdate = 3 })
check(GuildOS.db.members[mate].spec == nil, "a stale empty record goes on the member's next broadcast")
DC:StoreReceivedData(mate, { name = "Other", class = "SHAMAN", spec = ENH, lastUpdate = 4 })
check(GuildOS.db.members[mate].spec == ENH, "a real spec is kept")

-- ── TBC Anniversary ─────────────────────────────────────────────────────
SC = load("anniversary")
ranks = {}
spec, why = SC:CollectOwnSpec()
check(spec == nil and why == "no-points", "empty tabs are no spec, not Elemental (got " .. tostring(spec and spec.tree or why) .. ")")
ranks = { [21] = 5, [22] = 5 }
spec = SC:CollectOwnSpec()
check(spec and spec.tree == "Enhancement", "tab points read as before")

print(("empty-spec: %d checks passed"):format(checks))
