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

-- ── Two officers: Bob misses Ann's week, then sends a snapshot ──────
tick()
local mark = #outbox
as("Ann", function() P:Award(K("Ana"), 100, "boss") end)
for _, env in ipairs(take(mark)) do deliver(env, "Bob"); deliver(env, "Cid") end
check(get("Ann", "Ana") == 100 and get("Bob", "Ana") == 100, "both officers hold Ana's first award")
-- Bob goes offline: Ann awards 50 and charges 30, by entries Bob never gets (Cid does).
tick(); mark = #outbox
as("Ann", function() P:Award(K("Ana"), 50, "boss") end)
tick()
as("Ann", function() P:Charge(K("Ana"), 30, "item") end)
for _, env in ipairs(take(mark)) do deliver(env, "Cid") end
check(get("Ann", "Ana") == 120 and get("Bob", "Ana") == 100, "Bob missed the week")
-- Bob comes back and changes a setting: his snapshot holds Ana at 100.
tick(); mark = #outbox
as("Bob", function() P:SetConfigKey("itemCost", 15) end)
local snap = take(mark)[1]
check(snap and snap.act == "snapshot" and type(snap.data.ops) == "table" and #snap.data.ops == 1,
  "the snapshot lists the ops its standings hold: " .. tostring(snap and snap.data.ops and #snap.data.ops))
mark = #outbox
deliver(snap, "Ann")
check(get("Ann", "Ana") == 120, "Ann keeps the week Bob missed: " .. tostring(get("Ann", "Ana")))
check(as("Ann", function() return GuildOS.db.points.config.itemCost end) == 15, "and takes Bob's setting")
local resent = take(mark)
check(#resent == 1 and resent[1].act == "delta" and #resent[1].data.entries == 2,
  "Ann tells the two entries Bob lacked to the guild again")
deliver(snap, "Cid")
check(get("Cid", "Ana") == 120, "Cid, who got the week, keeps it too")
for _, env in ipairs(resent) do deliver(env, "Bob"); deliver(env, "Cid") end
check(get("Bob", "Ana") == 120, "Bob gets them at last: " .. tostring(get("Bob", "Ana")))
check(get("Cid", "Ana") == 120, "and nobody applies them twice")

-- ── An op a snapshot holds is not applied again when its entry comes ──
tick(); mark = #outbox
as("Bob", function() P:Award(K("Bea"), 40, "boss") end)
local late = take(mark)
tick(); mark = #outbox
as("Bob", function() P:BroadcastSnapshot("") end)
deliver(take(mark)[1], "Ann")
check(get("Ann", "Bea") == 40, "the snapshot brings Bob's award before its entry")
for _, env in ipairs(late) do deliver(env, "Ann") end
check(get("Ann", "Bea") == 40, "and the entry arriving after it is not applied a second time")

-- ── The race: Cid applies Bob's entry, then Ann's snapshot built before it ──
tick(); mark = #outbox
as("Bob", function() P:Award(K("Cy"), 25, "boss") end)
local bobs = take(mark)
tick(); mark = #outbox
as("Ann", function() P:BroadcastSnapshot("") end)
local annSnap = take(mark)[1]
for _, env in ipairs(bobs) do deliver(env, "Cid") end
mark = #outbox
deliver(annSnap, "Cid")
check(get("Cid", "Cy") == 25, "Cid keeps Bob's entry that Ann's snapshot was built without")
for _, env in ipairs(take(mark)) do deliver(env, "Ann") end
for _, env in ipairs(bobs) do deliver(env, "Ann") end
check(get("Ann", "Cy") == 25, "and Ann gets it once")
deliver(annSnap, "Bob")
check(get("Bob", "Cy") == 25 and get("Bob", "Ana") == 120, "Bob, its author, keeps it under Ann's snapshot too")

-- ── A snapshot names its older ops by digest ────────────────────────
-- Both officers apply 230 entries; Ann one more. Bob's snapshot lists his newest 200 whole and the rest as
-- digests: Ann's older 30, which Bob holds, are not played again; her extra one is.
for i = 1, 230 do
  tick(); mark = #outbox
  as("Bob", function() P:Award(K("Dee"), 1, "tick " .. i) end)
  for _, env in ipairs(take(mark)) do deliver(env, "Ann") end
end
tick(); mark = #outbox
as("Ann", function() P:Award(K("Dee"), 1000, "extra") end)
tick(); mark = #outbox
as("Bob", function() P:BroadcastSnapshot("") end)
local wide = take(mark)[1]
check(#wide.data.ops == 200 and #wide.data.opsHash % 4 == 0 and #wide.data.opsHash >= 4 * 30,
  "a long history sends its newest 200 ops whole and every older one as a four-byte digest")
mark = #outbox
deliver(wide, "Ann")
check(get("Ann", "Dee") == 1230, "nothing Bob holds is played twice, Ann's extra entry is kept: " .. tostring(get("Ann", "Dee")))
check(#take(mark) == 1 and #take(mark)[1].data.entries == 1, "only the extra entry is told again")

-- ── Re-review of #518: an op older than the newest 200 that the sender lacks ──
-- Bob misses Ann's +50, then takes 250 entries from Cid and sends a snapshot: the +50 is older than every op
-- he lists whole, and is still played again on Ann's and Cid's standings, and told to Bob.
boot("Ann2"); boot("Bob2"); boot("Cid2")
local function sendAll(m, tos) for _, env in ipairs(take(m)) do for _, t in ipairs(tos) do deliver(env, t) end end end
tick(); mark = #outbox
as("Ann2", function() P:Award(K("Ana"), 100, "start") end); sendAll(mark, { "Bob2", "Cid2" })
tick(); mark = #outbox
as("Ann2", function() P:Award(K("Ana"), 50, "monday") end); sendAll(mark, { "Cid2" })
for i = 1, 250 do
  tick(); mark = #outbox
  as("Cid2", function() P:Award(K("R" .. i), 1, "night") end); sendAll(mark, { "Ann2", "Bob2" })
end
tick(); mark = #outbox
as("Bob2", function() P:SetConfigKey("bossAward", 12) end)
local bob2 = take(mark)
mark = #outbox
for _, env in ipairs(bob2) do deliver(env, "Ann2"); deliver(env, "Cid2") end
sendAll(mark, { "Ann2", "Bob2", "Cid2" })
check(get("Ann2", "Ana") == 150 and get("Bob2", "Ana") == 150 and get("Cid2", "Ana") == 150,
  "the +50 Bob missed, older than his newest 200, is kept everywhere: "
  .. get("Ann2", "Ana") .. " " .. get("Bob2", "Ana") .. " " .. get("Cid2", "Ana"))

-- A sender that lacks more entries than the receiver's history holds (LOG_MAX, 500): what cannot be played
-- again is never lost silently. The receiver keeps its standings and answers with its snapshot.
boot("Ann3"); boot("Bob3")
tick(); mark = #outbox
as("Ann3", function() P:Award(K("Ana"), 10, "start") end); sendAll(mark, { "Bob3" })
for i = 1, 520 do tick(); as("Ann3", function() P:Award(K("Big"), 1, "offline " .. i) end) end   -- Bob3 offline
tick(); mark = #outbox
as("Bob3", function() P:SetConfigKey("bossAward", 9) end)
local bob3 = take(mark)[1]
mark = #outbox
deliver(bob3, "Ann3")
check(get("Ann3", "Big") == 520, "a sender missing more than the history holds never replaces the standings: " .. get("Ann3", "Big"))
check(as("Ann3", function() return GuildOS.db.points.config.bossAward end) == 9, "its settings are still taken")
local answer3 = take(mark)[1]
check(answer3 and answer3.act == "snapshot" and answer3.rev > bob3.rev, "and the receiver answers with its own, newer snapshot")
deliver(answer3, "Bob3")
check(get("Bob3", "Big") == 520 and get("Bob3", "Ana") == 10, "which brings the sender every entry it lacked")
-- An op the sender lacks and older than the second it vouches from: kept the same way.
as("Bob3", function() GuildOS.db.points.knownOps.floor = NOW + 1000 end)
tick(); as("Ann3", function() P:Award(K("Old"), 4, "older than Bob's floor") end)
tick(); mark = #outbox
as("Bob3", function() P:BroadcastSnapshot("") end)
local bob3b = take(mark)[1]
mark = #outbox
deliver(bob3b, "Ann3")
check(get("Ann3", "Old") == 4 and take(mark)[1] and take(mark)[1].act == "snapshot",
  "an op older than the sender vouches for keeps the standings, and the receiver answers")

-- ── A client from before: no ops in its snapshot ────────────────────
-- Ann moved standings since her last snapshot: an old officer's snapshot is kept from her standings, and
-- she answers with her own, which carries her ops.
tick()
as("Ann", function() P:Award(K("Eve"), 70, "boss") end)
local before = get("Ann", "Eve")
local oldRev = as("Ann", function() return SS:GetRevision("points:", "standings") end) + 1
local old = { act = "snapshot", rev = oldRev,
  data = { core = "", mode = "dkp", config = { itemCost = 9, startingPoints = 0 }, standings = { [K("Eve")] = { current = 0, earned = 0, spent = 0, name = "Eve" } } } }
mark = #outbox
deliver(old, "Ann", "2.9.15")
check(get("Ann", "Eve") == before, "an old client's snapshot never wipes what Ann applied since her last snapshot")
check(as("Ann", function() return GuildOS.db.points.config.itemCost end) == 9, "its settings are still taken")
local answer = take(mark)[1]
check(answer and answer.act == "snapshot" and answer.rev > oldRev and type(answer.data.ops) == "table",
  "and Ann answers with her own snapshot, newer, which the old clients take")
-- Cid moved nothing since his last snapshot: an old officer's snapshot is taken whole, as before (a member
-- catching up after a week offline).
as("Cid", function() GuildOS.db.points.knownOps.fresh = 0 end)
deliver({ act = "snapshot", rev = 999, data = { core = "", mode = "dkp", config = { startingPoints = 0 },
  standings = { [K("Fay")] = { current = 33, earned = 33, spent = 0, name = "Fay" } } } }, "Cid", "2.9.15")
check(get("Cid", "Fay") == 33 and get("Cid", "Ana") == 0, "with nothing moved since, an old snapshot is taken as before")

-- ── What a client from before reads of a new snapshot ───────────────
-- 2.9.15 read core, mode, config, standings, accounts, queues, weekly and bankDone, and nothing else: the
-- new snapshot has them all with their shapes, and only two fields more.
local known = { core = true, mode = true, config = true, standings = true, accounts = true, queues = true,
  weekly = true, bankDone = true, ops = true, opsSince = true, opsHash = true }
for k in pairs(answer.data) do check(known[k], "a snapshot field a client from before does not expect: " .. tostring(k)) end
check(type(answer.data.standings) == "table" and type(answer.data.config) == "table" and answer.data.mode == "dkp",
  "standings, settings and mode as always")
for _, op in ipairs(answer.data.ops) do check(type(op) == "string" and #op <= 64, "each op a short string") end
-- And a 2.9.15 receiver applying it (its code for the standings: replace) holds what Ann holds.
local old2915 = {}
for key, s in pairs(answer.data.standings) do old2915[key] = s.current end
check(old2915[K("Eve")] == before and old2915[K("Ana")] == get("Ann", "Ana"), "a client from before takes Ann's standings as they are")

-- ── Decay and corrections: a snapshot only for the clients from before ──
local function snapsDuring(fn)
  local m = #outbox
  fn()
  local n = 0
  for _, env in ipairs(take(m)) do if env.act == "snapshot" then n = n + 1 end end
  return n
end
as("Ann", function()
  GuildOS.db.points.mode = "epgp"
  check(snapsDuring(function() P:ApplyDecay(10) end) == 0, "an EPGP decay sends entries only")
  check(snapsDuring(function() P:Correct(K("Ana"), "ep", 5, "typo") end) == 0, "a correction sends its entry only")
  P:NoteVersion("1.22.9")
  check(snapsDuring(function() P:ApplyDecay(10) end) == 1, "with a client from before EPGP's two sides heard, the decay's snapshot follows")
  check(snapsDuring(function() P:Correct(K("Ana"), "ep", 5, "typo") end) == 1, "and the correction's")
  P.oldSidesAt = nil
  P:NoteVersion("1.23.0")
  check(not P:OldSidesHeard(), "a client with the two sides is no client from before")
  GuildOS.db.points.mode = "dkp"
end)

print(("points-snapshot-ops: %d checks passed"):format(checks))
