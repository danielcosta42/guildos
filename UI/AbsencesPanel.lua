----------------------------------------------------------------------
-- Guild OS - Absences panel (guildos-web#1400; Officers' Room > Members > Absences)
-- Who declared an absence, running or to come: a member a row, from and until, who wrote it, and an
-- officer's "End now" behind a confirmation (it ends somebody's absence; the member's own client and
-- guildos.me learn it). Never the reason: that is read on guildos.me only. Visual layout only: the
-- list and the end are GuildOS.Absences' (Rule 10).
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
    local status = card:Note("")
    local listHolder = card:Body(36 * 4, { gap = 10 })
    local empty = UI:CreateText(listHolder, "", 11, C.silver.r, C.silver.g, C.silver.b)
    empty:SetPoint("TOPLEFT", 0, -4)

    local function createRow(parent)
        local row = Forms:TodoRow(parent)
        row.finish = Forms:SmallButton(row.right, L["End now"])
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
        row.sub:SetText(a.by and (when .. "  " .. string.format(L["by %s"], a.by)) or when)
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
                running = A.Active(a, now),
            }
        end
        status:SetText(string.format(L["%d absence(s)"], #data))
        empty:SetText(#data == 0 and L["Nobody is away."] or "")
        list:SetData(data)
        board:Layout()
    end
    A.uiRefresh = function() if panel:IsVisible() then refresh() end end
    return refresh
end
