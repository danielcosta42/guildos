----------------------------------------------------------------------
-- Guild OS - Absences panel (guildos-web#1400; Officers' Room > Members > Absences)
-- Who declared an absence, running or to come: a member a row, from and until, who wrote it, and an
-- officer's "End now" behind a confirmation (it ends somebody's absence; the member's own client and
-- guildos.me learn it). Never the reason: that is read on guildos.me only. Visual layout only: the
-- list and the end are GuildOS.Absences' (Rule 10).
-- Also an officer's: the guild's "only once an officer approved it" switch with Approve and Decline on each
-- row while it is on, and one written down for a member who told an officer somewhere else.
----------------------------------------------------------------------
local UI = GuildOS.UI
local Kit = rawget(GuildOS, "Kit")
local C = Kit and Kit.PAPER or GuildOS.Colors
local L = GuildOS.L

local function classInk(class)
    if Kit then return Kit:ClassInk(class) end
    return GuildOS:GetClassColor(class)
end

GuildOS.Dialogs = GuildOS.Dialogs or {}
GuildOS.Dialogs["GUILDOS_ABSENCE_END"] = {
    text = L["End %s's absence now? They are kept out of removals no more, and they and guildos.me will see it ended."],
    button1 = L["End now"], button2 = CANCEL or L["Cancel"],
    OnAccept = function(self, data)
        local id = data or (self and self.data)
        local A = GuildOS.Absences
        if id and A and A:EndFor(id) then GuildOS:Print(L["Absence ended."]) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true, preferredIndex = 3,
}

-- The roster's line for a key: name, class and whether online, or nil.
local function rosterLine(key)
    local n = GuildOS.RosterCount and GuildOS.RosterCount() or 0
    for i = 1, n do
        local name, _, _, _, _, _, _, _, online, _, classFile = GuildOS.RosterInfo(i)
        if name and GuildOS:KeyOfRosterName(name) == key then
            return { name = name:match("^([^-]+)") or name, class = classFile, online = online }
        end
    end
    return nil
end

