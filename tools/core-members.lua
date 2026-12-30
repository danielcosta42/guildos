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
  -- The Discord's cores go through the paced queue, one envelope at a time (#752), and at once when it has no room.
  do
    local SS, queued = GuildOS.SyncService, {}
    for i = 1, 3 do
      GuildOS.db.cores["Dc" .. i] = { name = "Dc" .. i, members = {}, discordTag = "tag" .. i }
    end
    SS.PublishPaced = function(_, dom, act, data) queued[#queued + 1] = dom .. " " .. act .. " " .. data.coreName; return true end
    sent, GuildOS.State.coreBackfillAt = {}, nil
    CM:BackfillDiscord()
    check(#queued == 3 and queued[1] == "core.roster discordList Dc1" and #published("discordList") == 0,
      G("the backfill queues the Discord's cores"))
    SS.PublishPaced = function() return false end
    sent, GuildOS.State.coreBackfillAt = {}, nil
    CM:BackfillDiscord()
    check(#published("discordList") == 3, G("with no room in the queue they go at once"))
    SS.PublishPaced = nil
    for i = 1, 3 do GuildOS.db.cores["Dc" .. i] = nil end
  end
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
    { name = "Own", members = { [K("Bia")] = { name = "Bia" } } },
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


-- ── An incomplete copy never empties a core (#741) ──────────────────────
for _, game in ipairs({ "anniversary", "forever" }) do
  local function G(what) return game .. ": " .. what end
  local K = function(name) return GuildOS:LocalMemberKey(name .. "-Firemaw") end
  local CM
  local function boot(rank, db)
    CM = load(game)
    timers = {}
    GuildOS.Compat.After = function(_, fn) timers[#timers + 1] = fn end
    RANK = rank
    for k, v in pairs(db or {}) do GuildOS.db[k] = v end
    CM:Initialize()
    return CM
  end
  local function people(n)
    local m = {}
    for i = 1, n do m[K("P" .. string.rep("a", i))] = { name = "P" .. i, class = "MAGE", role = "rdps" } end
    return m
  end
  local function trial() return GuildOS.db.cores.Trial end
  local function on() return count(trial().members) end
  local function hear(act, data, who) handlers["core.roster"]({ act = act, data = data }, who or "Second-Firemaw") end
  local function gameList(members, who, made)
    hear("gameList", { cores = { { name = "Trial", members = members, made = made } } }, who)
  end
  local function creator()
    boot(1)
    CM:Create("Trial")
    trial().members = people(50)
    flush()
  end

  -- A core this client made only because something named it is not told as the core's roster.
  boot(1)
  CM:GetPointsDB("Trial")
  check(trial().onDemand and #CM:GameCoresList() == 0, G("a core made on demand goes in no list"))
  sent = {}
  CM:AddToRoster(K("New"), { name = "New", class = "MAGE" }, "Trial")
  local edit = published("update")[1].data
  check(edit.members == nil and edit.part and edit.put[K("New")], G("an edit on it sends the change, not a roster"))
  flush()
  check(#CM:GameCoresList() == 0, G("and it still goes in no list"))
  local whole = people(50)
  hear("update", { coreName = "Trial", members = whole, put = { [K("Pa")] = whole[K("Pa")] }, gone = {} })
  check(on() == 51 and not trial().onDemand, G("the creator's next edit brings the rest"))

  -- The creator hears that edit, and one from a client from before.
  creator()
  hear("update", edit)
  check(on() == 51, G("another officer's add keeps the 50"))
  hear("update", { coreName = "Trial", members = { [K("Old")] = { name = "Old" } } })
  check(on() == 52, G("a roster from an older client only adds"))
  hear("update", { coreName = "Trial", members = people(3), put = {}, gone = { K("New") } })
  check(on() == 51 and not trial().members[K("New")], G("a removal takes off that one"))
  -- Its own edits say what changed.
  sent = {}
  CM:SetMemberRole(K("Pa"), "healer", "Trial")
  CM:RemoveMember(K("Paa"), "Trial")
  CM:BroadcastRoster("Trial", { K("Paa") })
  local ups = published("update")
  check(ups[1].data.put[K("Pa")].role == "healer" and #ups[1].data.gone == 0, G("a role goes as a change"))
  check(ups[2].data.gone[1] == K("Paa") and next(ups[2].data.put) == nil and count(ups[2].data.members) == 50,
    G("a removal names who left, with the roster for an older client"))

  -- The creator on a character below officer.
  creator()
  RANK = 5
  gameList({})
  gameList(people(2))
  RANK = 1
  check(on() == 50 and #CM:GameCoresList() == 1, G("an officer's own core is not a copy on their alt"))
  -- One made by an older version (no `made`), and one 2.17.0 marked as a copy.
  boot(5, { gameCoresSent = true, cores = { Trial = { name = "Trial", members = people(50), mirrorOf = "X" } } })
  check(not trial().mirrorOf, G("a core marked as a copy by 2.17.0 is the officer's again"))
  gameList({})
  check(on() == 50, G("nor is one made before"))

  -- A member's copy.
  boot(5)
  gameList(people(50), "Lead-Firemaw")
  gameList({})
  gameList(people(3))
  check(on() == 50 and trial().mirrorOf == GuildOS:SenderKey("Lead-Firemaw"), G("a second officer's list leaves it"))
  gameList(people(40), "Lead-Firemaw")
  check(on() == 40, G("its officer's list updates it"))
  gameList(people(30), "Creator-Firemaw", true)
  check(on() == 30, G("the creator's takes over"))
  gameList(people(45), "Lead-Firemaw")
  check(on() == 30, G("and is not taken back"))
  GuildOS.db.altLinks = { [GuildOS:SenderKey("Alt-Firemaw")] = GuildOS:SenderKey("Creator-Firemaw") }
  gameList(people(31), "Alt-Firemaw", true)
  check(on() == 31, G("the creator's alt updates it"))
  GuildOS.IsOfficerByName = function(_, who) return who == "Second-Firemaw" end
  gameList({})
  check(on() == 31, G("nobody never replaces somebody"))
  gameList(people(5))
  check(on() == 5, G("the officer left: another's list takes over"))
  boot(5, { cores = { Trial = { name = "Trial", members = people(50) } } })
  gameList({})
  check(on() == 50 and not trial().mirrorOf, G("nor on a core that came from no list"))
  gameList(people(3))
  check(on() == 50 and not trial().mirrorOf, G("nor does a list with less than half its people"))
  gameList(people(48))
  check(on() == 48 and trial().mirrorOf, G("a list with most of them does"))
  boot(5, { cores = { Trial = { name = "Trial", members = people(50) } } })
  gameList(people(3), "Creator-Firemaw", true)
  check(on() == 3, G("and the creator's whatever its size"))
  boot(5)
  gameList({}, "Lead-Firemaw")
  gameList(people(5))
  check(on() == 5, G("an empty copy is replaced"))
end

print(string.format("core-members: %d checks passed", checks))
