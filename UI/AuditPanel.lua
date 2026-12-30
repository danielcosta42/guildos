----------------------------------------------------------------------
-- Guild OS - Audit Panel (guild readiness)
-- "Auditoria" tab with sub-tabs: Attunement progression grid and the
-- guild-wide enchant audit. Visual layout only — data comes from
-- GuildOS.AttunementTracker and GuildOS.GearAudit (Rule 3 / Rule 10).
----------------------------------------------------------------------
local C_Timer = GuildOS.Timer or C_Timer   -- timed by /gos debug spikes (Core/Core.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local C = GuildOS.Colors
local L = GuildOS.L
local WHITE = "Interface\\Buttons\\WHITE8x8"

-- The Raids room's Audit (the mockup's raides-prontidao): one parchment card, its sub-tabs as pills, the
-- tables on the paper. The paper's shades of a state, and a class's colour as the paper prints it.
local function paperClass(class)
    return GuildOS.UI:InkFor("paper", "class", class)   -- the paper's class inks (UI/Helpers.lua, #449)
end
-- The wood's colours as the paper prints them: the ink, the soft ink, a state's deeper shade; anything
-- else light (a school's colour) darkened to read on the parchment.
local function onPaper(r, g, b)
    return GuildOS.UI.PaperRGB(r, g, b)   -- the one mapping of the paper's inks (UI/Helpers.lua, #449)
end
-- The shared components, with every text drawn on the paper taking the paper's shade of its colour.
local UI = setmetatable({
    CreateText = function(self, parent, text, size, r, g, b)
        if r and GuildOS.UI.OnPaper and GuildOS.UI:OnPaper(parent) then r, g, b = onPaper(r, g, b) end
        return GuildOS.UI.CreateText(self, parent, text, size, r, g, b)
    end,
}, { __index = function(_, k) return GuildOS.UI[k] end })

local SUBTABS = {
    { key = "ready",   label = L["Readiness"] },
    { key = "attune",  label = L["Attunements"], tbc = true },  -- TBC content (ADR-0014)
    { key = "resist",  label = L["Resistances"], tbc = true },  -- targets are TBC fights
    { key = "enchant", label = L["Enchants"] },
    { key = "sync",    label = L["Sync"] },
}

local ROW_H = 24
local NAME_W = 170
local COL_W = 92
-- The screen's margins (#371): flush with the sub-tab bar's left edge, GAP under it, the content ending
-- GAP short of the right edge. A scroll child stops UI.SCROLL_GUTTER short of its frame, so a scroll
-- frame's right edge sits SCROLL_R from the panel's.
local GAP = UI.GAP
local SCROLL_R = UI.SCROLL_GUTTER - UI.GAP
local HEAD_ABOVE = 20   -- room over a later section title for its rule (UI:CreateSectionTitle)
local HEAD_H = 26       -- a section title's line and the space under it
local LINE_H = 16       -- a line of secondary text

-- A status word in its status colour, from the palette's tokens (#371: they were hex codes).
-- Every screen here is on the paper: the state's shade as the paper prints it.
local function tint(text, col)
    local r, g, b = onPaper(col.r, col.g, col.b)
    return GuildOS:ColorText(text, r, g, b)
end
local DASH = "\226\128\147"   -- en dash: no data

-- Ready-check icons render reliably inside FontStrings (no font-glyph risk).
local ICON_DONE = "|TInterface\\RAIDFRAME\\ReadyCheck-Ready:14:14|t"
local ICON_NONE = "|TInterface\\RAIDFRAME\\ReadyCheck-NotReady:14:14|t"

----------------------------------------------------------------------
-- Shared builders
----------------------------------------------------------------------
-- The shared scroll frame (#371), anchored here: its child keeps the frame's width less the gutter,
-- so it ends GAP short of the panel's right edge with the scroll bar past it.
local function MakeScrollList(panel, name, topInset)
    local scroll, content = UI:CreateScrollFrame(panel, name)
    scroll:SetPoint("TOPLEFT", 0, -(topInset or 0))
    scroll:SetPoint("BOTTOMRIGHT", SCROLL_R, 0)
    UI:BindScrollChildWidth(scroll, content)
    return scroll, content
end

-- A row hung by both top corners: a width read at refresh time is 0 on a hidden tab (#371).
-- A 1px line of the paper's under it, as the mockup's tables. Rows are kept on the content and handed out
-- again in order (#449): a refresh draws over the last one's frames instead of leaving them under it.
local function MakeRow(content, yOff)
    content.__rows = content.__rows or {}
    content.__nRows = (content.__nRows or 0) + 1
    local row = content.__rows[content.__nRows]
    if not row then
        row = CreateFrame("Frame", nil, content)
        row:SetHeight(ROW_H)
        local rule = row:CreateTexture(nil, "BACKGROUND")
        rule:SetTexture(WHITE)
        rule:SetHeight(1)
        rule:SetPoint("TOPLEFT", 0, -ROW_H - 1)
        rule:SetPoint("TOPRIGHT", 0, -ROW_H - 1)
        rule:SetVertexColor(C.paperLine.r, C.paperLine.g, C.paperLine.b, 1)
        row.cells = {}
        content.__rows[content.__nRows] = row
    end
    for _, cell in pairs(row.cells) do cell:Hide() end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -yOff)
    row:SetPoint("TOPRIGHT", 0, -yOff)
    row:Show()
    return row
end

-- A row's (or a header's) text `key`: made the first time, set again on every refresh after. Unanchored.
local function Cell(owner, key, text, size, r, g, b)
    owner.cells = owner.cells or {}
    local fs = owner.cells[key]
    if not fs then
        fs = UI:CreateText(owner, "", size, r, g, b)
        owner.cells[key] = fs
    elseif r then
        if GuildOS.UI.OnPaper and GuildOS.UI:OnPaper(owner) then r, g, b = onPaper(r, g, b) end
        fs:SetTextColor(r, g, b)
    end
    fs:ClearAllPoints()
    fs:SetText(text or "")
    fs:Show()
    return fs
end

-- A row's status badge `key`, kept like its texts.
local function Badge(row, key, text, color)
    local b = row.cells[key]
    if b then b:SetText(text, color) else b = UI:CreateBadge(row, text, color); row.cells[key] = b end
    b:ClearAllPoints()
    b:Show()
    return b
end

-- A line drawn straight on the content (an empty list's message, the sync's lines): the content's next one.
local function Line(content, text, size, r, g, b)
    content.__nLines = (content.__nLines or 0) + 1
    return Cell(content, "line" .. content.__nLines, text, size, r, g, b)
end

-- What a refresh drew goes before the next one: the rows, and the lines and titles drawn straight on
-- the content; the next refresh takes them again from the first.
local function ClearContent(content)
    content.__nRows, content.__nLines, content.__nTitles = 0, 0, 0
    for _, child in pairs({ content:GetChildren() }) do child:Hide() end
    for _, region in pairs({ content:GetRegions() }) do region:Hide() end
end

-- A table's header row: the shared one, no fill and a 1px rule under it (#371).
local function MakeHeader(panel, top, height)
    local header = UI:CreateTableHeader(panel, height)
    header:SetPoint("TOPLEFT", 0, -top)
    header:SetPoint("TOPRIGHT", -GAP, -top)
    return header
end

-- A section title on a list (#371): the list's first has no rule; a later one leaves HEAD_ABOVE over
-- itself for it. Returns the y under it.
local function SectionTitle(content, text, yOff)
    local first = yOff == 0
    if not first then yOff = yOff + HEAD_ABOVE end
    content.__titles = content.__titles or {}
    content.__nTitles = (content.__nTitles or 0) + 1
    local t = content.__titles[content.__nTitles]
    if not t then
        t = UI:CreateSectionTitle(content, "", false)
        content.__titles[content.__nTitles] = t
    end
    GuildOS:SetTitleText(t, text)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", 0, -yOff)
    t:Show()
    if t.rule then t.rule:SetShown(not first) end
    return yOff + HEAD_H
end

----------------------------------------------------------------------
-- READINESS sub-panel — "is the raid ready?" one-screen rollup
-- Aggregates attunement + enchants + iLvl + (in-raid) consumables.
----------------------------------------------------------------------
local function BuildReadySub(panel)
    panel.targetIdx = 0   -- 0 = all raids; 1..N = a specific attunement raid
    -- The attunement target is TBC's (ADR-0014) and the consumables column the checker's, on
    -- Anniversary and retail (issue #187): where the game has neither, there is nothing to cycle
    -- through or to count (issue #184).
    local hasAttune, hasCons = GuildOS.AttunementTracker ~= nil, GuildOS.ConsumableChecker ~= nil
    -- WoW: Forever has no attunements: its column is the level, the door to a raid (issue #207).
    local forever = not GuildOS.Client.isAnniversary and not GuildOS.Client.isRetail
    panel.statusIdx = 0   -- 0 = every status; 1..N = one of them (issue #220)
    local STATUSES = { { "ready", L["ready"] }, { "warn", L["check"] }, { "notready", L["not ready"] } }

    -- The counts on a line of the soft ink; under it the actions and the filters, small buttons in a row.
    local summary = UI:CreateText(panel, "", 12, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    summary:SetPoint("TOPLEFT", 0, 0)
    summary:SetPoint("TOPRIGHT", 0, 0)

    -- /gos specs: the group's talent specs, read now (#142).
    local specsBtn = UI:CreateButton(panel, L["Scan group talents"], 150, 20)
    specsBtn:SetPoint("TOPLEFT", 0, -20)
    local targetBtn
    if hasAttune then
        targetBtn = UI:CreateButton(panel, L["Target: All raids"], 160, 20)
    end
    specsBtn:SetScript("OnClick", function()
        if GuildOS.SpecChecker then GuildOS.SpecChecker:ScanGroup() end
    end)
    -- /gos cons: the raid's consumables, read now, with the announce (on retail the Raid HUD that
    -- holds the other way in does not exist; issue #187).
    local last = specsBtn
    if hasCons then
        local consBtn = UI:CreateButton(panel, L["Check Consumables"], 150, 20)
        consBtn:SetPoint("LEFT", last, "RIGHT", 6, 0)
        consBtn:SetScript("OnClick", function() GuildOS:ShowConsumablePopup() end)
        last = consBtn
    end
    if targetBtn then
        targetBtn:SetPoint("LEFT", last, "RIGHT", 6, 0)
        last = targetBtn
    end
    -- Forever's filters: a core and a status, each cycled like the target above (issue #220).
    local coreBtn, statusBtn
    if forever then
        coreBtn = UI:CreateButton(panel, L["Core: All"], 110, 20)
        coreBtn:SetPoint("LEFT", last, "RIGHT", 6, 0)
        statusBtn = UI:CreateButton(panel, L["Status: All"], 110, 20)
        statusBtn:SetPoint("LEFT", coreBtn, "RIGHT", 6, 0)
    end
    summary:SetWordWrap(false)
    summary:SetJustifyH("LEFT")

    -- One slot per column: the level and the attunements once shared x 310, both shown on Forever, and drew
    -- over each other. Name takes what is left, then Status, then fixed slots laid from the right edge. A number
    -- sits right in its slot, a word left, and the header takes its column's slot and alignment. The
    -- level is the Status pill's ("Level 59"), so it has no column of its own. A column whose every row is
    -- unknown is hidden on that refresh; "—" only says unknown.
    local EMDASH = "\226\128\148"
    local STATUS_W, COL_GAP, EDGE = 100, 10, 8
    local COLUMNS = {
        -- A 60 with no addon data is ready by level only, said where its item level would be (#207).
        { key = "ilvl", label = L["iLvl"], w = 64, num = true, value = function(r)
            if r.levelOnly then return L["level only"], C.textSoft end
            if (r.ilvl or 0) > 0 then return tostring(r.ilvl), C.textSoft end
        end },
        -- The GuildOS Score (issue #756): said, never a reason to be ready or not.
        { key = "score", label = "Score", w = 48, num = true, value = function(r)
            if not GuildOS.GearScore then return nil end
            local said = GuildOS.GearScore:Kept(GuildOS.db.members[r.key], r.class, r.level)
            return said and tostring(said.score) or nil, C.textSoft
        end },
        { key = "ench", label = L["Enchants"], w = 80, before = GuildOS.GearScore and 12 or 0, value = function(r)
            if not r.hasGear then return nil end
            if (r.missEnch or 0) > 0 then return string.format(L["%d missing"], r.missEnch), C.danger end
            return "OK", C.ok
        end },
    }
    if hasAttune then COLUMNS[#COLUMNS + 1] = { key = "attune", label = L["Attune"], w = 84, num = true, value = function(r)
        if (r.attTotal or 0) <= 0 then return nil end
        -- In progress reads as warn: gold is not a status (#371).
        local col = (r.attDone == r.attTotal) and C.ok or C.warn
        if r.targetOk == false then col = C.danger elseif r.targetOk == true then col = C.ok end
        return r.attDone .. "/" .. r.attTotal, col
    end } end
    if hasCons then COLUMNS[#COLUMNS + 1] = { key = "cons", label = L["Consumables"], w = 100, value = function(r)
        if r.missCons == nil then return nil end
        if r.missCons > 0 then return string.format(L["%d missing"], r.missCons), C.danger end
        return "OK", C.ok
    end } end
    if forever then
        -- The seat in the chosen core, or the first, with how many more.
        local function seatOf(r)
            local seats = r.seats or {}
            local seat = seats[1]
            for _, s in ipairs(seats) do
                if s.core == panel.coreName then seat = s end
            end
            return seat, seats
        end
        COLUMNS[#COLUMNS + 1] = { key = "core", label = L["Core"], w = 104, value = function(r)
            local seat, seats = seatOf(r)
            if not seat then return nil end
            local more = (#seats > 1 and not panel.coreName) and (" +" .. (#seats - 1)) or ""
            return seat.core .. more, C.textSoft
        end }
        COLUMNS[#COLUMNS + 1] = { key = "role", label = L["Role"], w = 72, value = function(r)
            local seat = seatOf(r)
            local roleName = seat and GuildOS.CoreManager.ROLE_LABELS[seat.role]
            if not roleName then return nil end
            return roleName, seat.main and C.textSoft or C.label
        end }
    end

    local header = MakeHeader(panel, 48)
    header.slots = {}
    local function hcell(key, txt)
        local fs = header.slots[key]
        if not fs then
            fs = UI:CreateHeaderText(header, txt, 11)
            fs:SetWordWrap(false)
            header.slots[key] = fs
        end
        fs:ClearAllPoints()
        fs:Show()
        return fs
    end
    -- A fixed slot `right` px from `owner`'s right edge: the text cut to the slot, aligned as its column.
    local function slot(fs, owner, col)
        fs:SetPoint("RIGHT", owner, "RIGHT", -col.right, 0)
        fs:SetWidth(col.w)
        fs:SetWordWrap(false)
        fs:SetJustifyH(col.num and "RIGHT" or "LEFT")
    end
    -- The columns this refresh shows, each with its slot's right offset; and the Status and Name edges.
    local function layoutColumns(rows)
        local shown = {}
        for _, col in ipairs(COLUMNS) do
            for _, r in ipairs(rows) do
                if col.value(r) ~= nil then shown[#shown + 1] = col; break end
            end
        end
        local right = EDGE
        for i = #shown, 1, -1 do
            shown[i].right = right
            right = right + shown[i].w + COL_GAP + (shown[i].before or 0)   -- two numbers side by side read as one
        end
        local statusLeft = right + STATUS_W      -- the Status slot's left edge, from the right
        return shown, statusLeft, statusLeft + COL_GAP
    end
    local function drawHeader(shown, statusLeft, nameRight)
        for _, fs in pairs(header.slots) do fs:Hide() end
        local m = hcell("name", L["Member"])
        m:SetPoint("LEFT", 8, 0)
        m:SetPoint("RIGHT", header, "RIGHT", -nameRight, 0)
        m:SetJustifyH("LEFT")
        local s = hcell("status", L["Status"])
        s:SetPoint("LEFT", header, "RIGHT", -statusLeft, 0)
        s:SetWidth(STATUS_W)
        s:SetJustifyH("LEFT")
        for _, col in ipairs(shown) do slot(hcell(col.key, col.label), header, col) end
    end

    -- A name cut to its slot is read whole in the tooltip.
    local function nameTipOnEnter(self)
        local fs = self.cells and self.cells.nameFS
        if not (fs and GameTooltip and self.fullName) then return end
        local cut
        if fs.IsTruncated then cut = fs:IsTruncated()
        else cut = (fs:GetStringWidth() or 0) > (fs:GetWidth() or 0) + 0.5 end
        if not cut then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.fullName, 1, 1, 1)
        GameTooltip:Show()
    end
    local function nameTipOnLeave()
        if GameTooltip then GameTooltip:Hide() end
    end

    local foot = UI:CreateText(panel, "", 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    foot:SetPoint("BOTTOMLEFT", 0, 2)
    foot:SetJustifyH("LEFT")

    local listHolder = CreateFrame("Frame", nil, panel)
    listHolder:SetPoint("TOPLEFT", 0, -70)
    listHolder:SetPoint("BOTTOMRIGHT", 0, 0)
    local _, content = MakeScrollList(listHolder, "GuildOSAuditReadyScroll")

    local function refresh()
        ClearContent(content)

        local GS = GuildOS.GearScore
        local targets = GuildOS.Readiness:GetTargets()
        local target = (panel.targetIdx > 0) and targets[panel.targetIdx] or nil
        local targetShort = target and target.short or nil
        if targetBtn then targetBtn.label:SetText(target and (L["Target: "] .. target.short) or L["Target: All raids"]) end

        local rows = GuildOS.Readiness:GetReport(targetShort)
        local c = GuildOS.Readiness:Summarize(rows)
        summary:SetText(string.format(L["%d ready · %d need attention · %d not ready"],
            c.ready, c.warn, c.notready))

        if forever then
            local names = GuildOS.CoreManager and GuildOS.CoreManager:GetSortedNames() or {}
            if panel.coreIdx > #names then panel.coreIdx = 0 end
            panel.coreName = names[panel.coreIdx]
            local status = STATUSES[panel.statusIdx]
            coreBtn.label:SetText(panel.coreName and (L["Core: "] .. panel.coreName) or L["Core: All"])
            statusBtn.label:SetText(status and (L["Status: "] .. status[2]) or L["Status: All"])

            GuildOS.Readiness:WithSeats(rows)
            -- The footer reads the whole guild: a status filter hides rows, not what a core has.
            local lines = {}
            for _, x in ipairs(GuildOS.Readiness:Compositions(rows, panel.coreName)) do
                lines[#lines + 1] = string.format(L["%s: tanks %d/%d  |  healers %d/%d  |  dps %d/%d"],
                    x.core, x.tanks, x.wantTanks, x.healers, x.wantHealers, x.dps, x.wantDps)
            end
            foot:SetText(table.concat(lines, "\n"))
            listHolder:SetPoint("BOTTOMRIGHT", 0, #lines > 0 and #lines * 14 + 6 or 0)
            rows = GuildOS.Readiness.Filtered(rows, panel.coreName, status and status[1] or nil)
        end

        -- Scores nobody asked for yet are worked out a few at a time, then the list is drawn again.
        if GS then
            local cold = {}
            for _, r in ipairs(rows) do
                local member = GuildOS.db.members[r.key]
                if not select(2, GS:Kept(member, r.class, r.level)) then cold[#cold + 1] = { member, r.class, r.level } end
            end
            if #cold > 0 then GS:Warm(cold, function() if panel:IsVisible() then panel.redraw() end end) end
        end

        local shown, statusLeft, nameRight = layoutColumns(rows)
        drawHeader(shown, statusLeft, nameRight)

        local yOff = 0
        for _, r in ipairs(rows) do
            local row = MakeRow(content, yOff)
            local cr, cg, cb = paperClass(r.class)
            local nameFS = Cell(row, "nameFS", r.name, 12, cr, cg, cb)
            GuildOS:ApplyFont(nameFS, 12, "button")
            nameFS:SetPoint("LEFT", 8, 0)
            nameFS:SetPoint("RIGHT", row, "RIGHT", -nameRight, 0)
            nameFS:SetWordWrap(false)
            nameFS:SetJustifyH("LEFT")
            if r.status == "nodata" then nameFS:SetTextColor(C.labelDim.r, C.labelDim.g, C.labelDim.b) end
            row.fullName = r.name
            if not row.nameTip then
                row.nameTip = true
                row:EnableMouse(true)
                row:SetScript("OnEnter", nameTipOnEnter)
                row:SetScript("OnLeave", nameTipOnLeave)
            end

            -- The status as the mockup's badge: green ready, amber to check, red not ready.
            local badge
            if r.status == "ready" then
                badge = Badge(row, "badge", L["ready"], C.ok)
            elseif r.status == "notready" and r.reason == "level" then
                badge = Badge(row, "badge", L["Level"] .. " " .. (r.level or 0), C.danger)
            elseif r.status == "notready" then
                badge = Badge(row, "badge", L["not attuned"], C.danger)
            elseif r.status == "warn" then
                badge = Badge(row, "badge", L["check"], C.warn)
            end
            if badge then
                badge:SetPoint("LEFT", row, "RIGHT", -statusLeft, 0)
            else
                Cell(row, "dash", tint(EMDASH, C.labelDim), 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
                    :SetPoint("LEFT", row, "RIGHT", -statusLeft, 0)
            end

            for _, col in ipairs(shown) do
                local txt, tc = col.value(r)
                tc = tc or C.label
                slot(Cell(row, col.key, txt or EMDASH, 11, tc.r, tc.g, tc.b), row, col)
            end

            yOff = yOff + ROW_H + 2
        end

        if #rows == 0 then
            local empty = Line(content, L["No roster data yet."], 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
            empty:SetPoint("TOPLEFT", 8, -4)
        end
        content:SetHeight(math.max(1, yOff))
    end
    panel.redraw = refresh

    if forever then
        panel.coreIdx = 0
        coreBtn:SetScript("OnClick", function()
            panel.coreIdx = panel.coreIdx + 1
            refresh()
        end)
        statusBtn:SetScript("OnClick", function()
            panel.statusIdx = (panel.statusIdx + 1) % (#STATUSES + 1)
            refresh()
        end)
    end

    if targetBtn then
        targetBtn:SetScript("OnClick", function()
            local targets = GuildOS.Readiness:GetTargets()
            panel.targetIdx = panel.targetIdx + 1
            if panel.targetIdx > #targets then panel.targetIdx = 0 end
            refresh()
        end)
    end

    return refresh
end

----------------------------------------------------------------------
-- ATTUNEMENTS sub-panel — guild progression grid
----------------------------------------------------------------------
local function BuildAttuneSub(panel)
    local legend = UI:CreateText(panel,
        ICON_DONE .. " " .. L["attuned"] .. "    " .. ICON_NONE .. " " .. L["not started"]
        .. "    " .. tint("x/y", C.warn) .. " " .. L["in progress"] .. "    " .. tint(DASH, C.labelDim) .. " " .. L["no data"],
        11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    legend:SetPoint("TOPLEFT", 0, -2)

    -- Column header (fixed, above the scroll): two lines, the raid and how many have it.
    local header = MakeHeader(panel, 22, 30)
    panel.headerCells = {}
    local hName = UI:CreateHeaderText(header, L["Member"], 11)
    hName:SetPoint("LEFT", 8, 6)

    local listHolder = CreateFrame("Frame", nil, panel)
    listHolder:SetPoint("TOPLEFT", 0, -52)
    listHolder:SetPoint("BOTTOMRIGHT", 0, 0)
    local _, content = MakeScrollList(listHolder, "GuildOSAuditAttuneScroll")

    return function()
        ClearContent(content)
        for _, fs in pairs(panel.headerCells) do fs:Hide() end

        local cols, rows = GuildOS.AttunementTracker:GetGuildMatrix()

        -- Header column labels + per-column attuned counts
        local totalsWithData = 0
        for _, r in ipairs(rows) do if r.hasData then totalsWithData = totalsWithData + 1 end end
        for ci, col in ipairs(cols) do
            local x = NAME_W + (ci - 1) * COL_W
            -- Kept by column: a refresh sets them again (#449).
            local lbl = panel.headerCells["lbl" .. ci]
            if not lbl then
                lbl = UI:CreateHeaderText(header, "", 11)
                panel.headerCells["lbl" .. ci] = lbl
            end
            lbl:SetText(col.short)
            lbl:ClearAllPoints()
            lbl:SetPoint("LEFT", x, 6)
            lbl:Show()
            local doneN = 0
            for _, r in ipairs(rows) do
                local c = r.cells[col.short]
                if c and c.complete then doneN = doneN + 1 end
            end
            local cnt = Cell(header, "cnt" .. ci, doneN .. "/" .. totalsWithData, 10, C.label.r, C.label.g, C.label.b)
            cnt:SetPoint("LEFT", x, -8)
            panel.headerCells["cnt" .. ci] = cnt
        end

        local yOff = 0
        for _, r in ipairs(rows) do
            local row = MakeRow(content, yOff)
            local cr, cg, cb = paperClass(r.class)
            local nameFS = Cell(row, "nameFS", r.name, 12, cr, cg, cb)
            GuildOS:ApplyFont(nameFS, 12, "button")
            nameFS:SetPoint("LEFT", 8, 0)
            if not r.hasData then nameFS:SetTextColor(C.labelDim.r, C.labelDim.g, C.labelDim.b) end

            for ci, col in ipairs(cols) do
                local x = NAME_W + (ci - 1) * COL_W
                local cell = Cell(row, "cell" .. ci, "", 11, C.text.r, C.text.g, C.text.b)
                cell:SetPoint("LEFT", x, 0)
                local c = r.cells[col.short]
                if not r.hasData or not c then
                    cell:SetText(tint(DASH, C.labelDim))
                elseif c.complete then
                    cell:SetText(ICON_DONE)
                elseif (c.progress or 0) > 0 then
                    cell:SetText(tint(string.format("%d/%d", c.questsDone or 0, c.questsTotal or 0), C.warn))
                else
                    cell:SetText(ICON_NONE)
                end
            end
            yOff = yOff + ROW_H + 2
        end

        if #rows == 0 then
            local empty = Line(content, L["No roster data yet."], 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
            empty:SetPoint("TOPLEFT", 8, -4)
        end
        content:SetHeight(math.max(1, yOff))
    end
end

----------------------------------------------------------------------
-- RESISTANCES sub-panel — guild resistance-gear grid (member x school)
-- Shows the max resistance each member can field per school (from gear they
-- own, bags included), coloured against that school's headline fight.
----------------------------------------------------------------------
local function BuildResistSub(panel)
    local R = GuildOS.Resistances

    local legend = UI:CreateText(panel,
        L["Max resistance each member can equip from owned gear (bags included). Green = a solid set for that fight."],
        11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    legend:SetPoint("TOPLEFT", 0, -2)

    -- Column header: MEMBER + one column per school (coloured), fight/target below.
    local header = MakeHeader(panel, 22, 30)
    local hName = UI:CreateHeaderText(header, L["Member"], 11)
    hName:SetPoint("LEFT", 8, 6)
    for ci, sc in ipairs(R.SCHOOLS) do
        local x = NAME_W + (ci - 1) * COL_W
        local lbl = UI:CreateHeaderText(header, sc.label, 11)
        lbl:SetPoint("LEFT", x, 6)
        lbl:SetTextColor(sc.r, sc.g, sc.b)
        local sub = UI:CreateText(header, sc.fight .. " \226\137\165" .. sc.target, 11,
            C.label.r, C.label.g, C.label.b)
        sub:SetPoint("LEFT", x, -8)
    end

    local listHolder = CreateFrame("Frame", nil, panel)
    listHolder:SetPoint("TOPLEFT", 0, -52)
    listHolder:SetPoint("BOTTOMRIGHT", 0, 0)
    local _, content = MakeScrollList(listHolder, "GuildOSAuditResistScroll")

    return function()
        ClearContent(content)

        local rows = R:GetRows()
        local yOff = 0
        for _, r in ipairs(rows) do
            local row = MakeRow(content, yOff)
            local cr, cg, cb = paperClass(r.class)
            local nameFS = Cell(row, "nameFS", r.name, 12, cr, cg, cb)
            GuildOS:ApplyFont(nameFS, 12, "button")
            nameFS:SetPoint("LEFT", 8, 0)

            for ci, sc in ipairs(R.SCHOOLS) do
                local x = NAME_W + (ci - 1) * COL_W
                local v = (r.res and r.res[sc.key]) or 0
                local tier = R:Tier(v, sc.target)
                -- A partial set reads as warn: gold is not a status (#371).
                local col = C.label
                if tier == "ready" then col = C.ok
                elseif tier == "partial" then col = C.warn
                elseif tier == "low" then col = C.textSoft end
                local txt = v > 0 and tostring(v) or tint("\226\128\148", C.labelDim)
                local cell = Cell(row, "cell" .. ci, txt, 11, col.r, col.g, col.b)
                cell:SetPoint("LEFT", x, 0)
            end
            yOff = yOff + ROW_H + 2
        end

        if #rows == 0 then
            local empty = Line(content, L["No resistance data synced yet."], 11,
                C.textSoft.r, C.textSoft.g, C.textSoft.b)
            empty:SetPoint("TOPLEFT", 8, -4)
        end
        content:SetHeight(math.max(1, yOff))
    end
end

----------------------------------------------------------------------
-- ENCHANTS sub-panel — guild enchant audit
----------------------------------------------------------------------
local function BuildEnchantSub(panel)
    local summary = UI:CreateText(panel, "", 11, C.text.r, C.text.g, C.text.b)
    summary:SetPoint("TOPLEFT", 0, -4)

    local listHolder = CreateFrame("Frame", nil, panel)
    listHolder:SetPoint("TOPLEFT", 0, -26)
    listHolder:SetPoint("BOTTOMRIGHT", 0, 0)
    local _, content = MakeScrollList(listHolder, "GuildOSAuditEnchantScroll")

    return function()
        ClearContent(content)

        local all = GuildOS.GearAudit:GetGuildEnchantAudit()
        local problems = {}
        for _, r in ipairs(all) do
            if r.missingCount > 0 then problems[#problems + 1] = r end
        end
        summary:SetText(string.format(L["%d with missing enchants  |  %d scanned"], #problems, #all))

        local yOff = 0
        for _, r in ipairs(problems) do
            local row = MakeRow(content, yOff)
            local cr, cg, cb = paperClass(r.class)
            local nameFS = Cell(row, "nameFS", r.name, 12, cr, cg, cb)
            GuildOS:ApplyFont(nameFS, 12, "button")
            nameFS:SetPoint("LEFT", 8, 0)

            local cntFS = Cell(row, "cntFS", string.format(L["%d missing"], r.missingCount), 11, C.danger.r, C.danger.g, C.danger.b)
            cntFS:SetPoint("LEFT", 150, 0)

            -- Up to the row's right edge by anchors: a width read at refresh time is 0 on a hidden tab.
            local slots = table.concat(r.missing, ", ")
            local slotsFS = Cell(row, "slotsFS", slots, 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
            slotsFS:SetPoint("LEFT", 250, 0)
            slotsFS:SetPoint("RIGHT", -8, 0)
            slotsFS:SetJustifyH("LEFT")
            slotsFS:SetWordWrap(false)

            yOff = yOff + ROW_H + 2
        end

        if #problems == 0 then
            -- Everyone enchanted is good news, in ok; no data yet is a plain line.
            local msg = #all == 0 and L["No gear data synced yet."] or L["Everyone is fully enchanted!"]
            local col = #all == 0 and C.textSoft or C.ok
            local empty = Line(content, msg, 11, col.r, col.g, col.b)
            empty:SetPoint("TOPLEFT", 8, -4)
        end
        content:SetHeight(math.max(1, yOff))
    end
end

----------------------------------------------------------------------
-- SYNC sub-panel — addon adoption / version / last sync
----------------------------------------------------------------------

-- The last /gos probe channel's verdict (GuildOSDB.probeChannel) as one line. A value an old or damaged save
-- holds wrong reads as not run: the panel never falls over it.
local function ProbeLine()
    local ch = type(GuildOSDB) == "table" and GuildOSDB.probeChannel
    if type(ch) ~= "table" then return L["Channel probe: not run"] end
    -- Tried and refused, tried and taken, or never tried (the channel had no number yet): three things.
    local function sent(v, skipped)
        if v == nil then return skipped and L["not tried"] or L["no"] end
        return v and L["yes"] or L["no"]
    end
    local function yn(v) return v and L["yes"] or L["no"] end
    local h = type(ch.heard) == "table" and ch.heard or {}
    return string.format(L["Channel probe: command sent %s, timer sent %s  -  heard back: command %s, timer %s"],
        sent(ch.click, ch.clickSkipped), sent(ch.timer, ch.timerSkipped), yn(h.click), yn(h.timer))
end

local function BuildSyncSub(panel)
    local summary = UI:CreateText(panel, "", 11, C.text.r, C.text.g, C.text.b)
    summary:SetPoint("TOPLEFT", 0, -4)

    local refresh  -- forward declaration so the Sync button can refresh post-sync

    local exportBtn = UI:CreateButton(panel, L["Export Roster"], 110, 20)
    exportBtn:SetPoint("TOPRIGHT", -GAP, -2)
    exportBtn:SetScript("OnClick", function()
        GuildOS:ShowExportPopup(L["Roster Export"], GuildOS:ExportRoster())
    end)

    -- Manual sync: broadcast our data + re-request everyone's, then refresh the
    -- list once responses have had a moment to arrive.
    local syncBtn = UI:CreateButton(panel, L["Sync now"], 90, 20)
    syncBtn:SetPoint("TOPRIGHT", exportBtn, "TOPLEFT", -6, 0)
    syncBtn:SetScript("OnClick", function()
        if GuildOS.CommSystem then GuildOS.CommSystem:FullSync() end
        C_Timer.After(2.5, function() if refresh then refresh() end end)
    end)

    -- /gos mergeraids: the same night recorded twice becomes one (#142).
    local mergeBtn = UI:CreateButton(panel, L["Merge duplicate sessions"], 170, 20)
    mergeBtn:SetPoint("TOPRIGHT", syncBtn, "TOPLEFT", -6, 0)
    mergeBtn:SetScript("OnClick", function()   -- asks first, with how many (issue #596)
        GuildOS:AskMergeRaidSessions(function() if refresh then refresh() end end)
    end)
    summary:SetPoint("TOPRIGHT", mergeBtn, "TOPLEFT", -8, -4)
    summary:SetWordWrap(false)
    summary:SetJustifyH("LEFT")

    local listHolder = CreateFrame("Frame", nil, panel)
    listHolder:SetPoint("TOPLEFT", 0, -(38 + GAP))
    listHolder:SetPoint("BOTTOMRIGHT", 0, 0)
    local _, content = MakeScrollList(listHolder, "GuildOSAuditSyncScroll")

    -- /gos probe channel. Made once; the list clears its children and the refresh puts it back under its line.
    local probeBtn = UI:CreateButton(content, L["Probe channel"], 140, 20)
    probeBtn:SetScript("OnClick", function()
        if not GuildOS.Probe then return end
        GuildOS.Probe:RunChannel()
        -- The verdict comes CHANNEL_WAIT seconds in; a second later the line takes it up here.
        C_Timer.After(GuildOS.Probe.CHANNEL_WAIT + 1, function() if refresh and panel:IsShown() then refresh() end end)
    end)

    -- /gos perf and /gos perf reset (issue #324), made once like the probe's button.
    local perfPrintBtn = UI:CreateButton(content, L["Print to chat"], 110, 20)
    perfPrintBtn:SetScript("OnClick", function() GuildOS.Perf:Print() end)
    local perfResetBtn = UI:CreateButton(content, L["Zero the counters"], 130, 20)
    perfResetBtn:SetScript("OnClick", function()   -- asks first (issue #596)
        GuildOS:AskZeroPerfCounters(function() if refresh then refresh() end end)
    end)

    refresh = function()
        ClearContent(content)

        local rows, withAddon, outdated = GuildOS.CommSystem:GetSyncHealth()
        summary:SetText(string.format(L["%d/%d have GuildOS  |  %d outdated"], withAddon, #rows, outdated))

        local yOff = 0

        ------------------------------------------------------------------
        -- Guild OS messages this session (issue #312): what the guildmates' broadcasts became, so a
        -- sync that stores nothing shows where it was lost.
        ------------------------------------------------------------------
        local cs = GuildOS.CommSystem
        if cs.SyncCounters then
            local n = cs:SyncCounters()
            local line = string.format(L["GuildOS messages this session: received %d  -  stored %d  -  dropped %d"],
                n.received, n.stored, n.dropped)
            if n.topReason then
                line = line .. "  -  " .. string.format(L["top drop reason: %s"],
                    (cs.DROP_REASON_TEXT or {})[n.topReason] or n.topReason)
            end
            local fs = Line(content, line, 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
            fs:SetPoint("TOPLEFT", 0, -yOff)
            yOff = yOff + LINE_H + 2
        end

        ------------------------------------------------------------------
        -- Where the time goes (issue #324): what /gos perf prints. A section, under the shared title.
        ------------------------------------------------------------------
        yOff = SectionTitle(content, L["Performance"], yOff)
        for _, line in ipairs(GuildOS.Perf:Lines()) do
            local fs = Line(content, line, 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
            fs:SetPoint("TOPLEFT", 0, -yOff)
            yOff = yOff + LINE_H
        end
        perfPrintBtn:ClearAllPoints()
        perfPrintBtn:SetPoint("TOPLEFT", 0, -(yOff + 2))
        perfPrintBtn:Show()
        perfResetBtn:ClearAllPoints()
        perfResetBtn:SetPoint("LEFT", perfPrintBtn, "RIGHT", 6, 0)
        perfResetBtn:Show()
        yOff = yOff + 32

        ------------------------------------------------------------------
        -- The channel probe: whether an addon message goes through a created channel, and its button.
        ------------------------------------------------------------------
        yOff = SectionTitle(content, L["Probe channel"], yOff)
        local probeLine = Line(content, ProbeLine(), 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
        probeLine:SetPoint("TOPLEFT", 0, -yOff)
        yOff = yOff + LINE_H
        probeBtn:ClearAllPoints()
        probeBtn:SetPoint("TOPLEFT", 0, -(yOff + 2))
        probeBtn:Show()
        yOff = yOff + 32

        ------------------------------------------------------------------
        -- Alliance diagnostics: the alliance code's hidden channel, its lines sent, heard, shown and
        -- dropped (Modules/AllianceLink.lua).
        ------------------------------------------------------------------
        local link = GuildOS.AllianceLink
        if link and link:Active() then
            yOff = SectionTitle(content, L["Alliance code"], yOff)
            local stats = Line(content, link:StatusLine(), 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
            stats:SetPoint("TOPLEFT", 0, -yOff)
            yOff = yOff + LINE_H + GAP
        end

        for _, r in ipairs(rows) do
            local row = MakeRow(content, yOff)
            local cr, cg, cb = paperClass(r.class)
            local nameFS = Cell(row, "nameFS", r.name, 12, cr, cg, cb)
            GuildOS:ApplyFont(nameFS, 12, "button")
            nameFS:SetPoint("LEFT", 8, 0)

            if not r.hasAddon then
                local st = Cell(row, "st", L["no addon"], 11, C.danger.r, C.danger.g, C.danger.b)
                st:SetPoint("LEFT", 180, 0)
            else
                local st = Cell(row, "st", ICON_DONE, 11, C.text.r, C.text.g, C.text.b)
                st:SetPoint("LEFT", 180, 0)
                -- An outdated version is a warning: gold is not a status (#371).
                local verColor = r.outdated and C.warn or C.textSoft
                local verStr = r.version and ("v" .. r.version) or "?"
                if r.outdated then verStr = verStr .. L[" (outdated)"] end
                local ver = Cell(row, "ver", verStr, 11, verColor.r, verColor.g, verColor.b)
                ver:SetPoint("LEFT", 220, 0)

                local last = Cell(row, "last", GuildOS:TimeAgo(r.lastUpdate), 11, C.label.r, C.label.g, C.label.b)
                last:SetPoint("LEFT", 420, 0)
            end

            yOff = yOff + ROW_H + 2
        end

        if #rows == 0 then
            local empty = Line(content, L["No roster data yet."], 11, C.textSoft.r, C.textSoft.g, C.textSoft.b)
            empty:SetPoint("TOPLEFT", 8, -(yOff + 4))
        end
        content:SetHeight(math.max(1, yOff))
    end

    return refresh
end

----------------------------------------------------------------------
-- Panel assembly (sub-tab bar + sub-panels)
----------------------------------------------------------------------
function GuildOS:CreateAuditPanel(parent, _mainFrame)
    parent.subPanels = {}
    parent.activeSub = "ready"

    local subtabs = {}
    for _, t in ipairs(SUBTABS) do
        -- Attunements wherever the tracker is (TBC; Forever's Onyxia, Ricki); resistances are TBC fights only.
        if not t.tbc or GuildOS.Client.isAnniversary or (t.key == "attune" and GuildOS.AttunementTracker) then
            subtabs[#subtabs + 1] = t
        end
    end

    -- One parchment card, GAP under the room's entries (the mockup's "Prontidão da guilda"); its sub-tabs
    -- are pills under its title, the chosen one in the title's red.
    local PAD = type(UI.CARD_PAD) == "number" and UI.CARD_PAD or 14
    local CARD_TOP = type(UI.CARD_TOP) == "number" and UI.CARD_TOP or 36
    local card = UI:CreateCard(parent, L["Guild readiness"])
    card:SetPoint("TOPLEFT", 0, -GAP)
    card:SetPoint("BOTTOMRIGHT", -GAP, GAP)
    parent.card = card
    local bar = CreateFrame("Frame", nil, card)
    bar:SetPoint("TOPLEFT", PAD, -CARD_TOP + 6)
    bar:SetPoint("TOPRIGHT", -PAD, -CARD_TOP + 6)
    bar:SetHeight(22)

    local subTabBtns = {}
    local function selectSub(key)
        parent.activeSub = key
        for k, info in pairs(parent.subPanels) do info.panel:SetShown(k == key) end
        for k, btn in pairs(subTabBtns) do UI:SetSelected(btn, k == key) end
        local info = parent.subPanels[key]
        if info and info.refresh then GuildOS:SafeCall(info.refresh) end
    end
    parent.SelectSub = selectSub

    parent.RefreshActive = function()
        local info = parent.subPanels[parent.activeSub]
        if info and info.refresh then GuildOS:SafeCall(info.refresh) end
    end

    local x = 0
    for _, t in ipairs(subtabs) do
        local btn = UI:SetButtonVariant(UI:CreateButton(bar, t.label, 40, 22), "chip")
        btn:SetWidth(math.ceil(btn.label:GetStringWidth() or 40) + 22)
        btn:SetPoint("LEFT", x, 0)
        btn:SetScript("OnClick", function() selectSub(t.key) end)
        subTabBtns[t.key] = btn
        x = x + btn:GetWidth() + 6  -- a pill its label grew pushes the next one (issue #28)
    end

    -- A sub-tab's content: inside the card, under the pills.
    local function makeSubPanel()
        local p = CreateFrame("Frame", nil, card)
        p:SetPoint("TOPLEFT", PAD, -(CARD_TOP + 26))
        p:SetPoint("BOTTOMRIGHT", -PAD + GAP, 10)
        p:Hide()
        return p
    end

    local builders = { ready = BuildReadySub, attune = BuildAttuneSub, resist = BuildResistSub,
        enchant = BuildEnchantSub, sync = BuildSyncSub }
    for _, t in ipairs(subtabs) do
        local p = makeSubPanel()
        parent.subPanels[t.key] = { panel = p, refresh = builders[t.key](p) }
    end

    parent:SetScript("OnShow", function()
        selectSub(parent.activeSub or "ready")
    end)
end
