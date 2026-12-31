-- An item given by hand (issue #738, "Award to..."), run against the real Core/Core.lua, Core/Compat.lua,
-- Core/Utils.lua, Core/Data.lua, Modules/CoreManager.lua, Modules/Points.lua, Modules/LootRule.lua,
-- Modules/LootMaster.lua and Modules/LootTracker.lua:
--   * with no roll: the item goes to who the loot master picks, for the answer picked; it is charged that answer's
--     price, its +1 counts, the history keeps the points and that the loot master decided, and an undo gives all back;
--   * where the rule charges the bid, the points typed are what is charged, and nothing typed gives nothing;
--   * over a roll that ended, whoever rolled better does not change who gets it nor what is written;
--   * disenchant goes to whoever is picked and costs nothing;
--   * refused: not the loot master, a roll open, an award on its way, an answer the rule has not; and what the game
--     refuses leaves the table as it was.
--
--   luajit -e 'ADDON="."' tools/loot-by-hand.lua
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
dofile(ADDON .. "/Modules/LootTracker.lua")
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

local officer = true
GuildOS.IsOfficer = function() return officer end
local officerNames = { ["Other-Realm"] = true }
GuildOS.IsOfficerByName = function(_, name) return officerNames[name] or false end
local function history(name)
  for _, e in ipairs(GuildOS.db.lootHistory) do if e.player == name then return e end end
end

local ITEM = { link = LINK }
local function charged(name) return history(name) and history(name).charged end

-- ── 1. No roll, DKP: the answer's price ─────────────────────────────
GuildOS:SetLootSystem("dkp")
cfg.itemCost = 20
LM.lootWindowOpen, LM.activeLoot, LM.rolls = false, nil, {}
local cost, typed = LM:HandPrice(ITEM, "Ana", "MS")
check(cost == 20 and not typed, "the panel says what Ana would pay: " .. tostring(cost))
check(LM.activeLoot == nil, "and asking the price opens nothing")
local before, plusBefore = P:Get(K("Ana")), plus("Ana")
quiet()
check(LM:AwardByHand(ITEM, "Ana", "MS") == true, "the item is given to Ana with no roll")
check(P:Get(K("Ana")) == before - 20, "for 20 points")
local award = LM:LastAward()
check(award.player == "Ana" and award.answer == "MS" and award.charged == 20, "the award keeps the answer and the charge")
check(charged("Ana") == 20, "the history says 20 points: " .. tostring(charged("Ana")))
local why = history("Ana").why
check(why and why.decidedBy == "ml", "and that the loot master decided")
for _, m in ipairs(sent) do check(not m:find("^ITEM|") and not m:find("^START|"), "nobody is asked to roll: " .. m) end
check(LM.pendingTrades[#LM.pendingTrades].player == "Ana", "with the loot window closed, it waits for the trade")
LM:UndoLastAward()
check(P:Get(K("Ana")) == before and plus("Ana") == plusBefore, "an undo gives back the points and the +1")

-- ── 2. Over a roll that ended ───────────────────────────────────────
local sid = announce()
draws = { 90, 10 }
answer("Bo", sid, "MS")
answer("Cy", sid, "OS")
local ok, said1 = LM:AwardByHand(ITEM, "Dee", "MS")
check(ok == nil and said1:find("Roll in progress", 1, true), "while a roll is open nothing is given by hand: " .. tostring(said1))
LM:EndRolling(true)
before = P:Get(K("Dee"))
local boBefore = P:Get(K("Bo"))
check(LM:AwardByHand(ITEM, "Dee", "MS") == true, "Dee, who rolled nothing, gets it")
award = LM:LastAward()
check(award.player == "Dee" and P:Get(K("Dee")) == before - 20 and P:Get(K("Bo")) == boBefore, "Dee pays, Bo does not")
why = history("Dee").why
check(why.decidedBy == "ml", "the history does not say Dee rolled best")
LM:UndoLastAward()

-- ── 3. A rule that charges the bid ──────────────────────────────────
LM.activeLoot, LM.rolls = nil, {}
GuildOS:SetLootSystem("dkpbid")
cost, typed = LM:HandPrice(ITEM, "Ana", "MS")
check(typed == true, "nobody bid: the points are typed")
ok, said1 = LM:AwardByHand(ITEM, "Ana", "MS", "")
check(ok == nil and said1 == "Type how many points." and LM.activeLoot == nil, "nothing typed, nothing given")
before = P:Get(K("Ana"))
check(LM:AwardByHand(ITEM, "Ana", "MS", "35") == true and P:Get(K("Ana")) == before - 35, "35 typed, 35 charged")
check(charged("Ana") == 35, "and written")
LM:UndoLastAward()
check(P:Get(K("Ana")) == before, "and given back by the undo")
GuildOS:SetLootSystem("dkp")

-- ── 4. Disenchant ───────────────────────────────────────────────────
LM.activeLoot, LM.rolls = nil, {}
before = P:Get(K("Cy"))
check(LM:AwardByHand(ITEM, "Cy", "DE") == true, "to disenchant, to Cy")
check(P:Get(K("Cy")) == before and LM:LastAward().player == "Cy", "Cy pays nothing")

-- ── 5. Refusals ─────────────────────────────────────────────────────
LM.activeLoot, LM.rolls = nil, {}
local n = #GuildOS.db.lootHistory
isML = false
check(LM:AwardByHand(ITEM, "Ana", "MS") == nil, "who is not the loot master gives nothing")
isML = true
ok, said1 = LM:AwardByHand(ITEM, "Ana", "NOPE")
check(ok == nil and said1 == "Pick how they get it.", "nor for an answer the rule has not")
check(LM:AwardByHand(ITEM, nil, "MS") == nil, "nor to nobody")
-- The corpse does not list them: nothing given, and the table as it was.
local realAward = LM.AwardLoot
LM.AwardLoot = function() end
local oldLoot, oldRolls = LM.activeLoot, LM.rolls
ok, said1 = LM:AwardByHand(ITEM, "Ana", "MS")
check(ok == nil and said1 == "Nothing was given: the chat line says why.", "the game refused: said so")
check(LM.activeLoot == oldLoot and LM.rolls == oldRolls, "and everything is as it was")
LM.AwardLoot = realAward
check(#GuildOS.db.lootHistory == n, "no refusal writes to the history")

print(string.format("loot-by-hand: %d checks passed", checks))
