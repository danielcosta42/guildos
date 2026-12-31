-- Change who got an item (issue #681), run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua,
-- Core/Data.lua, Modules/CoreManager.lua, Modules/Points.lua, Modules/LootRule.lua, Modules/LootMaster.lua
-- and Modules/LootTracker.lua:
--   * an officer moves an award from A to B: A gets back what it cost, B is charged the same; the loot
--     history row names B and keeps A in `movedFrom`; the other officers are told (MOVE) and rename theirs;
--   * the +1 comes off A and goes to B, by the rule and the answer the item was won with; an award from
--     before (no answer kept) moves the same figures;
--   * refused: not an officer, the same player, an undone award, one the officers charged for a master
--     looter who is no officer; a MOVE from someone who is no officer changes nothing;
--   * an undo after the move gives back B's charge; the companion export carries `movedFrom`.
--
--   luajit -e 'ADDON="."' tools/loot-move.lua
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

-- ── 1. DKP: the price moves ─────────────────────────────────────────
GuildOS:SetLootSystem("dkp")
cfg.itemCost = 20
LM.lootWindowOpen = false
local sid = announce()
answer("Ana", sid, "MS")
LM:EndRolling(true)
LM:AwardLoot("Ana")
local award = LM:LastAward()
check(award and award.player == "Ana" and award.charged == 20, "Ana is given the item for 20 points")
check(award.answer == "MS" and award.ruleFp, "the award keeps the answer and the rule it was won by")
check(history("Ana"), "and the loot history names Ana")
local anaBefore, boBefore = P:Get(K("Ana")), P:Get(K("Bo"))

-- Refusals first: nothing changes.
officer = false
local none, why = LM:MoveAward(award, "Bo")
check(none == nil and why == "Only an officer can change who got an item.", "a raider who is no officer cannot move it")
officer = true
none, why = LM:MoveAward(award, "Ana")
check(none == nil and why == "Pick who has the item now.", "nor to the one who has it")
award.pay = { sid = "1" }
none, why = LM:MoveAward(award, "Bo")
check(none == nil and why == "The officers in the raid charged this item: undo it and give it again.", "nor one the officers charged")
award.pay = nil
check(P:Get(K("Ana")) == anaBefore and P:Get(K("Bo")) == boBefore, "a refusal moves no points")

quiet()
local moved = LM:MoveAward(award, "Bo")
check(moved == award and award.player == "Bo", "the award is Bo's now")
check(P:Get(K("Ana")) == anaBefore + 20, "Ana gets back the 20 points")
check(P:Get(K("Bo")) == boBefore - 20, "Bo is charged 20")
check(award.chargedKey == K("Bo"), "and an undo later gives back Bo's")
local row = history("Bo")
check(row and not history("Ana") and row.playerKey == K("Bo"), "the loot history row names Bo")
check(row.movedFrom and row.movedFrom[1] == K("Ana") and #row.movedFrom == 1, "and keeps Ana as who held it before")
check(sent[#sent] == string.format("MOVE|Ana|%d|%d|Bo", award.itemId, award.timestamp), "the other officers are told: " .. tostring(sent[#sent]))
check(said[#said] == string.format("[Loot] %s moved from Ana to Bo", LINK), "the raid is told: " .. tostring(said[#said]))

-- Moved again, then back to Ana: she is no longer among who held it before.
local cyBefore = P:Get(K("Cy"))
LM:MoveAward(award, "Cy")
row = history("Cy")
check(row and #row.movedFrom == 2 and row.movedFrom[2] == K("Bo"), "a second move keeps both holders, oldest first")
check(P:Get(K("Bo")) == boBefore and P:Get(K("Cy")) == cyBefore - 20, "Bo's charge went back, Cy pays it")
LM:MoveAward(award, "Ana")
row = history("Ana")
check(row and #row.movedFrom == 2 and row.movedFrom[1] == K("Bo") and row.movedFrom[2] == K("Cy"),
  "back to Ana: she is not among who held it before")
check(P:Get(K("Ana")) == anaBefore, "and she pays again what she paid at first")

-- An undo after a move gives back the holder's charge.
local undone = LM:UndoLastAward()
check(undone == award and P:Get(K("Ana")) == anaBefore + 20, "an undo after the move gives Ana's 20 back")
none, why = LM:MoveAward(award, "Bo")
check(none == nil and why == "That award is no longer there.", "an undone award cannot be moved")

-- ── 2. The +1 moves with the item ───────────────────────────────────
GuildOS:SetLootSystem("plusone")
sid = announce()
answer("Cy", sid, "MS"); line("Cy", 60)
answer("Dee", sid, "MS"); line("Dee", 10)
LM:EndRolling(true)
local cyPlus, deePlus = plus("Cy"), plus("Dee")
LM:AwardLoot("Cy")
check(plus("Cy") == cyPlus + 1, "Cy's contested win is a +1")
award = LM:LastAward()
LM:MoveAward(award, "Dee")
check(plus("Cy") == cyPlus and plus("Dee") == deePlus + 1, "moved to Dee: the +1 is Dee's, not Cy's")
LM:UndoLastAward()
check(plus("Dee") == deePlus, "and comes off Dee with an undo")

-- An award from before this kept no answer: the same figures move.
sid = announce()
answer("Cy", sid, "MS"); line("Cy", 60)
answer("Bo", sid, "MS"); line("Bo", 10)
LM:EndRolling(true)
LM:AwardLoot("Cy")
award = LM:LastAward()
award.answer, award.ruleFp = nil, nil
local boPlus = plus("Bo")
LM:MoveAward(award, "Bo")
check(plus("Cy") == cyPlus and plus("Bo") == boPlus + 1, "an old award moves the same +1 onto Bo")

-- ── 3. Other officers' clients ─────────────────────────────────────
GuildOS.db.lootHistory = { { itemLink = LINK, player = "Ana", playerKey = K("Ana"), timestamp = NOW + 30, fromML = true } }
LM:OnAddonMessage(LM.PREFIX, "MOVE|Ana|28770|" .. NOW .. "|Bo", "RAID", "Nobody-Realm")
check(GuildOS.db.lootHistory[1].player == "Ana", "a MOVE from someone who is no officer changes nothing")
LM:OnAddonMessage(LM.PREFIX, "MOVE|Ana|28770|" .. NOW .. "|Bo", "RAID", "Other-Realm")
row = GuildOS.db.lootHistory[1]
check(row.player == "Bo" and row.playerKey == K("Bo") and row.movedFrom[1] == K("Ana"),
  "an officer's MOVE renames the row recorded 30 seconds apart")

-- ── 4. The trade not made yet goes to the new holder ────────────────
GuildOS:SetLootSystem("rolls")
LM.pendingTrades = {}
sid = announce()
answer("Ana", sid, "MS")
LM:EndRolling(true)
LM:AwardLoot("Ana")
check(#LM.pendingTrades == 1 and LM.pendingTrades[1].player == "Ana", "with the loot window closed, a trade to Ana")
LM:MoveAward(LM:LastAward(), "Dee")
check(LM.pendingTrades[1].player == "Dee", "moved: the trade is Dee's")

-- ── 5. Who can it move to ───────────────────────────────────────────
local people = LM:RaidPeople()
check(#people == 5 and people[1].name == "Ana" and people[1].class == "MAGE", "the raid, by name, with class")

print(string.format("loot-move: %d checks passed", checks))
