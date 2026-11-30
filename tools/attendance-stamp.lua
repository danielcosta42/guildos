-- The officers' stamp on the attendance weights (issue #487, the site's #899/#900), run against the
-- real Core, Compat, Utils, CoreManager and CompanionExport under a stubbed client, on TBC Anniversary,
-- WoW: Forever and retail:
--
--   * changing a weight stamps it with the realm's clock; the same weight again does not;
--   * the stamp travels to the other officers with the weights (core.roster, action "penalties"), and
--     between two officers the newer stamp wins, weights and stamp together;
--   * the export carries it as the site reads it: one top-level `attendanceRulesAt`, a positive whole
--     number of server seconds (siteStamp below mirrors guildos-web apps/web/lib/attendance-rules.ts
--     keepAttendanceRules, and must be kept in step with it);
--   * a fresh client, or one whose weights nobody changed, sends no stamp, and publishes no weights.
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
-- guildos-web apps/web/lib/attendance-rules.ts keepAttendanceRules(guildId, payload.attendanceRules,
-- payload.attendanceRulesAt): `typeof stamp === "number" && Number.isInteger(stamp) && stamp > 0`, else
-- the export is unstamped. Read off the JSON the export writes, as the site's decoder sees it.
local function siteStamp(json)
  local raw = json:match('"attendanceRulesAt":([^,}]+)')
  if raw == nil then return nil end
  local n = tonumber(raw)
  if not n or not raw:match("^%d+$") or n ~= math.floor(n) or n <= 0 then return false end
  return n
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
check(siteStamp('{"attendanceRulesAt":1790000000}') == 1790000000, "the mirror reads a stamp")
check(siteStamp('{"attendanceRulesAt":1.5,"x":1}') == false, "and refuses a fraction")
check(siteStamp('{"attendanceRules":{}}') == nil, "and an export without one is unstamped")

