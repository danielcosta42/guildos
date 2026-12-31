----------------------------------------------------------------------
-- Guild OS - The shopping list at the auction house (issue #766)
--
-- With the auction house open, looks up what the list misses, one material at a time, and buys the one on the button:
-- one click a material on WoW: Forever and retail (any quantity of a commodity), one click an auction on Anniversary.
--
--   * gold is spent only inside Buy(), which only a click calls;
--   * a click never pays more than the total it was shown: a higher final price is refused and shown for another click;
--   * after the button changes by itself, clicks wait GUARD seconds, so a repeated click buys nothing unread;
--   * one purchase at a time.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local Auction = {}
GuildOS.CraftAuction = Auction

local L = GuildOS.L
local Compat = GuildOS.Compat
local AH = Compat.Auction

Auction.GUARD   = 0.5      -- seconds the button ignores clicks after it changed by itself
Auction.ANSWER  = 10       -- seconds a purchase waits for the auction house
Auction.LOOK    = 6        -- seconds a search waits
Auction.PAGES   = 5        -- pages of the older auction house read for one material
Auction.STEEP   = 3        -- the dearest unit this many times the cheapest: said on the panel

local function Shop() return GuildOS.CraftShopping end
local function clock() return GetTime and GetTime() or 0 end

-- finds[itemID] = { state = "ok"/"none"/"fail", rows, key, commodity }
local function reset(self)
    self.finds, self.skip, self.here, self.raised = {}, {}, {}, {}
    self.looking, self.pending, self.pick, self.note, self.shown, self.changedAt = nil, nil, nil, nil, nil, nil
    self.idle, self.paused, self.noteKind = nil, nil, nil
end
reset(Auction)

local function refresh(self)
    self:Watch()
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
end

----------------------------------------------------------------------
-- What to buy
----------------------------------------------------------------------
-- The missing materials the auction house is asked for, in the list's order: not a vendor's (unless picked here), nor
-- one that binds when picked up, nor one skipped on this visit.
function Auction:Queue()
    local out = {}
    for _, m in ipairs(Shop():Materials()) do
        if m.missing > 0 and not self.skip[m.itemID] and (not m.vendor or self.here[m.itemID])
            and not Compat.BindsOnPickup(m.itemID) then
            out[#out + 1] = m
        end
    end
    return out
end

-- The offer for `want` of a material: { n, total, unit, steep, row (one auction), more }, or nil. A commodity takes
-- from the cheapest up; an item is one auction, the one whose useful units cost least.
function Auction:Offer(id, want)
    local f = self.finds[id]
    if not (f and f.state == "ok") or want <= 0 then return nil end
    if f.commodity then
        local up = self.raised[id]
        if up and up.n <= want then return { n = up.n, total = up.total, unit = up.total / up.n, raised = true } end
        local left, total, first, last = want, 0, nil, nil
        for _, r in ipairs(f.rows) do
            if left <= 0 then break end
            local n = math.min(left, r.n)
            total, left = total + n * r.unit, left - n
            first, last = first or r.unit, r.unit
        end
        local n = want - left
        if n <= 0 then return nil end
        return { n = n, total = total, unit = total / n, steep = last > first * self.STEEP, short = left > 0 or nil }
    end
    local best, bestCost
    for _, r in ipairs(f.rows) do
        local cost = r.buyout / math.min(r.n, want)
        if not bestCost or cost < bestCost or (cost == bestCost and r.n < best.n) then best, bestCost = r, cost end
    end
    if not best then return nil end
    return { n = best.n, total = best.buyout, unit = best.unit, row = best, short = best.n < want or nil }
end

-- The material on the button: the one picked, else the first with an offer my gold pays, else the first being looked
-- up, else the first with an offer.
-- Returns the material and its offer.
function Auction:Current()
    local queue, wait = self:Queue(), nil
    if self.pick then
        for _, m in ipairs(queue) do if m.itemID == self.pick then return m, self:Offer(m.itemID, m.missing) end end
        self.pick = nil
    end
    local gold, dear, dearOffer = AH.Money(), nil, nil
    for _, m in ipairs(queue) do
        local offer = self:Offer(m.itemID, m.missing)
        if offer and offer.total <= gold then return m, offer end
        if offer and not dear then dear, dearOffer = m, offer end
        if not wait and not self.finds[m.itemID] then wait = m end
        -- The older house shows one search at a time: the queue is walked in order.
        if wait and self.kind == "legacy" then return wait end
    end
    if dear and not wait then return dear, dearOffer end
    return wait or queue[1]
end

-- What all that is left costs, as far as the prices are known, and whether every price is.
function Auction:Total()
    local total, whole = 0, true
    for _, m in ipairs(self:Queue()) do
        local o = self:Offer(m.itemID, m.missing)
        if o then total = total + o.total end
        if not o or o.short then whole = false end
    end
    return total, whole
end

-- The button's face changed by itself: clicks wait. Every repaint and every Buy passes here first.
function Auction:Watch()
    if not self.open then return end
    local m, o = self:Current()
    local face = m and (m.itemID .. ":" .. (o and (o.n .. ":" .. o.total) or "-")) or ""
    if face ~= self.shown then
        self.shown, self.changedAt = face, clock()
    end
end

function Auction:Guarded() return clock() - (self.changedAt or -100) < self.GUARD end

----------------------------------------------------------------------
-- Looking up
----------------------------------------------------------------------
local function found(self, id, rows, commodity, key)
    self.finds[id] = { state = #rows > 0 and "ok" or "none", rows = rows, commodity = commodity, key = key }
    self.looking = nil
end

-- Look up the next material with no answer yet. Called on every event and by the ticker: it does nothing while a
-- search or a purchase runs.
function Auction:Pump()
    if not self.open or self.pending or self.paused then return end
    local look = self.looking
    if look then
        if look.wait then self:OldLook(look.id, look.page, look.at) end   -- the next page, when its turn comes
        if clock() - look.at < self.LOOK then return end
        self.finds[look.id] = { state = "fail", rows = {} }
        self.looking = nil
        refresh(self)
    end
    if self.kind == "modern" then
        for _, m in ipairs(self:Queue()) do
            if not self.finds[m.itemID] then
                if not AH.Ready() then return end
                local commodity, key = AH.IsCommodity(m.itemID)
                self.looking = { id = m.itemID, at = clock(), commodity = commodity, key = key }
                if commodity ~= nil then AH.Search(key) end
                return
            end
        end
        self.idle = true
    elseif self.kind == "legacy" then
        local m = self:Current()
        if m and not self.finds[m.itemID] then self:OldLook(m.itemID, 0) else self.idle = true end
    end
end

function Auction:OldLook(id, page, since)
    local name = Compat.GetItemInfo(id)
    if not (name and AH.OldReady()) then return false end   -- the ticker comes back
    self.looking = { id = id, at = since or clock(), page = page }
    self.listFor, self.ours = nil, true
    AH.OldSearch(name, page)
    self.ours = nil
    return true
end

-- Ask for a material's price again.
function Auction:Again(id)
    self.finds[id], self.raised[id] = nil, nil
    self.idle = nil
    if self.listFor == id then self.listFor = nil end
end

----------------------------------------------------------------------
-- Buying
----------------------------------------------------------------------
-- Buy what the button says. From a click only. Returns whether a purchase started.
function Auction:Buy()
    if not self.open or self.pending then return false end
    self:Watch()
    if self:Guarded() then
        refresh(self)      -- what the click would have bought is not what it saw
        return false
    end
    self.paused = nil
    local m, o = self:Current()
    if not m then return false end
    if not o then
        -- No answer, or none on sale when it was asked: the click asks again.
        if self.finds[m.itemID] then self:Again(m.itemID) end
        self:Pump()
        refresh(self)
        return false
    end
    if o.total > AH.Money() then return false end
    local id = m.itemID
    self.note = nil
    if self.kind == "legacy" then
        if self.listFor ~= id or not AH.OldSame(id, o.row) then
            self:Again(id)
            self:Pump()
            refresh(self)
            return false
        end
        self.pending = { id = id, n = o.n, total = o.total, at = clock(), row = o.row }
        AH.OldBuy(o.row)
    elseif o.row then
        self.pending = { id = id, n = o.n, total = o.total, at = clock(), row = o.row }
        AH.BuyAuction(o.row.id, o.total)
    else
        self.pending = { id = id, n = o.n, total = o.total, at = clock(), quote = true }
        AH.StartCommodity(id, o.n)
    end
    refresh(self)
    return true
end

-- Take `n` off the offers known, the cheapest first: the next price needs no new search.
local function spend(f, n, row)
    local rows = {}
    for _, r in ipairs(f.rows) do
        if row then
            if r ~= row then rows[#rows + 1] = r end
        else
            local take = math.min(n, r.n)
            n = n - take
            if r.n - take > 0 then rows[#rows + 1] = { unit = r.unit, n = r.n - take } end
        end
    end
    f.rows = rows
    if #rows == 0 then f.state = "none" end
end

local function bought(self, p)
    self.pending = nil
    self.raised[p.id] = nil
    if self.finds[p.id] then spend(self.finds[p.id], p.n, p.row) end
    if self.kind == "legacy" then self:Again(p.id) end     -- its page changed
    if self.pick == p.id then self.pick = nil end
    self.idle = nil
    self.note, self.noteKind = string.format(L["Bought: %s."], (Compat.GetItemInfo(p.id) or ("item:" .. p.id)) .. " × " .. p.n), "ok"
    Shop():Bought(p.id, p.n)
    self:Pump()
    refresh(self)
end

local function failed(self, note)
    local p = self.pending
    self.pending = nil
    if p then self:Again(p.id) end
    self.note, self.noteKind = note, "bad"
    self:Pump()
    refresh(self)
end

-- The final price of a commodity, from the server. At most what the click saw: it goes through. Higher: refused,
-- and the new total waits for another click.
function Auction:OnQuote(unit, total)
    local p = self.pending
    if not (p and p.quote) then return end
    total = tonumber(total) or (tonumber(unit) or math.huge) * p.n
    if total <= p.total then
        p.quote, p.confirm = nil, true
        self:Confirm()
    else
        self.pending = nil
        AH.CancelCommodity()
        self.raised[p.id] = { n = p.n, total = total }
        self.pick = p.id
        self.note, self.noteKind = L["The price went up: check the new total."], "warn"
        refresh(self)
    end
end

function Auction:Confirm()
    local p = self.pending
    if p and p.confirm and AH.Ready() then
        p.confirm = nil
        p.sent = true
        AH.ConfirmCommodity(p.id, p.n)
    end
end

-- Every fraction of a second while the auction house is open: searches that wait for their turn, answers that never came.
function Auction:Tick()
    if not self.open then return end
    self:Confirm()
    local p = self.pending
    if p and clock() - p.at > self.ANSWER then
        if p.quote or p.confirm then AH.CancelCommodity() end
        self.late = (p.sent or p.row) and p or nil
        failed(self, (p.sent or p.row) and L["No answer from the auction house: look in your mail before you buy it again."]
            or L["No answer from the auction house."])
        return
    end
    if self.looking or not self.idle then self:Pump() end
    if self:Guarded() ~= self.wasGuarded then
        self.wasGuarded = self:Guarded()
        if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
    end
end

----------------------------------------------------------------------
-- The player's choices
----------------------------------------------------------------------
-- A row clicked: this material next, a vendor's too.
function Auction:Pick(id)
    if self.pending then return end
    self.skip[id], self.here[id] = nil, true
    self.idle, self.paused = nil, nil
    self.pick = id
    local f = self.finds[id]
    if f and f.state ~= "ok" then self:Again(id) end
    self:Pump()
    refresh(self)
end

function Auction:Skip()
    local m = self:Current()
    if not m or self.pending then return end
    self.skip[m.itemID] = true
    self.idle, self.paused = nil, nil
    if self.pick == m.itemID then self.pick = nil end
    self.note = nil
    self:Pump()
    refresh(self)
end

----------------------------------------------------------------------
-- The game's answers
----------------------------------------------------------------------
function Auction:OnCommodities(id)
    local look = self.looking
    if look and look.id == id then
        local rows, whole = AH.CommodityRows(id)
        local have, want = 0, 0
        for _, r in ipairs(rows) do have = have + r.n end
        for _, m in ipairs(Shop():Materials()) do if m.itemID == id then want = m.missing end end
        if have < want and not whole and not look.more and AH.MoreCommodities(id) then
            look.more, look.at = true, clock()
            return
        end
        found(self, id, rows, true)
    elseif self.finds[id] and self.finds[id].commodity and not (self.pending and self.pending.id == id) then
        -- The player's own search of it in the game's window: fresher prices.
        found(self, id, (AH.CommodityRows(id)), true)
        self.looking = look
        self.raised[id] = nil
    else
        return
    end
    self:Pump()
    refresh(self)
end

function Auction:OnItems(key)
    local look = self.looking
    if not (look and look.commodity == false and type(key) == "table" and key.itemID == look.id) then return end
    found(self, look.id, AH.ItemRows(look.key), false, look.key)
    self:Pump()
    refresh(self)
end

function Auction:OnKeyInfo(id)
    local look = self.looking
    if look and look.id == id and look.commodity == nil then
        self.looking = nil
        self:Pump()
    end
end

-- The older house drew a page: ours when we asked for it.
function Auction:OnOldPage()
    local look = self.looking
    local id = look and look.id or self.listFor
    if not id then return end
    local rows, batch, total = AH.OldRows(id)
    if look then
        if #rows == 0 and batch > 0 and total > (look.page + 1) * 50 and look.page + 1 < self.PAGES then
            look.page, look.wait, look.at = look.page + 1, true, clock()
            self:Pump()
            return
        end
        self.listFor = id
    end
    if self.pending then return end
    found(self, id, rows, false)
    refresh(self)
end

local function ownError(text)
    for _, name in ipairs({ "ERR_ITEM_NOT_FOUND", "ERR_AUCTION_HIGHER_BID", "ERR_AUCTION_BID_OWN", "ERR_NOT_ENOUGH_MONEY",
                            "ERR_AUCTION_DATABASE_ERROR" }) do
        if text ~= nil and text == _G[name] then return true end
    end
    return false
end

function Auction:OnEvent(event, a, b)
    if event == "AUCTION_HOUSE_SHOW" then
        if GuildOS.SelfFound and GuildOS.SelfFound:Me() then return end   -- they may not buy there (issue #788)
        reset(self)
        self.open, self.kind = true, AH.Kind()
        self.listFor, self.late = nil, nil
        if self.frame then self.frame:SetScript("OnUpdate", self.OnUpdate) end   -- only while the house is open
        self:Pump()
        refresh(self)
        -- Again a frame later: the game shows its own window on the same event, maybe after us.
        Compat.After(0, function() refresh(Auction) end)
        return
    elseif event == "AUCTION_HOUSE_CLOSED" then
        local p = self.pending
        reset(self)
        -- A purchase already sent may still answer.
        self.late = p and (p.sent or p.row) and p or nil
        self.open = nil
        if self.frame then self.frame:SetScript("OnUpdate", nil) end
        refresh(self)
        return
    end
    -- Answers of purchases count even when they come late.
    if event == "COMMODITY_PURCHASE_SUCCEEDED" then
        local p, s = self.pending, self.started
        self.started = nil
        if p and not p.row then bought(self, p)
        elseif self.late and not self.late.row then
            local l = self.late
            self.late = nil
            Shop():Bought(l.id, l.n)
            self.note = nil
            if self.open then refresh(self) end
        elseif s then
            -- Bought in the game's own window, or by another addon.
            if self.open then self:Again(s.id) end
            Shop():Bought(s.id, s.n)
            self:Pump()
        end
        return
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        local p = self.pending
        if p and p.row and p.row.id == a then bought(self, p)
        elseif self.late and self.late.row and self.late.row.id == a then
            local l = self.late
            self.late = nil
            Shop():Bought(l.id, l.n)
        end
        return
    end
    if not self.open then return end
    if event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        self:Confirm()
        self:Pump()
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
        self:OnCommodities(a)
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        self:OnItems(a)
    elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
        self:OnKeyInfo(a)
    elseif event == "COMMODITY_PRICE_UPDATED" then
        self:OnQuote(a, b)
    elseif event == "COMMODITY_PRICE_UNAVAILABLE" or event == "COMMODITY_PURCHASE_FAILED" then
        self.started = nil
        if self.pending and not self.pending.row then failed(self, L["Somebody bought it first: looking again."]) end
    elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
        if self.pending then failed(self, L["The auction house refused it: looking again."]) end
    elseif event == "AUCTION_ITEM_LIST_UPDATE" then
        if self.kind == "legacy" then self:OnOldPage() end
    elseif event == "CHAT_MSG_SYSTEM" then
        if self.kind == "legacy" and self.pending and a ~= nil and a == ERR_AUCTION_BID_PLACED then bought(self, self.pending) end
    elseif event == "UI_ERROR_MESSAGE" then
        if self.kind == "legacy" and self.pending and (ownError(b) or ownError(a)) then
            failed(self, L["Somebody bought it first: looking again."])
        end
    end
end

local since = 0
local function onUpdate(_, dt)
    since = since + (dt or 0)
    if since < 0.2 then return end
    since = 0
    GuildOS:SafeCall(Auction.Tick, Auction)
end
Auction.OnUpdate = onUpdate

function Auction:Start()
    if not AH.Kind() then return end
    local f = CreateFrame("Frame")
    self.frame = f
    Compat.RegisterEvent(f, "AUCTION_HOUSE_SHOW", true)
    Compat.RegisterEvent(f, "AUCTION_HOUSE_CLOSED", true)
    Compat.RegisterEvent(f, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", true)
    Compat.RegisterEvent(f, "AUCTION_HOUSE_PURCHASE_COMPLETED", true)
    Compat.RegisterEvent(f, "AUCTION_HOUSE_SHOW_ERROR", true)
    Compat.RegisterEvent(f, "COMMODITY_SEARCH_RESULTS_UPDATED", true)
    Compat.RegisterEvent(f, "COMMODITY_SEARCH_RESULTS_ADDED", true)
    Compat.RegisterEvent(f, "COMMODITY_PRICE_UPDATED", true)
    Compat.RegisterEvent(f, "COMMODITY_PRICE_UNAVAILABLE", true)
    Compat.RegisterEvent(f, "COMMODITY_PURCHASE_SUCCEEDED", true)
    Compat.RegisterEvent(f, "COMMODITY_PURCHASE_FAILED", true)
    Compat.RegisterEvent(f, "ITEM_SEARCH_RESULTS_UPDATED", true)
    Compat.RegisterEvent(f, "ITEM_KEY_ITEM_INFO_RECEIVED", true)
    Compat.RegisterEvent(f, "AUCTION_ITEM_LIST_UPDATE", true)
    Compat.RegisterEvent(f, "CHAT_MSG_SYSTEM", true)
    Compat.RegisterEvent(f, "UI_ERROR_MESSAGE", true)
    f:SetScript("OnEvent", function(_, event, a, b) GuildOS:SafeCall(Auction.OnEvent, Auction, event, a, b) end)
    AH.OnCommodityStarted(function(id, n) Auction.started = { id = tonumber(id), n = tonumber(n) or 0 } end)
    -- A search of the player's own replaces the page we read: ours wait for the next click on the panel.
    AH.OnOldSearch(function()
        if Auction.ours or not Auction.open then return end
        Auction.listFor, Auction.looking, Auction.paused = nil, nil, true
    end)
end
