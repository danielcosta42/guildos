-- The crafts' shopping list (issue #766) driven like a user: the list the craft orders make, its card in the Crafts
-- tab, one click a material at the auction house of WoW: Forever, one a stack at Anniversary's, all at once at a
-- vendor, and what waits in the mail. Same frame stub as tools/crafts-tab.lua.
--
--   luajit -e 'ADDON="."' tools/craft-shopping.lua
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

-- ── A permissive frame ──────────────────────────────────────────────────
local function noop() end
local Proxy = {}
-- Methods it does not model are no-ops; any other field is nil, as on a real frame.
local VERBS = { "^Set", "^Register", "^Unregister", "^Enable", "^Disable", "^Clear", "^Start", "^Stop", "^Add",
                "^Hook", "^Raise", "^Lower" }
Proxy.__index = function(_, k)
  local v = rawget(Proxy, k)
  if v ~= nil then return v end
  if type(k) == "string" then
    for _, verb in ipairs(VERBS) do if k:match(verb) then return noop end end
  end
  return nil
end
local all = {}
function Proxy.new(kind, parent)
  local o = setmetatable({ kind = kind, parent = parent, scripts = {}, shown = true, w = 0, h = 0, text = "" }, Proxy)
  all[#all + 1] = o
  return o
end
function Proxy:SetScript(n, fn) self.scripts[n] = fn end
function Proxy:GetScript(n) return self.scripts[n] end
function Proxy:HookScript(n, fn)
  local old = self.scripts[n]
  self.scripts[n] = function(...) if old then old(...) end; fn(...) end
end
function Proxy:SetSize(w, h) self.w, self.h = w, h end
function Proxy:SetWidth(w) self.w = w end
function Proxy:SetHeight(h) self.h = h end
function Proxy:GetWidth() return self.w end
function Proxy:GetHeight() return self.h end
function Proxy:SetText(t) self.text = t end
function Proxy:GetText() return self.text end
function Proxy:GetStringWidth() return #(self.text or "") * 6 end
function Proxy:GetStringHeight() return 14 end
function Proxy:HasFocus() return false end
function Proxy:GetFrameLevel() return 1 end
function Proxy:Show() self.shown = true end
function Proxy:Hide() self.shown = false end
function Proxy:SetChecked(v) self.checked = v and true or false end
function Proxy:GetChecked() return self.checked or false end
function Proxy:SetShown(v) self.shown = v and true or false end
function Proxy:IsShown() return self.shown end
function Proxy:IsVisible() return self.shown end
function Proxy:GetObjectType() return self.kind end
function Proxy:IsMouseOver() return false end
function Proxy:IsEnabled() return rawget(self, "enabled") ~= false end
function Proxy:SetEnabled(v) self.enabled = v and true or false end
function Proxy:GetFrameLevel() return 1 end
function Proxy:GetName() return self.name end
function Proxy:GetParent() return self.parent end
function Proxy:CreateTexture() return Proxy.new("Texture", self) end
function Proxy:CreateFontString() return Proxy.new("FontString", self) end
function Proxy:SetFont() return true end
function Proxy:SetPoint(point) self.movedTo = point end
function CreateFrame(kind, name, parent)
  local f = Proxy.new(kind, parent)
  f.name = name
  if name then _G[name] = f end
  return f
end
-- Shown, and every parent shown too.
local function visible(o)
  while o do
    if not o.shown then return false end
    o = o.parent
  end
  return true
end
local function texts()
  local out = {}
  for _, o in ipairs(all) do
    if o.kind == "FontString" and visible(o) and o.text ~= "" then out[#out + 1] = o.text end
  end
  return out
end
local function showing(pattern)
  for _, t in ipairs(texts()) do if t:find(pattern, 1, true) then return true end end
  return false
end

-- ── The client: WoW: Forever ────────────────────────────────────────────
local NOW, timers = 1790500000, {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return {} end }
local function runTimers() while #timers > 0 do table.remove(timers, 1)() end end
function GetBuildInfo() return "1.60.1", "70009", "", 16001 end
WOW_PROJECT_ID = 1
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
DEFAULT_CHAT_FRAME = { AddMessage = noop }
SlashCmdList, UISpecialFrames = {}, {}
UIParent, GameTooltip = Proxy.new("Frame"), Proxy.new("GameTooltip")
function GetServerTime() return NOW end
function time() return NOW end
local CLOCK = 100
function GetTime() return CLOCK end
function IsInGuild() return true end
local hooks = {}
function hooksecurefunc(name, fn)
  if type(name) == "string" then hooks[name] = hooks[name] or {}; table.insert(hooks[name], fn) end
end
HandleModifiedItemClick = function() end
local altDown = false
function IsAltKeyDown() return altDown end
function IsControlKeyDown() return false end
function debugstack() return "" end
function GetRealmName() return "Classic Beta PvE 2" end
function UnitName(u) if u == "player" then return "Ana" end end
function UnitFullName(u) if u == "player" then return "Ana", "Silva" end end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
C_Spell = { GetSpellInfo = function(id) return { name = "Spell " .. id, iconID = 136000 } end }
local BAGS, BANK, BOP = {}, {}, {}
C_Item = {
  GetItemInfo = function(id)
    return "Item " .. id, "|Hitem:" .. id .. "|h[Item " .. id .. "]|h", 1, 1, 1, "", "", 1, "", 134400, 1, 0, 0, BOP[id] and 1 or 0
  end,
  GetItemCount = function(id, bank) return (BAGS[id] or 0) + (bank and BANK[id] or 0) end,
}

-- ── The auction house and a vendor, as the client answers ───────────────
local GOLD, SPENT, calls = 1000000, 0, {}
function GetMoney() return GOLD end
local function called(name, ...) calls[#calls + 1] = { name, ... } end
local function count(name)
  local n = 0
  for _, c in ipairs(calls) do if c[1] == name then n = n + 1 end end
  return n
end
local MARKET = {}     -- [itemID] = { commodity = bool, rows = { { unit, n } or { buyout, n, id } } }
local clicking = false   -- a hardware event is under way
C_AuctionHouse = {
  IsThrottledMessageSystemReady = function() return true end,
  MakeItemKey = function(id) return { itemID = id } end,
  GetItemKeyInfo = function(key) return { isCommodity = MARKET[key.itemID].commodity } end,
  SendSearchQuery = function(key) called("search", key.itemID) end,
  GetNumCommoditySearchResults = function(id) return #MARKET[id].rows end,
  GetCommoditySearchResultInfo = function(id, i)
    local r = MARKET[id].rows[i]
    return { unitPrice = r[1], quantity = r[2], numOwnerItems = r.mine or 0 }
  end,
  HasFullCommoditySearchResults = function() return true end,
  RequestMoreCommoditySearchResults = function() return true end,
  GetNumItemSearchResults = function(key) return #MARKET[key.itemID].rows end,
  GetItemSearchResultInfo = function(key, i)
    local r = MARKET[key.itemID].rows[i]
    return { buyoutAmount = r[1], quantity = r[2], auctionID = r[3], containsOwnerItem = r.mine }
  end,
  StartCommoditiesPurchase = function(id, n) check(clicking, "a purchase starts only from a click"); called("start", id, n) end,
  ConfirmCommoditiesPurchase = function(id, n) called("confirm", id, n) end,
  CancelCommoditiesPurchase = function() called("cancel") end,
  PlaceBid = function(id, price) check(clicking, "a buyout only from a click"); called("bid", id, price) end,
}
local GOODS = {}
function GetMerchantNumItems() return #GOODS end
C_MerchantFrame = { GetItemInfo = function(i)
  local g = GOODS[i]
  return { price = g.price, stackCount = g.lot, numAvailable = g.stock or -1, isPurchasable = true, hasExtendedCost = false }
end }
function GetMerchantItemID(i) return GOODS[i].id end
function GetMerchantItemMaxStack() return 20 end
function BuyMerchantItem(i, n) check(clicking, "a vendor sells only on a click"); called("merchant", GOODS[i].id, n) end
local ROSTER, OFFLINE = { "Ana Silva", "Bob", "Cid" }, { Cid = true }
for i = 1, 9 do ROSTER[#ROSTER + 1] = "Miner" .. i end
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i)
  local n = ROSTER[i]
  if n then return n, "Member", 3, 20, "Mage", "", "", "", not OFFLINE[n], 0, n == "Bob" and "WARRIOR" or "MAGE" end
end
FauxScrollFrame_GetOffset = function() return 0 end
FauxScrollFrame_Update, FauxScrollFrame_OnVerticalScroll, FauxScrollFrame_SetOffset = noop, noop, noop
local told
ChatFrame_SendTell = function(name) told = name end
function IsShiftKeyDown() return false end

local registry = {}
LibStub = setmetatable({
  NewLibrary = function(_, name) registry[name] = registry[name] or {}; return registry[name] end,
  GetLibrary = function(_, name) return registry[name] end,
  minor = 1,
}, { __call = function(_, name) registry[name] = registry[name] or {}; return registry[name] end })
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }

dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/CompatAuction.lua")
dofile(ADDON .. "/Core/Data.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Libs/LibDeflate.lua")
dofile(ADDON .. "/Core/Style.lua")
dofile(ADDON .. "/UI/Spacing.lua")
dofile(ADDON .. "/UI/Helpers.lua")
dofile(ADDON .. "/UI/Layout.lua")
GuildOS.ProfCatalog = {
  build = "fixture",
  F = { line = 1, yellow = 2, grey = 3, out = 4, outCount = 5, enchant = 6, reqSkill = 7, spec = 8, focus = 9,
        src = 10, recipeItem = 11, category = 12, reagents = 13 },
  professions = { [186] = { child = 2946, primary = true, en = "Mining" },
                  [164] = { child = 2938, primary = true, en = "Blacksmithing" },
                  [185] = { child = 2939, primary = false, en = "Cooking" } },
  specs = { [9788] = 164 },
  stations = { [3] = "Forge" },
  byLine = { [186] = { 2657, 3304 }, [164] = { 2660, 9950 }, [185] = { 2538, 9999 } },
  recipes = {
    [2657] = { 186, 1, 25, 2840, 1, 0, 0, 0, 3, 3, 0, 0, { 2770, 1 } },
    [3304] = { 186, 65, 90, 3576, 1, 0, 0, 0, 3, 1, 0, 0, { 2771, 1 } },
    [2660] = { 164, 1, 15, 2862, 1, 0, 0, 0, 0, 1, 0, 0, { 2835, 1, 2880, 2 } },
    [9950] = { 164, 210, 230, 7934, 1, 0, 210, 9788, 0, 2, 7978, 0, {} },
    [2538] = { 185, 1, 45, 2679, 1, 0, 0, 0, 0, 1, 0, 0, { 2672, 1 } },
    -- A second recipe for 3304's item, with its own reagents and yield (issue #396: a bar smelted or
    -- transmuted).
    [9999] = { 185, 100, 150, 3576, 2, 0, 0, 0, 0, 1, 0, 0, { 2772, 3 } },
  },
}
dofile(ADDON .. "/Modules/Professions.lua")
dofile(ADDON .. "/Modules/ProfDirectory.lua")
dofile(ADDON .. "/UI/ProfessionsPanel.lua")
dofile(ADDON .. "/Modules/RecipeTracker.lua")
dofile(ADDON .. "/Modules/CraftOrders.lua")
dofile(ADDON .. "/Modules/CraftShopping.lua")
dofile(ADDON .. "/Modules/CraftAuction.lua")
dofile(ADDON .. "/UI/CraftOrdersPanel.lua")
dofile(ADDON .. "/UI/CraftShoppingPanel.lua")
dofile(ADDON .. "/UI/CraftFinder.lua")
local O = GuildOS.CraftOrders

local S, A = GuildOS.CraftShopping, GuildOS.CraftAuction
local ME, BOB, CID = O:MyKey(), GuildOS:GetPlayerKey("Bob"), GuildOS:GetPlayerKey("Cid")
GuildOS.db = { members = {}, recipes = {}, settings = {}, professions = {
  [ME] = { src = "addon", ts = NOW, profs = { [186] = { rank = 90, max = 150, h = 1, n = 2, recipes = { 2657, 3304 }, extra = {} } } },
  [BOB] = { src = "addon", ts = NOW, profs = { [164] = { rank = 210, max = 300, h = 1, n = 1, recipes = { 2660 }, extra = {} } } },
}, craftOrders = {
  -- Mine, with my materials: ten of an item made of 2835 and two of the vendor's 2880.
  M1 = { id = "M1", who = ME, item = 2862, n = 10, mode = "mats", tip = 0, st = "accepted", cr = BOB, acc = NOW, ts = NOW - 90, at = NOW },
  -- Mine, the crafter brings his own: nothing for me to buy.
  M2 = { id = "M2", who = ME, item = 2862, n = 5, mode = "own", tip = 0, st = "open", ts = NOW - 80, at = NOW },
  -- Bob's, I took it with materials of mine.
  T1 = { id = "T1", who = BOB, item = 2840, n = 4, mode = "own", tip = 0, st = "accepted", cr = ME, acc = NOW, ts = NOW - 60, at = NOW },
  -- Bob brings the materials.
  T2 = { id = "T2", who = BOB, item = 3576, n = 4, mode = "mats", tip = 0, st = "accepted", cr = ME, acc = NOW, ts = NOW - 50, at = NOW },
  -- Done: gone from the list.
  M3 = { id = "M3", who = ME, item = 2840, n = 9, mode = "mats", tip = 0, st = "cancelled", ts = NOW - 40, at = NOW },
} }
UI = GuildOS.UI
function UI:OpenWindow() return true end
S:Initialize()
local function fire(e, ...) A.frame.scripts.OnEvent(A.frame, e, ...); S.frame.scripts.OnEvent(S.frame, e, ...); runTimers() end
local function pass(sec) CLOCK = CLOCK + sec; if A.open then A:Tick() end; runTimers() end
local function click(b) clicking = true; b.scripts.OnClick(b); clicking = false; runTimers() end
local function mat(id) for _, m in ipairs(S:Materials()) do if m.itemID == id then return m end end end

-- ── The list ────────────────────────────────────────────────────────────
local crafts = S:Crafts()
check(#crafts == 2 and crafts[1].key == "M1" and crafts[2].key == "T1",
      "only the orders whose materials are mine to bring, the oldest first")
check(mat(2835).need == 10 and mat(2880).need == 20 and mat(2770).need == 4 and not mat(2771), "their materials, summed")
BAGS[2835], BANK[2835] = 2, 3
check(mat(2835).missing == 5 and mat(2835).bags == 2 and mat(2835).bank == 3, "less what the bags and the bank hold")
check(mat(2880).vendor and not mat(2835).vendor, "a vendor's reagent is told apart")
check(S:Materials()[3].itemID == 2880 and S:MissingCount() == 3, "the auction house's first, the vendor's last")
S:SetOn("T1", false)
check(not mat(2770), "a craft unticked leaves the sum")
S:SetOn("T1", true)
local tin = { item = 3576, recipeId = 3304, name = "Tin" }
S:Add(tin, 3); S:Add(tin, 2)
check(S:Added(tin) == 5 and mat(2771).need == 5 and #S:Crafts() == 3, "a recipe added by hand, twice: one line, summed")
S:Remove(S:Crafts()[3].key)
check(S:Added(tin) == 0 and not mat(2771), "and removed")

-- ── The Crafts tab ──────────────────────────────────────────────────────
local container = CreateFrame("Frame")
container:SetSize(1200, 620)
local panel = GuildOS:CreateCraftsTab(container)
container.LayoutCrafts(1200)
container.scripts.OnShow(container)
runTimers()
local q = container.queue
q:Draw()
check(q.shop.label.text == "Shopping list · 3 to buy", "the queue's button counts what is missing: " .. q.shop.label.text)
click(q.shop)
local shop = container.shop
check(shop and shop.shown and not container.dock.shown, "it opens the list in the orders' place")
shop:Paint()
check(showing("Item 2835") and showing("5 / 10") and showing("3 in the bank") and showing("sold by vendors"),
      "each material: what I hold of what it needs, and where")
check(showing("accepted by Bob") and showing("You craft it for Bob"), "and whose crafts they are for")
click(shop.back)
check(not shop.shown and container.dock.shown, "‹ Orders gives the queue back")
container.SelectSub("shop")
check(shop.shown, "/gos shop opens it")
GuildOS:ShowCraftFor(2840)
check(container.card.shown and not shop.shown, "a recipe opened takes the column")
click(container.card.toShop)
check(S:Added(container.card.recipe) == 1 and container.card.toShop.label.text == "+ Shopping list (1)",
      "its button adds it, and says how many: " .. container.card.toShop.label.text)
container.SelectSub("shop"); shop:Paint()
check(showing("Added by you, on top of the order"), "added while its order is on the list: the line says it adds up")
S:Remove(S:Crafts()[3].key)
container.card:Close()
container.LayoutCrafts(800)
container.SelectSub("shop")
click(shop.back)
check(not shop.shown and container.dock.shown, "in a narrow window ‹ Orders opens the drawer")

-- ── The auction house of WoW: Forever: one click a material ─────────────
check(A.frame.scripts.OnUpdate == nil, "nothing runs a frame while the auction house is closed")
MARKET[2835] = { commodity = true, rows = { { 100, 3 }, { 120, 1, mine = 1 }, { 150, 50 } } }
MARKET[2770] = { commodity = false, rows = { { 900, 1, 71 }, { 1200, 4, 72 }, { 100, 1, 73, mine = true } } }
AuctionHouseFrame = CreateFrame("Frame")
fire("AUCTION_HOUSE_SHOW")
local p = GuildOS.shoppingAuction
check(p and p.shown and A.frame.scripts.OnUpdate, "the panel opens beside the auction house")
check(calls[1][1] == "search" and count("search") == 1, "and looks up one material at a time")
fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 2770 })
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2835)
check(count("search") == 2, "then the next; the vendor's is not searched: " .. count("search"))
local m, o = A:Current()
check(m.itemID == 2770 and o.n == 4 and o.total == 1200 and o.row.id == 72, "auctions: the one cheapest for each I need, mine left out")
check(p.buy.label.text == "Buy 4 · 12s", "the button says how many and the whole price: " .. p.buy.label.text)
click(p.buy)
check(count("bid") == 0, "a click in the instant the button changed buys nothing")
pass(0.6)
click(p.buy)
check(count("bid") == 1 and calls[#calls][2] == 72 and calls[#calls][3] == 1200, "one click buys it at that price")
click(p.buy)
check(count("bid") == 1, "a second click while it goes through does nothing")
fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 72)
check(mat(2770).mail == 4 and mat(2770).missing == 0, "bought: it waits in the mail and leaves the list")
check(A.noteKind == "ok" and showing("Bought: Item 2770 × 4."), "and the panel says so")
m, o = A:Current()
check(m.itemID == 2835 and o.n == 5 and o.total == 3 * 100 + 2 * 150, "a commodity: from the cheapest up, any number at once")
local rows = A.finds[2835].rows
A.finds[2835].rows = { { unit = 100, n = 3 }, { unit = 400, n = 50 } }
S.uiRefresh()
check(A.noteKind == "ok" and showing("The last ones cost over three times the first") and not showing("Bought:"),
      "a steep price is said right after a purchase too")
A.finds[2835].rows = { { unit = 100, n = 3 } }
S.uiRefresh()
check(showing("Only 3 on sale."), "and so is a short supply")
A.finds[2835].rows = rows
GOLD = 200
A.finds[2880] = { state = "ok", commodity = true, rows = { { unit = 1, n = 100 } } }
A.here[2880] = true
check(A:Current().itemID == 2880, "short of gold for one, the button goes to the next it pays")
A.finds[2880], A.here[2880], GOLD = nil, nil, 1000000
S.uiRefresh()
pass(0.6)
click(p.buy)
check(count("start") == 1 and calls[#calls][2] == 2835 and calls[#calls][3] == 5, "one click for all five")
fire("COMMODITY_PRICE_UPDATED", 200, 1000)
check(count("confirm") == 0 and count("cancel") == 1, "a final price above the one shown is refused")
check(p.buy.label.text == "Buy 5 · 10s" and A.noteKind == "warn", "and shown for another click: " .. p.buy.label.text)
pass(0.6)
click(p.buy)
fire("COMMODITY_PRICE_UPDATED", 190, 950)
check(count("confirm") == 1, "at that price or less it goes through with no other click")
fire("COMMODITY_PURCHASE_SUCCEEDED")
check(mat(2835).missing == 0 and mat(2835).mail == 5, "and waits in the mail")
check(showing("Nothing left to buy here."), "nothing left but the vendor's")

-- A vendor's material, picked here; a failure; not enough gold; no answer.
MARKET[2880] = { commodity = true, rows = { { 10, 100 } } }
click(p.rows[1])
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2880)
pass(0.6)
click(p.buy)
fire("COMMODITY_PURCHASE_FAILED")
check(A.noteKind == "bad" and mat(2880).missing == 20 and A.finds[2880] == nil, "somebody bought it first: nothing counted, looked up again")
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2880)
pass(0.6)
GOLD = 100
fire("BAG_UPDATE_DELAYED")
check(not p.buy.enabled and showing("Not enough gold for this one."), "without the gold the button rests")
clicking = true
check(A:Buy() == false and count("start") == 3, "and a click there buys nothing")
clicking = false
GOLD = 1000000
fire("BAG_UPDATE_DELAYED")
click(p.buy)
fire("COMMODITY_PRICE_UPDATED", 10, 200)
check(count("confirm") == 2, "sent")
pass(11)
check(not A.pending and showing("look in your mail before you buy it again"), "no answer: it says to look in the mail")
fire("COMMODITY_PURCHASE_SUCCEEDED")
check(mat(2880).mail == 20 and mat(2880).missing == 0, "a late answer still counts")
fire("AUCTION_HOUSE_CLOSED")
check(not p.shown and A.frame.scripts.OnUpdate == nil, "closed with the auction house")

-- ── The mail ────────────────────────────────────────────────────────────
fire("MAIL_SHOW")
BAGS[2835] = 7
fire("BAG_UPDATE_DELAYED")
check(mat(2835).mail == 0 and mat(2835).missing == 0, "taken from the mail, it counts in the bags, once")
fire("MAIL_CLOSED")
BAGS[2835] = 2
check(mat(2835).missing == 5, "used up, it is missing again")

-- ── A vendor: one click for all ─────────────────────────────────────────
S.Store().mail = {}
GOODS = { { id = 2880, price = 100, lot = 5 }, { id = 4470, price = 5, lot = 1 }, { id = 2835, price = 90, lot = 1, stock = 3 } }
MerchantFrame = CreateFrame("Frame")
fire("MERCHANT_SHOW")
local v = GuildOS.shoppingVendor
click(v.close)
S.uiRefresh()
check(not v.shown, "its X closes it for this visit")
fire("MERCHANT_CLOSED"); fire("MERCHANT_SHOW")
check(v and v.shown and v.buy.label.text == "Buy all · 6s 70c", "beside the vendor, all he sells of the list and the price: " .. v.buy.label.text)
click(v.buy)
check(count("merchant") == 2, "one click buys each of them")
click(v.buy)
check(count("merchant") == 2, "a second click at once does not buy them twice")
BAGS[2880], BAGS[2835], GOODS[3].stock = 20, 5, 0
fire("BAG_UPDATE_DELAYED")
check(not v.shown, "nothing left to buy here: the panel goes")
fire("MERCHANT_CLOSED")
GuildOS:SetSetting("craftShopping", false)
BAGS[2880] = 0
fire("MERCHANT_SHOW")
check(not v.shown, "turned off in Settings, nothing opens by itself")
fire("MERCHANT_CLOSED")
GuildOS:SetSetting("craftShopping", true)

-- ── The older auction house (Anniversary): one click a stack ────────────
AuctionHouseFrame:Hide()
AuctionFrame = CreateFrame("Frame")
ERR_AUCTION_BID_PLACED = "Bid accepted."
function IsUsingLegacyAuctionClient() return true end
local PAGE, asked = {}, {}
function CanSendAuctionQuery() return true end
function QueryAuctionItems(name, _, _, page)
  asked[#asked + 1] = { name, page }
  for _, fn in ipairs(hooks.QueryAuctionItems or {}) do fn(name) end
end
function GetNumAuctionItems() return #PAGE, #PAGE end
function GetAuctionItemInfo(_, i)
  local r = PAGE[i]
  return "x", 1, r[2], 1, true, 1, "", 0, 0, r[1], 0, nil, nil, r.owner, nil, 0, r[3]
end
function PlaceAuctionBid(_, i, price) check(clicking, "the older house's buyout only from a click"); called("oldbid", i, price) end
A.AH = nil
GuildOS.Compat.Auction.OnOldSearch(function()
  if A.ours or not A.open then return end
  A.listFor, A.looking, A.paused = nil, nil, true
end)
BAGS, BANK = { [2880] = 20, [2770] = 4 }, {}
fire("AUCTION_HOUSE_SHOW")
check(A.kind == "legacy" and #asked == 1 and asked[1][1] == "Item 2835" and p.shown, "the older house is asked by name")
PAGE = { { 900, 20, 2835 }, { 300, 5, 2835 }, { 100, 1, 9999 }, { 50, 5, 2835, owner = "Ana Silva" }, { 0, 5, 2835 } }
fire("AUCTION_ITEM_LIST_UPDATE")
m, o = A:Current()
check(m.itemID == 2835 and o.row.index == 2 and o.total == 300, "the auction cheapest for each I need; mine, bids only and other items left out")
pass(0.6)
click(p.buy)
check(count("oldbid") == 1 and calls[#calls][2] == 2 and calls[#calls][3] == 300, "one click, one buyout")
fire("CHAT_MSG_SYSTEM", ERR_AUCTION_BID_PLACED)
check(mat(2835).mail == 5 and mat(2835).missing == 5 and #asked == 2, "then the page is asked again for the rest")
table.remove(PAGE, 2)
fire("AUCTION_ITEM_LIST_UPDATE")
pass(0.6)
PAGE[1], PAGE[2] = PAGE[2], PAGE[1]
click(p.buy)
check(count("oldbid") == 1 and #asked == 3, "a page that moved under the click buys nothing: it is read again")
QueryAuctionItems("Something else", nil, nil, 0)
check(A.paused and not A.looking, "the player's own search: ours waits for the next click")

print("craft-shopping: " .. checks .. " checks passed")