-- ── The addon under a stubbed client ────────────────────────────────────
local sent, handlers, NOW, officers = {}, {}, 1790000000, true
local function load(game)
  sent, handlers, NOW, officers = {}, {}, 1790000000, true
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
-- A fresh db for one officer: the guild's weights, and core Alfa, each raided once.
local function freshDB(CM)
  GuildOS.db = { settings = { companion = true, officerMaxRank = 1 }, members = {}, altLinks = {}, cores = {},
                 raidTracker = { sessions = { [1789000000] = night(1789000000, ""), [1789100000] = night(1789100000, "Alfa") },
                                 attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
  check(CM:Create("Alfa"), "core Alfa is made")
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
  check(payload.attendanceRulesAt == nil and siteStamp(json) == nil, G("a fresh install sends no stamp"))
  check(CM:GetPenaltiesAt("") == nil and CM:GetPenaltiesAt("Alfa") == nil, G("and holds none"))
  CM:PublishAllPenalties()
  check(#penaltiesSent() == 0, G("and tells the officers nothing: a fresh client's defaults are no choice"))
  -- Weights from before the stamp (an older addon's edit) are custom, but nobody stamped them here.
  dbA.cores.Alfa.attendance.penalties.LATE = 30
  payload, json = export()
  check(payload.attendanceRules.Alfa.late == 30 and siteStamp(json) == nil, G("an edit from before the stamp sends none"))
  dbA.cores.Alfa.attendance.penalties.LATE = nil
  check(not json:find("attendanceRulesAt", 1, true), G("not even the key"))

  -- ── Changing a weight stamps it ─────────────────────────────────────────
  CM:SetPenalty("LATE", 25, "Alfa")
  check(dbA.cores.Alfa.attendance.penaltiesAt == NOW and CM:GetPenaltiesAt("Alfa") == NOW, G("a change is stamped now"))
  check(CM:GetPenaltiesAt("") == nil, G("the guild's weights are not"))
  local told = penaltiesSent()
  check(#told == 1 and told[1].domain == "core.roster" and told[1].rev == NOW, G("and told to the officers, under the stamp"))
  local d = told[1].data
  check(d.coreName == "Alfa" and d.LATE == 25 and d.LEFT_EARLY == false and d.NO_CONSUMES == false,
    G("the core's own weights, false where it follows the guild"))
  check(d.members == nil, G("with no members: a client from before ignores it"))
  CM:SetPenalty("LATE", 25, "Alfa")
  check(#penaltiesSent() == 1 and CM:GetPenaltiesAt("Alfa") == NOW, G("the same weight again is no change"))
  CM:SetPenalty("LEFT_EARLY", 5, "Alfa")
  check(CM:GetPenaltiesAt("Alfa") == NOW + 1, G("two changes in one second still order"))

  -- ── The export carries it as the site reads it ──────────────────────────
  payload, json = export()
  check(siteStamp(json) == NOW + 1 and payload.attendanceRulesAt == NOW + 1, G("one top-level stamp, server seconds"))
  check(json:find('"attendanceRulesAt":' .. (NOW + 1), 1, true), G("a plain integer on the wire"))
  local site = sitePenalties(payload.attendanceRules)
  check(site.Alfa.late == 25 and site.Alfa.early == 5 and site.Alfa.dry == 10, G("beside the weights the site keeps"))
  -- The guild's own: a core reading them for what it did not set takes the newer stamp.
  NOW = NOW + 100
  CM:SetPenalty("NO_CONSUMES", 0, "")
  check(dbA.attendancePenaltiesAt == NOW and CM:GetPenaltiesAt("") == NOW and CM:GetPenaltiesAt("Alfa") == NOW,
    G("the guild's change is a core's too"))
  check(penaltiesSent()[3].data.coreName == "", G("the guild's go under coreName \"\""))
  payload, json = export()
  check(siteStamp(json) == NOW and payload.attendanceRules.Alfa.dry == 0, G("the newest change behind any core sent"))

  -- ── Two officers: the newer stamp wins ─────────────────────────────────
  local fromA = penaltiesSent()[2]                   -- Alfa at NOW-99: late 25, early 5
  sent = {}
  local dbB = freshDB(CM)                             -- officer B, who never heard of it
  NOW = NOW + 50
  CM:SetPenalty("LATE", 40, "Alfa")                    -- and changes Alfa later
  local fromB = penaltiesSent()[1]
  deliver(fromA)
  check(CM:GetPenalties("Alfa").LATE == 40 and CM:GetPenaltiesAt("Alfa") == NOW, G("B keeps its newer change against A's older"))
  GuildOS.db = dbA
  deliver(fromB)
  local alfa = dbA.cores.Alfa.attendance
  check(alfa.penalties.LATE == 40 and alfa.penalties.LEFT_EARLY == nil and alfa.penaltiesAt == NOW,
    G("A takes B's newer change: the weights and the stamp, whole"))
  check(CM:GetPenalties("Alfa").LEFT_EARLY == 10, G("a weight B's core follows the guild for, A's follows too"))
  deliver(fromB)
  check(alfa.penaltiesAt == NOW, G("the same stamp twice changes nothing"))
  deliver({ domain = "core.roster", act = "penalties", rev = NOW - 1,
            data = { coreName = "Alfa", LATE = 1, LEFT_EARLY = 1, NO_CONSUMES = 1 } })
  check(alfa.penalties.LATE == 40, G("an older one changes nothing"))
  local _, jsonA = export()
  GuildOS.db = dbB
  -- B hears A's guild change too; then both send the same stamp and weights.
  deliver({ domain = "core.roster", act = "penalties", rev = dbA.attendancePenaltiesAt,
    data = { coreName = "", LATE = false, LEFT_EARLY = false, NO_CONSUMES = 0 } })
  check(dbB.attendancePenalties.NO_CONSUMES == 0 and dbB.attendancePenaltiesAt == dbA.attendancePenaltiesAt,
    G("B takes A's guild weights"))
  local _, jsonB = export()
  check(siteStamp(jsonA) == siteStamp(jsonB) and siteStamp(jsonB) == NOW, G("both officers send the same stamp"))
  GuildOS.db = dbA

  -- What is refused.
  officers = false
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 10, data = { coreName = "Alfa", LATE = 1 } })
  check(alfa.penalties.LATE == 40, G("not from somebody who is not an officer"))
  officers = true
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 10,
            data = { coreName = "Alfa", LATE = 101, LEFT_EARLY = 0, NO_CONSUMES = 0 } })
  check(alfa.penalties.LATE == 40 and alfa.penaltiesAt == NOW, G("nor a weight past 100, whole"))
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 10,
            data = { coreName = "Alfa", LATE = 2.5, LEFT_EARLY = 0, NO_CONSUMES = 0 } })
  check(alfa.penalties.LATE == 40, G("nor a fraction"))
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 10, data = { coreName = "Nowhere", LATE = 1 } })
  check(dbA.cores.Nowhere == nil, G("a core this client does not have is not made"))
  deliver({ domain = "core.roster", act = "penalties", rev = NOW + 99999,
            data = { coreName = "Alfa", LATE = 7, LEFT_EARLY = 0, NO_CONSUMES = 0 } })
  check(alfa.penalties.LATE == 7 and alfa.penaltiesAt == NOW + 300, G("a clock far ahead counts as five minutes ahead"))

  -- The officers' regular sync tells what was stamped, and only that.
  sent = {}
  CM:PublishAllPenalties()
  local all = penaltiesSent()
  check(#all == 2 and all[1].data.coreName == "" and all[2].data.coreName == "Alfa" and all[2].rev == NOW + 300,
    G("the regular sync sends each stamped scope"))
end

print(("attendance-stamp: %d checks passed"):format(checks))
