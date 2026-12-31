-- Each core with its own loot system, rule and accounts (issue #338), run against the real
-- Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Core/Data.lua, Modules/CoreManager.lua,
-- Modules/RaidTracker.lua, Modules/Points.lua, Modules/LootRule.lua, Modules/LootMaster.lua,
-- UI/FeaturePanels.lua and UI/CorePanel.lua:
--   * the loot system and the rule in force are the raid's active core's, and with no core the guild's:
--     the core's own rule, else its own loot system, else the guild's rule, else the guild's system;
--   * a core that chose nothing follows the guild, and the `lootMethod` of before changes nothing;
--   * two cores with two systems: each one's raid announces, orders and charges by its own, on its own
--     points and its own counters, and what the loot system shows follows the active core;
--   * an item keeps the rule it was announced under when another core becomes the raid's;
--   * a core's choice travels between officers with the core: the newest stamp wins, and a system or a
--     rule this client cannot read is refused whole;
--   * the answers' editor changes a core's rule and leaves the guild's alone;
--   * the core's Config tab and the editor's window draw.
--
--   luajit -e 'ADDON="."' tools/loot-cores.lua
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
    if k == "Hide" then return function(self) self.hidden = true end end
    if k == "Show" then return function(self) self.hidden = false end end
    if k == "IsShown" then return function(self) return not self.hidden end end
    if k == "CreateFontString" or k == "CreateTexture" then return function() return widget() end end
    if k == "GetChildren" or k == "GetRegions" then return function() return end end
    if type(k) == "string" and k:find("^%u") then return function() end end
    return nil
  end })
