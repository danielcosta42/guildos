-- Points snapshots never destroy points held elsewhere, and a client that missed entries catches up (launch
-- blocker 1), run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Modules/CoreManager.lua,
-- Modules/Points.lua and Modules/SyncService.lua, with up to five clients in one state, each with its own
-- saved variables, what one publishes handed to the others and the timers run in order:
--   * a settings change carries no standings, and merges key by key: the newest edit of each key wins, an item
--     price and a named reason each on its own, a client from before's only where no edit was stamped;
--   * a snapshot's standings are taken only by a fresh install, or from a Send to guild or an answer whose
--     sender holds every op the receiver holds (op by op in the newest, bucket by bucket beyond); the extra
--     it holds is what the receiver lacked;
--   * otherwise the receiver keeps its standings, tells again what the sender lacks, answers a Send to guild
--     (never an answer: no ping-pong), and probes when the sender holds what it lacks;
--   * a probe after an absence brings what was missed, through one answer, with no storm of officers;
--   * the third-review cases: ping-pong over 1200 and 600 entries, and catching up after 1200 entries;
--   * a client from before: its snapshot never replaces standings; what it reads of the new ones;
--   * a correction and a decay send no snapshot unless a client from before EPGP's two sides is around.
--
--   luajit -e 'ADDON="."' tools/points-snapshot-ops.lua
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

DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
local player = "Ann"
function UnitFullName() return player, "Er" end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function GetRealmName() return "Realm" end
local NOW = 1791000000
function GetServerTime() return NOW end
function GetTime() return NOW end
time = os.time
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function IsInRaid() return false end
function GetNumGroupMembers() return 0 end
function UnitClass() return "Mage", "MAGE" end
function UnitName() return player end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end,
  NewTimer = function() return { Cancel = function() end } end }
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}
local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/CoreManager.lua")
dofile(ADDON .. "/Modules/Points.lua")
dofile(ADDON .. "/Modules/SyncService.lua")
local P, SS = GuildOS.Points, GuildOS.SyncService
GuildOS.IsOfficer = function() return true end
GuildOS.IsOfficerByName = function() return true end
local function K(name) return GuildOS:GetPlayerKey(name) end

local function copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = copy(x) end
  return t
end

