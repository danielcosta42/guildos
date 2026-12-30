----------------------------------------------------------------------
-- Guild OS - The crafts' shopping list (issue #766)
--
-- What the craft orders I supply still need, in one list: my own orders where I bring the materials, the ones I
-- accepted with materials of mine, and recipes added by hand. From what they need come off my bags, my bank and
-- what I bought that still waits in the mail. A vendor sells his part in one click (here); the auction house is
-- Modules/CraftAuction.lua. Nothing here is sent to anyone.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local Shop = {}
GuildOS.CraftShopping = Shop

local Compat = GuildOS.Compat

Shop.EXTRA_MAX = 30                 -- recipes added by hand
Shop.MAIL_DAYS = 30                 -- the game keeps a mail this long
Shop.MERCHANT_LOCK = 1.5            -- seconds before the vendor's button buys again
Shop.MERCHANT_CALLS = 40            -- purchases one click sends to a vendor

-- Sold by trade and general goods vendors, with no limit: thread, vials, flux, dyes, spices, stocks. On retail only
-- what a vendor was seen selling counts. An item sold without a limit is learned on sight.
local VENDOR = {}
for _, id in ipairs({ 159, 1179, 2320, 2321, 2324, 2325, 2593, 2594, 2595, 2596, 2604, 2605, 2678, 2692, 2880, 2894,
                      3371, 3372, 3466, 3713, 3857, 4289, 4291, 4340, 4341, 4342, 4399, 4400, 4470, 6217, 6260, 6261,
                      8343, 8925, 10290, 10647, 10648, 11291, 14341, 17020, 17034, 18256, 18567 }) do VENDOR[id] = true end

local function now() return (GetServerTime and GetServerTime()) or time() end
local function clock() return GetTime and GetTime() or 0 end
local function Orders() return GuildOS.CraftOrders end

-- This character's list, and what every character learned of vendors.
local function store()
    local db = GuildOS.db
    db.craftShopping = db.craftShopping or {}
    local all = db.craftShopping
    all.vendors, all.chars = all.vendors or {}, all.chars or {}
    local me = Orders():MyKey()
    local c = all.chars[me]
    if not c then
        c = {}
        all.chars[me] = c
    end
    c.off, c.extra, c.mail = c.off or {}, c.extra or {}, c.mail or {}
    return c, all
end
Shop.Store = store

function Shop:Enabled() return GuildOS:GetSetting("craftShopping") ~= false end

function Shop:Refresh()
    if GuildOS.CraftAuction then GuildOS.CraftAuction.idle = nil end   -- the list may ask for something new
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
end

----------------------------------------------------------------------
-- The crafts on the list
----------------------------------------------------------------------
-- Whether I supply an order's materials now.
local function mineToSupply(o, me, t)
    local O = Orders()
    local st = O.StateOf(o, t)
    if o.who == me then return o.mode == "mats" and (st == "open" or st == "accepted") end
    return o.cr == me and o.mode == "own" and st == "accepted"
end

