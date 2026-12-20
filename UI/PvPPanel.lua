----------------------------------------------------------------------
-- Guild OS - PvP board screen (issue #694, specs/pvp-board)
-- Chronicle › PvP: the season's world PvP. A head card with your numbers and the season's end, and three views by
-- pills: the leaderboard, the bounties (officers post and cancel them) and the nemeses. Drawn on parchment cards the
-- bank's way (UI.CardKit). Visual layer only: every number and change is GuildOS.PvPBoard's.
----------------------------------------------------------------------
local UI = GuildOS.UI
local L  = GuildOS.L
local SP = UI.SP
local Forms = GuildOS.Forms
local Compat = GuildOS.Compat
local CONFIRM_FOR = 4   -- seconds a Cancel stays armed as Confirm
local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }

local VIEWS = { { key = "board", label = "Leaderboard" }, { key = "bounties", label = "Bounties" }, { key = "nemesis", label = "Nemesis" } }

-- "8.83", "12": a K/D with at most two decimals, never "nan".
local function kdText(v)
    if v == math.floor(v) then return tostring(math.floor(v)) end
    return string.format("%.2f", v)
end
GuildOS.PvPKDText = kdText

function GuildOS:CreatePvPPanel(container, _win)
    local K = UI.CardKit
    local P = GuildOS.PvPBoard
    local st = { view = "board" }
    local board = K.newBoard(container, "PvP")
    local head = board:Card(L["World PvP"], { span = true })
    if not P then
        K.blurb(head, L["The PvP board is switched off. Turn it on in Settings > Modules."])
        return container
    end
    local seasonFS = K.blurb(head, "")
    K.blurb(head, L["Honorable kills in the open world count: battlegrounds and arenas do not. Points are kills plus bounty bonuses."],
        { size = SP.META })
    K.blurb(head, L["Deaths and nemeses are counted where the addon can read the combat log (TBC Anniversary). On WoW: Forever only kills and bounties count."],
        { size = SP.META, shown = function() return not GuildOS.PvPBoard.CountsDeaths() end })

    local top = K.kpiRow(head, { gap = SP.FIELD_GAP })
    local ptsChip = UI:CreateMetricChip(top, "—", L["Your points"])
    local posChip = UI:CreateMetricChip(top, "—", L["Your place"])
    local killChip = UI:CreateMetricChip(top, "—", L["Kills"])
    local kdChip = UI:CreateMetricChip(top, "—", L["K/D"])
    top.chips = { ptsChip, posChip, killChip, kdChip }
    -- The lead chip says the tier and the next step; its tooltip lists every tier's floor (#703 UX review).
    ptsChip:EnableMouse(true)
    ptsChip:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Tier"], 1, 1, 1)
        for i = #P.TIERS, 1, -1 do
            local t = P.TIERS[i]
            GameTooltip:AddDoubleLine(L[t.key], string.format(L["%d+ points"], t.at), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
        end
        GameTooltip:Show()
    end)
    ptsChip:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    top.buttons = {}
    local draw

    -- The views as pills.
    local pillRow = K.formRow(head, { gap = SP.SECTION })
    local pills = {}
    for _, v in ipairs(VIEWS) do
        local p = Forms:Pill(pillRow, L[v.label], v.key == st.view)
        p:SetHeight(SP.FIELD)
        p.key = v.key
        p:SetScript("OnClick", function()
            st.view = v.key
            for _, q in ipairs(pills) do Forms:SetOn(q, q.key == st.view) end
            draw()
            board:Layout()
        end)
        pills[#pills + 1] = p
    end
    pillRow.buttons = pills

    -- ── The leaderboard ──────────────────────────────────────────────
    local boardCard = board:Card(L["Leaderboard"], { fill = true, shown = function() return st.view == "board" end })
    local _, bcols = K.tableHead(boardCard, {
        { key = "pos", head = "#", w = 28, justify = "RIGHT", samples = { "999" } },
        { key = "who", head = L["Player"], grow = 2, min = 110 },
        { key = "tier", head = L["Tier"], w = 70, drop = 2, samples = { L["Champion"], L["Silver"] } },
        { key = "pts", head = L["Points"], w = 50, justify = "RIGHT", samples = { "9999" } },
        { key = "k", head = L["Kills"], w = 44, justify = "RIGHT", samples = { "9999" } },
        { key = "d", head = L["Deaths"], w = 48, justify = "RIGHT", samples = { "9999" }, drop = 3 },
        { key = "kd", head = L["K/D"], w = 44, justify = "RIGHT", samples = { "99.99" } },
        { key = "last", head = L["Last kill"], grow = 2, min = 110, drop = 1 },
    }, { gap = SP.SECTION })
    local bby = bcols.by
    local bList = K.listBody(boardCard, K.ROW_H, function(row)
        for _, k in ipairs({ "pos", "who", "tier", "pts", "k", "d", "kd", "last" }) do
            row[k] = UI:CreateText(row, "", k == "who" and 12 or 11)
            if k ~= "who" and k ~= "tier" and k ~= "last" then GuildOS:ApplyFont(row[k], 11, "tableNum") end
        end
        row:SetScript("OnEnter", function(self)
            self.hl:Show()
            local r = self.data
            if not (r and GameTooltip) then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(K.shortName(P.NameOf(r.key)), 1, 1, 1)
            GameTooltip:AddLine(L[r.tier], 1, 0.82, 0)
            GameTooltip:AddLine(string.format(L["%d kills + %d bounty points = %d points"], r.k, r.b, r.pts), 0.8, 0.8, 0.8)
            if r.lk then GameTooltip:AddLine(string.format(L["Last kill: %s, %s"], r.lk, GuildOS:TimeAgo(r.lt or 0)), 0.8, 0.8, 0.8) end
            GameTooltip:Show()
        end)
    end, function(row, r)
        if row.colsV ~= bcols.v then
            row.colsV = bcols.v
            for _, k in ipairs({ "pos", "who", "tier", "pts", "k", "d", "kd", "last" }) do
                if bby[k].on then K.putCell(row[k], row, bby[k]) end
                row[k]:SetShown(bby[k].on)
            end
        end
        local name = P.NameOf(r.key)
        local cc = K.classColor(name, row)
        row.pos:SetText(tostring(r.pos))
        row.who:SetText(K.shortName(name) .. (r.me and (" " .. L["(you)"]) or ""))
        row.who:SetTextColor(cc.r, cc.g, cc.b)
        row.tier:SetText(L[r.tier])
        row.pts:SetText(tostring(r.pts))
        row.k:SetText(tostring(r.k))
        row.d:SetText(tostring(r.d))
        row.kd:SetText(kdText(r.kd))
        row.last:SetText(r.lk and string.format("%s · %s", r.lk, GuildOS:TimeAgo(r.lt or 0)) or "—")
    end, "P")
    bcols.onLayout = function() bList:Update() end

    -- ── The bounties ─────────────────────────────────────────────────
    local bountyCard = board:Card(L["Bounties"], { fill = true, shown = function() return st.view == "bounties" end })
    K.blurb(bountyCard, string.format(L["An officer puts a bounty on an enemy. Each guildmate who kills them before it ends gets the bonus once. Bounties last %d days."], P.BOUNTY_DAYS),
        { size = SP.META })
    local form = K.formRow(bountyCard, { gap = SP.SECTION, shown = function() return GuildOS:IsOfficer() end })
    local target = form:Field(L["Enemy"], UI:CreateInput(form, 200, SP.FIELD, { placeholder = L["Their name, as the game shows it"], max = P.NAME_MAX }),
        { grow = 2, min = 160 })
    local ptsBox = form:Field(L["Bonus"], UI:CreateInput(form, 60, SP.FIELD, { numeric = true, max = 2, placeholder = "1-20" }), { min = 60 })
    local post = Forms:Button(form, L["Post bounty"], "primary")
    form.buttons = { post }
    local function submit()
        local b, why = P:PostBounty(target:GetText(), tonumber(ptsBox:GetText()) or 5)
        if not b then GuildOS:Print(why); return end
        target:SetText(""); ptsBox:SetText("")
        GuildOS:Print(string.format(L["Bounty on %s posted: +%d points."], b.t, b.pts))
    end
    post:SetScript("OnClick", submit)
    ptsBox:HookScript("OnEnterPressed", submit)
    local probe = K.buttonFor(bountyCard, { L["Cancel"], L["Confirm"] }, nil, SP.HIT)
    local actW = math.ceil(probe:GetWidth())
    probe:Hide()
    local _, ncols = K.tableHead(bountyCard, {
        { key = "t", head = L["Enemy"], grow = 2, min = 110 },
        { key = "pts", head = L["Bonus"], w = 50, justify = "RIGHT", samples = { "+20" } },
        { key = "by", head = L["Posted by"], grow = 1, min = 90, drop = 1 },
        { key = "til", head = L["Ends"], w = 90, samples = { "6d 23h" } },
        { key = "act", w = actW },
    }, { gap = SP.SECTION })
    local nby = ncols.by
    local nList = K.listBody(bountyCard, K.ROW_H, function(row)
        for _, k in ipairs({ "t", "pts", "by", "til" }) do row[k] = UI:CreateText(row, "", k == "t" and 12 or 11) end
        row.act = K.buttonFor(row, { L["Cancel"], L["Confirm"] }, nil, SP.HIT)
        -- Cancelling is one-way: the first click turns the button into Confirm for CONFIRM_FOR seconds (#703 UX review).
        local function disarm()
            row.armed = nil
            row.act.label:SetText(L["Cancel"])
            UI:SetButtonVariant(row.act, "secondary")
        end
        row.disarm = disarm
        row.act:SetScript("OnClick", function()
            local b = row.data
            if not b then return end
            if row.armed == b.id then
                disarm()
                P:CancelBounty(b.id)
                return
            end
            row.armed = b.id
            row.act.label:SetText(L["Confirm"])
            UI:SetButtonVariant(row.act, "danger")
            local id = b.id
            Compat.After(CONFIRM_FOR, function() if row.armed == id then disarm() end end)
        end)
    end, function(row, b)
        if row.colsV ~= ncols.v then
            row.colsV = ncols.v
            for _, k in ipairs({ "t", "pts", "by", "til" }) do
                if nby[k].on then K.putCell(row[k], row, nby[k]) end
                row[k]:SetShown(nby[k].on)
            end
            row.act:ClearAllPoints()
            row.act:SetPoint("RIGHT", row, "LEFT", nby.act.x + nby.act.cw, 0)
        end
        if row.armed and row.armed ~= b.id then row.disarm() end
        local mine = P:Mine().claimed[b.id]
        row.t:SetText(b.t .. (mine and (" · " .. L["claimed by you"]) or ""))
        row.pts:SetText("+" .. tostring(b.pts))
        row.by:SetText(b.by and K.shortName(b.by) or "?")
        local left = math.max(0, b.til - GetServerTime())
        row.til:SetText(left >= 86400 and string.format(L["%dd %dh"], math.floor(left / 86400), math.floor(left % 86400 / 3600))
            or string.format(L["%dh"], math.ceil(left / 3600)))
        row.act:SetShown(GuildOS:IsOfficer())
    end, "B")
    ncols.onLayout = function() nList:Update() end

    -- ── The nemeses ──────────────────────────────────────────────────
    local nemCard = board:Card(L["Nemesis"], { fill = true, shown = function() return st.view == "nemesis" end })
    local myNemFS = K.blurb(nemCard, "")
    local _, mcols = K.tableHead(nemCard, {
        { key = "name", head = L["Enemy"], grow = 2, min = 110 },
        { key = "n", head = L["Kills on the guild"], w = 90, justify = "RIGHT", samples = { "9999" } },
        { key = "m", head = L["Members killed"], w = 90, justify = "RIGHT", samples = { "999" } },
    }, { gap = SP.SECTION })
    local mby = mcols.by
    local mList = K.listBody(nemCard, K.ROW_H, function(row)
        for _, k in ipairs({ "name", "n", "m" }) do row[k] = UI:CreateText(row, "", k == "name" and 12 or 11) end
    end, function(row, e)
        if row.colsV ~= mcols.v then
            row.colsV = mcols.v
            for _, k in ipairs({ "name", "n", "m" }) do
                if mby[k].on then K.putCell(row[k], row, mby[k]) end
                row[k]:SetShown(mby[k].on)
            end
        end
        row.name:SetText(e.name)
        row.n:SetText(tostring(e.n))
        row.m:SetText(tostring(e.members))
    end, "N")
    mcols.onLayout = function() mList:Update() end

    draw = function()
        local season = P.SeasonOf()
        local y, m = season:match("^(%d+)%-(%d+)$")
        local monthName = string.format("%s %s", L[MONTHS[tonumber(m)] or "?"] or m, y)
        local days = P.DaysLeft(season)
        seasonFS:SetText(string.format(L["Season: %s. Ends in %d days."], monthName, days))
        local rows = P:Leaderboard(season)
        local me
        for _, r in ipairs(rows) do if r.me then me = r end end
        local mine = P:MyLine(season)
        local myPts = mine.k + mine.b
        ptsChip:SetValue(tostring(myPts))
        local nextKey, gap = P.NextTier(myPts)
        ptsChip.label:SetText(nextKey and string.format(L["%s · %d to %s"], L[P.TierOf(myPts)], gap, L[nextKey])
            or L[P.TierOf(myPts)])
        posChip:SetValue(me and ("#" .. me.pos) or "—")
        killChip:SetValue(tostring(mine.k))
        kdChip:SetValue(P.CountsDeaths() and kdText(P.KD(mine.k, mine.d)) or "—")
        bList:SetData(rows)
        bList:ShowEmpty(#rows == 0 and L["No honorable kill in the open world this season yet. Yours count as they happen."] or nil)
        local bounties = P:Bounties()
        nList:SetData(bounties)
        nList:ShowEmpty(#bounties == 0 and (GuildOS:IsOfficer() and L["No open bounty. Put one on an enemy above."]
            or L["No open bounty. Officers post them here."]) or nil)
        local nem = P:Nemeses(season)
        mList:SetData(nem)
        mList:ShowEmpty(#nem == 0 and (P.CountsDeaths() and L["Nobody in the guild was killed by an enemy player this season."]
            or L["Nemeses need the combat log, which WoW: Forever does not give to addons."]) or nil)
        local mineNem = P:MyNemesis(season)
        myNemFS:SetText(mineNem and string.format(L["Your nemesis: %s, who killed you %d times."], mineNem[1], mineNem[2])
            or L["You have no nemesis this season."])
        for _, c in ipairs(top.chips) do K.fitChip(c) end
        board:Layout()
    end

    P.uiRefresh = function()
        if not container:IsVisible() then return end
        GuildOS:Coalesce("pvp.ui", 0.3, function() GuildOS:SafeCall(draw) end)
    end
    container:HookScript("OnShow", function() GuildOS:SafeCall(draw) end)
    GuildOS.pvpPanel = container
    GuildOS:SafeCall(draw)
    return container
end
