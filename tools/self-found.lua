-- Self-Found characters (issue #788, specs/self-found), run against the real Core, SelfFound, CraftOrders, Wanted,
-- GuildBank, CraftAuction, DataCollector's broadcast and LootMaster on WoW: Forever.
--
-- Who is one: me and my group by the client, the others by what their addon said; nobody where the realm has none,
-- and then nothing is stored or sent. What each side of a trade is refused, and why. Loot from the corpse goes to
-- them, loot by trade never, and a refused award records nothing.
--
--   luajit -e 'ADDON="."' tools/self-found.lua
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

-- ── The client ──────────────────────────────────────────────────────
local function widget()
  local w = { scripts = {}, enabled = true }
  return setmetatable(w, { __index = function(_, k)
    if k == "SetScript" then return function(self, n, fn) self.scripts[n] = fn end end
    if k == "HookScript" then return function(self, n, fn) self.scripts[n] = fn end end
    if k == "SetEnabled" then return function(self, v) self.enabled = v end end
    if k == "CreateFontString" or k == "CreateTexture" then return function() return widget() end end
    if k == "IsShown" then return function() return false end end
    if type(k) == "string" and k:find("^%u") then return function() end end
  end })
end
local NOW, CLOCK = 1801000000, 100
local SECRET = {}
local ALLOWED, ACTIVE, LIVE = true, {}, {}      -- the realm has it; { player = bool }; what the client says of a unit
C_GameRules = { IsSelfFoundAllowed = function() return ALLOWED end }
C_PlayerInfo = {
  ShouldDisplaySurname = function() return true end,
  IsSelfFoundActive = function() return ACTIVE.me or false end,
  IsUnitSelfFound = function(u) return LIVE[u] end,
}
function issecretvalue(v) return v == SECRET end
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
UIParent, GameTooltip, ItemRefTooltip = widget(), widget(), widget()
RAID_CLASS_COLORS, UISpecialFrames, StaticPopupDialogs, SlashCmdList = {}, {}, {}, {}
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
function CreateFrame() return widget() end
function hooksecurefunc() end
function strtrim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
format, strlower, time, date, tinsert = string.format, string.lower, function() return NOW end, os.date, table.insert
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
function GetBuildInfo() return "1.60.2", "71567", "", 16002 end
function GetRealmName() return "Realm" end
function GetLocale() return "enUS" end
function GetServerTime() return NOW end
function GetTime() return CLOCK end
function GetInstanceInfo() return "Molten Core", "raid", 9, "", 40, 0, false, 409 end
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
local raid = { { "Lead", "Melo" }, { "Ana", "Lima" }, { "Bo", "Reis" } }
function IsInRaid() return true end
function IsInGroup() return true end
function InCombatLockdown() return false end
function GetNumGroupMembers() return #raid end
function GetLootMethod() return "master", nil, 1 end
function UnitIsGroupLeader(u) return u == "raid1" or u == "player" end
function UnitIsGroupAssistant() return false end
function UnitIsUnit(a, b) return a == b or (a == "raid1" and b == "player") end
function UnitClass() return "Mage", "MAGE" end
function UnitName(u)
  local m = u == "player" and raid[1] or raid[tonumber(tostring(u):match("^raid(%d+)$"))]
  if m then return m[1], m[2] end
end
UnitFullName = UnitName
function UnitExists(u) return UnitName(u) ~= nil end
function SendChatMessage() end
C_Timer = { After = function() end, NewTicker = function() return widget() end, NewTimer = function() return widget() end }
Enum = { SendAddonMessageResult = {} }
local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
local BAGS = { [100] = 5 }
function GetItemCount(id) return BAGS[id] or 0 end
local SWORD = "|cffa335ee|Hitem:100::::|h[Sword]|h|r"
function GetItemInfo() return "Sword", SWORD, 4 end
C_Container = { GetContainerNumSlots = function() return 1 end, GetContainerItemLink = function() return SWORD end,
  GetContainerItemInfo = function() return { itemID = 100, hyperlink = SWORD, stackCount = 1 } end }
-- The open corpse: one item, everyone a candidate.
local given
function GetNumLootItems() return 1 end
function GetLootSlotInfo() return 1, "Sword", 1, nil, 4 end
function GetLootSlotLink() return given and nil or SWORD end
function GetMasterLootCandidate(_, i) return raid[i] and (raid[i][1] .. "-" .. raid[i][2]) end
function GiveMasterLoot(_, i) given = i end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
GuildOSDB = {}
for _, f in ipairs({ "Core/Core", "Core/Compat", "Core/Data", "Core/Style", "Core/Utils" }) do dofile(ADDON .. "/" .. f .. ".lua") end
GuildOS.Style:Resolve()
for _, f in ipairs({ "UI/Spacing", "UI/Helpers", "UI/Layout", "UI/Kit", "Modules/DataCollector", "Modules/SelfFound",
    "Modules/CoreManager", "Modules/Points", "Modules/LootRule", "Modules/LootMaster", "Modules/LootHandover",
    "Modules/CraftOrders", "Modules/CraftAuction", "Modules/Wanted", "Modules/GuildBank" }) do
  dofile(ADDON .. "/" .. f .. ".lua")
end
local printed, wire = {}, {}
function GuildOS:Print(s) printed[#printed + 1] = tostring(s) end
GuildOS.SafeCall = function(_, fn, ...) return fn(...) end
GuildOS.IsOfficer = function() return true end
GuildOS.SyncService = { On = function() end, Publish = function(_, d, act) wire[#wire + 1] = d .. "." .. act end }
GuildOS.RecipeTracker = { LocalCrafts = function() return "Blacksmithing" end, OwnHashes = function() end }
local crafters
function GuildOS.RecipeTracker:GetCraftersForItem() return crafters end
local reasons = {}
function GuildOS.UI:SetDisabledReason(b, why) reasons[b] = why end

local SF, O, W, LM, B = GuildOS.SelfFound, GuildOS.CraftOrders, GuildOS.Wanted, GuildOS.LootMaster, GuildOS.GuildBank
local function K(n) return GuildOS:GetPlayerKey(n, "Realm") end
local ME, ANA, BO, FAR = K("Lead Melo"), K("Ana Lima"), K("Bo Reis"), K("Far Away")
local function said(what)
  for _, s in ipairs(printed) do if s:find(what, 1, true) then return true end end
  return false
end
local function start(allowed, mine, live)
  ALLOWED, ACTIVE.me, LIVE = allowed, mine, live or {}
  CLOCK = CLOCK + 120                       -- past every cache of a second or a minute
  printed, wire, reasons, given = {}, {}, {}, nil
  crafters = { { playerKey = ANA, playerName = "Ana Lima" }, { playerKey = FAR, playerName = "Far Away" } }
  GuildOS.db = { settings = { lootSystem = "rolls", modules = {} }, members = { [ANA] = { name = "Ana Lima", class = "MAGE" },
      [BO] = { name = "Bo Reis", class = "MAGE" }, [FAR] = { name = "Far Away", class = "MAGE" } }, altLinks = {}, cores = {},
    lootHistory = {}, points = {}, lootMaster = { awardHistory = {} } }
  GuildOS.Points:Initialize()
  LM.trade, LM.pendingTrades, LM.activeLoot, LM.rolls, LM.pendingGive = nil, {}, nil, {}, nil
  LM.saidSelfFound, LM.lootWindowOpen = nil, false
  LM.ShowHandover, LM.RefreshHandover = function() end, function() end
end

-- ── 1. A realm without it: nobody is, nothing is stored or sent ─────────
start(false, false, { raid2 = false })
GuildOS.db.members[FAR].selfFound = true    -- a stray mark is not read either
check(not SF:Allowed() and SF:Mine() == nil and not SF:Me(), "no Self-Found here")
check(not SF:Is(ANA) and not SF:Is(FAR), "nobody is one")
check(SF:MyBar() == nil and SF:Bar(FAR) == nil and LM:TradeBar("Far Away") == nil, "nothing is refused")
local same, cannot = SF:Split(crafters, function(c) return c.playerKey end)
check(same == crafters and cannot == 0, "the crafters' list is handed back untouched")
local saved = C_GameRules
C_GameRules, C_PlayerInfo.IsSelfFoundActive = nil, nil
check(SF:Mine() == nil and not SF:Is(FAR), "nor on a client that has never heard of it")
C_GameRules, C_PlayerInfo.IsSelfFoundActive = saved, function() return ACTIVE.me or false end
check(O:Place(100, {}) and W:Post(100, 1) and B:Request(100, 1), "an order, a want and a bank request go out as ever")
check(#wire == 3 and O:CanCraft(100) and W:Carried(100) == 5, "all three sent, and I craft and carry")

-- ── 2. Who is one, where the realm has it ───────────────────────────────
start(true, false, { raid2 = true, raid3 = false })
GuildOS.db.members[BO].selfFound = true
GuildOS.db.members[FAR].selfFound = true
check(SF:Mine() == false, "my record says no, so a mark from before goes")
check(SF:Is("Ana Lima") and SF:Is(ANA) and SF:Is("Ana-Lima"), "my group by the client, however the name is written")
check(not SF:Is(BO), "the client's no beats an older yes")
check(SF:Is(FAR), "somebody away by what their addon said")
check(not SF:Is("Nobody Known") and not SF:Is(nil), "unknown is no")
start(true, false, { raid2 = SECRET })
check(not SF:Is(ANA), "a secret answer is not read")
start(true, true)
check(SF:Me() and SF:Mine() == true and SF:Is(ME), "and me")

-- The record and the broadcast carry it, false too, and nothing where the realm has none.
GuildOS.db.myData = { name = "Lead Melo", class = "MAGE", selfFound = false }
check(GuildOS.DataCollector:GetBroadcastData().selfFound == false, "false goes out")
GuildOS.db.myData.selfFound = nil
check(GuildOS.DataCollector:GetBroadcastData().selfFound == nil, "nil does not")

-- ── 3. I am Self-Found ──────────────────────────────────────────────────
start(true, true)
local mine = SF:MyBar()
local o, why = O:Place(100, {})
check(o == nil and why == mine, "no order, and why")
check(not O:CanCraft(100) and O:CanCraft(100, ANA), "I craft for nobody; Ana still does")
O:Apply("new", { id = "A1", item = 100, n = 1, mode = "mats", tip = 0, ts = NOW, at = NOW }, ANA)
O:Apply("new", { id = "A2", item = 100, n = 1, mode = "mats", tip = 0, ts = NOW, at = NOW, to = ME }, ANA)
check(#O:Rows("open") == 0 and #O:Rows("forme") == 1 and O:InboxCount() == 1, "open orders are not offered; mine to answer is")
check(O:Act("A2", "accept") == false and O:Get("A2").st == "open" and said(mine), "accepting is refused, and why")
check(O:Act("A2", "decline") and O:Get("A2").to == nil, "declining works")
O:Notify("new", O:Get("A1"), ANA)
check(not said("asks the guild's crafters"), "an open order rings nobody who cannot take it")
local w, wwhy = W:Post(100, 1)
check(w == nil and wwhy == mine and W:Carried(100) == 0, "no want, and nothing to send")
check(B:Request(100, 1) == false, "no guild bank request")
check(#wire == 1, "only the decline went out")
GuildOS.CraftAuction:OnEvent("AUCTION_HOUSE_SHOW")
check(not GuildOS.CraftAuction.open, "the auction panel stays shut")
local btn = widget()
SF:Gate(btn)
check(btn.enabled == false and reasons[btn] == mine, "a gated button is off, with why")
ACTIVE.me = false
btn.scripts.OnShow(btn)
check(btn.enabled == true and reasons[btn] == nil, "and on again once they stop being one")

-- ── 4. The crafter is ───────────────────────────────────────────────────
start(true, false, { raid2 = true, raid3 = false })
check(O:Place(100, { to = FAR }), "a crafter who is not takes an order")
o, why = O:Place(100, { to = ANA })
check(o == nil and why:find("Self-Found and cannot trade", 1, true), "a Self-Found one does not")
check(O:Barred(100) == nil, "to everyone goes while somebody can take it")
GuildOS.db.members[FAR].selfFound = true
o, why = O:Place(100, {})
check(o == nil and why:find("Every guild crafter", 1, true), "and is refused when nobody can")
crafters = nil
check(O:Barred(100) == nil, "no known crafter is the old case, not this one")
W:Apply("new", { id = "W1", item = 100, n = 1, ts = NOW, at = NOW }, ANA)
local how
how, why = W:Send("W1")
check(how == nil and why:find("Self-Found", 1, true), "nothing is sent to them")

-- ── 5. Loot ─────────────────────────────────────────────────────────────
local function roll(inBags)
  LM.SafeSendAddon, LM.SafeSendChat, LM.SafeSendChatAuto = function() end, function() end, function() end
  LM.MLNote = function(_, s) printed[#printed + 1] = s end
  LM.activeLoot = { link = SWORD, itemId = 100, slot = 1, sid = "AB", rule = GuildOS.LootRule:Active(), inBags = inBags }
end
start(true, false, { raid2 = true, raid3 = false })
roll()
LM.lootWindowOpen = true
LM:AwardLootNow("Ana Lima")
check(given == 2 and #LM.pendingTrades == 0, "from the open corpse a Self-Found winner gets it like anybody")
start(true, false, { raid2 = true, raid3 = false })
roll()
LM:AwardLootNow("Ana Lima")
check(#LM.pendingTrades == 0 and #GuildOS.db.lootMaster.awardHistory == 0, "with the corpse shut: no trade, nothing recorded")
check(said("only the open corpse can give them") and said("Nothing was recorded."), "and the loot master reads why")
LM:AwardLootNow("Bo Reis")
check(#LM.pendingTrades == 1, "anybody else waits for the trade as ever")
start(true, false, { raid2 = true, raid3 = false })
roll(true)
local row
row, why = LM:TakeAnswerNow("Ana Lima", "MS")
check(row == nil and why == "trade" and LM:WhyNot(why):find("goes by trade", 1, true), "a roll from the bags leaves them out, and says so")
check(said("not in this roll (Self-Found"), "to the loot master too")
check(LM:TakeAnswerNow("Ana Lima", "PASS"), "a pass is still a pass")
check(LM:TakeAnswerNow("Bo Reis", "MS"), "the others roll")
roll()
check(LM:TakeAnswerNow("Ana Lima", "MS"), "and a roll from the corpse takes them")
LM:SetDisenchanter("Ana Lima")
check(said("only the open corpse"), "a Self-Found disenchanter: told at once")
-- The master looter is.
start(true, true)
LM.IsMasterLooter = function() return true end
LM.AnnounceLootList, LM.ShowLootFrame = function() end, function() end
LM:OnLootOpened(); LM:OnLootOpened()
local n = 0
for _, s in ipairs(printed) do if s:find("give each item from the open corpse", 1, true) then n = n + 1 end end
check(n == 1, "told once, before bagging anything")
LM.activeLoot = nil
LM:RollFromBag(0, 1)
check(LM.activeLoot == nil and #printed == 2, "no roll of an item from the bags")
LM:SetBank("Lead Melo")
check(#printed == 2, "their own character as the bank needs no trade")

print("self-found: " .. checks .. " checks passed")
