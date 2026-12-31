-- The Plus One (ADR-0057) and the raider's own /roll (ADR-0058), run against the real Core/Core.lua,
-- Core/Compat.lua, Core/Utils.lua, Core/Data.lua, Modules/CoreManager.lua, Modules/Points.lua,
-- Modules/LootRule.lua and Modules/LootMaster.lua:
--   * a contested main spec win adds one, an uncontested one or an off spec win none (unless the rule
--     says an uncontested one does too); the lowest +1 wins main spec and the roll breaks a tie; off
--     spec is the plain roll unless the rule orders it by the +1 too;
--   * the winner line names each one's +1; an undo takes the +1 back;
--   * the resets: the weekly raid reset, every N days, and one less a week never below nothing;
--   * a group keeps its own +1 unless the rule shares it with its elenco; an officer adjusts one with a
--     reason, kept in its history; officers' clients end on the same figures (decay included);
--   * the roll is the raider's own /roll: its line and the answer meet in any order, an answer whose line
--     never comes ranks last of its answer, a few seconds of grace for lines in flight, and the old way
--     (the loot master's addon draws) is a setting.
--
--   luajit -e 'ADDON="."' tools/loot-plusone.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. tostring(what) .. "\n")
    os.exit(1)
  end
end

-- ── A client: frames that take any call, a raid, a clock ────────────
local widgets, buttons = {}, {}
local function widget(fields)
  local w = fields or {}
  w.scripts = {}
  return setmetatable(w, { __index = function(_, k)
    if k == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
    if k == "SetText" then return function(self, t) self.text = t end end
    if k == "GetText" then return function(self) return self.text or "" end end
    if k == "GetWidth" or k == "GetHeight" then return function() return 80 end end
    if k == "GetStringWidth" then return function(self) return #(self.text or "") * 6 end end
    if k == "Hide" then return function(self) self.hidden = true end end
    if k == "Show" then return function(self) self.hidden = false end end
    if k == "IsShown" then return function(self) return not self.hidden end end
    if k == "CreateFontString" or k == "CreateTexture" then return function() return widget() end end
    if k == "GetChildren" or k == "GetRegions" then return function() return end end
    -- A method takes any call; a field the code keeps on a frame (f.ticker) is not there until set.
    if type(k) == "string" and k:find("^%u") then return function() end end
    return nil
  end })
