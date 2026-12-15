-- The spec and the role of every hybrid class on the classic clients (issue #576), run against the
-- real Core/Compat.lua, Core/Utils.lua, Modules/SpecChecker.lua, Modules/CoreManager.lua and
-- Modules/RaidTools.lua under a stubbed Anniversary client, then a WoW: Forever one.
--
-- The talent reading was right and nobody seated by it: a classic spec record named no role, so the
-- core started an Elemental shaman as the class's own healer, and the raid groups compared the
-- member's spec table to a string, so an Enhancement shaman stood with the casters. Each class below
-- spends its points the way a raider of that spec does, from the talent API itself, and the role and
-- the group follow the tree with most points.
--
--   luajit -e 'ADDON="."' tools/hybrid-spec.lua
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

-- ── The talent tabs: points per tab, spread over the tab's talents ───────
-- Each tab has 20 talents of up to 5 ranks; `spent[tab]` points fill them in order, as a build does.
local CLASS, spent = "SHAMAN", { 0, 0, 0 }
local function useTabs()
  function GetNumTalentTabs() return 3 end
  function GetNumTalents() return 20 end
  function GetTalentInfo(tab, index)
    local left = spent[tab] - (index - 1) * 5
    local rank = math.max(0, math.min(5, left))
    return "Talent " .. tab .. "." .. index, "icon", math.ceil(index / 4), (index - 1) % 4 + 1, rank, 5
  end
end

local function load(game)
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
  function hooksecurefunc() end
  WOW_PROJECT_MAINLINE, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 1, 5
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "71037", "", 16001 end
    WOW_PROJECT_ID = 99
  else
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_ID = 5
  end
  function GetServerTime() return 1791000000 end
  function GetRealmName() return "Dreamscythe" end
  function GetNormalizedRealmName() return "Dreamscythe" end
  function UnitName() return "Testchar" end
  function UnitFullName() return "Testchar", "Dreamscythe" end
  function UnitClass() return CLASS, CLASS end
  C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
  Enum = { SendAddonMessageResult = {} }
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  dofile(ADDON .. "/Modules/SpecChecker.lua")
  dofile(ADDON .. "/Modules/CoreManager.lua")
  dofile(ADDON .. "/Modules/RaidTools.lua")
  GuildOS.db = { members = {}, cores = {} }
  useTabs()
  return GuildOS.SpecChecker, GuildOS.CoreManager, GuildOS.RaidTools
end

-- Raid builds, by points per tab in the client's tab order (the tree with most points is the spec).
local BUILDS = {
  { "SHAMAN",  { 41, 20, 0 },  "Elemental",    "rdps",   "caster" },
  { "SHAMAN",  { 0, 41, 20 },  "Enhancement",  "mdps",   "melee" },
  { "SHAMAN",  { 0, 20, 41 },  "Restoration",  "healer", "healer" },
  { "SHAMAN",  { 30, 0, 31 },  "Restoration",  "healer", "healer" },   -- a hybrid: one point decides
  { "DRUID",   { 41, 0, 20 },  "Balance",      "rdps",   "caster" },
  { "DRUID",   { 0, 41, 20 },  "Feral Combat", "mdps",   "melee" },
  { "DRUID",   { 11, 0, 50 },  "Restoration",  "healer", "healer" },
  { "PALADIN", { 41, 20, 0 },  "Holy",         "healer", "healer" },
  { "PALADIN", { 0, 41, 20 },  "Protection",   "tank",   "tank" },
  { "PALADIN", { 0, 20, 41 },  "Retribution",  "mdps",   "melee" },
  { "PRIEST",  { 41, 20, 0 },  "Discipline",   "healer", "healer" },
  { "PRIEST",  { 20, 41, 0 },  "Holy",         "healer", "healer" },
  { "PRIEST",  { 13, 0, 48 },  "Shadow",       "rdps",   "caster" },
  { "WARRIOR", { 41, 20, 0 },  "Arms",         "mdps",   "melee" },
  { "WARRIOR", { 20, 41, 0 },  "Fury",         "mdps",   "melee" },
  { "WARRIOR", { 0, 20, 41 },  "Protection",   "tank",   "tank" },
}

-- The raid groups cluster by the role a sign-up carries (TANK, HEALER) and otherwise by class and spec.
local SIGNED = { tank = "TANK", healer = "HEALER" }

for _, game in ipairs({ "anniversary", "forever" }) do
  local SpecChecker, CM, RT = load(game)
  for _, b in ipairs(BUILDS) do
    local cls, points, tree, role, cluster = b[1], b[2], b[3], b[4], b[5]
    CLASS, spent = cls, points
    local where = game .. " " .. cls .. " " .. table.concat(points, "/")
    GuildOS.db.members = {}
    local spec
    if game == "anniversary" then
      spec = SpecChecker:CollectOwnSpec()
    else
      -- Forever has no tabs: the trait tree is read elsewhere (tools/forever-spec.lua); its record has
      -- the same shape, so the same record is stored for the role checks.
      spec = SpecChecker:BuildSpecRecord(points, { "Tree 1", "Tree 2", "Tree 3" })
      spec.tree = tree
    end
    check(spec and spec.tree == tree, where .. ": the tree with most points is " .. tree .. " (got " .. tostring(spec and spec.tree) .. ")")
    check(spec.points[1] == points[1] and spec.points[2] == points[2] and spec.points[3] == points[3],
      where .. ": the points per tree are the build's")
    local key = "Testchar-Dreamscythe"
    GuildOS.db.members[key] = { class = cls, spec = spec }
    check(CM:TreeRole(cls, spec) == role, where .. ": " .. tree .. " plays " .. role .. " (got " .. tostring(CM:TreeRole(cls, spec)) .. ")")
    check(CM:DefaultRole(cls, key) == role, where .. ": the core starts them as " .. role)
    check(CM:RoleFor(cls, nil, key) == role, where .. ": a sign-up with no pick carries " .. role)
    local got = RT.Cluster({ class = cls, key = key, role = SIGNED[role] })
    check(got == cluster, where .. ": the raid groups put them with the " .. cluster .. " (got " .. tostring(got) .. ")")
  end

  -- The Feral druid is a bear or a cat: the member's declared roles say which.
  CLASS = "DRUID"
  local feral = SpecChecker:BuildSpecRecord({ 0, 41, 20 }, { "Balance", "Feral Combat", "Restoration" })
  check(CM:TreeRole("DRUID", feral, { "TANK" }) == "tank", game .. ": a feral who declared tank is a tank")
  check(CM:TreeRole("DRUID", feral, { TANK = true }) == "tank", game .. ": a set of roles reads the same")
  check(CM:TreeRole("DRUID", feral, { "MELEE" }) == "mdps", game .. ": a feral who did not is a cat")
  GuildOS.db.members["Bear-Dreamscythe"] = { class = "DRUID", spec = feral, prefRoles = { "TANK", "MELEE" } }
  check(CM:DefaultRole("DRUID", "Bear-Dreamscythe") == "tank", game .. ": the core starts the bear as a tank")

  -- A picked role the class can play is kept; one it cannot is replaced by the tree's.
  GuildOS.db.members["Ele-Dreamscythe"] = { class = "SHAMAN", spec = SpecChecker:BuildSpecRecord({ 41, 20, 0 }, { "Elemental", "Enhancement", "Restoration" }) }
  check(CM:RoleFor("SHAMAN", "healer", "Ele-Dreamscythe") == "healer", game .. ": a pick the class can play is the person's")
  check(CM:RoleFor("SHAMAN", "tank", "Ele-Dreamscythe") == "rdps", game .. ": a pick the class cannot play takes the tree's role")

  -- Nothing read: the class's own, as before.
  check(CM:DefaultRole("SHAMAN", "Nobody-Dreamscythe") == CM.CLASS_DEFAULT_ROLE.SHAMAN, game .. ": no spec is the class's role")
  GuildOS.db.members["Zero-Dreamscythe"] = { class = "SHAMAN", spec = { tree = "Elemental", points = { 0, 0, 0 } } }
  check(CM:DefaultRole("SHAMAN", "Zero-Dreamscythe") == CM.CLASS_DEFAULT_ROLE.SHAMAN, game .. ": no point spent is the class's role")
  -- A record with only its tree index (an older reading) still says the tree.
  check(CM:TreeRole("SHAMAN", { tree = "Enhancement", treeIndex = 2 }) == "mdps", game .. ": the tree index stands in for the points")
  -- A retail record is SpecRole's, never read as a classic tree.
  check(CM:TreeRole("SHAMAN", { specID = 262, tree = "Elemental", role = "DAMAGER" }) == nil, game .. ": a retail record is not a tree")
  -- A caller may still hand the raid groups a tree name.
  check(RT.Cluster({ class = "SHAMAN", spec = "Enhancement" }) == "melee", game .. ": a tree name still reads")
  check(RT.Cluster({ class = "SHAMAN", spec = { tree = "Enhancement" } }) == "melee", game .. ": and so does a spec table")
end

print(("hybrid-spec: %d checks passed"):format(checks))
