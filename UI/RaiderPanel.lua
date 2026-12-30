----------------------------------------------------------------------
-- Guild OS - Raiders panel
-- Officer-curated pool of the guild's raiders (at the level cap), independent of any
-- one raid. Officers hand-manage Roles (multi), a Gear status, and a Note per
-- player (no addon required on the listed player); the row auto-enriches with
-- iLvl + spec read-only when that player DOES run the addon.
-- Backed by GuildOS.RaiderRoster (officer-synced).
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
local C  = GuildOS.Colors
local L  = GuildOS.L
local WHITE = "Interface\\Buttons\\WHITE8x8"

local function RR() return GuildOS.RaiderRoster end

local ROLE_LETTER = { TANK = "T", HEALER = "H", DPS = "D" }
local function gearLabel(g)
    if g == "ready"   then return L["Ready"]   end
    if g == "gearing" then return L["Gearing"] end
    if g == "missing" then return L["Missing"] end
    return "—"
end

-- Column x-offsets inside the scroll child.
local NAME_X, ROLE_X, GEAR_X, ILVL_X, SPEC_X, NOTE_X = 6, 150, 268, 380, 410, 540
-- WoW: Forever has the GuildOS Score between the item level and the spec (issue #756).
local SCORE_X
if GuildOS.GearScore then SCORE_X, SPEC_X, NOTE_X = 416, 474, 596 end
local ROW_H = 34
-- The screen's margins (#371): flush with the sub-tab bar's left edge, GAP under it, the content ending
-- GAP short of the right edge.
local GAP = UI.GAP
local HEAD_H = 22   -- the table's header row (UI:CreateTableHeader)
local GROUP_H = 28  -- a role group's title (#684)

-- A button's label in a status colour that survives the hover: the resting colour, repainted.
local function statusLabel(btn, col)
    btn.baseLabelColor = { col.r, col.g, col.b }
    UI:SetSelected(btn, false)
end

-- Officer note editor (data = playerKey).
GuildOS.Dialogs["GUILDOS_RAIDER_NOTE"] = {
    text = L["Officer note for %s"],
    button1 = L["Save"], button2 = CANCEL,
    hasEditBox = true, maxLetters = 120,
    -- The box through Compat: WoW: Forever's popup has no `editBox` (issue #49).
    OnShow = function(self, data)
        local rec = data and RR():Get(data)
        local box = GuildOS.Compat.PopupEditBox(self)
        if box then box:SetText((rec and rec.note) or ""); box:HighlightText() end
    end,
    OnAccept = function(self, data)
        local box = GuildOS.Compat.PopupEditBox(self)
        if data and box then RR():SetNote(data, box:GetText()) end
    end,
    EditBoxOnEnterPressed = function(editBox)
        local dlg = editBox:GetParent()
        if dlg.data then RR():SetNote(dlg.data, editBox:GetText()) end
        dlg:Hide()
    end,
    EditBoxOnEscapePressed = function(editBox) editBox:GetParent():Hide() end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

----------------------------------------------------------------------
-- Reusable self-service role picker (Settings "My Profile" + onboarding).
-- Reads/writes the player's OWN preferred roles; the change syncs to the
-- guild via their member data, so officers don't have to set it.
----------------------------------------------------------------------
local ROLE_ORDER = { "TANK", "HEALER", "DPS" }
local function roleName(r)
    if r == "TANK"   then return L["Tank"]   end
    if r == "HEALER" then return L["Healer"] end
    return L["DPS"]
end
function GuildOS:CreateRolePicker(parent)
    local pick = CreateFrame("Frame", nil, parent)
    pick:SetSize(200, 24)
    local btns = {}
    -- A role the player plays: the shared selection mark, not a fill tinted in the role's colour (#371).
    local function refresh()
        local roles = GuildOS:GetMyRoles()
        for _, b in ipairs(btns) do UI:SetSelected(b, roles[b.role]) end
    end
    local x = 0
    for i, role in ipairs(ROLE_ORDER) do
        local b = UI:CreateButton(pick, roleName(role), 62, 22)
        b:SetPoint("LEFT", x, 0)
        x = x + b:GetWidth() + 4  -- a role its label grew pushes the next one (issue #28)
        b.role = role
        b:SetScript("OnClick", function()
            local roles = GuildOS:GetMyRoles()
            roles[role] = (not roles[role]) and true or nil
            GuildOS:SetMyRoles(roles)
            refresh()
        end)
        btns[i] = b
    end
    refresh()
    pick.refresh = refresh
    return pick
end

----------------------------------------------------------------------
-- Build the raiders panel; return its refresh fn.
-- The mockup's raides-raiders: the coverage as dark KPI tiles on the wood, then the pool on a parchment
-- card: a raider in their class's colour, the roles as round letters (the ones they play filled in the
-- title's red), the gear as a pill, the item level, the spec and the officer's note as a link.
----------------------------------------------------------------------
local PAD = type(UI.CARD_PAD) == "number" and UI.CARD_PAD or 14
local CARD_TOP = type(UI.CARD_TOP) == "number" and UI.CARD_TOP or 36
-- The paper's shades of a gear state, and a class's colour as the paper prints it (the mockup's .card .c-*).
local PAPER_GEAR = { ready = GuildOS:PaperInk("2f6e33", C.ok), gearing = GuildOS:PaperInk("a0560f", C.warn),
    missing = GuildOS:PaperInk("8f1b0b", C.danger) }
local SOFT_HEX = string.format("%02x%02x%02x", math.floor(C.paperSoft.r * 255), math.floor(C.paperSoft.g * 255),
    math.floor(C.paperSoft.b * 255))   -- a level under the cap, beside the name (#684)
local function paperClass(class)
    return GuildOS.UI:InkFor("paper", "class", class)   -- the paper's class inks (UI/Helpers.lua, #449)
end

-- A role as a round letter (the mockup's T C D): cream with a tan ring at rest, the title's red filled when
-- the raider plays it. toggle:SetOn(on).
local function roleToggle(parent, letter)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(22, 22)
    local disc = GuildOS.Style:Texture(b, "circle", "ARTWORK", 0)
    disc:SetAllPoints()
    local ring = GuildOS.Style:Texture(b, "ring", "ARTWORK", 1)
    ring:SetAllPoints()
    b.disc, b.ring = disc, ring
    b.label = UI:CreateText(b, letter, 11, C.paperInk.r, C.paperInk.g, C.paperInk.b)
    GuildOS:ApplyFont(b.label, 11, "button")
    b.label:SetPoint("CENTER", 0, 0)
    function b:SetOn(on)
        self.on = on and true or false
        local fill = on and C.paperTitle or C.quiet
        disc:SetVertexColor(fill.r, fill.g, fill.b, 1)
        local edge = on and C.paperTitle or C.paperEdge
        ring:SetVertexColor(edge.r, edge.g, edge.b, 1)
        local ink = on and C.quiet or C.quietInk
        self.label:SetTextColor(ink.r, ink.g, ink.b)
    end
    b:SetOn(false)
    return b
end

function GuildOS:CreateRaiderPanel(panel, _mainFrame)
    local f = CreateFrame("Frame", nil, panel)
    f:SetAllPoints(panel)

    -- KPI band: raid coverage at a glance, as the mockup's dark tiles. Positioned in Refresh.
    local KPI_H = 66
    local band = CreateFrame("Frame", nil, f)
    band:SetPoint("TOPLEFT", 0, 0); band:SetPoint("TOPRIGHT", 0, 0); band:SetHeight(KPI_H)

    local KPI_DEFS = { L["Raiders"], L["Online"], L["Tanks"], L["Healers"], L["DPS"], L["Ready"] }
    f.kpi = {}
    for i, label in ipairs(KPI_DEFS) do
        local card = UI:CreateMetricChip(band, "—", label)
        card:SetFrameLevel((band:GetFrameLevel() or 1) + 1)
        f.kpi[i] = { card = card, val = card.value }
    end
    f.KPI_H = KPI_H

    -- The pool on a parchment card under the band.
    local card = UI:CreateCard(f, L["The guild's raiders"])
    card:SetPoint("TOPLEFT", 0, -KPI_H - 4)
    card:SetPoint("BOTTOMRIGHT", -GAP, GAP)
    f.card = card

    -- Which ranks count as raiders: an officer's menu of the guild's ranks, each ticked or not.
    local rankBtn = UI:SetButtonVariant(UI:CreateButton(card, L["Ranks: all"], 130, 22), "ghost")
    rankBtn:SetPoint("TOPRIGHT", -PAD, -8)
    f.rankBtn = rankBtn
    -- Compat.ShowMenu: the game's Menu where the client has it, never the shared UIDropDownMenu lists then (#538).
    local function rankMenu(add)
        add({ text = L["Ranks that count as raiders"], title = true })
        for _, r in ipairs(RR():Ranks()) do
            local rn = r.name
            add({ text = rn, keepOpen = true, checked = function() return RR():RankCounts(rn) end,
                  func = function() RR():SetRankCounts(rn, not RR():RankCounts(rn)) end })
        end
    end
    f.rankMenu = rankMenu
    rankBtn:SetScript("OnClick", function(self)
        GuildOS.Compat.ShowMenu("GuildOSRaiderRankMenu", self, rankMenu)
    end)

    -- The levels in the pool and the role groups (#684): every member's own view, placed in Refresh beside the ranks.
    local spanBtn = UI:SetButtonVariant(UI:CreateButton(card, L["Level: %s"], 110, 22), "ghost")
    f.spanBtn = spanBtn
    local function spanMenu(add)
        add({ text = L["Levels in the list"], title = true })
        local cap = GuildOS.Client.maxLevel or 0
        for _, span in ipairs(RR().SPANS) do
            local sp = span
            add({ text = span == 0 and string.format(L["Level %d only"], cap) or RR().SpanText(cap, span),
                  checked = function() return RR():Span() == sp end,
                  func = function() RR():SetSpan(sp) end })
        end
    end
    f.spanMenu = spanMenu
    spanBtn:SetScript("OnClick", function(self)
        GuildOS.Compat.ShowMenu("GuildOSRaiderSpanMenu", self, spanMenu)
    end)
    local groupBtn = UI:SetButtonVariant(UI:CreateButton(card, L["Group by role"], 110, 22), "ghost")
    f.groupBtn = groupBtn
    groupBtn:SetScript("OnClick", function() RR():SetGroupByRole(not RR():GroupByRole()) end)

    -- The table's header row: the shared one, the paper's red Cinzel and a 1px rule under it (#371).
    local header = UI:CreateTableHeader(card, HEAD_H)
    header:SetPoint("TOPLEFT", PAD, -CARD_TOP + 2)
    header:SetPoint("TOPRIGHT", -PAD, -CARD_TOP + 2)
    local function head(text, x)
        local h = UI:CreateHeaderText(header, text, UI.SP.META)
        h:SetPoint("LEFT", x, 0)
        return h
    end
    head(L["Raider"],  NAME_X)
    head(L["Roles"],   ROLE_X)
    head(L["Gear"],    GEAR_X)
    head(L["iLvl"],    ILVL_X)
    if SCORE_X then   -- ends where its numbers end
        local h = head("Score", SCORE_X)
        h:ClearAllPoints()
        h:SetPoint("RIGHT", header, "LEFT", SPEC_X - 18, 0)
    end
    head(L["Spec"],    SPEC_X)
    head(L["Note"],    NOTE_X)

    -- Scrollable list: its child keeps the frame's width less the gutter, so the rows end where the
    -- header does and nothing runs under the bar (#371).
    local holder = CreateFrame("Frame", nil, card)
    holder:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
    holder:SetPoint("BOTTOMRIGHT", -PAD + UI.SCROLL_GUTTER - 4, 10)
    f.holder = holder
    local scroll, child = UI:CreateScrollFrame(holder, "GuildOSRaiderScroll")
    scroll:SetPoint("TOPLEFT", 0, 0)   -- else the viewport is 0x0 and clips everything
    scroll:SetPoint("BOTTOMRIGHT", 0, 0)
    UI:BindScrollChildWidth(scroll, child)
    f.child = child

    -- A role group's title (#684): "Healers · 2", the count in the danger ink at 0 (the gap the leads look for).
    f.heads = {}
    local GROUP_TITLE = { TANK = L["Tanks"], HEALER = L["Healers"], DPS = L["DPS"], NONE = L["No role yet"] }
    local function headRow(i)
        local h = f.heads[i]
        if h then return h end
        h = CreateFrame("Frame", nil, child)
        h:SetHeight(GROUP_H)
        h.fs = UI:CreateText(h, "", 12, C.paperTitle.r, C.paperTitle.g, C.paperTitle.b)
        GuildOS:ApplyFont(h.fs, 12, "button")
        h.fs:SetPoint("BOTTOMLEFT", NAME_X, 5)
        h.count = UI:CreateText(h, "", 12, C.paperSoft.r, C.paperSoft.g, C.paperSoft.b)
        GuildOS:ApplyFont(h.count, 12, "tableNum")
        h.count:SetPoint("LEFT", h.fs, "RIGHT", 6, 0)
        local rule = h:CreateTexture(nil, "BACKGROUND")
        rule:SetTexture(WHITE)
        rule:SetHeight(1)
        rule:SetPoint("BOTTOMLEFT"); rule:SetPoint("BOTTOMRIGHT")
        rule:SetVertexColor(C.paperTitle.r, C.paperTitle.g, C.paperTitle.b, 0.5)
        f.heads[i] = h
        return h
    end
    f.GROUP_TITLE = GROUP_TITLE

    -- Row pool (reused across refreshes so editing doesn't leak frames).
    f.rows = {}
    local function buildRow()
        local row = CreateFrame("Frame", nil, child)
        row:SetHeight(ROW_H)
        local rule = row:CreateTexture(nil, "BACKGROUND")
        rule:SetTexture(WHITE)
        rule:SetHeight(1)
        rule:SetPoint("BOTTOMLEFT"); rule:SetPoint("BOTTOMRIGHT")
        rule:SetVertexColor(C.paperLine.r, C.paperLine.g, C.paperLine.b, 1)

        row.nameFS = UI:CreateText(row, "", 12, C.paperInk.r, C.paperInk.g, C.paperInk.b)
        GuildOS:ApplyFont(row.nameFS, 12, "button")
        row.nameFS:SetPoint("LEFT", NAME_X, 0); row.nameFS:SetWidth(ROLE_X - NAME_X - 6); row.nameFS:SetJustifyH("LEFT")

        row.roleBtns = {}
        for ri, role in ipairs(RR().ROLES) do
            local b = roleToggle(row, ROLE_LETTER[role])
            b:SetPoint("LEFT", ROLE_X + (ri - 1) * 26, 0)
            b.role = role
            row.roleBtns[ri] = b
        end

        row.gearBtn = UI:SetButtonVariant(UI:CreateButton(row, "", 74, 20), "chip")
        row.gearBtn:SetPoint("LEFT", GEAR_X, 0)

        row.ilvlFS = UI:CreateText(row, "", 12, C.paperInk.r, C.paperInk.g, C.paperInk.b)
        row.ilvlFS:SetPoint("RIGHT", row, "LEFT", (SCORE_X or SPEC_X) - 14, 0); row.ilvlFS:SetJustifyH("RIGHT")
        if SCORE_X then
            row.scoreFS = UI:CreateText(row, "", 12, C.paperInk.r, C.paperInk.g, C.paperInk.b)
            row.scoreFS:SetPoint("RIGHT", row, "LEFT", SPEC_X - 18, 0); row.scoreFS:SetJustifyH("RIGHT")
        end
        row.specFS = UI:CreateText(row, "", 12, C.paperInk.r, C.paperInk.g, C.paperInk.b)
        row.specFS:SetPoint("LEFT", SPEC_X, 0); row.specFS:SetWidth(NOTE_X - SPEC_X - 6); row.specFS:SetJustifyH("LEFT")

        -- The note as the paper's link: underlined, the officer clicks it to write one.
        row.noteBtn = CreateFrame("Button", nil, row)
        row.noteBtn:SetPoint("LEFT", NOTE_X, 0); row.noteBtn:SetPoint("RIGHT", -6, 0); row.noteBtn:SetHeight(ROW_H)
        row.noteFS = UI:CreateText(row.noteBtn, "", 12, C.paperLink.r, C.paperLink.g, C.paperLink.b)
        row.noteFS:SetPoint("LEFT", 0, 0); row.noteFS:SetJustifyH("LEFT")
        if row.noteFS.SetWordWrap then row.noteFS:SetWordWrap(false) end
        row.noteLine = row.noteBtn:CreateTexture(nil, "ARTWORK")
        row.noteLine:SetTexture(WHITE)
        row.noteLine:SetHeight(1)
        row.noteLine:SetPoint("TOPLEFT", row.noteFS, "BOTTOMLEFT", 0, -1)
        row.noteLine:SetPoint("TOPRIGHT", row.noteFS, "BOTTOMRIGHT", 0, -1)
        row.noteLine:SetVertexColor(C.paperLink.r, C.paperLink.g, C.paperLink.b, 1)
        return row
    end

    ------------------------------------------------------------------
    function f.Refresh()
        local isOfficer = GuildOS:IsOfficer()
        local child2 = f.child

        -- Gather the guild's members at the level cap, or within the span picked (#684; offline included, issue #53),
        -- of the ranks that count as raiders (an officer's filter: social ranks are not raiders by their level alone).
        local list = {}
        local n = GetNumGuildMembers() or 0
        for i = 1, n do
            local name, rankName, _, level, _, _, _, _, online, _, classFile = GetGuildRosterInfo(i)
            if name and RR():InPool(level, rankName) then
                local short = name:match("^([^-]+)") or name
                local realm = name:match("-(.+)$") or GetRealmName()
                list[#list + 1] = { name = short, key = GuildOS:GetPlayerKey(short, realm), class = classFile, online = online,
                    level = tonumber(level) or 0 }
            end
        end
        table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)

        -- Aggregate counts for the KPI band (accumulated in the row loop, once a member: grouped, one may show twice).
        local online, rT, rH, rD, gReady = 0, 0, 0, 0, 0
        local cap = GuildOS.Client.maxLevel or 0
        local grouped = RR():GroupByRole() and #list > 0   -- an empty pool: the empty line, no titles
        local items = grouped and RR().Grouped(list, function(m) return RR():EffectiveRoles(m.key) end) or list
        local counted, y, nRows, nHeads = {}, 0, 0, 0
        local cold = {}   -- whose score nobody worked out yet: a few at a time, then drawn again

        for _, m in ipairs(items) do
          if m.role then
            nHeads = nHeads + 1
            local h = headRow(nHeads)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", 0, -y); h:SetPoint("TOPRIGHT", 0, -y)
            h.fs:SetText(f.GROUP_TITLE[m.role] or m.role)
            h.count:SetText(tostring(m.count))
            local ink = (m.count == 0 and m.role ~= "NONE") and PAPER_GEAR.missing or C.paperSoft
            h.count:SetTextColor(ink.r, ink.g, ink.b)
            h:Show()
            y = y + GROUP_H
          else
            nRows = nRows + 1
            local row = f.rows[nRows]
            if not row then row = buildRow(); f.rows[nRows] = row end
            -- Hung by both top corners: a width read at refresh time is 0 on a hidden tab (#371).
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", 0, -y)
            row:Show()
            y = y + ROW_H

            local rec = RR():Get(m.key) or {}
            local mem = GuildOS.db.members and GuildOS.db.members[m.key]

            -- Tally for the KPI band. Roles are effective (officer override or
            -- the player's own self-declared roles).
            local eff = RR():EffectiveRoles(m.key)
            if not counted[m.key] then
                counted[m.key] = true
                if m.online then online = online + 1 end
                if eff.TANK   then rT = rT + 1 end
                if eff.HEALER then rH = rH + 1 end
                if eff.DPS    then rD = rD + 1 end
                if (rec.gear or "") == "ready" then gReady = gReady + 1 end
            end

            -- Name (the class's colour on the paper; faded when offline), with the level under the cap (#684).
            local cr, cg, cb = paperClass(m.class)
            local label = (m.level and m.level > 0 and m.level < cap) and (m.name .. " |cff" .. SOFT_HEX .. m.level .. "|r") or m.name
            row.nameFS:SetText(label); row.nameFS:SetTextColor(cr, cg, cb, m.online and 1 or 0.6)
            row.nameFS:SetAlpha(m.online and 1 or 0.6)

            -- Roles (multi-toggle; shows the effective set).
            for _, b in ipairs(row.roleBtns) do
                b:SetOn(eff[b.role])
                if isOfficer then
                    local key, role = m.key, b.role
                    b:EnableMouse(true)
                    b:SetScript("OnClick", function() RR():ToggleRole(key, role) end)
                else
                    b:EnableMouse(false)
                end
            end

            -- Gear status: a pill, its label in the state's colour.
            local g = rec.gear or ""
            row.gearBtn.label:SetText(gearLabel(g))
            statusLabel(row.gearBtn, PAPER_GEAR[g] or C.paperSoft)
            if isOfficer then
                local key = m.key
                row.gearBtn:EnableMouse(true)
                row.gearBtn:SetScript("OnClick", function() RR():CycleGear(key) end)
            else
                row.gearBtn:EnableMouse(false)
            end

            -- Synced enrichment (read-only)
            local ilvl = mem and mem.avgIlvl or 0
            row.ilvlFS:SetText(ilvl > 0 and tostring(ilvl) or "—")
            if row.scoreFS then
                local said, ready = GuildOS.GearScore:Kept(mem, m.class, m.level)
                if not ready then cold[#cold + 1] = { mem, m.class, m.level } end
                row.scoreFS:SetText(said and tostring(said.score) or "—")
            end
            local spec = mem and GuildOS.SpecChecker and GuildOS.SpecChecker:SpecName(mem.spec)
            row.specFS:SetText((spec and spec ~= "") and spec or "—")

            -- Note
            local note = isOfficer and rec.note or ""
            local hasNote = note ~= ""
            row.noteFS:SetText(hasNote and note or (isOfficer and L["+ add note"] or "—"))
            local nc = (hasNote or isOfficer) and C.paperLink or C.paperSoft
            row.noteFS:SetTextColor(nc.r, nc.g, nc.b)
            row.noteLine:SetShown(isOfficer)
            if isOfficer then
                local key, nm = m.key, m.name
                row.noteBtn:EnableMouse(true)
                row.noteBtn:SetScript("OnClick", function()
                    -- 4th arg → dialog.data, delivered to OnShow/OnAccept.
                    local dlg = GuildOS:ShowDialog("GUILDOS_RAIDER_NOTE", nm, nil, key)
                    if dlg then dlg.data = key end
                end)
            else
                row.noteBtn:EnableMouse(false)
            end
          end
        end

        if #cold > 0 then GuildOS.GearScore:Warm(cold, function() if f:IsVisible() then f.Refresh() end end) end

        -- Hide any leftover pooled rows and titles.
        for i = nRows + 1, #f.rows do f.rows[i]:Hide() end
        for i = nHeads + 1, #f.heads do f.heads[i]:Hide() end

        -- KPI band: tiles across the width, GAP apart, ending GAP short of the right (#371).
        local W = f:GetWidth(); if not W or W < 200 then W = 1000 end
        local G, N = GAP, #f.kpi
        local cw = math.floor((W - GAP - G * (N - 1)) / N)
        for i, c in ipairs(f.kpi) do
            c.card:ClearAllPoints()
            c.card:SetPoint("TOPLEFT", (i - 1) * (cw + G), -GAP)
            c.card:SetSize(cw, f.KPI_H - GAP - 6)
        end
        if f.rankBtn then
            f.rankBtn.label:SetText(RR():RankFilterText())
            f.rankBtn:SetShown(isOfficer and true or false)
        end
        -- The span and the groups, right to left before the ranks (only officers see that one).
        f.spanBtn.label:SetText(string.format(L["Level: %s"], RR().SpanText(cap, RR():Span())))
        UI:SetSelected(f.groupBtn, RR():GroupByRole())
        f.groupBtn:ClearAllPoints()
        if isOfficer then
            f.groupBtn:SetPoint("RIGHT", f.rankBtn, "LEFT", -6, 0)
        else
            f.groupBtn:SetPoint("TOPRIGHT", -PAD, -8)
        end
        f.spanBtn:ClearAllPoints()
        f.spanBtn:SetPoint("RIGHT", f.groupBtn, "LEFT", -6, 0)
        f.kpi[1].val:SetText(tostring(#list))
        f.kpi[2].val:SetText(tostring(online))
        f.kpi[3].val:SetText(tostring(rT))
        f.kpi[4].val:SetText(tostring(rH))
        f.kpi[5].val:SetText(tostring(rD))
        f.kpi[6].val:SetText(tostring(gReady))

        child2:SetHeight(math.max(1, y))

        if #list == 0 then
            if not f.emptyFS then
                f.emptyFS = UI:CreateText(child2, "", 12, C.paperSoft.r, C.paperSoft.g, C.paperSoft.b)
                f.emptyFS:SetPoint("TOPLEFT", 6, -8)
            end
            f.emptyFS:SetText(RR():Span() > 0 and string.format(L["No members of level %s found."], RR().SpanText(cap, RR():Span()))
                or string.format(L["No level-%d members found."], cap))
            f.emptyFS:Show()
        elseif f.emptyFS then
            f.emptyFS:Hide()
        end
    end

    -- Live refresh on synced edits + when the tab is shown.
    -- IsVisible: the tab stays shown under a closed window (memory audit); OnShow refreshes it.
    if RR() then RR().uiRefresh = function() if panel:IsVisible() then f.Refresh() end end end
    panel:HookScript("OnShow", function() GuildOS:SafeCall(f.Refresh) end)

    return f.Refresh
end