end
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
format, strlower = string.format, string.lower
function CreateFrame(kind) local w = widget({ kind = kind }); widgets[#widgets + 1] = w; return w end
UIParent, GameTooltip = widget(), widget()
RAID_CLASS_COLORS = {}
function hooksecurefunc() end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetInstanceInfo() return "Karazhan", "raid", 9, "", 10, 0, false, 532 end
function GetRealmName() return "Realm" end
local NOW, CLOCK = 1791000000, 100
function GetServerTime() return NOW end
function GetTime() return CLOCK end
time, date = os.time, os.date
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function IsInRaid() return true end
function IsInGroup() return true end
function SendChatMessage() end
-- The raid's first is its master looter, as the game names one: by their place in the raid.
local lootMethod = { "master", nil, 1 }
function GetLootMethod() return lootMethod[1], lootMethod[2], lootMethod[3] end
local raid = { "Lead", "Ana", "Bo", "Cy", "Dee" }
function UnitIsGroupLeader(unit) return unit == "raid1" or unit == "player" end
function UnitIsGroupAssistant(unit) return unit == "raid2" end
function GetNumGroupMembers() return #raid end
function UnitClass() return "Mage", "MAGE" end
function UnitName(unit)
  if unit == "player" then return "Lead" end
  local i = tonumber(tostring(unit):match("^raid(%d+)$"))
  return i and raid[i] or nil
end
function UnitExists(unit) return UnitName(unit) ~= nil end
function UnitFullName(unit) return UnitName(unit) end
local timers = {}
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end,
  NewTimer = function(secs, fn)
    local t = { secs = secs, fn = fn, Cancel = function(self) self.cancelled = true end }
    timers[#timers + 1] = t
    return t
  end }
-- Fires the newest timer not cancelled, as the game would when its time comes.
local function fireTimer()
  for i = #timers, 1, -1 do
    local t = timers[i]
    if not t.cancelled then t.cancelled = true; t.fn(); return t end
  end
end
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs, SlashCmdList = {}, {}
local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Core/Data.lua")
dofile(ADDON .. "/Modules/CoreManager.lua")
dofile(ADDON .. "/Modules/Points.lua")
dofile(ADDON .. "/Modules/LootRule.lua")
dofile(ADDON .. "/Modules/LootMaster.lua")
dofile(ADDON .. "/Modules/LootHandover.lua")
GuildOS.db = { settings = { lootSystem = "rolls" }, members = {}, altLinks = {}, cores = {}, lootHistory = {},
  lootMaster = { awardHistory = {}, dkpMinBid = 10, dkpBidTime = 45 }, points = {},
  raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
local LM, LR, P = GuildOS.LootMaster, GuildOS.LootRule, GuildOS.Points
GuildOS.IsOfficer = function() return true end
GuildOS.IsOfficerByName = function() return true end
function GuildOS:ApplyFont() end
-- What the officers' sync would carry.
local published = {}
GuildOS.SyncService = {
  On = function() end, ShouldApply = function() return true end, SetRevision = function() end,
  NextRevision = function() return 1 end,
  Publish = function(_, dom, act, data) published[#published + 1] = { dom = dom, act = act, data = data } end,
}
P:Initialize()
local cfg = GuildOS.db.points.config
local function K(name) return GuildOS:GetPlayerKey(name) end

-- Everything this client sends or says, in order.
local sent, whispered, said, printed = {}, {}, {}, {}
local isML = true
LM.SafeSendAddon = function(_, _, payload, channel) sent[#sent + 1] = payload; check(channel == "RAID", "the raid channel") end
LM.SendEcho = function(_, payload) sent[#sent + 1] = payload end
GuildOS.Compat.SendAddonMessageNow = function(_, text, channel, target)
  whispered[#whispered + 1] = { text = text, channel = channel, target = target }
end
LM.SafeSendChat = function(_, msg) said[#said + 1] = msg end
LM.SafeSendChatAuto = function(_, msg) said[#said + 1] = msg end
LM.MLNote = function(_, msg) said[#said + 1] = msg end   -- the loot master's own lines (#638)
LM.IsMasterLooter = function() return isML end
LM.GetPlayerContext = function() return { att25 = 100, recvThisLockout = 0 } end
local realRollFrame = LM.ShowRollFrame
LM.ShowRollFrame = function() end
function GuildOS:Print(msg) printed[#printed + 1] = msg end
local function quiet() sent, whispered, said, printed = {}, {}, {}, {} end
local function all(list) return table.concat(list, "\n") end

-- The rolls the loot master's client draws, in order.
local draws, drawn = {}, 0
local realRandom = math.random
math.random = function(a, b)
  if a == 1 and (b == 100 or b == 99) then
    drawn = drawn + 1
    return table.remove(draws, 1) or 50
  end
  return realRandom(a, b)
end

local LINK = "|cffa335ee|Hitem:28770::::::::70:::::|h[Nathrezim Mindblade]|h|r"
local function announce()
  quiet()
  LM.lootWindowOpen = false
  LM:AnnounceItem(LINK, nil)
  return LM.activeLoot.sid
end
-- An answer as a raider's client sends it, heard by this one.
local function answer(from, sid, key, bid, note, channel)
  local msg = string.format("ANS|%s|%s|%d", sid, key, bid or 0)
  if note then msg = msg .. "|" .. note end
  LM:OnAddonMessage(LM.PREFIX, msg, channel or "RAID", from .. "-Realm")
end
local function row(name) return LM.rolls[K(name)] end

-- The week as the raid tracker counts it, from a region's reset.
local ORIGIN, WEEK, DAY = 1790000000, 604800, 86400
local group = ""
GuildOS.RaidTracker = {
  currentRaid = { startTime = NOW },
  GetCurrentGroup = function() return group end,
  ResetOrigin = function() return ORIGIN end,
  GetWeekNum = function(_, ts) return math.floor(((ts or 0) - ORIGIN) / WEEK) end,
}
local function at(ts) NOW = ts end
local function line(who, n, high) LM:ProcessSystemRoll(string.format("%s rolls %d (1-%d).", who, n, high or 100)) end
local function plus(name, pool) return P:Counter("plus1", K(name), pool) end

-- ── 1. The ready-made rule ──────────────────────────────────────────
local found = false
for _, sys in ipairs(GuildOS:LootSystemsHere()) do found = found or sys.key == "plusone" end
check(found, "Plus One is a loot system an officer picks")
GuildOS:SetLootSystem("plusone")
local rule = LR:Active()
check(LR:Validate(rule), "its rule is one the loot master plays")
local p1 = LR:PlusOne(rule)
check(p1 and p1.acct.reset == "lockout" and p1.effect.contested == true and p1.entry.plus == true,
  "by default: the weekly raid reset, a contested win only, main spec only")

-- ── 2. Contested, uncontested, ties, off spec (game rolls: the line first, the answer after) ──
local function rollOff(rolls)
  local sid = announce()
  for _, r in ipairs(rolls) do
    -- r = { name, answer, roll, order }: "line" first or "ans" first, the two meet either way.
    local high = r[2] == "OS" and 99 or 100
    if r[4] == "line" then line(r[1], r[3], high); answer(r[1], sid, r[2])
    else answer(r[1], sid, r[2]); if r[3] then line(r[1], r[3], high) end end
  end
  LM:EndRolling(true)
  return LM.activeLoot.sortedResults, sid
end
local res = rollOff({ { "Ana", "MS", 90, "line" }, { "Bo", "MS", 10 } })
check(res[1].name == "Ana" and res[1].roll == 90 and res[2].roll == 10 and not res[1].drawn, "the /roll numbers, in either order: ")
check(drawn == 0, "and the loot master's addon drew none")
LM:AwardLoot("Ana")
check(plus("Ana") == 1 and plus("Bo") == 0, "a contested main spec win is a +1")
res = rollOff({ { "Cy", "MS", 5 } })
LM:AwardLoot("Cy")
check(plus("Cy") == 0, "an uncontested main spec win adds none")
res = rollOff({ { "Bo", "OS", 80 }, { "Dee", "OS", 20 } })
LM:AwardLoot("Bo")
check(plus("Bo") == 0, "an off spec win adds none, contested or not")
-- Next item: lowest +1 first, the roll only between equals.
res = rollOff({ { "Ana", "MS", 99 }, { "Bo", "MS", 3 }, { "Cy", "MS", 40, "line" } })
check(res[1].name == "Cy" and res[2].name == "Bo" and res[3].name == "Ana",
  "main spec: the lowest +1 wins and the roll breaks the tie: " .. res[1].name .. res[2].name .. res[3].name)
check(said[#said] == "[+1] Cy wins (+1: 0) over Bo (+1: 0)", "the winner line names each one's +1: " .. tostring(said[#said]))
LM:CancelRolling()
res = rollOff({ { "Ana", "OS", 99 }, { "Bo", "OS", 3 } })
check(res[1].name == "Ana", "off spec is the plain roll, whatever the +1")
LM:CancelRolling()
res = rollOff({ { "Ana", "MS", 70 }, { "Bo", "MS", 20 } })
check(res[1].name == "Bo" and said[#said] == "[+1] Bo wins (+1: 0) over Ana (+1: 1)", "a +1 beats a higher roll: " .. tostring(said[#said]))
LM:CancelRolling()

-- The options, each a click of the officer's.
check(LR:SetPlusOption("uncontested", true) == true and LR:PlusOne().effect.contested == nil, "an uncontested win can count too")
res = rollOff({ { "Dee", "MS", 50 } })
LM:AwardLoot("Dee")
check(plus("Dee") == 1, "and then it adds one")
check(LR:SetPlusOption("offspec", true) == true and LR:PlusOne().entry.plus == nil, "the +1 can order off spec too")
res = rollOff({ { "Ana", "OS", 99 }, { "Bo", "OS", 3 } })
check(res[1].name == "Bo", "and then off spec goes by the +1 first")
LM:CancelRolling()
check(LR:SetPlusOption("offspec", false) and LR:SetPlusOption("uncontested", false), "back to the defaults")
check(LR:SetPlusOption("nonsense", true) == false, "an option that is none is refused")

-- ── 3. Undo ─────────────────────────────────────────────────────────
res = rollOff({ { "Cy", "MS", 60 }, { "Dee", "MS", 10 } })
check(res[1].name == "Cy", "Cy at 0 over Dee at 1")
LM:AwardLoot("Cy")
check(plus("Cy") == 1, "Cy's contested win counts")
local undone = LM:UndoLastAward()
check(undone and plus("Cy") == 0, "undoing the award takes the +1 back")
-- Given to somebody else instead: the +1 is the new winner's.
res = rollOff({ { "Cy", "MS", 60 }, { "Dee", "MS", 10 } })
LM:AwardLoot("Dee")
check(plus("Dee") == 2 and plus("Cy") == 0, "reassigned, the +1 goes with the item")
LM:UndoLastAward()
check(plus("Dee") == 1, "and comes off with its undo")

-- ── 4. Resets ───────────────────────────────────────────────────────
-- Weekly: the next lockout week starts everybody over.
at(ORIGIN + 5 * WEEK + DAY)
check(plus("Ana") == 0 and plus("Dee") == 0, "the weekly raid reset starts the +1 over")
P:AddCounter("plus1", K("Ana"), 2, "lockout")
check(plus("Ana") == 2, "this week's +1 counts this week")
-- Every N days.
check(LR:SetCounterReset("plus1", "days", nil, 3) == true and LR:PlusOne().acct.every == 3, "every 3 days")
check(LR:SetCounterReset("plus1", "days", nil, 99) == false, "never past 60 days")
local a = LR:PlusOne().acct
P:AdjustCounter(a, K("Bo"), 2, "seed")
check(P:RuleCounter(a, K("Bo")) == 2, "a 3-day +1 counts")
at(NOW + 3 * DAY)
check(P:RuleCounter(a, K("Bo")) == 0, "and starts over 3 days on")
-- One less a week, never below nothing.
check(LR:SetCounterReset("plus1", "decay") == true and LR:PlusOne().acct.every == nil, "one less each week")
a = LR:PlusOne().acct
at(ORIGIN + 10 * WEEK + DAY)
P:AdjustCounter(a, K("Cy"), 2, "seed")
P:AdjustCounter(a, K("Bo"), 1, "seed")
check(P:RuleCounter(a, K("Cy")) == 2, "a decaying +1 counts")
at(NOW + WEEK)
check(P:RuleCounter(a, K("Cy")) == 1 and P:RuleCounter(a, K("Bo")) == 0, "a week on it is one less")
at(NOW + 3 * WEEK)
check(P:RuleCounter(a, K("Cy")) == 0, "and never below nothing")
P:AdjustCounter(a, K("Cy"), 1, "won")
check(P:RuleCounter(a, K("Cy")) == 1, "a win after the floor counts from nothing, not from below it")
-- A decaying +1 between officers: an entry once, and a snapshot merged by when each key moved.
published = {}
P:AdjustCounter(a, K("Ana"), 3, "seed")
local entry = published[#published].data.entries[1]
check(entry.rs == "decay" and entry.reason == "seed", "told to the officers with how it resets and why")
local mine = GuildOS.db.points
local theirs = { mode = "dkp", config = {}, standings = {}, log = {}, appliedOps = {}, appliedCount = 0 }
GuildOS.db.points = theirs
for _ = 1, 2 do P:OnSync({ act = "cdelta", data = { entries = { entry } } }) end
check(plus("Ana") == 3, "another officer's client applies it once")
P:OnSync({ act = "cdelta", data = { entries = { { op = "bad1", key = "Ana-Realm", acct = "plus1", rs = "d99", per = 1, delta = 1 } } } })
check(plus("Ana") == 3, "an entry with a reset no client writes is no entry")
at(NOW + WEEK)
check(plus("Ana") == 2, "and decays it the same")
GuildOS.db.points = mine
check(plus("Ana") == 2, "as here")
P:BroadcastSnapshot()
local snap = published[#published].data
GuildOS.db.points = theirs
theirs.accounts = nil
P:OnSync({ act = "snapshot", rev = 5, data = { core = "", mode = "dkp", config = {}, standings = {}, accounts = snap.accounts } })
check(plus("Ana") == 2 and plus("Cy") == 0 and theirs.accounts.plus1.w[K("Ana")] == mine.accounts.plus1.w[K("Ana")],
  "a snapshot carries the decaying figures and their weeks")
check(snap.accounts.plus1.log == nil and snap.clog == nil and theirs.clog.plus1[1].reason == "seed",
  "but never the history, which each client keeps from the entries")
GuildOS.db.points = mine
-- The history of the +1: the officer's adjustments and the awards, newest first.
local log = P:CounterLog(a, 5)
check(#log >= 2 and log[1].reason == "seed" and log[1].delta == 3 and log[1].author, "the +1's history keeps who, how much and why")
check(P:AdjustCounter(a, K("Ana"), -50, "too many") and P:RuleCounter(a, K("Ana")) == 0, "an adjustment never takes below nothing")
check(P:AdjustCounter(a, K("Ana"), -1, "x") == nil, "and nothing to take is no adjustment")
local isOfficer = GuildOS.IsOfficer
GuildOS.IsOfficer = function() return false end
check(P:AdjustCounter(a, K("Ana"), 1, "x") == nil, "only an officer adjusts a +1")
GuildOS.IsOfficer = isOfficer
check(LR:SetCounterReset("plus1", "lockout") == true, "back to the weekly reset")

-- ── 5. Scope: a group's own, or its elenco's when the rule shares it ──
local CM = GuildOS.CoreManager
check(CM:Create("Elenco") and CM:Create("Kara"), "an elenco and its group")
GuildOS.db.cores.Elenco.discordTag, GuildOS.db.cores.Kara.discordTag = "elenco", "kara"
GuildOS.db.cores.Kara.discordParent = "elenco"
check(CM:ParentOf("Kara") == "Elenco", "Kara is the elenco's group")
local elencoPool, karaPool = CM:GetPointsDB("Elenco"), CM:GetPointsDB("Kara")
check(GuildOS:SetLootSystem("plusone", "Kara") == true, "the group plays the Plus One")
group = "Kara"
res = rollOff({ { "Ana", "MS", 90 }, { "Bo", "MS", 10 } })
LM:AwardLoot("Ana")
check(plus("Ana", karaPool) == 1 and plus("Ana", elencoPool) == 0, "a group's +1 is its own")
check(LR:SetPlusOption("shared", true, "Kara") == true and LR:For("Kara").accounts[1].shared == true, "the rule can share it")
res = rollOff({ { "Bo", "MS", 90 }, { "Cy", "MS", 10 } })
LM:AwardLoot("Bo")
check(plus("Bo", elencoPool) == 1 and plus("Bo", karaPool) == 0, "shared, the win counts in the elenco's")
check(published[#published].data.entries[1].core == "Elenco", "and is told to the officers as the elenco's")
res = rollOff({ { "Bo", "MS", 90 }, { "Dee", "MS", 10 } })
check(res[1].name == "Dee" and res[2].accts.plus1 == 1, "the group reads the elenco's +1")
LM:AwardLoot("Dee")
check(LM:UndoLastAward() and plus("Dee", elencoPool) == 0, "and an undo gives it back there")
group = ""

-- ── 6. A master looter who is no officer says whether the win was contested ──
GuildOS.IsOfficer = function() return false end
published = {}
res, sid = rollOff({ { "Cy", "MS", 5 } })
LM:AwardLoot("Cy")
local wonSent = false
for _, payload in ipairs(sent) do wonSent = wonSent or payload:find("^WON|") ~= nil end
check(not wonSent, "an uncontested win moves no +1, so no WON goes")
res, sid = rollOff({ { "Cy", "MS", 50 }, { "Dee", "MS", 5 } })
LM:AwardLoot("Cy")
local won
for _, payload in ipairs(sent) do if payload:find("^WON|") then won = payload end end
check(won and won:find("|C$"), "a contested one's WON says so: " .. tostring(won))
GuildOS.IsOfficer = isOfficer

-- ── 7. The raider's own /roll ───────────────────────────────────────
GuildOS:SetLootSystem("rolls")
local sid1 = announce()
check(sent[1]:find("^ASK|") ~= nil, "a loot master on game rolls sends no DRAW")
answer("Ana", sid1, "MS")
check(row("Ana").waiting and row("Ana").roll == nil and sent[#sent] == "ACK|" .. sid1 .. "|Ana|MS", "an answer waits for its /roll")
line("Ana", 42)
check(row("Ana").roll == 42 and not row("Ana").waiting, "and its line gives the number")
line("Ana", 99)
check(row("Ana").roll == 42, "a second /roll never changes the first number")
line("Bo", 77)
answer("Bo", sid1, "MS")
check(row("Bo").roll == 77 and not row("Bo").waiting, "the line can come first")
answer("Cy", sid1, "MS")
line("Dee", 12, 99)
check(row("Dee").rollType == "OS", "a typed /roll 1-99 with no click is the second answer")
line("Eve", 50)
check(row("Eve") == nil, "nobody outside the raid")
line("Cy", 50, 98)
check(row("Cy").waiting, "nor a range that is no answer's")
-- The time runs out with Cy's line not seen: a few seconds more for it.
local t = fireTimer()
check(LM.activeLoot.grace and not LM.activeLoot.ended and t.secs == 30, "an answer still waiting gives the roll a few seconds' grace")
answer("Dee", sid1, "MS")
check(row("Dee").rollType == "OS", "in which no new answer is taken")
fireTimer()
check(LM.activeLoot.ended, "then the roll ends")
res = LM.activeLoot.sortedResults
check(res[1].name == "Bo" and res[2].name == "Ana" and res[3].name == "Cy" and res[4].name == "Dee",
  "an answer whose /roll never came is last of its answer, before the next answer")
check(LM:RollText(row("Cy")) == "no roll seen", "and the window says so")
local told = false
for _, m in ipairs(printed) do told = told or m:find("No roll seen from: Cy", 1, true) ~= nil end
check(told, "and the loot master is told who")
LM:CancelRolling()
-- With the line in flight when the time runs out, it is read in the grace.
sid1 = announce()
answer("Ana", sid1, "MS")
fireTimer()
line("Ana", 64)
fireTimer()
check(LM.activeLoot.sortedResults[1].roll == 64, "a line read in the grace counts")
LM:CancelRolling()
-- With everyone's line seen the roll ends on time.
sid1 = announce()
line("Ana", 64)
answer("Ana", sid1, "MS")
fireTimer()
check(LM.activeLoot.ended, "no grace with nothing waiting")
LM:CancelRolling()

-- The old way, a setting: the loot master's addon draws, and says so first.
check(LM:SetLootSetting("mlDrawsRolls", true, "") == true and LM:MlDraws(), "the loot master can draw the rolls itself")
draws, drawn = { 33 }, 0
sid1 = announce()
check(sent[1] == "DRAW|" .. sid1 and sent[2]:find("^ASK|"), "DRAW goes before the buttons")
answer("Ana", sid1, "MS")
check(row("Ana").roll == 33 and row("Ana").drawn and drawn == 1, "and the answer gets its drawn number")
LM:CancelRolling()
LM:SetLootSetting("mlDrawsRolls", false, "")

-- +1 ties broken by game rolls.
GuildOS:SetLootSystem("plusone")
at(ORIGIN + 20 * WEEK)
sid1 = announce()
line("Ana", 11); answer("Ana", sid1, "MS")
answer("Bo", sid1, "MS"); line("Bo", 88)
LM:EndRolling(true)
check(LM.activeLoot.sortedResults[1].name == "Bo", "a +1 tie goes to the higher /roll")
LM:AwardLoot("Bo")
check(plus("Bo") == 1, "and the contested win counts")
sid1 = announce()
answer("Bo", sid1, "MS"); line("Bo", 100)
answer("Ana", sid1, "MS")
LM:EndRolling(true)
check(LM.activeLoot.sortedResults[1].name == "Bo", "an answer with no /roll is after one with, its +1 notwithstanding")
LM:CancelRolling()

-- ── 8. Where the /roll line was not read (Forever, Daniel's test of plusone1) ──
-- The settings' Test Roll Tracker opens an item with no announce: nothing listened, and the loot master's own
-- click rolled into a chat nobody read ("no roll seen"). A line is read while an answer waits for it.
GuildOS:SetLootSystem("rolls")
LM:StopListeningForRolls()
LM.testMode = true
LM.activeLoot = { link = LINK, itemId = 30110, startTime = NOW, endTime = NOW + 30 }
LM.rolls = { ["TestWarrior-Realm"] = { name = "TestWarrior", class = "WARRIOR", rollType = "MS", roll = 87 } }
local myRolls = {}
function RandomRoll(low, high) myRolls[#myRolls + 1] = high end
check(LM:EnterAnswer("Lead", "MS") and row("Lead").waiting and myRolls[1] == 100, "the loot master's own MS is its own /roll 1-100")
LM:OnSystemMessage("Lead rolls 35 (1-100).")
check(row("Lead").roll == 35 and not row("Lead").waiting, "and its line is read though nothing announced the item")
LM:OnSystemMessage("Lead rolls 99 (1-100).")
check(row("Lead").roll == 35, "the first number stands")
LM.activeLoot.ended = true
LM:OnSystemMessage("Dee rolls 50 (1-100).")
check(row("Dee") == nil, "and nothing is read once the item's answers are over")
LM.testMode = false
LM.activeLoot, LM.rolls = nil, {}

-- A surnamed raider on Forever: the line names "First Surname", the answer comes from "First-Surname".
local has = GuildOS.Client.has
local hadSurnames = has.surnames
has.surnames = true
raid[#raid + 1] = "Chehul Lightdrizzle"
local function chehul(n, high) LM:OnSystemMessage(string.format("Chehul Lightdrizzle rolls %d (1-%d).", n, high or 100)) end
for item, case in ipairs({ { "ans", 77 }, { "line", 76 }, { "ans", 4, 99, "OS" }, { "line", 23 } }) do
  local s = announce()
  local key = case[4] or "MS"
  if case[1] == "line" then chehul(case[2], case[3]) end
  LM:OnAddonMessage(LM.PREFIX, string.format("ANS|%s|%s|0", s, key), "RAID", "Chehul-Lightdrizzle")
  if case[1] == "ans" then chehul(case[2], case[3]) end
  local r = LM.rolls[K("Chehul Lightdrizzle")]
  check(r and r.name == "Chehul Lightdrizzle" and r.rollType == key and r.roll == case[2] and not r.waiting,
    string.format("item %d: a surnamed raider's /roll is matched to the answer (%s first)", item, case[1]))
  LM:EndRolling(true)
  LM:CancelRolling()
end
raid[#raid] = nil
has.surnames = hadSurnames

-- A party or solo test (testMode, as the settings' tests set it, since a roll is announced only in a raid):
-- the surnamed loot master's own /roll is read and matched, item after item.
local realInRaid = IsInRaid
IsInRaid = function() return false end
LM.testMode = true
has.surnames = true
for item, n in ipairs({ 36, 35, 77 }) do
  local sItem = announce()
  check(sItem ~= nil, "a test item is announced outside a raid")
  LM:TakeAnswer("Chehul Lightdrizzle", item == 1 and "OS" or "MS")
  chehul(n, item == 1 and 99 or 100)
  local r = LM.rolls[K("Chehul Lightdrizzle")]
  check(r and r.roll == n and not r.waiting, string.format("test item %d: the tester's own /roll is matched", item))
  LM:CancelRolling()
end
has.surnames = hadSurnames
LM.testMode = false
IsInRaid = realInRaid

print(string.format("loot-plusone: %d checks passed", checks))
