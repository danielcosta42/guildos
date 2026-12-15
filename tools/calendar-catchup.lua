-- A calendar event reaches the members who were offline when it was made, run against the real Core/Core.lua,
-- Core/Compat.lua, Core/Utils.lua, Modules/CommSystem.lua, Modules/SyncService.lua and Modules/Calendar.lua.
--
-- An event was published once, at its creation, and nothing sent it again: a member who logged in later never had
-- it. A member now asks at login ("ask"), an officer (or the event's creator, for their own) answers with the upcoming
-- events at the revision it holds, and an officer sends them once at start-up. The same revision never overwrites
-- what a client has: a newer edit, a cancel, a delete or the answers.
--
-- The signups (section 5): one live message each, so a member offline then never had them. Each event's catch-up
-- now carries its answers ("rsvps"), cut small, merged per player by stamp: never older over newer, nobody taken out.
--
-- Every client is its own session (its own db, Calendar, dedup set and paced queue) on one virtual clock; a message
-- reaches each client online a moment later.
--
--   luajit -e 'ADDON="."' tools/calendar-catchup.lua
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

math.randomseed(522)

-- ── The clock and the timers ───────────────────────────────────────────
local vt, seq = 0, 0
local BASE = 1800000000
local queue = {}
local cur                                    -- the client whose code runs now
time, date = os.time, os.date
function GetServerTime() return BASE + math.floor(vt) end
function GetTime() return vt end
local function schedule(delay, fn, c)
  seq = seq + 1
  c = c or cur
  queue[#queue + 1] = { at = vt + delay, seq = seq, c = c, session = c and c.session, fn = fn }
end
C_Timer = { After = function(d, fn) schedule(d, fn) end,
            NewTicker = function() return { Cancel = function() end } end }

DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function CreateFrame()
  local f = { scripts = {} }
  function f:RegisterEvent() end
  function f:SetScript(k, fn) self.scripts[k] = fn end
  if cur then cur.frames[#cur.frames + 1] = f end
  return f
end
function hooksecurefunc() end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetRealmName() return "Realm" end
function UnitClass() return "Mage", "MAGE" end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}

-- ── The guild ──────────────────────────────────────────────────────────
local ROSTER = {}
function UnitName() return cur and cur.name or "Nobody" end
function IsInGuild() return true end
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i) local r = ROSTER[i]; if r then return r[1], "Rank", r[2] end end
function GetGuildInfo() if cur then return "Guild", "Rank", cur.rank end end

-- The wire: serialized tables are kept by key, and the encoding hands strings back as is.
local registry, store, n = {}, {}, 0
LibStub = setmetatable({ NewLibrary = function(_, k) registry[k] = registry[k] or {}; return registry[k] end,
  GetLibrary = function(_, k) return registry[k] end },
  { __call = function(_, k) registry[k] = registry[k] or {}; return registry[k] end })
LibStub("GuildOS-LibSerialize").Serialize = function(_, t) n = n + 1; store["s" .. n] = t; return "s" .. n end
LibStub("GuildOS-LibSerialize").Deserialize = function(_, s) if store[s] then return true, store[s] end return false end
LibStub("GuildOS-LibDeflate").DecodeForWoWAddonChannel = function(_, s) return s end
LibStub("GuildOS-LibDeflate").DecompressDeflate = function(_, s) return s end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/CommSystem.lua")
dofile(ADDON .. "/Modules/SyncService.lua")
local CS, SS = GuildOS.CommSystem, GuildOS.SyncService
CS.pendingMessages = CS.pendingMessages or {}

-- ── The clients ────────────────────────────────────────────────────────
local clients = {}
local LATENCY = 0.4

local function use(c)
  if cur == c then return end
  if cur then cur.seen, cur.seenCount, cur.paced = SS.seenIds, SS.seenCount, SS._paced end
  cur = c
  GuildOS.db = c.db
  SS.seenIds, SS.seenCount, SS._paced = c.seen, c.seenCount, c.paced
  GuildOS.Calendar = c.cal
  SS.handlers.event = c.cal and function(env, s) c.cal:OnSync(env, s) end or nil
end

-- A fresh session: its db kept, everything else new; the roster is read at once.
local function login(c)
  c.online, c.session, c.frames = true, (c.session or 0) + 1, {}
  c.seen, c.seenCount, c.paced, c.cal = {}, 0, nil, nil
  cur = nil
  use(c)
  SS:Initialize()
  dofile(ADDON .. "/Modules/Calendar.lua")
  c.cal = GuildOS.Calendar
  c.cal:Initialize()
  use(c)
  SS.handlers.event = function(env, s) c.cal:OnSync(env, s) end
  for _, f in ipairs(c.frames) do
    if f.scripts.OnEvent then f.scripts.OnEvent(f, "GUILD_ROSTER_UPDATE") end
  end
  if GuildOS:IsOfficer() then c.cal:ResendUpcoming() end   -- OFFICER_START (Core/Core.lua)
end

local function logout(c) c.online = false end

local function newClient(name, rank)
  ROSTER[#ROSTER + 1] = { name, rank }
  local c = { name = name, rank = rank, db = { settings = { officerMaxRank = 1 } }, online = false }
  clients[#clients + 1] = c
  return c
end

-- What went on the wire, by envelope action.
local sentBy = {}
local function resetCount() sentBy = {} end
local function sentTotal() local t = 0; for _, k in pairs(sentBy) do t = t + k end; return t end

CS.SendMessage = function(_, msgType, data)
  local env = store[data]
  local act = type(env) == "table" and env.act or msgType
  if type(env) == "table" and env.act == "update" and type(env.data) == "table" and env.data.catchup then
    act = "catchup"
  end
  sentBy[act] = (sentBy[act] or 0) + 1
  local from = cur
  for _, c in ipairs(clients) do
    if c ~= from and c.online then
      schedule(LATENCY, function()
        if c.online then CS:OnMessageReceived("S:" .. msgType .. ":" .. data, "GUILD", from.name) end
      end, c)
    end
  end
end

-- Runs every timer and delivery due up to `secs` from now, in order, each as its own client.
local function run(secs)
  local stop = vt + secs
  while true do
    table.sort(queue, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.seq < b.seq end)
    local item = queue[1]
    if not item or item.at > stop then break end
    table.remove(queue, 1)
    if item.c == nil or (item.c.online and item.c.session == item.session) then
      vt = item.at
      if item.c then use(item.c) end
      item.fn()
    end
  end
  vt = stop
end

local function has(c, id) return c.db.calendar.events[id] ~= nil end

-- ── 1. The GM makes a raid while a member is offline; the member logs in and gets it ─────────────
local gm = newClient("Gm", 0)
local mem = newClient("Mem", 5)
login(gm)
run(120)                                     -- the GM's own start-up is over
use(gm)
local raid = gm.cal:Create("Molten Core", BASE + 3 * 86400, 40, "", "RAID")
check(raid and has(gm, raid.id), "the GM made the raid")
local raidRev = SS:GetRevision("event", raid.id)
check(raidRev == 1, "at revision 1")
run(5)
check(mem.db.calendar == nil, "the member was offline: nothing reached them")

resetCount()
login(mem)
run(90)
check(has(mem, raid.id), "the member logged in and got the raid")
use(mem)
check(SS:GetRevision("event", raid.id) == raidRev, "at the GM's revision, not a new one")
use(gm)
check(SS:GetRevision("event", raid.id) == raidRev, "and the GM's revision did not move")
check(sentBy.ask == 1, "the member asked once")
check(sentBy.catchup == 1 and sentTotal() == 2, "one answer, one event: two messages in all")

-- A raid made by a creator who is not an officer is sent by its creator; the GM, who missed it too, gets it.
logout(mem)
local maker = newClient("Maker", 4)
gm.db.settings.eventMaxRank = 4
login(maker)
maker.db.settings.eventMaxRank = 4
run(90)
check(has(maker, raid.id), "the creator caught up too")
use(maker)
logout(gm)
local own = maker.cal:Create("Ragefire run", BASE + 2 * 86400, 5, "", "DUNGEON")
check(own ~= nil, "a creator who is no officer made a dungeon run while the GM was offline")
run(5)
mem.db.settings.eventMaxRank = 4
login(gm)
login(mem)
run(90)
check(has(gm, own.id) and has(mem, own.id), "the creator's own event reached the GM and the member at login")
logout(maker)
logout(gm)
logout(mem)
run(120)

-- ── 2. A member's create for an officer's event is dropped; so is a member's re-share of it ───────
local fresh = newClient("Fresh", 6)
login(fresh)
run(1)
logout(fresh)
use(mem)
local forged = { v = 2, id = "forged1", dom = "event", act = "create", rev = 9,
                 data = { event = { id = "evil", title = "Fake raid", when = BASE + 86400, author = "Gm" } } }
check(not SS:Validate(forged, "Fresh", "GUILD"), "a member who creates no events: the wire drops the create")
use(fresh)
fresh.db.settings.eventMaxRank = 4
forged.rev = 10
local raw = LibStub("GuildOS-LibSerialize"):Serialize(forged)
CS:OnMessageReceived("S:SV:" .. raw, "GUILD", "Mem")         -- Mem's rank 5 creates nothing here
check(fresh.db.calendar.events.evil == nil, "a member's create is dropped")
local copy = { v = 2, id = "forged2", dom = "event", act = "create", rev = 10,
               data = { event = { id = raid.id, title = "Molten Core", when = raid.when, author = "Gm" } } }
CS:OnMessageReceived("S:SV:" .. LibStub("GuildOS-LibSerialize"):Serialize(copy), "GUILD", "Maker")
check(fresh.db.calendar.events[raid.id] == nil, "a creator's create of the GM's event is dropped (MayWriteRemote)")
local reshare = { v = 2, id = "forged3", dom = "event", act = "update", rev = raidRev,
                  data = { event = { id = raid.id, title = "Molten Core", when = raid.when, author = "Gm" }, catchup = true } }
CS:OnMessageReceived("S:SV:" .. LibStub("GuildOS-LibSerialize"):Serialize(reshare), "GUILD", "Maker")
check(fresh.db.calendar.events[raid.id] == nil, "and so is a creator's re-send of it")
CS:OnMessageReceived("S:SV:" .. LibStub("GuildOS-LibSerialize"):Serialize(
  { v = 2, id = "forged4", dom = "event", act = "update", rev = raidRev, data = reshare.data }), "GUILD", "Mem")
check(fresh.db.calendar.events[raid.id] == nil, "and a member's")

-- A client before this drops the ask, and takes a catch-up as any update.
local ask = { v = 2, id = "ask1", dom = "event", act = "ask", data = {} }
check(SS:Validate(ask, "Mem", "GUILD"), "this client takes a member's ask")
local member = SS.MEMBER_ACTIONS.event
SS.MEMBER_ACTIONS.event = { rsvp = true }
check(not SS:Validate(ask, "Mem", "GUILD"), "a client before this drops it")
SS.MEMBER_ACTIONS.event = member
CS:OnMessageReceived("S:SV:" .. LibStub("GuildOS-LibSerialize"):Serialize(
  { v = 2, id = "gmup", dom = "event", act = "update", rev = raidRev, data = reshare.data }), "GUILD", "Gm")
check(fresh.db.calendar.events[raid.id] ~= nil, "the GM's catch-up is an ordinary update: taken")

-- ── 3. A re-send at the same revision keeps the answers, the cancel and the tombstone ────────────
use(fresh)
local function resend(id, rev, extra)
  local ev = { id = id, title = "Sent again", when = BASE + 86400 * 3, author = "Gm", size = 40 }
  local env = { v = 2, id = "re" .. id .. rev .. tostring(extra or ""), dom = "event", act = "update", rev = rev,
                data = { event = ev, catchup = true } }
  CS:OnMessageReceived("S:SV:" .. LibStub("GuildOS-LibSerialize"):Serialize(env), "GUILD", "Gm")
end
local E = fresh.db.calendar.events[raid.id]
E.rsvps = { ["Mem-Realm"] = { status = "yes", role = "TANK", name = "Mem" } }
resend(raid.id, raidRev)
E = fresh.db.calendar.events[raid.id]
check(E.title == "Molten Core", "the same revision changes nothing")
check(E.rsvps["Mem-Realm"] and E.rsvps["Mem-Realm"].status == "yes", "the answers stay")
check(SS:GetRevision("event", raid.id) == raidRev, "and the revision")

fresh.db.calendar.events.c1 = { id = "c1", title = "Cancelled", when = BASE + 86400, canceled = true,
                                rsvps = { ["Mem-Realm"] = { status = "no" } } }
SS:SetRevision("event", "c1", 3)
resend("c1", 2)
resend("c1", 3)
check(fresh.db.calendar.events.c1.canceled == true and fresh.db.calendar.events.c1.title == "Cancelled",
  "a cancelled event stays cancelled under an older or the same revision")
check(fresh.db.calendar.events.c1.rsvps["Mem-Realm"].status == "no", "with its answers")

fresh.db.calendar.deleted.d1 = GetServerTime()
SS:SetRevision("event", "d1", 4)
resend("d1", 4)
resend("d1", 3, "b")
check(fresh.db.calendar.events.d1 == nil and fresh.db.calendar.deleted.d1 ~= nil, "a deleted event is not brought back")
fresh.db.calendar.deleted.d2 = GetServerTime()
resend("d2", 7)
check(fresh.db.calendar.events.d2 == nil, "not even under a revision this client never saw")

-- An answer that came before its event waits for it, and the event keeps it.
local rsvp = { v = 2, id = "rs1", dom = "event", act = "rsvp", data = { id = "late1", status = "yes", role = "HEALER" } }
CS:OnMessageReceived("S:SV:" .. LibStub("GuildOS-LibSerialize"):Serialize(rsvp), "GUILD", "Mem")
check(fresh.db.calendar.events.late1 == nil, "the answer alone makes no event")
resend("late1", 1)
local late = fresh.db.calendar.events.late1
check(late and late.rsvps["Mem-Realm"] and late.rsvps["Mem-Realm"].role == "HEALER", "the event, once here, has the answer")
resend("late1", 2)
check(fresh.db.calendar.events.late1.rsvps["Mem-Realm"] ~= nil, "and keeps it through an edit")
CS:OnMessageReceived("S:SV:" .. LibStub("GuildOS-LibSerialize"):Serialize(
  { v = 2, id = "rs2", dom = "event", act = "rsvp", data = { id = "d1", status = "yes" } }), "GUILD", "Mem")
check(fresh.cal._heldRsvps == nil or fresh.cal._heldRsvps.d1 == nil, "an answer for a deleted event is not kept")

-- The officer's start-up re-send: once, at the revisions held; a second officer who heard it stays quiet.
logout(fresh)
run(120)

-- ── 4. Forty members log in together: the messages are few, and everybody has every event ───────
-- Two officers online with three upcoming raids; 40 members who never had them log in within ten seconds.
local off = newClient("Off", 1)
login(gm)
login(off)
run(120)
use(gm)
local r2 = gm.cal:Create("Onyxia", BASE + 4 * 86400, 40, "", "RAID")
local r3 = gm.cal:Create("Zul'Gurub", BASE + 5 * 86400, 20, "", "RAID")
run(5)
check(has(off, raid.id) and has(off, r2.id) and has(off, r3.id), "the second officer has the three raids")
local ids = { raid.id, r2.id, r3.id, own.id }
local crowd = {}
for i = 1, 40 do crowd[i] = newClient("Raider" .. i, 5) end
resetCount()
local loginAt = {}
for i, c in ipairs(crowd) do
  loginAt[i] = math.random() * 10
  schedule(loginAt[i], function() login(c) end, nil)
end
run(180)
local missing = 0
for _, c in ipairs(crowd) do
  for _, id in ipairs(ids) do if not has(c, id) then missing = missing + 1 end end
end
check(missing == 0, "every one of the 40 has every upcoming event (" .. missing .. " missing)")
local asks, answers = sentBy.ask or 0, sentBy.catchup or 0
print(string.format("40 logins: %d asks, %d catch-up updates, %d messages in all", asks, answers, sentTotal()))
check(asks >= 1 and asks <= 6, "a handful of asks, not 40 (" .. asks .. ")")
check(answers % #ids == 0, "each answer carries the upcoming events")
check(answers <= 2 * asks * #ids, "at most one officer's answer per ask, and usually fewer (" .. answers .. ")")
check(sentTotal() == asks + answers, "nothing else went on the wire")
check(sentTotal() <= 40, "bounded: " .. sentTotal() .. " messages for 40 logins")

-- The same 40 log in again a while later: the same bound.
for _, c in ipairs(crowd) do logout(c) end
run(300)
resetCount()
for _, c in ipairs(crowd) do schedule(math.random() * 10, function() login(c) end, nil) end
run(180)
check(sentTotal() <= 40, "and again on the next night: " .. sentTotal())

-- An officer's start-up: members online get a raid they missed; the second officer, a moment later, stays quiet.
use(gm)
logout(off)
for _, c in ipairs(crowd) do logout(c) end
run(5)
local r4 = gm.cal:Create("Blackwing Lair", BASE + 6 * 86400, 40, "", "RAID")
logout(gm)
for i = 1, 5 do crowd[i].online = true end   -- online all along: no new session, no ask
run(5)
check(not has(crowd[1], r4.id), "made while they were offline")
resetCount()
login(gm)
run(60)
login(off)
run(120)
check(has(crowd[1], r4.id) and has(crowd[5], r4.id), "the GM's start-up re-send brought it")
check(has(off, r4.id), "to the officer as well, at their login")
use(gm)
local upcoming = #gm.cal:Resendable()
local resends = sentBy.catchup or 0
-- The GM's start-up, its answer to the officer's ask, and the officer's own start-up (four it held, r4 missed).
check(resends >= upcoming and resends <= 3 * upcoming, "a few bursts of the upcoming events (" .. resends .. ")")
check(sentBy.ask == 2 and sentTotal() == resends + 2, "and the two officers' asks at login, nothing else")

-- An officer who heard another officer's catch-up in the last minute stays quiet at start-up; later it sends.
use(off)
off.cal._resent, off.cal._catchupHeard = nil, GetTime() - 10
resetCount()
off.cal:ResendUpcoming()
run(60)
check(sentTotal() == 0, "heard ten seconds ago: the start-up re-send is skipped")
use(off)
off.cal._resent, off.cal._catchupHeard = nil, GetTime() - 120
off.cal:ResendUpcoming()
run(60)
use(off)
check((sentBy.catchup or 0) == #off.cal:Resendable(), "heard two minutes ago: sent, once each")
off.cal:ResendUpcoming()
run(60)
check((sentBy.catchup or 0) == #off.cal:Resendable(), "and only once a session")

-- Two officers answer one ask: the first answer wins.
logout(off)
login(off)
run(120)
local asker = crowd[6]
logout(asker)
run(5)
resetCount()
-- Each answers after a random moment; here the GM's comes first and the officer hears it before its own is due.
local random = math.random
math.random = function(...) if select("#", ...) > 0 then return random(...) end return cur == off and 0.9 or 0.1 end
login(asker)
run(90)
math.random = random
check(sentBy.ask == 1 and (sentBy.catchup or 0) == upcoming, "one ask, two officers online: one answer ("
  .. tostring(sentBy.catchup) .. ")")
-- And the same member asking again a minute later (a /reload) is not answered again.
logout(asker)
resetCount()
login(asker)
run(60)
check(sentBy.ask == 1 and (sentBy.catchup or 0) <= upcoming, "a /reload's ask: at most one more answer")

-- ── 5. The signups travel with the catch-up ───────────────────────────
for _, c in ipairs(clients) do logout(c) end
run(300)
local signer = newClient("Signer", 5)
local late2 = newClient("Late", 5)
login(gm)
login(signer)
run(120)
use(gm)
local mc = gm.cal:Create("Temple run", BASE + 3 * 86400, 40, "", "RAID")
run(5)
check(has(signer, mc.id), "the signer has the raid")
use(signer)
signer.cal:Rsvp(mc.id, "yes", "TANK")
run(5)
use(gm)
gm.cal:Rsvp(mc.id, "tentative", "HEALER")
run(5)
local sk = "Signer-Realm"
check(gm.db.calendar.events[mc.id].rsvps[sk] and gm.db.calendar.events[mc.id].rsvps[sk].status == "yes",
  "the GM, online, got the signup live")
check(gm.db.calendar.events[mc.id].rsvps[sk].ts ~= nil, "stamped")
check(late2.db.calendar == nil, "the late member was offline for both")

-- The real serializer and compressor, apart from the mocked wire, to weigh what goes out.
local function loadLib(path)
  local env = setmetatable({ LibStub = false }, { __index = _G })
  local chunk = assert(loadfile(path))
  setfenv(chunk, env)
  return chunk()
end
local realSer = loadLib(ADDON .. "/Libs/LibSerialize.lua")
local realDef = loadLib(ADDON .. "/Libs/LibDeflate.lua")
local function wireBytes(env)
  local ser = realSer:Serialize(env)
  return #ser, #realDef:EncodeForWoWAddonChannel(realDef:CompressDeflate("SV:" .. ser))
end
local rsvpEnvs = {}
local send0 = CS.SendMessage
CS.SendMessage = function(self, msgType, data, ...)
  local env = store[data]
  if type(env) == "table" and env.act == "rsvps" then rsvpEnvs[#rsvpEnvs + 1] = env end
  return send0(self, msgType, data, ...)
end

resetCount()
login(late2)
run(90)
check(has(late2, mc.id), "the late member got the raid at login")
local lr = late2.db.calendar.events[mc.id].rsvps
check(lr[sk] and lr[sk].status == "yes" and lr[sk].role == "TANK", "and the signer's signup with it")
check(lr["Gm-Realm"] and lr["Gm-Realm"].status == "tentative", "and the GM's own")
check(sentBy.rsvps == 1, "one list for the one event that has answers (" .. tostring(sentBy.rsvps) .. ")")
check(#rsvpEnvs == 1 and rsvpEnvs[1].data.event == nil and rsvpEnvs[1].data.status == nil,
  "an \"rsvps\" carries no event and no status: no branch of a client before this reads it")

-- The receiver's merge, as an officer's list would reach it.
use(late2)
late2.db.settings.eventMaxRank = 4           -- "Maker" creates events here
local function list(id, rows, from, tag)
  local env = { v = 2, id = "rl" .. tag, dom = "event", act = "rsvps", data = { id = id, list = rows } }
  CS:OnMessageReceived("S:SV:" .. LibStub("GuildOS-LibSerialize"):Serialize(env), "GUILD", from or "Gm")
end
local now = GetServerTime()
lr[sk].ts = now - 100
list(mc.id, { { k = sk, s = "no", t = now - 200 }, { k = "Other-Realm", s = "yes", r = "DPS", c = "ROGUE", t = now - 50 } }, "Gm", 1)
lr = late2.db.calendar.events[mc.id].rsvps
check(lr[sk].status == "yes", "an older copy does not overwrite a newer answer")
check(lr["Other-Realm"] and lr["Other-Realm"].status == "yes" and lr["Other-Realm"].name == "Other",
  "a new player is added, named off the key")
list(mc.id, { { k = sk, s = "no", t = now - 10 } }, "Gm", 2)
check(lr[sk].status == "no", "a newer one wins")
check(lr["Other-Realm"] and lr["Gm-Realm"], "and the players missing from that list stay")
lr["Stampless-Realm"] = { status = "yes" }
list(mc.id, { { k = "Stampless-Realm", s = "no" } }, "Gm", 3)
check(lr["Stampless-Realm"].status == "yes", "a row with no stamp is the oldest: a tie with one held stampless keeps it")
list(mc.id, { { k = "Stampless-Realm", s = "tentative", t = now - 400 } }, "Gm", 4)
check(lr["Stampless-Realm"].status == "tentative", "and any stamp is newer than none")
list(mc.id, { { k = "Future-Realm", s = "yes", t = now + 9999 } }, "Gm", 5)
check(lr["Future-Realm"] and lr["Future-Realm"].ts <= GetServerTime(), "a stamp ahead of now is held to now")
list(mc.id, { { k = "Forged", s = "yes", t = now } }, "Mem", 6)
check(lr.Forged == nil, "a member's list is dropped at the wire")
list(mc.id, { { k = "Forged", s = "yes", t = now } }, "Maker", 7)
check(lr.Forged == nil, "and a creator's for an event not theirs")
list(mc.id, { { s = "yes" }, { k = sk }, "junk", { k = ("x"):rep(200), s = "yes" } }, "Gm", 8)
check(lr[("x"):rep(200)] == nil and lr[sk].status == "no", "bad rows are skipped")

-- The player's own signup on their own client.
use(signer)
local mine = signer.db.calendar.events[mc.id].rsvps[sk]
check(mine and mine.status == "yes", "the signer holds their own yes")
mine.ts = GetServerTime()
local env = { v = 2, id = "own1", dom = "event", act = "rsvps",
              data = { id = mc.id, list = { { k = sk, s = "no", t = mine.ts - 60 }, { k = sk, s = "no", t = mine.ts } } } }
CS:OnMessageReceived("S:SV:" .. LibStub("GuildOS-LibSerialize"):Serialize(env), "GUILD", "Gm")
check(signer.db.calendar.events[mc.id].rsvps[sk].status == "yes", "never overwritten by an older (or same-second) copy")

-- A live answer from a client before this (no stamp) is taken, stamped when it came.
use(late2)
CS:OnMessageReceived("S:SV:" .. LibStub("GuildOS-LibSerialize"):Serialize(
  { v = 2, id = "oldrs", dom = "event", act = "rsvp", data = { id = mc.id, status = "yes", role = "DPS" } }), "GUILD", "Oldie")
check(lr["Oldie-Realm"] and lr["Oldie-Realm"].status == "yes" and lr["Oldie-Realm"].ts == GetServerTime(),
  "an old-format rsvp is still taken")
-- Two live answers in one second: the second, sent after, wins.
CS:OnMessageReceived("S:SV:" .. LibStub("GuildOS-LibSerialize"):Serialize(
  { v = 2, id = "tie1", dom = "event", act = "rsvp", data = { id = mc.id, status = "no", ts = GetServerTime() } }), "GUILD", "Oldie")
check(lr["Oldie-Realm"].status == "no", "a live answer in the same second replaces the one before")

-- A list that came before its event waits for it, and the event takes it.
list("early1", { { k = sk, s = "yes", r = "TANK", t = now } }, "Gm", 9)
check(late2.db.calendar.events.early1 == nil, "a list alone makes no event")
resend("early1", 1)
local early = late2.db.calendar.events.early1
check(early and early.rsvps[sk] and early.rsvps[sk].role == "TANK", "the event, once here, has the held answers")
list("gone1", { { k = sk, s = "yes", t = now } }, "Gm", 10)
late2.db.calendar.deleted.gone2 = now
list("gone2", { { k = sk, s = "yes", t = now } }, "Gm", 11)
check(late2.cal._heldRsvps.gone2 == nil, "none held for a deleted event")

-- A client before this: a creator's list is dropped at Validate; an officer's has no branch to land in (above).
local cre = { v = 2, id = "cr1", dom = "event", act = "rsvps", data = { id = own.id, list = {} } }
check(SS:Validate(cre, "Maker", "GUILD"), "this client takes a creator's list to its handler")
local ranked = SS.RANKED_ACTIONS.event
SS.RANKED_ACTIONS.event = { create = true, update = true, cancel = true, delete = true }
check(not SS:Validate(cre, "Maker", "GUILD"), "a client before this drops it")
SS.RANKED_ACTIONS.event = ranked

-- 40 signups with long names: cut so no envelope's list passes RSVPS_BYTES, each a few wire chunks.
use(gm)
local big = gm.db.calendar.events[mc.id]
local roles, classes = { "TANK", "HEALER", "DPS" }, { "WARRIOR", "DEATHKNIGHT", "DEMONHUNTER", "PALADIN" }
for i = 1, 40 do
  local t = {}                                -- random letters: what compresses worst
  for j = 1, 12 do t[j] = string.char(97 + math.random(0, 25)) end
  local nm = string.upper(t[1]) .. table.concat(t, "", 2)
  big.rsvps[nm .. "-Areallylongrealmname"] = { status = i % 3 == 0 and "tentative" or "yes", role = roles[i % 3 + 1],
    class = classes[i % 4 + 1], name = nm .. " Surname", ts = GetServerTime() - i }
end
local chunks = gm.cal:RsvpChunks(big)
local rows, worstSer, worstWire = 0, 0, 0
for _, l in ipairs(chunks) do
  rows = rows + #l
  local est = 0
  for _, r in ipairs(l) do est = est + gm.cal.rowBytes(r) end
  check(est <= gm.cal.RSVPS_BYTES and #l <= gm.cal.RSVPS_ROWS, "each list under the budget")
  check(#realSer:Serialize(l) <= est, "the estimate is never below the real serialized size")
  local ser, wire = wireBytes({ v = 2, id = "ABCDEF12", av = "2.9.22", dom = "event", act = "rsvps",
    ts = 123456.789, pv = 1, src = "local", data = { id = mc.id, list = l, part = 1, of = #chunks } })
  worstSer, worstWire = math.max(worstSer, ser), math.max(worstWire, wire)
end
check(rows == 42, "every answer is in a list (" .. rows .. ")")
print(string.format("42 signups: %d lists, largest envelope %d bytes serialized, %d on the wire (%d chunk(s))",
  #chunks, worstSer, worstWire, math.ceil(worstWire / CS.CHUNK_SIZE)))
check(math.ceil(worstWire / CS.CHUNK_SIZE) <= 3, "each envelope is at most 3 wire chunks")
resetCount()
rsvpEnvs = {}
gm.cal:SendRsvps(big)
run(30)
check(sentBy.rsvps == #chunks and #rsvpEnvs == #chunks, "sent paced, one envelope a list")
use(late2)
local got = 0
for _ in pairs(late2.db.calendar.events[mc.id].rsvps) do got = got + 1 end
check(got >= 42, "the late member has every one of them (" .. got .. ")")
CS.SendMessage = send0

print(string.format("calendar-catchup: %d checks passed", checks))
