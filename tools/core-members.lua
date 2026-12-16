-- The cores an officer made in the game reach the members (guildos #642), run against the real Core, Compat,
-- Utils and CoreManager under a stubbed client.
--
--   * an officer's login backfill and each create, rename, delete, size or roster edit send its whole list of
--     game cores (`gameList`), one send for a burst; never a Discord core, never a copy of another officer's;
--   * a member takes it as a read-only copy marked with the officer; a core that officer no longer sends goes,
--     unless the member had it before (only unmarked then);
--   * never a Discord core, never another officer's copy; an officer ignores the list (#293, #170);
--   * from a non-officer, or bad data, nothing changes.
--
--   luajit -e 'ADDON="."' tools/core-members.lua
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

local FIXTURE = io.open(ADDON .. "/tools/cores-fixture.txt", "rb"):read("*a")

local printed, sent, handlers, GROUP = {}, {}, {}, {}
local RANK, NOW = 1, 1790000000
local function load(game)
  printed, sent, handlers, GROUP, RANK, NOW = {}, {}, {}, {}, 1, 1790000000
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
  function GetGuildInfo() return "Nucleo BR", "Rank", RANK end
  function GetNumGuildMembers() return 0 end
  function GetGuildRosterInfo() end
  function IsInRaid() return true end
  function GetInstanceInfo() return "Molten Core", "raid", 9, "", 40, 0, false, 409 end
  function GetNumGroupMembers() return #GROUP end
  function UnitExists(u) return u == "player" or GROUP[tonumber(u:match("%d+") or "")] ~= nil end
  function UnitIsConnected() return true end
  function UnitClass() return "Mage", "MAGE" end
  function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
  C_Timer = { After = function() end,
              NewTicker = function() return { Cancel = function() end } end,
              NewTimer = function() return { Cancel = function() end } end }
  Enum = { SendAddonMessageResult = {} }
  StaticPopupDialogs = {}
  local registry = {}
  LibStub = setmetatable({
    NewLibrary = function(_, name) registry[name] = registry[name] or {}; return registry[name] end,
    GetLibrary = function(_, name) return registry[name] end,
    minor = 1,
  }, { __call = function(_, name) return registry[name] end })
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  GuildOS.db = { settings = { companion = true, officerMaxRank = 1 }, members = {}, altLinks = {}, cores = {},
                 raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
  dofile(ADDON .. "/Libs/LibDeflate.lua")
  dofile(ADDON .. "/Modules/CompanionExport.lua")
  dofile(ADDON .. "/Modules/CompanionImport.lua")
  dofile(ADDON .. "/Modules/CoreManager.lua")
  dofile(ADDON .. "/Modules/RaidTracker.lua")
  dofile(ADDON .. "/Modules/Points.lua")
  GuildOS.SyncService = {
    On = function(_, domain, fn) handlers[domain] = fn end,
    Publish = function(_, domain, act, data) sent[#sent + 1] = { domain = domain, act = act, data = data } end,
  }
  GuildOS.IsOfficerByName = function(_, who) return who ~= "Member-Firemaw" end
  local RT = GuildOS.RaidTracker
  RT.currentGroupTag = ""
  RT.CheckPlayerConsumes = function() return false end
  RT.BroadcastRaidData = function() end
  GuildOS.Compat.IsPlayer = function(u) return u == "player" end
  GuildOS.Compat.UnitIdentity = function(u)
    return GROUP[tonumber(u:match("%d+") or "")], nil, "MAGE"
  end
  GuildOSInbox, GuildOSInboxAck = nil, nil
  return GuildOS.CoreManager, RT
end
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function published(act)
  local out = {}
  for _, s in ipairs(sent) do if s.domain == "core.roster" and s.act == act then out[#out + 1] = s end end
  return out
end


local function published(act)
  local out = {}
  for _, s in ipairs(sent) do if s.domain == "core.roster" and s.act == act then out[#out + 1] = s end end
  return out
end
local timers = {}
local function flush()
  local t = timers
  timers = {}
  for _, fn in ipairs(t) do fn() end
end

for _, game in ipairs({ "anniversary", "forever" }) do
  local function G(what) return game .. ": " .. what end
  local function boot()
    local CM = load(game)
    timers = {}
    GuildOS.Compat.After = function(_, fn) timers[#timers + 1] = fn end
    CM:Initialize()
    return CM
  end
  local K = function(name) return GuildOS:LocalMemberKey(name .. "-Firemaw") end

  -- ── The officer: creates, edits, renames, deletes ───────────────────
  local CM = boot()
  CM:Create("10 man")
  CM:Create("Bench")
  check(#published("gameList") == 0 and #timers == 1, G("a burst of creates waits for one send"))
  flush()
  local lists = published("gameList")
  check(#lists == 1 and #lists[1].data.cores == 2, G("one list with both cores"))
  check(lists[1].data.cores[1].name == "10 man" and lists[1].data.cores[2].name == "Bench", G("by name"))
  sent = {}
  CM:AddToRoster(K("Ana"), { name = "Ana", class = "PRIEST", role = "healer", note = "x" }, "10 man")
  flush()
  lists = published("gameList")
  local ana = lists[1] and lists[1].data.cores[1].members[K("Ana")]
  check(#published("update") == 1 and ana and ana.role == "healer" and ana.class == "PRIEST", G("a roster edit sends the list too"))
  sent = {}
  CM:Rename("Bench", "Bench/Flex")
  flush()
  lists = published("gameList")
  check(#lists == 1 and lists[1].data.cores[1].name == "10 man" and lists[1].data.cores[2].name == "Bench/Flex",
    G("a rename sends the list under the new name"))
  sent = {}
  CM:Delete("Bench/Flex")
  flush()
  lists = published("gameList")
  check(#lists == 1 and #lists[1].data.cores == 1, G("a delete sends the list without it"))
  -- The login backfill sends it too, at most once a gap.
  sent = {}
  CM:BackfillDiscord()
  check(#published("gameList") == 1, G("the login backfill sends the game cores"))
  -- Every game core deleted: an empty list still goes at the next login's answer, so a member drops its copies.
  CM:Delete("10 man")
  flush()
  sent, GuildOS.State.coreBackfillAt = {}, nil
  CM:BackfillDiscord()
  lists = published("gameList")
  check(#lists == 1 and #lists[1].data.cores == 0, G("an officer who had game cores sends even an empty list"))
  -- One who never had any sends nothing.
  CM = boot()
  sent = {}
  CM:BackfillDiscord()
  check(#published("gameList") == 0, G("an officer who never had a game core sends no list"))
  -- Never as a member.
  sent, RANK = {}, 5
  CM:Create("Mine")
  flush()
  CM:SendGameCores()
  check(#published("gameList") == 0, G("a member sends no list"))

  -- ── A member receives ─────────────────────────────────────────────────
  CM = boot()
  RANK = 5
  GuildOS.db.cores["Own"] = { name = "Own", members = { [K("Rui")] = { name = "Rui" } } }
  local handler = handlers["core.roster"]
  local list = { cores = {
    { name = "10 man", size = 10, members = { [K("Ana")] = { name = "Ana", class = "PRIEST", role = "healer", status = "bench", junk = {} } } },
    { name = "Own", members = {} },
    { name = "|cffff0000bad\n", members = {} },
    { name = "NoMembers" },
  } }
  handler({ act = "gameList", data = list }, "Lead-Firemaw")
  local c10 = GuildOS.db.cores["10 man"]
  check(c10 and c10.mirrorMade and c10.mirrorOf == GuildOS:SenderKey("Lead-Firemaw"), G("a member makes the core, marked as the officer's"))
  local a = c10.members[K("Ana")]
  check(a and a.role == "healer" and a.status == "bench" and a.junk == nil, G("with its people, only the known fields"))
  check(CM:GetRaidSize("10 man") == 10, G("and its size"))
  check(GuildOS.db.cores["Own"].mirrorOf and not GuildOS.db.cores["Own"].mirrorMade, G("a core the member had is only marked"))
  check(GuildOS.db.cores["|cffff0000bad\n"] == nil and GuildOS.db.cores["NoMembers"] == nil, G("a bad name or no members makes none"))
  -- Another officer's list leaves the first one's copies alone.
  handler({ act = "gameList", data = { cores = { { name = "Sexta", members = {} } } } }, "Other-Firemaw")
  check(GuildOS.db.cores["10 man"] and GuildOS.db.cores["Sexta"], G("another officer's list adds, removes nothing of the first"))
  -- The first officer deleted "10 man" and no longer has "Own".
  GuildOS.db.raidTracker.currentGroupTag = "10 man"
  handler({ act = "gameList", data = { cores = {} } }, "Lead-Firemaw")
  check(GuildOS.db.cores["10 man"] == nil, G("a copy that officer no longer sends goes"))
  check(GuildOS.db.raidTracker.currentGroupTag == "", G("and no longer names the raid's core"))
  check(GuildOS.db.cores["Own"] and GuildOS.db.cores["Own"].mirrorOf == nil, G("a core the member had stays, unmarked"))
  check(GuildOS.db.cores["Sexta"], G("the other officer's copy stays"))
  -- From a non-officer: nothing.
  handler({ act = "gameList", data = { cores = { { name = "Fake", members = {} } } } }, "Member-Firemaw")
  check(GuildOS.db.cores["Fake"] == nil, G("a non-officer's list is ignored"))
  handler({ act = "gameList", data = "x" }, "Lead-Firemaw")
  handler({ act = "gameList", data = { cores = "x" } }, "Lead-Firemaw")
  check(GuildOS.db.cores["Sexta"], G("bad data changes nothing"))
  -- A copy is never sent again, if this member is promoted later.
  RANK = 1
  check(#CM:GameCoresList() == 1 and CM:GameCoresList()[1].name == "Own", G("a copy of another officer's is never sent on"))

  -- ── An officer ignores the list ───────────────────────────────────────
  CM = boot()
  RANK = 1
  handlers["core.roster"]({ act = "gameList", data = { cores = { { name = "Theirs", members = {} } } } }, "Lead-Firemaw")
  check(GuildOS.db.cores["Theirs"] == nil, G("an officer keeps its own cores (#293)"))

  -- ── A Discord core is never touched ───────────────────────────────────
  CM = load(game)
  timers = {}
  GuildOS.Compat.After = function(_, fn) timers[#timers + 1] = fn end
  GuildOSInbox = { FIXTURE }
  CM:Initialize()
  flush()
  check(CM:IsFromDiscord("Núcleo Alfa"), G("the fixture's Discord core"))
  sent = {}
  CM:SendGameCores()
  local only = published("gameList")[1].data.cores
  for _, c in ipairs(only) do check(c.name ~= "Núcleo Alfa", G("a Discord core is never in the list")) end
  local before = GuildOS.db.cores["Núcleo Alfa"].members
  RANK = 5
  handlers["core.roster"]({ act = "gameList", data = { cores = { { name = "Núcleo Alfa", members = {} } } } }, "Lead-Firemaw")
  check(GuildOS.db.cores["Núcleo Alfa"].members == before and GuildOS.db.cores["Núcleo Alfa"].mirrorOf == nil,
    G("a member's Discord core is never overwritten"))
end

print(string.format("core-members: %d checks passed", checks))
