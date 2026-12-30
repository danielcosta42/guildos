----------------------------------------------------------------------
-- Guild OS - Web panel
-- The web companion's four slash commands, as buttons that explain
-- themselves. A disabled button says why in its tooltip and prints its
-- reason underneath rather than making you click and then read the
-- refusal in chat. Drawn as Settings (#449): each section a parchment
-- card, Publishing and First time? side by side, the actions a row of buttons.
-- The planned raid moved to Raids › Tonight (UI/TonightPanel.lua, #604).
--
-- What this panel may claim is bounded by what the addon can know: it
-- writes GuildOSDB.__companion at logout and the Go companion forwards
-- it. The addon never sees the send, so this still says "written" about
-- its own half — but the companion now leaves what the site answered in
-- the inbox, and that line is allowed to say "the site has it".
----------------------------------------------------------------------
local C_Timer = GuildOS.Timer or C_Timer   -- timed by /gos debug spikes (Core/Core.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local UI = GuildOS.UI
local C  = GuildOS.Colors
local L  = GuildOS.L

local SITE    = "guildos.me"
local GAP     = UI.GAP   -- between stacked lines
local BTN_H   = 24
local ROW_H   = 18
local CARD_PAD, CARD_TOP = 14, 40   -- a card's padding, and where its content starts under its title
local CARD_GAP    = UI.SP.GAP
local TWO_CARDS_W = 900             -- Settings' (UI/SettingsPanel.lua): two columns of cards from this width

-- How old the companion's last word can be before it is worth saying something.
--
-- Days rather than hours, and deliberately generous: the game reads Inbox.lua
-- when the client loads, so somebody logged in all evening is looking at a value
-- that was already hours old when they saw it. The companion refreshes it every
-- hour while it can reach the site, so three days means three days of failing.
local ACK_STALE = 3 * 24 * 60 * 60

local function stamp(at)
    if not at or at <= 0 then return L["never"] end
    local dt = (GetServerTime() or time()) - at
    if dt < 120 then return L["just now"] end
    return GuildOS:DateText(at, " %H:%M")
end

local function writtenAgo()
    return stamp(GuildOSDB and GuildOSDB.__companionAt)
end

----------------------------------------------------------------------
-- Can the reload-to-publish button run? Same shape as the import
-- predicates in Modules/CompanionImport.lua, and for the same reason:
-- the button and the action must not disagree about the rule.
----------------------------------------------------------------------
local function canPublishNow()
    local co = GuildOS.Companion
    if not (co and co:IsEnabled()) then return false, L["Turn publishing on first."] end
    if InCombatLockdown() then return false, L["Can't reload during combat."] end
    -- A reload before the export is ready writes nothing; and where none can come, waiting is not the answer.
    local blocked = co:Blocked()
    if blocked then return false, blocked end
    if not co:IsReady() then return false, L["The roster is still being prepared. Stay out of combat for a minute or two."] end
    return true
end

----------------------------------------------------------------------
-- The Iniciar raide button (issue #400; specs/115 in guildos-web)
--
-- One stepper wherever it sits: the owner's prompt, the Now tab's next
-- raid and this tab. Its label is RaidStart:Next's and its click is
-- RaidStart:Click, so the three can never say different things. Next
-- reads the guild roster, so it is never asked from OnUpdate: on the
-- group, combat and roster events, after a click, and every STEP_TICK
-- seconds while one of them is on screen. A step that cannot run now
-- (invites awaiting their answer, combat, somebody else's group) leaves
-- the button greyed with the reason under it, never hidden.
----------------------------------------------------------------------
local STEP_TICK = 5   -- seconds between repaints while a button shows: an invite's minute runs out, people log in
local STEP_GAP  = 1   -- seconds: a burst of group events repaints once
local STEP_EVENTS = { "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GUILD_ROSTER_UPDATE" }

local steppers, stepTicker, stepEvents = {}, nil, nil

local function anyStepperShown()
    for _, s in ipairs(steppers) do
        if s.btn:IsVisible() then return true end
    end
    return false
end

-- Paints one button from its step: the label, on or off, and the line under it (why it is off, or who was passed
-- over for being offline). `cache` holds the steps read in this pass, by roster: two buttons on one raid read once.
local function paintStepper(s, cache)
    local RS, I = GuildOS.RaidStart, GuildOS.CompanionImport
    local roster = s.roster()
    local step = roster and cache[roster]
    if not step then
        step = RS and RS:Next(roster) or { kind = "blocked", label = L["Start raid"] }
        if roster then cache[roster] = step end
    end
    s.btn.label:SetText(step.label or L["Start raid"])
    -- Ready is a click only where the host gives it one (the prompt closes); elsewhere it is a state.
    if step.kind ~= "blocked" and (step.kind ~= "done" or s.done) then s.btn:Enable() else s.btn:Disable() end
    -- The host may know better what to say (the Web tab with nothing loaded: what to do about it).
    local note = s.note and s.note(roster)
    s.why:SetText(note or (step.kind == "blocked" and step.reason) or (I and I.OfflineLine(step.offline)) or "")
    if s.paint then s.paint(step) end
end

--- Repaints every Iniciar raide button on screen and, while one is, asks the server for a fresh guild roster
--- (RaidStart:AskGuildRoster, at most every 30 seconds). With none on screen the ticker stops.
function GuildOS:RefreshRaidSteppers()
    local cache, shown = {}, false
    for _, s in ipairs(steppers) do
        if s.btn:IsVisible() then
            shown = true
            paintStepper(s, cache)
        end
    end
    if shown and GuildOS.RaidStart then GuildOS.RaidStart:AskGuildRoster() end
    if not shown and stepTicker then
        stepTicker:Cancel()
        stepTicker = nil
    end
end

local function startStepTicker()
    if stepTicker then return end
    stepTicker = GuildOS.Compat.NewTicker(STEP_TICK, function() GuildOS:RefreshRaidSteppers() end)
end

-- The click: the step and its lines in chat (RaidStart:Click, which repaints every button); "Raid ready" does what
-- its host gave it to.
local function stepperClick(s)
    if not GuildOS.RaidStart then return end
    local result = GuildOS.RaidStart:Click(s.roster())
    if result.kind == "done" and s.done then s.done() end
end

--- An Iniciar raide button on `parent`. opts: roster (a function: the roster it acts on), done (a function: what a
--- click on "Raid ready" does; without it the button is off once the raid is ready), note (a function(roster): a line
--- to say under the button in place of the step's, or nil), paint (a function(step): the host's own lines, repainted
--- with it), width, height. Returns the button; the line under it is btn.why, for the host to place.
function UI:CreateRaidStepper(parent, opts)
    local btn = UI:CreateButton(parent, L["Start raid"], opts.width or 150, opts.height or BTN_H)
    local why = UI:CreateText(parent, "", UI.SP.META, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    why:SetJustifyH("LEFT")
    why:SetWordWrap(true)
    btn.why = why
    local s = { btn = btn, why = why, roster = opts.roster, done = opts.done, note = opts.note, paint = opts.paint }
    steppers[#steppers + 1] = s
    btn:SetScript("OnClick", function() stepperClick(s) end)
    btn:HookScript("OnShow", function()
        paintStepper(s, {})
        if GuildOS.RaidStart then GuildOS.RaidStart:AskGuildRoster() end
        startStepTicker()
    end)
    if not stepEvents then
        stepEvents = CreateFrame("Frame")
        for _, ev in ipairs(STEP_EVENTS) do GuildOS.Compat.RegisterEvent(stepEvents, ev) end
        stepEvents:SetScript("OnEvent", function()
            if anyStepperShown() then
                GuildOS:Coalesce("raidstepper", STEP_GAP, function() GuildOS:RefreshRaidSteppers() end)
            end
        end)
    end
    return btn
end

----------------------------------------------------------------------
-- The owner's prompt (issue #400): what RaidStart decided to ask, shown.
-- The raid's name, when it starts, how many are coming, the button, and
-- Later. Built the first time, as the login digest is (Modules/Digest.lua),
-- and at the digest's place: it takes the digest's turn at login, and in
-- the game it closes one still open (Digest:ShowOnLogin gives way to it).
----------------------------------------------------------------------
local PROMPT_W, PROMPT_H = 340, 168
local PROMPT_BTN_H = 26
local PROMPT_WHY_LINES = 2   -- the reason line's room between the button and Later
local MINUTE = 60

-- "Starts in 20 min", "Starts now", "Started 45 min ago", and how many are coming.
local function promptWhen(roster)
    local dt = (tonumber(roster.startsAt) or 0) - GetServerTime()
    local when
    if dt >= MINUTE then
        when = string.format(L["Starts in %d min"], math.ceil(dt / MINUTE))
    elseif dt > -MINUTE then
        when = L["Starts now"]
    else
        when = string.format(L["Started %d min ago"], math.floor(-dt / MINUTE))
    end
    return when .. " · " .. string.format(L["%d going"], #(roster.members or {}))
end

local prompt

local function buildPrompt()
    local f = CreateFrame("Frame", "GuildOSRaidPromptFrame", UIParent, "BackdropTemplate")
    f:SetSize(PROMPT_W, PROMPT_H)
    f:SetPoint("TOP", UIParent, "TOP", 0, -140)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:EnableMouse(true)

    -- Put off (Later, or the close button), not done: the digest that gave way to it at login has its turn.
    -- Later asks again in a while (audit B18); the close button does not.
    local function putOff(later)
        f:Hide()
        if GuildOS.RaidStart then GuildOS.RaidStart:PromptDismissed(f.roster, later == true) end
    end
    -- A floating window (the mockup's .fw): the raid's name in Cinzel gold in its header, the round red close.
    local Kit = rawget(GuildOS, "Kit")
    local DY = 0
    if Kit then
        Kit:Dress(f, "", { onClose = function() putOff(false) end })
        f.title, f.close = f.titleText, f.closeBtn
        DY = Kit.HEADER_H - 30
        f:SetHeight(PROMPT_H + DY)
    else
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = UI:Edge(f) })
        f:SetBackdropColor(C.popup.r, C.popup.g, C.popup.b, 0.98)
        UI:StylePopup(f, { shadowSize = 16 })
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function(self) self:StartMoving() end)
        f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
        f.title = UI:CreateTitle(f, "", 15)
        f.title:SetPoint("TOPLEFT", 16, -14)
        f.title:SetPoint("RIGHT", f, "RIGHT", -36, 0)
        f.title:SetJustifyH("LEFT")
        f.title:SetWordWrap(false)
        f.close = UI:CreateCloseButton(f)
        f.close:SetPoint("TOPRIGHT", -8, -8)
        f.close:SetScript("OnClick", function() putOff(false) end)
    end

    f.when = UI:CreateText(f, "", 11, C.label.r, C.label.g, C.label.b)
    f.when:SetPoint("TOPLEFT", 16, -(42 + DY))
    f.when:SetJustifyH("LEFT")

    -- The button on the raid this prompt is about, in its newest copy (a roster pasted since the inbox was read, with
    -- new groups or a moved start: CompanionImport:Freshest); "Raid ready" closes the prompt.
    local function raid()
        local I = GuildOS.CompanionImport
        return I and I:Freshest(f.roster) or f.roster
    end
    f.go = UI:SetButtonVariant(UI:CreateRaidStepper(f, {
        roster = raid,
        done = function() f:Hide() end,
        paint = function() if f.roster then f.when:SetText(promptWhen(raid())) end end,
        width = 200, height = PROMPT_BTN_H,
    }), "primary")
    f.go:SetPoint("TOPLEFT", 16, -(70 + DY))
    f.go.why:SetPoint("TOPLEFT", f.go, "BOTTOMLEFT", 0, -6)
    f.go.why:SetWidth(PROMPT_W - 32)
    -- Two lines fit above Later: a long list of who is offline is cut there, not drawn under the button.
    f.go.why:SetMaxLines(PROMPT_WHY_LINES)

    f.later = UI:CreateButton(f, L["Later"], 90, PROMPT_BTN_H)
    f.later:SetPoint("BOTTOMRIGHT", -16, 14)
    f.later:SetScript("OnClick", function() putOff(true) end)

    f:Hide()
    return f
end

--- The roster the prompt is up for, or nil when it is not on screen (RaidStart:Due holds a second raid's prompt back
--- while this one's step is not done).
function GuildOS:RaidPromptShowing()
    return prompt and prompt:IsShown() and prompt.roster or nil
end

--- The owner's prompt for `roster` (RaidStart:Prompt decides when): its name, when it starts, how many are coming,
--- the Iniciar raide button and Later. A second raid's prompt takes the place of the first once that one is done.
function GuildOS:ShowRaidPrompt(roster)
    if type(roster) ~= "table" then return end
    prompt = prompt or buildPrompt()
    local digest = GuildOS.Digest and GuildOS.Digest.frame
    if digest and digest:IsShown() then digest:Hide() end
    local title = roster.title
    if not title or title == "" then title = roster.instance or L["Raid"] end
    GuildOS:SetTitleText(prompt.title, GuildOS.SanitizeUserText and GuildOS:SanitizeUserText(title) or title)
    prompt.roster = roster
    prompt.when:SetText(promptWhen(roster))
    if prompt:IsShown() then GuildOS:RefreshRaidSteppers() end
    prompt:Show()
    prompt:Raise()
    return prompt
end

function GuildOS:CreateWebPanel(parent, _win)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetAllPoints()

    -- Settings' look (#449): each section a parchment card, Publishing and First time? side by side from
    -- TWO_CARDS_W, one under the other below it, in a scroll area. The planned raid is Raids › Tonight's (#604).
    local scroll, content = UI:CreateScrollFrame(panel, "GuildOSWebScroll")
    scroll:SetAllPoints(panel)
    UI:BindScrollChildWidth(scroll, content)
    panel.scroll, panel.content = scroll, content

    local pubCard   = UI:CreateCard(content, L["Publishing"])
    local firstCard = UI:CreateCard(content, L["First time?"])
    panel.cards = { publishing = pubCard, first = firstCard }
    -- The tour (UI/Tour.lua): the site and the companion, and where the guild is linked.
    if UI.RegisterTourAnchor then
        UI:RegisterTourAnchor("web.site", firstCard)
        UI:RegisterTourAnchor("web.link", pubCard)
    end

    local INK, SOFT = C.paperInk, C.paperSoft
    local S = UI.STATUS_INK or {}
    local function paperText(card, size, c)
        c = c or INK
        local fs = UI:CreateText(card, "", size, c.r, c.g, c.b)
        fs:SetJustifyH("LEFT")
        return fs
    end

    ----------------------------------------------------------------
    -- PUBLISHING: the state with its dot, what goes out, the site's answer, the actions as one row
    ----------------------------------------------------------------
    local stateDot = pubCard:CreateTexture(nil, "OVERLAY")
    stateDot:SetTexture("Interface\\Buttons\\WHITE8x8")
    stateDot:SetSize(8, 8)

    local stateText = paperText(pubCard, 13, INK)
    local writtenText = paperText(pubCard, 11, SOFT)
    local countText   = paperText(pubCard, 11, SOFT)
    countText:SetWordWrap(true)
    -- The other half of the round trip, and the only line on this panel that is not
    -- about what the game did. The companion leaves it in the inbox after the site
    -- accepts an export.
    local ackText     = paperText(pubCard, 11, SOFT)
    ackText:SetWordWrap(true)   -- the no-ack lines say what to do, and run past one row

    local toggleBtn = UI:CreateButton(pubCard, L["Turn on"], 90, BTN_H)
    -- /gos web: the string to paste into the companion, while it is on (#142).
    local pasteBtn = UI:CreateButton(pubCard, L["Show the paste text"], 170, BTN_H)
    pasteBtn:SetScript("OnClick", function() GuildOS:ShowWebString() end)
    local publishBtn  = UI:SetButtonVariant(UI:CreateButton(pubCard, L["Publish now"], 120, BTN_H), "primary")
    for _, b in ipairs({ toggleBtn, pasteBtn, publishBtn }) do b:SetWidth(math.ceil(b.label:GetStringWidth() or 60) + 28) end
    -- Why a button is off: its tooltip, and a line under the row (#371).
    local publishWhy  = paperText(pubCard, 11, SOFT)
    publishWhy:SetWordWrap(true)
    local publishNote = paperText(pubCard, 11, SOFT)
    publishNote:SetWordWrap(true)

    ----------------------------------------------------------------
    -- FIRST TIME?
    ----------------------------------------------------------------
    local step1 = paperText(firstCard, 12, INK)
    step1:SetText(string.format(L["1. Open %s"], SITE))
    local step2 = paperText(firstCard, 12, SOFT)
    step2:SetText(L["2. Download the companion and paste the token"])
    local step3 = paperText(firstCard, 12, SOFT)
    step3:SetText(L["3. Log out of the game once"])
    for _, fs in ipairs({ step1, step2, step3 }) do fs:SetWordWrap(false) end
    local copyBtn = UI:CreateButton(firstCard, L["Copy"], 70, 20)

    -- WoW cannot open a browser, so the address goes into a pre-selected
    -- read-only box for Ctrl+C. Same idiom as GuildOS:ShowExportPopup.
    -- The shared field (#371): its Escape and focus handlers are its own.
    local copyBox = UI:CreateInput(firstCard, 200, 22)
    copyBox:SetText(SITE)
    copyBox:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
    -- Read-only: any edit snaps back to the full address, still selected. Hooked, as the field's own
    -- text handlers must stay.
    copyBox:HookScript("OnTextChanged", function(s)
        if s:GetText() ~= SITE then
            s:SetText(SITE)
            s:HighlightText()
        end
    end)
    copyBox:Hide()

    copyBtn:SetScript("OnClick", function()
        copyBox:Show()
        copyBox:SetText(SITE)
        copyBox:HighlightText()
        copyBox:SetFocus()
        GuildOS:Print(L["Address selected — press Ctrl+C"])
        panel:Relayout()
    end)

    ----------------------------------------------------------------
    -- Wiring
    ----------------------------------------------------------------
    toggleBtn:SetScript("OnClick", function()
        local co = GuildOS.Companion
        if not co then return end
        co:SetEnabled(not co:IsEnabled())
        panel:Refresh(true)
    end)

    publishBtn:SetScript("OnClick", function()
        -- Re-checked here rather than trusting the greyed state: combat can
        -- start between the last refresh and the click.
        if not canPublishNow() then return end
        ReloadUI()
    end)

    ----------------------------------------------------------------
    -- Refresh: recompute every state, then lay out what is visible.
    ----------------------------------------------------------------
    -- These are UI:CreateButton buttons: their own disabled state already greys
    -- the label, and dimming the whole button on top of that made it vanish.
    -- Off, a button says why in its tooltip (UI:SetDisabledReason).
    local function setEnabled(btn, ok, why)
        if ok then
            btn:Enable()
        else
            btn:Disable()
        end
        UI:SetDisabledReason(btn, (not ok) and why or nil)
    end

    -- `recount` counts who goes out again (BuildPayload: the guild walked, nothing encoded or compressed). Only the
    -- panel opening and the switch ask for it; combat, the group and the ticker repaint with the count kept, since
    -- a full Build here, a deflate at level 9, cost ~160 ms of one frame at every combat edge (#449).
    function panel:Refresh(recount)
        local co = GuildOS.Companion
        local on = (co and co:IsEnabled()) and true or false
        self.publishing = on

        local dot = on and (S.ok or C.ok) or (S.mute or SOFT)
        stateDot:SetVertexColor(dot.r, dot.g, dot.b, 1)
        stateText:SetText(on and L["On"] or L["Off"])
        toggleBtn.label:SetText(on and L["Turn off"] or L["Turn on"])

        local I = GuildOS.CompanionImport

        if on then
            if recount or self.outCount == nil then
                local ok, payload = pcall(co.BuildPayload, co)
                if not ok and GuildOS.RecordError then GuildOS:RecordError("web count: " .. tostring(payload)) end
                self.outCount = ok and type(payload) == "table" and (tonumber(payload.count) or 0) > 0
                    and payload.count or false
            end
            local count = self.outCount
            -- A retail region the site has no world for says so here (issue #182).
            countText:SetText(type(count) == "number"
                and string.format(L["%d members go out next time"], count) or co:Refused() or "")
            writtenText:SetText(string.format(L["Last written: %s"], writtenAgo()))

            -- The companion's side of the round trip, and the only place in the
            -- game that can tell somebody their companion has stopped working.
            --
            -- It is worth the three branches: this is the one warning that reaches
            -- a person whose companion is pointed at an address that no longer
            -- answers, because nothing here depends on that address.
            local ackAt, ackCount = nil, 0
            if I then ackAt, ackCount = I:Ack() end

            -- A companion that is silent or stale is a warning: `warn`, not gold (#371).
            local dim, warn = SOFT, S.warn or C.warn
            if not ackAt then
                -- No ack: a companion that wrote blocks without one has no guild link for this
                -- folder; an empty inbox is the one the addon package ships, not written over yet.
                local msg
                if I and I:InboxHasBlocks() then
                    msg = L["The companion is working, but none of its guild links sends this guild's raids here. Link the guild at %s"]
                else
                    msg = L["No word from the companion yet. If it is running, wait a few minutes; if not, download it at %s"]
                end
                ackText:SetText(string.format(msg, SITE))
                ackText:SetTextColor(warn.r, warn.g, warn.b)
            elseif (GetServerTime() or time()) - ackAt > ACK_STALE then
                ackText:SetText(string.format(L["The companion has sent nothing since %s"], stamp(ackAt)))
                ackText:SetTextColor(warn.r, warn.g, warn.b)
            else
                ackText:SetText(string.format(L["Site updated %s, %d members"], stamp(ackAt), ackCount))
                ackText:SetTextColor(dim.r, dim.g, dim.b)
            end

            -- Only an officer's client puts the site's raids on the guild calendar (UpsertWebRaid); everyone else sees them on
            -- their own calendar, read-only (Calendar:SiteRaidsToShow).
            local note = L["Writes and reloads the interface. The companion sends it on from your PC."]
            -- Why this rank is not an officer's (#464, thanks Brakk): the game's own word when it says the rank can't
            -- read officer chat, else who can add it.
            if not GuildOS:IsOfficer() then
                local rankIndex = select(3, GetGuildInfo("player"))
                if not GuildOS:IsOfficerMaxRankManual() and GuildOS.Compat.RankCanListenOfficerChat(rankIndex) == false then
                    note = note .. "\n" .. L["Raids from the site show on your calendar, read-only. Your rank can't read officer chat, so it isn't an officer rank: only an officer's client puts them on the guild's calendar for everyone."]
                else
                    note = note .. "\n" .. L["Raids from the site show on your calendar, read-only. Your rank isn't one of the guild's officer ranks, so only an officer's client puts them on the guild's calendar for everyone. Ask your Guild Master to add your rank in Settings › Guild rules."]
                end
            end
            publishNote:SetText(note)
        else
            -- The guild's: a member's own pack goes out with the switch off, through their own companion.
            countText:SetText(L["The guild's data stays in the game while this is off."])
            writtenText:SetText("")
            ackText:SetText("")
            publishNote:SetText("")
        end
        ackText:SetShown(on)

        local pubOk, pubWhy = canPublishNow()
        setEnabled(publishBtn, pubOk, pubWhy)
        -- Said once on the card: a refused region is the count's line already.
        publishWhy:SetText((pubOk or pubWhy == countText:GetText()) and "" or (pubWhy or ""))

        -- Exposed so the layout tests can assert the contract this panel
        -- exists for: a button that is off has to say why, and one that is
        -- on must not be nagging about nothing.
        self.state = {
            publishing = on,
            publishWhy = pubOk and "" or (pubWhy or ""),
            enabled    = { publish = pubOk and true or false },
        }

        -- The toggle already answers "has this person set it up", so the
        -- first-run block needs no state of its own.
        self.showFirstRun = not on
        firstCard:SetShown(self.showFirstRun)
        if not self.showFirstRun then copyBox:Hide() end

        self:Relayout()
    end

    ----------------------------------------------------------------
    -- Layout: one vertical stack; a hidden section costs no height.
    ----------------------------------------------------------------
    function panel:Relayout(w, _h)
        w = w or UI:LaidWidth(parent)
        if not w or w < 1 then return end
        w = math.max(200, w - (UI.SCROLL_GUTTER or 0))
        content:SetWidth(w)
        local two = w >= TWO_CARDS_W
        local colW = two and math.floor((w - CARD_GAP) / 2) or w
        local inner = math.max(120, colW - 2 * CARD_PAD)

        -- Lays `region` at y in `card`, dx in.
        local function place(card, region, y, dx)
            region:ClearAllPoints()
            region:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD + (dx or 0), -y)
        end
        local function textH(fs, min)
            return math.max(min or ROW_H, math.ceil(fs:GetStringHeight() or 0) + 4)
        end
        -- A row of buttons from x = 0; the shown ones only.
        local function buttonRow(card, y, list)
            local x = 0
            for _, b in ipairs(list) do
                if b:IsShown() then
                    place(card, b, y, x)
                    x = x + (b:GetWidth() or 80) + 6
                end
            end
        end

        -- Publishing
        local y = CARD_TOP
        place(pubCard, stateDot, y + 5, 1)
        place(pubCard, stateText, y + 1, 16)
        writtenText:ClearAllPoints()
        writtenText:SetPoint("LEFT", stateText, "RIGHT", GAP, 0)
        y = y + 22
        countText:SetShown((countText:GetText() or "") ~= "")
        if countText:IsShown() then
            place(pubCard, countText, y); countText:SetWidth(inner)
            y = y + textH(countText)
        end
        if ackText:IsShown() then
            place(pubCard, ackText, y); ackText:SetWidth(inner)
            y = y + textH(ackText)
        end
        y = y + GAP
        local on = self.publishing and true or false
        pasteBtn:SetShown(on)
        publishBtn:SetShown(on)
        buttonRow(pubCard, y, { toggleBtn, pasteBtn, publishBtn })
        y = y + BTN_H + 6
        publishWhy:SetShown(on and (publishWhy:GetText() or "") ~= "")
        if publishWhy:IsShown() then
            place(pubCard, publishWhy, y); publishWhy:SetWidth(inner)
            y = y + textH(publishWhy)
        end
        publishNote:SetShown(on and (publishNote:GetText() or "") ~= "")
        if publishNote:IsShown() then
            place(pubCard, publishNote, y); publishNote:SetWidth(inner)
            y = y + textH(publishNote)
        end
        local hPub = y + CARD_PAD - 4

        -- First time? (only while publishing is off)
        local hFirst = 0
        if self.showFirstRun then
            y = CARD_TOP
            -- The address and its Copy button on one line, side by side (#371).
            place(firstCard, step1, y + 3)
            copyBtn:ClearAllPoints()
            copyBtn:SetPoint("LEFT", step1, "RIGHT", GAP, 0)
            y = y + 26
            place(firstCard, step2, y); step2:SetWidth(inner)
            y = y + ROW_H + 2
            place(firstCard, step3, y); step3:SetWidth(inner)
            y = y + ROW_H + 4
            if copyBox:IsShown() then
                place(firstCard, copyBox, y); copyBox:SetWidth(inner)
                y = y + 28
            end
            hFirst = y + CARD_PAD - 4
        end

        -- The cards: Publishing on the left, First time? on the right; one column when narrow.
        local function card(f, x, top, h)
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", content, "TOPLEFT", x, -top)
            f:SetSize(colW, h)
            return top + h + CARD_GAP
        end
        local yl = card(pubCard, 0, 2, hPub)
        local yr = yl
        if hFirst > 0 then
            yr = two and card(firstCard, colW + CARD_GAP, 2, hFirst) or card(firstCard, 0, yl, hFirst)
            if not two then yl = yr end
        end
        self.contentHeight = math.max(yl, yr)
        content:SetHeight(self.contentHeight + 4)
    end

    ----------------------------------------------------------------
    -- Live while shown: combat gates the publish button.
    ----------------------------------------------------------------
    GuildOS.Compat.RegisterEvent(panel, "PLAYER_REGEN_DISABLED")
    GuildOS.Compat.RegisterEvent(panel, "PLAYER_REGEN_ENABLED")
    -- IsVisible, not IsShown: the window and its tabs hide the panel's parent, never the panel, so IsShown stayed
    -- true for the rest of the session once the tab had been opened (#449).
    local function visibleRefresh()
        if panel:IsVisible() then panel:Refresh() end
    end
    panel:SetScript("OnEvent", visibleRefresh)
    panel:SetScript("OnShow", function(self)
        self:Refresh(true)
        if self.__ticker then return end
        self.__ticker = C_Timer.NewTicker(10, function()
            if self:IsVisible() then
                -- Recounted while nobody was counted yet: opened before the guild roster came, right after login.
                self:Refresh(self.outCount == false)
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
