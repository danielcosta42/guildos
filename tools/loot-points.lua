-- The accounts of the loot rule (issues #309, #319), run against the real Core/Core.lua,
-- Modules/CoreManager.lua, Modules/Points.lua, Modules/LootRule.lua and Modules/LootMaster.lua:
--   * with nothing set, points behave as before;
--   * a cap holds earnings back and the history says so; a refund is never held back;
--   * the guild's named reasons give their value, as many times as asked, up to their weekly cap;
--   * decay rounds to the nearest, up or down;
--   * a raid's end gives on time or late, stayed or left early, and the raid, once whoever ends it;
--   * a roll that costs to enter: everyone who asked pays, whoever lost gets part back, whoever cannot
--     pay is out of the roll, and an undo gives every one of them back what they paid;
--   * EPGP: priority is EP / (GP + base), under the minimum EP comes last, an item's GP follows its slot
--     and item level or the guild's own price, decay takes both sides, and the roll's end reads priority.
--
--   luajit -e 'ADDON="."' tools/loot-points.lua
--
-- Exits 1 on the first failed check.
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
local player = "Lead"   -- whose client this is: the raid's end is run from two officers' clients
function UnitFullName() return player, "Er" end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function GetInstanceInfo() return "Onyxia's Lair", "raid", 9, "", 40, 0, false, 249 end
function GetRealmName() return "Realm" end
local NOW = 1791000000
function GetServerTime() return NOW end
function GetTime() return 1 end
time = os.time
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function IsInRaid() return true end
function SendChatMessage() end
function GetLootMethod() return "master", 0 end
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
dofile(ADDON .. "/Modules/LootRule.lua")
dofile(ADDON .. "/Modules/LootMaster.lua")
dofile(ADDON .. "/Modules/LootHandover.lua")
GuildOS.db = { settings = { lootSystem = "dkp" }, members = {}, altLinks = {}, cores = {}, lootHistory = {},
  lootMaster = { awardHistory = {} }, points = {},
  raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
local LM, LR, P = GuildOS.LootMaster, GuildOS.LootRule, GuildOS.Points
GuildOS.IsOfficer = function() return true end
GuildOS.IsOfficerByName = function() return true end
P:Initialize()
local cfg = GuildOS.db.points.config
local function K(name) return GuildOS:GetPlayerKey(name) end
local function top() return GuildOS.db.points.log[1] end

local said = {}
LM.SafeSendAddon = function() end
LM.SafeSendChat = function(_, msg) said[#said + 1] = msg end
LM.SafeSendChatAuto = function(_, msg) said[#said + 1] = msg end
LM.MLNote = function(_, msg) said[#said + 1] = msg end   -- the loot master's own lines (#638)
LM.StopListeningForRolls = function() end
LM.IsMasterLooter = function() return true end

-- ── Nothing set: as before ──────────────────────────────────────────
P:Award(K("Ana"), 30, "boss")
check(P:Get(K("Ana")) == 30 and top().reason == "boss", "with no cap, an award adds whole")
check(P:PriceOf("|Hitem:1|h[x]|h") == 0, "and an item costs nothing until the guild says what")

-- An entry's name never repeats on a client, whatever the dice say: forty shares made in one second
-- used to meet now and then, and the other officers' clients dropped the second of the two.
local realRandom = math.random
math.random = function() return 7 end
local names, clash = {}, false
for i = 1, 40 do
  local e = P:MakeEntry("P" .. i .. "-Realm", 1, "share", "split")
  clash = clash or names[e.op] ~= nil
  names[e.op] = true
end
math.random = realRandom
check(not clash, "forty entries made in one second, with the same random bits, carry forty names")
local home = GuildOS.db.points
GuildOS.db.points = { mode = "dkp", config = cfg, standings = {}, log = {}, appliedOps = {}, appliedCount = 0 }
P:OnSync({ act = "delta", data = { entries = { { op = "6AC0B3C0-1F2E", key = K("Ana"), delta = 5, reason = "old", kind = "award", core = "" } } } })
P:OnSync({ act = "delta", data = { entries = { { op = "6AC0B3C0-1F2E", key = K("Ana"), delta = 5, reason = "old", kind = "award", core = "" } } } })
check(P:Get(K("Ana")) == 5, "an entry named the way of before is still read, once")
-- Audit R15: past 2,000 applied ops the oldest go, never the newest: a resent op still applies once.
local pool = GuildOS.db.points
pool.appliedOps["legacy-op"], pool.appliedCount = true, pool.appliedCount + 1
for i = 1, 2005 do P:MarkApplied("op" .. i, pool) end
check(pool.appliedCount <= 2000 and pool.appliedOps.op2005 and pool.appliedOps.op1000,
  "the de-dupe set drops its oldest ops, and keeps the newest")
check(pool.appliedOps.op1 == nil and pool.appliedOps["legacy-op"] == nil, "an op from before is among the oldest")
local n = 0
for _ in pairs(pool.appliedOps) do n = n + 1 end
check(n == pool.appliedCount, "and the count matches what is kept")
P:OnSync({ act = "delta", data = { entries = { { op = "6AC0B3C0-1F2F", key = K("Ana"), delta = 5, reason = "new", kind = "award", core = "" } } } })
for i = 2006, 2600 do P:MarkApplied("op" .. i, pool) end   -- the set passes 2,000 again and is pruned
check(pool.appliedCount < 2000, "the set was pruned")
P:OnSync({ act = "delta", data = { entries = { { op = "6AC0B3C0-1F2F", key = K("Ana"), delta = 5, reason = "new", kind = "award", core = "" } } } })
check(P:Get(K("Ana")) == 10, "an op resent across a prune still applies once")
GuildOS.db.points = home

-- ── The cap ─────────────────────────────────────────────────────────
cfg.cap = 25
P:Award(K("Bo"), 5, "raid")
P:Award(K("Bo"), 30, "boss")
check(P:Get(K("Bo")) == 25, "an earning stops at the cap")
check(top().delta == 20 and top().reason:find("cap reached: 20 of 30", 1, true), "and the history says how much fit: " .. top().reason)
P:Award(K("Bo"), 5, "boss")
check(P:Get(K("Bo")) == 25 and top().delta == 0 and top().reason:find("cap reached: 0 of 5", 1, true),
  "at the cap nothing adds, and the line is still there")
P:Charge(K("Bo"), 10, "item")
P:Refund(K("Bo"), 10, "undo")
check(P:Get(K("Bo")) == 25, "a charge and its refund leave the points where they were")
cfg.cap = 20
P:Refund(K("Bo"), 3, "undo")
check(P:Get(K("Bo")) == 28, "and a refund is never held to the cap")
cfg.cap = 0

-- ── Named reasons, with a weekly cap ────────────────────────────────
check(P:SetReason("Material donation", "Material donation", 1, 5), "an officer adds a reason")
check(P:SetReason("Gold", "Gold donation", 1, 2), "and another")
local mats = P:GetReasons()[1]
check(mats.key == "material" and mats.value == 1 and mats.weekly == 5, "its key is cut from its name")
local before = P:Get(K("Cy"))
P:AwardReason(K("Cy"), "material", 3)
check(P:Get(K("Cy")) == before + 3 and top().reason == "Material donation" and top().rk == "material",
  "three stacks give three points, under the reason's name")
P:AwardReason(K("Cy"), "material", 4)
check(P:Get(K("Cy")) == before + 5, "the fourth and fifth fit the week; the sixth and seventh do not")
check(top().reason:find("weekly cap reached: 2 of 4", 1, true), "and the history says so: " .. top().reason)
P:AwardReason(K("Cy"), "gold", 1)
check(P:Get(K("Cy")) == before + 6, "another reason has its own week")
P:AwardReason(K("Dee"), "material", 5)
check(P:Get(K("Dee")) == 5, "and another player their own")
local realNow = GetServerTime
function GetServerTime() return realNow() + 7 * 86400 end
P:AwardReason(K("Cy"), "material", 1)
check(P:Get(K("Cy")) == before + 7, "a week later the reason gives again")
GetServerTime = realNow
-- An entry dated more than a week ago, arriving late from another officer, leaves this week's count
-- alone: it used to wipe it, and the cap paid again.
check(P:WeeklyEarned(K("Dee"), "material") == 5, "Dee is at this week's cap")
P:ApplyEntry({ op = "late-1", key = K("Eve"), name = "Eve", delta = 1, rk = "material", reason = "Material donation",
  kind = "reason", ts = GetServerTime() - 8 * 86400 })
check(P:WeeklyEarned(K("Dee"), "material") == 5, "a late entry from weeks ago does not wipe this week's count")
local deeBefore = P:Get(K("Dee"))
P:AwardReason(K("Dee"), "material", 1)
check(P:Get(K("Dee")) == deeBefore, "so the cap still holds")
check(P:WeeklyEarned(K("Eve"), "material") == 0, "and what is that old counts for no week kept")
-- The week is the game's reset week, not a calendar week from Thursday 00:00 UTC, which fell in the
-- middle of the raid week: the cap paid on Wednesday at 23:00 and again on Thursday at 01:00.
GuildOS.RaidTracker = { GetCurrentGroup = function() return "" end,
  GetWeekNum = function(_, ts) return math.floor((ts - 1127228400) / 604800) end }   -- the Americas' reset
local thursday = math.floor(realNow() / 604800) * 604800 + 5 * 604800   -- a Thursday, 00:00 UTC
local clock = thursday - 3600
function GetServerTime() return clock end
before = P:Get(K("Bo"))
P:AwardReason(K("Bo"), "material", 5)
clock = thursday + 3600
P:AwardReason(K("Bo"), "material", 5)
check(P:Get(K("Bo")) == before + 5 and top().reason:find("weekly cap reached: 0 of 5", 1, true),
  "Wednesday 23:00 and Thursday 01:00 UTC are one reset week: the cap pays once")
-- The snapshot carries the week's figures: an officer who only got the snapshot does not pay again.
local sentSnap
GuildOS.SyncService = { NextRevision = function() return 1 end, ShouldApply = function() return true end,
  SetRevision = function() end, Publish = function(_, _, act, data) if act == "snapshot" then sentSnap = data end end }
P:BroadcastSnapshot()
check(sentSnap.weekly and sentSnap.weekly.v[K("Bo") .. "|material"] == 5, "the snapshot carries what each reason gave this week")
local home, away = GuildOS.db.points, { mode = "dkp", config = cfg, standings = {}, log = {}, appliedOps = {}, appliedCount = 0 }
GuildOS.db.points = away
P:OnSync({ act = "snapshot", rev = 1, data = { core = "", mode = "dkp", config = cfg, standings = { [K("Bo")] = { current = before + 5, earned = 5, spent = 0 } },
  weekly = { w = sentSnap.weekly.w, v = { [K("Bo") .. "|material"] = 5, [K("Cy") .. "|material"] = "many", [7] = 1 } } } })
P:AwardReason(K("Bo"), "material", 1)
check(P:Get(K("Bo")) == before + 5 and top().reason:find("weekly cap reached: 0 of 1", 1, true),
  "an officer who got the snapshot alone holds the cap too: " .. tostring(top() and top().reason))
P:AwardReason(K("Cy"), "material", 1)
check(top().delta == 1, "and takes from it only what is a figure")
P:OnSync({ act = "snapshot", rev = 2, data = { core = "", mode = "dkp", config = cfg,
  weekly = { w = sentSnap.weekly.w - 1, v = { [K("Dee") .. "|material"] = 5 } } } })
P:AwardReason(K("Dee"), "material", 1)
check(top().delta == 1, "another week's figures are not this week's")
GuildOS.db.points = home
GuildOS.SyncService = nil
-- Across the reset (Tuesday 15:00 UTC for the Americas) the reason gives again.
clock = 1127228400 + math.floor((thursday - 1127228400) / 604800 + 1) * 604800 + 3600
P:AwardReason(K("Bo"), "material", 2)
check(P:Get(K("Bo")) == before + 7, "after the weekly reset the reason gives again")
GetServerTime = realNow
GuildOS.RaidTracker = nil
check(P:AwardReason(K("Cy"), "nothing") == nil, "a reason the guild never set gives nothing")
check(P:SetReason("gold") and #P:GetReasons() == 1, "a reason with no value is removed")

-- ── Decay rounding ──────────────────────────────────────────────────
local function decayOf(points, how)
  GuildOS.db.points.standings = { [K("Eve")] = { current = points, earned = points, spent = 0, name = "Eve" } }
  cfg.decayRound = how
  P:ApplyDecay(10)
  return points - P:Get(K("Eve"))
end
check(decayOf(14, nil) == 1 and decayOf(15, nil) == 2, "to the nearest, as before: 1.4 is 1 and 1.5 is 2")
check(decayOf(11, "up") == 2 and decayOf(10, "up") == 1, "up: 1.1 is 2, and 1 stays 1")
check(decayOf(19, "down") == 1, "down: 1.9 is 1")
check(decayOf(0, "up") == 0, "and nothing decays from nothing")
cfg.decayRound = nil

-- ── The raid's end ──────────────────────────────────────────────────
-- Two officers' clients, each with its own copy of the pool and its own session of the same raid: Lead,
-- who leads it, zoned in first and Off thirty-seven seconds later, so the two sessions start apart.
-- (This check used to end one session object twice on one client, which could not fail: the awards
-- were named after the session's start, each client's own, and two clients paid the raid twice.)
GuildOS.db.points.standings = {}
cfg.onTimeAward, cfg.lateAward, cfg.stayedAward, cfg.leftEarlyAward, cfg.raidAward = 2, 1, 2, 1, 5
local poolLead = GuildOS.db.points
local function emptyPool() return { mode = "dkp", config = cfg, standings = {}, log = {}, appliedOps = {}, appliedCount = 0 } end
local poolOff = emptyPool()
local wire = {}
GuildOS.SyncService = { Publish = function(_, _, act, data) wire[#wire + 1] = { act = act, data = data } end }
local function client(name, pool) player = name; GuildOS.db.points = pool end
local function hears() for _, env in ipairs(wire) do P:OnSync(env) end end
local LEAD, OFF = K("Lead Er"), K("Off Er")
local function raidOf(start, leader, late)
  return { instanceID = 249, leader = leader, startTime = start, endTime = 1791000000, snapshots = {
    { time = 1, members = { [K("Ana")] = true, [K("Bo")] = true, [K("Cy")] = (not late) or nil } },
    { time = 2, members = { [K("Ana")] = true, [K("Bo")] = true, [K("Cy")] = true } },
    { time = 3, members = { [K("Ana")] = true, [K("Cy")] = true } },
  } }
end
local session = raidOf(1790990000, LEAD, true)
check(P:OnRaidEnd(session) == 0, "with nothing switched on, a raid's end gives nothing")
-- The boss auto-award, on for years, is not the raid-end awards' switch: a figure typed long ago in
-- "on time", which nothing read before, pays nothing until an officer switches the raid's end on.
cfg.autoAward = true
check(P:OnRaidEnd(session) == 0 and P:Get(K("Ana")) == 0, "the boss auto-award alone pays nothing at a raid's end")
cfg.autoAward = false
cfg.raidEndAwards = true
client("Off", poolOff)
check(P:OnRaidEnd(raidOf(1790990037, LEAD, true)) == 0 and P:Get(K("Ana")) == 0,
  "the client of an officer who does not lead the raid pays nothing")
client("Lead", poolLead)
check(P:OnRaidEnd(session) == 9, "the leader's client gives three awards to each of the three")
check(P:Get(K("Ana")) == 9, "there from the start to the end: 2 + 2 + 5")
check(P:Get(K("Bo")) == 8, "left early: 2 + 1 + 5")
check(P:Get(K("Cy")) == 8, "arrived late: 1 + 2 + 5")
check(P:OnRaidEnd(session) == 0 and P:Get(K("Ana")) == 9, "ended again on the same client: nothing twice")
client("Off", poolOff)
hears()
check(P:Get(K("Ana")) == 9 and P:Get(K("Cy")) == 8, "the other officer's client hears the awards once")
-- The lead passes to Off before Off's session closes, and Off's client saw Cy there from the start.
check(P:OnRaidEnd(raidOf(1790990037, OFF, false)) == 0 and P:Get(K("Ana")) == 9 and P:Get(K("Cy")) == 8,
  "a second client that ends the same raid, its session begun 37 seconds apart, pays nothing again")
hears()
check(P:Get(K("Ana")) == 9, "and hearing the same awards again changes nothing")
check(P:RaidNight(raidOf(1790990000)) == P:RaidNight(raidOf(1790990037))
  and P:RaidNight(raidOf(1790990000)) ~= P:RaidNight(raidOf(1790990000 + 86400)), "the raid night is the same on both, and another the day after")
-- A leader who is no officer: the officer the session saw whose key sorts first pays, on every client.
local isOfficerByName = GuildOS.IsOfficerByName
GuildOS.IsOfficerByName = function(_, name) return name == LEAD or name == OFF end
local function pugRaid(start)
  return { instanceID = 249, leader = K("Pug"), startTime = start, endTime = 1791090000, snapshots = {
    { time = 1, members = { [K("Ana")] = true, [LEAD] = true, [OFF] = true } } } }
end
client("Off", emptyPool())
check(P:OnRaidEnd(pugRaid(1791080037)) == 0, "with a leader who is no officer, the officer second by name pays nothing")
client("Lead", emptyPool())
check(P:OnRaidEnd(pugRaid(1791080000)) == 9 and P:Get(K("Ana")) == 9, "and the first by name pays, alone")
GuildOS.IsOfficerByName = isOfficerByName
GuildOS.SyncService = nil
client("Lead", poolLead)
cfg.raidEndAwards = nil
cfg.onTimeAward, cfg.lateAward, cfg.stayedAward, cfg.leftEarlyAward, cfg.raidAward = 0, 0, 0, 0, 0

-- ── A roll that costs to enter ──────────────────────────────────────
local LINK = "|cffa335ee|Hitem:16914::::::::60:::::|h[Netherwind Crown]|h|r"
function GetItemInfo() return "Netherwind Crown", LINK, 4, 76, 60, "Armor", "Cloth", 1, "INVTYPE_HEAD" end
GuildOS.db.points.standings = {}
cfg.entryCost, cfg.refundPct = 4, 50
P:Award(K("Ana"), 10, "x"); P:Award(K("Bo"), 10, "x"); P:Award(K("Cy"), 3, "x")
local rule = LR:Active()
check(rule.filters[1] and rule.filters[1].k == "points" and rule.filters[1].min == 4, "the rule closes the roll to whoever cannot pay it")
LM.GetPlayerContext = function() return { att25 = 100, recvThisLockout = 0 } end
said = {}
LM.activeLoot = { link = LINK, itemId = 16914 }
LM.rolls = {}
LM:RegisterRoll("Ana", "MS", 50)
LM:RegisterRoll("Bo", "MS", 90)
LM:RegisterRoll("Cy", "MS", 99)
check(LM.rolls[K("Cy")] == nil and said[#said]:find("not in this roll", 1, true), "3 points against 4 to enter: out, and told why")
LM:EndRolling(true)
LM.pendingTrades = {}
LM:AwardLoot("Bo", true)
check(P:Get(K("Bo")) == 6, "the winner pays the 4 to enter")
check(P:Get(K("Ana")) == 8, "whoever lost pays 4 and gets 2 back")
check(P:Get(K("Cy")) == 3, "and whoever was out pays nothing")
local lost
for _, e in ipairs(GuildOS.db.points.log) do
  if e.key == K("Ana") and e.delta == -2 then lost = e end
end
check(lost and lost.reason:find("4 paid, 2 back", 1, true), "the history says what was paid and what came back")
local award = LM:LastAward()
check(award and award.paid and #award.paid == 2, "the award keeps what each paid")
LM:UndoLastAward()
check(P:Get(K("Bo")) == 10 and P:Get(K("Ana")) == 10, "and an undo gives every one of them back what they paid")
-- What comes back is rounded to the nearest: 29% of 100 is 29 (it was 28, by a floor).
P:Award(K("Ana"), 200, "x"); P:Award(K("Bo"), 200, "x")
local entryPaid = P:ChargeEntry({ K("Ana"), K("Bo") }, K("Ana"), "Item", 100, 0.29 * 100)
check(entryPaid[1].amount == 100 and entryPaid[2].amount == 71, "100 to enter with 29% back: whoever lost pays 71, not 72")
check(P:ChargeEntry({ K("Ana"), K("Bo") }, K("Ana"), "Item", 3, 50)[2].amount == 1, "half of 3 back is 2, to the nearest")
-- An item sent to the disenchanter after a roll charges nobody: not who asked, not the disenchanter.
cfg.itemCost = 7
LM:SetDisenchanter("Dee")
local had = { Ana = P:Get(K("Ana")), Bo = P:Get(K("Bo")), Dee = P:Get(K("Dee")) }
said = {}
LM.activeLoot = { link = LINK, itemId = 16914 }
LM.rolls = {}
LM:RegisterRoll("Ana", "MS", 50)
LM:RegisterRoll("Bo", "OS", 90)
LM:EndRolling(true)
local lines = #GuildOS.db.points.log
LM:SendToDisenchanter(LINK, nil, 16914)
check(P:Get(K("Ana")) == had.Ana and P:Get(K("Bo")) == had.Bo and P:Get(K("Dee")) == had.Dee and #GuildOS.db.points.log == lines,
  "the Send to DE button after a roll with a price to enter charges nobody and gives nothing back")
check(LM:LastAward().player == "Dee" and LM:LastAward().paid == nil and LM:LastAward().charged == nil, "the award is the disenchanter's, with nothing to undo in points")
LM:UndoLastAward()
LM.pendingTrades = {}
cfg.itemCost = 0
cfg.entryCost, cfg.refundPct = 0, 0
check(#LR:Active().filters == 0, "with no cost to enter, the roll is open again")

-- ── EPGP ────────────────────────────────────────────────────────────
GuildOS.db.points.standings = {}
GuildOS:SetLootSystem("epgp")
check(P:GetMode() == "epgp", "choosing the EPGP system puts the points in EPGP")
check(GuildOS:LootSystemUsesPoints() and GuildOS:LootSystemShowsDKP(), "and it runs on the points window")
cfg.itemCost, cfg.baseGP, cfg.minEP, cfg.gpRefIlvl = 100, 50, 0, 0
P:Award(K("Ana"), 300, "boss"); P:Award(K("Bo"), 300, "boss"); P:Award(K("Cy"), 100, "boss")
check(P:EP(K("Ana")) == 300 and P:GP(K("Ana")) == 50 and P:PR(K("Ana")) == 6, "priority is EP over GP plus the base")
check(P:PriceOf(LINK) == 100, "a head costs what a chest does")
function GetItemInfo() return "Ring", LINK, 4, 76, 60, "Armor", "Misc", 1, "INVTYPE_FINGER" end
check(P:PriceOf(LINK) == 50, "a ring half of it")
cfg.gpRefIlvl = 50
check(P:PriceOf(LINK) == 100, "26 item levels above the reference, twice: 50 becomes 100")
cfg.gpRefIlvl = 0
P:SetItemPrice(16914, 77)
check(P:PriceOf(LINK) == 77, "the guild's own price for an item comes before any of it")
P:SetItemPrice(16914, 0)
-- A guild on another loot system whose points were already in the EPGP mode of before, changing
-- nothing: the one price per item, as it always paid. (Its ring was suddenly charged half.)
GuildOS.db.settings.lootSystem = "dkp"
check(P:GetMode() == "epgp" and GuildOS:GetLootSystem() == "dkp" and P:PriceOf(LINK) == 100,
  "points in the EPGP mode under another loot system: a ring costs the one price per item, as before")
check(P:PriceOf(LINK, "epgp") == 50, "the price is the system's the item is given under")
cfg.gpRefIlvl = 76
check(P:PriceOf(LINK) == 50, "and a guild that sets a reference item level has asked for the price by slot and level")
cfg.gpRefIlvl = 0
GuildOS.db.settings.lootSystem = "epgp"
function GetItemInfo() return "Netherwind Crown", LINK, 4, 76, 60, "Armor", "Cloth", 1, "INVTYPE_HEAD" end

check(LR:Active().order[2].k == "pr", "the EPGP rule reads priority after the answer")
LM.activeLoot = { link = LINK, itemId = 16914 }
LM.rolls = {}
LM:RegisterRoll("Ana", "MS", 5)
LM:RegisterRoll("Bo", "MS", 99)
LM:RegisterRoll("Cy", "MS", 100)
P:Charge(K("Bo"), 100, "an earlier item")
LM.rolls[K("Bo")].pr = P:PR(K("Bo"))
LM:EndRolling(true)
check(LM.activeLoot.sortedResults[1].name == "Ana" and LM.activeLoot.decidedBy == "pr",
  "the highest priority wins over the highest roll")
LM:AwardLoot("Ana", true)
check(P:GP(K("Ana")) == 150 and P:EP(K("Ana")) == 300 and P:PR(K("Ana")) == 2, "the award adds the item's GP, and EP stays")
-- A client from before EPGP's two sides reads the refund as EP earned (EP 600 and GP 100 where this one
-- holds 500 and 0): the undo is followed by a snapshot, which sets it right there, as after a decay.
-- Only while one is around (launch blocker 1): any snapshot may carry a stale view.
local undoSnaps = 0
GuildOS.SyncService = { NextRevision = function() return 1 end,
  Publish = function(_, _, act) if act == "snapshot" then undoSnaps = undoSnaps + 1 end end }
P:NoteVersion("1.20.0")
LM:UndoLastAward()
P.oldSidesAt = nil
GuildOS.SyncService = nil
check(P:GP(K("Ana")) == 50 and P:EP(K("Ana")) == 300, "an undo takes the GP back off, and adds no EP")
check(undoSnaps == 1, "and is followed by one snapshot, for the officers' clients from before")

cfg.minEP = 200
check(P:PR(K("Cy")) < P:PR(K("Bo")), "under the minimum EP comes after everyone who has it")
cfg.minEP = 0

P:ApplyDecay(10)
check(P:EP(K("Bo")) == 270 and P:GP(K("Bo")) == 140, "decay takes a tenth of EP and of GP: 300 and 100 become 270 and 90, plus the base")
local list = P:GetStandings()
check(list[1].pr and list[1].pr >= list[2].pr and list[2].pr >= list[3].pr, "the standings read by priority")

GuildOS:SetLootSystem("dkp")
check(P:GetMode() == "dkp" and P:EP(K("Bo")) == 270, "back to DKP, the same rows are still there")
-- EPGP that never went through SetLootSystem here (#661): the site's rule, the night's, a core's, or the choice
-- another officer published. The pool keeps the DKP mode it was saved with, and reads as EPGP all the same.
GuildOS.db.settings.lootSystem = "epgp"
check(GuildOS.db.points.mode == "dkp" and P:GetMode() == "epgp" and P:GetMode("") == "epgp",
  "the loot system in force is EPGP: the points read as EPGP, the saved mode untouched")
local list2 = P:GetStandings()
check(list2[1].pr ~= nil, "and the standings read by priority")
local e661 = P:Award(K("Bo"), 25, "boss")
check(e661 and e661.acct == "ep" and P:EP(K("Bo")) == 295, "an award takes the EP side")
P:Charge(K("Bo"), 25, "undo the test award")
GuildOS.db.settings.lootSystem = "dkp"
check(P:GetMode() == "dkp", "back on DKP, DKP again")

-- ── The site's EPGP rule sets the points' figures (#672) ──────────────
-- Immortal Outlaws (Discord): the site rule says 100 EP per boss and a base GP of 100, the pool's own
-- settings said 25 and 0, with the auto-award off. The rule in force wins, read-only in the game.
do
  GuildOS.db.points.standings = {}
  cfg.bossAward, cfg.baseGP, cfg.autoAward, cfg.raidEndAwards = 25, 0, false, false
  local site = { v = 1, model = "epgp", time = 30,
    responses = { { key = "MS", ask = "roll", plus = true, cost = 1 }, { key = "OS", ask = "roll", plus = false, cost = 0 } },
    order = { { k = "response" }, { k = "ratio", num = "ep", den = "gp" }, { k = "roll" } },
    effects = { { k = "charge", acct = "gp", price = "table" } },
    accounts = { { key = "ep", type = "balance", name = "EP", start = 0, earn = { { key = "boss", auto = "boss", value = 100 } } },
      { key = "gp", type = "balance", name = "GP", start = 100, floor = 100 } } }
  check(LR:Validate(site), "the site's EPGP rule reads whole")
  check(P:Setting("bossAward") == 25 and P:BaseGP() == 0, "with no such rule in force, the pool's own figures")
  local wasSite = LR.SiteGuild
  LR.SiteGuild = function() return site end   -- the guild's rule as guildos.me sends it (GOSGILD1, #613)
  local boss, byRule = P:Setting("bossAward")
  check(boss == 100 and byRule == true and P:BaseGP() == 100, "the rule in force: 100 EP per boss, base GP 100")
  check(P:Setting("raidAward") == 0 and P:Setting("onTimeAward") == 0, "what the rule earns nothing for is 0")
  check(P:GetMode() == "epgp", "the points read as EPGP")
  -- No price set ("GP of a chest piece" 0): EPGP charges 100 for a chest, the other slots their share (Daniel, #672).
  local wasCost = cfg.itemCost
  cfg.itemCost, cfg.gpRefIlvl = 0, 0
  check(P:PriceOf(LINK) == 100, "no price set: a head costs the default 100")
  local wasInfo = GetItemInfo
  GetItemInfo = function() return "Bands of the Abyss", LINK, 4, 76, 60, "Armor", "Misc", 1, "INVTYPE_FINGER" end
  check(P:PriceOf(LINK) == 50, "and a ring half of it")
  GetItemInfo = wasInfo
  P:SetItemPrice(16914, 30)
  check(P:PriceOf(LINK) == 30, "the guild's own price still comes first")
  P:SetItemPrice(16914, 0)
  check(P:PriceOf(LINK, "dkp") == 0, "a DKP guild with no price still pays nothing")
  cfg.itemCost = wasCost
  P:Award(K("Ana"), 0 + 300, "earlier")
  check(P:GP(K("Ana")) == 100 and P:PR(K("Ana")) == 3, "GP counts the rule's base: 300 / 100")
  -- A boss dies with the pool's auto-award off: the rule's figure is given all the same, by the raid leader.
  local units = { raid1 = "Lead", raid2 = "Ana" }
  local wasNum, wasExists, wasLeader, wasWhole = GetNumGroupMembers, UnitExists, UnitIsGroupLeader, GuildOS.Compat.UnitWholeName
  GetNumGroupMembers = function() return 2 end
  UnitExists = function(u) return units[u] ~= nil end
  UnitIsGroupLeader = function() return true end
  GuildOS.Compat.UnitWholeName = function(u) return units[u], "Realm", "MAGE" end
  P:OnBossKill("Rage Winterchill")
  check(P:EP(K("Ana")) == 400, "a boss kill gives the rule's 100 EP, though the pool's auto-award is off")
  -- The raid's end: the rule names no earn for it, so nothing is paid, though the rule now owns those figures.
  local session = { startTime = NOW - 3600, endTime = NOW, instanceID = 534, leader = K("Lead"),
    snapshots = { { members = { [K("Ana")] = true } }, { members = { [K("Ana")] = true } } } }
  check(P:OnRaidEnd(session) == 0, "the raid's end pays what the rule says: nothing here")
  LR.SiteGuild = wasSite
  check(P:Setting("bossAward") == 25 and P:BaseGP() == 0, "the rule gone, the pool's own figures again")
  GetNumGroupMembers, UnitExists, UnitIsGroupLeader, GuildOS.Compat.UnitWholeName = wasNum, wasExists, wasLeader, wasWhole
  GuildOS.db.points.standings = {}
end

-- ── EP for bank donations (Snuchyboochy) ────────────────────────────
do
  GuildOS:SetLootSystem("dkp")
  local ledger = {}
  local values = { [22854] = 30000 }   -- a flask: 3 gold at the auction house
  GuildOS.GuildBank = {
    Store = function() return { ledger = ledger } end,
    LineValue = function(_, e) local v = values[e.id] return v and v * (e.c or 0) or nil end,
    Coins = function(c) return tostring(c) .. "c" end,
  }
  local roster = { { "Lead-Er", 1, true }, { "Ana-Er", 1, true }, { "Zed-Er", 1, true }, { "Mo-Er", 5, true } }
  GetNumGuildMembers = function() return #roster end
  GetGuildRosterInfo = function(i) local r = roster[i] if r then return r[1], "R", r[2], 60, "", "", "", "", r[3] end end
  GuildOS.db.settings.officerMaxRank = 1
  local function addonOn(name) GuildOS.db.members[GuildOS:GetPlayerKey(name)] = { lastUpdate = 1 } end
  addonOn("Lead"); addonOn("Zed")
  local function bankLine(lid, t, n, k, ty, id, c, g) return { lid = lid, t = t, n = n, k = k, ty = ty, id = id, c = c, g = g } end
  ledger[1] = bankLine("1:d:22854:2:0:0:" .. (NOW - 100), NOW - 100, "Bea", 1, "d", 22854, 2)   -- before the switch
  check(#P:ApplyBankDonations() == 0, "off by default: nothing is granted")
  check(not P:SetBankEp(true, 2, "nope") and not P:SetBankEp(true, 0, "donate"), "a rate of nothing, or a reason the guild has not named, is refused")
  P:SetReason("donate", "Donation", 5, 20)   -- the guild's named reason: its weekly cap is 20
  check(P:SetBankEp(true, 2, "donate") and P:BankEpConfig().on and P:BankEpConfig().since == NOW, "an officer turns it on: 2 EP for each gold")
  NOW = NOW + 60
  ledger[2] = bankLine("1:d:22854:2:0:0:" .. NOW, NOW, "Bea", 1, "d", 22854, 2)       -- 6 gold of flasks: 12 EP
  ledger[3] = bankLine("0:d:0:0:50000:0:" .. NOW, NOW, "Cid", 0, "d", nil, nil, 50000) -- 5 gold: 10 EP
  ledger[4] = bankLine("1:w:22854:1:0:0:" .. NOW, NOW, "Bea", 1, "w", 22854, 1)        -- a withdrawal earns nothing
  ledger[5] = bankLine("1:d:99999:1:0:0:" .. NOW, NOW, "Dan", 1, "d", 99999, 1)        -- no price known yet
  -- Ana, an officer online with Guild OS whose name sorts first, grants; this client (Lead) does not.
  addonOn("Ana")
  check(not P:IsBankEpApplier() and #P:ApplyBankDonations() == 0, "only one officer's client grants: the first by name online with Guild OS")
  roster[2][3] = false
  check(P:IsBankEpApplier(), "with Ana offline it is this one (Zed sorts after, Mo is no officer)")
  local made = P:ApplyBankDonations()
  check(#made == 2 and P:Get(K("Bea")) == 12 and P:Get(K("Cid")) == 10, "deposits since the switch earn their worth: Bea 12, Cid 10")
  check(made[1].lid == ledger[2].lid and made[1].reason:find("line " .. ledger[2].lid, 1, true) and top().lid ~= nil,
    "each grant names its ledger line, in the points log too")
  check(#P:ApplyBankDonations() == 0, "a line is granted once")
  values[99999] = 200000   -- Dan's item has a price now: 20 gold, 40 EP, held to the weekly 20
  made = P:ApplyBankDonations()
  check(#made == 1 and P:Get(K("Dan")) == 20 and made[1].reason:find("weekly cap reached: 20 of 40", 1, true),
    "a line whose worth was unknown is granted once it is known, held to the reason's weekly cap")
  -- Another officer's client learns every grant from the entries, and never grants them again.
  local home = GuildOS.db.points
  local other = { mode = "dkp", config = home.config, standings = {}, log = {}, appliedOps = {}, appliedCount = 0 }
  GuildOS.db.points = other
  P:OnSync({ act = "delta", data = { entries = { made[1] } } })
  check(other.bankDone and other.bankDone[ledger[5].lid], "a grant received marks its line granted there")
  -- The same deposit read under another id on that client (its own read, an hour off): counted as granted.
  local saved = ledger[5]
  ledger[5] = bankLine("1:d:99999:1:0:0:" .. (NOW + 1800), NOW + 1800, "Dan", 1, "d", 99999, 1)
  other.bankDone[ledger[2].lid], other.bankDone[ledger[3].lid] = { t = ledger[2].t }, { t = ledger[3].t }
  check(#P:ApplyBankDonations() == 0 and P:Get(K("Dan")) == 20,
    "the same deposit under another line id is not granted twice")
  ledger[5] = saved
  GuildOS.db.points = home
  -- The snapshot carries what was granted.
  local sent
  GuildOS.SyncService = { Publish = function(_, _, act, data) if act == "snapshot" then sent = data end end,
    NextRevision = function() return 99 end, ShouldApply = function() return true end, SetRevision = function() end }
  P:InPool("", P.BroadcastSnapshot, P)
  check(sent and sent.bankDone and sent.bankDone[ledger[2].lid], "the guild pool's snapshot carries the granted lines")
  GuildOS.SyncService = nil
  check(P:SetBankEp(false) and not P:BankEpConfig().on and #P:ApplyBankDonations() == 0, "turned off, nothing more is granted")
  GuildOS.GuildBank = nil
end

print(("loot-points: %d checks passed"):format(checks))
