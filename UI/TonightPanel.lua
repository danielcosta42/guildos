----------------------------------------------------------------------
-- Guild OS - Tonight (Raids' first entry; specs/tonight, #604)
-- The next raid in one screen, so nobody has to know which tab holds each part of it: the raid (the
-- site's planned raid, else the calendar's), this player's answer, this player's task on each boss
-- (GuildOS.RaidPlan), the loot rule the raid plays by, and Sign up to a core. Beside it, while a roster
-- of the site is in hand, the Planned raid card that lived in Settings › Web: how many are coming, the
-- Iniciar raide button, Fit to plan, the standby and who needs a look. With no raid at all, an empty
-- state with one sentence and the way to the Calendar.
--
-- The data half (UI.Tonight) is frame-free, so tools/tonight.lua tests it without the window.
----------------------------------------------------------------------
local C_Timer = GuildOS.Timer or C_Timer   -- timed by /gos debug spikes (Core/Core.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
local C  = GuildOS.Colors
local L  = GuildOS.L

local Tonight = {}
UI.Tonight = Tonight

local GAP     = UI.GAP   -- between stacked lines
local SECTION = 20       -- over a later section title, for the rule UI:CreateSectionTitle draws 12px above it
local TITLE_H = 24       -- a section title and the gap under it
local BTN_H   = 24
local ROW_H   = 18
local CARD_PAD, CARD_TOP = 14, 40   -- a card's padding, and where its content starts under its title
local CARD_GAP    = UI.SP.GAP
local TWO_CARDS_W = 900             -- Settings' (UI/SettingsPanel.lua): two columns of cards from this width
local GROUP_GAP   = 0.5             -- seconds: a burst of group events refreshes the screen once

-- The cut for the standby and the needs-a-look lists. This is a column inside another panel, not a
-- roster browser: a standby of eight people is a question for the website, and the two names a raid
-- leader is about to call are the two at the top.
local LIST_ROWS = 5
-- This player's tasks: one line a boss, the rest in the raid plan.
local TASK_ROWS = 6
-- A roster of the site that started this long ago is last night's: the calendar's next raid is tonight's.
local STALE = 6 * 3600

local function now() return (GetServerTime and GetServerTime()) or time() end
local function clean(text)
    return GuildOS.SanitizeUserText and GuildOS:SanitizeUserText(text) or text
end

-- A countdown in the shape the Now cards had ("2d 4h", "4:12"), kept local.
local function fmtCountdown(dt)
    if dt <= 0 then return L["now"] end
    local d = math.floor(dt / 86400)
    local h = math.floor((dt % 86400) / 3600)
    local m = math.floor((dt % 3600) / 60)
    if d > 0 then return string.format(L["in %dd %dh"], d, h) end
    if h > 0 then return string.format(L["in %dh %dm"], h, m) end
    return string.format(L["in %dm"], math.max(1, m))
end

-- "WARRIOR" is a token, not a word. The client already holds the word, in the
-- player's own language, so nothing here needs translating.
local function className(token)
    if type(token) ~= "string" or token == "" then return "" end
    local names = _G.LOCALIZED_CLASS_NAMES_MALE
    return (names and names[token]) or token
end

----------------------------------------------------------------------
-- Data
----------------------------------------------------------------------

--- What the screen says about a roster, out of the v2 signup list.
---
--- Returns nil for a v1 payload, where `signups` is absent. Absent is not empty:
--- an older website sends no list at all, and reporting "0 declined" from that
--- would be an invention dressed as a measurement.
function Tonight.Summarise(roster)
    local list = roster and roster.signups
    if type(list) ~= "table" then return nil end

    -- Same answer the invite button acts on. Listing somebody under "the game has never
    -- seen this character" a second after inviting them off the guild roster is exactly
    -- the disagreement this screen exists to remove.
    local I = GuildOS.CompanionImport
    local rescued = (I and I.Rescued) and I:Rescued(roster) or {}

    local s = {
        size = tonumber(roster.size) or 0,
        coming = 0, tanks = 0, healers = 0, dps = 0,
        declined = 0, tentative = 0,
        standby = {}, look = {},
    }

    for _, p in ipairs(list) do
        if p.invite or rescued[p.name] then
            s.coming = s.coming + 1
            if p.slot == "TANK" then
                s.tanks = s.tanks + 1
            elseif p.slot == "HEALER" then
                s.healers = s.healers + 1
            else
                s.dps = s.dps + 1
            end
        elseif p.why == "wait" then
            s.standby[#s.standby + 1] = p
        elseif p.why == "unknown" or p.why == "pending" then
            -- The only two anybody can act on from here. Somebody who said no has
            -- already said no; that is not a surprise and it does not earn a row.
            s.look[#s.look + 1] = p
        elseif p.why == "tentative" then
            s.tentative = s.tentative + 1
        else
            -- "no" and "refused" together. From this chair they are one fact: not
            -- coming, and not waiting on anything that can be done tonight.
            s.declined = s.declined + 1
        end
    end

    table.sort(s.standby, function(a, b) return (a.wait or 99) < (b.wait or 99) end)
    return s
end

local function same(a, b)
    return type(a) == "string" and type(b) == "string" and a:lower() == b:lower()
end

--- This player's answer to a roster of the site: "yes", "wait", "tentative", "no", "pending", or nil
--- when the roster does not name them. Read as the calendar reads the site's sign-ups
--- (Calendar:SiteRaidsToShow): a no or a refusal first, then maybe, the standby, the approval.
function Tonight.SiteRsvp(roster)
    local me = GuildOS.Compat.PlayerName()
    if type(roster) ~= "table" or not me then return nil end
    local myKey = GuildOS.GetPlayerKey and GuildOS:GetPlayerKey(me) or nil
    local function mine(p)
        return type(p) == "table" and (same(p.name, me) or (p.key ~= nil and (p.key == myKey or same(p.key, me))))
    end
    if type(roster.signups) == "table" then
        for _, p in ipairs(roster.signups) do
            if mine(p) then
                if p.invite then return "yes" end
                if p.status == "no" or p.why == "refused" or p.why == "no" then return "no" end
                if p.status == "tentative" or p.why == "tentative" then return "tentative" end
                if p.why == "wait" then return "wait" end
                if p.why == "pending" then return "pending" end
                return "yes"
            end
        end
    end
    -- A v1 roster names only who is in it.
    for _, p in ipairs(roster.members or {}) do
        if mine(p) then return "yes" end
    end
    return nil
end

local RSVP_TEXT = {
    yes       = L["You're coming"],
    wait      = L["You're on the standby"],
    tentative = L["You said maybe"],
    no        = L["You said you're not coming"],
    pending   = L["Your sign-up waits for an officer's approval on the site"],
}

--- The line for an answer, and whether it is a warning; `site`: the raid is answered on the site, not here.
function Tonight.RsvpText(status, site)
    if RSVP_TEXT[status] then return RSVP_TEXT[status], status == "no" or status == "pending" end
    return site and L["You haven't signed up on the site yet"] or L["You haven't answered yet"], true
end

--- The next raid: { source = "site" | "calendar", title, when, rsvp, rsvpText, rsvpWarn, roster, event }, or nil
--- with no raid at all. The site's planned raid first (the roster the Iniciar raide button acts on, while it is not
--- last night's), unless the calendar holds an earlier raid that is not the site raid's own copy.
function Tonight:Raid(t)
    t = t or now()
    local I, cal, A = GuildOS.CompanionImport, GuildOS.Calendar, UI.Agora
    local roster = I and I:ActiveRoster()
    local start = roster and tonumber(roster.startsAt) or 0
    if roster and start > 0 and start < t - STALE then roster = nil end
    local ev = A and A:NextRaid()
    if ev and roster then
        local mirror = cal and cal.WebEventId and cal:WebEventId(roster) == ev.id
        if mirror or start <= 0 or (ev.when or 0) >= start then ev = nil end
    end
    if ev then
        local web = cal.IsWebEvent and cal:IsWebEvent(ev) or false
        local r = cal.MyRsvp and cal:MyRsvp(ev)
        local status = type(r) == "table" and r.status or nil
        local text, warn = Tonight.RsvpText(status, web)
        return { source = "calendar", event = ev, title = clean(ev.title or "?"), when = ev.when, web = web,
                 rsvp = status, role = type(r) == "table" and r.role or nil, rsvpText = text, rsvpWarn = warn }
    end
    if roster then
        local title = roster.title
        if not title or title == "" then title = roster.instance or "?" end
        local status = Tonight.SiteRsvp(roster)
        local text, warn = Tonight.RsvpText(status, true)
        return { source = "site", roster = roster, title = clean(title), when = start > 0 and start or nil,
                 rsvp = status, rsvpText = text, rsvpWarn = warn }
    end
    return nil
end

--- This player's tasks in the plan of the raid in hand, one { boss, text } a boss with a task, in the plan's order.
function Tonight:MyTasks()
    local P, out = GuildOS.RaidPlan, {}
    if not (P and P.Current and P:Current()) then return out end
    for _, boss in ipairs(P:Bosses()) do
        local lines = {}
        for _, a in ipairs(P:MyTasks(boss)) do lines[#lines + 1] = P:TaskLine(a) end
        if #lines > 0 then out[#out + 1] = { boss = clean(boss), text = clean(table.concat(lines, "; ")) } end
    end
    return out
end

--- The loot rule line: the raid's own (RaidPlan:LootRuleLine), else the rule in force for the guild. Text and
--- whether it is a warning; nil without the loot module.
function Tonight:LootLine()
    local P = GuildOS.RaidPlan
    local text, warn
    if P and P.LootRuleLine then text, warn = P:LootRuleLine() end
    if text then return text, warn end
    local LR = GuildOS.LootRule
    if not (LR and LR.Active and LR.ModelName) then return nil end
    local ok, rule = pcall(LR.Active, LR)
    if not ok or not rule then return nil end
    return string.format(L["Loot rule: %s (in force once the raid is on)"], LR:ModelName(rule)), false
end

--- What the screen says with no raid: the site's raids all another guild's say whose, else one sentence.
function Tonight:EmptyText()
    local I = GuildOS.CompanionImport
    local foreign = I and I.ForeignLine and I:ForeignLine()
    return foreign or L["No raid planned yet. The calendar shows what is coming."]
end

----------------------------------------------------------------------
-- The screen
----------------------------------------------------------------------
function GuildOS:CreateTonightPanel(parent, _win)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetAllPoints()

    local scroll, content = UI:CreateScrollFrame(panel, "GuildOSTonightScroll")
    scroll:SetAllPoints(panel)
    UI:BindScrollChildWidth(scroll, content)
    panel.scroll, panel.content = scroll, content

    local nightCard = UI:CreateCard(content, L["Tonight"])
    local raidCard  = UI:CreateCard(content, L["Planned raid"])
    local empty     = UI:CreateEmptyState(content, "?", 380)
    panel.cards = { night = nightCard, raid = raidCard, empty = empty }

    local INK, SOFT = C.paperInk, C.paperSoft
    local S = UI.STATUS_INK or {}
    local function paperText(card, size, c)
        c = c or INK
        local fs = UI:CreateText(card, "", size, c.r, c.g, c.b)
        fs:SetJustifyH("LEFT")
        return fs
    end
    local function sectionTitle(card, text)
        local fs = UI:CreateSectionTitle(card, text)
        if fs.rule then fs.rule:SetPoint("RIGHT", card, "RIGHT", -CARD_PAD, 0) end
        return fs
    end
    local function fitWidth(b) b:SetWidth(math.ceil(b.label:GetStringWidth() or 60) + 28) end

    ----------------------------------------------------------------
    -- TONIGHT: the raid, my answer, my tasks, the loot rule, my buttons
    ----------------------------------------------------------------
    local title = paperText(nightCard, UI.SP.BODY, INK)
    title:SetWordWrap(false)
    local when  = paperText(nightCard, UI.SP.META, SOFT)
    local rsvp  = paperText(nightCard, UI.SP.BODY, INK)
    rsvp:SetWordWrap(true)
    local tasksHead = sectionTitle(nightCard, L["Your tasks"])
    local taskRows = {}
    for i = 1, TASK_ROWS do
        local left, right = paperText(nightCard, UI.SP.META, INK), paperText(nightCard, UI.SP.META, SOFT)
        left:SetWordWrap(false)
        right:SetWordWrap(false)
        taskRows[i] = { left = left, right = right }
    end
    local tasksMore = paperText(nightCard, UI.SP.META, SOFT)
    local loot = paperText(nightCard, UI.SP.META, SOFT)
    loot:SetWordWrap(true)

    -- Any member signs up to a core: the Core Sign-up entry's action, which this button took.
    -- The screen's one primary while no planned raid shows (ui-ux-pro-max `primary-action`); beside the planned
    -- raid, Iniciar raide is, and this one is secondary (Refresh).
    local signupBtn = UI:CreateButton(nightCard, L["Sign up to a core"], 130, BTN_H)
    signupBtn:SetScript("OnClick", function()
        if GuildOS.ShowCoreSignupFrame then GuildOS:ShowCoreSignupFrame() end
    end)
    -- The night's plan from the site, of the raid in hand: notes, tasks and loot rules (issue #296).
    local planBtn = UI:CreateButton(nightCard, L["Raid plan"], 90, BTN_H)
    planBtn:SetScript("OnClick", function() GuildOS.RaidPlan:Show() end)
    -- A raid of the calendar is answered there.
    local calBtn = UI:CreateButton(nightCard, L["Open calendar"], 110, BTN_H)
    calBtn:SetScript("OnClick", function() UI:OpenWindow("guild", "calendar") end)
    for _, b in ipairs({ signupBtn, planBtn, calBtn }) do fitWidth(b) end
    -- A raid of the guild's own calendar is answered right here, as on the Calendar (Going, Tentative, Absent): the
    -- screen's primary while it is unanswered (ui-ux-pro-max `primary-action`). A site raid is answered on the site.
    local answerBtns = {}
    for _, a in ipairs({ { "yes", L["Going"] }, { "tentative", L["Tentative"] }, { "no", L["Absent"] } }) do
        local b = UI:CreateButton(nightCard, a[2], 70, BTN_H)
        fitWidth(b)
        b.status = a[1]
        b:SetScript("OnClick", function()
            local raid, cal = panel.raid, GuildOS.Calendar
            if raid and raid.event and cal and cal.Rsvp then cal:Rsvp(raid.event.id, b.status, raid.role) end
            panel:Refresh()
        end)
        answerBtns[#answerBtns + 1] = b
    end
    panel.buttons = { signup = signupBtn, plan = planBtn, calendar = calBtn, answer = answerBtns }
    -- The tour's Core sign-up step points here (Modules/Onboarding.lua).
    if UI.RegisterTourAnchor then UI:RegisterTourAnchor("tonight.signup", signupBtn) end

    ----------------------------------------------------------------
    -- PLANNED RAID: the roster of the site, for whoever leads it (from Settings › Web)
    ----------------------------------------------------------------
    -- How many are coming, at the card's title's right in the soft ink.
    local raidCount = paperText(raidCard, UI.SP.META, SOFT)
    raidCount:SetJustifyH("RIGHT")
    raidCount:SetPoint("TOPRIGHT", -CARD_PAD, -15)
    -- The composition, and the people who are not in it. Both are silent on a v1
    -- payload: an older site sends no `signups`, and inventing zeroes from that
    -- would report a raid nobody declined as one nobody wanted.
    local raidRoles = paperText(raidCard, UI.SP.META, SOFT)
    local raidOut   = paperText(raidCard, UI.SP.META, SOFT)

    -- Iniciar raide (issue #400): invite, convert, invite the rest and arrange, one click a step, on the raid of the
    -- window. The card's one primary. Under it, why it is off, or who was passed over for being offline (#371).
    local startBtn = UI:SetButtonVariant(UI:CreateRaidStepper(raidCard, {
        roster = function()
            local I = GuildOS.CompanionImport
            return I and I:ActiveRoster()
        end,
        note = function(roster)
            if not roster then return L["Import a roster first."] end
        end,
        -- A repaint between two Refreshes moves the rows under the line; Refresh lays out once on its own.
        paint = function()
            if panel:IsShown() and panel.Relayout and not panel.refreshing then panel:Relayout() end
        end,
        width = 160,
    }), "primary")
    local raidWhy = startBtn.why
    raidWhy:SetTextColor(SOFT.r, SOFT.g, SOFT.b)
    -- The roster pasted by hand, or another of the site's (the import popup), while publishing is on.
    local bringBtn = UI:CreateButton(raidCard, L["Bring roster"], 110, BTN_H)
    -- On while it cannot run, saying why at the click (ui-ux-pro-max `submit-not-pre-disabled`); the tooltip says it
    -- before.
    -- The refusal shows under the buttons that were clicked, not in chat (#597's status line, `persistent-errors`).
    local raidStatus = UI:CreateStatusLine(raidCard, UI.SP.META)
    local emptyStatus = UI:CreateStatusLine(content, UI.SP.META)
    local function relayoutOnChange() if panel.Relayout then panel:Relayout() end end
    raidStatus.onChange, emptyStatus.onChange = relayoutOnChange, relayoutOnChange
    panel.status = { raid = raidStatus, empty = emptyStatus }
    local function bringFrom(line)
        return function()
            local co = GuildOS.Companion
            if not (co and co:IsEnabled()) then line:Fail(L["Turn publishing on first."], true); return end
            line:Clear()
            GuildOS:ShowImportPopup()
        end
    end
    bringBtn:SetScript("OnClick", bringFrom(raidStatus))
    -- Out of the group whoever is not in the plan, after a confirmation naming them (issue #292).
    local trimBtn = UI:CreateButton(raidCard, L["Fit to plan"], 100, BTN_H)
    trimBtn:SetScript("OnClick", function()
        local I = GuildOS.CompanionImport
        local ok, why = false, nil
        if I then ok, why = I:CanTrim() end
        if not ok then raidStatus:Fail(why or L["Everyone in the group is in the plan."], true); return end
        raidStatus:Clear()
        I:AskTrim()
        panel:Refresh()
    end)
    for _, b in ipairs({ bringBtn, trimBtn }) do fitWidth(b) end
    panel.buttons.start, panel.buttons.bring, panel.buttons.trim = startBtn, bringBtn, trimBtn

    -- Two fixed pools rather than frames created per refresh: this screen redraws every ten seconds while it
    -- is open, and a raid roster that allocates on a ticker is a garbage collector pause during a pull.
    local function makeList(headText)
        -- Zeroed, not nil: a resize can reach Relayout before the first Refresh has ever run.
        local list = { head = sectionTitle(raidCard, headText), rows = {}, shown = 0, rest = 0 }
        for i = 1, LIST_ROWS do
            local left  = paperText(raidCard, UI.SP.META, INK)
            local right = paperText(raidCard, UI.SP.META, SOFT)
            left:SetWordWrap(false)
            right:SetWordWrap(false)
            list.rows[i] = { left = left, right = right }
        end
        list.more = paperText(raidCard, UI.SP.META, SOFT)
        return list
    end
    local standby = makeList(L["Standby"])
    local look    = makeList(L["Needs a look"])
    for _, list in ipairs({ standby, look }) do
        list.head:Hide()
        list.head.rule:Hide()
        list.more:Hide()
        for _, row in ipairs(list.rows) do row.left:Hide(); row.right:Hide() end
    end

    -- Under the empty state: the two things that need no raid (signing up to a core, bringing a roster).
    local emptySignup = UI:SetButtonVariant(UI:CreateButton(content, L["Sign up to a core"], 130, BTN_H), "ghost")
    emptySignup:SetScript("OnClick", function()
        if GuildOS.ShowCoreSignupFrame then GuildOS:ShowCoreSignupFrame() end
    end)
    local emptyBring = UI:SetButtonVariant(UI:CreateButton(content, L["Bring roster"], 110, BTN_H), "ghost")
    emptyBring:SetScript("OnClick", bringFrom(emptyStatus))
    for _, b in ipairs({ emptySignup, emptyBring }) do fitWidth(b) end
    panel.buttons.emptySignup, panel.buttons.emptyBring = emptySignup, emptyBring

    ----------------------------------------------------------------
    -- Refresh: recompute every state, then lay out what is visible.
    ----------------------------------------------------------------

    --- lines is an array of { leftText, rightText }. Everything past LIST_ROWS
    --- becomes one "+N on the site", because the site is where the rest of them
    --- can actually be dealt with.
    local function fillList(list, lines)
        local shown = math.min(#lines, LIST_ROWS)
        for i = 1, LIST_ROWS do
            local row = list.rows[i]
            if i <= shown then
                row.left:SetText(lines[i][1] or "")
                row.right:SetText(lines[i][2] or "")
            end
            row.left:SetShown(i <= shown)
            row.right:SetShown(i <= shown)
        end
        local rest = #lines - shown
        list.more:SetText(rest > 0 and string.format(L["+%d on the site"], rest) or "")
        list.more:SetShown(rest > 0)
        list.head:SetShown(#lines > 0)
        list.head.rule:SetShown(#lines > 0)
        list.shown, list.rest = shown, rest
    end

    function panel:Refresh()
        local co = GuildOS.Companion
        local publishing = (co and co:IsEnabled()) and true or false
        local raid = Tonight:Raid()
        self.raid = raid
        local site = raid ~= nil and raid.source == "site"

        -- The empty state: one sentence and the way to the Calendar.
        if not raid then
            empty:Set(Tonight:EmptyText(), L["Open calendar"], function() UI:OpenWindow("guild", "calendar") end)
        end

        -- Tonight
        local tasks = {}
        if raid then
            title:SetText(raid.title)
            if raid.when then
                when:SetText(string.format("%s · %s", GuildOS:LocalDate("%a %H:%M", raid.when),
                    fmtCountdown(raid.when - now())))
            else
                when:SetText("")
            end
            rsvp:SetText(raid.rsvpText)
            local ink = raid.rsvpWarn and (S.warn or C.warn) or INK
            rsvp:SetTextColor(ink.r, ink.g, ink.b)
            if site then tasks = Tonight:MyTasks() end
            local lootText, lootWarn = Tonight:LootLine()
            loot:SetText(lootText or "")
            local lc = lootWarn and (S.warn or C.warn) or SOFT
            loot:SetTextColor(lc.r, lc.g, lc.b)
        end
        local shownTasks = math.min(#tasks, TASK_ROWS)
        for i = 1, TASK_ROWS do
            local row = taskRows[i]
            if i <= shownTasks then
                row.left:SetText(tasks[i].boss)
                row.right:SetText(tasks[i].text)
            end
            row.left:SetShown(i <= shownTasks)
            row.right:SetShown(i <= shownTasks)
        end
        tasksMore:SetText(#tasks > shownTasks and string.format(L["+%d in the raid plan"], #tasks - shownTasks) or "")
        self.taskCount = shownTasks
        local answering = raid ~= nil and raid.source == "calendar" and not raid.web
        for _, b in ipairs(answerBtns) do
            b:SetShown(answering)
            -- Unanswered: Going is the primary; answered: the answer given is marked, as on the Calendar.
            local primary = answering and ((raid.rsvp == nil and b.status == "yes") or raid.rsvp == b.status)
            UI:SetButtonVariant(b, primary and "primary" or "secondary")
        end
        self.answering = answering
        local plan = site and GuildOS.RaidPlan and GuildOS.RaidPlan.Current and GuildOS.RaidPlan:Current()
        planBtn:SetShown(plan and true or false)
        calBtn:SetShown(raid ~= nil and not site)

        -- The planned raid, while a roster of the site is in hand.
        local roster = site and raid.roster or nil
        local sum
        if roster then
            sum = Tonight.Summarise(roster)
            if sum then
                -- The denominator is the point. "18 signed up" does not answer whether anybody is missing.
                raidCount:SetText(string.format(L["%d of %d coming"], sum.coming, sum.size))
                raidRoles:SetText(string.format(L["%d tanks · %d healers · %d dps"], sum.tanks, sum.healers, sum.dps))
                raidOut:SetText((sum.declined + sum.tentative) > 0
                    and string.format(L["%d declined · %d tentative"], sum.declined, sum.tentative) or "")
            else
                raidCount:SetText(string.format(L["%d signed up"], #(roster.members or {})))
                raidRoles:SetText("")
                raidOut:SetText("")
            end
        end
        local standbyLines, lookLines = {}, {}
        if sum then
            for _, p in ipairs(sum.standby) do
                standbyLines[#standbyLines + 1] = { string.format("%d  %s", p.wait or 0, p.name or "?"), className(p.class) }
            end
            for _, p in ipairs(sum.look) do
                lookLines[#lookLines + 1] = {
                    p.name or "?",
                    p.why == "pending" and L["waiting for your approval on the site"]
                        or L["the game has never seen this character"],
                }
            end
        end
        fillList(standby, standbyLines)
        fillList(look, lookLines)

        -- Default to refused: an enabled button that does nothing when clicked is the failure to avoid.
        -- Bring roster and Fit to plan stay on: their click says what stands in the way (ui-ux-pro-max
        -- `submit-not-pre-disabled`).
        UI:SetButtonVariant(signupBtn, (roster or answering) and "secondary" or "primary")
        emptyBring:SetShown(publishing and not raid)
        emptySignup:SetShown(not raid)
        -- Shown before the steppers paint: a hidden button is not painted (the first Refresh after a roster came).
        nightCard:SetShown(raid ~= nil)
        raidCard:SetShown(roster ~= nil)
        empty:SetShown(raid == nil)
        self.refreshing = true
        GuildOS:RefreshRaidSteppers()
        self.refreshing = nil

        -- Exposed so the tests can assert the contract: what shows, and a button that is off says why.
        self.state = {
            empty   = raid == nil,
            source  = raid and raid.source or nil,
            rsvp    = raid and raid.rsvpText or nil,
            tasks   = #tasks,
            loot    = loot:GetText() or "",
            reason  = raidWhy:GetText() or "",
            planned = roster ~= nil,
            enabled = { bring = publishing, start = startBtn:IsEnabled() and true or false },
        }
        self:Relayout()
    end

    ----------------------------------------------------------------
    -- Layout: Tonight and the planned raid side by side from TWO_CARDS_W, one under the other below it.
    ----------------------------------------------------------------
    function panel:Relayout(w, _h)
        w = w or UI:LaidWidth(parent)
        if not w or w < 1 then return end
        w = math.max(200, w - (UI.SCROLL_GUTTER or 0))
        content:SetWidth(w)
        local raid = self.raid
        local planned = raid ~= nil and raid.source == "site"
        nightCard:SetShown(raid ~= nil)
        raidCard:SetShown(planned)
        empty:SetShown(raid == nil)

        if not raid then
            empty:ClearAllPoints()
            empty:SetPoint("TOP", content, "TOP", 0, -24)
            local shown, total = {}, 0
            for _, b in ipairs({ emptySignup, emptyBring }) do
                if b:IsShown() then shown[#shown + 1] = b; total = total + b:GetWidth() + 6 end
            end
            local x = -math.floor((total - 6) / 2)
            for _, b in ipairs(shown) do
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", empty, "BOTTOM", x, -SECTION)
                x = x + b:GetWidth() + 6
            end
            self.contentHeight = 24 + (empty:GetHeight() or 160) + SECTION + BTN_H
            emptyStatus:ClearAllPoints()
            if emptyStatus:Active() then
                emptyStatus:SetPoint("TOP", empty, "BOTTOM", 0, -(SECTION + BTN_H + GAP))
                emptyStatus:SetWidth(380)
                self.contentHeight = self.contentHeight + GAP + math.max(ROW_H, math.ceil(emptyStatus:GetStringHeight() or 0) + 4)
            end
            content:SetHeight(self.contentHeight + 4)
            return
        end

        local two = planned and w >= TWO_CARDS_W
        local colW = two and math.floor((w - CARD_GAP) / 2) or w
        local inner = math.max(120, colW - 2 * CARD_PAD)

        local function place(card, region, y, dx)
            region:ClearAllPoints()
            region:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD + (dx or 0), -y)
        end
        local function textH(fs, min)
            return math.max(min or ROW_H, math.ceil(fs:GetStringHeight() or 0) + 4)
        end
        local function buttonRow(card, y, list)
            local x = 0
            for _, b in ipairs(list) do
                if b:IsShown() then
                    place(card, b, y, x)
                    x = x + (b:GetWidth() or 80) + 6
                end
            end
        end
        -- The name column is fixed rather than measured: two columns that reflow per row read as a ragged mess.
        local NAME_W = math.min(140, math.floor(inner * 0.38))
        local function rows(card, list, n, y)
            for i = 1, n do
                local row = list[i]
                place(card, row.left, y); row.left:SetWidth(NAME_W)
                place(card, row.right, y, NAME_W + 8)
                row.right:SetWidth(math.max(40, inner - NAME_W - 8))
                y = y + ROW_H
            end
            return y
        end

        -- Tonight
        local y = CARD_TOP
        place(nightCard, title, y); title:SetWidth(inner)
        y = y + ROW_H + 2
        when:SetShown((when:GetText() or "") ~= "")
        if when:IsShown() then
            place(nightCard, when, y); when:SetWidth(inner)
            y = y + ROW_H
        end
        y = y + GAP
        place(nightCard, rsvp, y); rsvp:SetWidth(inner)
        y = y + textH(rsvp)
        if self.answering then
            y = y + 4
            buttonRow(nightCard, y, answerBtns)
            y = y + BTN_H + 4
        end
        local nTasks = self.taskCount or 0
        tasksHead:SetShown(nTasks > 0)
        tasksHead.rule:SetShown(nTasks > 0)
        tasksMore:SetShown((tasksMore:GetText() or "") ~= "")
        if nTasks > 0 then
            y = y + SECTION
            place(nightCard, tasksHead, y)
            y = y + TITLE_H
            y = rows(nightCard, taskRows, nTasks, y)
            if tasksMore:IsShown() then
                place(nightCard, tasksMore, y); tasksMore:SetWidth(inner)
                y = y + ROW_H
            end
        end
        loot:SetShown((loot:GetText() or "") ~= "")
        if loot:IsShown() then
            y = y + GAP
            place(nightCard, loot, y); loot:SetWidth(inner)
            y = y + textH(loot)
        end
        y = y + GAP
        buttonRow(nightCard, y, { signupBtn, planBtn, calBtn })
        y = y + BTN_H + 4
        local hNight = y + CARD_PAD - 4

        -- The planned raid
        local hRaid = 0
        if planned then
            y = CARD_TOP
            raidRoles:SetShown((raidRoles:GetText() or "") ~= "")
            if raidRoles:IsShown() then
                place(raidCard, raidRoles, y); raidRoles:SetWidth(inner)
                y = y + ROW_H
            end
            raidOut:SetShown((raidOut:GetText() or "") ~= "")
            if raidOut:IsShown() then
                place(raidCard, raidOut, y); raidOut:SetWidth(inner)
                y = y + ROW_H
            end
            y = y + GAP
            -- Iniciar raide on a row of its own: its label grows with the step, and its reason line under it.
            place(raidCard, startBtn, y)
            y = y + BTN_H + 4
            place(raidCard, raidWhy, y); raidWhy:SetWidth(inner)
            y = y + textH(raidWhy) + 2
            buttonRow(raidCard, y, { bringBtn, trimBtn })
            y = y + BTN_H + 4
            if raidStatus:Active() then
                place(raidCard, raidStatus, y); raidStatus:SetWidth(inner)
                y = y + textH(raidStatus)
            end
            for _, list in ipairs({ standby, look }) do
                if list.shown > 0 or list.rest > 0 then
                    y = y + SECTION
                    place(raidCard, list.head, y)
                    y = y + TITLE_H
                    y = rows(raidCard, list.rows, list.shown, y)
                    if list.rest > 0 then
                        place(raidCard, list.more, y); list.more:SetWidth(inner)
                        y = y + ROW_H
                    end
                end
            end
            hRaid = y + CARD_PAD - 4
        end

        local function card(f, x, top, h)
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", content, "TOPLEFT", x, -top)
            f:SetSize(colW, h)
            return top + h + CARD_GAP
        end
        local yl = card(nightCard, 0, 2, hNight)
        local yr = yl
        if planned then
            yr = two and card(raidCard, colW + CARD_GAP, 2, hRaid) or card(raidCard, 0, yl, hRaid)
            if not two then yl = yr end
        end
        self.contentHeight = math.max(yl, yr)
        content:SetHeight(self.contentHeight + 4)
    end

    ----------------------------------------------------------------
    -- Live while shown: combat and group changes gate the raid buttons, and the countdown moves on its own.
    ----------------------------------------------------------------
    GuildOS.Compat.RegisterEvent(panel, "PLAYER_REGEN_DISABLED")
    GuildOS.Compat.RegisterEvent(panel, "PLAYER_REGEN_ENABLED")
    GuildOS.Compat.RegisterEvent(panel, "GROUP_ROSTER_UPDATE")
    -- IsVisible, not IsShown: the window and its tabs hide the panel's parent, never the panel (#449).
    local function visibleRefresh()
        if panel:IsVisible() then panel:Refresh() end
    end
    panel:SetScript("OnEvent", function(_, event)
        if event == "GROUP_ROSTER_UPDATE" then
            GuildOS:Coalesce("tonightpanel", GROUP_GAP, visibleRefresh)
        else
            visibleRefresh()
        end
    end)
    panel:SetScript("OnShow", function(self)
        self:Refresh()
        if self.__ticker then return end
        self.__ticker = C_Timer.NewTicker(10, function()
            if self:IsVisible() then
                self:Refresh()
            elseif self.__ticker then
                -- A safety net: OnHide already stops it when the parent hides.
                self.__ticker:Cancel(); self.__ticker = nil
            end
        end)
    end)
    panel:SetScript("OnHide", function(self)
        if self.__ticker then self.__ticker:Cancel(); self.__ticker = nil end
    end)

    UI:MakeResponsive(parent, function(_, w, h) panel:Relayout(w, h) end)

    return panel
end
