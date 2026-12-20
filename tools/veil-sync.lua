-- Winter Veil for members without the companion, run against the real CompanionImport, WinterVeil and SyncService under
-- stubbed WoW APIs.
--
-- Until now the event reached the addon only from the companion's inbox (GOSGILD1.veil, GOSVEIL1.event): a member
-- without the companion saw no tab and no Secret Santa room. An officer's client now shares the event's public part
-- on the guild channel (SyncService "veilev"). This proves: an officer's broadcast reaches a member and the tab
-- appears; it carries only the public fields (never an entrant, a pair, a note, a count or the guild's key); a sender
-- who is not an officer is ignored, by the module and by the sync; a malformed, out-of-order, too old, future or ended
-- message is ignored; the inbox always wins; an older block never replaces a newer one; what is kept is dropped at its
-- expiry or in another guild; an old client drops the domain whole; and in a guild of 40 the ask and the answers do not
-- storm (the messages counted).
--
--   luajit -e 'ADDON="."' tools/veil-sync.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
package.path = ADDON .. "/?.lua;" .. package.path

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

-- ── WoW API surface ───────────────────────────────────────────────────
local NOW = 1765800000            -- 2025-12-15
local GUILD = "Curva-Mor"
local ME = "Chehul"
local guildName = GUILD
local myRank = 4
function GetServerTime() return NOW end
function GetTime() return 0 end
function IsInGuild() return true end
function GetGuildInfo() return guildName, "Member", myRank end
function GetRealmName() return "Nightslayer" end
function UnitName() return ME end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function CreateFrame()
  return { RegisterEvent = function() end, SetScript = function() end }
end
function GetNumGuildMembers() return 0 end

strmatch = string.match
dofile(ADDON .. "/Libs/LibStub.lua")
dofile(ADDON .. "/Libs/LibSerialize.lua")
dofile(ADDON .. "/Libs/LibDeflate.lua")
local LibDeflate = LibStub("GuildOS-LibDeflate")
local LibSerialize = LibStub("GuildOS-LibSerialize")

local officers = { ["Thalindra-Nightslayer"] = true, ["Kaelthos-Nightslayer"] = true }
local amOfficer = false
GuildOS = {
  VERSION = "1.42.0",
  L = setmetatable({}, { __index = function(_, k) return k end }),
  db = { settings = { companion = true } },
  Client = { isAnniversary = true, defaultRaidSize = 25 },
  State = {},
  Logger = { Warn = function() end },
  Compat = { PlayerName = function() return ME end, RegisterEvent = function() end },
}
function GuildOS:GetSetting(k) return self.db.settings[k] end
function GuildOS:SetSetting(k, v) self.db.settings[k] = v end
function GuildOS:SafeCall(fn, ...) return pcall(fn, ...) end
function GuildOS:Print() end
function GuildOS:IsOfficer() return amOfficer end
function GuildOS:IsOfficerByName(n) return officers[n] == true end
function GuildOS:StillOnGuildDB() return true end
dofile(ADDON .. "/Core/Utils.lua")

local published = {}
local handlers = {}
GuildOS.SyncService = {
  Publish = function(_, dom, act, data) published[#published + 1] = { dom = dom, act = act, data = data }; return "id" end,
  On = function(_, dom, fn) handlers[dom] = fn end,
}

dofile(ADDON .. "/Modules/CompanionExport.lua")
dofile(ADDON .. "/Modules/CompanionImport.lua")
dofile(ADDON .. "/Modules/WinterVeil.lua")
local Import, WV = GuildOS.CompanionImport, GuildOS.WinterVeil

local function pack(fmt, t)
  return fmt .. ":" .. LibDeflate:EncodeForPrint(LibDeflate:CompressDeflate(GuildOS.Companion.EncodeJson(t)))
end
local function veil(extra)
  local v = { year = 2025, joinUntil = NOW + 86400, wrapUntil = NOW + 5 * 86400, openAt = NOW + 6 * 86400, reassignDays = 3,
              drawn = false, chimney = 60, guildKey = "us:Curva Mor", counts = { entrants = 5, wrapped = 3, pairs = 5, opened = 0 },
              entrants = { { key = "Thalindra-Nightslayer", wrapped = true } } }
  for k, x in pairs(extra or {}) do v[k] = x end
  return v
end
local function gildString(v, at)
  return pack("GOSGILD1", { fmt = "GOSGILD1", v = 1, guild = GUILD, realm = "Nightslayer", at = at or NOW - 60, veil = v })
end
local function inbox(v, at)
  GuildOSInbox = v and { gildString(v, at) } or {}
  Import._blockRaw, Import._veilRaw = nil, nil
end
local NIL = {}
local function payload(extra)
  local p = { y = 2025, j = NOW + 86400, w = NOW + 5 * 86400, o = NOW + 6 * 86400, r = 3, d = false, at = NOW - 60 }
  for k, x in pairs(extra or {}) do if x == NIL then p[k] = nil else p[k] = x end end
  return p
end
local function env(act, data) return { v = 2, id = tostring(math.random(1, 1e9)), dom = "veilev", act = act, data = data } end
local function hear(act, data, sender) handlers.veilev(env(act, data), sender) end

-- Initialize registers the handlers; its timers need the game's (none here).
GuildOS.Compat.After = function() end
GuildOS.Compat.NewTicker = function() end
WV:Initialize()
check(type(handlers.veilev) == "function" and type(handlers.veil) == "function", "the module listens on its new domain, and still on the old one")

-- ── 1. The officer's side: only the public part, once per change ───────
amOfficer = true
inbox(veil({ reveal = { { giver = "Kaelthos-Nightslayer", to = "Chehul-Nightslayer", scene = "cabin", rarity = "epic" } } }))
check(WV:InboxEvent() and Import:WinterVeilAt() == NOW - 60, "the inbox's event and its block's time")
published = {}
check(WV:ShareIfChanged() == true and #published == 1, "an officer holding the event tells the guild")
local sent = published[1]
check(sent.dom == "veilev" and sent.act == "event", "on its own domain")
do
  local allowed = { y = true, j = true, w = true, o = true, r = true, m = true, d = true, at = true }
  local extra = {}
  for k in pairs(sent.data) do if not allowed[k] then extra[#extra + 1] = k end end
  check(#extra == 0, "only the public fields go: " .. table.concat(extra, ","))
  local wire = LibSerialize:Serialize(sent.data)
  check(not wire:find("Thalindra", 1, true) and not wire:find("Kaelthos", 1, true) and not wire:find("Curva", 1, true)
    and not wire:find("cabin", 1, true), "never an entrant, a giver, a receiver, a scene or the guild's key")
  check(sent.data.y == 2025 and sent.data.j == NOW + 86400 and sent.data.w == NOW + 5 * 86400 and sent.data.o == NOW + 6 * 86400
    and sent.data.r == 3 and sent.data.d == false and sent.data.at == NOW - 60, "the dates, the term, the state and the block's time")
end
check(WV:ShareIfChanged() == false and #published == 1, "the same event is not said again")
inbox(veil({ drawn = true }), NOW - 30)
check(WV:ShareIfChanged() == true and #published == 2 and published[2].data.d == true, "a changed event is said again")
amOfficer = false
inbox(veil({ drawn = true, chimney = 70 }), NOW - 10)
check(WV:ShareIfChanged() == false and #published == 2, "a member with the event in its inbox never tells the guild")
amOfficer = true
inbox(veil({ minRankIndex = 2 }), NOW - 5)
check(WV:ShareIfChanged() == true and published[#published].data.m == 2, "the minimum rank goes when the site says one")
inbox(nil)
amOfficer = false

-- ── 2. The member's side: an officer's broadcast shows the tab ──────────
GuildOS.db.veilSync = nil
check(WV:Event() == nil, "no inbox, nothing heard: no event")
local cond
do
  GuildOS.UI = {}
  GuildOS.UI.RegisterFeature = function(_, def) if def.id == "winterveil" then cond = def.condition end end
  local okF = pcall(dofile, ADDON .. "/UI/Features.lua")
  check(cond ~= nil, "the Winter Veil tab's condition (Features loaded: " .. tostring(okF) .. ")")
end
check(cond() == false, "so no tab")
hear("event", payload(), "Thalindra-Nightslayer")
local e = WV:Event()
check(e and e.synced and e.year == 2025 and e.openAt == NOW + 6 * 86400, "an officer's broadcast reaches the member")
check(cond() == true, "and the tab appears")
check(GuildOS.db.veilSync and GuildOS.db.veilSync.guild == GUILD and GuildOS.db.veilSync.at == NOW - 60, "kept per guild, with its block's time")
check(e.counts.entrants == 0 and e.entrants == nil and e.reveal == nil and e.guildKey == nil, "with no counts, entrants or chain")
check(WV.PhaseOf(e, NOW) == "joining" and WV:Join(false) == true, "the member joins from the game, as today")
check(published[#published].dom == "veil" and published[#published].act == "join", "the join goes on the old channel, unchanged")
check(WV:Wrap("x", "tree", "") == false, "wrapping stays on the site")

-- ── 3. Trust: an officer by the guild's ranks, and nobody else ────────
GuildOS.db.veilSync = nil
hear("event", payload(), "Somebody-Nightslayer")
check(WV:Event() == nil and GuildOS.db.veilSync == nil, "a sender who is not an officer is ignored")
hear("event", payload(), nil)
check(WV:Event() == nil, "no sender: ignored")
do
  local stub = GuildOS.SyncService
  dofile(ADDON .. "/Modules/SyncService.lua")
  local SS = GuildOS.SyncService
  check(SS.OFFICER_DOMAINS.veilev and SS.MEMBER_ACTIONS.veilev.ask and not SS.MEMBER_ACTIONS.veilev.event,
    "the sync knows the domain: the event an officer's, the ask a member's")
  check(not SS:Validate(env("event", payload()), "Somebody-Nightslayer", "GUILD"), "the sync drops a member's event")
  check(SS:Validate(env("event", payload()), "Thalindra-Nightslayer", "GUILD"), "and takes an officer's")
  check(not SS:Validate(env("event", payload()), "Thalindra-Nightslayer", "WHISPER"), "but never in a whisper")
  check(SS:Validate(env("ask", {}), "Somebody-Nightslayer", "GUILD"), "a member may ask")
  -- A client before this: the domain is no officer domain there and nobody handles it, so it ends quietly.
  SS.handlers = {}
  SS.OFFICER_DOMAINS.veilev, SS.MEMBER_ACTIONS.veilev = nil, nil
  local raw = LibSerialize:Serialize(env("event", payload()))
  check(pcall(SS.OnEnvelope, SS, "Thalindra-Nightslayer", raw, "GUILD"), "an old client drops the new domain without an error")
  local oldEnv = env("event", payload()); oldEnv.dom = "veil"
  check(pcall(WV.OnEnvelope, WV, oldEnv, "Thalindra-Nightslayer") and GuildOS.db.veilSync == nil,
    "and the old domain's handler reads past an act it does not know")
  GuildOS.SyncService = stub
end

-- ── 4. A malformed or old message is ignored ──────────────────────────
local bad = {
  { "a date as a string", payload({ j = "soon" }) },
  { "a fractional date", payload({ w = NOW + 0.5 }) },
  { "NaN", payload({ o = 0 / 0 }) },
  { "infinity", payload({ at = math.huge }) },
  { "no year", payload({ y = NIL }) },
  { "a year the site never sends", payload({ y = 1999 }) },
  { "dates outside the event's year", payload({ y = 2023 }) },
  { "joining after wrapping", payload({ j = NOW + 6 * 86400 }) },
  { "wrapping after the opening", payload({ w = NOW + 7 * 86400 }) },
  { "equal dates", payload({ w = NOW + 86400 }) },
  { "a term past seven days", payload({ r = 30 }) },
  { "no term", payload({ r = NIL }) },
  { "a state that is not a boolean", payload({ d = "yes" }) },
  { "no state", payload({ d = NIL }) },
  { "a rank past the game's ten", payload({ m = 12 }) },
  { "a rank as a string", payload({ m = "1" }) },
  { "no block time", payload({ at = NIL }) },
  { "a block from the future", payload({ at = NOW + 3600 }) },
  { "a block older than a week", payload({ at = NOW - 8 * 86400 }) },
  { "an event over two weeks ago", payload({ y = 2025, j = NOW - 40 * 86400, w = NOW - 30 * 86400, o = NOW - 20 * 86400, at = NOW - 86400 }) },
  { "an event of half a year", payload({ j = NOW - 170 * 86400 }) },
}
for _, b in ipairs(bad) do
  GuildOS.db.veilSync = nil
  hear("event", b[2], "Thalindra-Nightslayer")
  check(GuildOS.db.veilSync == nil and WV:Event() == nil, "ignored: " .. b[1])
end
for _, junk in ipairs({ "string", 42, true }) do
  check(pcall(hear, "event", junk, "Thalindra-Nightslayer") and GuildOS.db.veilSync == nil, "ignored: a payload that is a " .. type(junk))
end
check(pcall(WV.OnSyncEnvelope, WV, "junk", "Thalindra-Nightslayer"), "an envelope that is not one: no error")
hear("event", payload({ extra = "ignored", m = 3 }), "Thalindra-Nightslayer")
check(WV:Event() and WV:Event().minRankIndex == 3 and WV:Event().extra == nil, "a field it does not know is read past")
myRank = 4
check(not WV:MyRankAllows() and WV:Join(true) == false, "below the minimum rank the game does not offer to join")
myRank = 2
check(WV:MyRankAllows(), "at it, it does")
myRank = 4

-- An older block never replaces a newer one.
GuildOS.db.veilSync = nil
hear("event", payload({ at = NOW - 60, d = true }), "Thalindra-Nightslayer")
hear("event", payload({ at = NOW - 3600, d = false }), "Kaelthos-Nightslayer")
check(WV:Event().drawn == true, "an older block is ignored")
hear("event", payload({ at = NOW - 10, d = false, j = NOW + 2 * 86400 }), "Kaelthos-Nightslayer")
check(WV:Event().drawn == false and WV:Event().joinUntil == NOW + 2 * 86400, "a newer one replaces it")

-- ── 5. The inbox always wins ───────────────────────────────────────────
inbox(veil({ joinUntil = NOW + 3 * 86400, chimney = 42 }))
check(WV:Event().chimney == 42 and not WV:Event().synced and WV:Event().joinUntil == NOW + 3 * 86400, "the inbox's event wins over the one heard")
hear("event", payload({ at = NOW - 1 }), "Thalindra-Nightslayer")
check(not WV:Event().synced, "even when the one heard is newer")
inbox(nil)
check(WV:Event().synced, "and without it the one heard shows again")
GuildOS.db.settings.companion = false
inbox(veil({ chimney = 42 }))
check(WV:Event().synced, "a companion switched off is no inbox")
GuildOS.db.settings.companion = true
inbox(nil)

-- ── 6. Expiry, and another guild ──────────────────────────────────────
GuildOS.db.veilSync = nil
hear("event", payload({ at = NOW - 60 }), "Thalindra-Nightslayer")
check(WV:Event() ~= nil, "held")
local was = NOW
NOW = was - 60 + 7 * 86400 + 1
check(WV:Event() == nil and GuildOS.db.veilSync == nil, "dropped once its block is older than a week")
NOW = was
hear("event", payload({ at = NOW - 60, j = NOW - 5 * 86400, w = NOW - 86400, o = NOW, d = true }), "Thalindra-Nightslayer")
check(WV:Event() and WV.PhaseOf(WV:Event(), NOW) == "open", "an event at its opening is held")
GuildOS.db.veilSync.at = NOW + 15 * 86400 - 60   -- as if an officer kept telling it, block after block
NOW = was + 14 * 86400 + 1
check(WV:Event() == nil and GuildOS.db.veilSync == nil, "and dropped two weeks past the opening, however fresh")
NOW = was
hear("event", payload(), "Thalindra-Nightslayer")
guildName = nil
check(WV:Event() == nil and GuildOS.db.veilSync ~= nil, "while the game answers no guild it is kept, not shown")
guildName = "Another Guild"
check(WV:Event() == nil and GuildOS.db.veilSync == nil, "in another guild it is dropped")
guildName = GUILD
hear("event", payload(), "Thalindra-Nightslayer")
check(WV:Event() ~= nil, "the guild's name with other capitals is the same guild")
guildName = "CURVA-MOR"
check(WV:Event() ~= nil, "(SameGuildName)")
guildName = GUILD

-- ── 7. Ask and answer, one client ─────────────────────────────────────
GuildOS.db.veilSync = nil
published = {}
WV._asked, WV._askHeard = nil, nil
check(WV:Ask() == true and #published == 1 and published[1].act == "ask", "a member with no event asks")
check(WV:Ask() == false and #published == 1, "once a session")
WV._asked = nil
hear("event", payload(), "Thalindra-Nightslayer")
check(WV:Ask() == false and #published == 1, "a member holding an event does not ask")
GuildOS.db.veilSync = nil
WV._asked = nil
hear("ask", {}, "Other-Nightslayer")
check(WV:Ask() == false and #published == 1, "nor one who just heard somebody else ask: the answer goes to all")
-- An officer answers (no timer here: at once); a member never does.
published = {}
amOfficer = false
WV._askers, WV._answerPending = nil, nil
inbox(veil())
hear("ask", {}, "Asker-Nightslayer")
check(#published == 0, "a member does not answer, even holding the event")
amOfficer = true
WV._heard = nil
hear("ask", {}, "Asker-Nightslayer")
check(#published == 1 and published[1].act == "event", "an officer holding the event answers")
hear("ask", {}, "Asker-Nightslayer")
check(#published == 1, "one sender's asks are answered once a minute")
inbox(nil)
amOfficer = false

-- ── 8. Forty clients: the ask and the answers do not storm ────────────
-- Each client is its own copy of the addon (its own GuildOS, db, inbox and clock readers), loaded in its own
-- environment; one virtual clock and one guild channel (every message to everyone else, 200 ms later).
do
  local simT = 0
  local queue = {}
  local function at(t, fn) queue[#queue + 1] = { t = t, fn = fn, n = #queue } end
  local function run(untilT)
    while true do
      table.sort(queue, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.n < b.n end)
      local q = queue[1]
      if not q or q.t > untilT then break end
      table.remove(queue, 1)
      simT = q.t
      q.fn()
    end
    simT = untilT
  end
  local BASE = NOW
  local clients, byName = {}, {}
  local counts = {}
  local function count(dom, act) local k = dom .. "/" .. act; counts[k] = (counts[k] or 0) + 1 end
  local gild = gildString(veil(), BASE - 60)
  local simOfficers = {}

  local function makeClient(name, officer, withInbox)
    local E = setmetatable({}, { __index = _G })
    E._G = E
    E.GetServerTime = function() return BASE + math.floor(simT) end
    E.GetTime = function() return simT end
    E.GetGuildInfo = function() return GUILD, officer and "Officer" or "Member", officer and 1 or 4 end
    E.UnitName = function() return name end
    E.GuildOSInbox = withInbox and { gild } or {}
    local G = {
      VERSION = "1.42.0",
      L = setmetatable({}, { __index = function(_, k) return k end }),
      db = { settings = { companion = withInbox } },
      Client = { isAnniversary = true, defaultRaidSize = 25 },
      State = {},
    }
    G.Compat = {
      PlayerName = function() return name end,
      HasTimer = function() return true end,
      After = function(d, fn) at(simT + d, fn) end,
      NewTicker = function() end,
      RegisterEvent = function() end,
    }
    function G:GetSetting(k) return self.db.settings[k] end
    function G:SafeCall(fn, ...) return pcall(fn, ...) end
    function G:Print() end
    function G:IsOfficer() return officer end
    function G:IsOfficerByName(n) return simOfficers[n] == true end
    function G:StillOnGuildDB() return true end
    local c = { name = name, officer = officer, G = G, handlers = {} }
    G.SyncService = {
      On = function(_, dom, fn) c.handlers[dom] = fn end,
      Publish = function(_, dom, act, data)
        count(dom, act)
        if not officer and act == "event" then counts.memberEvent = (counts.memberEvent or 0) + 1 end
        local wire = LibSerialize:Serialize(data)
        at(simT + 0.2, function()
          for _, other in ipairs(clients) do
            local h = other ~= c and other.handlers[dom]
            if h then
              local _, copy = LibSerialize:Deserialize(wire)
              h({ v = 2, id = "x", dom = dom, act = act, data = copy }, name)
            end
          end
        end)
        return "id"
      end,
    }
    E.GuildOS = G
    for _, f in ipairs({ "/Core/Utils.lua", "/Modules/CompanionExport.lua", "/Modules/CompanionImport.lua", "/Modules/WinterVeil.lua" }) do
      local chunk = assert(loadfile(ADDON .. f))
      setfenv(chunk, E)
      chunk()
    end
    c.WV = G.WinterVeil
    clients[#clients + 1] = c
    byName[name] = c
    if officer then simOfficers[name] = true end
    return c
  end

  math.randomseed(437)
  -- Four officers with the companion, online long before; thirty-six members without it log in together.
  for i = 1, 4 do makeClient("Officer" .. i .. "-Nightslayer", true, true) end
  for _, c in ipairs(clients) do at(math.random() * 10, function() c.WV:Initialize() end) end
  run(500)
  -- Two officers whose timers fall within the channel's delay of each other may both speak; never all four.
  check((counts["veilev/event"] or 0) >= 1 and (counts["veilev/event"] or 0) <= 2,
    "four officers logging in tell the guild once or twice, not four times: " .. tostring(counts["veilev/event"]))
  check(byName["Officer2-Nightslayer"].WV:Event() ~= nil, "officers hold the event")
  counts = {}
  local members = {}
  for i = 1, 36 do members[i] = makeClient("Member" .. i .. "-Nightslayer", false, false) end
  for _, m in ipairs(members) do at(500 + math.random() * 5, function() m.WV:Initialize() end) end
  run(1000)
  local asks, events = counts["veilev/ask"] or 0, counts["veilev/event"] or 0
  check(asks >= 1, "a member with no event asks")
  check(asks <= 4, "thirty-six members logging in together ask a few times, not thirty-six: " .. asks)
  check(events >= 1 and events <= 3, "four officers answer once or so, not once per ask each: " .. events)
  check((counts.memberEvent or 0) == 0, "no member answers")
  local got = 0
  for _, m in ipairs(members) do if m.WV:Event() and m.WV:Event().synced then got = got + 1 end end
  check(got == 36, "every member holds the event: " .. got)
  check(asks + events <= 6, "forty clients, at most six messages in all: " .. (asks + events))
  -- Members logging in one by one, a few minutes apart: each asks once and gets one answer.
  counts = {}
  for i = 1, 4 do
    local m = makeClient("Late" .. i .. "-Nightslayer", false, false)
    at(simT + i * 120, function() m.WV:Initialize() end)
  end
  run(simT + 1200)
  check((counts["veilev/ask"] or 0) == 4 and (counts["veilev/event"] or 0) <= 2 * 4, "a late member asks once and hears one or two answers, not four: "
    .. tostring(counts["veilev/ask"]) .. " asks, " .. tostring(counts["veilev/event"]) .. " answers")
  for i = 1, 4 do check(byName["Late" .. i .. "-Nightslayer"].WV:Event() ~= nil, "late member " .. i .. " holds the event") end
  -- A member who spams asks: answered once a minute, by one officer.
  counts = {}
  local spam = byName["Member1-Nightslayer"]
  for k = 1, 30 do at(simT + k, function() spam.G.SyncService:Publish("veilev", "ask", {}) end) end
  run(simT + 40)
  check((counts["veilev/event"] or 0) <= 2, "thirty asks in thirty seconds from one member: at most two answers: " .. tostring(counts["veilev/event"]))
end

print(string.format("veil-sync: %d checks passed", checks))