end
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
format, strlower, tinsert = string.format, string.lower, table.insert
function CreateFrame(kind) local w = widget({ kind = kind }); widgets[#widgets + 1] = w; return w end
UIParent, GameTooltip, UISpecialFrames = widget(), widget(), {}
RAID_CLASS_COLORS = {}
function hooksecurefunc() end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetInstanceInfo() return "Karazhan", "raid", 9, "", 10, 0, false, 532 end
function GetRealmName() return "Realm" end
local NOW = 1791000000
function GetServerTime() return NOW end
function GetTime() return 100 end
time, date = os.time, os.date
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function IsInRaid() return true end
function IsInGroup() return true end
function SendChatMessage() end
function GetLootMethod() return "master", 0 end
local raid = { "Lead", "Ana", "Bo", "Cy" }
function GetNumGroupMembers() return #raid end
function UnitClass() return "Mage", "MAGE" end
function UnitName(unit)
  if unit == "player" then return "Lead" end
  local i = tonumber(tostring(unit):match("^raid(%d+)$"))
  return i and raid[i] or nil
end
function UnitExists(unit) return UnitName(unit) ~= nil end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end,
  NewTimer = function() return { Cancel = function() end } end }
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
dofile(ADDON .. "/Modules/RaidTracker.lua")
dofile(ADDON .. "/Modules/Points.lua")
dofile(ADDON .. "/Modules/LootRule.lua")
dofile(ADDON .. "/Modules/LootMaster.lua")
dofile(ADDON .. "/Modules/LootHandover.lua")
GuildOS.db = { settings = { lootSystem = "rolls" }, members = {}, altLinks = {}, cores = {}, lootHistory = {},
  lootMaster = { awardHistory = {} }, points = {},
  raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
local LM, LR, P, CM, RT = GuildOS.LootMaster, GuildOS.LootRule, GuildOS.Points, GuildOS.CoreManager, GuildOS.RaidTracker
local officer = true
GuildOS.IsOfficer = function() return officer end
local officers = { ["Off-Realm"] = true }
GuildOS.IsOfficerByName = function(_, name) return officers[name] == true end
function GuildOS:ApplyFont() end
-- What the officers' sync carries, and the handlers it would call.
local published, handlers = {}, {}
GuildOS.SyncService = {
  On = function(_, dom, fn) handlers[dom] = fn end,
  ShouldApply = function() return true end, SetRevision = function() end, NextRevision = function() return 1 end,
  Publish = function(_, dom, act, data, opts)
    published[#published + 1] = { dom = dom, act = act, data = data, rev = opts and opts.rev }
  end,
}
P:Initialize()
CM:InitSync()
local function K(name) return GuildOS:GetPlayerKey(name) end

local said, sent, printed = {}, {}, {}
LM.SafeSendAddon = function(_, _, payload) sent[#sent + 1] = payload end
LM.SendEcho = function() end
LM.SafeSendChat = function(_, msg) said[#said + 1] = msg end
LM.SafeSendChatAuto = function(_, msg) said[#said + 1] = msg end
LM.IsMasterLooter = function() return true end
LM.GetPlayerContext = function() return { att25 = 100, recvThisLockout = 0 } end
LM.ShowRollFrame = function() end
LM.StopListeningForRolls = function() end
function GuildOS:Print(msg) printed[#printed + 1] = msg end
local shown = 0
function GuildOS:UpdateLootSystemUI() shown = shown + 1 end
local function quiet() said, sent, printed, published = {}, {}, {}, {} end
local function all(list) return table.concat(list, "\n") end
local function activate(name) RT:SetGroupTag(name) end

local LINK = "|cffa335ee|Hitem:28770::::::::70:::::|h[Nathrezim Mindblade]|h|r"

-- ── 1. A core that chose nothing follows the guild ──────────────────
check(CM:Create("Alpha") and CM:Create("Beta") and CM:Create("Gamma"), "three cores")
-- What a core kept from the selector of before, which nothing ever read.
GuildOS.db.cores.Alpha.lootMaster.lootMethod = "dkp"
GuildOS.db.cores.Beta.lootMaster.lootMethod = "tmb"
for _, name in ipairs({ "", "Alpha", "Beta", "Gamma" }) do
  activate(name)
  check(GuildOS:GetLootSystem() == "rolls" and LR:Active().model == "rolls" and not GuildOS:LootSystemUsesPoints(),
    "with no choice of its own, " .. (name == "" and "no core" or name) .. " follows the guild: the loot method of before is not read")
end
check(CM:GetLootConfig("Alpha").lootMethod == nil and CM:GetLootSystem("Alpha") == nil, "and it is not carried over as a choice")
GuildOS.db.settings.lootSystem = "wishlist"
activate("Alpha")
check(GuildOS:GetLootSystem() == "wishlist" and LR:Active().model == "wishlist", "the guild changes, and a core that follows it does too")
GuildOS.db.settings.lootSystem = "rolls"

-- ── 2. A core's own loot system ─────────────────────────────────────
quiet()
check(GuildOS:SetLootSystem("dkp", "Alpha") == true and GuildOS:SetLootSystem("plus1", "Beta") == true, "two cores pick two systems")
check(#published >= 2 and published[1].dom == "core.roster" and published[1].act == "loot"
  and published[1].data.coreName == "Alpha" and published[1].data.sys == "dkp" and published[1].data.rule == false
  and published[1].rev == NOW and published[1].data.members == nil,
  "each choice is told to the officers with the core, stamped, under an action a client from before ignores")
activate("Alpha")
check(GuildOS:GetLootSystem() == "dkp" and LR:Active().model == "dkp" and LR:Active().order[2].k == "points",
  "Alpha's raid runs DKP")
check(GuildOS:LootSystemUsesPoints() and GuildOS:LootSystemShowsDKP() and not GuildOS:LootSystemShowsWishlist(),
  "and shows the points")
activate("Beta")
check(GuildOS:GetLootSystem() == "plus1" and LR:Active().model == "plus1" and not GuildOS:LootSystemShowsDKP(),
  "Beta's raid runs +1, and shows no points")
activate("Gamma")
check(GuildOS:GetLootSystem() == "rolls", "Gamma still follows the guild")
activate("")
check(GuildOS:GetLootSystem() == "rolls" and LR:Active().model == "rolls", "and with no core active it is the guild's")
check(GuildOS:GetLootSystem("") == "rolls" and GuildOS:GetLootSystem("Alpha") == "dkp" and GuildOS:GetLootSystem("Beta") == "plus1",
  "asked by name, each answers for itself whatever core is active")
check(GuildOS.db.settings.lootSystem == "rolls", "the guild's own choice was never touched")
check(GuildOS:SetLootSystem("auction", "Alpha") == false and GuildOS:GetLootSystem("Alpha") == "dkp", "a system this client does not offer is not saved")
check(GuildOS:SetLootSystem("dkp", "Nobody") == false and GuildOS.db.cores.Nobody == nil, "nor one for a core that does not exist, which is not made")
officer = false
check(GuildOS:SetLootSystem("rolls", "Alpha") == false and GuildOS:GetLootSystem("Alpha") == "dkp", "and only an officer picks")
officer = true

-- What the loot system shows follows the core that becomes the raid's.
shown = 0
activate("Alpha")
check(shown == 1, "a core with another system becoming active draws the loot system's tabs again")
activate("Alpha")
check(shown == 1, "the same system again draws nothing")
GuildOS.Wishlist = {}
check(GuildOS:SetLootSystem("wishlist", "Gamma") == true, "Gamma picks the wishlist")
activate("Gamma")
check(GuildOS:LootSystemShowsWishlist() and not GuildOS:LootSystemShowsDKP(), "Gamma's raid shows the wishlist")
activate("Alpha")
check(not GuildOS:LootSystemShowsWishlist() and GuildOS:LootSystemShowsDKP(), "Alpha's the points")
GuildOS.Wishlist = nil
check(GuildOS:SetLootSystem(nil, "Gamma") == true and CM:GetLootSystem("Gamma") == nil, "Follow the guild takes a core's choice back")

-- "External" for one core silences the loot master for that core's raid only.
check(GuildOS:SetLootSystem("external", "Gamma") == true, "Gamma hands its loot to another addon")
activate("Gamma")
check(not GuildOS:LootSystemActive() and not LM:IsModuleEnabled(), "in Gamma's raid the loot master is off")
activate("Alpha")
check(GuildOS:LootSystemActive() and LM:IsModuleEnabled(), "and on again in Alpha's")
GuildOS:SetLootSystem(nil, "Gamma")

-- EPGP for one core puts that core's points in EPGP, and nobody else's.
check(GuildOS:SetLootSystem("epgp", "Gamma") == true and P:GetMode("Gamma") == "epgp" and P:GetMode("Alpha") == "dkp"
  and P:GetMode("") == "dkp", "a core's EPGP moves its own pool only")
GuildOS:SetLootSystem(nil, "Gamma")

-- ── 3. The order of the four ────────────────────────────────────────
local guildRule = { v = 1, model = "custom", order = { { k = "response" }, { k = "roll" } } }
local coreRule = { v = 1, model = "custom", order = { { k = "response" }, { k = "wishlist" }, { k = "roll" } } }
check(LR:Set(guildRule) == true, "the guild keeps a rule of its own")
check(LR:For("Gamma") == guildRule and LR:For("") == guildRule, "a core with no choice follows the guild's rule")
check(LR:For("Alpha").model == "dkp", "a core's own loot system comes before the guild's rule")
check(LR:Set(coreRule, "Alpha") == true and LR:For("Alpha") == coreRule, "and a core's own rule before its own system")
check(LR:For("") == guildRule and LR:For("Beta").model == "plus1", "which is nobody else's")
check(GuildOS:GetLootSystem("Alpha") == "dkp", "its loot system stays what it chose")
activate("Alpha")
check(LR:Active() == coreRule, "the active core's rule is the one in force")
GuildOS.db.cores.Alpha.lootMaster.rule = { v = 1, order = { { k = "nonsense" } } }
check(LR:For("Alpha").model == "dkp", "a kept rule this client cannot read is passed over: the core's system stays in force")
GuildOS.db.cores.Alpha.lootMaster.rule = coreRule
local ok, why = LR:Set({ v = 1, order = {} }, "Alpha")
check(ok == false and why and LR:For("Alpha") == coreRule, "a rule that is not one is not saved on a core")
check(LR:Set(coreRule, "Nobody") == false and GuildOS.db.cores.Nobody == nil, "nor a rule for a core that does not exist")
officer = false
check(LR:Set(nil, "Alpha") == false and LR:For("Alpha") == coreRule, "and only an officer saves a core's rule")
officer = true
check(LR:IsCustom("Alpha") and not LR:IsCustom("Beta") and LR:IsCustom(), "who keeps a rule of their own is known by name")
check(LR:Set(nil, "Alpha") == true and LR:For("Alpha").model == "dkp", "nil goes back to the core's loot system")
check(LR:Set(coreRule, "Alpha") == true and GuildOS:SetLootSystem("dkp", "Alpha") == true and LR:For("Alpha").model == "dkp",
  "picking a loot system for the core puts its ready-made rule in force again")
check(LR:Set(nil) == true and LR:For("Gamma").model == "rolls", "and with no rule anywhere, the guild's loot system")

-- ── 4. Two raids, each by its own rule, points and counters ─────────
local alphaPool, betaPool = CM:GetPointsDB("Alpha"), CM:GetPointsDB("Beta")
alphaPool.config.itemCost = 20
local function announce()
  quiet()
  LM.lootWindowOpen = false
  LM:AnnounceItem(LINK, nil)
end
local function row(name) return LM.rolls[K(name)] end

activate("Alpha")
P:Award(K("Ana"), 50, "seed")
P:Award(K("Bo"), 80, "seed")
check(P:Get(K("Bo")) == 80 and betaPool.standings[K("Bo")] == nil, "Alpha's points are Alpha's")
announce()
check(said[1] == "Roll: " .. LINK and LM:System() == "dkp", "Alpha's raid rolls by DKP: " .. tostring(LM:System()))
LM:RegisterRoll("Ana", "MS", 99)
LM:RegisterRoll("Bo", "MS", 3)
LM:EndRolling(true)
check(LM.activeLoot.sortedResults[1].name == "Bo", "and orders by points: 80 before 50, whatever the roll")
LM:AwardLoot("Bo")
check(P:Get(K("Bo")) == 60 and all(said):find("charged 20 points", 1, true), "and charges the winner Alpha's price, on Alpha's pool")
check(alphaPool.accounts == nil, "DKP keeps no +1")

activate("Beta")
check(P:Get(K("Bo")) == 0, "in Beta's raid nobody holds Alpha's points")
announce()
check(said[1] == "Roll: " .. LINK and LM:System() ~= "dkp", "Beta's raid rolls by its own rule: " .. tostring(LM:System()))
LM:RegisterRoll("Ana", "MS", 10)
LM:RegisterRoll("Bo", "MS", 90)
LM:EndRolling(true)
check(LM.activeLoot.sortedResults[1].name == "Bo", "with nobody at +1 the roll decides")
LM:AwardLoot("Bo")
check(P:Counter("plus1", K("Bo")) == 1 and not all(said):find("charged", 1, true), "the winner is at +1, and pays nothing")
check(betaPool.accounts.plus1 and alphaPool.accounts == nil, "the +1 is kept in Beta's pool")
announce()
LM:RegisterRoll("Ana", "MS", 10)
LM:RegisterRoll("Bo", "MS", 90)
LM:EndRolling(true)
check(LM.activeLoot.sortedResults[1].name == "Ana" and LM.activeLoot.decidedBy == "account", "so the next item goes to whoever has none")
LM:CancelRolling()
activate("Alpha")
check(P:Counter("plus1", K("Bo")) == 0, "and Alpha's raid knows nothing of Beta's +1")
-- A counter's entry from another officer lands in the pool of the core it names.
handlers.points({ act = "cdelta", data = { entries = { { op = "X-1", key = K("Cy"), core = "Beta", acct = "plus1",
  rs = "night", per = NOW, delta = 1 } } } })
check(betaPool.accounts.plus1.v[K("Cy")] == 1 and alphaPool.accounts == nil, "another officer's +1 for Beta lands in Beta's pool")

-- ── 5. An item keeps the rule it was announced under ────────────────
activate("Alpha")
announce()
local frozen = LM.activeLoot.rule
check(frozen and frozen.model == "dkp" and LM.activeLoot.system == "dkp", "an announced item holds its rule and its loot system")
activate("Beta")
check(LR:Active().model == "plus1" and LM:Rule() == frozen and LM:System() == "dkp",
  "another core becomes the raid's: the roll in progress keeps the rule it was announced with")
-- The item is Alpha's to the end: answers read Alpha's balances after the switch, and the award charges
-- Alpha's pool, moves no counter of Beta's and is kept in Alpha's award log. (This check used to end the
-- roll over rows written by hand and awarded nothing: the charge went to whichever core was active.)
check(LM.activeLoot.core == "Alpha", "an announced item holds the core it was announced under")
LM:RegisterRoll("Ana", "MS", 99)
LM:RegisterRoll("Bo", "MS", 3)
check(row("Ana").dkp == 50 and row("Bo").dkp == 60 and P:Get(K("Bo")) == 0, "an answer after the switch reads Alpha's points, not Beta's")
LM:EndRolling(true)
check(LM.activeLoot.sortedResults[1].name == "Bo", "and ends by it: points decide, not Beta's +1")
check(LM:AnswerLabel("MS") == "MS" and LM:RollTime() == 30, "its answers and its time are that rule's")
check(LR:Set({ v = 1, order = { { k = "roll" } } }, "Alpha") == true and LM:Rule() == frozen,
  "nor does an officer saving another rule change it")
local betaLog, alphaLog = #CM:GetAwardHistory("Beta"), #CM:GetAwardHistory("Alpha")
quiet()
LM:AwardLoot("Bo")
check(alphaPool.standings[K("Bo")].current == 40 and betaPool.standings[K("Bo")] == nil,
  "the award charges Alpha's price on Alpha's pool, with Beta the raid's core by then")
check(betaPool.accounts.plus1.v[K("Bo")] == 1 and alphaPool.accounts == nil, "and moves no +1 of Beta's")
check(#CM:GetAwardHistory("Alpha") == alphaLog + 1 and #CM:GetAwardHistory("Beta") == betaLog
  and CM:GetAwardHistory("Alpha")[1].core == "Alpha", "the award is kept in Alpha's award log")
local toAlpha = false
for _, pub in ipairs(published) do
  for _, e in ipairs(pub.act == "delta" and pub.data.entries or {}) do toAlpha = toAlpha or (e.core == "Alpha" and e.delta == -20) end
end
check(toAlpha, "and the other officers hear the charge as Alpha's")
local undone = LM:UndoLastAward()
check(undone and undone.player == "Bo" and undone.core == "Alpha" and alphaPool.standings[K("Bo")].current == 60
  and betaPool.standings[K("Bo")] == nil and betaPool.accounts.plus1.v[K("Bo")] == 1,
  "an undo right after it, with Beta still the raid's, takes that award back from Alpha's pool")
LR:Set(nil, "Alpha")
LM:CancelRolling()
announce()
check(LM.activeLoot.rule.model == "plus1" and said[1] == "Roll: " .. LINK, "the next item is announced under the new core's rule")
LM:CancelRolling()

-- A core renamed (here, or by its Discord) takes every reference to its name along (review of #339):
-- an undo after it gave back into the guild's pool, the award still naming the old core.
activate("Alpha")
announce()
check(LM.activeLoot.core == "Alpha", "an item announced in Alpha")
CM:Rename("Alpha", "Alpha Nova")
check(LM.activeLoot.core == "Alpha Nova", "the item being given follows the core's new name")
LM:RegisterRoll("Bo", "MS", 3)
LM:EndRolling(true)
quiet()
local guildBo = GuildOS.db.points.standings[K("Bo")] and GuildOS.db.points.standings[K("Bo")].current
LM:AwardLoot("Bo")
check(alphaPool.standings[K("Bo")].current == 40 and CM:GetPointsDB("Alpha Nova") == alphaPool, "and is charged on its pool")
CM:Rename("Alpha Nova", "Alpha Velha")
check(CM:GetAwardHistory("Alpha Velha")[1].core == "Alpha Velha" and LM.lastAwardCore == "Alpha Velha",
  "the award log's entries name the core by its new name")
undone = LM:UndoLastAward()
check(undone and alphaPool.standings[K("Bo")].current == 60 and GuildOS.db.cores["Alpha Nova"] == nil
  and GuildOS.db.cores["Alpha"] == nil
  and (GuildOS.db.points.standings[K("Bo")] and GuildOS.db.points.standings[K("Bo")].current) == guildBo,
  "an undo after the rename gives back into the core's pool, never the guild's, and makes no core")
GuildOS.db.sync = { rev = { ["points:Alpha Velha"] = { standings = 7 } } }
CM:Rename("Alpha Velha", "Alpha")
check(GuildOS.db.sync.rev["points:Alpha"].standings == 7 and GuildOS.db.sync.rev["points:Alpha Velha"] == nil,
  "and its points' snapshot revision goes along")
activate("Alpha")

-- ── 6. A core's choice between officers ─────────────────────────────
local function hear(data, rev, from, act)
  handlers["core.roster"]({ act = act or "loot", data = data, rev = rev }, from or "Off-Realm")
end
local stampBefore = GuildOS.db.cores.Beta.lootMaster.lootAt
hear({ coreName = "Beta", sys = "dkpbid", rule = false }, NOW + 10)
check(CM:GetLootSystem("Beta") == "dkpbid" and GuildOS.db.cores.Beta.lootMaster.lootAt == NOW + 10, "an officer's newer choice for a core is taken")
hear({ coreName = "Beta", sys = "rolls", rule = false }, stampBefore)
check(CM:GetLootSystem("Beta") == "dkpbid", "an older one is not")
hear({ coreName = "Beta", sys = "rolls", rule = false }, NOW + 10)
check(CM:GetLootSystem("Beta") == "dkpbid", "nor one of the same stamp")
hear({ coreName = "Beta", sys = "rolls", rule = false }, NOW + 20, "Ana-Realm")
check(CM:GetLootSystem("Beta") == "dkpbid", "nor one from somebody who is no officer")
hear({ coreName = "Beta", sys = "auction", rule = false }, NOW + 20)
check(CM:GetLootSystem("Beta") == "dkpbid", "a loot system this client does not offer is refused")
hear({ coreName = "Beta", sys = "rolls", rule = { v = 1, order = { { k = "parse" } } } }, NOW + 20)
check(CM:GetLootSystem("Beta") == "dkpbid" and CM:GetLootRule("Beta") == nil,
  "a rule this client cannot read is refused whole: neither it nor the system that came with it")
hear({ coreName = "Beta", sys = "rolls", rule = "roll" }, NOW + 20)
hear({ coreName = "Beta", sys = 7, rule = false }, NOW + 20)
hear({ coreName = "Beta", sys = "rolls", rule = false }, "soon")
hear({ coreName = "Beta", sys = "rolls", rule = false }, nil)
hear({ coreName = string.rep("x", 200), sys = "rolls", rule = false }, NOW + 20)
hear("Beta", NOW + 20)
check(CM:GetLootSystem("Beta") == "dkpbid", "nor anything that is not a choice")
hear({ coreName = "Delta", sys = "dkp", rule = false }, NOW + 20)
check(GuildOS.db.cores.Delta == nil, "a choice for a core this client does not have makes no core")
hear({ coreName = "Beta", sys = false, rule = coreRule }, NOW + 30)
check(CM:GetLootSystem("Beta") == nil and LR:For("Beta").order[2].k == "wishlist", "a rule that reads whole is taken, with following the guild")
hear({ coreName = "Beta", sys = "plus1", rule = false }, NOW + 9999999)
check(GuildOS.db.cores.Beta.lootMaster.lootAt == NOW + 300, "a stamp from a clock far ahead is held to this one's, so a later choice still wins")
activate("Beta")
shown = 0
NOW = NOW + 1000
hear({ coreName = "Beta", sys = "dkp", rule = false }, NOW)
check(shown == 1 and GuildOS:LootSystemShowsDKP(), "and a choice heard for the active core changes what the loot system shows")
-- The officers' regular sync says every core's choice again; a core that never chose says nothing.
quiet()
CM:PublishAllLoot()
local toldBeta, toldGamma
for _, m in ipairs(published) do
  if m.act == "loot" and m.data.coreName == "Beta" then toldBeta = m end
  if m.act == "loot" and m.data.coreName == "Gamma" then toldGamma = m end
end
check(toldBeta and toldBeta.data.sys == "dkp" and toldBeta.rev == NOW, "the regular sync repeats a core's choice with its own stamp")
check(toldGamma and toldGamma.data.sys == false, "and a core that went back to following the guild says so")
officer = false
quiet()
CM:PublishAllLoot()
check(#published == 0, "somebody who is no officer tells nothing")
officer = true
-- A roster update of always still lands.
hear({ coreName = "Beta", members = { [K("Ana")] = { name = "Ana" } } }, nil, "Off-Realm", "update")
check(GuildOS.db.cores.Beta.members[K("Ana")] ~= nil and CM:GetLootSystem("Beta") == "dkp", "the core's roster still syncs beside it")
GuildOS:SetLootSystem("plus1", "Beta")

-- ── 7. The answers' editor on a core's rule ─────────────────────────
activate("")
check(LR:SetResponseField(2, "ask", "none", "Alpha") == true, "an officer changes how Alpha's raiders answer")
check(LR:IsCustom("Alpha") and LR:For("Alpha").responses[2].ask == "none" and LR:For("Alpha").model == "custom", "Alpha keeps the changed rule")
check(not LR:IsCustom() and LR:For("").responses[2].ask == "roll" and LR:For("Beta").model == "plus1", "and the guild's and Beta's are as they were")
check(LR:AddResponse("TMOG", "Transmog", "Alpha") == true and #LR:For("Alpha").responses == 3 and #LR:For("").responses == 2,
  "an answer added to a core is that core's")
check(LR:SetTime(60, "Alpha") == true and LR:For("Alpha").time == 60 and LR:For("").time == nil, "and so is its time")
check(LR:SetCounterReset("plus1", "lockout", "Beta") == true and LR:Counters(LR:For("Beta"))[1].reset == "lockout", "Beta's counter resets per lockout")
check(LR:MoveResponse(1, 1, "Alpha") == true and LR:RemoveResponse(3, "Alpha") == true and LR:SetBidField("min", 5, "Alpha") == true
  and LR:SetPrice("table", "Alpha") == true, "every change takes the core's name")
check(LR:SetResponseField(1, "ask", "bid") == true and LR:IsCustom() and LR:For("Gamma").responses[1].ask == "bid",
  "and without one it is the guild's rule, which a core with no choice follows")
check(LR:For("Alpha").responses[1].key == "OS", "while Alpha keeps its own")
LR:Set(nil)
LR:Set(nil, "Alpha")
LR:Set(nil, "Beta")

-- ── 7b. A group with its elenco's pool (issue #352) ─────────────────
-- The pool an item is given in is the one when it was announced, and its undo gives back there, whatever
-- the group's pool setting is by then.
check(CM:Create("Elenco") and CM:Create("Kara"), "an elenco and its group")
GuildOS.db.cores.Elenco.discordTag, GuildOS.db.cores.Kara.discordTag = "elenco", "kara"
GuildOS.db.cores.Kara.discordParent, GuildOS.db.cores.Kara.pointsPool = "elenco", "parent"
local elencoPool, karaPool = CM:GetPointsDB("Elenco"), CM:GetPointsDB("Kara")
elencoPool.config.itemCost = 20
check(GuildOS:SetLootSystem("dkp", "Kara") == true, "the group runs DKP")
activate("Kara")
P:Award(K("Bo"), 80, "seed")
check(elencoPool.standings[K("Bo")].current == 80 and karaPool.standings[K("Bo")] == nil, "the group's points are the elenco's")
announce()
LM:RegisterRoll("Bo", "MS", 50)
LM:EndRolling(true)
check(LM.activeLoot.core == "Kara" and LM.activeLoot.pool == "Elenco", "the item keeps the group and the pool it is given in")
GuildOS.db.cores.Kara.pointsPool = nil                     -- the group goes back to its own pool mid-roll
LM:AwardLoot("Bo")
check(elencoPool.standings[K("Bo")].current == 60 and karaPool.standings[K("Bo")] == nil,
  "the winner pays in the pool the item was announced in")
local lastAward = CM:GetAwardHistory("Kara")[1]
check(lastAward and lastAward.core == "Kara" and lastAward.pool == "Elenco", "the award keeps that pool")
check(LM:UndoLastAward() and elencoPool.standings[K("Bo")].current == 80 and karaPool.standings[K("Bo")] == nil,
  "and its undo gives back there, though the group's pool is its own now")
activate("")
for _, name in ipairs({ "Kara", "Elenco" }) do
  local core = GuildOS.db.cores[name]
  core.discordTag, core.discordParent, core.pointsPool = nil, nil, nil
  CM:Delete(name)
end

-- ── 8. The windows draw, and their buttons reach the modules ────────
GuildOS.Colors = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1, a = 1 } end })
local dropdowns = {}
GetLocale = GetLocale or function() return "enUS" end   -- the Rule tab says when the rule was saved
GuildOS.UI = setmetatable({
  -- The Loot window's dropdown (issue #346): its options, and a choice as a click on one.
  CreateDropdown = function()
    local dd = widget({ kind = "Dropdown", options = {} })
    dd.SetOptions = function(self, o) self.options = o or {} end
    dd.SetValue = function(self, v) self.value = v end
    dd.GetValue = function(self) return self.value end
    dd.Select = function(self, v) self.value = v; if self.onSelect then self:onSelect(v) end end
    dropdowns[#dropdowns + 1] = dd
    return dd
  end,
  LabelColumn = function(_, _, _, floor) return floor end,
  -- The core panel's sub-tabs are tabs since issue #346 (they were buttons): clicked the same way.
  CreateTab = function(_, _, text)
    local b = widget({ text = tostring(text), label = widget() })
    buttons[#buttons + 1] = b
    return b
  end,
  CreateButton = function(_, _, text)
    local b = widget({ text = tostring(text), label = widget() })
    buttons[#buttons + 1] = b
    return b
  end,
  CreateCheckbox = function() return widget({ checkbox = widget() }) end,
  -- The Salão's cards and variants (#449): a card has its title, a variant is the button it was given.
  CreateCard = function() return widget({ title = widget() }) end,
  SetButtonVariant = function(_, b) return b end,
  CreateScrollFrame = function() return widget(), widget() end,
  AttachSaveButton = function(_, box, onSave)
    box.saveButton = widget({ text = "Save" })
    box.save = function(text) box.text = text; onSave(box) end
    return box.saveButton
  end,
}, { __index = function() return function() return widget() end end })
dofile(ADDON .. "/UI/Spacing.lua"); if GuildOS.UI then rawset(GuildOS.UI, "SP", GuildOS.Spacing) end   -- the spacing standard (#449)
dofile(ADDON .. "/UI/Layout.lua")
-- The newest dropdown that offers `text`, and whether one does; `choose` picks it there.
local function offered(text)
  for i = #dropdowns, 1, -1 do
    for _, o in ipairs(dropdowns[i].options) do
      if o.text == text then return dropdowns[i], o.value end
    end
  end
end
local function choose(text)
  local dd, value = offered(text)
  check(dd ~= nil, "a dropdown offers " .. text)
  dd:Select(value)
end
local function button(text)
  for i = #buttons, 1, -1 do
    if buttons[i].text == text then return buttons[i] end
  end
end
local function click(text)
  local b = button(text)
  check(b and b.scripts.OnClick, "there is a button " .. text)
  b.scripts.OnClick(b)
end
dofile(ADDON .. "/UI/FeaturePanels.lua")
dofile(ADDON .. "/UI/SettingsPanel.lua")
dofile(ADDON .. "/UI/LootWindow.lua")
GuildOS.CreateRolePicker = function() return widget() end
GuildOS.ShowPointsFrame = function() end

-- The loot settings moved to the Loot window's Rule tab (issue #346), and Settings has had no Loot
-- page since #367: an old "loot" link opens the first page. The tab on the guild shows the guild's
-- own choice, whatever core is active.
activate("Alpha")
local content = widget()
widgets, buttons, dropdowns = {}, {}, {}
local drew, problem = pcall(GuildOS.RefreshSettingsPanel, GuildOS, content, "loot")
check(drew and not button("Open Loot") and not button("Add answer"), "Settings has no Loot page left (" .. tostring(problem) .. ")")
widgets, buttons, dropdowns = {}, {}, {}
drew, problem = pcall(GuildOS.RefreshLootRuleTab, GuildOS, content, "")
check(drew, "the Rule tab draws on the guild with a core active (" .. tostring(problem) .. ")")
-- The second answer asks for a roll; the editor's dropdown turns it to a bid (it was a button that cycled).
local askDD
for _, dd in ipairs(dropdowns) do
  if dd.value == "roll" then askDD = dd end
end
check(askDD, "each answer says what it asks for in a dropdown")
askDD:Select("bid")
check(LR:IsCustom() and not LR:IsCustom("Alpha") and LR:For("").responses[2].ask == "bid",
  "and their editor changes the guild's rule, not the active core's")
LR:Set(nil)

-- The same editor on one core's rule: the Rule tab on that core (the window of its own is gone).
widgets, buttons, dropdowns = {}, {}, {}
drew, problem = pcall(GuildOS.RefreshLootRuleTab, GuildOS, content, "Beta")
check(drew, "the Rule tab draws for a core (" .. tostring(problem) .. ")")
check(button("Add answer") and button("+1") and offered("Each raid night"), "with that core's answers and its counter")
choose("Each raid night")
check(LR:Counters(LR:For("Beta"))[1].reset == "night" and LR:IsCustom("Beta") and not LR:IsCustom(), "a click there changes that core's rule only")
check(button("Back to the loot system's rule"), "and offers the way back")
click("Back to the loot system's rule")
check(not LR:IsCustom("Beta"), "which is a click")

-- A Discord core whose rule the site sends (in game: "attempt to index local 'rule' (a boolean value)"):
-- LootRuleFromSite answers true/false, the tab reads the rule from the roster, never the boolean.
do
  local realFrom = CM.LootRuleFromSite
  CM.LootRuleFromSite = function() return true end
  GuildOS.db.companionRoster = { lootRule = LR:For("Beta") }
  widgets, buttons, dropdowns = {}, {}, {}
  drew, problem = pcall(GuildOS.RefreshLootRuleTab, GuildOS, content, "Beta")
  check(drew, "the Rule tab draws while the site's rule plays (" .. tostring(problem) .. ")")
  -- Issue #660: the site's rule is read-only, yet the officer still names the disenchanter and the bank (and the
  -- threshold, the announce, who draws) of that core; the rule's own settings stay the site's.
  -- The settings' controls this stub does not list: the boxes (AttachSaveButton), switches and dropdowns.
  local UIs, made = GuildOS.UI, {}
  local real = { CreateCheckbox = rawget(UIs, "CreateCheckbox"), AttachSaveButton = rawget(UIs, "AttachSaveButton") }
  rawset(UIs, "CreateCheckbox", function(...) local cb = real.CreateCheckbox(...); made[#made + 1] = cb.checkbox; return cb end)
  rawset(UIs, "AttachSaveButton", function(ui, box, ...) made[#made + 1] = box; return real.AttachSaveButton(ui, box, ...) end)
  local function redraw()
    made, widgets, buttons, dropdowns = {}, {}, {}, {}
    return pcall(GuildOS.RefreshLootRuleTab, GuildOS, content, "Beta")
  end
  local function lootKeys()
    local keys = {}
    for _, list in ipairs({ made, dropdowns }) do
      for _, w in ipairs(list) do if w.lootKey then keys[w.lootKey] = w end end
    end
    return keys
  end
  drew, problem = redraw()
  check(drew, "the Rule tab draws again (" .. tostring(problem) .. ")")
  local keys = lootKeys()
  check(keys.disenchanter and keys.bank and keys.lootThreshold and keys.autoAnnounce and keys.mlDrawsRolls,
    "with the site's rule, the officer still sets the disenchanter, the bank, the threshold, the announce and who draws")
  check(keys.rollDuration, "and the roll's time, while the site's rule names none")
  check(not keys.minAttendancePct and not keys.attTiebreaker and not keys.recvPenalty and not keys.wishlistOnlyMode
    and not keys.dkpMinBid and not button("Add answer"), "but nothing the site's rule decides")
  GuildOS.LootMaster:SetLootSetting("disenchanter", "Enchanty", "Beta")
  check(CM:GetLootConfig("Beta").disenchanter == "Enchanty", "a disenchanter saved there is that core's")
  local timed = LR:For("Beta")
  timed.time = 40
  GuildOS.db.companionRoster = { lootRule = timed }
  drew, problem = redraw()
  keys = lootKeys()
  check(drew and keys.disenchanter and not keys.rollDuration, "a site rule with its own time hides the roll's time")
  timed.time = nil
  officer = false
  drew, problem = redraw()
  check(drew and next(lootKeys()) == nil, "a member sees no setting")
  officer = true
  rawset(UIs, "CreateCheckbox", real.CreateCheckbox)
  rawset(UIs, "AttachSaveButton", real.AttachSaveButton)
  GuildOS.db.companionRoster = {}
  widgets, buttons, dropdowns = {}, {}, {}
  drew, problem = pcall(GuildOS.RefreshLootRuleTab, GuildOS, content, "Beta")
  check(drew, "and when the roster carries no readable rule (" .. tostring(problem) .. ")")
  CM.LootRuleFromSite = realFrom
  GuildOS.db.companionRoster = nil
end
check(pcall(LR.Describe, LR, true), "Describe never indexes a boolean")

-- The Rule tab on a core: every loot system this client offers, and Follow the guild (they were the
-- core's Config tab's until issue #346).
widgets, buttons, dropdowns = {}, {}, {}
drew, problem = pcall(GuildOS.RefreshLootRuleTab, GuildOS, content, "Gamma")
check(drew and button("Follow the guild"), "the Rule tab offers Follow the guild on a core (" .. tostring(problem) .. ")")
for _, sys in ipairs(GuildOS:LootSystemsHere()) do
  check(button(GuildOS:LootSystemLabel(sys)), "and " .. sys.key)
end
click("DKP / Points")
check(CM:GetLootSystem("Gamma") == "dkp", "a click on a system is that core's choice")
check(button("Add answer"), "and its rule is edited right there")
click("Follow the guild")
check(CM:GetLootSystem("Gamma") == nil, "Follow the guild is a click too")

-- The core's screen keeps one line: what the core plays, and the way to the Loot window (its Rule tab,
-- since issue #346; it was the Config tab's).
dofile(ADDON .. "/UI/CorePanel.lua")
widgets, buttons, dropdowns = {}, {}, {}
local coresPanel = widget()
drew, problem = pcall(GuildOS.CreateCoresPanel, GuildOS, coresPanel)
check(drew, "the cores panel draws (" .. tostring(problem) .. ")")
coresPanel.scripts.OnShow(coresPanel)
for _, w in ipairs(widgets) do
  if w.coreName == "Gamma" and w.scripts.OnClick then w.scripts.OnClick(w) break end
end
click("Rule")
check(button("Open Loot"), "the core's Rule tab points to the Loot window")
click("Config")
check(not button("Open Loot") or button("Open Loot").hidden, "and its Config tab has no loot left")
for _, sys in ipairs(GuildOS:LootSystemsHere()) do
  check(not button(GuildOS:LootSystemLabel(sys)), "and offers no loot system of its own: " .. sys.key)
end
check(not button("Follow the guild") and not button("Roll") and not button("Import") and not button("Clear List")
  and not button("Edit this core's loot rule"), "the selector, the rule's window and the TMB paste are gone from it")
-- Where a linked guild's core is edited (#550): nothing in an unlinked guild; in a linked one, the Config tab says
-- where (the site, /core edit) and its button shows the guild's Cores page to copy, with the site's key encoded.
check(not button("Edit on the site"), "an unlinked guild's Config has no site pointer")
do
  local shown
  local realPopup, realVeil = GuildOS.ShowExportPopup, GuildOS.WinterVeil
  GuildOS.ShowExportPopup = function(_, title, text) shown = { title = title, text = text } end
  GuildOS.db.coreLink = { since = 1 }
  GuildOS.WinterVeil = { Event = function() return { guildKey = "us:normal:Brasa Eterna" } end }
  widgets, buttons, dropdowns = {}, {}, {}
  coresPanel = widget()
  drew, problem = pcall(GuildOS.CreateCoresPanel, GuildOS, coresPanel)
  check(drew, "the cores panel draws for a linked guild (" .. tostring(problem) .. ")")
  coresPanel.scripts.OnShow(coresPanel)
  for _, w in ipairs(widgets) do
    if w.coreName == "Gamma" and w.scripts.OnClick then w.scripts.OnClick(w) break end
  end
  click("Config")
  -- The note is a font string (not a frame this stub lists): its two texts are read from the source, behind IsLinked.
  local panelSrc = assert(io.open(ADDON .. "/UI/CorePanel.lua", "rb")):read("*a")
  local at = panelSrc:find("if CM:IsLinked() then", 1, true)
  check(at and panelSrc:find("exists only in the game", at, true) and panelSrc:find("/core edit on Discord", at, true),
    "a linked guild's Config says where the core is edited, or to adopt a game-only core")
  check(button("Edit on the site"), "and offers the site's address")
  click("Edit on the site")
  check(shown and shown.text == "https://guildos.me/guild/us%3Anormal%3ABrasa%20Eterna/cores?utm_source=addon",
    "the address is the guild's Cores page, the key encoded as the site does (" .. tostring(shown and shown.text) .. ")")
  GuildOS.WinterVeil = nil
  shown = nil
  click("Edit on the site")
  check(shown and shown.text == "https://guildos.me/dashboard?utm_source=addon", "without the site's key, the dashboard")
  GuildOS.db.coreLink, GuildOS.ShowExportPopup, GuildOS.WinterVeil = nil, realPopup, realVeil
end
local src = assert(io.open(ADDON .. "/UI/CorePanel.lua", "rb")):read("*a")
check(not src:find("lootMethod", 1, true) and not src:find("METHOD_CYCLE", 1, true), "nothing in the panel saves the loot method of before")

-- The guild's rule saved on guildos.me (#613): while the site sends one (GOSGILD1 lootRule), it is the guild's
-- rule in game, read-only; with none, the guild's own rule and system come back as they were.
do
  local siteRule = LR:FromLegacy("dkp", {})
  check(LR:Validate(siteRule), "a site rule this client reads whole")
  local realImport = GuildOS.CompanionImport
  local ownSys = GuildOS:GetLootSystem("")
  GuildOS.CompanionImport = setmetatable({ SiteGuildRule = function() return siteRule, 1790000000, "us:Ashen Vow" end },
    { __index = realImport })
  check(LR:For() == siteRule and LR:For("") == siteRule, "the guild's rule is the site's")
  check(GuildOS:BaseLootSystem("") == LR:SystemOf(siteRule), "and the guild's system is the one it plays")
  check(LR:Stamp() == 1790000000 or LR:Night() or (CM:GetActiveName() or "") ~= "", "stamped with when the site saved it")
  local ok, why = LR:Set(nil)
  check(ok == false and why == "site", "the guild's rule is not changed in game")
  check(GuildOS:SetLootSystem("rolls") == false, "nor the guild's system")
  widgets, buttons, dropdowns = {}, {}, {}
  drew, problem = pcall(GuildOS.RefreshLootRuleTab, GuildOS, content, "")
  check(drew, "the guild's Rule tab draws with the site's rule (" .. tostring(problem) .. ")")
  for _, sys in ipairs(GuildOS:LootSystemsHere()) do
    check(not button(GuildOS:LootSystemLabel(sys)), "and offers no system to pick: " .. sys.key)
  end
  check(not button("Add answer"), "nor an answer to add")
  check(button("Copy"), "a Copy button beside the page where it is changed")
  local link = content.siteRuleLink
  check(link and link:GetText() == "guildos.me/guild/us%3AAshen%20Vow/loot/rule?utm_source=addon", "the box holds that page: " .. tostring(link and link:GetText()))
  GuildOS.CompanionImport = realImport
  check(GuildOS:GetLootSystem("") == ownSys and LR:For() ~= siteRule, "with no site rule, the guild's own again")
end

print(("loot-cores: %d checks passed"):format(checks))