-- { { key, order or extra, item, recipe, n, st, on, needs = { { itemID, need } } } }: orders first, the oldest first.
function Shop:Crafts()
    local O, c = Orders(), store()
    local me, t, out = O:MyKey(), now(), {}
    for id, o in pairs(O.Store()) do
        if mineToSupply(o, me, t) then
            local crafts, needs = O:Crafts(o), {}
            for _, r in ipairs(O:Reagents(o.item, o)) do needs[#needs + 1] = { itemID = r.itemID, need = r.count * crafts } end
            out[#out + 1] = { key = id, order = o, item = o.item, n = o.n, st = O.StateOf(o, t), on = not c.off[id],
                              needs = needs, ts = o.ts or 0 }
        end
    end
    table.sort(out, function(a, b)
        if a.ts ~= b.ts then return a.ts < b.ts end
        return a.key < b.key
    end)
    for _, x in ipairs(c.extra) do
        local crafts, needs = math.ceil(x.n / math.max(1, x.item and O:Yield(x.item, nil, x.recipe) or 1)), {}
        for _, r in ipairs(O:Reagents(x.item, nil, x.recipe)) do needs[#needs + 1] = { itemID = r.itemID, need = r.count * crafts } end
        out[#out + 1] = { key = x.key, extra = x, item = x.item, recipe = x.recipe, name = x.name, icon = x.icon, n = x.n,
                          on = not c.off[x.key], needs = needs }
    end
    return out
end

function Shop:SetOn(key, on)
    local c = store()
    c.off[key] = (not on) and true or nil
    self:Refresh()
end

local function extraKey(r) return "x" .. tostring(r.recipeId or 0) .. ":" .. tostring(r.item or 0) end

-- Add a recipe by hand: r = the recipe card's { item, recipeId, spell, name, icon }. Again adds to its count.
function Shop:Add(r, n)
    if not (r and (r.item or r.recipeId)) then return nil end
    local c, key = store(), extraKey(r)
    n = math.max(1, math.floor(tonumber(n) or 1))
    c.off[key] = nil
    for _, x in ipairs(c.extra) do
        if x.key == key then
            x.n = math.min(999, x.n + n)
            self:Refresh()
            return x
        end
    end
    if #c.extra >= self.EXTRA_MAX then return nil end
    local x = { key = key, item = r.item, recipe = r.recipeId, n = math.min(999, n), name = r.name, icon = r.icon }
    c.extra[#c.extra + 1] = x
    self:Refresh()
    return x
end

function Shop:Remove(key)
    local c = store()
    for i, x in ipairs(c.extra) do
        if x.key == key then table.remove(c.extra, i) break end
    end
    c.off[key] = nil
    self:Refresh()
end

-- How many of a recipe were added by hand.
function Shop:Added(r)
    local key = extraKey(r)
    for _, x in ipairs((store()).extra) do if x.key == key then return x.n end end
    return 0
end

----------------------------------------------------------------------
-- The materials
----------------------------------------------------------------------
function Shop:IsVendor(id)
    local _, all = store()
    return all.vendors[id] ~= nil or (VENDOR[id] and not GuildOS.Client.isRetail) or false
end

local function inMail(c, id)
    local m = c.mail[id]
    if not m then return 0 end
    if now() - (m.at or 0) > Shop.MAIL_DAYS * 86400 then
        c.mail[id] = nil
        return 0
    end
    return m.n or 0
end

-- { { itemID, need, bags, bank, mail, missing, vendor, price (a vendor's, for one) } }: what is missing first
-- (the auction house's, then the vendors'), then what I hold.
function Shop:Materials()
    local c, all = store()
    local by, out = {}, {}
    for _, x in ipairs(self:Crafts()) do
        if x.on then
            for _, r in ipairs(x.needs) do
                local m = by[r.itemID]
                if not m then
                    m = { itemID = r.itemID, need = 0 }
                    by[r.itemID] = m
                    out[#out + 1] = m
                end
                m.need = m.need + r.need
            end
        end
    end
    for _, m in ipairs(out) do
        local bags, held = Compat.ItemHoldings(m.itemID)
        m.bags, m.bank, m.mail = bags, held - bags, inMail(c, m.itemID)
        m.missing = math.max(0, m.need - held - m.mail)
        m.vendor = self:IsVendor(m.itemID)
        m.price = all.vendors[m.itemID]
    end
    local function rank(m) return m.missing == 0 and 3 or m.vendor and 2 or 1 end
    table.sort(out, function(a, b)
        local ra, rb = rank(a), rank(b)
        if ra ~= rb then return ra < rb end
        return a.itemID < b.itemID
    end)
    return out
end

-- How many materials are still missing.
function Shop:MissingCount()
    local n = 0
    for _, m in ipairs(self:Materials()) do if m.missing > 0 then n = n + 1 end end
    return n
end

----------------------------------------------------------------------
-- The mail: what I bought and have not taken yet
----------------------------------------------------------------------
-- Bought at the auction house: it waits in the mail. Only what the list needs is kept.
function Shop:Bought(id, n)
    local c, wanted = store(), false
    for _, m in ipairs(self:Materials()) do if m.itemID == id then wanted = true end end
    if not wanted or (tonumber(n) or 0) <= 0 then return false end
    c.mail[id] = { n = inMail(c, id) + n, at = now() }
    self:Refresh()
    return true
end

-- The bags as they are, for the mail's items.
function Shop:SnapMail()
    self.mailBags = {}
    for id in pairs((store()).mail) do self.mailBags[id] = Compat.ItemHoldings(id) end
end

-- The bags changed with the mailbox open: what came in leaves the mail.
function Shop:TakeMail()
    local snap = self.mailBags
    if not snap then return end
    local c, changed = store(), false
    for id, m in pairs(c.mail) do
        local bags = Compat.ItemHoldings(id)
        local came = bags - (snap[id] or bags)
        snap[id] = bags
        if came > 0 then
            m.n = (m.n or 0) - came
            changed = true
        end
    end
    if changed then
        for id, m in pairs(c.mail) do if m.n <= 0 then c.mail[id] = nil end end
        self:Refresh()
    end
end

----------------------------------------------------------------------
-- The vendor
----------------------------------------------------------------------
-- Learn what the open vendor sells without a limit, and each one's price.
function Shop:LearnMerchant()
    local _, all = store()
    for _, g in ipairs(Compat.MerchantGoods()) do
        if not g.stock then all.vendors[g.id] = math.ceil(g.price / g.lot) end
    end
end

-- What to buy from the open vendor: { { itemID, index, n, cost, lot, max } } and what it costs in all. In whole lots,
-- up to what he has.
function Shop:MerchantPlan()
    local goods, out, total = {}, {}, 0
    for _, g in ipairs(Compat.MerchantGoods()) do
        if not goods[g.id] or g.price / g.lot < goods[g.id].price / goods[g.id].lot then goods[g.id] = g end
    end
    for _, m in ipairs(self:Materials()) do
        local g = m.missing > 0 and goods[m.itemID]
        if g then
            local n = math.ceil(m.missing / g.lot) * g.lot
            if g.stock then n = math.min(n, math.floor(g.stock / g.lot) * g.lot) end
            if n > 0 then
                local cost = math.ceil(n / g.lot * g.price)
                out[#out + 1] = { itemID = m.itemID, index = g.index, n = n, cost = cost, lot = g.lot, max = g.max }
                total = total + cost
            end
        end
    end
    return out, total
end

function Shop:MerchantLocked() return clock() - (self.merchantAt or -100) < self.MERCHANT_LOCK end

-- Buy the plan. From a click only. Returns whether it bought.
function Shop:BuyFromMerchant()
    if self:MerchantLocked() then return false end
    local plan, total = self:MerchantPlan()
    if #plan == 0 or total > Compat.Auction.Money() then return false end
    self.merchantAt = clock()
    local calls = 0
    for _, p in ipairs(plan) do
        local left, step = p.n, math.max(p.lot, math.floor(p.max / p.lot) * p.lot)
        while left > 0 and calls < self.MERCHANT_CALLS do
            local n = math.min(left, step)
            Compat.BuyFromMerchant(p.index, n)
            left, calls = left - n, calls + 1
        end
    end
    -- The bags tell what came; the button wakes once the lock ends.
    Compat.After(self.MERCHANT_LOCK + 0.1, function() Shop:Refresh() end)
    self:Refresh()
    return true
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------
-- Orders long gone leave no mark behind.
function Shop:Prune()
    local c, orders = store(), Orders().Store()
    local extra = {}
    for _, x in ipairs(c.extra) do extra[x.key] = true end
    for key in pairs(c.off) do if not orders[key] and not extra[key] then c.off[key] = nil end end
    for id in pairs(c.mail) do inMail(c, id) end
end

function Shop:OnEvent(event)
    if event == "MERCHANT_SHOW" then
        self.merchantOpen = true
        self:LearnMerchant()
        -- A frame later: the game shows its own window on the same event, maybe after us.
        Compat.After(0, function() Shop:Refresh() end)
    elseif event == "MERCHANT_CLOSED" then
        self.merchantOpen = nil
        self:Refresh()
    elseif event == "MERCHANT_UPDATE" then
        if self.merchantOpen then self:Refresh() end
    elseif event == "MAIL_SHOW" then
        self:SnapMail()
    elseif event == "MAIL_CLOSED" then
        self:TakeMail()
        self.mailBags = nil
    elseif event == "BAG_UPDATE_DELAYED" then
        self:TakeMail()
        if self.merchantOpen or (GuildOS.CraftAuction and GuildOS.CraftAuction.open) then self:Refresh() end
    end
end

function Shop:Initialize()
    if not Orders() then return end
    store()
    self:Prune()
    local f = CreateFrame("Frame")
    self.frame = f
    Compat.RegisterEvent(f, "MERCHANT_SHOW", true)
    Compat.RegisterEvent(f, "MERCHANT_CLOSED", true)
    Compat.RegisterEvent(f, "MERCHANT_UPDATE", true)
    Compat.RegisterEvent(f, "MAIL_SHOW", true)
    Compat.RegisterEvent(f, "MAIL_CLOSED", true)
    Compat.RegisterEvent(f, "BAG_UPDATE_DELAYED", true)
    f:SetScript("OnEvent", function(_, event) GuildOS:SafeCall(Shop.OnEvent, Shop, event) end)
    if GuildOS.CraftAuction then GuildOS.CraftAuction:Start() end
end
