----------------------------------------------------------------------
-- GuildOS Lite - its page in the game's Options (issue #480)
-- Esc > Options > AddOns > GuildOS Lite: everything Lite lets you set, made only of the game's own controls (check
-- boxes, buttons, edit boxes, the GameFont objects). Registered at load (Compat.RegisterAddonOptions: Settings on
-- the newer clients, InterfaceOptions on the older), filled the first time it is shown and refreshed at every show.
-- /gos with no word opens it; every other /gos verb works as in the full addon.
--
--   Settings   the officer threshold, the modules Lite can switch, the minimap button, the date order, the guild's
--              minimum item level
--   guildos.me publishing on or off, when the export was last written, how old the companion's inbox is, who in
--              the guild runs GuildOS, and Copy export (/gos web)
--   Raid       the owner's Start raid step (RaidStart), Invite, Organize groups, Trim to plan, Raid plan, and the
--              box to paste a roster or cores code into (/gos roster)
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)

local CreateFrame = GuildOS.CountedCreateFrame
local L = GuildOS.L
local UI = GuildOS.UI
local Compat = GuildOS.Compat

local NAME = "GuildOS Lite"
local PAD, ROW = 16, 26

local panel = CreateFrame("Frame", "GuildOSLiteOptions", UIParent)
panel:Hide()
local category = Compat.RegisterAddonOptions(panel, NAME)

-- The switches Lite offers: a feature id (GuildOS:SetFeatureEnabled), and whether it waits for a /reload.
local FEATURES = {
    { id = "dkp",         label = L["DKP"],          reload = true },
    { id = "raidTracker", label = L["Raid Tracker"] },
    { id = "lootMaster",  label = L["Loot Master"] },
    { id = "journal",     label = L["Journal"],      reload = true },
    { id = "founding",    label = L["Founding"],     reload = true },
}

local function stamp(at)
    if not at or at <= 0 then return L["never"] end
    local dt = GetServerTime() - at
    if dt < 120 then return L["just now"] end
    return GuildOS:DateText(at, " %H:%M")
end

local function slash(verb)
    local run = SlashCmdList and SlashCmdList["GUILDOS"]
    if run then run(verb) end
end

