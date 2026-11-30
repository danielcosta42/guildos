----------------------------------------------------------------------
-- GuildOS Lite - the popups gameplay needs (issue #480)
-- Lite has no window, but a few things cannot wait for the website: the loot master's decisions, the council's
-- vote, the raid owner's "start the raid" prompt, the night's plan, and the copy and paste boxes. Each is a plain
-- game window here (Compat.StockWindow: BasicFrameTemplateWithInset, else UIPanelDialogTemplate), with the game's
-- buttons, edit boxes, scroll frames and fonts. The logic stays the shared modules'; this only lays it out.
--
--   * LootMaster:ShowCouncilResultFrame   the wishlist council's proposal (Award / Disenchant / Open roll)
--   * GuildOS:ShowLootCouncil             the council's vote (Modules/LootCouncil.lua)
--   * GuildOS:ShowExportPopup             a text to copy (/gos web, /gos exportatt)
--   * GuildOS:ShowImportPopup             a roster or cores code to paste (/gos roster)
--   * GuildOS:ShowRaidPrompt              the raid owner's prompt (RaidStart, issue #400), and its stepper
--   * RaidPlan:Show / RaidPlan:ShowTask   the night's plan from guildos.me (issue #296)
--   * Backup:ShowRestore                  a whole database's backup to paste back (/gos restore)
-- The loot table and the raider's roll popup are Modules/LootMaster.lua's own, drawn with Lite/UI.lua's pieces.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)

local CreateFrame = GuildOS.CountedCreateFrame
local L = GuildOS.L
local UI = GuildOS.UI
local Compat = GuildOS.Compat

local PAD = 12

local function window(name, title, w, h)
    local f = Compat.StockWindow(name, title, w, h)
    tinsert(UISpecialFrames, name)
    return f
end

local function text(parent, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    return fs
end

local function classColored(name, class)
    local cc = RAID_CLASS_COLORS and class and RAID_CLASS_COLORS[class]
    if not cc then return name or "?" end
    return string.format("|cff%02x%02x%02x%s|r", cc.r * 255, cc.g * 255, cc.b * 255, name or "?")
end

----------------------------------------------------------------------
-- The wishlist council's proposal (LootMaster's own logic: AwardLoot, SendToDisenchanter, DoNormalAnnounce)
----------------------------------------------------------------------
local LM = GuildOS.LootMaster
if LM then
    function LM:ShowCouncilResultFrame(winner, itemLink, lootSlot, allCandidates)
        local f = self.councilFrame
        if not f then
            f = window("GuildOSLiteCouncilResult", L["Wishlist Council"], 460, 200)
            f.item = text(f, "GameFontNormal")
            f.item:SetPoint("TOPLEFT", PAD, f.contentTop - 6)
            f.item:SetPoint("RIGHT", -PAD, 0)
            f.win = text(f)
            f.win:SetPoint("TOPLEFT", f.item, "BOTTOMLEFT", 0, -6)
            f.list = text(f, "GameFontHighlightSmall")
            f.list:SetPoint("TOPLEFT", f.win, "BOTTOMLEFT", 0, -8)
            f.list:SetPoint("RIGHT", -PAD, 0)
            f.award = UI:CreateButton(f, "", 150, 22)
            f.award:SetPoint("BOTTOMLEFT", PAD, 10)
            f.de = UI:CreateButton(f, L["Send to DE"], 110, 22)
            f.de:SetPoint("LEFT", f.award, "RIGHT", 6, 0)
            f.roll = UI:CreateButton(f, L["Open Roll Instead"], 140, 22)
            f.roll:SetPoint("BOTTOMRIGHT", -PAD, 10)
            f:SetScript("OnHide", function() LM.testMode = false end)
            self.councilFrame = f
        end
        f.item:SetText(itemLink or L["Unknown Item"])
        local label = winner.isPrio and L["Official Prio #1"] or string.format(L["wishlist #%d"], winner.order or 0)
        f.win:SetText(classColored(winner.name, winner.class) .. " - " .. label)
        local lines = {}
        for _, c in ipairs(allCandidates or {}) do
            local ctx = self:GetPlayerContext(c.name)
            lines[#lines + 1] = string.format("%s  wishlist #%d  %d%%", classColored(c.name, c.class), c.order or 0, ctx.att25 or 0)
        end
        f.list:SetText(table.concat(lines, "\n"))
        f.award:SetText(L["Award to "] .. winner.name)
        f.award:SetScript("OnClick", function() LM:AwardLoot(winner.name); f:Hide() end)
        f.de:SetScript("OnClick", function()
            local loot = LM.activeLoot
            if loot then
                LM:SendToDisenchanter(loot.link, loot.slot, loot.itemId)
            else
                LM:SendToDisenchanter(itemLink, lootSlot, tonumber((itemLink or ""):match("item:(%d+)")) or 0)
            end
            f:Hide()
        end)
        f.roll:SetScript("OnClick", function()
            f:Hide()
            LM:DoNormalAnnounce(itemLink, lootSlot, LM.activeLoot and LM.activeLoot.itemId)
            LM:ShowRollFrame()
        end)
        f:SetHeight(-f.contentTop + 70 + #lines * 14 + 40)
        f:Show()
    end
end

----------------------------------------------------------------------
-- The council's vote (Modules/LootCouncil.lua: View, Vote, EndVote, StatusText, WhyNot)
----------------------------------------------------------------------
local council, councilTicker
local COUNCIL_ROWS = 12

local function refreshCouncil()
    local f = council
    if not (f and f:IsShown()) then return end
    local LC = GuildOS.LootCouncil
    local view = LC and LC:View()
    if not view then f:Hide(); return end
    f.item:SetText(view.link or "")
    f.status:SetText(LC:StatusText(view))
    for i = 1, COUNCIL_ROWS do
        local row, c = f.rows[i], view.candidates[i]
        if c then
            local figure = (c.bid or 0) > 0 and string.format(L["bid %d"], c.bid) or ((c.roll or 0) > 0 and tostring(c.roll) or "-")
            row.text:SetText(string.format("%d. %s  %s  %s  %d%%  %s: %d", c.place, c.name or "?", c.answer or "",
                figure, c.att or 0, L["Votes"], c.votes or 0))
            if view.canVote then
                row.vote.to = c.place
                row.vote:SetText(view.mine == c.place and L["Voted"] or L["Vote"])
                row.vote:Show()
            else
                row.vote:Hide()
            end
            row:Show()
        else
            row:Hide()
        end
    end
    if view.canVote or not view.open then
        f.hint:SetText(view.anon and L["Anonymous: only the totals are shown."] or "")
    else
        f.hint:SetText(LC:WhyNot(view.whyNot))
    end
    f.abstain:SetShown(view.canVote and view.mine ~= nil)
    f.endVote:SetShown(view.isML and view.open)
end

function GuildOS:ShowLootCouncil()
    local LC = GuildOS.LootCouncil
    if not (LC and LC:View()) then return end
    if not council then
        local f = window("GuildOSLiteLootCouncil", L["Loot council"], 520, 120 + COUNCIL_ROWS * 22)
        f.item = text(f, "GameFontNormal")
        f.item:SetPoint("TOPLEFT", PAD, f.contentTop - 6)
        f.status = text(f, "GameFontHighlightSmall")
        f.status:SetPoint("TOPLEFT", f.item, "BOTTOMLEFT", 0, -4)
        f.rows = {}
        for i = 1, COUNCIL_ROWS do
            local row = CreateFrame("Frame", nil, f)
            row:SetHeight(20)
            row:SetPoint("TOPLEFT", PAD, f.contentTop - 44 - (i - 1) * 22)
            row:SetPoint("RIGHT", -PAD, 0)
            row.text = text(row)
            row.text:SetPoint("LEFT", 0, 0)
            row.vote = UI:CreateButton(row, L["Vote"], 70, 20)
            row.vote:SetPoint("RIGHT", 0, 0)
            row.vote:SetScript("OnClick", function(self) if self.to then LC:Vote(self.to) end end)
            f.rows[i] = row
        end
        f.hint = text(f, "GameFontHighlightSmall")
        f.hint:SetPoint("BOTTOMLEFT", PAD, 16)
        f.abstain = UI:CreateButton(f, L["Abstain"], 90, 22)
        f.abstain:SetPoint("BOTTOMRIGHT", -PAD, 10)
        f.abstain:SetScript("OnClick", function() LC:Vote(0) end)
        f.endVote = UI:CreateButton(f, L["End vote"], 90, 22)
        f.endVote:SetPoint("RIGHT", f.abstain, "LEFT", -6, 0)
        f.endVote:SetScript("OnClick", function() LC:EndVote() end)
        f:SetScript("OnHide", function()
            if councilTicker then councilTicker:Cancel(); councilTicker = nil end
        end)
        council = f
    end
    council:Show()
    if not councilTicker then councilTicker = C_Timer.NewTicker(1, refreshCouncil) end
    refreshCouncil()
end

function GuildOS:RefreshLootCouncil() refreshCouncil() end

----------------------------------------------------------------------
-- Copy and paste
----------------------------------------------------------------------
local function textBox(f, name, bottom)
    local scroll = CreateFrame("ScrollFrame", name, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", PAD, f.contentTop - 26)
    scroll:SetPoint("BOTTOMRIGHT", -PAD - 22, bottom)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetFontObject("ChatFontNormal")
    box:SetAutoFocus(false)
    box:SetWidth(440)
    box:SetHeight(200)
    box:SetScript("OnEscapePressed", function() f:Hide() end)
    scroll:SetScrollChild(box)
    UI:BindScrollChildWidth(scroll, box)
    return box
end

local exportPopup
function GuildOS:ShowExportPopup(titleStr, body)
    if not exportPopup then
        local f = window("GuildOSLiteExport", "", 500, 340)
        f.hint = text(f, "GameFontHighlightSmall")
        f.hint:SetPoint("TOPLEFT", PAD, f.contentTop - 6)
        f.hint:SetText(L["Press Ctrl+A to select all, then Ctrl+C to copy"])
        f.box = textBox(f, "GuildOSLiteExportScroll", 40)
        local done = UI:CreateButton(f, CLOSE or L["Close"], 90, 22)
        done:SetPoint("BOTTOMRIGHT", -PAD, 10)
        done:SetScript("OnClick", function() f:Hide() end)
        exportPopup = f
    end
    exportPopup.title:SetText(titleStr or L["Export"])
    exportPopup.box:SetText(body or "")
    exportPopup:Show()
    exportPopup.box:SetFocus()
    exportPopup.box:HighlightText()
    return exportPopup
end

local importPopup
function GuildOS:ShowImportPopup()
    local I = GuildOS.CompanionImport
    if not I then return end
    if not importPopup then
        local f = window("GuildOSLiteImport", L["Raid roster from the website"], 520, 360)
        f.hint = text(f, "GameFontHighlightSmall")
        f.hint:SetPoint("TOPLEFT", PAD, f.contentTop - 6)
        f.hint:SetPoint("RIGHT", -PAD, 0)
        f.hint:SetText(L["Paste the roster string, then Load. Invite and Groups work after that."] .. " "
            .. L["A cores code from guildos.me goes here too."])
        f.box = textBox(f, "GuildOSLiteImportScroll", 70)
        f.status = text(f, "GameFontHighlightSmall")
        f.status:SetPoint("BOTTOMLEFT", PAD, 16)
        f.status:SetPoint("RIGHT", f, "RIGHT", -300, 0)
        local function say(s, bad)
            f.status:SetText(s or "")
            if bad then f.status:SetTextColor(1, 0.35, 0.35) else f.status:SetTextColor(1, 1, 1) end
        end
        local load = UI:CreateButton(f, L["Load"], 90, 22)
        load:SetPoint("BOTTOMRIGHT", -PAD, 40)
        load:SetScript("OnClick", function()
            local n, err, said = I:Load(f.box:GetText())
            if err then say(err, true)
            elseif said then say(said)
            else
                local r = I:Current()
                say(string.format(L["Loaded: %s (%d)"], r and r.title or "", n or 0))
            end
        end)
        local invite = UI:CreateButton(f, L["Invite all"], 90, 22)
        invite:SetPoint("RIGHT", load, "LEFT", -6, 0)
        invite:SetScript("OnClick", function()
            local n, here, err, offline = I:InviteAll(I:Current())
            if err then say(err, true) else say(string.format(L["Invited %d, already here %d."], n, here)) end
            local off = I.OfflineLine(offline)
            if off then GuildOS:Print(off) end
        end)
        local groups = UI:CreateButton(f, L["Groups"], 90, 22)
        groups:SetPoint("RIGHT", invite, "LEFT", -6, 0)
        groups:SetScript("OnClick", function()
            local moved, err = I:OrganizeGroups(I:Current())
            if err then say(err, true) else say(string.format(L["Moved %d into their groups."], moved)) end
        end)
        f.say = say
        importPopup = f
    end
    local existing = I:Current()
    importPopup.say(existing and string.format(L["Loaded: %s (%d)"], existing.title, #existing.members) or "")
    importPopup.box:SetText("")
    importPopup:Show()
    importPopup.box:SetFocus()
    return importPopup
end

-- The whole database's backup pasted back (Modules/Backup.lua: AskImport asks before it replaces anything).
local Backup = GuildOS.Backup
if Backup then
    function Backup:ShowRestore()
        local f = self.restoreFrame
        if not f then
            f = window("GuildOSLiteRestore", L["Whole guild database"], 460, 300)
            f.warn = text(f, "GameFontHighlightSmall")
            f.warn:SetPoint("TOPLEFT", PAD, f.contentTop - 6)
            f.warn:SetPoint("RIGHT", -PAD, 0)
            f.warn:SetText(L["|cffFF8800Warning:|r this replaces ALL of this guild's GuildOS data and reloads. Paste a backup string below."])
            f.box = textBox(f, "GuildOSLiteRestoreScroll", 44)
            local go = UI:CreateButton(f, L["Restore & Reload"], 160, 22)
            go:SetPoint("BOTTOM", 0, 12)
            go:SetScript("OnClick", function() Backup:AskImport(f.box:GetText()) end)
            self.restoreFrame = f
        end
        f.box:SetText("")
        f:Show()
    end
end

----------------------------------------------------------------------
-- The "Start raid" stepper (UI/WebPanel.lua's contract: one label and one click, RaidStart's), and the owner's prompt
----------------------------------------------------------------------
local steppers, stepTicker, stepEvents = {}, nil, nil
local STEP_TICK = 5
local STEP_EVENTS = { "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GUILD_ROSTER_UPDATE" }

local function paint(s, cache)
    local RS, I = GuildOS.RaidStart, GuildOS.CompanionImport
    local roster = s.roster()
    local step = roster and cache[roster]
    if not step then
        step = RS and RS:Next(roster) or { kind = "blocked", label = L["Start raid"] }
        if roster then cache[roster] = step end
    end
    s.btn:SetText(step.label or L["Start raid"])
    if step.kind ~= "blocked" and (step.kind ~= "done" or s.done) then s.btn:Enable() else s.btn:Disable() end
    local note = s.note and s.note(roster)
    s.why:SetText(note or (step.kind == "blocked" and step.reason) or (I and I.OfflineLine(step.offline)) or "")
    if s.paint then s.paint(step) end
end

function GuildOS:RefreshRaidSteppers()
    local cache, shown = {}, false
    for _, s in ipairs(steppers) do
        if s.btn:IsVisible() then shown = true; paint(s, cache) end
    end
    if shown and GuildOS.RaidStart then GuildOS.RaidStart:AskGuildRoster() end
    if not shown and stepTicker then stepTicker:Cancel(); stepTicker = nil end
end

--- A "Start raid" button on `parent` (opts: roster, done, note, paint, width, height); its reason line is btn.why.
function UI:CreateRaidStepper(parent, opts)
    local btn = UI:CreateButton(parent, L["Start raid"], opts.width or 150, opts.height or 22)
    local why = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    why:SetJustifyH("LEFT")
    btn.why = why
    local s = { btn = btn, why = why, roster = opts.roster, done = opts.done, note = opts.note, paint = opts.paint }
    steppers[#steppers + 1] = s
    btn:SetScript("OnClick", function()
        if not GuildOS.RaidStart then return end
        local result = GuildOS.RaidStart:Click(s.roster())
        if result and result.kind == "done" and s.done then s.done() end
    end)
    btn:HookScript("OnShow", function()
        paint(s, {})
        if GuildOS.RaidStart then GuildOS.RaidStart:AskGuildRoster() end
        if not stepTicker then stepTicker = Compat.NewTicker(STEP_TICK, function() GuildOS:RefreshRaidSteppers() end) end
    end)
    if not stepEvents then
        stepEvents = CreateFrame("Frame")
        for _, ev in ipairs(STEP_EVENTS) do Compat.RegisterEvent(stepEvents, ev) end
        stepEvents:SetScript("OnEvent", function()
            GuildOS:Coalesce("raidstepper", 1, function() GuildOS:RefreshRaidSteppers() end)
        end)
    end
    return btn
end

local prompt
local MINUTE = 60

local function promptWhen(roster)
    local dt = (tonumber(roster.startsAt) or 0) - GetServerTime()
    local when
    if dt >= MINUTE then when = string.format(L["Starts in %d min"], math.ceil(dt / MINUTE))
    elseif dt > -MINUTE then when = L["Starts now"]
    else when = string.format(L["Started %d min ago"], math.floor(-dt / MINUTE)) end
    return when .. " \194\183 " .. string.format(L["%d going"], #(roster.members or {}))
end

local function buildPrompt()
    local f = window("GuildOSLiteRaidPrompt", "", 340, 170)
    f:ClearAllPoints()
    f:SetPoint("TOP", UIParent, "TOP", 0, -140)
    f:SetFrameStrata("HIGH")
    local function putOff(later)
        f:Hide()
        if GuildOS.RaidStart then GuildOS.RaidStart:PromptDismissed(f.roster, later == true) end
    end
    f.closeBtn:SetScript("OnClick", function() putOff(false) end)
    f.when = text(f)
    f.when:SetPoint("TOPLEFT", PAD, f.contentTop - 8)
    local function raid()
        local I = GuildOS.CompanionImport
        return I and I:Freshest(f.roster) or f.roster
    end
    f.go = UI:CreateRaidStepper(f, {
        roster = raid,
        done = function() f:Hide() end,
        paint = function() if f.roster then f.when:SetText(promptWhen(raid())) end end,
        width = 200, height = 24,
    })
    f.go:SetPoint("TOPLEFT", PAD, f.contentTop - 32)
    f.go.why:SetPoint("TOPLEFT", f.go, "BOTTOMLEFT", 0, -6)
    f.go.why:SetWidth(340 - 2 * PAD)
    f.later = UI:CreateButton(f, L["Later"], 90, 22)
    f.later:SetPoint("BOTTOMRIGHT", -PAD, 10)
    f.later:SetScript("OnClick", function() putOff(true) end)
    return f
end

function GuildOS:RaidPromptShowing()
    return prompt and prompt:IsShown() and prompt.roster or nil
end

function GuildOS:ShowRaidPrompt(roster)
    if type(roster) ~= "table" then return end
    prompt = prompt or buildPrompt()
    local title = roster.title
    if not title or title == "" then title = roster.instance or L["Raid"] end
    prompt.title:SetText(GuildOS.SanitizeUserText and GuildOS:SanitizeUserText(title) or title)
    prompt.roster = roster
    prompt.when:SetText(promptWhen(roster))
    if prompt:IsShown() then GuildOS:RefreshRaidSteppers() end
    prompt:Show()
    prompt:Raise()
    return prompt
end

----------------------------------------------------------------------
-- The night's plan (Modules/RaidPlan.lua: Current, LootRuleLine, Bosses, TasksFor, IsMine, TaskLine, NoteFor,
-- CanAnnounce, Announce, MyTasks)
----------------------------------------------------------------------
local Plan = GuildOS.RaidPlan
if Plan then
    local planWin, taskWin

    local function buildPlan()
        local f = window("GuildOSLiteRaidPlan", L["Raid plan"], 460, 440)
        local scroll = CreateFrame("ScrollFrame", "GuildOSLiteRaidPlanScroll", f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", PAD, f.contentTop - 6)
        scroll:SetPoint("BOTTOMRIGHT", -PAD - 22, 40)
        local child = CreateFrame("Frame", nil, scroll)
        child:SetSize(400, 1)
        scroll:SetScrollChild(child)
        UI:BindScrollChildWidth(scroll, child)
        f.child = child
        f.body = text(child)
        f.body:SetPoint("TOPLEFT", 0, 0)
        f.body:SetPoint("RIGHT", 0, 0)
        f.status = text(f, "GameFontHighlightSmall")
        f.status:SetPoint("BOTTOMLEFT", PAD, 16)
        -- The boss whose note "Say in raid" says, chosen in the dropdown beside it.
        f.boss = UI:CreateDropdown(f, 160, 22)
        f.boss:SetPoint("BOTTOMRIGHT", -PAD - 106, 10)
        f.say = UI:CreateButton(f, L["Say in raid"], 100, 22)
        f.say:SetPoint("BOTTOMRIGHT", -PAD, 10)
        f.say:SetScript("OnClick", function()
            local boss = f.boss:GetValue()
            if not boss then return end
            local said, err = Plan:Announce(boss)
            f.status:SetText(err or string.format(L["Said the note for %s in raid chat."], boss))
            if said and said > 0 then f.status:SetTextColor(0.3, 1, 0.3) else f.status:SetTextColor(1, 0.35, 0.35) end
        end)
        return f
    end

    function Plan:Show()
        planWin = planWin or buildPlan()
        local f = planWin
        local plan, roster = self:Current()
        f.title:SetText(L["Raid plan"] .. (roster and roster.title and (": " .. roster.title) or ""))
        f.status:SetText("")
        local out = {}
        local ruleLine, ruleWarning = self:LootRuleLine()
        if ruleLine then out[#out + 1] = (ruleWarning and "|cffff5555" or "") .. ruleLine .. (ruleWarning and "|r" or "") .. "\n" end
        local sayable = {}
        if not plan then
            out[#out + 1] = L["No plan for this raid yet: it comes from guildos.me with the roster."]
        else
            if plan.loot then
                out[#out + 1] = "|cffffd100" .. L["Loot rules"] .. (plan.loot.system and (": " .. (Plan.LOOT[plan.loot.system] or plan.loot.system)) or "") .. "|r"
                if plan.loot.rules then out[#out + 1] = plan.loot.rules end
                out[#out + 1] = ""
            end
            local leader = self:CanAnnounce()
            for _, boss in ipairs(self:Bosses()) do
                out[#out + 1] = "|cffffd100" .. boss .. "|r"
                for _, a in ipairs(self:TasksFor(boss)) do
                    if self:IsMine(a) then
                        out[#out + 1] = "|cff4cff4c" .. L["Your task"] .. ": " .. self:TaskLine(a) .. "|r"
                    else
                        out[#out + 1] = a.name .. ": " .. self:TaskLine(a)
                    end
                end
                local note = self:NoteFor(boss)
                if note then
                    out[#out + 1] = "|cffaaaaaa" .. note .. "|r"
                    if leader then sayable[#sayable + 1] = { value = boss, text = boss } end
                end
                out[#out + 1] = ""
            end
        end
        f.body:SetText(table.concat(out, "\n"))
        f.child:SetHeight(math.max(1, (f.body:GetStringHeight() or 12) + 8))
        f.boss:SetOptions(sayable)
        f.boss:SetValue(sayable[1] and sayable[1].value or nil)
        f.boss:SetShown(#sayable > 0)
        f.say:SetShown(#sayable > 0)
        f:Show()
    end

    function Plan:ShowTask(boss)
        if not taskWin then
            local f = window("GuildOSLiteRaidPlanTask", "", 320, 150)
            f:ClearAllPoints()
            f:SetPoint("TOP", 0, -140)
            f.body = text(f)
            f.body:SetPoint("TOPLEFT", PAD, f.contentTop - 6)
            f.body:SetWidth(320 - 2 * PAD)
            f.say = UI:CreateButton(f, L["Say in raid"], 96, 22)
            f.say:SetPoint("BOTTOMLEFT", PAD, 10)
            f.all = UI:CreateButton(f, L["Raid plan"], 96, 22)
            f.all:SetPoint("BOTTOMRIGHT", -PAD, 10)
            f.all:SetScript("OnClick", function() f:Hide(); Plan:Show() end)
            taskWin = f
        end
        local f = taskWin
        f.title:SetText(boss or "")
        local lines = {}
        for _, a in ipairs(self:MyTasks(boss)) do lines[#lines + 1] = L["Your task"] .. ": " .. self:TaskLine(a) end
        f.body:SetText(table.concat(lines, "\n"))
        f:SetHeight(math.max(110, (f.body:GetStringHeight() or 12) - f.contentTop + 50))
        f.say:SetShown(self:CanAnnounce() and self:NoteFor(boss) ~= nil)
        f.say:SetScript("OnClick", function()
            local _, err = Plan:Announce(boss)
            if err then GuildOS:Print(err) end
        end)
        f:Show()
    end
end

----------------------------------------------------------------------
-- The full addon's screens that /gos verbs open: in Lite, a line that says so.
----------------------------------------------------------------------
local function fullOnly()
    GuildOS:Print(L["That screen is in the full GuildOS. GuildOS Lite keeps the data and guildos.me working; type /gos for its settings."])
end
for _, name in ipairs({ "ShowCalendar", "ShowCoreSignupFrame", "ShowCraftFinder", "ShowCraftFor", "ShowRecruitBeacon",
    "ShowTradeCouncil", "ShowWarnDialog", "ShowWishlistFrame", "ToggleGuildMap", "TogglePugInspector" }) do
    if GuildOS[name] == nil then GuildOS[name] = fullOnly end
end
