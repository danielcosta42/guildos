-- A Discord core's role targets (web #911), run against the real Core, Compat, Utils and CoreManager
-- under a stubbed client.
--
-- The site may send `targets = { tank, healer, dps }` beside a core's `size` in the GOSCORE1: whole
-- numbers from 0 that add up to the size, dps being melee and ranged together. Taken whole or not at
-- all: anything else, or nothing, and the core plans with its size's own (RAID_TARGETS).
--
--   luajit -e 'ADDON="."' tools/core-targets.lua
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

local sent, handlers = {}, {}
local function load(game)
  sent, handlers = {}, {}
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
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
  function GetServerTime() return 1790000000 end
  time = os.time
  function IsInGuild() return true end
  function GetGuildInfo() return "Nucleo BR", "Rank", 1 end
  function GetNumGuildMembers() return 0 end
  function GetGuildRosterInfo() end
  function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
  C_Timer = { After = function() end,
              NewTicker = function() return { Cancel = function() end } end,
              NewTimer = function() return { Cancel = function() end } end }
  Enum = { SendAddonMessageResult = {} }
  StaticPopupDialogs = {}
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  GuildOS.db = { settings = { companion = true, officerMaxRank = 1 }, members = {}, altLinks = {}, cores = {},
                 raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
  dofile(ADDON .. "/Modules/CoreManager.lua")
  GuildOS.SyncService = {
    On = function(_, domain, fn) handlers[domain] = fn end,
    Publish = function(_, domain, act, data) sent[#sent + 1] = { domain = domain, act = act, data = data } end,
  }
  GuildOS.IsOfficerByName = function() return true end
  return GuildOS.CoreManager
end

local function core(size, targets)
  return { tag = "alfa", name = "Alfa", size = size, targets = targets,
           members = { { key = "Ana-Firemaw", name = "Ana", class = "PRIEST", slot = "healer" } } }
end
local function import(CM, size, targets)
  return CM:ImportFromSite({ guild = "Nucleo BR", unlinked = 0, cores = { core(size, targets) } })
end
local function same(t, T, H, M, R) return t.tank == T and t.healer == H and t.mdps == M and t.rdps == R end

-- ── What a core entry's targets are worth, alone ────────────────────────
local CM = load("anniversary")
local Of = CM.RoleTargetsOf
local got = Of(core(25, { tank = 3, healer = 5, dps = 17 }))
check(got and got.tank == 3 and got.healer == 5 and got.dps == 17, "valid targets are taken")
check(Of(core(25, nil)) == nil, "absent: none")
check(Of(core(25, { tank = 3, healer = 5 })) == nil, "partial (dps missing): none, never the two that are there")
check(Of(core(25, { tank = 3, healer = 5, dps = 16 })) == nil, "a sum other than the size: none")
check(Of(core(25, { tank = -1, healer = 6, dps = 20 })) == nil, "a negative: none, though the sum is the size")
check(Of(core(25, { tank = 2.5, healer = 5.5, dps = 17 })) == nil, "a number that is not whole: none, though the sum is the size")
check(Of(core(25, { tank = "3", healer = 5, dps = 17 })) == nil, "a number as a string: none")
check(Of(core(25, { tank = 0/0, healer = 5, dps = 17 })) == nil and Of(core(25, { tank = 1/0, healer = 5, dps = 17 })) == nil,
  "NaN or infinity: none")
check(Of(core(25, "3,5,17")) == nil and Of(core(nil, { tank = 3, healer = 5, dps = 17 })) == nil,
  "targets that are not a table, or no size to add up to: none")
check(Of(core(25, { tank = 0, healer = 0, dps = 25 })) ~= nil, "zero is a whole number from 0")

for _, game in ipairs({ "anniversary", "forever" }) do
  local function G(what) return game .. ": " .. what end
  local size = game == "forever" and 20 or 25
  local base = CM.RAID_TARGETS[size]

  -- ── Through the import ─────────────────────────────────────────────────
  CM = load(game)
  local default = CM:RaidTargets(size)
  import(CM, size, nil)
  check(CM:RaidTargets("Alfa") == default, G("absent: the size's own targets"))
  check(GuildOS.db.cores.Alfa.roleTargets == false, G("and the site's none is kept as false, not as never heard"))

  -- 3 tanks, 5 healers and the rest dps, split melee/ranged as the size's own split theirs.
  local dps = size - 8
  import(CM, size, { tank = 3, healer = 5, dps = dps })
  local t = CM:RaidTargets("Alfa")
  local mdps = math.floor(dps * base.mdps / (base.mdps + base.rdps) + 0.5)
  check(same(t, 3, 5, mdps, dps - mdps), G("valid: the core's own targets, dps split as the size splits it"))
  check(CM:RaidTargets("Alfa") == t, G("read once: the same table again, no new one a call"))
  check(t.tank + t.healer + t.mdps + t.rdps == size, G("and they add up to the size"))
  check(CM:RaidTargets(size) == default, G("a size alone still reads its own targets"))
  local open = CM:OpenSlots("Alfa")
  check(open.tank == 3 and open.healer == 4, G("the open slots count from the core's targets"))

  for what, bad in pairs({
    partial = { tank = 3, healer = 5 },
    ["wrong sum"] = { tank = 3, healer = 5, dps = dps + 1 },
    negative = { tank = -1, healer = 9, dps = dps },
    ["non-integer"] = { tank = 2.5, healer = 5.5, dps = dps },
    ["string number"] = { tank = "3", healer = 5, dps = dps },
  }) do
    import(CM, size, { tank = 3, healer = 5, dps = dps })
    import(CM, size, bad)
    check(CM:RaidTargets("Alfa") == default and GuildOS.db.cores.Alfa.roleTargets == false,
      G(what .. ": ignored whole, the size's own, the previous targets gone"))
  end
  import(CM, size, { tank = 3, healer = 5, dps = dps })
  import(CM, size, { tank = 4, healer = 5, dps = dps - 1 })
  check(CM:RaidTargets("Alfa").tank == 4, G("new targets from the site are read again, not the ones read before"))
  import(CM, size, nil)
  check(CM:RaidTargets("Alfa") == default, G("dropped by the site: the size's own again"))

  -- ── A corrupt saved roleTargets plans with the size's own, never an error ──
  for what, bad in pairs({
    ["a field missing"] = { tank = 3, healer = 5 },
    ["a string"] = { tank = "3", healer = 5, dps = dps },
    ["a negative"] = { tank = -1, healer = 9, dps = dps },
    ["a wrong sum"] = { tank = 3, healer = 5, dps = dps + 1 },
    ["no table"] = "3,5,17",
    ["true"] = true,
  }) do
    GuildOS.db.cores.Alfa.roleTargets = bad
    local okT, got = pcall(CM.RaidTargets, CM, "Alfa")
    check(okT and got == default, G("corrupt saved targets (" .. what .. "): the size's own"))
  end

  -- ── To the other officers, and back to the officers' own ───────────────
  import(CM, size, { tank = 3, healer = 5, dps = dps })
  GuildOS.State.discordCores = import(CM, size, { tank = 3, healer = 5, dps = dps })
  sent = {}
  CM:SendDiscordChanges()
  local d = sent[1] and sent[1].data
  check(d and d.targets and d.targets.tank == 3 and d.targets.dps == dps, G("the targets go with the core's list"))
  CM:BackfillDiscord()
  check(sent[2] and sent[2].data.targets and sent[2].data.targets.healer == 5, G("and with the list sent again (#318)"))

  local fresh = load(game)
  fresh:InitSync()
  handlers["core.roster"]({ act = "discordList", data = d }, "Officer-Firemaw")
  check(same(fresh:RaidTargets("Alfa"), 3, 5, mdps, dps - mdps), G("another officer's client takes them"))
  local older = {}
  for k, v in pairs(d) do older[k] = v end
  older.targets = nil
  handlers["core.roster"]({ act = "discordList", data = older }, "Officer-Firemaw")
  check(same(fresh:RaidTargets("Alfa"), 3, 5, mdps, dps - mdps), G("a list from a client from before says nothing of them: kept"))
  older.targets = false
  handlers["core.roster"]({ act = "discordList", data = older }, "Officer-Firemaw")
  check(fresh:RaidTargets("Alfa") == fresh:RaidTargets(size), G("false: none, the size's own"))
  older.targets = { tank = 3, healer = 5 }
  handlers["core.roster"]({ act = "discordList", data = older }, "Officer-Firemaw")
  check(fresh:RaidTargets("Alfa") == fresh:RaidTargets(size), G("partial from another officer: checked as the site's, none"))

  -- The blocker: officer B imported the package before #911 (nothing heard of targets) and re-sends it
  -- at the same `at` after updating; officer A, who has the site's targets, keeps them.
  local AT = 1789000000
  local B = load(game)
  B:ImportFromSite({ guild = "Nucleo BR", unlinked = 0, cores = { core(size, { tank = 3, healer = 5, dps = dps }) } }, AT)
  GuildOS.db.cores.Alfa.roleTargets = nil   -- as a client from before #911 left it
  sent = {}
  B:BackfillDiscord()
  local fromB = sent[1] and sent[1].data
  check(fromB and fromB.at == AT and fromB.targets == nil, G("a client that never heard of targets sends none, not false"))
  local A = load(game)
  A:InitSync()
  A:ImportFromSite({ guild = "Nucleo BR", unlinked = 0, cores = { core(size, { tank = 3, healer = 5, dps = dps }) } }, AT)
  handlers["core.roster"]({ act = "discordList", data = fromB }, "Officer-Firemaw")
  check(same(A:RaidTargets("Alfa"), 3, 5, mdps, dps - mdps), G("re-sent at the same time, it leaves the targets as they are"))
  fromB.targets = false   -- what 70219f3 sent: the same list at the same time does land, and cleared them
  handlers["core.roster"]({ act = "discordList", data = fromB }, "Officer-Firemaw")
  check(A:RaidTargets("Alfa") == A:RaidTargets(size), G("(a list at the same time is applied: false would have cleared them)"))

  -- An officer's link moves the tag, and the targets ride with it (moveTag).
  CM = load(game)
  import(CM, size, { tank = 3, healer = 5, dps = dps })
  GuildOS.db.coreLink = nil
  CM:Create("Outro")
  GuildOS.db.cores.Outro.raidSize = size
  check(CM:LinkDiscord("Outro", "alfa"), G("an officer links another core to the tag"))
  check(same(CM:RaidTargets("Outro"), 3, 5, mdps, dps - mdps) and GuildOS.db.cores.Alfa.roleTargets == nil,
    G("the targets go with the tag to the linked core"))
  -- A list that says nothing of targets, landing on another core than the one holding the tag: they ride too.
  CM:SyncDiscordCore("Alfa", {}, size, "alfa", nil, nil, nil)
  check(same(CM:RaidTargets("Alfa"), 3, 5, mdps, dps - mdps), G("a list silent on targets keeps them across a name change"))
  CM:SyncDiscordCore("Outro", {}, size, "alfa", nil, nil, false)
  check(CM:RaidTargets("Outro") == CM:RaidTargets(size), G("unless the site said none"))

  CM = load(game)
  import(CM, size, { tank = 3, healer = 5, dps = dps })
  CM:ImportFromSite({ guild = "Nucleo BR", unlinked = 0, cores = {} })
  check(GuildOS.db.cores.Alfa.roleTargets == nil and CM:RaidTargets("Alfa") == CM:RaidTargets(size),
    G("a core given back to the officers plans with its size's own"))
end

-- ── A size this game lacks: the targets are the site's 25's, not this game's 20 ──
CM = load("forever")
import(CM, 25, { tank = 3, healer = 6, dps = 16 })
check(CM:GetRaidSize("Alfa") == 20 and CM:RaidTargets("Alfa") == CM:RaidTargets(20),
  "Forever: targets for a 25 read as the 20's own, never 25 people on a 20")

print(("core-targets: %d checks passed"):format(checks))
