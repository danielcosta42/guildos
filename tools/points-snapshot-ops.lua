-- A points snapshot never wipes another officer's entries (launch blocker 1), run against the real
-- Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Modules/CoreManager.lua, Modules/Points.lua and
-- Modules/SyncService.lua, with two officers' clients (and a third) in one state, each with its own
-- saved variables, and what one publishes handed to the other:
--   * a snapshot carries the ops its standings hold; the receiver plays again on top the entries of its own
--     history the sender lacks, and tells them to the guild again so the sender gets them;
--   * an op a snapshot holds is never applied again when its entry arrives later;
--   * a snapshot that lists only its newest ops says from when it vouches: nothing older is played twice;
--   * a snapshot from a client from before (no ops) never replaces standings this client moved since its
--     last snapshot: it keeps its own, and an officer answers with its own snapshot; with nothing moved
--     it is taken, as before;
--   * what a client from before reads of a new snapshot is what it always read;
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
P.RECONCILE_WAIT = 0
local function K(name) return GuildOS:GetPlayerKey(name) end

local function copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = copy(x) end
  return t
end

-- One client: its own saved variables and its player's name.
local clients = {}
local function client(name)
  local db = { settings = { lootSystem = "dkp" }, members = {}, altLinks = {}, cores = {}, lootHistory = {},
    points = {}, raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
  clients[name] = db
  return db
end
local outbox = {}
SS.Publish = function(_, dom, act, data, opts)
  outbox[#outbox + 1] = { dom = dom, act = act, data = copy(data), rev = opts and opts.rev, from = player, av = GuildOS.VERSION }
end
local function as(name, fn)
  local was, wasDb = player, GuildOS.db
  player, GuildOS.db = name, clients[name]
  local r = fn()
  player, GuildOS.db = was, wasDb
  return r
end
local function boot(name)
  client(name)
  as(name, function() P:Initialize(); SS:Initialize(); GuildOS.db.points.mode = "dkp" end)
end
-- What `name` published since `mark`, handed to `to` (or kept back when `to` is nil).
local function deliver(env, to, av)
  as(to, function() P:OnSync({ act = env.act, data = copy(env.data), rev = env.rev, av = av or env.av }) end)
end
local function take(fromMark)
  local list = {}
  for i = fromMark + 1, #outbox do list[#list + 1] = outbox[i] end
  return list
end
local function get(name, who) return as(name, function() return P:Get(K(who)) end) end
local function tick() NOW = NOW + 7 end

boot("Ann"); boot("Bob"); boot("Cid")
local function sendAll(m, tos) for _, env in ipairs(take(m)) do for _, t in ipairs(tos) do deliver(env, t) end end end
-- Everything published since `m` goes to every client but its sender, round after round, until nothing new.
local function settle(m, who, limit)
  local rounds, snaps = 0, 0
  while #outbox > m and rounds < (limit or 20) do
    local batch = take(m); m = #outbox; rounds = rounds + 1
    for _, env in ipairs(batch) do
      if env.act == "snapshot" then snaps = snaps + 1 end
      for _, t in ipairs(who) do if t ~= env.from then deliver(env, t) end end
    end
  end
  return rounds, snaps
end

-- ── A settings change carries no standings ──────────────────────────
tick()
local mark = #outbox
as("Ann", function() P:Award(K("Ana"), 100, "boss") end)
sendAll(mark, { "Bob", "Cid" })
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
sendAll(mark, { "Ann", "Cid" })
check(get("Ann", "Ana") == 120 and get("Cid", "Ana") == 120, "Ann and Cid keep the week Bob missed")
check(as("Ann", function() return GuildOS.db.points.config.itemCost end) == 15, "and take Bob's setting")
for _, fn in ipairs({ function() P:SetReason("mats", "Materials", 5, 20) end, function() P:SetItemPrice(28770, 40) end,
  function() P:SetMode("dkp") end }) do
  mark = #outbox
  as("Bob", fn)
  local env = take(mark)[1]
  check(env and env.data.standings == nil, "a named reason, an item price and the mode go out with no standings either")
end

-- ── Send to guild from a stale officer: refused, its gaps told again ──
tick(); mark = #outbox
as("Bob", function() P:BroadcastSnapshot("", "send") end)
local stale = take(mark)[1]
check(stale.data.kind == "send" and type(stale.data.ops) == "table", "Send to guild says it is one, with the ops it holds")
mark = #outbox
deliver(stale, "Ann")
check(get("Ann", "Ana") == 120, "Ann keeps the week Bob's Send to guild lacks: " .. get("Ann", "Ana"))
local back = take(mark)
local resent, answer
for _, env in ipairs(back) do
  if env.act == "delta" then resent = env elseif env.act == "snapshot" then answer = env end
end
check(resent and #resent.data.entries == 2, "Ann tells the two entries Bob lacked to the guild again")
check(answer and answer.data.kind == "answer" and answer.rev > stale.rev, "and answers with her own snapshot")
deliver(resent, "Bob")
check(get("Bob", "Ana") == 120, "Bob gets them at last")
mark = #outbox
deliver(answer, "Bob")
check(#take(mark) == 0, "an answer is never answered: no ping-pong")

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

-- ── A fresh install takes a snapshot whole ───────────────────────────
boot("Dan")
deliver(answer, "Dan")
check(get("Dan", "Ana") == 120, "a new install takes the first snapshot it hears, whatever kind")

-- ── The race: Cid applies Bob's entry, then Ann's Send to guild built before it ──
tick(); mark = #outbox
as("Bob", function() P:Award(K("Cy"), 25, "boss") end)
local bobs = take(mark)
tick(); mark = #outbox
as("Ann", function() P:BroadcastSnapshot("", "send") end)
local annSnap = take(mark)[1]
for _, env in ipairs(bobs) do deliver(env, "Cid") end
mark = #outbox
deliver(annSnap, "Cid")
check(get("Cid", "Cy") == 25, "Cid keeps Bob's entry that Ann's snapshot was built without")
settle(mark, { "Ann", "Bob", "Cid" })
for _, env in ipairs(bobs) do deliver(env, "Ann") end
check(get("Ann", "Cy") == 25 and get("Bob", "Cy") == 25, "and Ann gets it once")

-- ── Third review of #518: ping-pong ─────────────────────────────────
-- Ann and Bob each miss one of the other's entries; then `n` entries everyone gets; then Bob changes a setting
-- and later sends a Send to guild. Nobody ever loses X or Y (scratchpad repro pingpong.lua).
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
    sendAll(m, { a, b })
  end
  tick(); m = #outbox
  as(b, function() P:SetConfigKey("bossAward", 12) end)
  settle(m, who)
  check(get(a, "Xa") == 50 and get(c, "Xa") == 50 and get(b, "Yb") == 30 and get(c, "Yb") == 30,
    tag .. ": a setting change wipes nobody's entry")
  tick(); m = #outbox
  as(b, function() P:BroadcastSnapshot("", "send") end)
  local rounds = settle(m, who)
  -- X and Y are past every history by now (LOG_MAX): nobody can tell them again, and nobody loses them.
  check(get(a, "Xa") == 50 and get(c, "Xa") == 50, tag .. ": Bob's Send to guild wipes X nowhere: "
    .. get(a, "Xa") .. " " .. get(c, "Xa"))
  check(get(b, "Yb") == 30 and get(c, "Yb") == 30, tag .. ": nor Y, on Bob's or Cid's")
  check(get(b, "Xa") == 0 and get(a, "Yb") == 0, tag .. ": and the answers wipe nothing of Bob's or Ann's either")
  check(rounds < 20, tag .. ": and it settles")
end
pingpong(1200, "1200")
pingpong(600, "600")

-- ── Re-review of #518: an op older than the newest 200 the sender lacks ──
boot("Ann2"); boot("Bob2"); boot("Cid2")
tick(); mark = #outbox
as("Ann2", function() P:Award(K("Ana"), 100, "start") end); sendAll(mark, { "Bob2", "Cid2" })
tick(); mark = #outbox
as("Ann2", function() P:Award(K("Ana"), 50, "monday") end); sendAll(mark, { "Cid2" })
for i = 1, 250 do
  tick(); mark = #outbox
  as("Cid2", function() P:Award(K("R" .. i), 1, "night") end); sendAll(mark, { "Ann2", "Bob2" })
end
tick(); mark = #outbox
as("Bob2", function() P:BroadcastSnapshot("", "send") end)
settle(mark, { "Ann2", "Bob2", "Cid2" })
check(get("Ann2", "Ana") == 150 and get("Bob2", "Ana") == 150 and get("Cid2", "Ana") == 150,
  "the +50 Bob missed, older than his newest 200, is kept everywhere and reaches him")

-- A sender that lacks more entries than the receiver's history holds (LOG_MAX, 500): never lost.
boot("Ann3"); boot("Bob3")
tick(); mark = #outbox
as("Ann3", function() P:Award(K("Ana"), 10, "start") end); sendAll(mark, { "Bob3" })
for i = 1, 520 do tick(); as("Ann3", function() P:Award(K("Big"), 1, "offline " .. i) end) end   -- Bob3 offline
tick(); mark = #outbox
as("Bob3", function() P:BroadcastSnapshot("", "send") end)
local bob3 = take(mark)[1]
mark = #outbox
deliver(bob3, "Ann3")
check(get("Ann3", "Big") == 520, "a sender missing more than the history holds never replaces the standings: " .. get("Ann3", "Big"))
local answer3
for _, env in ipairs(take(mark)) do if env.act == "snapshot" then answer3 = env end end
check(answer3 and answer3.rev > bob3.rev, "and the receiver answers with its own, newer snapshot")
-- An officer's Send to guild that vouches from later than the receiver does (its floor): kept the same way.
boot("Ann4"); boot("Bob4")
tick(); mark = #outbox
as("Ann4", function() P:Award(K("Old"), 4, "old") end); sendAll(mark, { "Bob4" })
local bobFloor = NOW + 1000
as("Bob4", function() GuildOS.db.points.knownOps.floor = bobFloor end)
tick(); mark = #outbox
as("Bob4", function() P:BroadcastSnapshot("", "send") end)
local bob4 = take(mark)[1]
check(tonumber(bob4.data.opsSince) == bobFloor + 1, "the sender says the second it vouches from")
as("Bob4", function() GuildOS.db.points.standings = {} end)   -- what a snapshot from a stale view would carry
bob4 = copy(bob4); bob4.data.standings = {}
deliver(bob4, "Ann4")
check(get("Ann4", "Old") == 4, "a sender vouching from later than this client does never replaces its standings")

-- ── A client from before: no ops in its snapshot ────────────────────
tick()
as("Ann", function() P:Award(K("Eve"), 70, "boss") end)
local before = get("Ann", "Eve")
local oldRev = as("Ann", function() return SS:GetRevision("points:", "standings") end) + 1
local old = { act = "snapshot", rev = oldRev,
  data = { core = "", mode = "dkp", config = { itemCost = 9, startingPoints = 0 }, standings = { [K("Eve")] = { current = 0, earned = 0, spent = 0, name = "Eve" } } } }
mark = #outbox
deliver(old, "Ann", "2.9.15")
check(get("Ann", "Eve") == before, "an old client's snapshot never replaces Ann's standings")
check(as("Ann", function() return GuildOS.db.points.config.itemCost end) == 9, "its settings are still taken")
local reply
for _, env in ipairs(take(mark)) do if env.act == "snapshot" then reply = env end end
check(reply and reply.rev > oldRev and type(reply.data.ops) == "table", "and Ann answers with her own snapshot, newer, which the old clients take")
boot("Fay")
deliver({ act = "snapshot", rev = 999, data = { core = "", mode = "dkp", config = { startingPoints = 0 },
  standings = { [K("Fay")] = { current = 33, earned = 33, spent = 0, name = "Fay" } } } }, "Fay", "2.9.15")
check(get("Fay", "Fay") == 33, "a new install takes an old client's snapshot, as before")

-- ── What a client from before reads of the new messages ─────────────
-- 2.9.15 read core, mode, config, standings, accounts, queues, weekly and bankDone, and nothing else, and
-- replaced standings only when a snapshot carried them.
local known = { core = true, mode = true, config = true, standings = true, accounts = true, queues = true,
  weekly = true, bankDone = true, ops = true, opsSince = true, opsHash = true, kind = true, coreTag = true }
for k in pairs(reply.data) do check(known[k], "a snapshot field a client from before does not expect: " .. tostring(k)) end
check(type(reply.data.standings) == "table" and type(reply.data.config) == "table" and reply.data.mode == "dkp",
  "standings, settings and mode as always")
for _, op in ipairs(reply.data.ops) do check(type(op) == "string" and #op <= 64, "each op a short string") end
for k in pairs(cfgSnap.data) do check(k == "core" or k == "mode" or k == "config" or k == "coreTag", "a settings change carries only its settings: " .. k) end

-- ── Decay and corrections: a snapshot only for the clients from before ──
local function snapsDuring(fn)
  local m = #outbox
  fn()
  local n, kind = 0, nil
  for _, env in ipairs(take(m)) do if env.act == "snapshot" then n = n + 1; kind = env.data.kind end end
  return n, kind
end
as("Ann", function()
  GuildOS.db.points.mode = "epgp"
  check(snapsDuring(function() P:ApplyDecay(10) end) == 0, "an EPGP decay sends entries only")
  check(snapsDuring(function() P:Correct(K("Ana"), "ep", 5, "typo") end) == 0, "a correction sends its entry only")
  P:NoteVersion("1.22.9")
  local n, kind = snapsDuring(function() P:ApplyDecay(10) end)
  check(n == 1 and kind == "sides", "with a client from before EPGP's two sides heard, the decay's snapshot follows, for them")
  check(snapsDuring(function() P:Correct(K("Ana"), "ep", 5, "typo") end) == 1, "and the correction's")
  P.oldSidesAt = nil
  P:NoteVersion("1.23.0")
  check(not P:OldSidesHeard(), "a client with the two sides is no client from before")
  GuildOS.db.points.mode = "dkp"
end)

print(("points-snapshot-ops: %d checks passed"):format(checks))
