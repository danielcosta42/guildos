----------------------------------------------------------------------
-- Guild OS - The auction house and vendors, by client (issue #766)
-- Two auction houses: C_AuctionHouse (WoW: Forever, retail) and the older one, a page of auctions at a time
-- (Anniversary). Modules/CraftAuction.lua drives both through here. On each, only the call that spends gold
-- needs the player's click: StartCommoditiesPurchase and PlaceBid, or PlaceAuctionBid.
----------------------------------------------------------------------
local Compat = GuildOS.Compat
local AH = {}
Compat.Auction = AH

-- "modern", "legacy" or nil (a client with neither).
function AH.Kind()
    local legacy = IsUsingLegacyAuctionClient
    if legacy then
        local ok, old = pcall(legacy)
        if ok and old and QueryAuctionItems then return "legacy" end
    end
    if GuildOS.Client.isAnniversary and QueryAuctionItems then return "legacy" end
    if C_AuctionHouse and C_AuctionHouse.StartCommoditiesPurchase and C_AuctionHouse.SendSearchQuery then return "modern" end
    if QueryAuctionItems then return "legacy" end
    return nil
end

-- The game's auction window, whichever this client opened.
function AH.Window()
    for _, f in ipairs({ AuctionHouseFrame or false, AuctionFrame or false }) do
        if f and f.IsShown and f:IsShown() then return f end
    end
end

function AH.Money() return (GetMoney and tonumber(GetMoney())) or 0 end

----------------------------------------------------------------------
-- WoW: Forever and retail
----------------------------------------------------------------------
function AH.Ready()
    local f = C_AuctionHouse.IsThrottledMessageSystemReady
    return not f or f() and true or false
end

-- What the auction house knows of an item: true (a commodity: any quantity in one purchase), false (one auction at
-- a time), or nil while the client loads it (ITEM_KEY_ITEM_INFO_RECEIVED follows). Second, its key.
function AH.IsCommodity(itemID)
    local key = C_AuctionHouse.MakeItemKey(itemID)
    local info = key and C_AuctionHouse.GetItemKeyInfo(key)
    if not info then return nil, key end
    if info.isEquipment then
        local _, _, level = Compat.ItemDetails(itemID)
        if level then key = C_AuctionHouse.MakeItemKey(itemID, level) end
    end
    return info.isCommodity and true or false, key
end

function AH.Search(key)
    local by = Enum and Enum.AuctionHouseSortOrder
    local sorts = {}
    if by and by.Price then sorts[1] = { sortOrder = by.Price, reverseSort = false } end
    if by and by.Buyout then sorts[#sorts + 1] = { sortOrder = by.Buyout, reverseSort = false } end
    C_AuctionHouse.SendSearchQuery(key, sorts, false)
end

-- A commodity's offers: { { unit, n } }, mine left out, and whether the list is whole.
function AH.CommodityRows(itemID)
    local out = {}
    for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0 do
        local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
        local n = r and (tonumber(r.quantity) or 0) - (tonumber(r.numOwnerItems) or 0) or 0
        if n > 0 and (tonumber(r.unitPrice) or 0) > 0 then out[#out + 1] = { unit = r.unitPrice, n = n } end
    end
    table.sort(out, function(a, b) return a.unit < b.unit end)
    local full = C_AuctionHouse.HasFullCommoditySearchResults
    return out, not full or full(itemID) and true or false
end

function AH.MoreCommodities(itemID)
    if not C_AuctionHouse.RequestMoreCommoditySearchResults then return false end
    return C_AuctionHouse.RequestMoreCommoditySearchResults(itemID) and true or false
end

-- An item's auctions that can be bought out: { { unit, n, id, buyout } }, mine left out.
function AH.ItemRows(key)
    local out = {}
    for i = 1, C_AuctionHouse.GetNumItemSearchResults(key) or 0 do
        local r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
        local buyout, n = r and tonumber(r.buyoutAmount) or 0, r and math.max(1, tonumber(r.quantity) or 1) or 1
        if r and buyout > 0 and not r.containsOwnerItem and not r.containsAccountItem then
            out[#out + 1] = { unit = buyout / n, n = n, id = r.auctionID, buyout = buyout }
        end
    end
    return out
end

-- These two spend gold: only from a click.
function AH.StartCommodity(itemID, n) C_AuctionHouse.StartCommoditiesPurchase(itemID, n) end
function AH.BuyAuction(auctionID, buyout) C_AuctionHouse.PlaceBid(auctionID, buyout) end
function AH.ConfirmCommodity(itemID, n) C_AuctionHouse.ConfirmCommoditiesPurchase(itemID, n) end
function AH.CancelCommodity()
    if C_AuctionHouse.CancelCommoditiesPurchase then C_AuctionHouse.CancelCommoditiesPurchase() end
end

-- Hear every commodity purchase started, by the game's own window or another addon too.
function AH.OnCommodityStarted(fn)
    if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.StartCommoditiesPurchase then
        hooksecurefunc(C_AuctionHouse, "StartCommoditiesPurchase", fn)
    end
end

----------------------------------------------------------------------
-- Anniversary: the older auction house
----------------------------------------------------------------------
function AH.OldReady() return CanSendAuctionQuery and CanSendAuctionQuery("list") and true or false end

-- One page of an item's auctions, the lowest price for each first.
function AH.OldSearch(name, page)
    if SortAuctionClearSort and SortAuctionSetSort then
        SortAuctionClearSort("list")
        SortAuctionSetSort("list", "unitprice", false)
    end
    QueryAuctionItems(name, nil, nil, page or 0, false, nil, false, true, nil)
end

local function oldRow(i)
    local _, _, n, _, _, _, _, _, _, buyout, _, _, _, owner, _, sold, id = GetAuctionItemInfo("list", i)
    if not id and GetAuctionItemLink then
        id = tonumber(tostring(GetAuctionItemLink("list", i) or ""):match("item:(%d+)"))
    end
    return tonumber(id), tonumber(n) or 0, tonumber(buyout) or 0, owner, sold == 1
end

-- The page shown, read for `itemID`: { { unit, n, index, buyout } }, mine and those with no buyout left out; then
-- how many auctions the page has, and how many the search found.
function AH.OldRows(itemID)
    local out, me = {}, Compat.PlayerName and Compat.PlayerName()
    local batch, total = GetNumAuctionItems("list")
    for i = 1, batch or 0 do
        local id, n, buyout, owner, sold = oldRow(i)
        if id == itemID and n > 0 and buyout > 0 and not sold and not (owner and owner == me) then
            out[#out + 1] = { unit = buyout / n, n = n, index = i, buyout = buyout }
        end
    end
    return out, batch or 0, total or 0
end

-- Whether the auction at `row.index` is still the one read.
function AH.OldSame(itemID, row)
    local id, n, buyout, _, sold = oldRow(row.index)
    return id == itemID and n == row.n and buyout == row.buyout and not sold
end

-- Spends gold: only from a click.
function AH.OldBuy(row) PlaceAuctionBid("list", row.index, row.buyout) end

function AH.OnOldSearch(fn)
    if hooksecurefunc and QueryAuctionItems then hooksecurefunc("QueryAuctionItems", fn) end
end

----------------------------------------------------------------------
-- Vendors
----------------------------------------------------------------------
-- What the open vendor sells for gold: { { index, id, price (one lot), lot, stock (nil: no limit), max } }.
function Compat.MerchantGoods()
    local out = {}
    for i = 1, (GetMerchantNumItems and GetMerchantNumItems()) or 0 do
        local price, lot, stock, ok, other
        if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
            local m = C_MerchantFrame.GetItemInfo(i)
            if m then price, lot, stock, ok, other = m.price, m.stackCount, m.numAvailable, m.isPurchasable, m.hasExtendedCost end
        elseif GetMerchantItemInfo then
            local _
            _, _, price, lot, stock, ok, _, other = GetMerchantItemInfo(i)
        end
        local id = GetMerchantItemID and GetMerchantItemID(i)
        if not id and GetMerchantItemLink then id = tonumber(tostring(GetMerchantItemLink(i) or ""):match("item:(%d+)")) end
        if id and (tonumber(price) or 0) > 0 and not other and ok ~= false then
            lot, stock = math.max(1, tonumber(lot) or 1), tonumber(stock)
            out[#out + 1] = { index = i, id = id, price = price, lot = lot, stock = (stock and stock >= 0) and stock or nil,
                              max = math.max(lot, GetMerchantItemMaxStack and tonumber(GetMerchantItemMaxStack(i)) or lot) }
        end
    end
    return out
end

function Compat.BuyFromMerchant(index, n) BuyMerchantItem(index, n) end

-- Whether an item binds when picked up, so nobody can sell it; nil while the client loads it.
function Compat.BindsOnPickup(itemID)
    local name, _, _, _, _, _, _, _, _, _, _, _, _, bind = Compat.GetItemInfo(itemID)
    if not name then return nil end
    return bind == 1
end
