-- The officers' stamps on the attendance weights (issue #487, the site's #899/#900), run against the
-- real Core, Compat, Utils, CoreManager and CompanionExport under a stubbed client, on TBC Anniversary,
-- WoW: Forever and retail:
--
--   * changing a weight stamps it with the realm's clock; the same weight again does not;
--   * the stamp travels to the other officers with the weights (core.roster, action "penalties"), and
--     between two officers the newer stamp wins, weights and stamp together; a burst of them scores
--     attendance again once;
--   * the export carries `attendanceRulesAt` as the site reads it: a map keyed like `attendanceRules`,
--     each tag's stamp a positive whole number of server seconds, and only for a tag whose weights rest
--     wholly on stamped changes (CoreManager:GetPenaltiesAt). siteKeep below mirrors the site's per-tag
--     merge (guildos-web apps/web/lib/attendance-rules.ts keepAttendanceRules, after #900's review) and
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
-- The per-tag merge: a stamped tag takes the newest stamp; an unstamped one never moves a stamped tag,
-- never replaces a custom weight with the defaults, and a tag the export does not send keeps its own.
local function isDefault(p) return p.late == 10 and p.early == 10 and p.dry == 10 end
local function same(a, b) return a.late == b.late and a.early == b.early and a.dry == b.dry end
local function siteKeep(site, rules, stamps)
  for tag, p in pairs(sitePenalties(rules)) do
    local at, held, heldAt = stamps and stamps[tag], site.rules[tag], site.at[tag]
    if at then
      if not heldAt or heldAt < at then site.rules[tag], site.at[tag] = p, at end
    elseif not heldAt and not (held and same(held, p)) and not (held and isDefault(p) and not isDefault(held)) then
      site.rules[tag] = p
    end
  end
end
do
  check(siteStamps('{"attendanceRulesAt":{"":1790000000,"Core 2":7}}')["Core 2"] == 7, "the mirror reads a map")
  check(siteStamps('{"attendanceRulesAt":{"a":1.5}}').a == nil, "and leaves a fraction unstamped")
  check(siteStamps('{"attendanceRules":{}}') == nil, "and an export without one is unstamped")
  local site = { rules = { Z = { late = 25, early = 5, dry = 0 } }, at = {} }
  siteKeep(site, { Z = { late = 10, early = 10, dry = 10 }, X = { late = 1, early = 1, dry = 1 } }, { X = 5 })
  check(site.rules.Z.late == 25 and site.rules.X.late == 1 and site.at.X == 5, "the mirror merges per tag")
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
  dbA.cores.Alfa.attendance.penalties.LATE = 30
  payload, json = export()
  check(payload.attendanceRules.Alfa.late == 30 and siteStamps(json) == nil, G("an edit from before the stamp sends none"))
  dbA.cores.Alfa.attendance.penalties.LATE = nil

  -- ── Changing a weight stamps it ─────────────────────────────────────────
  CM:SetPenalty("LATE", 25, "Alfa")
  check(dbA.cores.Alfa.attendance.penaltiesAt == NOW, G("a change is stamped now"))
  check(CM:GetPenaltiesAt("Alfa") == nil, G("but Alfa follows the guild's unstamped weights for the rest: no tag stamp"))
  local told = penaltiesSent()
  check(#told == 1 and told[1].domain == "core.roster" and told[1].rev == NOW, G("and told to the officers, under the stamp"))
  local d = told[1].data
  check(d.coreName == "Alfa" and d.LATE == 25 and d.LEFT_EARLY == false and d.NO_CONSUMES == false,
    G("the core's own weights, false where it follows the guild"))
  check(d.members == nil, G("with no members: a client from before ignores it"))
  CM:SetPenalty("LATE", 25, "Alfa")
  check(#penaltiesSent() == 1 and dbA.cores.Alfa.attendance.penaltiesAt == NOW, G("the same weight again is no change"))
  CM:SetPenalty("LEFT_EARLY", 5, "Alfa")
  CM:SetPenalty("NO_CONSUMES", 0, "Alfa")
  check(dbA.cores.Alfa.attendance.penaltiesAt == NOW + 2, G("changes in one second still order"))
  check(CM:GetPenaltiesAt("Alfa") == NOW + 2, G("a core that sets every weight rests on its own stamp alone"))

  -- ── The export carries it as the site reads it ──────────────────────────
  payload, json = export()
  local stamps = siteStamps(json)
  check(stamps and stamps.Alfa == NOW + 2 and payload.attendanceRulesAt.Alfa == NOW + 2, G("Alfa's stamp, server seconds"))
  check(stamps[""] == nil and stamps.Zulu == nil, G("and no stamp for the tags nobody stamped"))
  check(json:find('"Alfa":' .. (NOW + 2), 1, true), G("a plain integer on the wire"))
  local site = sitePenalties(payload.attendanceRules)
  check(site.Alfa.late == 25 and site.Alfa.early == 5 and site.Alfa.dry == 0, G("beside the weights the site keeps"))
  -- The guild's own: the guild's tag, and a stamped core that follows it for any weight, take it.
  NOW = NOW + 100
  CM:SetPenalty("NO_CONSUMES", 0, "Alfa")                        -- no change
  dbA.cores.Alfa.attendance.penalties.NO_CONSUMES = nil          -- as if received: follows the guild for dry
  CM:SetPenalty("NO_CONSUMES", 5, "")
  check(dbA.attendancePenaltiesAt == NOW and CM:GetPenaltiesAt("") == NOW, G("the guild's change is stamped"))
  check(CM:GetPenaltiesAt("Alfa") == NOW, G("a stamped core following it for a weight takes the newer of the two"))
  check(CM:GetPenaltiesAt("Zulu") == nil, G("a core nobody stamped stays unstamped, even following the guild"))
  check(penaltiesSent()[4].data.coreName == "", G("the guild's go under coreName \"\""))
  payload, json = export()
  stamps = siteStamps(json)
  check(stamps[""] == NOW and stamps.Alfa == NOW and stamps.Zulu == nil and payload.attendanceRules.Alfa.dry == 5,
    G("each tag its own stamp"))
  CM:SetPenalty("NO_CONSUMES", 0, "Alfa")

  -- ── B1 (#900's review): an officer with defaults, or part of the history ──
  -- The site holds A's Zulu, custom since before the stamp. B never heard of it and holds Zulu at the
  -- defaults and changes Alfa's. B's export must not put Zulu back to 10/10/10. (Had B changed the guild's
  -- weights, Zulu would follow them off the defaults, and the site's unstamped merge takes that: no stamp
  -- here can say otherwise, as nobody stamped Zulu.)
  local fromA = penaltiesSent()[2]                   -- A's Alfa at NOW-100: late 25, early 5
  sent = {}
  local siteDB = { rules = { Zulu = { late = 30, early = 0, dry = 0 } }, at = {} }
  local dbB = freshDB(CM)
  NOW = NOW + 50
  CM:SetPenalty("LATE", 40, "Alfa")
  CM:SetPenalty("LEFT_EARLY", 0, "Alfa")
  CM:SetPenalty("NO_CONSUMES", 0, "Alfa")
  local fromB = penaltiesSent()[3]
  payload, json = export()
  stamps = siteStamps(json)
  check(stamps.Zulu == nil and stamps[""] == nil and stamps.Alfa == NOW + 2, G("B1: B stamps what it changed, never Zulu"))
  siteKeep(siteDB, payload.attendanceRules, stamps)
  check(siteDB.rules.Zulu.late == 30 and siteDB.rules.Zulu.early == 0, G("B1: the site keeps A's custom Zulu"))
  check(siteDB.rules.Alfa.late == 40 and siteDB.at.Alfa == NOW + 2, G("B1: and takes B's Alfa"))
  -- An uploader with part of the history: no night of Zulu at all. Zulu is not in the export, nor its stamp.
  local zulu = dbB.raidTracker.sessions[1789200000]
  dbB.raidTracker.sessions[1789200000] = nil
  payload, json = export()
  check(payload.attendanceRules.Zulu == nil and siteStamps(json).Zulu == nil, G("B1: a tag not sent has no stamp"))
  siteKeep(siteDB, payload.attendanceRules, siteStamps(json))
  check(siteDB.rules.Zulu.late == 30, G("B1: and the site keeps it"))
  dbB.raidTracker.sessions[1789200000] = zulu

  -- ── Two officers: the newer stamp wins ─────────────────────────────────
  deliver(fromA)
  check(CM:GetPenalties("Alfa").LATE == 40 and dbB.cores.Alfa.attendance.penaltiesAt == NOW + 2,
    G("B keeps its newer change against A's older"))
  GuildOS.db = dbA
  deliver(fromB)
  local alfa = dbA.cores.Alfa.attendance
  check(alfa.penalties.LATE == 40 and alfa.penalties.LEFT_EARLY == 0 and alfa.penaltiesAt == NOW + 2,
    G("A takes B's newer change: the weights and the stamp, whole"))
  deliver(fromB)
  check(alfa.penaltiesAt == NOW + 2, G("the same stamp twice changes nothing"))
  deliver({ domain = "core.roster", act = "penalties", rev = NOW - 1,
            data = { coreName = "Alfa", LATE = 1, LEFT_EARLY = 1, NO_CONSUMES = 1 } })
  check(alfa.penalties.LATE == 40, G("an older one changes nothing"))
  local _, jsonA = export()
  GuildOS.db = dbB
  local _, jsonB = export()
  check(siteStamps(jsonA).Alfa == siteStamps(jsonB).Alfa and siteStamps(jsonB).Alfa == NOW + 2,
    G("both officers send Alfa's same stamp"))
  GuildOS.db = dbA

  -- What is refused.
  officers = false
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 10, data = { coreName = "Alfa", LATE = 1 } })
  check(alfa.penalties.LATE == 40, G("not from somebody who is not an officer"))
  officers = true
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 10,
            data = { coreName = "Alfa", LATE = 101, LEFT_EARLY = 0, NO_CONSUMES = 0 } })
  check(alfa.penalties.LATE == 40 and alfa.penaltiesAt == NOW + 2, G("nor a weight past 100, whole"))
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 10,
            data = { coreName = "Alfa", LATE = 2.5, LEFT_EARLY = 0, NO_CONSUMES = 0 } })
  check(alfa.penalties.LATE == 40, G("nor a fraction"))
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 10, data = { coreName = "Nowhere", LATE = 1 } })
  check(dbA.cores.Nowhere == nil, G("a core this client does not have is not made"))
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 99999,
            data = { coreName = "Alfa", LATE = 7, LEFT_EARLY = 0, NO_CONSUMES = 0 } })
  check(alfa.penalties.LATE == 7 and alfa.penaltiesAt == NOW + 300, G("a clock far ahead counts as five minutes ahead"))

  -- ── A burst scores attendance again once ───────────────────────────────
  local rebuilds = 0
  GuildOS.RaidTracker = { GetCurrentGroup = function() return "" end,
                          RebuildAttendanceFromSessions = function() rebuilds = rebuilds + 1 end }
  timers = {}
  NOW = NOW + 1000
  for i = 1, 5 do
    deliver({ domain = "core.roster", act = "penalties", rev = NOW + i,
              data = { coreName = "Alfa", LATE = i, LEFT_EARLY = 0, NO_CONSUMES = 0 } })
  end
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 10,
            data = { coreName = "Zulu", LATE = 3, LEFT_EARLY = false, NO_CONSUMES = false } })
  check(alfa.penalties.LATE == 5 and dbA.cores.Zulu.attendance.penalties.LATE == 3, G("a burst of six applies"))
  check(rebuilds == 0 and #timers == 1, G("and asks for one rebuild, later"))
  timers[1]()
  check(rebuilds == 1, G("one rebuild for the burst"))
  timers = {}
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 11,
            data = { coreName = "Zulu", LATE = 4, LEFT_EARLY = false, NO_CONSUMES = false } })
  check(#timers == 1, G("the next burst asks again"))
  timers[1]()
  check(rebuilds == 2, G("and rebuilds once more"))
  timers = {}
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 1, data = { coreName = "Zulu", LATE = 9 } })
  check(#timers == 0 and rebuilds == 2, G("a message that changes nothing rebuilds nothing"))
  GuildOS.RaidTracker = nil

  -- The officers' regular sync tells what was stamped, and only that.
  sent = {}
  CM:PublishAllPenalties()
  local all = penaltiesSent()
  check(#all == 3 and all[1].data.coreName == "" and all[2].data.coreName == "Alfa" and all[3].data.coreName == "Zulu",
    G("the regular sync sends each stamped scope"))
end

print(("attendance-stamp: %d checks passed"):format(checks))
