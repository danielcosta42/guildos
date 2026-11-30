-- The officers' stamps on the attendance weights (issue #487, the site's #899/#900/#904), run against the
-- real Core, Compat, Utils, CoreManager and CompanionExport under a stubbed client, on TBC Anniversary,
-- WoW: Forever and retail:
--
--   * changing a weight stamps that weight with the realm's clock; the same weight again does not;
--   * the stamped weights travel to the other officers (core.roster, action "penalties"), each with its
--     stamp, and between two officers the newer stamp wins per weight; a weight not sent is kept; a
--     burst of them scores attendance again once;
--   * the export carries `attendanceRulesAt` as the site reads it: a map keyed like `attendanceRules`,
--     each tag's stamp a positive whole number of server seconds, and only for a tag whose weights rest
--     wholly on its own three weights, each set and stamped, never on a default or the guild's for a
--     core (CoreManager:GetPenaltiesAt). siteKeep below mirrors the site's per-tag
--     merge (guildos-web apps/web/lib/attendance-rules.ts mergeRules, #904) and
--     must be kept in step with it;
--   * a fresh client, or weights nobody changed, sends no stamp and publishes no weights; an officer
--     holding a core at the defaults (another's weights for it from before the stamp, never synced)
--     never stamps that core, so the site keeps the custom weight it holds.
--
--   luajit -e 'ADDON="."' tools/attendance-stamp.lua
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

-- ── The site's door, in Lua ─────────────────────────────────────────────
-- The stamps as the site's decoder reads them off the JSON: `attendanceRulesAt` an object, each value a
-- positive integer (`Number.isInteger(v) && v > 0`), else that tag is unstamped. nil: no map at all.
local function siteStamps(json)
  local body = json:match('"attendanceRulesAt":(%b{})')
  if body == nil then
    check(not json:find('"attendanceRulesAt"', 1, true), "the stamps are a map, or absent")
    return nil
  end
  local out = {}
  for tag, raw in body:gmatch('"([^"]*)":([^,}]+)') do
    local n = tonumber(raw)
    if n and raw:match("^%d+$") and n > 0 then out[tag] = n end
  end
  return out
end
-- penaltiesOf (apps/web/lib/sessions.ts): per tag, late/early/dry from 0 to 100, else the default.
local function sitePenalties(rules)
  local out = {}
  for tag, p in pairs(rules or {}) do
    local function num(x) return (type(x) == "number" and x >= 0 and x <= 100) and x or 10 end
    out[tag] = { late = num(p.late), early = num(p.early), dry = num(p.dry) }
  end
  return out
end
-- mergeRules, per tag (guildos-web #904, apps/web/lib/attendance-rules.ts): a stamped tag replaces the
-- held one only when newer than the stamp held for it; an unstamped one never goes over a stamped tag and
-- only fills a tag that holds nothing or the defaults; a tag not sent is kept.
local function isDefault(p) return p.late == 10 and p.early == 10 and p.dry == 10 end
local function same(a, b) return a.late == b.late and a.early == b.early and a.dry == b.dry end
local function siteKeep(site, rules, stamps)
  for tag, p in pairs(sitePenalties(rules)) do
    local at, held, heldAt = stamps and stamps[tag], site.rules[tag], site.at[tag]
    if at then
      if not heldAt or at > heldAt then site.rules[tag], site.at[tag] = p, at end
    elseif not heldAt and not (held and same(held, p)) and not (held and not isDefault(held)) then
      site.rules[tag] = p
    end
  end
end
do
  check(siteStamps('{"attendanceRulesAt":{"":1790000000,"Core 2":7}}')["Core 2"] == 7, "the mirror reads a map")
  check(siteStamps('{"attendanceRulesAt":{"a":1.5}}').a == nil, "and leaves a fraction unstamped")
  check(siteStamps('{"attendanceRules":{}}') == nil, "and an export without one is unstamped")
  local site = { rules = { Z = { late = 25, early = 5, dry = 0 }, Y = { late = 10, early = 10, dry = 10 } }, at = {} }
  siteKeep(site, { Z = { late = 10, early = 10, dry = 10 }, X = { late = 1, early = 1, dry = 1 },
                   Y = { late = 2, early = 2, dry = 2 } }, { X = 5 })
  check(site.rules.Z.late == 25 and site.rules.X.late == 1 and site.at.X == 5 and site.rules.Y.late == 2,
    "the mirror merges per tag")
  siteKeep(site, { Z = { late = 3, early = 3, dry = 3 } }, nil)
  check(site.rules.Z.late == 25, "and unstamped never goes over a custom weight")
end

-- ── The addon under a stubbed client ────────────────────────────────────
local sent, handlers, NOW, officers, timers = {}, {}, 1790000000, true, {}
local function load(game)
  sent, handlers, NOW, officers, timers = {}, {}, 1790000000, true, {}
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  function CreateFrame()
    return setmetatable({}, { __index = function() return function() end end })
  end
  function hooksecurefunc() end
  WOW_PROJECT_MAINLINE, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 1, 5
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
    WOW_PROJECT_ID = 99
    function UnitFullName() return "Lead", "Er" end
    C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
  elseif game == "retail" then
    function GetBuildInfo() return "12.1.5", "70448", "", 120105 end
    WOW_PROJECT_ID = 1
    function issecretvalue() return false end
    function GetNormalizedRealmName() return "Firemaw" end
    function GetCurrentRegion() return 1 end
  else
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_ID = 5
  end
  function UnitName() return "Leader" end
  function GetRealmName() return "Firemaw" end
  function GetTime() return 1 end
  function GetServerTime() return NOW end
  time = function() return NOW end
  function IsInGuild() return true end
  function GetGuildInfo() return "Nucleo BR", "Rank", 1 end
  function GetNumGuildMembers() return 0 end
  function GetGuildRosterInfo() end
  function UnitClass() return "Mage", "MAGE" end
  function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
  C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end,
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
  dofile(ADDON .. "/Modules/CoreManager.lua")
  GuildOS.SyncService = {
    On = function(_, domain, fn) handlers[domain] = fn end,
    Publish = function(_, domain, act, data, opts)
      sent[#sent + 1] = { domain = domain, act = act, data = data, rev = opts and opts.rev }
    end,
  }
  GuildOS.IsOfficerByName = function() return officers end
  GuildOS.RecordError = function() end
  GuildOSInbox, GuildOSInboxAck = nil, nil
  GuildOS.CoreManager:Initialize()
  return GuildOS.CoreManager
end

local function night(start, tag)
  return { instanceID = 565, name = "Gruul's Lair", groupTag = tag, startTime = start, endTime = start + 3600,
           encounters = {}, players = { ["Ana-Firemaw"] = true },
           snapshots = { { time = start, reason = "session_start", members = {
             ["Ana-Firemaw"] = { name = "Ana", class = "MAGE", online = true, hasConsumes = true } } } } }
end
-- A fresh db for one officer: the guild's weights, and cores Alfa and Zulu, each raided once.
local function freshDB(CM)
  GuildOS.db = { settings = { companion = true, officerMaxRank = 1 }, members = {}, altLinks = {}, cores = {},
                 raidTracker = { sessions = { [1789000000] = night(1789000000, ""), [1789100000] = night(1789100000, "Alfa"),
                                              [1789200000] = night(1789200000, "Zulu") },
                                 attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
  check(CM:Create("Alfa") and CM:Create("Zulu"), "cores Alfa and Zulu are made")
  return GuildOS.db
end
local function export()
  local payload, why = GuildOS.Companion:BuildPayload()
  assert(payload, tostring(why))
  return payload, GuildOS.Companion.EncodeJson(payload)
end
local function penaltiesSent()
  local out = {}
  for _, m in ipairs(sent) do if m.act == "penalties" then out[#out + 1] = m end end
  return out
end
local function deliver(msg, sender)
  handlers["core.roster"]({ dom = msg.domain, act = msg.act, rev = msg.rev, data = msg.data }, sender or "Bee-Firemaw")
end

-- A message as another officer's client sends one: the weights given, each under its stamp.
local function msg(coreName, weights, stamps)
  local data, rev = { coreName = coreName, at = {} }, 0
  for k, v in pairs(weights) do data[k] = v end
  for k, t in pairs(stamps) do data.at[k] = t; if t > rev then rev = t end end
  return { domain = "core.roster", act = "penalties", rev = rev, data = data }
end
local function all3(v) return { LATE = v, LEFT_EARLY = v, NO_CONSUMES = v } end
local function keys(t) local n = 0 for k in pairs(t) do if k ~= "coreName" and k ~= "at" then n = n + 1 end end return n end

for _, game in ipairs({ "anniversary", "forever", "retail" }) do
  local function G(what) return game .. ": " .. what end
  local CM = load(game)
  local dbA = freshDB(CM)

  -- ── Nobody changed a weight: no stamp, nothing told ─────────────────────
  local payload, json = export()
  check(payload.attendanceRules and payload.attendanceRules[""] and payload.attendanceRules.Alfa, G("the rules travel as before"))
  check(payload.attendanceRules.Alfa.late == 10 and payload.attendanceRules[""].dry == 10, G("at the defaults"))
  check(payload.attendanceRulesAt == nil and siteStamps(json) == nil, G("a fresh install sends no stamp, not even the key"))
  check(CM:GetPenaltiesAt("") == nil and CM:GetPenaltiesAt("Alfa") == nil, G("and holds none"))
  CM:PublishAllPenalties()
  check(#penaltiesSent() == 0, G("and tells the officers nothing: a fresh client's defaults are no choice"))
  -- Weights from before the stamp (an older addon's edit) are custom, but nobody stamped them here.
  dbA.cores.Alfa.attendance.penalties = all3(30)
  dbA.attendancePenalties = all3(20)
  payload, json = export()
  check(payload.attendanceRules.Alfa.late == 30 and siteStamps(json) == nil, G("an edit from before the stamp sends none"))
  CM:PublishAllPenalties()
  check(#penaltiesSent() == 0, G("nor tells it"))
  dbA.cores.Alfa.attendance.penalties, dbA.attendancePenalties = {}, nil

  -- ── Changing a weight stamps that weight ────────────────────────────────
  CM:SetPenalty("LATE", 25, "Alfa")
  check(dbA.cores.Alfa.attendance.penaltyAt.LATE == NOW, G("a change is stamped now"))
  check(dbA.cores.Alfa.attendance.penaltyAt.LEFT_EARLY == nil, G("the weights not touched are not"))
  check(CM:GetPenaltiesAt("Alfa") == nil, G("Alfa still reads two weights from elsewhere: no tag stamp"))
  local told = penaltiesSent()
  check(#told == 1 and told[1].domain == "core.roster" and told[1].rev == NOW, G("and told to the officers"))
  local d = told[1].data
  check(d.coreName == "Alfa" and d.LATE == 25 and d.at.LATE == NOW and keys(d) == 1 and d.LEFT_EARLY == nil,
    G("that weight alone, under its stamp: nothing for what the core does not set, not even false"))
  check(d.members == nil, G("with no members: a client from before ignores it"))
  CM:SetPenalty("LATE", 25, "Alfa")
  check(#penaltiesSent() == 1, G("the same weight again is no change"))
  CM:SetPenalty("LATE", 26, "Alfa")
  check(dbA.cores.Alfa.attendance.penaltyAt.LATE == NOW + 1, G("two changes of one weight in one second still order"))
  CM:SetPenalty("LEFT_EARLY", 5, "Alfa")
  CM:SetPenalty("NO_CONSUMES", 0, "Alfa")
  check(CM:GetPenaltiesAt("Alfa") == NOW + 1, G("a core that sets every weight, stamped, has the newest of the three"))
  check(keys(penaltiesSent()[4].data) == 3, G("and tells all three it set"))

  -- ── The export carries it as the site reads it ──────────────────────────
  payload, json = export()
  local stamps = siteStamps(json)
  check(stamps and stamps.Alfa == NOW + 1 and payload.attendanceRulesAt.Alfa == NOW + 1, G("Alfa's stamp, server seconds"))
  check(stamps[""] == nil and stamps.Zulu == nil, G("and no stamp for the tags nobody stamped"))
  check(json:find('"Alfa":' .. (NOW + 1), 1, true), G("a plain integer on the wire"))
  local site = sitePenalties(payload.attendanceRules)
  check(site.Alfa.late == 26 and site.Alfa.early == 5 and site.Alfa.dry == 0, G("beside the weights the site keeps"))
  -- The guild's: stamped once all three are set here.
  NOW = NOW + 100
  CM:SetPenalty("NO_CONSUMES", 5, "")
  check(dbA.attendancePenaltyAt.NO_CONSUMES == NOW and CM:GetPenaltiesAt("") == nil, G("one guild weight: the rest are defaults"))
  CM:SetPenalty("LATE", 15, "")
  CM:SetPenalty("LEFT_EARLY", 0, "")
  check(CM:GetPenaltiesAt("") == NOW, G("all three set and stamped: the guild's tag is"))
  check(penaltiesSent()[5].data.coreName == "", G("the guild's go under coreName \"\""))
  -- A core reading any weight from the guild stays unstamped, even with one stamped of its own.
  CM:SetPenalty("LATE", 30, "Zulu")
  check(CM:GetPenaltiesAt("Zulu") == nil, G("a core following the guild for a weight sends no stamp"))
  payload, json = export()
  stamps = siteStamps(json)
  check(stamps[""] == NOW and stamps.Alfa == NOW - 99 and stamps.Zulu == nil, G("each tag its own stamp"))

  -- ── B1 (#900's review): an officer with defaults, or part of the history ──
  -- The site holds A's Zulu, custom since before the stamp. B never heard of it and holds Zulu at the
  -- defaults; B changes Alfa's. B's export must not put Zulu back to 10/10/10.
  sent = {}
  local siteDB = { rules = { Zulu = { late = 30, early = 0, dry = 0 } }, at = {} }
  local dbB = freshDB(CM)
  NOW = NOW + 50
  for k, v in pairs({ LATE = 40, LEFT_EARLY = 0, NO_CONSUMES = 0 }) do CM:SetPenalty(k, v, "Alfa") end
  payload, json = export()
  stamps = siteStamps(json)
  check(stamps.Zulu == nil and stamps[""] == nil and stamps.Alfa == NOW, G("B1: B stamps what it changed, never Zulu"))
  siteKeep(siteDB, payload.attendanceRules, stamps)
  check(siteDB.rules.Zulu.late == 30 and siteDB.rules.Zulu.early == 0, G("B1: the site keeps A's custom Zulu"))
  check(siteDB.rules.Alfa.late == 40 and siteDB.at.Alfa == NOW, G("B1: and takes B's Alfa"))
  -- An uploader with part of the history: no night of Zulu at all. Zulu is not in the export, nor its stamp.
  local zulu = dbB.raidTracker.sessions[1789200000]
  dbB.raidTracker.sessions[1789200000] = nil
  payload, json = export()
  check(payload.attendanceRules.Zulu == nil and siteStamps(json).Zulu == nil, G("B1: a tag not sent has no stamp"))
  siteKeep(siteDB, payload.attendanceRules, siteStamps(json))
  check(siteDB.rules.Zulu.late == 30, G("B1: and the site keeps it"))
  dbB.raidTracker.sessions[1789200000] = zulu

  -- ── B2 (#900's re-review): a first edit vouches for no weight it did not set ──
  -- The guild: A set LEFT_EARLY 5 before 2.9.8, unstamped, and B never got it. B changes LATE only.
  local dbA2 = freshDB(CM)
  dbA2.attendancePenalties = { LEFT_EARLY = 5 }
  local siteB2 = { rules = { [""] = { late = 10, early = 5, dry = 10 } }, at = {} }
  local dbB2 = freshDB(CM)
  sent = {}
  CM:SetPenalty("LATE", 20, "")
  local fromB = penaltiesSent()[1]
  check(keys(fromB.data) == 1 and fromB.data.LATE == 20 and fromB.data.LEFT_EARLY == nil, G("B2: B tells LATE alone"))
  payload, json = export()
  check(payload.attendanceRules[""].early == 10 and (siteStamps(json) or {})[""] == nil,
    G("B2: B's guild tag, early at the default, goes out unstamped"))
  siteKeep(siteB2, payload.attendanceRules, siteStamps(json))
  check(siteB2.rules[""].early == 5, G("B2: so the site keeps A's 5"))
  GuildOS.db = dbA2
  deliver(fromB)
  check(dbA2.attendancePenalties.LATE == 20 and dbA2.attendancePenalties.LEFT_EARLY == 5,
    G("B2: A takes B's LATE and keeps its own LEFT_EARLY"))
  payload, json = export()
  check((siteStamps(json) or {})[""] == nil, G("B2: A's guild tag is unstamped too: its 5 has no stamp"))
  -- A core, once the guild has a stamp: A set Zulu's LEFT_EARLY 5 before 2.9.8; B's guild is all stamped.
  dbA2.cores.Zulu.attendance.penalties = { LEFT_EARLY = 5 }
  siteB2.rules.Zulu = { late = 10, early = 5, dry = 10 }
  GuildOS.db = dbB2
  CM:SetPenalty("LEFT_EARLY", 0, "")
  CM:SetPenalty("NO_CONSUMES", 0, "")
  check(CM:GetPenaltiesAt("") ~= nil, G("B2: B's guild weights are all stamped"))
  sent = {}
  CM:SetPenalty("LATE", 20, "Zulu")
  fromB = penaltiesSent()[1]
  check(keys(fromB.data) == 1 and fromB.data.LATE == 20, G("B2: B tells Zulu's LATE alone"))
  payload, json = export()
  check(payload.attendanceRules.Zulu.early == 0 and siteStamps(json).Zulu == nil,
    G("B2: B's Zulu, early read from the guild, goes out unstamped"))
  siteKeep(siteB2, payload.attendanceRules, siteStamps(json))
  check(siteB2.rules.Zulu.early == 5, G("B2: so the site keeps A's Zulu"))
  GuildOS.db = dbA2
  deliver(fromB)
  check(dbA2.cores.Zulu.attendance.penalties.LATE == 20 and dbA2.cores.Zulu.attendance.penalties.LEFT_EARLY == 5,
    G("B2: A takes Zulu's LATE and keeps its LEFT_EARLY"))

  -- ── Two officers: the newer stamp wins, weight by weight ────────────────
  -- A changes Alfa's LATE at T1; B, without it, changes Alfa's LEFT_EARLY at T2 > T1.
  local dbA3 = freshDB(CM)
  sent = {}
  NOW = NOW + 10
  local T1 = NOW
  CM:SetPenalty("LATE", 33, "Alfa")
  local fromA = penaltiesSent()[1]
  local dbB3 = freshDB(CM)
  dbB3.cores.Alfa.attendance.penalties.LATE = 11                 -- B's own LATE: unstamped, from before
  NOW = NOW + 10
  CM:SetPenalty("LEFT_EARLY", 7, "Alfa")
  fromB = penaltiesSent()[2]
  check(fromB.data.LATE == nil and fromB.data.LEFT_EARLY == 7, G("B's message carries only the weight B stamped"))
  GuildOS.db = dbA3
  deliver(fromB)
  local pa = dbA3.cores.Alfa.attendance
  check(pa.penalties.LATE == 33 and pa.penaltyAt.LATE == T1 and pa.penalties.LEFT_EARLY == 7,
    G("a newer stamp on another weight never loses A's older LATE"))
  GuildOS.db = dbB3
  deliver(fromA)
  local pb = dbB3.cores.Alfa.attendance
  check(pb.penalties.LATE == 33 and pb.penalties.LEFT_EARLY == 7, G("and B takes A's LATE over its unstamped one"))
  -- B with a stale stamped LATE sends both: A keeps its newer LATE, takes B's newer LEFT_EARLY.
  GuildOS.db = dbA3
  deliver(msg("Alfa", { LATE = 1, LEFT_EARLY = 8 }, { LATE = T1 - 5, LEFT_EARLY = NOW + 1 }))
  check(pa.penalties.LATE == 33 and pa.penalties.LEFT_EARLY == 8, G("per weight: an older LATE loses, a newer early wins"))
  deliver(msg("Alfa", { LATE = 1 }, { LATE = T1 }))
  check(pa.penalties.LATE == 33, G("an equal stamp changes nothing"))
  -- Both send the same once they have heard each other.
  deliver(msg("Alfa", { NO_CONSUMES = 4 }, { NO_CONSUMES = NOW + 2 }))
  GuildOS.db = dbB3
  deliver(msg("Alfa", { LEFT_EARLY = 8, NO_CONSUMES = 4 }, { LEFT_EARLY = NOW + 1, NO_CONSUMES = NOW + 2 }))
  local _, jsonB = export()
  GuildOS.db = dbA3
  local _, jsonA = export()
  check(siteStamps(jsonA).Alfa == NOW + 2 and siteStamps(jsonB).Alfa == NOW + 2, G("both officers send Alfa's same stamp"))

  -- What is refused.
  officers = false
  deliver(msg("Alfa", { LATE = 1 }, { LATE = NOW + 50 }))
  check(pa.penalties.LATE == 33, G("not from somebody who is not an officer"))
  officers = true
  deliver(msg("Alfa", { LATE = 101, LEFT_EARLY = 0 }, { LATE = NOW + 50, LEFT_EARLY = NOW + 50 }))
  check(pa.penalties.LATE == 33 and pa.penalties.LEFT_EARLY == 8, G("nor a weight past 100, whole"))
  deliver(msg("Alfa", { LATE = 2.5 }, { LATE = NOW + 50 }))
  check(pa.penalties.LATE == 33, G("nor a fraction"))
  deliver(msg("Alfa", { LATE = 2, LEFT_EARLY = 2 }, { LATE = NOW + 50 }))
  check(pa.penalties.LATE == 33 and pa.penalties.LEFT_EARLY == 8, G("nor a weight without its stamp, whole"))
  deliver(msg("Alfa", { LATE = false }, { LATE = NOW + 50 }))
  check(pa.penalties.LATE == 33, G("nor false: no message clears a weight"))
  deliver(msg("Nowhere", { LATE = 1 }, { LATE = NOW + 50 }))
  check(dbA3.cores.Nowhere == nil, G("a core this client does not have is not made"))
  deliver(msg("Alfa", { LATE = 7 }, { LATE = NOW + 99999 }))
  check(pa.penalties.LATE == 7 and pa.penaltyAt.LATE == NOW + 300, G("a clock far ahead counts as five minutes ahead"))

  -- ── A burst scores attendance again once ───────────────────────────────
  local rebuilds = 0
  GuildOS.RaidTracker = { GetCurrentGroup = function() return "" end,
                          RebuildAttendanceFromSessions = function() rebuilds = rebuilds + 1 end }
  timers = {}
  NOW = NOW + 1000
  for i = 1, 5 do deliver(msg("Alfa", { LATE = i }, { LATE = NOW + i })) end
  deliver(msg("Zulu", { LATE = 3 }, { LATE = NOW + 10 }))
  check(pa.penalties.LATE == 5 and dbA3.cores.Zulu.attendance.penalties.LATE == 3, G("a burst of six applies"))
  check(rebuilds == 0 and #timers == 1, G("and asks for one rebuild, later"))
  timers[1]()
  check(rebuilds == 1, G("one rebuild for the burst"))
  timers = {}
  deliver(msg("Zulu", { LATE = 4 }, { LATE = NOW + 11 }))
  check(#timers == 1, G("the next burst asks again"))
  timers[1]()
  check(rebuilds == 2, G("and rebuilds once more"))
  timers = {}
  deliver(msg("Zulu", { LATE = 9 }, { LATE = NOW + 1 }))
  check(#timers == 0 and rebuilds == 2, G("a message that changes nothing rebuilds nothing"))
  local timer = C_Timer
  C_Timer = nil
  deliver(msg("Zulu", { LATE = 6 }, { LATE = NOW + 12 }))
  check(rebuilds == 3, G("without a timer, it rebuilds at once"))
  C_Timer = timer
  GuildOS.RaidTracker = nil

  -- The officers' regular sync tells what was stamped, and only that.
  sent = {}
  CM:PublishAllPenalties()
  local out = penaltiesSent()
  check(#out == 2 and out[1].data.coreName == "Alfa" and out[2].data.coreName == "Zulu" and keys(out[2].data) == 1,
    G("the regular sync sends each stamped scope, its stamped weights only"))
end

print(("attendance-stamp: %d checks passed"):format(checks))
