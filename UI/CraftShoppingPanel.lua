----------------------------------------------------------------------
-- Guild OS - The crafts' shopping list on screen (issue #766)
-- Three places: a card of the Crafts tab (what the orders need and what is missing), a panel beside the auction house
-- (one button buys the next material) and one beside a vendor (one button buys all he sells of the list). Visual
-- layer only: the list is GuildOS.CraftShopping, the auction house GuildOS.CraftAuction.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
local C  = GuildOS.Colors
local L  = GuildOS.L
local SP = UI.SP
local Compat = GuildOS.Compat

local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local WHITE8   = "Interface\\Buttons\\WHITE8x8"
local SCROLL_GUT = 14

local function Shop() return GuildOS.CraftShopping end
local function Auction() return GuildOS.CraftAuction end

-- Copper in full ("12g 40s 5c"): what a button says is what is paid. A part that is zero is left out.
local function money(copper)
    copper = math.max(0, math.ceil(tonumber(copper) or 0))
    local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    local out = {}
    if g > 0 then out[#out + 1] = g .. "g" end
    if s > 0 then out[#out + 1] = s .. "s" end
    if c > 0 or #out == 0 then out[#out + 1] = c .. "c" end
    return table.concat(out, " ")
end
UI.ShoppingMoney = money

-- An item as the client has it now; one still loading is asked for and `again` runs a moment later.
local function itemInfo(id, again)
    local name, _, quality = Compat.GetItemInfo(id)
    if not name and again then
        GuildOS:Coalesce("craftshopping.names", 1, again)
    end
    return name or ("item:" .. tostring(id)), quality or 1, Compat.ItemIcon(id) or QUESTION
end

local function itemRow(row, iconSize)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(iconSize, iconSize)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    UI:HoverItem(row, function(self) return self.itemID end)
end

local function shiftLink(id)
    if not (id and IsShiftKeyDown and IsShiftKeyDown() and HandleModifiedItemClick) then return false end
    local _, link = Compat.GetItemInfo(id)
    if link then HandleModifiedItemClick(link) end
    return true
end

----------------------------------------------------------------------
-- The card in the Crafts tab
----------------------------------------------------------------------
local CRAFT_H, MAT_H = 32, 38

function GuildOS:CreateShoppingCard(parent)
    local d = UI:CreateCard(parent, L["Shopping list"])
    d:EnableMouse(true)
    d:Hide()
    local back = UI:SetButtonVariant(UI:CreateButton(d, L["‹ Orders"], 80, SP.HIT), "chip")
    back:SetWidth(math.ceil(back.label:GetStringWidth() or 50) + 22)
    back:SetPoint("TOPRIGHT", -SP.PAD, -(SP.PAD - 3))
    d.title:SetPoint("RIGHT", back, "LEFT", -SP.CELL, 0)
    d.back = back

    local foot = UI:CreateText(d, "", SP.META, C.paperSoft.r, C.paperSoft.g, C.paperSoft.b)
    foot:SetPoint("BOTTOMLEFT", SP.PAD, SP.PAD)
    foot:SetPoint("BOTTOMRIGHT", -SP.PAD, SP.PAD)
    foot:SetJustifyH("LEFT")
    foot:SetWordWrap(true)
    d.foot = foot
    local rule = UI:CreateSeparator(d)
    rule:SetPoint("BOTTOMLEFT", foot, "TOPLEFT", 0, SP.FIELD_GAP)
    rule:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT", 0, SP.FIELD_GAP)

    local scroll, body = UI:CreateScrollFrame(d, nil)
    body.__paper = true
    scroll:SetPoint("TOPLEFT", SP.PAD, -SP.TOP)
    scroll:SetPoint("BOTTOMRIGHT", rule, "TOPRIGHT", 4, SP.TITLE_GAP)
    d.body = body

    local craftHead = UI:CreateHeaderText(body, L["For these crafts"], SP.META)
    local matHead = UI:CreateHeaderText(body, L["Materials"], SP.META)
    local empty = UI:CreateText(body, "", 12, C.paperSoft.r, C.paperSoft.g, C.paperSoft.b)
    empty:SetJustifyH("LEFT")
    empty:SetWordWrap(true)
    d.empty = empty

    d.crafts, d.mats = {}, {}
    local function craftRow(i)
        local r = d.crafts[i]
        if r then return r end
        r = CreateFrame("Frame", nil, body)
        r:SetHeight(CRAFT_H)
        r.box = UI:CreateCheckbox(r, "", SP.HIT)
        r.box:SetPoint("LEFT", 0, 0)
        r.box:SetWidth(SP.HIT)
        r.box.checkbox.onChanged = function(_, on) if r.key then Shop():SetOn(r.key, on and true or false) end end
        r.name = UI:CreateText(r, "", 12)
        r.name:SetPoint("TOPLEFT", SP.HIT + 4, -2)
        r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
        r.meta = UI:CreateText(r, "", SP.META, C.paperSoft.r, C.paperSoft.g, C.paperSoft.b)
        r.meta:SetPoint("TOPLEFT", SP.HIT + 4, -17)
        r.meta:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        r.meta:SetJustifyH("LEFT"); r.meta:SetWordWrap(false)
        r.drop = UI:SetButtonVariant(UI:CreateButton(r, L["Remove"], 50, SP.HIT), "ghost")
        r.drop:SetWidth(math.ceil(r.drop.label:GetStringWidth() or 40) + 4)
        r.drop:SetPoint("RIGHT", 0, 0)
        r.drop:SetScript("OnClick", function() if r.key then Shop():Remove(r.key) end end)
        UI:HoverItem(r, function(self) return self.itemID end)
        d.crafts[i] = r
        return r
    end
    local function matRow(i)
        local m = d.mats[i]
        if m then return m end
        m = CreateFrame("Button", nil, body)
        m:SetHeight(MAT_H)
        itemRow(m, 20)
        m.icon:SetPoint("TOPLEFT", 0, -4)
        m.name = UI:CreateText(m, "", 12)
        m.name:SetPoint("TOPLEFT", 28, -3)
        m.name:SetJustifyH("LEFT"); m.name:SetWordWrap(false)
        m.have = UI:CreateText(m, "", 12)
        GuildOS:ApplyFont(m.have, 12, "tableNum")
        m.have:SetPoint("TOPRIGHT", 0, -3)
        m.have:SetJustifyH("RIGHT")
        m.where = UI:CreateText(m, "", SP.META, C.paperSoft.r, C.paperSoft.g, C.paperSoft.b)
        m.where:SetPoint("TOPLEFT", 28, -19)
        m.where:SetPoint("RIGHT", m, "RIGHT", 0, 0)
        m.where:SetJustifyH("LEFT"); m.where:SetWordWrap(false)
        m:SetScript("OnClick", function(self) shiftLink(self.itemID) end)
        d.mats[i] = m
        return m
    end

    -- Where the rest of a material is: my bank, my mail, the guild bank (to look at, never counted), a vendor.
    local function whereText(m)
        local t = {}
        if m.bank > 0 then t[#t + 1] = string.format(L["%d in the bank"], m.bank) end
        if m.mail > 0 then t[#t + 1] = string.format(L["%d in the mail"], m.mail) end
        if m.missing > 0 then
            local B = GuildOS.GuildBank
            local ok, n = false, nil
            if B and B.CountOf and B.Available and B:Available()
                and not (GuildOS.SelfFound and GuildOS.SelfFound:Me()) then ok, n = pcall(B.CountOf, B, m.itemID) end
            n = ok and tonumber(n) or 0
            if n > 0 then t[#t + 1] = string.format(L["+%d in the guild bank"], n) end
            if m.vendor then t[#t + 1] = L["sold by vendors"] end
        end
        return table.concat(t, " · ")
    end

    function d:Paint()
        local S = Shop()
        if not S then return end
        local again = function() if d:IsVisible() then d:Paint() end end
        local bw = math.max(120, math.max(220, UI:LaidWidth(self)) - 2 * SP.PAD - SCROLL_GUT)
        body:SetWidth(bw)
        local crafts, mats = S:Crafts(), S:Materials()
        for _, r in ipairs(self.crafts) do r:Hide() end
        for _, m in ipairs(self.mats) do m:Hide() end
        craftHead:SetShown(#crafts > 0)
        matHead:SetShown(#mats > 0)
        empty:SetShown(#crafts == 0)
        if #crafts == 0 then
            empty:SetText(L["Nothing to buy. Order a craft and bring the materials, accept one with materials of your own, or add a recipe with \"+ Shopping list\" on its card."])
            empty:SetWidth(bw)
            empty:ClearAllPoints()
            empty:SetPoint("TOPLEFT", 0, 0)
            foot:SetText("")
            body:SetHeight(math.max(1, math.ceil(empty:GetStringHeight() or 48)))
            return
        end
        craftHead:ClearAllPoints()
        craftHead:SetPoint("TOPLEFT", 0, 0)
        local y = SP.TITLE_H + 2
        local ordered = {}
        for _, x in ipairs(crafts) do if x.order and x.item then ordered[x.item] = true end end
        for i, x in ipairs(crafts) do
            local r = craftRow(i)
            r.key, r.itemID = x.key, x.item
            r.box.checkbox:SetChecked(x.on)
            local name, q
            if x.item then name, q = itemInfo(x.item, again) else name, q = x.name or "?", 1 end
            r.name:SetText(name .. (x.n > 1 and (" × " .. x.n) or ""))
            r.name:SetTextColor(UI:InkFor("paper", "quality", q))
            local st
            if x.extra then st = x.item and ordered[x.item] and L["Added by you, on top of the order"] or L["Added by you"]
            elseif x.order.who == GuildOS.CraftOrders:MyKey() then
                st = x.order.cr and string.format(L["Your order · accepted by %s"], GuildOS.CraftOrders.NameOf(x.order.cr))
                    or L["Your order · nobody took it yet"]
            else
                st = string.format(L["You craft it for %s"], GuildOS.CraftOrders.NameOf(x.order.who))
            end
            if #x.needs == 0 then st = L["Its materials show once a crafter accepts."] end
            r.meta:SetText(st)
            r.drop:SetShown(x.extra ~= nil)
            r.name:SetWidth(math.max(40, bw - SP.HIT - 4 - (x.extra and (r.drop:GetWidth() + 6) or 0)))
            r:SetAlpha(x.on and 1 or 0.6)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetPoint("RIGHT", body, "RIGHT", 0, 0)
            r:Show()
            y = y + CRAFT_H + 2
        end
        if #mats > 0 then
            y = y + SP.FIELD_GAP
            matHead:ClearAllPoints()
            matHead:SetPoint("TOPLEFT", 0, -y)
            y = y + SP.TITLE_H + 2
        end
        local missing, vendors = 0, 0
        for i, m in ipairs(mats) do
            local r = matRow(i)
            r.itemID = m.itemID
            local name, q, icon = itemInfo(m.itemID, again)
            r.icon:SetTexture(icon)
            r.name:SetText(name)
            r.name:SetTextColor(UI:InkFor("paper", "quality", q))
            r.name:SetWidth(math.max(40, bw - 28 - 78))
            r.have:SetText(string.format("%d / %d", m.need - m.missing, m.need))
            local col = m.missing == 0 and UI.STATUS_INK.ok or UI.STATUS_INK.bad
            r.have:SetTextColor(col.r, col.g, col.b)
            local where = whereText(m)
            local h = where ~= "" and MAT_H or MAT_H - 12       -- one line when there is nothing to add
            r.where:SetText(where)
            r:SetHeight(h)
            if m.missing > 0 then
                if m.vendor then vendors = vendors + 1 else missing = missing + 1 end
            end
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetPoint("RIGHT", body, "RIGHT", 0, 0)
            r:Show()
            y = y + h
        end
        body:SetHeight(math.max(1, y))
        if #mats == 0 then foot:SetText("")
        elseif missing + vendors == 0 then foot:SetText(L["You have everything."])
        elseif not S:Enabled() then foot:SetText(L["The panels at the auction house and at vendors are off in Settings."])
        elseif missing > 0 and GuildOS.SelfFound and GuildOS.SelfFound:Me() then
            foot:SetText(L["You are Self-Found: gather or craft what is missing. What a vendor sells, one click buys."])
        elseif missing == 0 then foot:SetText(L["Talk to a trade goods vendor: one click buys what he sells of this list."])
        elseif vendors == 0 then foot:SetText(L["Open the auction house: this list shows beside it, with a button that buys the next material."])
        else foot:SetText(L["Open the auction house or talk to a vendor: this list shows beside it, with a button to buy."]) end
    end
    d:SetScript("OnSizeChanged", function(self) if self:IsShown() then self:Paint() end end)
    d:HookScript("OnShow", function(self) self:Paint() end)
    return d
end

----------------------------------------------------------------------
-- Beside the auction house
----------------------------------------------------------------------
local AH_W, AH_ROW, AH_ROWS, AH_HEAD, AH_FOOT = 300, 38, 8, 44, 150
local ahPanel

local function buildAuction(host)
    local p = UI:CreatePanel(host, "GuildOSShoppingAuction")
    p:SetWidth(AH_W)
    p:SetFrameLevel((host:GetFrameLevel() or 1) + 5)
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    UI:StylePopup(p)
    local title = UI:CreateTitle(p, L["Shopping list"], SP.TITLE)
    title:SetPoint("TOPLEFT", 12, -14)
    local close = UI:CreateCloseButton(p)
    close:SetPoint("TOPRIGHT", -10, -12)
    close:SetScript("OnClick", function() p.dismissed = true; p:Hide() end)
    p.close = close

    local scroll, body = UI:CreateScrollFrame(p, nil)
    scroll:SetPoint("TOPLEFT", 10, -AH_HEAD)
    scroll:SetPoint("BOTTOMRIGHT", -8, AH_FOOT)
    p.scroll, p.body = scroll, body
    p.rows = {}

    local rule = UI:CreateSeparator(p)
    rule:SetPoint("BOTTOMLEFT", 10, AH_FOOT - 6)
    rule:SetPoint("BOTTOMRIGHT", -10, AH_FOOT - 6)

    -- The foot: the material on the button and one's price, then the button; under it Skip and what all is left costs.
    p.what = UI:CreateText(p, "", 13)
    p.what:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 2, -8)
    p.what:SetPoint("TOPRIGHT", rule, "BOTTOMRIGHT", -2, -8)
    p.what:SetJustifyH("LEFT"); p.what:SetWordWrap(false)
    p.note = UI:CreateText(p, "", SP.META, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    p.note:SetPoint("TOPLEFT", p.what, "BOTTOMLEFT", 0, -3)
    p.note:SetPoint("TOPRIGHT", p.what, "BOTTOMRIGHT", 0, -3)
    p.note:SetJustifyH("LEFT"); p.note:SetJustifyV("TOP"); p.note:SetWordWrap(true)
    p.note:SetHeight(30)
    p.buy = UI:SetButtonVariant(UI:CreateButton(p, "", 100, 32), "primary")
    p.buy:SetPoint("BOTTOMLEFT", 12, 42)
    p.buy:SetPoint("BOTTOMRIGHT", -12, 42)
    p.buy:SetScript("OnClick", function() Auction():Buy() end)
    p.skip = UI:CreateButton(p, L["Skip"], 60, SP.HIT)
    p.skip:SetWidth(math.ceil(p.skip.label:GetStringWidth() or 30) + 24)
    p.skip:SetPoint("BOTTOMLEFT", 12, 10)
    p.skip:SetScript("OnClick", function() Auction():Skip() end)
    p.left = UI:CreateText(p, "", 12)
    GuildOS:ApplyFont(p.left, 12, "tableNum")
    p.left:SetPoint("RIGHT", p, "BOTTOMRIGHT", -14, 10 + SP.HIT / 2)
    p.left:SetPoint("LEFT", p.skip, "RIGHT", 8, 0)
    p.left:SetJustifyH("RIGHT"); p.left:SetWordWrap(false)
    return p
end

local function auctionRow(p, i)
    local r = p.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, p.body, "BackdropTemplate")
    r:SetHeight(AH_ROW - 2)
    r:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = UI:Edge(r) })
    itemRow(r, 22)
    r.icon:SetPoint("LEFT", 6, 0)
    r.name = UI:CreateText(r, "", 12)
    r.name:SetPoint("TOPLEFT", 34, -4)
    r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
    r.state = UI:CreateText(r, "", SP.META, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    r.state:SetPoint("TOPLEFT", 34, -19)
    r.state:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.state:SetJustifyH("LEFT"); r.state:SetWordWrap(false)
    r.n = UI:CreateText(r, "", 12)
    GuildOS:ApplyFont(r.n, 12, "tableNum")
    r.n:SetPoint("TOPRIGHT", -6, -4)
    r.n:SetJustifyH("RIGHT")
    r:SetScript("OnClick", function(self)
        if self.itemID and not shiftLink(self.itemID) and not self.bound then Auction():Pick(self.itemID) end
    end)
    p.rows[i] = r
    return r
end

local function paintAuction()
    local A, S = Auction(), Shop()
    local host = A and A.open and Compat.Auction.Window()
    if not (S and S:Enabled() and host) then
        if ahPanel then ahPanel:Hide() end
        return
    end
    local mats = {}
    for _, m in ipairs(S:Materials()) do if m.missing > 0 then mats[#mats + 1] = m end end
    if #mats == 0 and not (ahPanel and ahPanel:IsShown()) then return end
    if ahPanel and ahPanel.dismissed then return end
    if not ahPanel then ahPanel = buildAuction(host) end
    local p = ahPanel
    GuildOS.shoppingAuction = p
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", host, "TOPRIGHT", 6, 0)
    p:SetHeight(AH_HEAD + AH_FOOT + math.max(1, math.min(#mats, AH_ROWS)) * AH_ROW)
    A:Watch()
    local cur, offer = A:Current()
    local queued = {}
    for _, m in ipairs(A:Queue()) do queued[m.itemID] = true end
    local again = function() if p:IsVisible() then paintAuction() end end

    local bw = AH_W - 18 - SCROLL_GUT
    p.body:SetWidth(bw)
    p.body:SetHeight(math.max(1, #mats * AH_ROW))
    for i, m in ipairs(mats) do
        local r = auctionRow(p, i)
        local name, q, icon = itemInfo(m.itemID, again)
        local on = cur ~= nil and cur.itemID == m.itemID
        r.itemID = m.itemID
        r.bound = Compat.BindsOnPickup(m.itemID) and true or nil
        r.icon:SetTexture(icon)
        local qc = GuildOS.QualityColors and GuildOS.QualityColors[q] or C.text
        r.name:SetText(name)
        r.name:SetTextColor(qc.r, qc.g, qc.b)
        r.n:SetText("× " .. m.missing)
        r.n:SetTextColor(C.text.r, C.text.g, C.text.b)
        r.name:SetWidth(math.max(40, bw - 34 - 6 - 48))
        local f, o = A.finds[m.itemID], A:Offer(m.itemID, m.missing)
        local text
        if r.bound then text = L["Binds when picked up: nobody sells it."]
        elseif not queued[m.itemID] then text = A.skip[m.itemID] and L["Skipped · click to buy it"] or L["Sold by vendors · click to buy it here"]
        elseif o and o.row and o.n > 1 then text = string.format(L["%s for a stack of %d"], money(o.total), o.n)
        elseif o and o.row then text = money(o.total)
        elseif o then text = string.format(L["%s · %s each"], money(o.total), money(o.unit))
        elseif f and f.state == "none" then text = L["None on sale"]
        elseif f then text = L["No answer from the auction house."]
        else text = L["Looking up the price..."] end
        r.state:SetText(text)
        r:SetAlpha((queued[m.itemID] or on) and 1 or 0.7)
        r:SetBackdropColor(C.well.r, C.well.g, C.well.b, on and 1 or 0.5)
        local edge = on and C.gold2 or C.line
        r:SetBackdropBorderColor(edge.r, edge.g, edge.b, 1)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * AH_ROW)
        r:SetPoint("RIGHT", p.body, "RIGHT", 0, 0)
        r:Show()
    end
    for i = #mats + 1, #p.rows do p.rows[i]:Hide() end

    -- The foot
    local note, kind, label, on = A.note, A.noteKind, nil, false
    if A.pending then
        p.what:SetText(itemInfo(A.pending.id) .. " × " .. A.pending.n)
        label = L["Buying..."]
        note = nil
    elseif not cur then
        p.what:SetText(#mats == 0 and L["All bought."] or L["Nothing left to buy here."])
        if not note then
            note = #mats == 0 and L["It waits in your mail."] or L["What is left is skipped or sold by vendors."]
            kind = nil
        end
    else
        p.what:SetText(itemInfo(cur.itemID) .. " × " .. cur.missing)
        local f = A.finds[cur.itemID]
        if offer then
            label = string.format(L["Buy %d · %s"], offer.n, money(offer.total))
            if offer.total > Compat.Auction.Money() then
                note, kind = L["Not enough gold for this one."], "bad"
            else
                on = not A:Guarded()
                -- What this offer hides goes before the last purchase's good news.
                local free = not note or kind == "ok"
                if free and offer.steep then
                    note, kind = L["The last ones cost over three times the first: look at the total."], "warn"
                elseif free and offer.short and not offer.row then
                    note, kind = string.format(L["Only %d on sale."], offer.n), nil
                end
            end
        elseif f then
            label, on = L["Look again"], not A:Guarded()
            if not note then note, kind = f.state == "none" and L["None on sale"] or L["No answer from the auction house."], nil end
        elseif A.paused then
            label, on = L["Look up the price"], not A:Guarded()
        else
            label = L["Looking up the price..."]
        end
    end
    p.note:SetText(note or "")
    if kind then p.note:SetTextColor(UI:InkFor("wood", "status", kind))
    else p.note:SetTextColor(C.textSoft.r, C.textSoft.g, C.textSoft.b) end
    p.buy:SetShown(label ~= nil)
    if label then p.buy.label:SetText(label) end
    p.buy:SetEnabled(on)
    p.skip:SetShown(cur ~= nil and not A.pending)
    local total, whole = A:Total()
    p.left:SetText(total > 0 and string.format(whole and L["All that is left: %s"] or L["Left, so far: %s"], money(total)) or "")
    p:Show()
end

----------------------------------------------------------------------
-- Beside a vendor
----------------------------------------------------------------------
local VENDOR_W, VENDOR_LINES, VENDOR_LINE_H = 260, 10, 22
local vendorPanel

local function paintVendor()
    local S = Shop()
    local host = MerchantFrame
    local open = S and S.merchantOpen and S:Enabled() and host and host:IsShown()
    local plan, total = {}, 0
    if open then plan, total = S:MerchantPlan() end
    -- Closed by hand: the next vendor opens it again.
    if vendorPanel and not (S and S.merchantOpen) then vendorPanel.dismissed = nil end
    if #plan == 0 or (vendorPanel and vendorPanel.dismissed) then
        if vendorPanel then vendorPanel:Hide() end
        return
    end
    if not vendorPanel then
        local p = UI:CreatePanel(host, "GuildOSShoppingVendor")
        p:SetWidth(VENDOR_W)
        p:SetClampedToScreen(true)
        p:EnableMouse(true)
        UI:StylePopup(p)
        p.title = UI:CreateTitle(p, L["Shopping list"], SP.TITLE)
        p.title:SetPoint("TOPLEFT", 12, -14)
        local close = UI:CreateCloseButton(p)
        close:SetPoint("TOPRIGHT", -10, -12)
        close:SetScript("OnClick", function() p.dismissed = true; p:Hide() end)
        p.close = close
        p.lines = {}
        for i = 1, VENDOR_LINES do
            local r = CreateFrame("Frame", nil, p)
            r:SetHeight(VENDOR_LINE_H)
            r:SetPoint("TOPLEFT", 12, -40 - (i - 1) * VENDOR_LINE_H)
            r:SetPoint("RIGHT", p, "RIGHT", -12, 0)
            itemRow(r, 16)
            r.icon:SetPoint("LEFT", 0, 0)
            r.cost = UI:CreateText(r, "", 12)
            GuildOS:ApplyFont(r.cost, 12, "tableNum")
            r.cost:SetPoint("RIGHT", 0, 0)
            r.cost:SetJustifyH("RIGHT")
            r.name = UI:CreateText(r, "", 12)
            r.name:SetPoint("LEFT", 22, 0)
            r.name:SetPoint("RIGHT", r.cost, "LEFT", -6, 0)
            r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
            p.lines[i] = r
        end
        p.more = UI:CreateText(p, "", SP.META, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        p.more:SetJustifyH("LEFT")
        p.buy = UI:SetButtonVariant(UI:CreateButton(p, "", 100, 32), "primary")
        p.buy:SetPoint("BOTTOMLEFT", 12, 12)
        p.buy:SetPoint("BOTTOMRIGHT", -12, 12)
        p.buy:SetScript("OnClick", function() Shop():BuyFromMerchant() end)
        vendorPanel = p
        GuildOS.shoppingVendor = p
    end
    local p = vendorPanel
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", host, "TOPRIGHT", 6, 0)
    local again = function() if p:IsVisible() then paintVendor() end end
    for i, r in ipairs(p.lines) do
        local x = plan[i]
        r:SetShown(x ~= nil)
        if x then
            local name, q, icon = itemInfo(x.itemID, again)
            r.itemID = x.itemID
            r.icon:SetTexture(icon)
            r.name:SetText(name .. " × " .. x.n)
            local qc = GuildOS.QualityColors and GuildOS.QualityColors[q] or C.text
            r.name:SetTextColor(qc.r, qc.g, qc.b)
            r.cost:SetText(money(x.cost))
        end
    end
    local shown = math.min(#plan, VENDOR_LINES)
    local short, locked = total > Compat.Auction.Money(), S:MerchantLocked()
    local more = short and L["Not enough gold."] or #plan > shown and string.format(L["+%d more"], #plan - shown) or ""
    p.more:ClearAllPoints()
    p.more:SetPoint("TOPLEFT", 12, -44 - shown * VENDOR_LINE_H)
    p.more:SetText(more)
    if short then p.more:SetTextColor(UI:InkFor("wood", "status", "bad")) else p.more:SetTextColor(C.textSoft.r, C.textSoft.g, C.textSoft.b) end
    p.buy.label:SetText(locked and L["Buying..."] or string.format(L["Buy all · %s"], money(total)))
    p.buy:SetEnabled(not short and not locked)
    p:SetHeight(40 + shown * VENDOR_LINE_H + (more ~= "" and 20 or 4) + 32 + 20)
    p:Show()
end

----------------------------------------------------------------------
-- What repaints what
----------------------------------------------------------------------
local function wire()
    local S, A = Shop(), Auction()
    if not S then return end
    S.uiRefresh = function()
        GuildOS:SafeCall(paintAuction)
        GuildOS:SafeCall(paintVendor)
        local tab = GuildOS.craftsTab
        if tab and tab.PaintShopping then GuildOS:SafeCall(tab.PaintShopping) end
    end
    if A then
        A.uiRefresh = function()
            -- Closed: the next visit opens it again.
            if not A.open and ahPanel then ahPanel.dismissed = nil; ahPanel:Hide() end
            GuildOS:SafeCall(paintAuction)
        end
    end
end
wire()
