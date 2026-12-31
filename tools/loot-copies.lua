-- Equal items in one roll (issue #772), on the real modules: a boss drops the same piece twice, everybody answers
-- once and the first two of the loot rule's order win one each.
--   * the raid's line, the popup's messages and who is named the winner, also on a client from before;
--   * the table goes to the other copy with the next winner picked, by the corpse or from the bags;
--   * the price, the entry, the contested +1 and the record of each award read who really lost;
--   * undo, fewer askers than copies, the same person twice, a council (one at a time).
--
--   luajit -e 'ADDON="."' tools/loot-copies.lua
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

DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
function hooksecurefunc() end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
format, strlower = string.format, string.lower
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetInstanceInfo() return "Karazhan", "raid", 9, "", 25, 0, false, 532 end
function GetRealmName() return "Realm" end
local NOW = 1791000000
function GetServerTime() return NOW end
function GetTime() return 1 end
time = os.time
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function IsInRaid() return true end
function IsInGroup() return true end
function SendChatMessage() end
function GetNumGroupMembers() return 0 end
function UnitClass() return "Mage", "MAGE" end
function UnitName() return "Lead" end
function UnitExists() return false end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end,
  NewTimer = function() return { Cancel = function() end } end }
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}
local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
for _, f in ipairs({ "Core/Core", "Core/Compat", "Core/Utils", "Modules/CoreManager", "Modules/Points", "Modules/LootRule",
  "Modules/LootMaster", "Modules/LootHandover" }) do dofile(ADDON .. "/" .. f .. ".lua") end