function GuildOS:BuildAbsencesSub(panel)
    local A = GuildOS.Absences
    if not A then return nil end
    local Forms = GuildOS.Forms
    local board = UI:CreateBoard(panel, { name = "GuildOSMgmtAbsencesBoard" })
    local card = board:Card(L["Absences"], { col = 1, fill = true, minH = 320 })
    card:Note(L["Members who said they will be away, on guildos.me, on Discord or here. While an absence runs they are out of Bulk actions' removals and demotions, the clean-up presets and Inactivity, and the raids they miss do not count against them. The reason is read on guildos.me."])
    local function officerSees() return GuildOS:IsOfficer() end
    local needCB = card:Check(L["An absence counts only once an officer approved it"],
        L["For the whole guild. Until then it keeps nobody out of a removal and excuses no raid. Those already declared are approved when you turn this on."], { shown = officerSees })
    needCB.checkbox.onChanged = function(cb, on)
        if not A:SetNeedsOk(on) then cb:SetChecked(A:NeedsOk()) end
    end
    -- One written down for a member (told on Discord, in a whisper): approved as it is written.
    card:Note(L["Add one for a member"], { gap = 10, shown = officerSees })
    local function field(label, w, hint)
        local box = UI:CreateInput(card, w, 24, { max = 48, placeholder = hint })
        local f = Forms:MakeField(card, label, box, { w = w })
        f.fw = w
        return box, f
    end
    local whoBox, whoF = field(L["Member"], 150)
    local fromBox, fromF = field(L["From"], 80, A:Hint())
    local toBox, toF = field(L["Until"], 80, A:Hint())
    local addBtn = UI:CreateButton(card, L["Add"], 80, 24)
    card:Inline({ whoF, fromF, toF, addBtn }, { shown = officerSees })
    local result = card:Status()
    local WHY = {
        officer = L["Officers only."], guild = L["You are not in a guild."],
        span = L["The end must be on or after the start, at most 60 days."],
        past = L["The start can be at most 7 days ago."], ahead = L["The start can be at most 60 days ahead."],
        overlap = L["They already have an absence on those days."],
    }
    addBtn:SetScript("OnClick", function()
        local mf, today = A:MonthFirst(), A.IsoDay(GetServerTime())
        local typed = strtrim(whoBox:GetText() or "")
        local key, shown
        if typed ~= "" then key, shown = GuildOS:RosterKey(typed) end
        if not key then return result:Fail(string.format(L["%s is not in the guild roster."], typed ~= "" and typed or "?")) end
        local from = A.ParseDate(fromBox:GetText(), mf, today)
        local to = from and A.ParseDate(toBox:GetText(), mf, from)
        if not to then return result:Fail(string.format(L["Type the dates like %s."], A:Hint())) end
        local a, why = A:DeclareFor(key, from, to)
        if not a then return result:Fail(WHY[why] or WHY.span) end
        for _, box in ipairs({ whoBox, fromBox, toBox }) do box:SetText(""); box:ClearFocus() end
        result:Ok(shown .. ": " .. string.format(L["Away from %s until %s."], A.DateText(from, mf), A.DateText(to, mf)))
    end)
    local status = card:Note("")
    local listHolder = card:Body(36 * 4, { gap = 10 })
    local empty = UI:CreateText(listHolder, "", 11, C.silver.r, C.silver.g, C.silver.b)
    empty:SetPoint("TOPLEFT", 0, -4)

    local function createRow(parent)
        local row = Forms:TodoRow(parent)
        row.finish = Forms:SmallButton(row.right, L["End now"])
        row.approve = Forms:SmallButton(row.right, L["Approve"])
        row.decline = Forms:SmallButton(row.right, L["Decline"])
        row.approve:SetScript("OnClick", function() if row.item then A:Approve(row.item.id, true) end end)
        row.decline:SetScript("OnClick", function() if row.item then A:Approve(row.item.id, false) end end)
        row:Right({ row.finish })
        row.finish:SetScript("OnClick", function()
            local a = row.item
            if not a then return end
            local dlg = GuildOS:ShowDialog("GUILDOS_ABSENCE_END", a.who, nil, a.id)
            if dlg then dlg.data = a.id end
        end)
        return row
    end
    local function fillRow(row, a)
        row.item = a
        local cr, cg, cb = classInk(a.class)
        if row.av then row.av:SetMember(a.who, a.class, not a.online) end
        row.title:SetText(a.who)
        row.title:SetTextColor(cr, cg, cb)
        local mf = A:MonthFirst()
        local when = a.running and string.format(L["Away until %s"], A.DateText(a.to, mf))
            or string.format(L["Away from %s until %s."], A.DateText(a.from, mf), A.DateText(a.to, mf))
        if a.by then when = when .. "  " .. string.format(L["by %s"], a.by) end
        if a.state == "waiting" then when = when .. "  \194\183  " .. L["waiting for an officer"]
        elseif a.state == "refused" then when = when .. "  \194\183  " .. L["not approved"]
        elseif a.okBy then when = when .. "  \194\183  " .. string.format(L["approved by %s"], a.okBy) end
        row.sub:SetText(when)
        -- The answers only while the guild asks for one, and never the one it already has.
        local officer = GuildOS:IsOfficer()
        local canApprove = officer and a.asks and a.state ~= "ok"
        local canDecline = officer and a.asks and a.state ~= "refused"
        row.approve:SetShown(canApprove)
        row.decline:SetShown(canDecline)
        row.finish:SetShown(not a.over)
        local right = a.over and {} or { row.finish }
        if canDecline then table.insert(right, 1, row.decline) end
        if canApprove then table.insert(right, 1, row.approve) end
        row:Right(right)
        if GuildOS:IsOfficer() then row.finish:Enable() else row.finish:Disable() end
    end
    local list = UI.MakeVirtualList(listHolder, "GuildOSMgmtAbsencesScroll", 36, createRow, fillRow)

    local function refresh()
        local now = GetServerTime()
        local data = {}
        for _, a in ipairs(A:Current(now)) do
            local line = rosterLine(a.key)
            data[#data + 1] = {
                id = a.id, key = a.key, from = a.from, to = a.to, by = a.by,
                who = (line and line.name) or (a.key:match("^([^-]+)") or a.key),
                class = line and line.class or "", online = line and line.online or false,
                running = A.Active(a, now), over = not A.CurrentOrNext(a, now), asks = A:NeedsOk(), state = A:StateOf(a), okBy = A:ApprovedBy(a),
            }
        end
        needCB.checkbox:SetChecked(A:NeedsOk())
        status:SetText(string.format(L["%d absence(s)"], #data))
        empty:SetText(#data == 0 and L["Nobody is away."] or "")
        list:SetData(data)
        board:Layout()
    end
    A.uiRefresh = function() if panel:IsVisible() then refresh() end end
    return refresh
end