-- One client: its own saved variables, its player's name and the module's session state.
local clients, states = {}, {}
local function client(name)
  local db = { settings = { lootSystem = "dkp" }, members = {}, altLinks = {}, cores = {}, lootHistory = {},
    points = {}, raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
  clients[name], states[name] = db, {}
  return db
end
local SESSION = { "probedAt", "answered", "told", "oldSidesAt" }
local outbox = {}
SS.Publish = function(_, dom, act, data, opts)
  outbox[#outbox + 1] = { dom = dom, act = act, data = copy(data), rev = opts and opts.rev, from = player, av = GuildOS.VERSION }
end
local function as(name, fn)
  local was, wasDb = player, GuildOS.db
  if was and states[was] then for _, f in ipairs(SESSION) do states[was][f] = P[f] end end
  player, GuildOS.db = name, clients[name]
  for _, f in ipairs(SESSION) do P[f] = states[name][f] end
  local r = fn()
  for _, f in ipairs(SESSION) do states[name][f] = P[f] end
  player, GuildOS.db = was, wasDb
  if was and states[was] then for _, f in ipairs(SESSION) do P[f] = states[was][f] end end
  return r
end
-- The timers: run in the order they fall due, each as the client that set it.
local timers = {}
GuildOS.Compat.After = function(delay, fn) timers[#timers + 1] = { at = NOW + delay, n = #timers, who = player, fn = fn } end
local function boot(name)
  client(name)
  as(name, function() P:Initialize(); SS:Initialize(); GuildOS.db.points.mode = "dkp" end)
  for i = #timers, 1, -1 do if timers[i].who == name then table.remove(timers, i) end end   -- its login probe: run by hand
end
local function deliver(env, to, av)
  as(to, function() P:OnSync({ act = env.act, data = copy(env.data), rev = env.rev, av = av or env.av }, env.from) end)
end
local function take(fromMark)
  local list = {}
  for i = fromMark + 1, #outbox do list[#list + 1] = outbox[i] end
  return list
end
local function get(name, who) return as(name, function() return P:Get(K(who)) end) end
local function tick() NOW = NOW + 7 end
local function sendAll(m, tos) for _, env in ipairs(take(m)) do for _, t in ipairs(tos) do if t ~= env.from then deliver(env, t) end end end end
-- Everything published since `m` goes to every client of `who` but its sender, and the timers run, until
-- nothing is left. Returns the rounds and the envelopes by action.
local function settle(m, who, limit)
  local rounds, count = 0, { snapshot = 0, delta = 0, probe = 0, answer = 0 }
  while rounds < (limit or 200) do
    if #outbox > m then
      local batch = take(m); m = #outbox; rounds = rounds + 1
      for _, env in ipairs(batch) do
        count[env.act] = (count[env.act] or 0) + 1
        if env.act == "snapshot" and env.data.kind == "answer" then count.answer = count.answer + 1 end
        for _, t in ipairs(who) do if t ~= env.from then deliver(env, t) end end
      end
    elseif #timers > 0 then
      table.sort(timers, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.n < b.n end)
      local t = table.remove(timers, 1)
      if t.at > NOW then NOW = t.at end
      local inGroup = false
      for _, w in ipairs(who) do if w == t.who then inGroup = true end end
      if inGroup then as(t.who, t.fn) end
    else
      break
    end
  end
  return rounds, count
end
local function same(names, who, want)
  for _, n in ipairs(names) do if get(n, who) ~= want then return false end end
  return true
end
local function all(names, who) local t = {} for _, n in ipairs(names) do t[#t + 1] = n .. "=" .. get(n, who) end return table.concat(t, " ") end

-- ── A settings change carries no standings ──────────────────────────
boot("Ann"); boot("Bob"); boot("Cid")
local ABC = { "Ann", "Bob", "Cid" }
tick(); local mark = #outbox
as("Ann", function() P:Award(K("Ana"), 100, "boss") end)
sendAll(mark, ABC)
-- Bob goes offline: Ann awards 50 and charges 30, by entries Bob never gets (Cid does).
tick(); mark = #outbox
as("Ann", function() P:Award(K("Ana"), 50, "boss") end)
tick()
as("Ann", function() P:Charge(K("Ana"), 30, "item") end)
sendAll(mark, { "Cid" })
check(get("Ann", "Ana") == 120 and get("Bob", "Ana") == 100, "Bob missed the week")
tick(); mark = #outbox
as("Bob", function() P:SetConfigKey("itemCost", 15) end)
local cfgSnap = take(mark)[1]
check(cfgSnap and cfgSnap.act == "snapshot" and cfgSnap.data.standings == nil and cfgSnap.data.config.itemCost == 15,
  "Bob's setting goes out with no standings at all")
sendAll(mark, ABC)
check(get("Ann", "Ana") == 120 and get("Cid", "Ana") == 120, "Ann and Cid keep the week Bob missed")
check(as("Ann", function() return GuildOS.db.points.config.itemCost end) == 15, "and take Bob's setting")

-- ── A stale Send to guild: refused, its gaps told again, Bob catches up ──
tick(); mark = #outbox
as("Bob", function() P:BroadcastSnapshot("", "send") end)
local stale = take(mark)[1]
check(stale.data.kind == "send" and type(stale.data.ops) == "table" and type(stale.data.opsBuckets) == "table",
  "Send to guild says it is one, with the ops and buckets it holds")
local _, n = settle(mark, ABC)
check(get("Ann", "Ana") == 120 and get("Cid", "Ana") == 120, "Ann and Cid keep the week Bob's Send to guild lacks")
check(get("Bob", "Ana") == 120, "Bob gets it: " .. get("Bob", "Ana"))
check(n.answer <= 2, "with an answer or two, no storm: " .. n.answer)

-- ── Send to guild holding everything: taken, its ops marked ──────────
tick(); mark = #outbox
as("Bob", function() P:Award(K("Bea"), 40, "boss") end)
local late = take(mark)   -- Ann misses it for now
tick(); mark = #outbox
as("Bob", function() P:BroadcastSnapshot("", "send") end)
deliver(take(mark)[1], "Ann")
check(get("Ann", "Bea") == 40 and get("Ann", "Ana") == 120, "a Send to guild that holds every op Ann holds is taken")
for _, env in ipairs(late) do deliver(env, "Ann") end
check(get("Ann", "Bea") == 40, "and the entry arriving after it is not applied a second time")
for _, env in ipairs(late) do deliver(env, "Cid") end

-- ── A fresh install takes a snapshot whole ───────────────────────────
boot("Dan")
tick(); mark = #outbox
as("Ann", function() P:BroadcastSnapshot("", "answer") end)
deliver(take(mark)[1], "Dan")
check(get("Dan", "Ana") == 120 and get("Dan", "Bea") == 40, "a new install takes the first snapshot it hears")

-- ── Third review: ping-pong ─────────────────────────────────────────
-- Ann and Bob each miss one of the other's entries; then `n` entries everyone gets; then Bob changes a setting
-- and later sends a Send to guild (scratchpad repro pingpong.lua). Nobody loses X or Y, and all end with both.
local function pingpong(n, tag)
  local a, b, c = "A" .. tag, "B" .. tag, "C" .. tag
  boot(a); boot(b); boot(c)
  local who = { a, b, c }
  tick(); local m = #outbox
  as(a, function() P:Award(K("Xa"), 50, "X") end); sendAll(m, { c })
  tick(); m = #outbox
  as(b, function() P:Award(K("Yb"), 30, "Y") end); sendAll(m, { c })
  for _ = 1, n / 40 do
    tick(); m = #outbox
    as(c, function() for i = 1, 40 do P:Award(K("R" .. i), 1, "boss") end end)
    sendAll(m, who)
  end
  tick(); m = #outbox
  as(b, function() P:SetConfigKey("bossAward", 12) end)
  settle(m, who)
  check(get(a, "Xa") == 50 and get(c, "Xa") == 50 and get(b, "Yb") == 30 and get(c, "Yb") == 30,
    tag .. ": a setting change wipes nobody's entry")
  tick(); m = #outbox
  as(b, function() P:BroadcastSnapshot("", "send") end)
  local rounds, cnt = settle(m, who)
  check(same(who, "Xa", 50) and same(who, "Yb", 30), tag .. ": X and Y kept, and everyone ends with both: "
    .. all(who, "Xa") .. " / " .. all(who, "Yb"))
  check(same(who, "R40", n / 40), tag .. ": the shared entries once each")
  check(rounds < 60 and cnt.answer <= 3, tag .. ": and it settles, with few answers: " .. rounds .. " rounds, " .. cnt.answer .. " answers")
end
pingpong(1200, "1200")
pingpong(600, "600")

-- ── Third review: catching up after 1200 entries (scratchpad repro catchup1200.lua) ──
boot("Ann5"); boot("Bob5"); boot("Cid5"); boot("Mia5")
local F = { "Ann5", "Bob5", "Cid5", "Mia5" }
tick(); mark = #outbox
as("Ann5", function() P:Award(K("Ana"), 100, "start") end); sendAll(mark, F)
tick(); mark = #outbox
as("Ann5", function() P:Award(K("Ana"), 50, "monday") end); sendAll(mark, { "Cid5" })   -- Bob and Mia miss it
for _ = 1, 30 do
  tick(); mark = #outbox
  as("Cid5", function() for i = 1, 40 do P:Award(K("R" .. i), 1, "boss") end end); sendAll(mark, F)
end
-- Bob, still behind, sends first: nobody loses the +50.
tick(); mark = #outbox
as("Bob5", function() P:BroadcastSnapshot("", "send") end)
for _, t in ipairs({ "Ann5", "Cid5" }) do deliver(take(mark)[1], t) end
check(get("Ann5", "Ana") == 150 and get("Cid5", "Ana") == 150, "a stale officer's Send to guild after 1200 entries wipes nothing")
timers = {}
-- Ann's Send to guild: Bob and Mia hold a strict subset of it, and take it.
tick(); mark = #outbox
as("Ann5", function() P:BroadcastSnapshot("", "send") end)
settle(mark, F)
check(same(F, "Ana", 150), "after Ann's Send to guild everyone holds 150: " .. all(F, "Ana"))
tick(); mark = #outbox
as("Bob5", function() P:BroadcastSnapshot("", "send") end)
local _, n5 = settle(mark, F)
check(same(F, "Ana", 150) and same(F, "R1", 30), "and Bob's Send to guild changes nothing now")
check(n5.answer == 0, "with nothing to answer: " .. n5.answer)

-- ── Fifth review: a bucket where the sender holds more proves nothing (repro bucket-more2.lua) ──
-- In one ten minutes Ann awards X, which Bob misses, and Bob awards Y and Z, which Ann misses; 1200 entries
-- follow; Bob sends a Send to guild. Ann never takes it while she holds X and Bob does not.
local function bucketMore(withCid, tag)
  local a, b, c = "A" .. tag, "B" .. tag, "C" .. tag
  boot(a); boot(b); if withCid then boot(c) end
  local who = withCid and { a, b, c } or { a, b }
  local m
  tick(); m = #outbox; as(a, function() P:Award(K("Xa"), 50, "X") end); sendAll(m, withCid and { c } or {})
  tick(); m = #outbox; as(b, function() P:Award(K("Yb"), 30, "Y") end); sendAll(m, withCid and { c } or {})
  tick(); m = #outbox; as(b, function() P:Award(K("Zb"), 20, "Z") end); sendAll(m, withCid and { c } or {})
  NOW = NOW + 3600
  for _ = 1, 30 do
    tick(); m = #outbox
    as(withCid and c or a, function() for i = 1, 40 do P:Award(K("R" .. i), 1, "boss") end end)
    sendAll(m, who)
  end
  tick(); m = #outbox
  as(b, function() P:BroadcastSnapshot("", "send") end)
  settle(m, who)
  check(get(a, "Xa") == 50, tag .. ": Ann keeps X: " .. get(a, "Xa"))
  check(get(b, "Yb") == 30 and get(b, "Zb") == 20, tag .. ": Bob keeps Y and Z")
  return a, b, c, who
end
bucketMore(false, "bm2")
local a6, b6, _, who6 = bucketMore(true, "bm3")
check(same(who6, "Xa", 50) and same(who6, "Yb", 30) and same(who6, "Zb", 20),
  "with Cid holding all three, everyone catches up through his digests: " .. all(who6, "Xa") .. " / " .. all(who6, "Yb"))
check(get(a6, "R1") == 30 and get(b6, "R1") == 30, "the shared entries once each")

-- ── Sixth review: a raid's end awards, named with no second (repro sop-all.lua) ──
-- With the raid's end awards on, Ann (the raid's leader) pays tonight's; Bob misses them, 1200 entries came
-- before, and Bob sends a Send to guild. Nobody's awards go, everyone ends with them, and nobody pays twice.
boot("A7"); boot("B7"); boot("C7")
local W7 = { "A7", "B7", "C7" }
for _, n in ipairs(W7) do
  as(n, function()
    local c = GuildOS.db.points.config
    c.raidEndAwards, c.onTimeAward, c.stayedAward, c.raidAward = true, 10, 10, 20
  end)
end
NOW = NOW + 3600
for _ = 1, 30 do
  tick(); mark = #outbox
  as("C7", function() for i = 1, 40 do P:Award(K("R" .. i), 1, "boss") end end); sendAll(mark, W7)
end
local function raid7(leader)
  return { instanceID = 532, leader = K(leader .. " Er"), startTime = NOW - 7200, endTime = NOW, snapshots = {
    { time = 1, members = { [K("Ana")] = true, [K("Bo")] = true } },
    { time = 2, members = { [K("Ana")] = true, [K("Bo")] = true } } } }
end
local tonight = raid7("A7")
tick(); mark = #outbox
local paid = as("A7", function() return P:OnRaidEnd(tonight) end)
sendAll(mark, { "C7" })   -- Bob misses them
check(paid > 0 and get("A7", "Ana") == 40 and get("C7", "Ana") == 40 and get("B7", "Ana") == 0,
  "Ann pays tonight's raid end awards (on time, stayed, the raid), Bob misses them: " .. get("A7", "Ana"))
tick(); mark = #outbox
as("B7", function() P:BroadcastSnapshot("", "send") end)
settle(mark, W7)
check(get("A7", "Ana") == 40 and get("C7", "Ana") == 40, "Bob's Send to guild wipes nobody's raid end awards")
check(same(W7, "Ana", 40) and same(W7, "Bo", 40), "and everyone ends with them: " .. all(W7, "Ana"))
tonight.leader = K("B7 Er")
check(as("B7", function() return P:OnRaidEnd(tonight) end) == 0 and get("B7", "Ana") == 40,
  "Bob, ending the same raid himself, pays none of them again")

-- ── Seventh review: an award taken with a snapshot, its delta arriving after the marks were trimmed ──
-- (repro sop-late.lua) A new install takes Ann's snapshot holding tonight's on-time award; the award's own
-- delta reaches it once at once, and again after 1600 more entries, when its mark is long trimmed (OPS_KEEP).
boot("A8"); boot("D8")
local night8 = { instanceID = 532, startTime = NOW - 7200, endTime = NOW, leader = K("D8 Er"), snapshots = {
  { time = 1, members = { [K("Ana")] = true } } } }
local OP8 = "S" .. P:RaidNight(night8) .. "-in-" .. K("Ana")
tick(); mark = #outbox
as("A8", function() P:Adjust(K("Ana"), 40, "On time", "raid", nil, OP8) end)
local late8 = take(mark)   -- held back from Dan
for _ = 1, 30 do
  tick(); as("A8", function() for i = 1, 40 do P:Award(K("R" .. i), 1, "boss") end end)
end
tick(); mark = #outbox
as("A8", function() P:BroadcastSnapshot("", "send") end)
deliver(take(mark)[1], "D8")
check(get("D8", "Ana") == 40, "a new install takes the award with the snapshot")
for _, env in ipairs(late8) do deliver(env, "D8") end
check(get("D8", "Ana") == 40, "its delta arriving after pays nothing more")
for _ = 1, 40 do
  tick(); mark = #outbox
  as("A8", function() for i = 1, 40 do P:Award(K("R" .. i), 1, "boss") end end); sendAll(mark, { "D8" })
end
check(as("D8", function() return GuildOS.db.points.appliedOps["#" .. P.Digest(OP8)] end) == nil,
  "1600 entries later its mark is trimmed")
for _, env in ipairs(late8) do deliver(env, "D8") end
check(get("D8", "Ana") == 40, "and the same delta again still pays nothing: " .. get("D8", "Ana"))
as("D8", function() GuildOS.db.points.config.raidEndAwards, GuildOS.db.points.config.onTimeAward = true, 40 end)
check(as("D8", function() return P:OnRaidEnd(night8) end) == 0 and get("D8", "Ana") == 40,
  "nor does Dan ending that raid himself")

-- ── A probe after an absence, five officers, no storm ────────────────
boot("O1"); boot("O2"); boot("O3"); boot("O4"); boot("Eve")
local O = { "O1", "O2", "O3", "O4", "Eve" }
tick(); mark = #outbox
as("O1", function() P:Award(K("Ana"), 10, "start") end); sendAll(mark, O)
for i = 1, 1100 do   -- Eve offline: more than any history keeps
  tick(); mark = #outbox
  local by = "O" .. (i % 4 + 1)
  as(by, function() P:Award(K("Big"), 1, "night " .. i) end); sendAll(mark, { "O1", "O2", "O3", "O4" })
end
check(get("Eve", "Big") == 0 and get("O3", "Big") == 1100, "Eve missed 1100 entries")
tick(); mark = #outbox
as("Eve", function() P:Probe("") end)
check(take(mark)[1] and take(mark)[1].act == "probe" and take(mark)[1].data.standings == nil, "back, she sends a probe with no standings")
local _, np = settle(mark, O)
check(same(O, "Big", 1100) and same(O, "Ana", 10), "and catches up: " .. all(O, "Big"))
check(np.answer == 1 and np.delta == 0 and np.snapshot == 1, "through one answer of four officers, nothing told twice: "
  .. np.answer .. " answers, " .. np.delta .. " deltas")
mark = #outbox
as("Eve", function() P:Probe("") end)
check(#take(mark) == 0, "and she probes at most once every two minutes")
NOW = NOW + 200
mark = #outbox
as("Eve", function() P:Probe("") end)
_, np = settle(mark, O)
check(np.answer == 0 and np.delta == 0, "a probe from a client that lacks nothing gets no answer")
-- An officer behind one entry only: the others tell it again (from their history), once.
tick(); mark = #outbox
as("O1", function() P:Award(K("Gap"), 5, "gap") end); sendAll(mark, { "O2", "O3", "Eve" })
NOW = NOW + 200
mark = #outbox
as("O4", function() P:Probe("") end)
_, np = settle(mark, O)
check(get("O4", "Gap") == 5 and same(O, "Big", 1100), "a probe for one missed entry brings it")
check(np.answer <= 1 and np.delta <= 1, "with one envelope: " .. np.answer .. " answers, " .. np.delta .. " deltas")

-- ── Settings merge key by key, the newest edit winning ───────────────
boot("S1"); boot("S2"); boot("S3")
local S = { "S1", "S2", "S3" }
local function cfgOf(n) return as(n, function() return GuildOS.db.points.config end) end
tick(); mark = #outbox
as("S1", function() P:SetItemPrice(100, 40); P:SetReason("mats", "Materials", 5, 20) end)
sendAll(mark, { "S3" })   -- S2 misses them
tick(); mark = #outbox
as("S2", function() P:SetItemPrice(200, 50); P:SetReason("bank", "Bank", 2, 0) end)
sendAll(mark, S)
check(cfgOf("S1").itemPrices[100] == 40 and cfgOf("S1").itemPrices[200] == 50,
  "a stale officer's item price never reverts another's, and is taken itself")
local function reasonKeys(n) local t = {} for _, r in ipairs(cfgOf(n).reasons or {}) do t[#t + 1] = r.key end table.sort(t) return table.concat(t, ",") end
check(reasonKeys("S1") == "bank,mats" and reasonKeys("S3") == "bank,mats", "nor a named reason: " .. reasonKeys("S1"))
tick(); mark = #outbox
as("S1", function() P:SetConfigKey("itemCost", 15) end)
sendAll(mark, { "S3" })
tick(); mark = #outbox
as("S2", function() P:SetConfigKey("bossAward", 7) end)
sendAll(mark, S)
check(cfgOf("S1").itemCost == 15 and cfgOf("S1").bossAward == 7 and cfgOf("S3").itemCost == 15,
  "two officers' settings, each the newest of its own key, both stand")
tick(); mark = #outbox
as("S2", function() P:SetConfigKey("itemCost", 22) end)
sendAll(mark, S)
check(cfgOf("S1").itemCost == 22, "a newer edit of the same key wins")
tick(); mark = #outbox
as("S1", function() P:SetItemPrice(100, 0) end)
sendAll(mark, S)
check(cfgOf("S2").itemPrices[100] == nil and cfgOf("S2").itemPrices[200] == 50, "a price taken off goes, the other stays")
-- Two first edits of one key in the same second (fifth review): the editor breaks the tie, the same way on both.
local m1, m2 = #outbox, nil
as("S1", function() P:SetConfigKey("cap", 300) end)
m2 = #outbox
as("S2", function() P:SetConfigKey("cap", 500) end)
deliver(outbox[m1 + 1], "S2"); deliver(outbox[m2 + 1], "S1")
check(cfgOf("S1").cap == cfgOf("S2").cap and (cfgOf("S1").cap == 300 or cfgOf("S1").cap == 500),
  "two edits of one key in one second end the same on both: " .. tostring(cfgOf("S1").cap) .. " " .. tostring(cfgOf("S2").cap))
-- A client from before stamps nothing: its values count only where no edit was ever stamped.
deliver({ act = "snapshot", rev = 900, data = { core = "", mode = "epgp",
  config = { itemCost = 1, bossAward = 1, onTimeAward = 9, itemPrices = { [200] = 1, [300] = 6 } } } }, "S1", "2.9.15")
local c1 = cfgOf("S1")
check(c1.itemCost == 22 and c1.bossAward == 7 and c1.itemPrices[200] == 50, "an old client's settings never revert a stamped edit")
check(c1.onTimeAward == 9 and c1.itemPrices[300] == 6 and as("S1", function() return P:GetMode() end) == "epgp",
  "and are taken where nothing was stamped")
-- What a client from before reads of a new settings change: the settings, as it always did.
tick(); mark = #outbox
as("S1", function() P:SetConfigKey("decayPct", 10) end)
local newCfg = take(mark)[1].data
check(newCfg.standings == nil and type(newCfg.config) == "table" and newCfg.config.decayPct == 10 and type(newCfg.configAt) == "table",
  "a settings change: its settings whole for a client from before, their stamps for the new ones")

-- ── A client from before: no ops in its snapshot ────────────────────
tick()
as("Ann", function() P:Award(K("Eve"), 70, "boss") end)
local before = get("Ann", "Eve")
local oldRev = as("Ann", function() return SS:GetRevision("points:", "standings") end) + 1
local old = { act = "snapshot", rev = oldRev,
  data = { core = "", mode = "dkp", config = { startingPoints = 0 }, standings = { [K("Eve")] = { current = 0, earned = 0, spent = 0, name = "Eve" } } } }
timers = {}
mark = #outbox
deliver(old, "Ann", "2.9.15")
settle(#outbox, { "Ann" })
check(get("Ann", "Eve") == before, "an old client's snapshot never replaces Ann's standings")
local reply
for _, env in ipairs(take(mark)) do if env.act == "snapshot" then reply = env end end
check(reply and reply.rev > oldRev and type(reply.data.ops) == "table", "and Ann answers with her own snapshot, newer, which the old clients take")
boot("Fay")
deliver({ act = "snapshot", rev = 999, data = { core = "", mode = "dkp", config = { startingPoints = 0 },
  standings = { [K("Fay")] = { current = 33, earned = 33, spent = 0, name = "Fay" } } } }, "Fay", "2.9.15")
check(get("Fay", "Fay") == 33, "a new install takes an old client's snapshot, as before")
local known = { core = true, mode = true, config = true, standings = true, accounts = true, queues = true,
  weekly = true, bankDone = true, ops = true, opsSince = true, opsByBucket = true, opsDigests = true, opsTimeless = true,  kind = true, coreTag = true,
  configAt = true, opsCut = true, opsBuckets = true, opsFrom = true }
for k in pairs(reply.data) do check(known[k], "a snapshot field nobody expects: " .. tostring(k)) end
check(type(reply.data.standings) == "table" and type(reply.data.config) == "table" and reply.data.mode == "dkp",
  "standings, settings and mode as a client from before always read them")

-- ── Decay and corrections: a snapshot only for the clients from before ──
local function snapsDuring(fn)
  local m = #outbox
  fn()
  local cnt, kind = 0, nil
  for _, env in ipairs(take(m)) do if env.act == "snapshot" then cnt = cnt + 1; kind = env.data.kind end end
  return cnt, kind
end
as("Ann", function()
  GuildOS.db.points.mode = "epgp"
  check(snapsDuring(function() P:ApplyDecay(10) end) == 0, "an EPGP decay sends entries only")
  check(snapsDuring(function() P:Correct(K("Ana"), "ep", 5, "typo") end) == 0, "a correction sends its entry only")
  P:NoteVersion("1.22.9")
  local cnt, kind = snapsDuring(function() P:ApplyDecay(10) end)
  check(cnt == 1 and kind == "sides", "with a client from before EPGP's two sides heard, the decay's snapshot follows, for them")
  check(snapsDuring(function() P:Correct(K("Ana"), "ep", 5, "typo") end) == 1, "and the correction's")
  P.oldSidesAt = nil
  P:NoteVersion("1.23.0")
  check(not P:OldSidesHeard(), "a client with the two sides is no client from before")
  GuildOS.db.points.mode = "dkp"
end)

-- ── #519: what the sync changes redraws the window at most twice a second ──
local redraws = 0
P.uiRefresh = function() if player == "Bob" then redraws = redraws + 1 end end
timers = {}
for i = 1, 5 do
  tick(); local m = #outbox
  as("Ann", function() P:Award(K("Burst"), 1, "burst " .. i) end)
  local env = take(m)[1]
  GetTime = function() return 5000 + i * 0.01 end
  deliver(env, "Bob")
end
local held = redraws
for _, t in ipairs(timers) do as(t.who, t.fn) end
timers = {}
check(held == 1 and redraws == 2 and get("Bob", "Burst") == 5, "five envelopes in a burst redraw once, then once with the last state: "
  .. held .. ", " .. redraws)
P.uiRefresh = nil

print(("points-snapshot-ops: %d checks passed"):format(checks))