local built
local refreshers = {}
local function onRefresh(fn) refreshers[#refreshers + 1] = fn end

local function build()
    built = true
    local scroll = CreateFrame("ScrollFrame", "GuildOSLiteOptionsScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -4)
    scroll:SetPoint("BOTTOMRIGHT", -28, 4)
    local c = CreateFrame("Frame", nil, scroll)
    c:SetSize(600, 900)
    scroll:SetScrollChild(c)
    UI:BindScrollChildWidth(scroll, c)
    local y = -PAD

    local function header(s)
        local fs = c:CreateFontString(nil, "OVERLAY", y == -PAD and "GameFontNormalLarge" or "GameFontNormal")
        fs:SetPoint("TOPLEFT", PAD, y)
        fs:SetText(s)
        y = y - (y == -PAD and 30 or 22)
        return fs
    end
    local function line(font)
        local fs = c:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", PAD + 4, y)
        fs:SetPoint("RIGHT", c, "RIGHT", -PAD, 0)
        fs:SetJustifyH("LEFT")
        y = y - 18
        return fs
    end
    local function check(label, get, set, note)
        local b = Compat.StockCheck(c, label)
        b:SetPoint("TOPLEFT", PAD, y)
        b:SetScript("OnClick", function(self)
            set(self:GetChecked() and true or false)
            if note then GuildOS:Print(label .. ":" .. L[" Reload UI to apply."]) end
            for _, fn in ipairs(refreshers) do GuildOS:SafeCall(fn) end
        end)
        onRefresh(function() b:SetChecked(get() and true or false) end)
        y = y - ROW
        return b
    end
    local function buttons(list)
        local x = PAD
        for _, spec in ipairs(list) do
            local b = UI:CreateButton(c, spec[1], spec.w or 130, 22)
            b:SetPoint("TOPLEFT", x, y)
            b:SetScript("OnClick", spec[2])
            x = x + (spec.w or 130) + 6
        end
        y = y - ROW - 4
    end

    header(NAME .. "  |cff888888" .. (GuildOS.VERSION or "") .. "|r")
    local intro = line("GameFontHighlight")
    intro:SetText(L["GuildOS Lite keeps your guild's data and guildos.me working, without the in-game screens. Type /gos to open this page."])
    y = y - 8

    -- ── Settings ──
    header(L["Settings"])
    local officerLabel = line("GameFontHighlight")
    local officerDD = UI:CreateDropdown(c, 220, 22)
    officerDD:SetPoint("TOPLEFT", PAD + 4, y)
    y = y - ROW
    officerDD.onSelect = function(_, n)
        if not GuildOS:SetOfficerMaxRank(n) then GuildOS:Print(L["|cffFF4444Officers only.|r"]) end
        for _, fn in ipairs(refreshers) do GuildOS:SafeCall(fn) end
    end
    onRefresh(function()
        local s = GuildOS.db and GuildOS.db.settings
        local max = (s and s.officerMaxRank) or 1
        local n = (GuildControlGetNumRanks and GuildControlGetNumRanks()) or 0
        local opts = {}
        for i = 0, math.max(0, n - 1) do
            opts[#opts + 1] = { value = i, text = string.format("0-%d: %s", i, GuildControlGetRankName(i + 1) or ("#" .. i)) }
        end
        officerDD:SetOptions(opts)
        officerDD:SetValue(max)
        officerLabel:SetText(L["Officer ranks (the guild's, set by an officer):"])
        if GuildOS:IsOfficer() then officerDD:Enable() else officerDD:Disable() end
    end)

    for _, ft in ipairs(FEATURES) do
        check(ft.label, function() return GuildOS:IsFeatureEnabled(ft.id) end,
            function(on) GuildOS:SetFeatureEnabled(ft.id, on) end, ft.reload)
    end
    check(L["Hide minimap button"], function()
        return type(GuildOSDB) == "table" and type(GuildOSDB.minimap) == "table" and GuildOSDB.minimap.hide == true
    end, function(on) GuildOS:SetMinimapShown(not on) end)
    check(L["Day first"] .. " (" .. L["DD/MM"] .. ")", function() return GuildOS:DayFirst() end,
        function(on) GuildOS:SetDayFirst(on) end)

    -- The game's guild window (Lite/GuildWindow.lua): the strip under it, and the allied guilds' tag in chat.
    local GW = GuildOS.LiteGuildWindow
    if GW then
        check(L["Show on the guild window (next raid, attendance)"], function() return GW:Mode() ~= "hidden" end,
            function(on) GW:SetMode(on and "min" or "hidden") end)
        local tagLabel = line("GameFontHighlight")
        tagLabel:SetText(L["Allied guild tag in chat:"])
        local tagDD = UI:CreateDropdown(c, 160, 22)
        tagDD:SetPoint("TOPLEFT", PAD + 4, y)
        y = y - ROW
        tagDD.onSelect = function(_, v) GW:SetTagStyle(v) end
        onRefresh(function()
            local opts = {}
            for _, t in ipairs(GW.TAGS) do opts[#opts + 1] = { value = t, text = GW.TagLabel(t) } end
            tagDD:SetOptions(opts)
            tagDD:SetValue(GW:TagStyle())
        end)
    end

    local R = GuildOS.Readiness
    if R and R.SetMinIlvl then
        local minLabel = line("GameFontHighlight")
        minLabel:SetText(L["The guild's minimum item level (0 clears it):"])
        local box = UI:CreateInput(c, 60, 22, { numeric = true, max = 3 })
        box:SetPoint("TOPLEFT", PAD + 10, y)
        local set = UI:CreateButton(c, L["Save"], 80, 22)
        set:SetPoint("LEFT", box, "RIGHT", 8, 0)
        local function apply()
            box:ClearFocus()
            if not R:SetMinIlvl(tonumber(box:GetText()) or 0) then GuildOS:Print(L["|cffFF4444Officers only.|r"]) end
            for _, fn in ipairs(refreshers) do GuildOS:SafeCall(fn) end
        end
        set:SetScript("OnClick", apply)
        box:SetScript("OnEnterPressed", apply)
        onRefresh(function() box:SetText(tostring(R:GetMinIlvl() or 0)) end)
        y = y - ROW - 6
    end

    -- ── guildos.me ──
    header("guildos.me")
    local Co = GuildOS.Companion
    if Co then
        check(L["Publish to guildos.me"], function() return Co:IsEnabled() end, function(on) Co:SetEnabled(on) end)
    end
    local written, inbox, health = line(), line(), line()
    onRefresh(function()
        written:SetText(string.format(L["Export written: %s"], stamp(type(GuildOSDB) == "table" and GuildOSDB.__companionAt or nil)))
        local I = GuildOS.CompanionImport
        local at = I and I:Ack()
        inbox:SetText(string.format(L["The companion's inbox: %s"], stamp(at)))
        local CS = GuildOS.CommSystem
        if CS and CS.GetSyncHealth and GuildOS.db then
            local rows, with, old = CS:GetSyncHealth()
            health:SetText(string.format(L["Sync: %d of %d members run GuildOS, %d on an older version."], with, #rows, old))
        else
            health:SetText("")
        end
    end)
    -- The family (site spec 127): it reaches this client from the companion's inbox or from an officer's GuildOS.
    local family = line()
    onRefresh(function()
        local F = GuildOS.Family
        local fam = F and GuildOS.db and F:Get()
        if not fam then
            family:SetText(L["Family: none heard yet. guildos.me sends it through the companion, or an officer's GuildOS relays it."])
        else
            family:SetText(string.format(L["Family: %s, %d guilds; its channel: %s."], fam.main or "?", #(fam.guilds or {}),
                F:ChannelIndex() and L["joined"] or L["not joined (/gos family join)"]))
        end
    end)
    buttons({ { L["Copy export"], function() GuildOS:ShowWebString() end },
              { L["Sync"], function() slash("sync") end, w = 90 } })

    -- ── Raid ──
    header(L["Raid"])
    local I = GuildOS.CompanionImport
    if UI.CreateRaidStepper and I then
        local go = UI:CreateRaidStepper(c, { roster = function() return I:ButtonRaid() end, width = 200, height = 22 })
        go:SetPoint("TOPLEFT", PAD, y)
        go.why:SetPoint("LEFT", go, "RIGHT", 10, 0)
        go.why:SetPoint("RIGHT", c, "RIGHT", -PAD, 0)
        y = y - ROW - 4
    end
    buttons({ { L["Invite all"], function() slash("roster invite") end, w = 110 },
              { L["Groups"], function() slash("roster groups") end, w = 110 },
              { L["Trim to plan"], function() slash("roster trim") end, w = 110 },
              { L["Raid plan"], function() slash("roster plan") end, w = 110 } })
    buttons({ { L["Paste a roster or cores code"], function() GuildOS:ShowImportPopup() end, w = 230 } })

    -- ── Officers: what the site cannot write (attendance penalties, points, warnings) and the join requests ──
    header(L["Officers"])
    local offNote = line()
    onRefresh(function() offNote:SetText(GuildOS:IsOfficer() and "" or L["|cffFF4444Officers only.|r"]) end)

    -- The pool or scope picked: "" the guild's, else a core's name.
    local function scopes()
        local opts = { { value = "", text = L["Guild"] } }
        local names = {}
        for name in pairs(GuildOS.db and GuildOS.db.cores or {}) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do opts[#opts + 1] = { value = name, text = name } end
        return opts
    end
    local function label(s2, x)
        local fs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", x or PAD, y)
        fs:SetText(s2)
        return fs
    end

    -- Attendance penalties (CoreManager:SetPenalty: stamped and synced to the other officers and the site).
    local CM = GuildOS.CoreManager
    if CM and CM.SetPenalty then
        line("GameFontNormalSmall"):SetText(L["Attendance penalties (%)"])
        local scopeDD = UI:CreateDropdown(c, 180, 22)
        scopeDD:SetPoint("TOPLEFT", PAD + 4, y)
        y = y - ROW
        local KEYS = { { "LATE", L["Late"] }, { "LEFT_EARLY", L["Left early"] } }
        if GuildOS.ConsumableChecker then KEYS[#KEYS + 1] = { "NO_CONSUMES", L["No consumables"] } end
        local boxes, x = {}, PAD + 4
        for _, k in ipairs(KEYS) do
            label(k[2], x)
            local box = UI:CreateInput(c, 50, 22, { numeric = true, max = 3 })
            box:SetPoint("TOPLEFT", x + 6, y - 14)
            boxes[k[1]] = box
            x = x + 110
        end
        local save = UI:CreateButton(c, L["Save"], 80, 22)
        save:SetPoint("TOPLEFT", x, y - 14)
        y = y - ROW - 18
        local function load()
            local p = CM:GetPenalties(scopeDD:GetValue() or "")
            for key, box in pairs(boxes) do box:SetText(tostring(p[key] or 0)) end
        end
        scopeDD.onSelect = load
        save:SetScript("OnClick", function()
            if not GuildOS:IsOfficer() then GuildOS:Print(L["|cffFF4444Officers only.|r"]); return end
            for key, box in pairs(boxes) do
                local v = tonumber(box:GetText())
                if v then CM:SetPenalty(key, v, scopeDD:GetValue() or "") end
                box:ClearFocus()
            end
            load()
            GuildOS:Print(L["Attendance penalties saved."])
        end)
        onRefresh(function()
            local was = scopeDD:GetValue()
            scopeDD:SetOptions(scopes())
            scopeDD:SetValue(was or "")
            load()
        end)
    end

    -- Points (Points:AwardRow in the pool picked, as the Loot window's Accounts tab gives them).
    local P = GuildOS.Points
    if P then
        line("GameFontNormalSmall"):SetText(L["Points"])
        local poolDD = UI:CreateDropdown(c, 180, 22)
        poolDD:SetPoint("TOPLEFT", PAD + 4, y)
        y = y - ROW
        label(L["Player"], PAD + 4); label(L["Points (+/-)"], PAD + 160); label(L["Reason"], PAD + 250)
        local who = UI:CreateInput(c, 140, 22, { max = 48 })
        who:SetPoint("TOPLEFT", PAD + 10, y - 14)
        local amount = UI:CreateInput(c, 70, 22, { max = 7 })
        amount:SetPoint("TOPLEFT", PAD + 166, y - 14)
        local reason = UI:CreateInput(c, 150, 22, { max = 60 })
        reason:SetPoint("TOPLEFT", PAD + 256, y - 14)
        local apply = UI:CreateButton(c, L["Apply"], 80, 22)
        apply:SetPoint("TOPLEFT", PAD + 414, y - 14)
        y = y - ROW - 18
        local balance = line()
        local function scope() return poolDD:GetValue() or "" end
        local function showBalance()
            local name = strtrim(who:GetText() or "")
            if name == "" or not GuildOS.db then balance:SetText(""); return end
            local ok, v = pcall(P.InCore, P, scope(), P.Get, P, P:KeyOf(name))
            balance:SetText(ok and string.format(L["%s has %s points in this pool."], name, tostring(v or 0)) or "")
        end
        who:HookScript("OnTextChanged", showBalance)
        poolDD.onSelect = showBalance
        apply:SetScript("OnClick", function()
            local n = tonumber(amount:GetText())
            if not n or n == 0 then GuildOS:Print(L["Type how many points."]); return end
            local e, why = P:InCore(scope(), P.AwardRow, P, { name = who:GetText(), amount = math.abs(n),
                note = reason:GetText(), charge = n < 0 })
            if e then
                GuildOS:Print(string.format(L["%s: %+d points (%s)"], e.name or who:GetText(), e.delta or n, e.reason or ""))
                amount:SetText(""); reason:SetText("")
            elseif why == "name" then
                GuildOS:Print(L["Type who first."])
            end
            showBalance()
        end)
        onRefresh(function()
            local was = poolDD:GetValue()
            poolDD:SetOptions(scopes())
            poolDD:SetValue(was or "")
            showBalance()
        end)
    end

    -- A warning (Discipline): the member and the reason, then the Warn window (as /gos warn).
    local D = GuildOS.Discipline
    if D then
        line("GameFontNormalSmall"):SetText(L["Warn a member"])
        local who = UI:CreateInput(c, 140, 22, { max = 48 })
        who:SetPoint("TOPLEFT", PAD + 10, y)
        local why = UI:CreateDropdown(c, 180, 22)
        why:SetPoint("TOPLEFT", PAD + 166, y)
        local reasons = {}
        for _, r in ipairs(D.REASONS) do reasons[#reasons + 1] = { value = r, text = D.ReasonText(r) } end
        why:SetOptions(reasons)
        why:SetValue("conduct")
        local go = UI:CreateButton(c, L["Warn"], 80, 22)
        go:SetPoint("TOPLEFT", PAD + 356, y)
        y = y - ROW - 4
        go:SetScript("OnClick", function()
            local name = strtrim(who:GetText() or "")
            local key, shown = GuildOS:RosterKey(name)
            if not key then GuildOS:Print(string.format(L["%s is not on the guild roster."], name)); return end
            GuildOS:ShowWarnDialog(key, shown or name, { reason = why:GetValue() })
        end)
    end

    -- The join requests (JoinRequests): who asked, Invite and Decline.
    local JR = GuildOS.JoinRequests
    if JR then
        line("GameFontNormalSmall"):SetText(L["Join requests"])
        local rows = {}
        for i = 1, 5 do
            local r = CreateFrame("Frame", nil, c)
            r:SetSize(560, 22)
            r:SetPoint("TOPLEFT", PAD + 4, y)
            r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            r.text:SetPoint("LEFT", 0, 0)
            r.text:SetWidth(360)
            r.text:SetJustifyH("LEFT")
            r.invite = UI:CreateButton(r, L["Invite"], 80, 20)
            r.invite:SetPoint("LEFT", 370, 0)
            r.decline = UI:CreateButton(r, L["Decline"], 80, 20)
            r.decline:SetPoint("LEFT", r.invite, "RIGHT", 6, 0)
            rows[i] = r
            y = y - 24
        end
        local none = line()
        local function fill()
            local list = JR:List() or {}
            none:SetText(#list == 0 and L["Nobody has asked to join yet."] or "")
            for i, r in ipairs(rows) do
                local q = list[i]
                r:SetShown(q ~= nil)
                if q then
                    r.text:SetText(string.format("%s  %s %s  %s", q.character or "?", q.class or "", q.level or "",
                        q.status == "open" and "" or ("(" .. tostring(q.status) .. ")")))
                    local open = q.status == "open"
                    r.invite:SetShown(open); r.decline:SetShown(open and JR:CanDecide())
                    r.invite:SetEnabled(open and JR:CanInvite(q.id))
                    r.invite:SetScript("OnClick", function() JR:Invite(q.id); fill() end)
                    r.decline:SetScript("OnClick", function() JR:Decide(q.id, "declined"); fill() end)
                end
            end
        end
        JR:Listen(function() if panel:IsVisible() then GuildOS:SafeCall(fill) end end)
        onRefresh(function() GuildOS:SafeCall(JR.Refresh, JR); fill() end)
    end
    c:SetHeight(-y + PAD)
end

panel:SetScript("OnShow", function()
    if not built then GuildOS:SafeCall(build) end
    for _, fn in ipairs(refreshers) do GuildOS:SafeCall(fn) end
end)

--- Opens Lite's page of the game's Options; where the client cannot, says where it is.
function GuildOS:OpenLiteOptions()
    if InCombatLockdown() or not Compat.OpenAddonOptions(category) then
        self:Print(L["GuildOS Lite's settings: Esc > Options > AddOns > GuildOS Lite."])
    end
end

-- Lite has no window: what opened it (a bare /gos) opens the Options page.
function GuildOS:ToggleRoster() self:OpenLiteOptions() end
