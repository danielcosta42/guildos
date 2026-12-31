----------------------------------------------------------------------
-- Guild OS - Wanted screen (issue #678, specs/wanted)
-- The Workshop's Wanted: what members ask guildmates for, any item. Post a want (item, how many, a note); see
-- every open want with how far it got and what is on the way; Send the ones you can help with (into the mail
-- being written, or the trade with its author). Drawn on a parchment card the bank's way (UI.CardKit, from
-- UI/GuildBankPanel.lua): labels above the fields, columns measured in the client's language. Visual layer
-- only: every change goes through GuildOS.Wanted.
----------------------------------------------------------------------
local UI = GuildOS.UI
local C  = GuildOS.Colors
local L  = GuildOS.L
local SP = UI.SP
local Forms = GuildOS.Forms

-- Cancelling a want that already got items, or has some on the way, asks first.
GuildOS.Dialogs = GuildOS.Dialogs or {}
GuildOS.Dialogs["GUILDOS_WANTED_CANCEL"] = {
    text = L["Cancel your want for %s? Guildmates already sent part of it."],
    button1 = L["Cancel want"], button2 = L["Keep it"], danger = true,
    OnAccept = function(self, data)
        local id = data or (self and self.data)
        if id and GuildOS.Wanted then GuildOS.Wanted:Cancel(id) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true, preferredIndex = 3,
}

local VIEWS = { { key = "all", label = "All" }, { key = "mine", label = "Mine" }, { key = "have", label = "I have it" } }

