-- The officers' stamps on the attendance weights (issue #487, the site's #899/#900/#904), run against the
-- real Core, Compat, Utils, CoreManager and CompanionExport under a stubbed client, on TBC Anniversary,
-- WoW: Forever and retail:
--
--   * changing a weight stamps that weight with the realm's clock; the same weight again does not;
--   * the stamped weights travel to the other officers (core.roster, action "penalties"), each with its
--     stamp, and between two officers the newer stamp wins per weight; a weight not sent is kept; a
--     burst of them scores attendance again once;
--   * the export carries `attendanceRulesAt` as the site reads it: keyed like `attendanceRules`, and in
--     each tag by the same weight names (late, early, dry), the stamp of each weight that has one, in
--     whole server seconds: the stamp of the scope the weight is read from, the core's own (a plain
--     number) or the guild's a core inherits (`{ at, inherited = true }`, which never beats a core's own
--     on the site: F1), never a default's (CoreManager:GetPenaltyStamps). siteKeep below mirrors the site's
--     per-weight merge (guildos-web apps/web/lib/attendance-rules.ts, #904 with F1) and must be kept
--     in step with it;
--   * a fresh client, or weights nobody changed, sends no stamp and publishes no weights; an officer
--     holding a core at the defaults (another's weights for it from before the stamp, never synced)
--     never stamps those weights, so the site keeps the custom weights it holds; and an officer's
--     edits, one after another, all reach the site (B3).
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
local W = { "late", "early", "dry" }
-- The stamps as the site's decoder reads them off the JSON: `attendanceRulesAt` an object of objects,
-- each weight's stamp a positive integer (the scope's own) or `{ "at": n, "inherited": true }` (read from
-- the guild's), else that weight is unstamped. Returns the stamps by tag and weight, and which of them are
-- inherited; nil: no map at all.
local function siteStamps(json)
  local body = json:match('"attendanceRulesAt":(%b{})')
  if body == nil then
    check(not json:find('"attendanceRulesAt"', 1, true), "the stamps are a map, or absent")
    return nil
  end
  local out, inh = {}, {}
  for tag, inner in body:gmatch('"([^"]*)":(%b{})') do
    out[tag], inh[tag] = {}, {}
    for _, w in ipairs({ "late", "early", "dry" }) do
      local raw = inner:match('"' .. w .. '":(%d+)[,}]')
      local obj = inner:match('"' .. w .. '":(%b{})')
      local n = tonumber(raw)
      if n and n > 0 then out[tag][w] = n
      elseif obj and obj:find('"inherited":true', 1, true) then
        n = tonumber(obj:match('"at":(%d+)[,}]'))
        if n and n > 0 then out[tag][w], inh[tag][w] = n, true end
      end
    end
  end
  return out, inh
end
local function stampOf(stamps, tag, w) return stamps and stamps[tag] and stamps[tag][w] end
local function inheritedOf(inh, tag, w) return inh and inh[tag] and inh[tag][w] == true end
-- penaltiesOf (apps/web/lib/sessions.ts): per tag, late/early/dry from 0 to 100, else the default.
local function sitePenalties(rules)
  local out = {}
  for tag, p in pairs(rules or {}) do
    local function num(x) return (type(x) == "number" and x >= 0 and x <= 100) and x or 10 end
    out[tag] = { late = num(p.late), early = num(p.early), dry = num(p.dry) }
  end
  return out
end
-- The merge, per weight (guildos-web #904 with F1): a stamped weight replaces the held one when the held
-- one has no stamp; else a core's own beats an inherited one whatever their times, an inherited one never
-- beats a core's own, and between two of one kind only the newer; an unstamped one never moves a stamped
-- one; with no stamp on either side, a default never replaces a custom value and anything else is taken
-- (#900); a tag or weight not sent is kept. `site` is { rules = { [tag] = {late,early,dry} },
-- at = { [tag] = { [w] = s } }, inh = { [tag] = { [w] = true } } }.
local function siteKeep(site, rules, stamps, inh)
  site.inh = site.inh or {}
  for tag, p in pairs(sitePenalties(rules)) do
    local held = site.rules[tag]
    local heldAt, heldInh = site.at[tag] or {}, site.inh[tag] or {}
    local out = { late = held and held.late, early = held and held.early, dry = held and held.dry }
    for _, w in ipairs(W) do
      local s, si = stampOf(stamps, tag, w), inheritedOf(inh, tag, w)
      if s then
        local take
        if not heldAt[w] then take = true
        elseif heldInh[w] and not si then take = true
        elseif si and not heldInh[w] then take = false
        else take = s > heldAt[w] end
        if take then out[w], heldAt[w], heldInh[w] = p[w], s, si or nil end
      elseif not heldAt[w] then
        if not (out[w] ~= nil and p[w] == 10 and out[w] ~= 10) then out[w] = p[w] end
      end
    end
    site.rules[tag], site.at[tag], site.inh[tag] = out, heldAt, heldInh
  end
end
do
  check(stampOf(siteStamps('{"attendanceRulesAt":{"":{"late":5},"Core 2":{"early":7,"dry":1}}}'), "Core 2", "early") == 7,
    "the mirror reads the map")
  check(stampOf(siteStamps('{"attendanceRulesAt":{"a":{"late":1.5}}}'), "a", "late") == nil, "and leaves a fraction unstamped")
  check(siteStamps('{"attendanceRules":{}}') == nil, "and an export without one is unstamped")
  local site = { rules = { Z = { late = 25, early = 5, dry = 0 } }, at = {} }
  siteKeep(site, { Z = { late = 10, early = 10, dry = 10 }, X = { late = 1, early = 1, dry = 1 } }, { X = { late = 5 } })
  check(site.rules.Z.late == 25 and site.rules.Z.early == 5 and site.rules.X.late == 1 and site.at.X.late == 5,
    "the mirror: a default never replaces a custom value")
  siteKeep(site, { Z = { late = 20, early = 10, dry = 3 } }, { Z = { late = 9 } })
  check(site.rules.Z.late == 20 and site.at.Z.late == 9 and site.rules.Z.early == 5 and site.rules.Z.dry == 3,
    "per weight: stamped newer taken, unstamped default kept out, unstamped custom taken")
  siteKeep(site, { Z = { late = 1, early = 1, dry = 1 } }, { Z = { late = 9 } })
  check(site.rules.Z.late == 20 and site.rules.Z.early == 1, "an equal stamp changes nothing; unstamped never moves stamped")
  siteKeep(site, { Z = { late = 2, early = 2, dry = 2 } }, nil)
  check(site.rules.Z.late == 20, "an unstamped weight never moves a stamped one")
  check(inheritedOf(select(2, siteStamps('{"attendanceRulesAt":{"Z":{"late":{"at":9,"inherited":true}}}}')), "Z", "late"),
    "the mirror reads an inherited stamp")
  siteKeep(site, { Z = { late = 30, early = 1, dry = 1 } }, { Z = { late = 99 } }, { Z = { late = true } })
  check(site.rules.Z.late == 20, "an inherited weight never beats a core's own, even newer")
  local s2 = { rules = {}, at = {} }
  siteKeep(s2, { Z = { late = 20, early = 10, dry = 10 } }, { Z = { late = 50 } }, { Z = { late = true } })
  siteKeep(s2, { Z = { late = 5, early = 10, dry = 10 } }, { Z = { late = 40 } }, nil)
  check(s2.rules.Z.late == 5 and not s2.inh.Z.late, "a core's own beats an inherited one, even older")
  local s3 = { rules = {}, at = {} }
  siteKeep(s3, { Z = { late = 20, early = 10, dry = 10 } }, { Z = { late = 50 } }, { Z = { late = true } })
  siteKeep(s3, { Z = { late = 10, early = 10, dry = 10 } }, { Z = { late = 60 } }, { Z = { late = true } })
  check(s3.rules.Z.late == 10, "between two inherited, the newer, back to the default too")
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
local function count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
local function upload(site)
  local payload, json = export()
  local stamps, inh = siteStamps(json)
  siteKeep(site, payload.attendanceRules, stamps, inh)
  return payload, json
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
  check(CM:GetPenaltyStamps("") == nil and CM:GetPenaltyStamps("Alfa") == nil, G("and holds none"))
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
  local st = CM:GetPenaltyStamps("Alfa")
  check(st and st.LATE == NOW and count(st) == 1, G("Alfa's LATE alone is stamped; its defaults are not"))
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

  -- ── The export carries each weight's stamp as the site reads it ─────────
  payload, json = export()
  local stamps = siteStamps(json)
  check(stampOf(stamps, "Alfa", "late") == NOW + 1 and payload.attendanceRulesAt.Alfa.late == NOW + 1,
    G("Alfa's late under its stamp, server seconds, by the export's weight name"))
  check(stamps.Alfa.early == nil and stamps.Alfa.dry == nil, G("its defaults with none"))
  check(stamps[""] == nil and stamps.Zulu == nil, G("and no tag nobody stamped"))
  check(json:find('"late":' .. (NOW + 1), 1, true), G("a plain integer on the wire"))
  -- The guild's: a core reading a weight from it takes the guild's stamp for that weight.
  NOW = NOW + 100
  CM:SetPenalty("LEFT_EARLY", 0, "")
  st = CM:GetPenaltyStamps("")
  check(st and st.LEFT_EARLY == NOW and count(st) == 1, G("the guild's early, stamped"))
  st = CM:GetPenaltyStamps("Alfa")
  check(st.LATE == NOW - 99 and st.LEFT_EARLY == NOW and st.NO_CONSUMES == nil,
    G("Alfa: its own late, the guild's early, no stamp on the default dry"))
  st = CM:GetPenaltyStamps("Zulu")
  check(st and st.LEFT_EARLY == NOW and count(st) == 1, G("Zulu, which sets nothing, the guild's early"))
  check(penaltiesSent()[3].data.coreName == "", G("the guild's go under coreName \"\""))
  payload, json = export()
  local inh
  stamps, inh = siteStamps(json)
  check(stampOf(stamps, "Alfa", "early") == NOW and inheritedOf(inh, "Alfa", "early")
    and type(payload.attendanceRulesAt.Alfa.early) == "table" and payload.attendanceRulesAt.Alfa.early.inherited == true
    and payload.attendanceRulesAt.Alfa.early.at == NOW, G("F1: an inherited weight goes out as { at, inherited = true }"))
  check(type(payload.attendanceRulesAt.Alfa.late) == "number" and not inheritedOf(inh, "Alfa", "late"),
    G("F1: a core's own stays a plain number"))
  check(type(payload.attendanceRulesAt[""].early) == "number" and not inheritedOf(inh, "", "early"),
    G("F1: and the guild's tag, the guild's own, a plain number"))
  check(inheritedOf(inh, "Zulu", "early") and stamps.Zulu.late == nil, G("F1: Zulu's early, inherited"))

  -- ── B3: an officer's edits, one after another, all reach the site ───────
  local dbR = freshDB(CM)
  local siteR = { rules = {}, at = {} }
  upload(siteR)                                                  -- the first upload: the defaults fill it
  check(siteR.rules.Alfa.late == 10, G("B3: the site starts at the defaults"))
  NOW = NOW + 10
  CM:SetPenalty("LATE", 5, "Alfa")
  upload(siteR)
  check(siteR.rules.Alfa.late == 5, G("B3: LATE 5 reaches the site"))
  NOW = NOW + 10
  CM:SetPenalty("LATE", 3, "Alfa")
  upload(siteR)
  check(siteR.rules.Alfa.late == 3, G("B3: then LATE 3"))
  CM:SetPenalty("LEFT_EARLY", 4, "Alfa")
  upload(siteR)
  check(siteR.rules.Alfa.late == 3 and siteR.rules.Alfa.early == 4, G("B3: then LEFT_EARLY 4, LATE kept"))
  CM:SetPenalty("LATE", 7, "")
  upload(siteR)
  check(siteR.rules[""].late == 7 and siteR.rules.Zulu.late == 7 and siteR.rules.Alfa.late == 3,
    G("B3: a guild change reaches the guild and the core that follows it, not the core that set its own"))
  check(dbR.cores.Alfa.attendance.penalties.LATE == 3, G("B3: in game too"))
  NOW = NOW + 10
  CM:SetPenalty("LATE", 10, "")
  upload(siteR)
  check(siteR.rules[""].late == 10 and siteR.rules.Zulu.late == 10 and siteR.rules.Alfa.late == 3,
    G("B3: and back to the default, for the guild and the core that follows it"))

  -- ── F1: a guild change made before hearing of a core's own weight never keeps it off the site ──
  -- A sets Zulu's LATE 5 at T0; B, who has not heard it, sets the guild's LATE 20 at T1 > T0.
  local siteF = { rules = {}, at = {} }
  local dbAF = freshDB(CM)
  sent = {}
  NOW = NOW + 10
  CM:SetPenalty("LATE", 5, "Zulu")
  local zuluFromA = penaltiesSent()[1]
  local dbBF = freshDB(CM)
  NOW = NOW + 10
  CM:SetPenalty("LATE", 20, "")
  upload(siteF)
  check(siteF.rules.Zulu.late == 20 and siteF.inh.Zulu.late, G("F1: B's upload: Zulu's late 20, inherited"))
  GuildOS.db = dbAF
  upload(siteF)
  check(siteF.rules.Zulu.late == 5 and not siteF.inh.Zulu.late, G("F1: A's next upload, Zulu's own 5, older, wins"))
  GuildOS.db = dbBF
  upload(siteF)
  check(siteF.rules.Zulu.late == 5, G("F1: B's next upload, still without it, changes nothing"))
  deliver(zuluFromA)
  check(dbBF.cores.Zulu.attendance.penalties.LATE == 5, G("F1: B hears A's Zulu"))
  upload(siteF)
  check(siteF.rules.Zulu.late == 5 and siteF.rules[""].late == 20, G("F1: and B's upload says the same"))
  -- And B's alone: had A never uploaded, B's first upload after hearing it puts Zulu at 5.
  local siteF2 = { rules = {}, at = {} }
  GuildOS.db = dbBF
  dbBF.cores.Zulu.attendance.penalties.LATE, dbBF.cores.Zulu.attendance.penaltyAt.LATE = nil, nil
  upload(siteF2)
  check(siteF2.rules.Zulu.late == 20, G("F1: B alone first: inherited 20"))
  deliver(zuluFromA)
  upload(siteF2)
  check(siteF2.rules.Zulu.late == 5, G("F1: B's next upload, carrying Zulu's own, puts it at 5"))

  -- ── B1 (#900's review): an officer with defaults, or part of the history ──
  -- The site holds A's Zulu, custom since before the stamp. B never heard of it and holds Zulu at the
  -- defaults; B changes Alfa's. B's export must not put Zulu back to 10/10/10.
  sent = {}
  local siteDB = { rules = { Zulu = { late = 30, early = 0, dry = 0 } }, at = {} }
  local dbB = freshDB(CM)
  NOW = NOW + 50
  for k, v in pairs({ LATE = 40, LEFT_EARLY = 0, NO_CONSUMES = 0 }) do CM:SetPenalty(k, v, "Alfa") end
  payload, json = upload(siteDB)
  stamps = siteStamps(json)
  check(stamps.Zulu == nil and stamps[""] == nil and stamps.Alfa.late == NOW, G("B1: B stamps what it changed, never Zulu"))
  check(siteDB.rules.Zulu.late == 30 and siteDB.rules.Zulu.early == 0, G("B1: the site keeps A's custom Zulu"))
  check(siteDB.rules.Alfa.late == 40 and siteDB.at.Alfa.late == NOW, G("B1: and takes B's Alfa"))
  -- An uploader with part of the history: no night of Zulu at all. Zulu is not in the export, nor its stamp.
  local zulu = dbB.raidTracker.sessions[1789200000]
  dbB.raidTracker.sessions[1789200000] = nil
  payload, json = upload(siteDB)
  check(payload.attendanceRules.Zulu == nil and siteStamps(json).Zulu == nil, G("B1: a tag not sent has no stamp"))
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
  payload, json = upload(siteB2)
  check(payload.attendanceRules[""].early == 10 and stampOf(siteStamps(json), "", "early") == nil
    and stampOf(siteStamps(json), "", "late") ~= nil, G("B2: B's guild early, at the default, goes out unstamped"))
  check(siteB2.rules[""].late == 20 and siteB2.rules[""].early == 5, G("B2: the site takes B's late and keeps A's 5"))
  GuildOS.db = dbA2
  deliver(fromB)
  check(dbA2.attendancePenalties.LATE == 20 and dbA2.attendancePenalties.LEFT_EARLY == 5,
    G("B2: A takes B's LATE and keeps its own LEFT_EARLY"))
  payload, json = export()
  check(stampOf(siteStamps(json), "", "early") == nil, G("B2: A's 5 has no stamp to send"))
  -- A core: A set Zulu's LEFT_EARLY 5 before 2.9.8. B, whose guild late is stamped, changes Zulu's dry.
  dbA2.cores.Zulu.attendance.penalties = { LEFT_EARLY = 5 }
  siteB2.rules.Zulu, siteB2.at.Zulu = { late = 10, early = 5, dry = 10 }, nil   -- A's, unstamped
  GuildOS.db = dbB2
  sent = {}
  CM:SetPenalty("NO_CONSUMES", 2, "Zulu")
  fromB = penaltiesSent()[1]
  check(keys(fromB.data) == 1 and fromB.data.NO_CONSUMES == 2, G("B2: B tells Zulu's dry alone"))
  payload, json = upload(siteB2)
  stamps = siteStamps(json)
  check(stamps.Zulu.dry ~= nil and stamps.Zulu.late == stamps[""].late and stamps.Zulu.early == nil,
    G("B2: B's Zulu: its own dry, the guild's late, no stamp on the default early"))
  check(siteB2.rules.Zulu.early == 5 and siteB2.rules.Zulu.dry == 2 and siteB2.rules.Zulu.late == 20,
    G("B2: so the site keeps A's Zulu early and takes the rest"))
  GuildOS.db = dbA2
  deliver(fromB)
  local za = dbA2.cores.Zulu.attendance.penalties
  check(za.NO_CONSUMES == 2 and za.LEFT_EARLY == 5, G("B2: A takes Zulu's dry and keeps its LEFT_EARLY"))
  -- The trade-off: an inherited weight is newest-wins on the guild's stamp. B stamps the guild's early:
  -- Zulu, following it on B, sends it under the guild's stamp, and the site takes it.
  GuildOS.db = dbB2
  CM:SetPenalty("LEFT_EARLY", 0, "")
  upload(siteB2)
  check(siteB2.rules.Zulu.early == 0, G("B2: a stamped guild weight a core follows reaches the site (the accepted trade-off)"))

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
  local site3 = { rules = {}, at = {} }
  upload(site3)                                                   -- B uploads first: its 11 is unstamped
  GuildOS.db = dbA3
  deliver(fromB)
  local pa = dbA3.cores.Alfa.attendance
  check(pa.penalties.LATE == 33 and pa.penaltyAt.LATE == T1 and pa.penalties.LEFT_EARLY == 7,
    G("a newer stamp on another weight never loses A's older LATE"))
  upload(site3)
  check(site3.rules.Alfa.late == 33 and site3.rules.Alfa.early == 7, G("and the site has both"))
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
  local _, jsonA = export()
  GuildOS.db = dbB3
  deliver(msg("Alfa", { LEFT_EARLY = 8 }, { LEFT_EARLY = NOW + 1 }))
  local _, jsonB = export()
  GuildOS.db = dbA3
  check(stampOf(siteStamps(jsonA), "Alfa", "late") == T1 and stampOf(siteStamps(jsonB), "Alfa", "late") == T1
    and stampOf(siteStamps(jsonB), "Alfa", "early") == NOW + 1, G("both officers send the same stamps"))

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
  check(not GuildOS.Compat.HasTimer(), G("Compat says when there is no timer"))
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