GuildOS.db = { settings = { lootSystem = "rolls" }, members = {}, altLinks = {}, cores = {}, lootHistory = {},
  lootMaster = { awardHistory = {} }, points = {},
  raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
local LM, LR, P = GuildOS.LootMaster, GuildOS.LootRule, GuildOS.Points
GuildOS.IsOfficer = function() return true end
GuildOS.IsOfficerByName = function() return true end
GuildOS.Print = function() end
P:Initialize()
local function K(name) return GuildOS:GetPlayerKey(name) end

local said, sent, recorded = {}, {}, {}
LM.SafeSendAddon = function(_, _, msg) sent[#sent + 1] = msg end
GuildOS.Compat.SendAddonMessage = function(_, msg) sent[#sent + 1] = msg end
LM.SafeSendChat = function(_, msg) said[#said + 1] = msg end
LM.SafeSendChatAuto = LM.SafeSendChat
LM.MLNote = function() end
LM.StopListeningForRolls = function() end
LM.IsMasterLooter = function() return true end
LM.ShowRollFrame = function() end
LM.ShowMyPopup = function() end
LM.ShowHandover = function() end
GuildOS.LootTracker = { RecordMLAward = function(_, row) recorded[#recorded + 1] = row end }
local function saidLike(t) for _, m in ipairs(said) do if m:find(t, 1, true) then return m end end end
local function sentLike(t) for _, m in ipairs(sent) do if m:find(t, 1, true) == 1 then return m end end end

local TIER = "|cffa335ee|Hitem:29760::::::::70:::::|h[Helm of the Fallen Champion]|h|r"
local OTHER = "|cffa335ee|Hitem:28453::::::::70:::::|h[Bracers of the White Stag]|h|r"
-- The corpse: what each slot holds; a give clears the slot at once.
local corpse, gaveTo = {}, {}
function GetNumLootItems() return 3 end
function GetLootSlotLink(i) return corpse[i] end
local RAID = { "Ana", "Bo", "Cid", "Dee" }
function GetMasterLootCandidate(_, i) return RAID[i] end
function GiveMasterLoot(slot, i) gaveTo[#gaveTo + 1] = RAID[i]; corpse[slot] = nil end
local function boss()
  NOW = NOW + 100
  corpse = { TIER, OTHER, TIER }
  LM.lootWindowOpen, LM.lootShownAt, LM.activeLoot, LM.rolls = true, NOW, nil, {}
  LM.lootItems = { { slot = 1, link = TIER }, { slot = 2, link = OTHER }, { slot = 3, link = TIER } }
  said, sent, recorded, gaveTo = {}, {}, {}, {}
  GuildOS.db.lootMaster.awardHistory = {}
end
local function answer(name, key, roll, bid)
  LM.rolls[K(name)] = { name = name, class = "MAGE", rollType = key, roll = roll, bid = bid, accts = {} }
end
local function first() return (select(3, LM:TableCandidates(LM.lootItems[3])) or {}).name end
local function item(i) return (LM:ItemState(LM.lootItems[i])) end

local ROLL = { v = 1, model = "custom", responses = { { key = "MS", ask = "roll", cost = 1 }, { key = "OS", ask = "roll", cost = 0.5 } },
  order = { { k = "response" }, { k = "roll" } } }
LR:Set(ROLL)

-- ── One roll, two winners ───────────────────────────────────────────
boss()
LM:AnnounceItem(TIER, 1)
check(LM.activeLoot.copies == 2 and saidLike("Roll: 2x " .. TIER), "the raid is told the roll is for two")
check(sentLike("COPIES|" .. LM.activeLoot.sid .. "|2"), "and so are the popups")
check(item(1) == "rolling" and item(3) == "rolling" and item(2) == "queued", "both copies are rolling, the other item is not")
answer("Ana", "MS", 90); answer("Bo", "OS", 99); answer("Cid", "MS", 70); answer("Dee", "MS", 20)
LM:EndRolling()
check(sentLike("WINNERS|" .. LM.activeLoot.sid .. "|Ana|Cid"), "main spec first: the two highest of the rule's order win")
check((sentLike("STAND|") or ""):find("|e|Ana|", 1, true), "a client from before reads the first one")
local text = LM:DecisionText(LM:StillAsking(), nil, true, 2)
check(text:find("Ana, Cid win one each", 1, true) and text:find("Cid: their roll 70 beats Dee's 20", 1, true), text)
LM:AwardLoot("Ana")
check(LM.activeLoot and LM.activeLoot.link == TIER and LM:CopiesLeft() == 1, "one given: the roll stays for the other")
check(item(1) == "awarded" and item(3) == "ended" and first() == "Cid", "the next winner is picked for the second copy")
check(recorded[1].why.decidedBy == "roll", "the first beat who got none, by the roll: " .. recorded[1].why.decidedBy)
LM:AwardLoot("Cid")
check(LM.activeLoot == nil and item(3) == "awarded" and item(2) == "queued", "both given: the roll is over")
check(gaveTo[1] == "Ana" and gaveTo[2] == "Cid" and #gaveTo == 2, "each got one from the corpse")
check(recorded[2].why.decidedBy == "roll" and recorded[2].player == "Cid", "the second one is the rule's too, not the loot master's pick")

-- ── Undo, a pick of the loot master's own, one asker, a second item ─
boss()
LM:AnnounceItem(TIER, 1)
answer("Ana", "MS", 90); answer("Bo", "MS", 50); answer("Cid", "MS", 40)
LM:EndRolling()
LM:AwardLoot("Ana")
check(LM:UndoLastAward() and LM:CopiesLeft() == 2 and first() == "Ana", "undone: the copy and its winner are back")
LM:AwardLoot("Cid")
check(recorded[#recorded].why.decidedBy == "ml", "given past the winners: the loot master's pick")
check(first() == "Ana", "and the other copy is still the best answer's")
LM:CancelRolling()

boss()
LM:AnnounceItem(TIER, 1)
answer("Ana", "MS", 90); answer("Bo", "PASS")
LM:EndRolling()
check(not sentLike("WINNERS|"), "one asker: one winner")
LM:AwardLoot("Ana")
check(LM.activeLoot == nil and item(3) == "queued", "nobody else asked: the second copy goes back to the list")
LM:AnnounceItem(TIER, 3)
check(LM.activeLoot.copies == 1 and said[#said] == "Roll: " .. TIER, "rolled again it is a roll for one")
LM:CancelRolling()
LM:AnnounceItem(OTHER, 2)
check(LM.activeLoot.copies == 1 and not said[#said]:find("2x", 1, true), "an item alone is announced as ever")
LM:CancelRolling()

-- One copy to disenchant, the other to its winner.
boss()
LM:AnnounceItem(TIER, 1)
answer("Ana", "MS", 90); answer("Bo", "MS", 50)
LM:EndRolling()
LM:AwardLoot("Dee", true, true)
check(LM:CopiesLeft() == 1 and first() == "Ana", "one disenchanted: the best answer still gets the other")
LM:CancelRolling()

-- ── Points ──────────────────────────────────────────────────────────
GuildOS.db.settings.lootSystem = "dkp"
for _, n in ipairs(RAID) do P:Award(K(n), 100, "start") end
local function points(n) return P:Get(K(n)) end
-- A second-price auction: one over the best bid that won nothing.
local function set(rule) check(LR:Set(rule) ~= nil and LR:Active().model == rule.model, "the test's rule is read") end
set({ v = 1, model = "custom", bid = { min = 5, step = 1 }, responses = { { key = "MS", ask = "bid", cost = 1 } },
  order = { { k = "bid" } }, effects = { { k = "charge", acct = "dkp", price = "second" } } })
boss()
LM:AnnounceItem(TIER, 1)
answer("Ana", "MS", nil, 80); answer("Bo", "MS", nil, 60); answer("Cid", "MS", nil, 30)
LM:EndRolling()
LM:AwardLoot("Ana"); LM:AwardLoot("Bo")
check(points("Ana") == 69 and points("Bo") == 69, "both pay one over the bid that lost: " .. points("Ana") .. ", " .. points("Bo"))
check(points("Cid") == 100, "and who lost pays nothing")

-- The price to enter: once a person.
for _, n in ipairs(RAID) do P:Award(K(n), 100 - points(n), "even") end
GuildOS.db.points.config.entryCost, GuildOS.db.points.config.refundPct = 10, 50
LR:Set(ROLL)
boss()
LM:AnnounceItem(TIER, 1)
answer("Ana", "MS", 80); answer("Bo", "MS", 60); answer("Cid", "MS", 30)
LM:EndRolling()
LM:AwardLoot("Ana")
check(points("Ana") == 90 and points("Bo") == 100 and points("Cid") == 95, "the first copy: its winner and who lost pay")
LM:AwardLoot("Bo")
check(points("Ana") == 90 and points("Bo") == 90 and points("Cid") == 95, "the second: its winner alone")
LM:UndoLastAward(); NOW = NOW + 1
LM:UndoLastAward()
check(points("Ana") == 100 and points("Bo") == 100 and points("Cid") == 100, "undone, all of it back")
GuildOS.db.points.config.entryCost = 0
GuildOS.db.settings.lootSystem = "rolls"

-- A +1 that counts only a contested win: two askers for two copies contest nothing.
for _, case in ipairs({ { { "Ana", "Bo" }, false }, { { "Ana", "Bo", "Cid" }, true } }) do
  boss()
  LM:AnnounceItem(TIER, 1)
  for i, n in ipairs(case[1]) do answer(n, "MS", 90 - i) end
  LM:EndRolling()
  LM:AwardLoot("Ana"); LM:AwardLoot("Bo")
  local log = GuildOS.db.lootMaster.awardHistory
  check(#log == 2, "two awards")
  LM.activeLoot, LM.rolls = { copies = 2, link = TIER, given = {} }, {}
  for i, n in ipairs(case[1]) do answer(n, "MS", 90 - i) end
  for _, n in ipairs({ "Ana", "Bo" }) do
    check(LR:Contested(LM.rolls[K(n)], (LM:Beaten(n))) == case[2], n .. " contested with " .. #case[1] .. " askers")
  end
end

-- Both to one person by hand: two awards of two names, so officers charge both.
boss()
LM:AnnounceItem(TIER, 1)
answer("Ana", "MS", 90); answer("Bo", "MS", 60)
LM:EndRolling()
local sid = LM.activeLoot.sid
LM:AwardLoot("Ana")
check(LM.activeLoot.sid == sid, "the roll keeps its name")
local ok = LM:AwardByHand(LM.lootItems[3], "Ana", "MS")
check(ok and gaveTo[2] == "Ana" and LM.activeLoot == nil, "the loot master can give the other to the same person")

-- ── From the bags ───────────────────────────────────────────────────
local bag = { { TIER, "timed", 3000 }, { TIER, "timed", 3000 }, { TIER, "bound" }, { OTHER, "timed", 3000 } }
GuildOS.Compat.BagIDs = function() return { 0 } end
GuildOS.Compat.GetContainerNumSlots = function() return #bag end
GuildOS.Compat.GetContainerItemInfo = function(_, s)
  return bag[s] and { itemID = tonumber(bag[s][1]:match("item:(%d+)")), hyperlink = bag[s][1] }
end
GuildOS.Compat.GetContainerItemLink = function(_, s) return bag[s] and bag[s][1] end
GuildOS.Compat.TradeTimeLeft = function(_, s) return bag[s][2], bag[s][3] end
boss()
LM.lootWindowOpen, LM.lootItems, LM.pendingTrades = false, {}, {}
LM:RollFromBag(0, 1)
check(LM.activeLoot.copies == 2, "two in the bags with trade time; the bound one is the loot master's own")
answer("Ana", "MS", 90); answer("Bo", "MS", 60); answer("Cid", "MS", 10)
LM:EndRolling()
LM:AwardLoot("Ana")
check(LM:CopiesInBags(TIER) == 1, "one waits for its trade: one left to roll")
LM:AwardLoot("Bo")
check(#LM.pendingTrades == 2 and LM.pendingTrades[1].player == "Ana" and LM.pendingTrades[2].player == "Bo",
  "both wait for their trades")
LM.pendingTrades = {}

-- ── A council votes for one at a time ───────────────────────────────
LR:Set({ v = 1, model = "custom", responses = { { key = "MS", ask = "roll", cost = 1 } }, order = { { k = "response" }, { k = "roll" } },
  decide = { by = "council", council = { quorum = 1 } } })
if LR:Council(LR:Active()) then
  boss()
  LM:AnnounceItem(TIER, 1)
  check(LM.activeLoot.copies == 1 and not said[1]:find("2x", 1, true), "a council's rule gives one at a time")
  LM:CancelRolling()
else
  check(false, "the test's rule has a council")
end
LR:Set(nil)

-- ── The raider's side ───────────────────────────────────────────────
LM.IsMasterLooter = function() return false end
LM.IsFromMasterLooter = function(_, s) return s == "Lead" end
local shown
LM.ShowRollPopup = function(self) shown = self.heard end
local spec = LR:Encode(ROLL, 20)
local function hear(msg, from) LM:OnAddonMessage(LM.PREFIX, msg, "RAID", from or "Lead") end
hear("COPIES|AB|2", "Bo")
check(not LM.pendingCopies, "only the master looter says how many")
hear("COPIES|AB|9")
check(not LM.pendingCopies, "nor a number past the limit")
hear("COPIES|AB|2"); hear("ASK|AB|" .. spec); hear("ANNOUNCE|" .. TIER .. "|20|29760|0")
check(shown and shown.copies == 2, "the popup knows it is for two")
hear("WINNERS|AC|Ana|Cid"); hear("WINNERS|AB|Ana|Cid", "Bo")
check(not shown.winners, "winners of another roll, or from somebody else, are not read")
hear("WINNERS|AB|Ana|Cid")
check(shown.winners and shown.winners[1] == "Ana" and shown.winners[2] == "Cid", "and names both")
hear("COPIES|AD|2"); hear("ASK|AE|" .. spec); hear("ANNOUNCE|" .. OTHER .. "|20|28453|0")
check(shown.copies == nil, "the count of another roll is not this one's")

print("loot-copies: " .. checks .. " checks passed")
