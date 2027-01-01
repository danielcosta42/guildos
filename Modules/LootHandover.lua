----------------------------------------------------------------------
-- Guild OS - Handing over what was rolled after the boss (issue #768)
--
-- A master looter who keeps the boss's items and rolls them later gives each one by trade. Every such award waits
-- in LootMaster.pendingTrades (QueueForTrade) and is listed in a small window: the item, who won it, how long the
-- game still lets it be traded, and one button. A trade with a winner, whoever opened it, gets their items put in;
-- an item leaves the list when the game says the trade went through with it inside. The game leaves two things to
-- the player: being near the winner and pressing Trade (AcceptTrade answers a click of theirs only).
--
-- The list is this character's, in db.lootMaster.handover, so a /reload or a relog does not lose it.
-- Methods of GuildOS.LootMaster: Modules/LootMaster.lua queues, undoes and moves the awards.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
if GuildOS.Client.isRetail then return end

local LootMaster = GuildOS.LootMaster
local L = GuildOS.L
local Compat = GuildOS.Compat

local KEEP = 24 * 3600          -- seconds an item not handed over stays on the list
local WARN_AT = 15 * 60         -- seconds left to trade it when the loot master is told
local WATCH_EVERY = 30          -- seconds between two looks at the time left
local PLACE_CHECK = 2           -- seconds after which an item that did not go in is said
local CALL_WAIT = 20            -- seconds before the same winner is called again
local TAG = "|cffFF9900[LootMaster]|r "

-- When each waiting item's winner was last called (GetTime): this session's only.
local calledAt = {}   -- [winner] = when, so two items never mean two whispers in a row

----------------------------------------------------------------------
-- The list
----------------------------------------------------------------------
-- This character's saved list, without what is too old to be waiting for anyone.
function LootMaster:LoadHandover()
    local db = GuildOS.db.lootMaster
    local me = GuildOS:GetPlayerKey(Compat.PlayerName()) or "?"
    local now, kept = GetServerTime(), {}
    for key, list in pairs(type(db.handover) == "table" and db.handover or {}) do
        local fresh = {}
        for _, t in ipairs(type(list) == "table" and list or {}) do
            if type(t) == "table" and type(t.player) == "string" and type(t.link) == "string"
                and now - (tonumber(t.timestamp) or 0) < KEEP then
                fresh[#fresh + 1] = t
            end
        end
        if #fresh > 0 then kept[key] = fresh end
    end
    kept[me] = kept[me] or {}
    db.handover = kept
    self.pendingTrades = kept[me]
end

-- The list changed: the window follows, and the watch on the time left runs while something waits.
function LootMaster:HandoverChanged()
    if #self.pendingTrades > 0 then
        self.handoverWatch = self.handoverWatch
            or Compat.NewTicker(WATCH_EVERY, function() LootMaster:WatchHandover() end)
    elseif self.handoverWatch then
        self.handoverWatch:Cancel()
        self.handoverWatch = nil
    end
    self:RefreshHandover()
end

-- An award not given from the corpse waits here for its trade.
function LootMaster:QueueForTrade(playerName, itemLink, itemId)
    table.insert(self.pendingTrades, {
        player = playerName,
        link = itemLink,
        itemId = itemId,
        timestamp = GetServerTime(),
        core = self.activeLoot and self.activeLoot.core or nil,
    })
    GuildOS:Print(string.format(L["|cffFFFF00Trade queued:|r %s for %s. Open trade with them."], itemLink, playerName))
    self:HandoverChanged()
    -- The window comes with the award the loot master just made; the settings' test has nothing to hand over.
    if not self.testMode then self:ShowHandover() end
end

function LootMaster:GetPendingTrades()
    return self.pendingTrades
end

-- `t` is done with: handed over by a trade, or taken off by the loot master, who gave it another way.
function LootMaster:HandedOver(t)
    for i, x in ipairs(self.pendingTrades) do
        if x == t then table.remove(self.pendingTrades, i) break end
    end
    local CM = GuildOS.CoreManager
    local log = CM and CM:GetAwardHistory(t.core)
        or (GuildOS.db.lootMaster and GuildOS.db.lootMaster.awardHistory) or {}
    for _, award in ipairs(log) do
        if award.itemId == t.itemId and award.player == t.player and not award.received and not award.undone then
            award.received = true
            break
        end
    end
    self:HandoverChanged()
end

----------------------------------------------------------------------
-- Who is who
----------------------------------------------------------------------
-- Whether two names can be one person's: the same, or on WoW: Forever a first name alone against a whole one.
local function sameName(a, b)
    a, b = GuildOS:ShortName(a), GuildOS:ShortName(b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if a:lower() == b:lower() then return true end
    if not GuildOS.Client.has.surnames or (a:find(" ", 1, true) and b:find(" ", 1, true)) then return false end
    return (a:match("^%S+") or a):lower() == (b:match("^%S+") or b):lower()
end

-- The group's members: { { unit, name, realm, class }, ... }.
local function group()
    local out = {}
    local raid = IsInRaid()
    if not raid and not IsInGroup() then return out end
    for i = 1, (GetNumGroupMembers() or 0) - (raid and 0 or 1) do
        local unit = (raid and "raid" or "party") .. i
        if UnitExists(unit) then
            local name, realm, class = Compat.UnitWholeName(unit)
            if name then out[#out + 1] = { unit = unit, name = name, realm = realm, class = class } end
        end
    end
    return out
end

-- The one member `name` is; nil when nobody is, and nil, true when two could be: an item traded away does not
-- come back.
local function memberNamed(name, people)
    local exact, loose = {}, {}
    local short = tostring(GuildOS:ShortName(name)):lower()
    for _, m in ipairs(people or group()) do
        if m.name:lower() == short then exact[#exact + 1] = m
        elseif sameName(m.name, name) then loose[#loose + 1] = m end
    end
    local found = #exact > 0 and exact or loose
    if #found > 1 then return nil, true end
    return found[1], false
end

----------------------------------------------------------------------
-- The bags
----------------------------------------------------------------------
-- What tells two items of one id apart: the suffix ("of the Bear", "of the Eagle") and the name the link shows.
local function variant(link)
    link = tostring(link)
    local suffix = link:match("item:%-?%d*:[^:|]*:[^:|]*:[^:|]*:[^:|]*:[^:|]*:(%-?%d*)")
    return tonumber(suffix) or 0, link:match("%[(.-)%]") or ""
end

local function sameItem(a, b)
    if not (a and b) then return true end
    if tostring(a):match("item:(%d+)") ~= tostring(b):match("item:(%d+)") then return false end
    local suffixA, nameA = variant(a)
    local suffixB, nameB = variant(b)
    return suffixA == suffixB and (nameA == "" or nameB == "" or nameA == nameB)
end

-- What the bags hold of the items `wanted` ({ [itemId] = true }): { { bag, slot, link, itemId, locked, kind, secs } }.
-- `kind` as Compat.TradeTimeLeft: "timed" (still in its trade time), "free" (not bound), nil (cannot be told),
-- "bound" (its time is over, or a copy of the loot master's own). In the order they are to be handed over, the
-- least time left first.
local RANK = { timed = 1, free = 2, unknown = 3, bound = 4 }
local function stock(wanted)
    local out = {}
    if not next(wanted) then return out end
    for _, bag in ipairs(Compat.BagIDs()) do
        for slot = 1, Compat.GetContainerNumSlots(bag) or 0 do
            local info = Compat.GetContainerItemInfo(bag, slot)
            if info and info.itemID and wanted[info.itemID] then
                local kind, secs = Compat.TradeTimeLeft(bag, slot)
                out[#out + 1] = { bag = bag, slot = slot, itemId = info.itemID, locked = info.isLocked,
                    link = info.hyperlink or Compat.GetContainerItemLink(bag, slot), kind = kind, secs = secs }
            end
        end
    end
    table.sort(out, function(a, b)
        local ra, rb = RANK[a.kind or "unknown"], RANK[b.kind or "unknown"]
        if ra ~= rb then return ra < rb end
        if (a.secs or KEEP) ~= (b.secs or KEEP) then return (a.secs or KEEP) < (b.secs or KEEP) end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
    return out
end

-- Where an item is in the bags, or nothing. `link` tells two items of one id apart.
function LootMaster:FindItemInBags(itemId, link)
    for _, s in ipairs(stock({ [itemId] = true })) do
        if not s.locked and sameItem(s.link, link) then return s.bag, s.slot end
    end
    return nil, nil
end

-- How many of an item in the bags one roll can give (issue #772): each still in its trade time or not bound, less
-- those already won and waiting for their trade.
function LootMaster:CopiesInBags(link)
    local itemId = tonumber(tostring(link):match("item:(%d+)"))
    local n = 0
    for _, s in ipairs(itemId and stock({ [itemId] = true }) or {}) do
        if (s.kind == "timed" or s.kind == "free") and sameItem(s.link, link) then n = n + 1 end
    end
    for _, t in ipairs(self.pendingTrades or {}) do
        if t.itemId == itemId and sameItem(t.link, link) then n = n - 1 end
    end
    return n
end

-- The trade under way, or nil: a closed one is kept only until the game says whether it went through. One whose
-- window is gone is over, whatever events came: a trade that never ends would keep every button off until a /reload.
local function openTrade()
    local trade = LootMaster.trade
    if trade and not trade.closed and GetTime() - trade.at > PLACE_CHECK and Compat.TradeWindowShown() == false then
        trade.closed = true
    end
    return trade and not trade.closed and trade or nil
end

-- In the order they ask to be handed over: the open trade's winner, then the winner with the least time left, last
-- those with nothing left to trade. One winner's items stay together, what cannot be traded at their end.
local function urgentFirst(rows, partner)
    local best = {}
    for _, r in ipairs(rows) do
        r.dead = r.state == "missing" or r.state == "over"
        local rank = partner and sameName(r.t.player, partner) and -1 or r.dead and KEEP * 2 or r.secs or KEEP
        best[r.t.player] = math.min(best[r.t.player] or rank, rank)
    end
    local place = {}
    for i, r in ipairs(rows) do
        r.at = i
        place[r.t.player] = place[r.t.player] or i
    end
    table.sort(rows, function(a, b)
        local pa, pb = a.t.player, b.t.player
        if best[pa] ~= best[pb] then return best[pa] < best[pb] end
        if place[pa] ~= place[pb] then return place[pa] < place[pb] end
        if a.dead ~= b.dead then return b.dead end
        if not a.dead and (a.secs or KEEP) ~= (b.secs or KEEP) then return (a.secs or KEEP) < (b.secs or KEEP) end
        return a.at < b.at
    end)
    return rows
end

-- The list as the window draws it, the most urgent first: { { t, state, spot, secs }, ... }.
-- `state`: "in" (in the open trade), "ready", "busy" (the game holds it: on its way into the trade, put there by me
-- or by another loot addon, or not let go yet after a cancelled one), "over" (its trade time gone), "missing".
function LootMaster:HandoverRows()
    local wanted, firstOf, out = {}, {}, {}
    for i, t in ipairs(self.pendingTrades) do
        if t.itemId then wanted[t.itemId] = true end
        firstOf[t.player] = firstOf[t.player] or i
        out[i] = { t = t, at = i }
    end
    table.sort(out, function(a, b)
        local fa, fb = firstOf[a.t.player], firstOf[b.t.player]
        if fa ~= fb then return fa < fb end
        return a.at < b.at
    end)
    local trade, used = openTrade(), {}
    if trade and trade.partner then
        for _, r in ipairs(out) do
            for i, link in ipairs(sameName(r.t.player, trade.partner) and trade.links or {}) do
                if not used[i] and sameItem(link, r.t.link) then
                    used[i], r.state = true, "in"
                    break
                end
            end
        end
    end
    local bags, taken = stock(wanted), {}
    -- Copies the game holds: those already seen in the trade are accounted for, the others are on their way.
    for _, link in ipairs(trade and trade.links or {}) do
        for i, s in ipairs(bags) do
            if s.locked and not taken[i] and sameItem(s.link, link) then taken[i] = true break end
        end
    end
    local function take(r, locked)
        for i, s in ipairs(bags) do
            if not taken[i] and (s.locked or false) == locked and s.itemId == r.t.itemId and sameItem(s.link, r.t.link) then
                taken[i] = true
                return s
            end
        end
    end
    -- A copy on its way into the trade is its winner's: a second one is not put in beside it by itself.
    for _, r in ipairs(out) do
        if not r.state and trade and trade.partner and sameName(r.t.player, trade.partner) and take(r, true) then
            r.state = "busy"
        end
    end
    for _, r in ipairs(out) do
        if r.state ~= "in" then
            r.spot = take(r, false)
            if r.spot then r.secs = r.spot.secs end
            if not r.state then
                r.state = r.spot and (r.spot.kind == "bound" and "over" or "ready") or take(r, true) and "busy" or "missing"
            end
        end
    end
    return urgentFirst(out, trade and trade.partner)
end

----------------------------------------------------------------------
-- The trade window
----------------------------------------------------------------------
-- Who the trade is with, as the group names them; nil when the client keeps it secret or two in the group could
-- be them.
local function partnerName()
    local name = Compat.UnitWholeName("NPC")
    if not name then return nil end
    local m, unsure = memberNamed(name)
    if unsure then return nil end
    return m and m.name or name
end

-- Puts the list's items for the trade's partner in it (`only`: that one alone), and says what happened.
function LootMaster:FillTrade(only)
    local trade = openTrade()
    if not (trade and trade.partner) then return end
    trade.links = Compat.TradeItemLinks()
    local slots, put, left, wait = Compat.TradeFreeSlots(), {}, 0, Compat.CursorHasItem()
    local rows = self:HandoverRows()
    -- What is on its way takes the first free slots: mine go after, never on top of it.
    for _, r in ipairs(rows) do
        if r.state == "busy" and sameName(r.t.player, trade.partner) then
            wait = true
            table.remove(slots, 1)
        end
    end
    -- The player holds something: never dropped for them.
    for _, r in ipairs(Compat.CursorHasItem() and {} or rows) do
        local can = r.state == "ready" or (r.t == only and r.state == "busy" and r.spot)
        if can and (only == nil or r.t == only) and sameName(r.t.player, trade.partner) then
            local slot = slots[#put + 1]
            if slot then
                Compat.PickupContainerItem(r.spot.bag, r.spot.slot)
                Compat.ClickTradeButton(slot)
                if Compat.CursorHasItem() then Compat.ClearCursor() end
                put[#put + 1] = r.t
            else
                left = left + 1
            end
        end
    end
    if #put > 0 then
        GuildOS:Print(string.format(L["%d item(s) added to trade with %s."], #put, trade.partner))
    end
    if left > 0 then
        GuildOS:Print(TAG .. string.format(L["%d more for %s: open another trade after this one."], left, trade.partner))
    end
    -- A moment after, what the game did not take is said, so nobody accepts a trade without it; and what had to wait
    -- (an item the game still held from the trade before, a full cursor) gets one more try.
    if #put > 0 or wait then
        Compat.After(PLACE_CHECK, function()
            if openTrade() ~= trade then return end
            LootMaster:SnapshotTrade()
            for _, r in ipairs(LootMaster:HandoverRows()) do
                for _, t in ipairs(put) do
                    if r.t == t and r.state == "ready" then
                        GuildOS:Print(TAG .. string.format(L["Put %s in the trade window: it goes to %s."], t.link, t.player))
                        wait = false
                    end
                end
            end
            if wait and not only and not trade.again then
                trade.again = true
                LootMaster:FillTrade()
            end
        end)
    end
    self:SnapshotTrade()
end

-- TRADE_SHOW, whoever asked for it.
function LootMaster:OnTradeShow()
    self.trade = { partner = partnerName(), links = {}, at = GetTime() }
    if #self.pendingTrades > 0 then self:FillTrade() end
    self:RefreshHandover()
end

-- What I have put in, kept until the trade ends. An item of the list on its way to somebody else is said once.
function LootMaster:SnapshotTrade()
    local trade = openTrade()
    if not trade then return end
    trade.links = Compat.TradeItemLinks()
    local counted = {}   -- each copy in the trade is one line's: a second one may be somebody else's
    for _, link in ipairs(trade.partner and not trade.warned and trade.links or {}) do
        local theirs, other
        for _, t in ipairs(self.pendingTrades) do
            if sameItem(link, t.link) then
                if not sameName(t.player, trade.partner) then other = other or t.player
                elseif not theirs and not counted[t] then theirs = t end
            end
        end
        if theirs then
            counted[theirs] = true
        elseif other then
            trade.warned = true
            GuildOS:Print(TAG .. string.format(L["Careful: %s was won by %s, and this trade is with %s."], link, other, trade.partner))
            break
        end
    end
    self:RefreshHandover()
end

-- The window closed: "Trade complete." comes after it, or never, when the trade was cancelled.
function LootMaster:OnTradeClosed()
    if self.trade then self.trade.closed = true end
    self:RefreshHandover()
end

-- UI_INFO_MESSAGE: the trade went through. What was in it for its partner has been handed over.
function LootMaster:OnTradeMessage(messageType, message)
    if not Compat.IsTradeComplete(messageType, message) then return end
    local trade = self.trade
    self.trade = nil
    if not (trade and trade.partner) then return end
    for _, link in ipairs(trade.links) do
        for _, t in ipairs(self.pendingTrades) do
            if sameName(t.player, trade.partner) and sameItem(link, t.link) then
                GuildOS:Print(string.format(L["|cff00ff00Trade complete:|r %s delivered to %s."], t.link, t.player))
                self:HandedOver(t)
                break
            end
        end
    end
    self:RefreshHandover()
end

-- Opens the trade with a winner: a member of the group, or whoever is targeted.
function LootMaster:TradeWith(player)
    if openTrade() then return false end
    local m = memberNamed(player)
    return Compat.InitiateTrade(m and m.unit or player)
end

-- After a click on Give: with the winner within reach the trade opens at once, and their items go in.
function LootMaster:TradeAfterGive(player)
    if self.testMode or openTrade() or not player then return end
    for _, r in ipairs(self:HandoverRows()) do
        if r.t.player == player and r.state == "ready" then
            local m = memberNamed(player)
            if m and Compat.InTradeRange(m.unit) then self:TradeWith(player) end
            return
        end
    end
end

-- An undo or a change of holder while the item sits in the open trade: it has to come out by hand.
function LootMaster:WarnStillInTrade(player, link)
    local trade = openTrade()
    if not (trade and trade.partner and sameName(trade.partner, player)) then return end
    for _, l in ipairs(trade.links) do
        if sameItem(l, link) then
            GuildOS:Print(TAG .. string.format(L["%s is still in the open trade with %s: take it out."], link, trade.partner))
            return
        end
    end
end

-- Every WATCH_EVERY seconds while something waits: an item about to lose its trade time is said, once.
function LootMaster:WatchHandover()
    for _, r in ipairs(self:HandoverRows()) do
        if r.state == "ready" and r.secs and r.secs <= WARN_AT and not r.t.warned then
            r.t.warned = true
            GuildOS:Print(TAG .. string.format(L["%s can be traded for %d more min: hand it to %s."], r.t.link,
                math.max(1, math.floor(r.secs / 60)), r.t.player) .. " " .. self:HandoverHint())
            if PlaySound then pcall(PlaySound, 8959) end   -- the raid warning's sound
        end
    end
end

-- What to click or type to see the list.
function LootMaster:HandoverHint()
    return GuildOS:ChatLink("handover", L["Items to hand over"]) or L["/gos lm shows the items to hand over."]
end

----------------------------------------------------------------------
-- The game's events, and the list found again at login
----------------------------------------------------------------------
function LootMaster:StartHandover()
    self:LoadHandover()
    GuildOS:OnChatLink("handover", function() LootMaster:ShowHandover() end)
    local f = CreateFrame("Frame")
    for _, ev in ipairs({ "TRADE_SHOW", "TRADE_CLOSED", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_ACCEPT_UPDATE",
                          "UI_INFO_MESSAGE", "BAG_UPDATE_DELAYED" }) do
        Compat.RegisterEvent(f, ev, true)
    end
    f:SetScript("OnEvent", function(_, event, a, b)
        -- The end of a trade is heard even with the module just switched off: it is never left open behind.
        if event == "TRADE_CLOSED" then LootMaster:OnTradeClosed() return end
        if not LootMaster:IsModuleEnabled() then return end
        if event == "BAG_UPDATE_DELAYED" then LootMaster:RefreshHandover()
        elseif event == "UI_INFO_MESSAGE" then LootMaster:OnTradeMessage(a, b)
        elseif event == "TRADE_SHOW" then LootMaster:OnTradeShow()
        else LootMaster:SnapshotTrade() end
    end)
    self.handoverEvents = f
    if #self.pendingTrades == 0 then return end
    self:HandoverChanged()
    -- Said in the chat, never a window by itself: nobody clicked anything yet.
    Compat.After(8, function()
        local n = #LootMaster.pendingTrades
        if n > 0 then
            GuildOS:Print(TAG .. string.format(L["%d item(s) still to hand over."], n) .. " " .. LootMaster:HandoverHint())
        end
    end)
end

----------------------------------------------------------------------
-- The window
----------------------------------------------------------------------
local WIN_W, PAD, ROW_H, ICON = 460, 10, 44, 30
local BTN_W, BTN_H, OFF_W = 104, 26, 76
local MAX_ROWS = 7.5            -- before the list scrolls; the half line says there is more

local function newText(parent, size, col)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(fs, size)
    fs:SetTextColor(col.r, col.g, col.b)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function inked(c, s)
    return string.format("|cff%02x%02x%02x%s|r", math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5),
        math.floor(c.b * 255 + 0.5), s)
end

local function timeText(secs)
    local mins = math.floor(secs / 60)
    if mins >= 60 then return string.format(L["%dh %dmin left"], math.floor(mins / 60), mins % 60) end
    return string.format(L["%d min left"], math.max(1, mins))
end

local function tipOn(btn, say)
    btn:HookScript("OnEnter", function(self)
        local tip = say()
        if not tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    btn:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

function LootMaster:BuildHandover()
    local C, UI = GuildOS.Colors, GuildOS.UI
    local Kit = rawget(GuildOS, "Kit")
    local f = UI:CreatePanel(UIParent, "GuildOSHandover")
    f:SetSize(WIN_W, 200)
    UI:StylePopup(f)
    if Kit then
        Kit:Dress(f, L["Items to hand over"])
        f.top = Kit.HEADER_H + 8
    else
        UI:CreateTitle(f, L["Items to hand over"], 14):SetPoint("TOPLEFT", 12, -8)
        UI:CreateCloseButton(f):SetScript("OnClick", function() f:Hide() end)
        f.top = 34
    end
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    -- Where the loot master left it, kept.
    local function dropped()
        f:StopMovingOrSizing()
        local point, _, rel, x, y = f:GetPoint(1)
        local db = GuildOS.db and GuildOS.db.lootMaster
        if type(db) == "table" and point then
            db.handoverPos = { point, rel, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) }
        end
    end
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", dropped)
    if Kit then f.header:HookScript("OnDragStop", dropped) end
    local db = GuildOS.db and GuildOS.db.lootMaster
    local pos = type(db) == "table" and type(db.handoverPos) == "table" and db.handoverPos
    f:ClearAllPoints()
    if pos and type(pos[1]) == "string" and tonumber(pos[3]) and tonumber(pos[4]) then
        f:SetPoint(pos[1], UIParent, pos[2] or pos[1], tonumber(pos[3]), tonumber(pos[4]))
    else
        f:SetPoint("RIGHT", UIParent, "RIGHT", -40, 60)
    end
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "GuildOSHandover") end

    f.hint = newText(f, 12, C.textSoft)
    if f.hint.SetWordWrap then f.hint:SetWordWrap(true) end
    f.hint:SetPoint("TOPLEFT", PAD + 2, -f.top)
    f.hint:SetWidth(WIN_W - PAD * 2 - 4)
    f.scroll, f.child = UI:CreateScrollFrame(f, "GuildOSHandoverScroll")
    UI:BindScrollChildWidth(f.scroll, f.child)
    f.rows = {}

    -- Taking an item off the list by hand is asked about: the list is the only thing that remembers it.
    GuildOS.Dialogs = GuildOS.Dialogs or {}
    GuildOS.Dialogs["GUILDOS_HANDOVER_OFF"] = {
        text = L["Does %s already have %s? It leaves this list."],
        button1 = L["They have it"],
        button2 = L["Keep it"],
        OnAccept = function(_, t) LootMaster:HandedOver(t) end,
    }

    f:SetScript("OnHide", function(self)
        if self.ticker then self.ticker:Cancel(); self.ticker = nil end
    end)
    f:Hide()
    return f
end

function LootMaster:HandoverCall(t)
    return string.format(L["You won %s. Come to me and open a trade to get it."], t.link)
end

-- What a line's button does, by where its item and its winner are.
local ACTIONS = {
    trade = function(row) LootMaster:TradeWith(row.t.player) end,
    add = function(row)
        local trade = openTrade()
        if not trade then return end
        -- The client may keep the partner's name from addons: whoever clicks reads it on the game's own window.
        trade.partner = trade.partner or row.t.player
        LootMaster:FillTrade(row.t)
    end,
    call = function(row)
        local m = row.member
        local to = m and m.name .. (m.realm and "-" .. m.realm or "") or row.t.player
        if Compat.SendWhisper(LootMaster:HandoverCall(row.t), GuildOS:WhisperTarget(to)) then
            calledAt[row.t.player] = GetTime()
        end
        LootMaster:RefreshHandover()
    end,
}

local function handoverRow(f, i)
    if f.rows[i] then return f.rows[i] end
    local C, UI = GuildOS.Colors, GuildOS.UI
    local row = CreateFrame("Frame", nil, f.child)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
    row.icon = LootMaster:PopupItemButton(row, ICON)
    row.icon:SetPoint("LEFT", 2, 0)
    row.off = UI:CreateButton(row, L["Remove"], OFF_W, BTN_H)
    UI:SetButtonVariant(row.off, "ghost")
    row.off:SetPoint("RIGHT", 0, 0)
    row.off:SetScript("OnClick", function()
        if row.t then
            GuildOS:ShowDialog("GUILDOS_HANDOVER_OFF", row.t.player, tostring(row.t.link):match("%[(.-)%]") or row.t.link, row.t)
        end
    end)
    tipOn(row.off, function() return L["Take it off the list: they already have it."] end)
    row.go = UI:CreateButton(row, L["Trade"], BTN_W, BTN_H)
    row.go:SetPoint("RIGHT", row.off, "LEFT", -6, 0)
    row.go:SetScript("OnClick", function() if row.t and ACTIONS[row.act] then ACTIONS[row.act](row) end end)
    tipOn(row.go, function()
        if not row.t then return nil end
        if row.act == "call" then return L["Too far to trade. Whispers them:"] .. "\n" .. LootMaster:HandoverCall(row.t) end
        if row.act == "trade" then return L["Opens a trade with them, their items already in. You press Trade."] end
    end)
    row.done = newText(row, 12, C.ok)
    row.done:SetPoint("RIGHT", row.off, "LEFT", -10, 0)
    row.name = newText(row, 13, C.text)
    row.name:SetPoint("BOTTOMLEFT", row, "LEFT", ICON + 12, 1)
    row.name:SetPoint("RIGHT", row.go, "LEFT", -8, 0)
    row.who = newText(row, 12, C.textSoft)
    row.who:SetPoint("TOPLEFT", row, "LEFT", ICON + 12, -2)
    row.who:SetPoint("RIGHT", row.go, "LEFT", -8, 0)
    f.rows[i] = row
    return row
end

function LootMaster:RefreshHandover()
    local f = self.handoverFrame
    if not (f and f:IsShown()) then return end
    if #self.pendingTrades == 0 then f:Hide() return end
    local C, UI = GuildOS.Colors, GuildOS.UI
    local people, trade = group(), openTrade()
    local rows = self:HandoverRows()
    local theirs, inIt = 0, 0   -- the open trade's winner: their items on the list, and those already in
    for i, r in ipairs(rows) do
        local row, t = handoverRow(f, i), r.t
        row.t, row.member = t, (memberNamed(t.player, people))
        self:FillPopupItemButton(row.icon, t.link, t.itemId)
        row.name:SetText(tostring(t.link):match("%[(.-)%]") or t.link)
        local qr, qg, qb = self:PopupItemColor(t.link)
        local ink = self.OnDark({ r = qr, g = qg, b = qb })
        row.name:SetTextColor(ink.r, ink.g, ink.b)

        -- Who it goes to, then the one thing worth knowing now.
        local class = row.member and row.member.class
        local cc = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
        local note, noteInk
        if r.state == "missing" then note, noteInk = L["not in your bags"], C.danger
        elseif r.state == "over" then note, noteInk = L["trade time over"], C.danger
        elseif r.state == "busy" then note, noteInk = L["held by the game for a moment"], C.textSoft
        elseif r.secs then note, noteInk = timeText(r.secs), r.secs <= WARN_AT and C.danger or C.textSoft end
        row.who:SetText(inked(cc and self.OnDark(cc) or C.text, t.player)
            .. (note and inked(C.textSoft, " \194\183 ") .. inked(noteInk, note) or ""))

        if trade and trade.partner and sameName(trade.partner, t.player) then
            theirs, inIt = theirs + 1, inIt + (r.state == "in" and 1 or 0)
        end

        -- Its button: into the open trade, a trade, or a call to come.
        local act, label, can
        if r.state == "in" then
            act = nil
        elseif trade then
            act, label = "add", L["Put in trade"]
            can = trade.partner == nil or sameName(trade.partner, t.player)
        elseif row.member and Compat.InTradeRange(row.member.unit) == false then
            local waits = calledAt[t.player] and GetTime() - calledAt[t.player] < CALL_WAIT
            act, label, can = "call", waits and L["Called"] or L["Call them"], not waits
        else
            act, label, can = "trade", L["Trade"], true
        end
        can = can and (r.state == "ready" or (r.state == "busy" and r.spot ~= nil))
        row.act = act
        row.go:SetShown(act ~= nil)
        row.done:SetShown(act == nil)
        row.done:SetText("\226\156\147 " .. L["In the trade"])
        if act then
            row.go.label:SetText(label)
            UI:SetButtonVariant(row.go, can and act ~= "call" and "primary" or "secondary")
            if can then row.go:Enable() else row.go:Disable() end
        end
        row:Show()
    end
    for i = #rows + 1, #f.rows do
        f.rows[i].t = nil
        f.rows[i]:Hide()
    end
    -- What to do now; with a trade open, why the other lines wait.
    local hint = L["Open a trade with the winner: their items go in by themselves."]
    if trade and not trade.partner then hint = L["Put in the trade only what belongs to the person in it."]
    elseif trade and theirs == 0 then hint = string.format(L["Trade open with %s. Nothing on this list is theirs."], trade.partner)
    elseif trade and inIt < theirs then
        hint = string.format(L["Trade open with %s: %d of their items not in it yet."], trade.partner, theirs - inIt)
    elseif trade then
        hint = string.format(L["Trade open with %s: all their items are in. Check them and press Trade."], trade.partner)
    end
    f.hint:SetText(hint)
    if f.subText then f.subText:SetText(tostring(#rows)) end
    local top = f.top + math.max(16, math.ceil(f.hint:GetStringHeight() or 16)) + 8
    f.scroll:ClearAllPoints()
    f.scroll:SetPoint("TOPLEFT", PAD, -top)
    f.scroll:SetPoint("BOTTOMRIGHT", GuildOS.IS_LITE and -30 or -PAD, PAD)
    f.child:SetHeight(#rows * ROW_H)
    f:SetHeight(top + math.min(#rows, MAX_ROWS) * ROW_H + PAD)
end

-- Shows the list; false when there is nothing to hand over.
function LootMaster:ShowHandover()
    if #self.pendingTrades == 0 or not (GuildOS.UI and GuildOS.UI.CreatePanel) then return false end
    local f = self.handoverFrame or self:BuildHandover()
    self.handoverFrame = f
    f:Show()
    f.ticker = f.ticker or Compat.NewTicker(1, function() LootMaster:RefreshHandover() end)
    self:RefreshHandover()
    return true
end