function GuildOS:CreateWantedPanel(container, _win)
    local K = UI.CardKit
    local W = GuildOS.Wanted
    local st = { view = "all", text = "" }
    local board = K.newBoard(container, "Wanted")
    local card = board:Card(L["Wanted"], { fill = true })
    K.blurb(card, L["Ask the guild for any item: crafted, farmed or bought. Guildmates send it by mail or trade, and your want goes down by itself as it arrives."],
        { shown = function() return st.barred == nil end })
    -- Self-Found (issue #788): why nothing is asked for here, in its place.
    local barNote = K.blurb(card, "", { shown = function() return st.barred ~= nil end })

    if not W then
        K.blurb(card, L["Wanted is switched off. Turn it on in Settings > Modules."], { gap = SP.SECTION })
        return container
    end

    -- The numbers.
    local top = K.kpiRow(card, { gap = SP.FIELD_GAP })
    local openChip = UI:CreateMetricChip(top, "—", L["Open wants"])
    local canChip = UI:CreateMetricChip(top, "—", L["You can help"])
    top.chips = { openChip, canChip }
    top.buttons = {}
    local draw

    -- Post a want: the item (it grows), how many, a note, and the button.
    local form = K.formRow(card, { gap = SP.SECTION })
    local item = form:Field(L["Item"], UI:CreateInput(form, 260, SP.FIELD, { placeholder = L["Shift-click an item, or type its name"], max = 255 }),
        { grow = 2 })
    K.acceptLinks(item)
    form.specs[1].min = math.min(K.ITEM_MAX, K.textW(item.placeholder) + 16)
    local qty = form:Field(L["Quantity"], UI:CreateInput(form, 72, SP.FIELD, { numeric = true, max = 5 }), { min = 72 })
    local noteBox = form:Field(L["Note"], UI:CreateInput(form, 140, SP.FIELD, { max = 80 }), { min = 140, grow = 1 })
    local post = Forms:Button(form, L["Post want"], "primary")
    form.buttons = { post }
    local function submit()
        local id = W.ParseItem(item:GetText())
        if not id then GuildOS:Print(L["That names no item. Shift-click one, or type its name."]); return end
        local w, why, added = W:Post(id, tonumber(qty:GetText()) or 1, noteBox:GetText())
        if not w then GuildOS:Print(why or L["The want could not be posted."]); return end
        item:SetText(""); qty:SetText(""); noteBox:SetText("")
        GuildOS:Print(added and string.format(L["Added to your want for %s: %d in all."], W.ItemText(w.item), w.n)
            or string.format(L["Your want for %s is posted to the guild."], W.ItemText(w.item)))
    end
    post:SetScript("OnClick", submit)
    if GuildOS.SelfFound then GuildOS.SelfFound:Gate(post) end
    qty:HookScript("OnEnterPressed", submit)

    -- The filter: a player's or an item's name.
    local filterRow = K.formRow(card, { gap = SP.SECTION })
    local search = filterRow:Field(L["Filter"], UI:CreateInput(filterRow, 260, SP.FIELD, { placeholder = L["A player or an item"], max = 60 }),
        { grow = 1, min = 160 })
    -- The views as pills beside it (UX review of #679): every filter on one line.
    local pills = {}
    for _, v in ipairs(VIEWS) do
        local p = Forms:Pill(filterRow, L[v.label], v.key == st.view)
        p:SetHeight(SP.FIELD)
        p.key = v.key
        p:SetScript("OnClick", function()
            st.view = v.key
            for _, q in ipairs(pills) do Forms:SetOn(q, q.key == st.view) end
            draw()
        end)
        pills[#pills + 1] = p
    end
    filterRow.buttons = pills
    search:HookScript("OnTextChanged", function(self)
        st.text = self:GetText() or ""
        if draw then draw() end
    end)

    -- A row's button, as wide as its widest label in this language.
    local probe = K.buttonFor(card, { L["Send"], L["Cancel"] }, nil, SP.HIT)
    local actW = math.ceil(probe:GetWidth())
    probe:Hide()
    local _, cols = K.tableHead(card, {
        { key = "who", head = L["Who"], grow = 1, min = 96 },
        { key = "item", head = L["Item"], grow = 3, min = 160, headX = K.ITEM_X },
        { key = "got", head = L["GOT / WANTED"], w = 64, justify = "RIGHT", samples = { "9999 / 9999" } },
        { key = "bar", head = L["Progress"], grow = 1, min = 70, drop = 2 },
        { key = "state", head = L["State"], w = 150, drop = 1 },
        { key = "act", w = actW },
    }, { gap = SP.SECTION })
    local by = cols.by

    local list = K.listBody(card, K.ROW_H + 8, function(row)
        row.who = UI:CreateText(row, "", 12)
        K.itemCell(row)
        row.note = UI:CreateText(row, "", SP.META, C.paperSoft.r, C.paperSoft.g, C.paperSoft.b)
        row.got = UI:CreateText(row, "", 11)
        GuildOS:ApplyFont(row.got, 11, "tableNum")
        row.bar = UI:CreateProgressBar(row, 120, 8)
        row.state = UI:CreateText(row, "", 11)
        row.act = K.buttonFor(row, { L["Send"], L["Cancel"] }, nil, SP.HIT)
        row.act:SetScript("OnClick", function()
            local w = row.data
            if not w then return end
            if w.who == W:MyKey() then
                if (w.got or 0) > 0 or W.OnTheWay(w) > 0 then
                    local dlg = GuildOS:ShowDialog("GUILDOS_WANTED_CANCEL", W.ItemText(w.item), nil, w.id)
                    if dlg then dlg.data = w.id end
                else
                    W:Cancel(w.id)
                end
                return
            end
            local how, n = W:Send(w.id)
            if how == "mail" then
                GuildOS:Print(string.format(L["%s x%d is in the mail to %s: click Send in the mailbox."], W.ItemText(w.item), n, W.NameOf(w.who)))
            elseif how == "trade" then
                GuildOS:Print(string.format(L["%s x%d is in the trade: accept it to send."], W.ItemText(w.item), n))
            elseif how == "opened" then
                GuildOS:Print(string.format(L["Trade opened with %s: click Send again to put the items in."], W.NameOf(w.who)))
            else
                GuildOS:Print(n or L["That want is no longer open."])
            end
        end)
        row:SetScript("OnEnter", function(self)
            self.hl:Show()
            local w = self.data
            if not w then return end
            K.showItemTooltip(self, w.item)
            if w.note then GameTooltip:AddLine(w.note, 1, 1, 1, true) end
            local credit = W.CreditText(w)
            if credit ~= "" then GameTooltip:AddLine(string.format(L["Received from: %s"], credit), 0.8, 0.8, 0.8, true) end
            GameTooltip:Show()
        end)
        row:SetScript("OnClick", function(self) if self.data and IsShiftKeyDown() then K.linkToChat(self.data.item) end end)
    end, function(row, w)
        if row.colsV ~= cols.v then
            row.colsV = cols.v
            K.putCell(row.who, row, by.who)
            K.putItem(row, by.item, 7)
            K.putCell(row.note, row, { x = by.item.x + K.ITEM_X, cw = by.item.cw - K.ITEM_X }, -8)
            K.putCell(row.got, row, by.got)
            row.bar:ClearAllPoints()
            if by.bar.on then
                row.bar:SetPoint("LEFT", row, "LEFT", by.bar.x, 0)
                row.bar:SetWidth(math.max(8, by.bar.cw))
            end
            if by.state.on then K.putCell(row.state, row, by.state) end
            row.act:ClearAllPoints()
            row.act:SetPoint("RIGHT", row, "LEFT", by.act.x + by.act.cw, 0)
        end
        local t = GetServerTime()
        local me = W:MyKey()
        local mine = w.who == me
        local open = W.IsOpen(w, t)
        local cc = K.classColor(W.NameOf(w.who), row)
        row.who:SetText(K.shortName(W.NameOf(w.who)))
        row.who:SetTextColor(cc.r, cc.g, cc.b)
        K.paintItem(row, w.item)
        row.note:SetText(w.note or GuildOS:TimeAgo(w.ts))
        row.got:SetText(string.format("%d / %d", w.got, w.n))
        row.bar:SetShown(by.bar.on)
        row.bar:SetProgress(w.n > 0 and w.got / w.n or 0)
        -- The state in words, never in colour alone.
        local text, col
        local s = W.StateOf(w, t)
        if s == "done" then
            text, col = L["filled"], K.INK_OK
        elseif s == "cancelled" then
            text, col = L["cancelled"], C.paperSoft
        elseif s == "expired" then
            text, col = L["expired"], C.paperSoft
        else
            local way = W.OnTheWay(w, t)
            text = string.format(L["%d left"], W.Left(w))
            if way > 0 then text = text .. " · " .. string.format(L["%d on the way"], way) end
            if not mine then
                local have = W:Carried(w.item)
                if have > 0 then text = text .. " · " .. string.format(L["you have %d"], have) end
            end
            col = C.paperInk
        end
        row.state:SetText(text)
        row.state:SetTextColor(col.r, col.g, col.b)
        row.state:SetShown(by.state.on)
        row.act.label:SetText(mine and L["Cancel"] or L["Send"])
        row.act:SetShown(open and (mine or W:Carried(w.item) > 0))
    end, "W")
    cols.onLayout = function() list:Update() end

    draw = function()
        local barred = GuildOS.SelfFound and GuildOS.SelfFound:MyBar()
        local layout = barred ~= st.barred
        st.barred = barred
        if layout then barNote:SetText(barred or "") end
        local rows = W:Rows(st.view, st.text)
        local open, can = W:Counts()
        openChip:SetValue(tostring(open))
        canChip:SetValue(tostring(can))
        list:SetData(rows)
        local empty
        if #rows == 0 then
            if st.text ~= "" then empty = L["No want matches that filter."]
            elseif barred and st.view ~= "have" then empty = L["Nothing here yet."]
            elseif st.view == "mine" then empty = L["You want nothing yet. Post an item above: the whole guild sees it."]
            elseif st.view == "have" then empty = L["Nobody wants anything you carry right now."]
            else empty = L["Nobody wants anything yet. Post an item above: the whole guild sees it."] end
        end
        list:ShowEmpty(empty)
        for _, c in ipairs(top.chips) do if K.fitChip(c) then layout = true end end
        if layout then board:Layout() end
    end

    W.uiRefresh = function()
        if not container:IsVisible() then return end
        GuildOS:Coalesce("wanted.ui", 0.3, function() GuildOS:SafeCall(draw) end)
    end
    -- The bags and the mailbox change what can be sent: the Send buttons follow.
    W.uiEvent = function(event)
        if event == "BAG_UPDATE_DELAYED" or event == "MAIL_SHOW" or event == "MAIL_CLOSED" or event == "TRADE_SHOW" then
            W.uiRefresh()
        end
    end
    container:HookScript("OnShow", function() GuildOS:SafeCall(draw) end)
    container.Prefill = function(id)
        item:SetText(GuildOS.GuildBank and GuildOS.GuildBank:LinkOf(id) or tostring(id))
        qty:SetFocus()
    end
    GuildOS.wantedPanel = container
    GuildOS:SafeCall(draw)
    return container
end

-- Open the Wanted screen (/gos want with no item), the item field filled when one is given.
function GuildOS:ShowWanted(itemId)
    if not UI:OpenWindow("wanted") then return false end
    local f = GuildOS.wantedPanel
    if itemId and f and f.Prefill then f.Prefill(itemId) end
    return true
end
