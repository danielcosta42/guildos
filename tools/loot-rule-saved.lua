-- A saved loot rule and the settings beside it, and why a roll was won (issue #778), on the real modules. A guild
-- on MS > OS with an answer of its own turned the attendance tiebreaker off and a 31 still beat a 55:
--   * the tiebreakers and the least attendance change a saved rule, the guild's or a core's; nothing else does;
--   * the raiders hear the loot master's own order (RULE) and what decided when the roll did not (WHY);
--   * neither says what the raid may not hear, and a client from before is told all it was.
--
--   luajit -e 'ADDON="."' tools/loot-rule-saved.lua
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

local ITEM = "|cff0070dd|Hitem:28770::::::::60:::::|h[Battleborn Armbraces]|h|r"
local function answer(name, key, roll, att, recv)
  LM.rolls[K(name)] = { name = name, class = "MAGE", rollType = key, roll = roll, att25 = att, recvCount = recv or 0, accts = {} }
end
local function keys(rule) local t = {} for i, e in ipairs(rule.order) do t[i] = e.k end return table.concat(t, " ") end
-- One item, the report's: 31 with the better attendance against 55. Returns who the rule puts first.
local function night(more)
  sent, said, LM.activeLoot, LM.rolls = {}, {}, nil, {}
  LM:AnnounceItem(ITEM, 1)
  answer("Hits Harder", "MS", 31, 92); answer("Boopy Dooper", "MS", 55, 80); answer("Kolo", "SELL", 53, 100)
  if more then more() end
  LM:EndRolling()
  return LM.activeLoot.sortedResults[1].name
end

-- ── The report ──────────────────────────────────────────────────────
check(keys(LR:For("")) == "response prio softres wishlist received attendance roll", "the loot system's rule reads both settings")
check(not LR:IsSaved("") and LR:SettingCounts("attTiebreaker", "") and LR:SettingCounts("recvPenalty", ""), "and its switches count")
check(LR:AddResponse("SELL", "sell"), "an answer of the guild's own")
check(LR:IsSaved("") and night() == "Hits Harder", "attendance decides, as in the report")
check(sentLike("RULE|" .. LM.activeLoot.sid .. "||custom|response;prio;softres;wishlist;received;attendance;roll"),
  "the raid is told the loot master's order: " .. tostring(sentLike("RULE|")))
check(sentLike("WHY|" .. LM.activeLoot.sid .. "|attendance 92%, over Boopy Dooper's 80%"), "and that attendance decided: " .. tostring(sentLike("WHY|")))
check((sentLike("STAND|") or ""):find("Hits Harder~MS~31~att. 92%", 1, true), "each row says its attendance: " .. tostring(sentLike("STAND|")))
check(LM:SetLootSetting("attTiebreaker", false, "") == false, "the switch turned off")
check(keys(LR:For("")) == "response prio softres wishlist received roll" and #LR:For("").responses == 3, "takes attendance out of the saved rule, and nothing else")
check(night() == "Boopy Dooper", "and the 55 wins")
check(not sentLike("WHY|") and not (sentLike("STAND|") or ""):find("att.", 1, true), "the roll decided: nothing more to say")

-- ── Received, and back ──────────────────────────────────────────────
local function won() LM.rolls[K("Boopy Dooper")].recvCount = 1 end
check(night(won) == "Hits Harder" and sentLike("WHY|"):find("received 0 items, fewer than Boopy Dooper's 1", 1, true), "an item received decides, and is said")
LM:SetLootSetting("recvPenalty", false, "")
check(night(won) == "Boopy Dooper" and keys(LR:For("")) == "response prio softres wishlist roll", "off, it does not")
LM:SetLootSetting("attTiebreaker", true, "")
LM:SetLootSetting("recvPenalty", true, "")
check(keys(LR:For("")) == "response prio softres wishlist received attendance roll", "on again, each goes back to its own place")
check(LM:SetLootSetting("recvPenalty", true, "") == true and keys(LR:For("")):find("received attendance roll", 1, true), "twice on is once")

-- ── The least attendance ────────────────────────────────────────────
check(LR:MinAttendance(LR:For("")) == 0, "none asked")
LM:SetLootSetting("minAttendancePct", 85, "")
local f = LR:For("").filters[1]
check(f.k == "attendance" and f.min == 85 and f.from == "MS" and f.to == "OS", "a saved rule takes the least attendance")
LM:SetLootSetting("minAttendancePct", 50, "")
check(#LR:For("").filters == 1 and LR:MinAttendance(LR:For("")) == 50, "changed, not added twice")
LM:SetLootSetting("minAttendancePct", 0, "")
check(#LR:For("").filters == 0, "0 takes it out")

-- ── A core, and the systems that read none ──────────────────────────
check(GuildOS.CoreManager:Create("Alpha") and LR:IsSaved("Alpha"), "a core with no choice plays the guild's saved rule")
LM:SetLootSetting("attTiebreaker", false, "Alpha")
check(not LR:OrdersBy("attendance", LR:For("Alpha")) and LR:OrdersBy("attendance", LR:For("")), "its switch makes the core's own rule, the guild's stays")
GuildOS.CoreManager:SetLootSystem("Alpha", "rolls")
check(not LR:IsSaved("Alpha") and not LR:OrdersBy("attendance", LR:For("Alpha")), "with a loot system of its own, the setting is read")
for _, sys in ipairs({ "dkp", "epgp", "plus1", "sk", "karma", "council" }) do
  GuildOS.CoreManager:SetLootSystem("Alpha", sys)
  check(not LR:SettingCounts("attTiebreaker", "Alpha") and not LR:SettingCounts("recvPenalty", "Alpha"), sys .. " reads neither switch")
end
GuildOS.IsOfficer = function() return false end
check(select(2, LM:SetLootSetting("attTiebreaker", false, "")) == "rule" and GuildOS.db.lootMaster.attTiebreaker ~= false, "a member changes no saved rule, nor the setting")
GuildOS.IsOfficer = function() return true end

-- ── What the raid may not hear ──────────────────────────────────────
LR:Set({ v = 1, model = "custom", order = { { k = "response" }, { k = "prio" }, { k = "attendance" }, { k = "roll" } } })
local hidden = LM.PriosHidden
LM.PriosHidden = function() return true end
night(function() LM.rolls[K("Hits Harder")].prioOrder = 1 end)
check(LM.activeLoot.sortedResults[1].name == "Hits Harder" and not sentLike("WHY|"), "a hidden priority decided: not said")
check(night() == "Hits Harder" and sentLike("WHY|"), "attendance did: said, as the chat line does")
LM.PriosHidden = hidden

-- ── The reasons of a row, whole in every language ──────────────────
do
  local real = GuildOS.L
  local byAll = { v = 1, order = { { k = "response" }, { k = "softres" }, { k = "wishlist" }, { k = "received" }, { k = "attendance" }, { k = "roll" } } }
  local c = { name = "Ana", rollType = "MS", roll = 5, softRes = {}, wishlist = { order = 2 }, recvCount = 1, att25 = 95 }
  LM.activeLoot = { sid = "A1", rule = byAll }
  for _, loc in ipairs({ "enUS", "ptBR", "esES", "deDE", "frFR", "itIT", "ruRU", "koKR", "zhCN", "zhTW" }) do
    local words = {}
    for k, v in io.open(ADDON .. "/Locales/" .. loc .. ".lua"):read("*a"):gmatch('\nL%["([^\n]-)"%] = "([^\n]-)"') do words[k] = v end
    local told = {}
    for k in pairs(words) do told[k] = real[k] end
    for k, v in pairs(words) do real[k] = v end
    local parts, at = LM:WhyParts(c, byAll)
    check(#parts == 4 and at == 4 and parts[4]:find("95%", 1, true), loc .. ": four reasons, the attendance last")
    LM.rolls = { a = c }
    check(LM:StandingPayloads("o")[1]:find("~" .. table.concat(parts, " \194\183 "), 1, true), loc .. ": a row carries them all")
    for max = 0, 80 do
      local text = LM:WhyFor(c, byAll, max)
      check(#text <= max and (text == "" or text:sub(-#parts[4]) == parts[4]), loc .. ": in " .. max .. " bytes the attendance is whole and the last to go: " .. text)
    end
    -- Forty raiders with long names: every row arrives, with fewer reasons if need be.
    LM.rolls = {}
    for i = 1, 40 do LM.rolls[i] = setmetatable({ name = ("Kolo Abracadabra%02d"):format(i) }, { __index = c }) end
    local out, rows = LM:StandingPayloads("e", "Kolo Abracadabra01"), 0
    for _, m in ipairs(out) do
      check(#m <= 250, loc .. ": under the game's limit")
      for _ in m:gmatch("~MS~") do rows = rows + 1 end
    end
    check(#out <= 8 and rows == 40, loc .. ": forty rows in " .. #out .. " messages: " .. rows)
    for k in pairs(words) do real[k] = told[k] end
  end
  LM.activeLoot, LM.rolls = nil, {}
end

-- ── A row drawn: whole reasons only, in the width there is ──────────
do
  local text
  local fs = { SetText = function(_, t) text = t end, GetStringWidth = function() return #text end }
  local why = "reserved \194\183 wishlist #2 \194\183 won 1 \194\183 att. 95%"
  LM._FitReasons(fs, "MS", why, 200)
  check(text == "MS \194\183 " .. why, "room for all: all of them")
  LM._FitReasons(fs, "MS", why, 30)
  check(text == "MS \194\183 reserved \194\183 att. 95%", "less room: whole reasons go, the attendance stays: " .. text)
  LM._FitReasons(fs, "MS", why, 5)
  check(text == "MS", "no room: the answer alone")
  LM._FitReasons(fs, "", "passed", 5)
  check(text == "passed", "a pass keeps its word")
end

-- ── The order on the wire ───────────────────────────────────────────
local long = string.rep("\208\150", 30)
local rule = { model = "custom", responses = { { key = "MS", label = "Main" } }, accounts = { { key = "plus1", name = "+1" }, { key = "k", name = long } },
  order = { { k = "response" }, { k = "account", acct = "plus1", dir = "low", plus = true }, { k = "account", acct = "k" }, { k = "roll", bonus = "k" } } }
local text = LR:EncodeOrder(rule, 200)
local back = LR:DecodeOrder(text)
check(back and #back.order == 4, "read back: " .. text)
back.responses = rule.responses
check(LR:OrderText(back) == "Main, less +1, more " .. long:sub(1, 24) .. ", the roll plus " .. long:sub(1, 24), "in words: " .. LR:OrderText(back))
check(#LR:EncodeOrder(rule, 90) <= 90 and LR:EncodeOrder(rule, 20) == nil, "names are cut before a step is; past that, nothing is sent")
check(LR:DecodeOrder("custom|" .. LR:EncodeOrder(rule, 90):match("|(.+)$")), "a name cut on a whole character still reads")
for _, bad in ipairs({ "", "custom", "custom|", "custom|nope", "custom|account", "custom|prio=lx", "custom|response|roll" }) do
  check(LR:DecodeOrder(bad) == nil, "not an order: " .. bad)
end

-- ── A raider ────────────────────────────────────────────────────────
LR:Set(nil)
LM.IsMasterLooter = function() return false end
LM.IsFromMasterLooter = function(_, s) return s == "Lead" end
local shown
LM.ShowRollPopup = function(self) shown = self.heard end
local function hear(msg, from) LM:OnAddonMessage(LM.PREFIX, msg, "RAID", from or "Lead") end
local ask = { responses = { { key = "MS", label = "MS" }, { key = "SELL", label = "sell" } } }
hear("RULE|AB|Alpha|custom|response;roll", "Bo")
check(not LM.pendingRule, "only the master looter says the rule")
hear("ASK|AB|20,-,0,1;MS=r;SELL=rsell"); hear("RULE|AB|Alpha|custom|response;received;roll"); hear("ANNOUNCE|" .. ITEM .. "|20|28770|0")
check(shown.told and shown.told.core == "Alpha", "the popup knows whose rule it is")
check(LM:HowDecided(nil, ask, shown.told) == "Decided in this order: MS > sell, fewer items received, the roll.", "and says the loot master's order: " .. LM:HowDecided(nil, ask, shown.told))
hear("WHY|AC|x"); check(not shown.decided, "why of another roll is not read")
hear("WHY|AB|attendance 92%, over Bo's 80%"); check(shown.decided == "attendance 92%, over Bo's 80%", "why of this one is")
hear("RULE|AD||custom|response"); hear("ASK|AE|20,-,0,1;MS=r"); hear("ANNOUNCE|" .. ITEM .. "|20|28770|0")
check(shown.told == nil, "the order of another roll is not this one's")
check(LM:HowDecided(nil, ask, nil):find("MS > sell, officer priority", 1, true), "with none, this client's own rule, as before")

print("loot-rule-saved: " .. checks .. " checks passed")
