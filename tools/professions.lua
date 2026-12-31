-- Professions on WoW: Forever (issue #31), run against the real Core/Core.lua, Core/Compat.lua,
-- Core/Utils.lua, Modules/Professions.lua, Modules/ProfSync.lua and DataCollector's hooks, under a
-- stubbed Forever client, a fixture catalog and a fake SyncService bus.
--
--   luajit -e 'ADDON="."' tools/professions.lua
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

-- ── The client: WoW: Forever ────────────────────────────────────────────
local NOW = 1790500000
local timers, seq = {}, 0
C_Timer = {
  After = function(delay, fn)
    seq = seq + 1
    timers[#timers + 1] = { at = NOW + (delay or 0), seq = seq, fn = fn }
  end,
  NewTicker = function() return {} end,
}
-- Runs every pending timer in due order, moving the clock to each one's time.
local function runTimers()
  local guard = 0
  while #timers > 0 do
    guard = guard + 1
    assert(guard < 1000, "timer loop")
    table.sort(timers, function(a, b) return a.at < b.at or (a.at == b.at and a.seq < b.seq) end)
    local t = table.remove(timers, 1)
    if t.at > NOW then NOW = t.at end
    t.fn()
  end
end
function GetBuildInfo() return "1.60.1", "70009", "", 16001 end
WOW_PROJECT_ID = 1
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
SlashCmdList = {}
local frames = {}
function CreateFrame()
  local f = { events = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:SetScript(_, fn) self.onEvent = fn end
  frames[#frames + 1] = f
  return f
end
local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.onEvent then f.onEvent(f, event, ...) end
  end
  -- The roster pass's parts run a frame each after it (GuildOS:RosterStage): run now, as the frames after would.
  if event == "GUILD_ROSTER_UPDATE" and GuildOS.FlushRosterStage then GuildOS:FlushRosterStage() end
end
function GetServerTime() return NOW end
function time() return NOW end
-- Each read is a minute after the last, so no roster update here is held as part of a burst
-- (GuildOS:Coalesce, issue #324; tools/coalesce.lua tests the holding).
local clock = 0
function GetTime() clock = clock + 60; return clock end
function IsInGuild() return true end
function hooksecurefunc() end
function debugstack() return "" end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function GetRealmName() return "Classic Beta PvE 2" end
function GetNormalizedRealmName() return "ClassicBetaPvE2" end
function UnitName(u) if u == "player" then return "Ana" end end
function UnitFullName(u) if u == "player" then return "Ana", "Silva" end end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }

-- The player's professions: GetProfessions() slots, GetProfessionInfo rows, known spells.
local SLOTS, PROFS, KNOWN = {}, {}, {}
function GetProfessions() return SLOTS[1], SLOTS[2], SLOTS[3], SLOTS[4], SLOTS[5] end
function GetProfessionInfo(i)
  local p = PROFS[i]
  if p then return p[1], 0, p[2], p[3], 0, 0, p[4], 0, -1, 0, p[1] end
end
function IsPlayerSpell(id) return KNOWN[id] == true end
C_Spell = { GetSpellInfo = function(id) return { name = "Spell " .. id } end }

-- The profession window: nil when closed.
local WINDOW
C_TradeSkillUI = {
  IsDataSourceChanging = function() return false end,
  IsTradeSkillLinked = function() return WINDOW and WINDOW.linked or false end,
  IsTradeSkillGuild = function() return false end,
  IsTradeSkillGuildMember = function() return false end,
  GetBaseProfessionInfo = function() return { professionID = WINDOW and WINDOW.line or 0 } end,
  GetAllRecipeIDs = function() return WINDOW and WINDOW.all or {} end,
  GetTradeSkillLineForRecipe = function() return 2946, "Mining", 186 end,
  GetRecipeInfo = function(id)
    for _, x in ipairs(WINDOW and WINDOW.learned or {}) do
      if x == id then return { learned = true } end
    end
    return { learned = false }
  end,
}

-- The guild: roster names and the Communities roster's profession fields.
local ROSTER = { "Ana Silva", "Bob", "Cid", "Dee" }
local OFFLINE, CLASS = {}, {}
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i)
  local n = ROSTER[i]
  if n then return n, "Member", 3, 20, "Mage", "", "", "", not OFFLINE[n], 0, CLASS[n] or "MAGE" end
end
local CLUB = {}
C_Club = {
  GetGuildClubId = function() return 7 end,
  GetClubMembers = function()
    local t = {}
    for i in ipairs(CLUB) do t[i] = i end
    return t
  end,
  GetMemberInfo = function(_, i) return CLUB[i] end,
}

local registry = {}
LibStub = setmetatable({
  NewLibrary = function(_, name) registry[name] = registry[name] or {}; return registry[name] end,
  GetLibrary = function(_, name) return registry[name] end,
  minor = 1,
}, { __call = function(_, name) registry[name] = registry[name] or {}; return registry[name] end })
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }

dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
-- The officer chat read (#464) waits a minute on a timer of its own, and runTimers moves the clock to it:
-- not this file's subject (tools/officer-chat-detect.lua tests it).
GuildOS.ScheduleOfficerDetection = function() end
dofile(ADDON .. "/Libs/LibDeflate.lua")
local Compat = GuildOS.Compat
-- The db login resolved is this guild's, unless a check says otherwise (issue #203).
local ON_GUILD_DB = true
function GuildOS:IsOnGuildDB() return ON_GUILD_DB end

-- ── 1. Compat ───────────────────────────────────────────────────────────
check(not GuildOS.Client.isAnniversary, "the stub is a Forever client")
SLOTS = { 1, nil, 2 }
check(select("#", Compat.GetProfessions()) == 5 and select(3, Compat.GetProfessions()) == 2,
      "GetProfessions passes every slot through, nils included")
PROFS[1] = { "Mineração", 21, 75, 186 }
check(select(7, Compat.GetProfessionInfo(1)) == 186 and select(3, Compat.GetProfessionInfo(1)) == 21,
      "GetProfessionInfo passes rank and skill line through")
KNOWN[2657] = true
check(Compat.IsPlayerSpell(2657) == true and Compat.IsPlayerSpell(1) == false, "IsPlayerSpell is a boolean")
check(Compat.TradeSkillLearned() == nil, "no window, no learned list")
WINDOW = { line = 186, all = { 2657, 3304 }, learned = { 2657 } }
local line, learned = Compat.TradeSkillLearned()
check(line == 186 and #learned == 1 and learned[1] == 2657, "the own window gives its line and learned IDs")
WINDOW.linked = true
check(Compat.TradeSkillLearned() == nil, "a linked (someone else's) window is ignored")
WINDOW = nil
CLUB = { { name = "Bob", profession1ID = 186, profession2ID = 0 },
         { name = "Cid", profession1ID = 164, profession2ID = 185 } }
local club = Compat.GuildMemberProfessions()
check(#club == 2 and club[1].name == "Bob" and #club[1].lines == 1 and #club[2].lines == 2,
      "the Communities roster gives each member's profession lines, zeros dropped")
issecretvalue = function(v) return v == "Cid" end
check(#Compat.GuildMemberProfessions() == 1, "a member whose fields are secret is skipped")
issecretvalue = nil
local saved = GetProfessions
GetProfessions = nil
check(select("#", Compat.GetProfessions()) == 0, "no API, nothing")
GetProfessions = saved
CLUB, SLOTS, PROFS, KNOWN = {}, {}, {}, {}

-- ── Fixture catalog and a fake SyncService bus ──────────────────────────
GuildOS.ProfCatalog = {
  build = "fixture",
  F = { line = 1, yellow = 2, grey = 3, out = 4, outCount = 5, enchant = 6, reqSkill = 7, spec = 8, focus = 9,
        src = 10, recipeItem = 11, category = 12, reagents = 13 },
  professions = { [186] = { child = 2946, primary = true, en = "Mining" },
                  [164] = { child = 2938, primary = true, en = "Blacksmithing" },
                  [185] = { child = 2939, primary = false, en = "Cooking" } },
  specs = { [9788] = 164 },
  stations = {},
  byLine = { [186] = { 2657, 3304 }, [164] = { 2660, 9950 }, [185] = { 2538 } },
  recipes = {
    [2657] = { 186, 1, 25, 2840, 1, 0, 0, 0, 0, 3, 0, 0, { 2770, 1 } },
    [3304] = { 186, 65, 90, 3576, 1, 0, 0, 0, 0, 1, 0, 0, { 2771, 1 } },
    [2660] = { 164, 1, 15, 2862, 1, 0, 0, 0, 0, 1, 0, 0, { 2835, 1 } },
    [9950] = { 164, 210, 230, 7934, 1, 0, 210, 9788, 0, 2, 7978, 0, {} },
    [2538] = { 185, 1, 45, 2679, 1, 0, 0, 0, 0, 1, 0, 0, { 2672, 1 } },
  },
}
local sent = {}
GuildOS.SyncService = {
  handlers = {},
  On = function(self, dom, fn) self.handlers[dom] = fn end,
  Publish = function(_, dom, act, data, opts)
    sent[#sent + 1] = { dom = dom, act = act, data = data, target = opts and opts.target, at = NOW }
    return "id"
  end,
}
local function sentOf(act)
  local out = {}
  for _, m in ipairs(sent) do if m.act == act then out[#out + 1] = m end end
  return out
end
math.random = function(a) return a end
GuildOS.db = { members = {}, settings = {} }
dofile(ADDON .. "/Modules/Professions.lua")
local P = GuildOS.Professions
check(P ~= nil, "Professions exists on Forever")
-- The recipe tracker's readers (memoria.md): no per-member copy, the lists read through RecipesOf.
strlower = strlower or string.lower
dofile(ADDON .. "/Modules/RecipeTracker.lua")
local RTX = GuildOS.RecipeTracker
local function projected(key, prof)
  local out
  for _, sid, iid, name in RTX:RecipesOf(key, prof) do
    out = out or {}
    out[#out + 1] = { spellId = sid, itemId = iid, name = name }
  end
  return out
end
local ME = P.OwnKey()
check(ME == "Ana Silva-Classic Beta PvE 2", "my key is my whole name and the client's realm: " .. tostring(ME))

-- ── 2. Collection ───────────────────────────────────────────────────────
check(P.Hash({ 3, 1, 2 }) == P.Hash({ 1, 2, 3 }) and P.Hash({ 1 }, { 2 }) == P.Hash({ 1, 2 }),
      "the hash ignores order and where an ID sits")
check(P.IdList({ 3, 1, 3 }, 10)[1] == 1 and #P.IdList({ 3, 1, 3 }, 10) == 2, "IdList sorts and drops duplicates")
check(P.IdList({ "x" }, 10) == nil and P.IdList({ 1.5 }, 10) == nil and P.IdList({ 1, 2 }, 1) == nil
      and P.IdList("x", 10) == nil, "IdList refuses non-IDs and lists past the cap")
SLOTS = { 1, nil, 2, 3 }
PROFS[1] = { "Mineração", 21, 75, 186 }
PROFS[2] = { "Culinária", 1, 75, 185 }
PROFS[3] = { "Venenos", 10, 300, 40 }
KNOWN[2657], KNOWN[2538] = true, true
P:Initialize()
runTimers()
local rec = GuildOS.db.professions[ME]
check(rec and rec.src == "addon" and rec.profs[186].rank == 21 and rec.profs[186].max == 75,
      "rank and max come from GetProfessionInfo, keyed by skill line")
check(#rec.profs[186].recipes == 1 and rec.profs[186].recipes[1] == 2657 and rec.profs[186].n == 1
      and rec.profs[186].h == P.Hash({ 2657 }), "learned recipes come from IsPlayerSpell over the catalog")
check(rec.profs[185] and rec.profs[40] == nil, "a skill line the catalog does not list (Poisons) is ignored")
local legacy = P:LegacyList(ME)
check(#legacy == 2 and legacy[1].name == "Cooking" and legacy[2].name == "Mining" and legacy[2].rank == 21
      and legacy[2].maxRank == 75 and legacy[2].isPrimary == true and legacy[1].isPrimary == false,
      "the adapter writes DataCollector's shape, canonical English names")
local mine = projected(ME, "Mining")
check(mine and mine[1].spellId == 2657 and mine[1].itemId == 2840 and mine[1].name == nil and GuildOS.db.recipes == nil,
      "the recipe tracker reads the spell and its output item, no copy kept")
local idx = RTX:BuildRecipeIndex()
local found
for _, e in ipairs(idx) do if e.spellId == 2657 then found = e end end
check(found and found.name == "Spell 2657" and found.itemId == 2840 and found.profName == "Mining",
      "and names it with the client's spell name")
SLOTS[2], PROFS[4], KNOWN[9788], KNOWN[9950] = 4, { "Ferraria", 210, 300, 164 }, true, true
fire("SKILL_LINES_CHANGED")
runTimers()
rec = GuildOS.db.professions[ME]
check(rec.profs[164] and rec.profs[164].spec == 9788 and rec.profs[164].recipes[1] == 9950,
      "a specialization is read from the catalog's spells")
SLOTS[2] = nil
fire("LEARNED_SPELL_IN_SKILL_LINE")
runTimers()
check(GuildOS.db.professions[ME].profs[164] == nil and #P:LegacyList(ME) == 2,
      "a profession dropped disappears on the next scan")
KNOWN[3304] = true
fire("NEW_RECIPE_LEARNED", 3304)
runTimers()
rec = GuildOS.db.professions[ME]
check(#rec.profs[186].recipes == 2 and rec.profs[186].h == P.Hash({ 2657, 3304 }), "a new recipe is picked up")
check(P:Scan() == false, "a scan that finds nothing new changes nothing")
WINDOW = { line = 186, all = { 2657, 3304, 999001 }, learned = { 2657, 3304, 999001 } }
KNOWN[999001] = true
fire("TRADE_SKILL_LIST_UPDATE")
runTimers()
rec = GuildOS.db.professions[ME]
check(rec.profs[186].extra[1] == 999001 and rec.profs[186].n == 3
      and rec.profs[186].h == P.Hash({ 2657, 3304 }, { 999001 }),
      "the own window adds a learned recipe the catalog lacks as extra")
check(projected(ME, "Mining")[3].spellId == 999001, "an extra recipe reaches the recipe tracker too")
WINDOW = { line = 186, linked = true, all = { 888001 }, learned = { 888001 } }
fire("TRADE_SKILL_LIST_UPDATE")
runTimers()
check(#GuildOS.db.professions[ME].profs[186].extra == 1, "someone else's window adds nothing")
WINDOW = nil
check(P:Scan() == false, "an extra still known survives a scan")
GuildOS.ProfCatalog.recipes[999001] = { 186, 1, 2, 0, 0, 0, 0, 0, 0, 1, 0, 0, {} }
table.insert(GuildOS.ProfCatalog.byLine[186], 999001)
P:Scan()
rec = GuildOS.db.professions[ME]
check(#rec.profs[186].extra == 0 and rec.profs[186].recipes[3] == 999001 and #projected(ME, "Mining") == 3,
      "an extra the regenerated catalog lists becomes a plain recipe, listed once")
GuildOS.ProfCatalog.recipes[999001] = nil
table.remove(GuildOS.ProfCatalog.byLine[186])
KNOWN[999001] = nil
check(P:Scan() == true and #GuildOS.db.professions[ME].profs[186].extra == 0, "an extra no longer known is dropped")
KNOWN[777001] = true
fire("NEW_RECIPE_LEARNED", 777001)
check(#GuildOS.db.professions[ME].profs[186].extra == 0, "a learned recipe waits for the scan, so the stored hash stays true")
runTimers()
rec = GuildOS.db.professions[ME]
check(rec.profs[186].extra[1] == 777001 and rec.profs[186].h == P.Hash(rec.profs[186].recipes, rec.profs[186].extra),
      "a recipe the catalog lacks, learned with the window closed, is kept as extra on its line")
KNOWN[777001] = nil
P:Scan()

-- ── 3. Native records and queries ───────────────────────────────────────
CLUB = { { name = "Bob", profession1ID = 186, profession2ID = 333 }, { name = "Ana Silva", profession1ID = 164 } }
fire("GUILD_ROSTER_UPDATE")
runTimers()
local BOB = GuildOS:GetPlayerKey("Bob")
check(GuildOS.db.professions[BOB] and GuildOS.db.professions[BOB].src == "native"
      and GuildOS.db.professions[BOB].profs[186] and GuildOS.db.professions[BOB].profs[333] == nil,
      "a member without the addon gets the catalog's professions the roster names")
check(GuildOS.db.professions[ME].src == "addon" and GuildOS.db.professions[ME].profs[186],
      "a native record never replaces an addon one")
local bobLegacy = P:LegacyList(BOB)
check(#bobLegacy == 1 and bobLegacy[1].name == "Mining" and bobLegacy[1].rank == nil, "a native profession has no rank")
check(GuildOS.db.members[BOB] == nil, "a member without the addon gets no members row")
check(P.KeyFor("Bob") == BOB and P.KeyFor("Bob-Elsewhere") == GuildOS:GetPlayerKey("Bob", "Elsewhere"),
      "a key from a name follows the roster's rule: its suffix, else the client's realm")
CLUB[1].profession1ID = 164
local GONE = GuildOS:GetPlayerKey("Gone")
GuildOS.db.professions[GONE] = { src = "addon", ts = NOW, profs = { [186] = { rank = 300, max = 300, h = 1, n = 0,
  recipes = {}, extra = {} } } }
fire("GUILD_ROSTER_UPDATE")
runTimers()
check(GuildOS.db.professions[BOB].profs[186], "the roster is read at most once a minute")
NOW = NOW + 61
fire("GUILD_ROSTER_UPDATE")
runTimers()
check(GuildOS.db.professions[BOB].profs[164] and not GuildOS.db.professions[BOB].profs[186],
      "a minute later the change is read")
check(GuildOS.db.professions[GONE] == nil, "a member no longer on the roster loses the record")
local keepRoster = ROSTER
ROSTER = { "Bob", "Cid", "Dee" }
GuildOS:DropDeparted()
check(GuildOS.db.professions[ME] ~= nil, "the player's own record is never dropped, even missing from the roster")
ROSTER = keepRoster
check(P:KnowsRecipe(ME, 2657) and not P:KnowsRecipe(BOB, 2657), "KnowsRecipe")
check(#P:CraftersOf(2657) == 1 and P:CraftersOf(2657)[1] == ME and #P:CraftersOf(1) == 0, "CraftersOf")
check(#P:Members(186) == 1 and #P:Members(164) == 1, "Members by line")
local summary = P:OwnSummary()
check(summary[186].r == 21 and summary[186].h == GuildOS.db.professions[ME].profs[186].h and summary[186].n == 2,
      "the own summary carries rank, hash and count per line")
check(P:OwnLine(186).recipes[1] == 2657 and P:OwnLine(999) == nil, "OwnLine")

-- ── 4. Sync ─────────────────────────────────────────────────────────────
dofile(ADDON .. "/Modules/ProfSync.lua")
local S = GuildOS.ProfSync
sent = {}
S:Initialize()
runTimers()
check(#sentOf("sum") == 1 and #sentOf("ask") == 1 and sentOf("sum")[1].target == nil,
      "login publishes my summary and asks the guild for theirs")
check(sentOf("sum")[1].data.p[186].h == GuildOS.db.professions[ME].profs[186].h, "the summary is my own")
local function deliver(act, data, sender)
  GuildOS.SyncService.handlers.prof({ dom = "prof", act = act, data = data }, sender)
end
local h1 = P.Hash({ 2657 })
sent = {}
deliver("sum", { p = { [186] = { r = 50, m = 75, h = h1, n = 1 } } }, "Zed")
runTimers()
check(GuildOS.db.professions[GuildOS:GetPlayerKey("Zed")] == nil and #sent == 0, "a sender outside the guild is ignored")
deliver("sum", { p = { [186] = { r = 50, m = 75, h = h1, n = 1 } }, key = "Dee-Classic Beta PvE 2" }, "Bob")
check(GuildOS.db.professions[BOB].src == "addon" and GuildOS.db.professions[BOB].profs[186].rank == 50
      and GuildOS.db.professions[BOB].profs[186].recipes == nil, "a summary replaces the native record, list pending")
check(GuildOS.db.professions[GuildOS:GetPlayerKey("Dee")] == nil, "the key comes from the sender, not the payload")
runTimers()
local req = sentOf("req")
check(#req == 1 and req[1].target == "Bob" and req[1].data.l[1] == 186, "a new hash asks the sender for that list")
sent = {}
deliver("sum", { p = { [186] = { r = 51, m = 75, h = h1, n = 1 } } }, "Bob")
runTimers()
check(#sentOf("req") == 0, "the same hash is not asked for again at once")
NOW = NOW + 121
deliver("sum", { p = { [186] = { r = 51, m = 75, h = h1, n = 1 } } }, "Bob")
runTimers()
check(#sentOf("req") == 1, "a list that never came is asked for again after two minutes")
deliver("list", { l = 186, h = h1 + 1, r = { 2657 }, x = {} }, "Bob")
check(GuildOS.db.professions[BOB].profs[186].recipes == nil, "a list whose hash is not the summary's is refused")
deliver("list", { l = 186, h = h1, r = { 2660 }, x = {} }, "Bob")
check(GuildOS.db.professions[BOB].profs[186].recipes == nil, "a list that does not hash to its h is refused")
deliver("list", { l = 186, h = h1, r = { "x" }, x = {} }, "Bob")
deliver("list", { l = 186, h = h1, r = "x" }, "Bob")
deliver("list", "junk", "Bob")
check(GuildOS.db.professions[BOB].profs[186].recipes == nil, "malformed lists are dropped without raising")
deliver("list", { l = 186, h = h1, r = { 2657 }, x = {} }, "Bob")
check(GuildOS.db.professions[BOB].profs[186].recipes[1] == 2657 and P:KnowsRecipe(BOB, 2657)
      and #P:CraftersOf(2657) == 2, "a list matching the summary is stored and indexed")
check(projected(BOB, "Mining")[1].itemId == 2840, "and reaches the recipe tracker's readers")
check(P:ApplyList(BOB, 186, h1, { 2657 }, {}) == false, "a list already held is not applied twice")
local h2 = P.Hash({ 2657, 3304 })
sent = {}
deliver("sum", { p = { [186] = { r = 52, m = 75, h = h2, n = 2 } } }, "Bob")
check(GuildOS.db.professions[BOB].profs[186].recipes == nil and projected(BOB, "Mining")
      and #projected(BOB, "Mining") == 1
      and P:KnowsRecipe(BOB, 2657), "while a changed list is on its way the previous one still stands")
deliver("list", { l = 186, h = h2, r = { 2657, 3304 }, x = {} }, "Bob")
check(#projected(BOB, "Mining") == 2 and GuildOS.db.professions[BOB].profs[186].stale == nil,
      "the new list replaces it")
runTimers()
check(#sentOf("req") == 0, "a list that arrived meanwhile is not asked for")
local CID = GuildOS:GetPlayerKey("Cid")
GuildOS.db.professions[CID] = { src = "addon", ts = NOW, profs = { [185] = { rank = 5, max = 75, h = 1, n = 1,
  recipes = {}, extra = { 2538 } } } }
check(projected(CID, "Cooking")[1].itemId == 2679, "an extra this client's catalog knows keeps its output item")
GuildOS.db.professions[CID] = nil
local changedN, realChanged = 0, P.Changed
P.Changed = function(self, key) changedN = changedN + 1; return realChanged(self, key) end
deliver("sum", { p = { [186] = { r = 52, m = 75, h = h2, n = 2 } } }, "Bob")
check(changedN == 0, "a summary with nothing new rebuilds nothing")
P.Changed = realChanged
local before = GuildOS.db.professions[BOB].profs[186].rank
deliver("sum", { p = { [186] = { r = "x", m = 75, h = h1, n = 1 } } }, "Bob")
deliver("sum", { p = { [999] = { r = 1, m = 75, h = h1, n = 1 } } }, "Bob")
deliver("sum", { p = { ["186"] = { r = 1, m = 75, h = h1, n = 1 } } }, "Bob")
local eight = {}
for i = 1, 8 do eight[i] = { r = 1, m = 75, h = h1, n = 1 } end
deliver("sum", { p = eight }, "Bob")
check(GuildOS.db.professions[BOB].profs[186].rank == before, "a malformed summary changes nothing")
deliver("sum", { p = { [185] = { r = 5, m = 75, h = 1, n = 0 } } }, "Cid")
check(#GuildOS.db.professions[GuildOS:GetPlayerKey("Cid")].profs[185].recipes == 0, "a line with no recipes needs no list")
sent = {}
deliver("req", { l = { 186 } }, "Bob")
runTimers()
local lists = sentOf("list")
check(#lists == 1 and lists[1].target == "Bob" and lists[1].data.h == GuildOS.db.professions[ME].profs[186].h
      and #lists[1].data.r == 2, "one requester gets my list by whisper")
sent = {}
deliver("req", { l = { 186 } }, "Bob")
deliver("req", { l = { 186 } }, "Cid")
runTimers()
lists = sentOf("list")
check(#lists == 1 and lists[1].target == nil, "two requesters within the window get one guild answer")
sent = {}
deliver("req", { l = { 164 } }, "Bob")
deliver("req", { l = { 186 } }, "Zed")
deliver("req", { l = "x" }, "Bob")
runTimers()
check(#sentOf("list") == 0, "a line I do not have, a stranger, or junk gets no answer")
sent = {}
local asked = NOW
S:ScheduleSummary(100)
deliver("ask", {}, "Cid")
runTimers()
check(#sentOf("sum") == 2 and sentOf("sum")[1].at <= asked + 8, "an ask is answered at once, whatever change is pending")
sent = {}
local t0 = NOW
S:ScheduleSummary()
S:ScheduleSummary(20)
runTimers()
check(#sentOf("sum") == 1 and NOW >= t0 + 20, "changes in a row send one summary, once things are quiet")

-- ── 5. Integration points ───────────────────────────────────────────────
dofile(ADDON .. "/Modules/DataCollector.lua")
local DC = GuildOS.DataCollector
local own = DC:CollectProfessions()
check(type(own) == "table" and #own == 2 and own[2].name == "Mining", "CollectProfessions reads Professions on Forever")
GuildOS.db.members[ME], GuildOS.db.professions[ME], P.scanned = nil, nil, false
check(#DC:CollectProfessions() == 2, "and scans first when the login scan has not run, never empty")
GuildOS.db.myData = { name = "Ana Silva", realm = "Classic Beta PvE 2", lastUpdate = NOW }
check(projected(ME, "Mining") ~= nil and DC:GetBroadcastData().recipes == nil,
      "the member broadcast carries no recipes on Forever")
local reminded = false
GuildOS.ShowProfessionReminder = function() reminded = true end
GuildOS.db.myData.professions = { { name = "Blacksmithing", rank = 210, maxRank = 300, isPrimary = true } }
GuildOS:CheckProfessionFreshness()
check(not reminded, "the open-your-window reminder never shows on Forever")
CLUB = { { name = "Dee", profession1ID = 164 } }
NOW = NOW + 61
fire("GUILD_ROSTER_UPDATE")
local DEE = GuildOS:GetPlayerKey("Dee")
check(GuildOS.db.professions[DEE] and GuildOS.db.members[DEE] == nil, "Dee is known from the guild roster only")
GuildOS.RefreshRosterUI = function() end
DC:StoreReceivedData(DEE, { name = "Dee", class = "MAGE", lastUpdate = NOW, absent = { professions = true } })
local dee = GuildOS:GetMemberRecord("Dee")
check(GuildOS.db.members[DEE].professions == nil and dee.professions and dee.professions[1].name == "Blacksmithing",
      "a broadcast from a version that sends no professions does not hide the roster's")
-- Whoever leaves goes with it, on the roster update, with no button (issue #203).
local CID = GuildOS:GetPlayerKey("Cid")
GuildOS.db.recipeIds = { [GONE] = { Alchemy = { h = 1, 2329, 0 } } }   -- no professions record
GuildOS.db.firstSeen = { [DEE] = NOW, [CID] = NOW }
GuildOS.db.guildWishlists = { dee = { name = "Dee" }, cid = { name = "Cid" }, ["ana silva"] = { name = "Ana Silva" } }
GuildOS.db.officerNotes = { [DEE] = "kept" }
local PUG = GuildOS:GetPlayerKey("Pug")
GuildOS.db.members[PUG] = { name = "Pug", spec = { specID = 62 } }   -- inspected, never published
ROSTER = {}
fire("GUILD_ROSTER_UPDATE")
check(GuildOS.db.recipeIds[GONE] and GuildOS.db.members[DEE], "a roster that has not loaded drops nobody")
ROSTER = { "Ana Silva", "Cid" }
local count = GetNumGuildMembers
GetNumGuildMembers = function() return 3 end   -- a row the client did not answer
fire("GUILD_ROSTER_UPDATE")
check(GuildOS.db.recipeIds[GONE] and GuildOS.db.members[DEE], "a roster with a row missing drops nobody")
GetNumGuildMembers = count
ON_GUILD_DB = false
fire("GUILD_ROSTER_UPDATE")
check(GuildOS.db.recipeIds[GONE] and GuildOS.db.members[DEE], "another guild's db is never read against this roster")
ON_GUILD_DB = true
fire("GUILD_ROSTER_UPDATE")
check(GuildOS.db.professions[BOB] == nil and projected(BOB, "Mining") == nil and GuildOS.db.professions[ME],
      "a member who left loses the profession record and its projection")
check(GuildOS.db.recipeIds[GONE] == nil, "recipes with no profession record go too")
check(GuildOS.db.members[DEE] == nil and GuildOS.db.firstSeen[DEE] == nil and GuildOS.db.firstSeen[CID],
      "the member row and first-seen go, a guildmate's stay")
local wl = GuildOS.db.guildWishlists
check(wl.dee == nil and wl.cid and wl["ana silva"], "the wishlist goes, a guildmate's and the own stay")
check(GuildOS.db.officerNotes[DEE] == "kept", "what officers wrote stays")
check(GuildOS.db.members[PUG], "an inspected stranger's row is no guildmate's sheet, and stays")

table.insert(GuildOS.ProfCatalog.byLine[185], 1, 2657)   -- a recipe two professions learn
check(P:Scan() == true and #P:CraftersOf(2657) == 1, "a recipe two of my professions share lists me once")
table.remove(GuildOS.ProfCatalog.byLine[185], 1)

-- ── 8. Directory (issue #33) ────────────────────────────────────────────
dofile(ADDON .. "/Modules/ProfDirectory.lua")
local D = GuildOS.ProfDirectory
check(D ~= nil, "ProfDirectory exists on Forever")
ROSTER = { "Ana Silva", "Bob", "Cid", "Dee" }
OFFLINE, CLASS = { Cid = true }, { Bob = "WARRIOR" }
local BOBK, CIDK, DEEK = GuildOS:GetPlayerKey("Bob"), GuildOS:GetPlayerKey("Cid"), GuildOS:GetPlayerKey("Dee")
GuildOS.db.professions = {
  [ME] = { src = "addon", ts = NOW, profs = {
    [186] = { rank = 21, max = 75, h = P.Hash({ 2657, 3304 }), n = 2, recipes = { 2657, 3304 }, extra = {} },
    [185] = { rank = 1, max = 75, h = P.Hash({ 2538 }), n = 1, recipes = { 2538 }, extra = {} } } },
  [BOBK] = { src = "addon", ts = NOW, profs = {
    [164] = { rank = 210, max = 300, spec = 9788, h = P.Hash({ 9950 }), n = 1, recipes = { 9950 }, extra = {} } } },
  [CIDK] = { src = "native", ts = NOW, profs = { [164] = {} } },
  -- Rank 0 with the addon still comes before a member known from the roster only.
  [DEEK] = { src = "addon", ts = NOW, profs = { [164] = { rank = 0, max = 75, h = 1, n = 0, recipes = {}, extra = {} } } },
}
P.index = nil
local order = D.Lines()
check(#order == 3 and order[1] == 164 and order[2] == 186 and order[3] == 185,
      "lines: primaries by name, then secondaries")
check(D.DisplayName(186) == "Mining" and D.DisplayName(999) == "#999", "display names come from the locale")
local cov = D.Coverage(164)
check(cov.total == 2 and cov.covered == 1 and cov.crafters == 3, "coverage counts recipes someone knows and members")
check(D.Coverage(186).covered == 2 and D.Coverage(186).crafters == 1, "coverage of a line fully known")
local rows = D.RecipeRows(164, "all")
check(#rows == 2 and rows[1].id == 2660 and rows[2].id == 9950, "rows sort by the yellow rank")
check(rows[2].crafters[1] == BOBK and rows[2].spec == 9788 and rows[2].src == 2 and rows[2].recipeItem == 7978
      and rows[2].reqSkill == 210 and rows[2].out == 7934 and #rows[1].crafters == 0,
      "a row carries its crafters and the catalog's facts")
check(#D.RecipeRows(164, "gaps") == 1 and D.RecipeRows(164, "gaps")[1].id == 2660, "gaps: recipes nobody knows")
check(#D.RecipeRows(164, "guild") == 1 and D.RecipeRows(164, "guild")[1].id == 9950, "guild: recipes someone knows")
check(#D.RecipeRows(nil, "all") == 5, "no line: every recipe once")
table.insert(GuildOS.ProfCatalog.byLine[185], 1, 2657)   -- a recipe two professions learn
check(#D.RecipeRows(nil, "all") == 5, "a recipe on two lines is listed once")
local allCov = D.CoverageAll()
check(allCov.total == 5 and allCov.covered == 4, "All counts every recipe once: " .. allCov.covered .. "/" .. allCov.total)
GuildOS.db.professions[DEEK] = { src = "addon", ts = NOW, profs = { [185] = { rank = 50, max = 75, h = 1, n = 1,
  recipes = { 2657 }, extra = {} } } }
P.index = nil
local shared = D.CraftersForSpell(2657)
local byName = {}
for _, c in ipairs(shared) do byName[c.playerName] = c.profName end
check(byName["Ana Silva"] == "Mining" and byName["Dee"] == "Cooking",
      "a shared recipe names the profession each crafter knows it by")
table.remove(GuildOS.ProfCatalog.byLine[185], 1)
GuildOS.db.professions[DEEK] = { src = "addon", ts = NOW, profs = { [164] = { rank = 0, max = 75, h = 1, n = 0,
  recipes = {}, extra = {} } } }
P.index = nil
check(#D.RecipeRows(nil, "all", "SPELL 99") == 1 and D.RecipeRows(nil, "all", "spell 99")[1].id == 9950,
      "the search matches the localized name, case-insensitive")
check(#D.RecipeRows(nil, "all", "(") == 0 and #D.RecipeRows(nil, "all", "%") == 0, "the search is plain text")
local members = D.MemberRows(164)
check(#members == 3 and members[1].name == "Bob" and members[1].rank == 210 and members[1].spec == 9788
      and members[1].count == 1 and members[1].class == "WARRIOR" and members[1].online == true
      and members[2].name == "Dee" and members[3].name == "Cid" and members[3].native == true
      and members[3].online == false,
      "members: ranked first, native last, name/class/online from the roster")
check(#D.ItemRecipes(2840) == 1 and D.ItemRecipes(2840)[1] == 2657 and #D.ItemRecipes(1) == 0, "item to recipes")
local crafters = D.CraftersForItem(2840)
check(crafters and #crafters == 1 and crafters[1].playerName == "Ana Silva" and crafters[1].playerKey == ME
      and crafters[1].profName == "Mining" and crafters[1].class == "MAGE",
      "crafters for an item in the recipe tracker's shape")
check(D.CraftersForItem(2862) == nil and D.CraftersForItem(1) == nil, "nobody crafts it: nil")
check(D.CraftersForSpell(9950)[1].playerName == "Bob", "crafters for a spell")
local reagents = D.Reagents(2657)
check(#reagents == 1 and reagents[1].itemID == 2770 and reagents[1].count == 1 and #D.Reagents(9950) == 0,
      "reagents from the catalog")
dofile(ADDON .. "/Modules/RecipeTracker.lua")
check(GuildOS.RecipeTracker:GetCraftersForItem(2840)[1].playerName == "Ana Silva"
      and GuildOS.RecipeTracker:GetCraftersForSpell(9950)[1].playerName == "Bob",
      "the recipe tracker reads the directory on Forever")

-- ── 5b. Freelance Crafting is an NPC's service (issue #787) ─────────────
GuildOS.ProfCatalog.professions[3032] = { child = 0, primary = true, en = "Freelance Crafting", service = true }
local mine = GuildOS.db.professions[P.OwnKey()]
mine.profs[3032] = { rank = 1, max = 1, recipes = {}, extra = {}, n = 0, h = P.Hash({}, {}) }
local named
for _, p in ipairs(P:LegacyList(P.OwnKey())) do if p.name == "Freelance Crafting" then named = p end end
check(named and named.rank == 1 and named.isPrimary, "it is on the member's own professions")
check(P:OwnSummary()[3032] == nil and P:OwnSummary()[186] ~= nil, "ProfSync does not send it, and sends the rest")
for _, line in ipairs(D.Lines()) do check(line ~= 3032, "it is not one of the guild's crafts") end
mine.profs[3032] = nil
GuildOS.ProfCatalog.professions[3032] = nil

-- ── 6. The real catalog ─────────────────────────────────────────────────
local fixture = GuildOS.ProfCatalog
dofile(ADDON .. "/Data/ProfCatalogForever.lua")
local real = GuildOS.ProfCatalog
-- Patch day (issue #787): 1.60.2's cheaper camp recipes, only on a client that runs it.
local function braziers() local r = GuildOS.ProfCatalog.recipes[1277780]; return r[real.F.reagents][4] end
check(braziers() == 12, "1.60.1 reads its own Dark Iron Brazier: 12 Arcanite Bars")
GuildOS.Client.interface = 16002
dofile(ADDON .. "/Data/ProfCatalogForever.lua")
check(braziers() == 8, "1.60.2 reads its own: 8")
GuildOS.Client.interface = 16001
GuildOS.ProfCatalog = fixture
check(real.professions[3032].service and real.byLine[3032] == nil, "Freelance Crafting is named, with no recipe")
check(real ~= fixture and real.build:match("^1%.60%.") ~= nil, "the generated catalog loads: " .. tostring(real.build))
check(real.recipes[2657] and real.recipes[2657][real.F.line] == 186 and real.recipes[2657][real.F.out] == 2840,
      "Smelt Copper is a Mining recipe making Copper Bar")
local total = 0
for line, ids in pairs(real.byLine) do
  check(real.professions[line] ~= nil, "byLine " .. line .. " is a profession")
  for i, id in ipairs(ids) do
    total = total + 1
    check(real.recipes[id] ~= nil, "recipe " .. id .. " listed on " .. line .. " exists")
    check(i == 1 or ids[i - 1] < id, "byLine " .. line .. " is sorted")
  end
end
for id, r in pairs(real.recipes) do
  local listed = false
  for _, x in ipairs(real.byLine[r[real.F.line]] or {}) do if x == id then listed = true end end
  check(listed, "recipe " .. id .. " is listed on its own line")
end
check(total > 2000 and real.professions[2933] == nil and real.professions[40] == nil,
      "about 2,500 recipes, no test profession, no Poisons")

-- ── 7. Anniversary: none of it exists ───────────────────────────────────
GuildOS.Client.isAnniversary = true
local keep = { GuildOS.Professions, GuildOS.ProfSync, GuildOS.ProfCatalog }
GuildOS.Professions, GuildOS.ProfSync, GuildOS.ProfCatalog = nil, nil, nil
dofile(ADDON .. "/Data/ProfCatalogForever.lua")
dofile(ADDON .. "/Modules/Professions.lua")
dofile(ADDON .. "/Modules/ProfSync.lua")
local keepDir = GuildOS.ProfDirectory
GuildOS.ProfDirectory = nil
dofile(ADDON .. "/Modules/ProfDirectory.lua")
check(GuildOS.Professions == nil and GuildOS.ProfSync == nil and GuildOS.ProfCatalog == nil
      and GuildOS.ProfDirectory == nil, "on Anniversary the catalog, Professions, ProfSync and ProfDirectory do not exist")
GuildOS.ProfDirectory = keepDir
GuildOS.Client.isAnniversary = false
GuildOS.Professions, GuildOS.ProfSync, GuildOS.ProfCatalog = keep[1], keep[2], keep[3]

print("professions: " .. checks .. " checks passed")
