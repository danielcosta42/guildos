----------------------------------------------------------------------
-- Guild OS - The Family tab (ADR-0048): the Salão's Family, while this guild is in a family
-- Parchment cards on the wood (UI:CreateBoard, as the Officers' Room's screens):
--   * Guilds: each family guild's members of its cap, guild master and officers heard, the last time an officer of
--     it was heard, the versions its officers answered with (older ones marked) and their auto-invite;
--   * Alerts: nearly full, no officer heard in N days, the target's auto-invite off (the thresholds below);
--   * Family channel: joined, held, refused, addon messages OK or not; Rejoin; Test path and who answered;
--   * Shared /g: per guild who is on the channel with Guild OS (ours against who is online, the missing named), the
--     last /g heard of each (kept across sessions), why lines were not shown or delivered, our own /g's echo, and
--     who runs a version that draws the shared /g in fewer chat addons (Family:Coverage, :Outdated, stats.drop);
--   * Forwarded recruits: the log, sent / received / taken / invited / lost, when and by whom;
--   * This character: the auto-invite, the forward's whisper (and its text where Family has one), the thresholds;
--   * Family-wide routing: read-only, the site's; a guild master is told to change it on guildos.me.
-- Where this client's channel takes no addon message (WoW: Forever without a probe) what only those messages can
-- tell reads "can't tell on this client", never "none".
-- Rule 10: everything is read from GuildOS.FamilyHealth and GuildOS.Family; the buttons call their methods.
----------------------------------------------------------------------
local UI = GuildOS.UI
local L  = GuildOS.L
local Kit = rawget(GuildOS, "Kit")
local C = Kit and Kit.PAPER or GuildOS.Colors

local LOG_SHOWN = 15     -- log lines shown
local TICK = 1           -- seconds between repaints while a test waits for answers

local function FH() return GuildOS.FamilyHealth end
local function Fam() return GuildOS.Family end

local function hex(c)
    return string.format("%02x%02x%02x", math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255))
end
local function paint(c, text) return "|cff" .. hex(c) .. text .. "|r" end
local function soft(text) return paint(C.textSoft, text) end
local function clean(s) return (tostring(s or "?"):gsub("[|%c]", "")) end

local CANT = L["can't tell on this client"]

local STATUS = {
    sent = function() return paint(C.info, L["sent"]) end,
    received = function() return paint(C.info, L["received"]) end,
    taken = function() return paint(C.ok, L["taken"]) end,
    invited = function() return paint(C.ok, L["invited"]) end,
    lost = function() return paint(C.warn, L["lost"]) end,
}

local WHY = {
    family = L["This guild is in no family."],
    officer = L["Only an officer of the family can test the path."],
    channel = L["Not in the family channel: Rejoin first."],
    throttled = L["The family channel is busy. Try again in a few seconds."],
    lockdown = L["The game is holding chat messages right now. Try again in a moment."],
}

-- One guild's lines.
local function guildText(r)
    local tags = {}
    if r.main then tags[#tags + 1] = L["main"] end
    if r.mine then tags[#tags + 1] = L["us"] end
    if r.recruits then tags[#tags + 1] = L["takes newcomers"] end
    local head = paint(C.text, clean(r.name)) .. (#tags > 0 and soft(" (" .. table.concat(tags, ", ") .. ")") or "")
    local count
    if r.members then
        count = string.format("%d/%d", r.members, r.cap) .. (r.pct and string.format(" (%d%%)", r.pct) or "")
        local fullPct = FH():Pref("fullPct")
        if r.pct and r.pct >= fullPct then count = paint(C.warn, count) end
        local from = r.membersFrom == "site" and L["from guildos.me"] or (r.membersFrom == "answer" and L["from a test answer"] or nil)
        if from then count = count .. soft(" \194\183 " .. from) end
    else
        count = soft(L["members unknown"])
    end
    local lines = { head .. "  " .. count }
    local who
    if r.mine then
        who = string.format(L["Guild Master: %s"], clean(r.gm or "?"))
            .. (#r.officers > 0 and (" \194\183 " .. string.format(L["officers online: %s"], table.concat(r.officers, ", "))) or "")
    elseif #r.officers > 0 then
        who = (r.gm and (string.format(L["Guild Master: %s"], clean(r.gm)) .. " \194\183 ") or "")
            .. string.format(L["officers heard: %s"], table.concat(r.officers, ", "))
    else
        who = r.canHear and L["No officer heard this session."] or (L["Officers heard:"] .. " " .. CANT)
    end
    lines[#lines + 1] = soft(who)
    if not r.mine then
        local seen = r.lastSeen and string.format(L["Last officer heard: %s"], GuildOS:TimeAgo(r.lastSeen))
            or (L["Last officer heard:"] .. " " .. (r.canHear and L["Never"] or CANT))
        lines[#lines + 1] = soft(seen)
    end
    if #r.versions > 0 then
        local parts = {}
        for _, v in ipairs(r.versions) do
            local t = clean(v.who) .. " " .. clean(v.v)
            parts[#parts + 1] = v.outdated and paint(C.warn, t .. " (" .. L["outdated"] .. ")") or t
        end
        lines[#lines + 1] = soft(L["Versions:"] .. " ") .. table.concat(parts, ", ")
    elseif not r.mine then
        lines[#lines + 1] = soft(L["Versions:"] .. " " .. (r.canHear and L["none answered yet (Test path)"] or CANT))
    end
    if not r.mine then
        local ai = r.autoInvite == true and paint(C.ok, L["on"]) or (r.autoInvite == false and paint(C.warn, L["off"])
            or (r.canHear and L["unknown (Test path)"] or CANT))
        lines[#lines + 1] = soft(L["Auto-invite:"] .. " ") .. ai
    end
    return table.concat(lines, "\n")
end

local function alertText(a)
    if a.kind == "full" then
        return paint(C.warn, string.format(L["%s is nearly full: %d%%."], clean(a.guild), a.pct))
    elseif a.kind == "quiet" then
        return paint(C.warn, a.days and string.format(L["No officer of %s heard in %d days."], clean(a.guild), a.days)
            or string.format(L["No officer of %s heard since this client started listening."], clean(a.guild)))
    elseif a.kind == "noinvite" then
        return paint(C.warn, string.format(L["%s, where forwards go, answered with its auto-invite off."], clean(a.guild)))
    end
    return ""
end

-- /gos family status's first facts: where the family came from, its key's version, or the version that ended it.
local function sourceText(s)
    if not s.active then
        return paint(C.warn, s.ended and string.format(L["Family ended at key v%d (an officer's block or relay said so)."], s.ended)
            or L["This guild is in no family."])
    end
    return string.format(L["Family key: v%d"], s.version or 0) .. soft(" \194\183 "
        .. (s.source == "relay" and L["relayed by an officer"] or L["from this client's guildos.me block"]))
end

local function channelText(ch, s)
    local lines = { sourceText(s) }
    if ch.joined then
        lines[#lines + 1] = paint(C.ok, L["Joined"])
    elseif ch.refused then
        lines[#lines + 1] = paint(C.red, string.format(L["Refused (%s)"], clean(ch.refused)))
    else
        lines[#lines + 1] = paint(C.warn, L["Not joined"])
    end
    if ch.held then lines[#lines + 1] = paint(C.warn, string.format(L["Messages held for %ds after a refusal."], ch.held)) end
    if ch.throttled then lines[#lines + 1] = paint(C.warn, L["The family channel is busy. Try again in a few seconds."]) end
    if ch.addonOK then
        lines[#lines + 1] = L["Addon messages: OK"]
    else
        -- The automatic check's state (pending, or off and why): nothing for the player to type (#535).
        lines[#lines + 1] = paint(C.warn, L["Addon messages: limited on this client"])
            .. (ch.check and ("\n" .. soft(ch.check)) or "") .. "\n"
            .. soft(L["Until then invite requests go as chat lines; messages from the other guilds are still read."])
    end
    return table.concat(lines, "\n")
end

local DROP_LABEL = {
    code = L["unknown guild"], hidden = L["hidden by you"], ignored = L["ignored player"], duplicate = L["duplicate"],
    undrawn = L["no chat window shows /g"], throttled = L["server too busy"], lockdown = L["held by the game"],
    unsent = L["not sent (one line a press)"],
}

-- The shared /g, as this client lives it (Modules/Family.lua): one paragraph a guild, then the counts that are not 0.
local function sharedText(F)
    local lines = {}
    for _, row in ipairs(F:Coverage(F:OnlineRoster())) do
        local head = clean(row.guild) .. (row.mine and soft(" (" .. L["us"] .. ")") or "")
        local cov
        if row.mine and row.online then
            cov = string.format(L["%d online, %d on the channel"], row.online, row.onChannel)
            if #row.missing > 0 then
                local shown = {}
                for i = 1, math.min(#row.missing, 12) do shown[i] = clean(row.missing[i]) end
                cov = cov .. "\n" .. paint(C.warn, L["Not on the channel:"] .. " " .. table.concat(shown, ", ")
                    .. (#row.missing > 12 and (" +" .. (#row.missing - 12)) or ""))
            end
        else
            cov = string.format(L["%d on the channel"], row.onChannel)
        end
        local last = not row.mine and F:LastHeard(row.guild) or nil
        local heard = row.mine and "" or ("\n" .. soft(last and string.format(L["Last /g heard: %s, from %s"],
            GuildOS:TimeAgo(last.t), clean(last.who)) or L["No /g heard from this guild yet."]))
        lines[#lines + 1] = head .. "\n" .. cov .. heard
    end
    local s = F.stats
    local e = s.echo
    lines[#lines + 1] = L["Your /g:"] .. " " .. string.format(L["sent %d, reached the channel %d, lost %d"], e.sent, e.confirmed, e.lost)
        .. (F:OnePerPress() and ("\n" .. soft(L["Each /g goes to the family in one line (a second line did not get through)."])) or "")
    local drops = {}
    for _, k in ipairs(F.DROPS) do
        local n = s.drop[k] or 0
        if n > 0 then drops[#drops + 1] = DROP_LABEL[k] .. " " .. n end
    end
    lines[#lines + 1] = drops[1] and (L["Not shown or not delivered:"] .. " " .. table.concat(drops, " \194\183 "))
        or soft(L["Every family /g heard was shown."])
    local old = F:Outdated()
    if #old > 0 then
        local names = {}
        for i = 1, math.min(#old, 12) do names[i] = clean(old[i].who) .. (old[i].v and (" " .. clean(old[i].v)) or "") end
        lines[#lines + 1] = paint(C.warn, string.format(L["Older than %s (the shared /g may not show in their chat addon):"], F.OLD_VERSION)
            .. " " .. table.concat(names, ", ") .. (#old > 12 and (" +" .. (#old - 12)) or ""))
    end
    return table.concat(lines, "\n\n")
end

local function pingText(p, routing)
    if not p then return soft(L["Sends a test to every family guild's officers and lists who answers within 10 seconds."]) end
    local by = {}
    for who, a in pairs(p.answers) do
        by[a.guild] = by[a.guild] or {}
        by[a.guild][#by[a.guild] + 1] = clean(who) .. (a.v and (" " .. clean(a.v)) or "")
            .. (a.kv and soft(" " .. string.format(L["key v%d"], a.kv)) or "")
    end
    local lines = { p.done and L["Test done."] or L["Waiting for answers..."] }
    local any = false
    for _, g in ipairs(routing and routing.order or {}) do
        if by[g] then
            table.sort(by[g])
            any = true
            lines[#lines + 1] = clean(g) .. ": " .. paint(C.ok, table.concat(by[g], ", "))
        elseif p.done and g ~= Fam():Mine() then
            lines[#lines + 1] = clean(g) .. ": " .. paint(C.warn, L["no answer"])
        end
    end
    if p.done then
        local s = FH():Source()
        lines[#lines + 1] = soft(string.format(L["Only clients on the same family key (v%d) can answer: a guild that never answers may hold another key version."], s.version or 0))
        -- Heard is not reachable: another guild's officer answers only when its rank counts as the main's 0-1 there.
        lines[#lines + 1] = soft(L["Officers of the other guilds answer only when their rank counts as the main guild's rank 0 or 1. An officer heard on the channel may not answer."])
    end
    if p.done and not any then
        lines[#lines + 1] = soft(FH():CanHear()
            and L["Nobody answered: no officer online, or they run an older version, or their client can't answer."]
            or (L["Answers:"] .. " " .. CANT))
    end
    return table.concat(lines, "\n")
end

local function logText(log)
    if #log == 0 then return soft(L["No forwarded recruits yet."]) end
    local lines = {}
    for i = 1, math.min(#log, LOG_SHOWN) do
        local e = log[i]
        local st = STATUS[e.s] and STATUS[e.s]() or clean(e.s)
        local dir = e.dir == "out" and string.format(L["to %s"], clean(e.g)) or string.format(L["from %s"], clean(e.g))
        lines[#lines + 1] = soft(GuildOS:TimeAgo(e.u or e.t)) .. "  " .. clean(e.n) .. "  " .. soft(dir) .. "  " .. st
            .. (e.by and soft(" \194\183 " .. clean(e.by)) or "")
    end
    return table.concat(lines, "\n")
end

local function routingText(r, canEdit)
    if not r then return "" end
    local lines = {
        L["Guild order:"] .. " " .. clean(table.concat(r.order, " \194\183 ")),
        string.format(L["Forwards go to: %s"], clean(r.target or "-")),
    }
    if r.full and r.recruitTo then
        lines[#lines + 1] = string.format(L["%s is full: newcomers go to %s."], clean(r.main), clean(r.recruitTo))
    elseif r.full then
        lines[#lines + 1] = paint(C.warn, string.format(L["%s is full and no branch takes newcomers: nobody is invited."], clean(r.main)))
    else
        lines[#lines + 1] = string.format(L["%s is not full."], clean(r.main))
    end
    lines[#lines + 1] = soft(canEdit and L["Set on guildos.me: as a Guild Master of the family you can change it there."]
        or L["Read-only: only a Guild Master of a family guild can change it, on guildos.me."])
    return table.concat(lines, "\n")
end

function GuildOS:CreateFamilyPanel(parent, _win)
    local Forms = GuildOS.Forms
    local board = UI:CreateBoard(parent, { name = "GuildOSFamilyBoard" })
    local function textRow(card, size)
        local fs = UI:CreateText(card, "", size or UI.SP.META, card.ink.r, card.ink.g, card.ink.b)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(true)
        card:Add(fs, { place = function(f, w)
            f:SetWidth(math.max(1, w))
            return math.ceil(tonumber(f:GetStringHeight()) or 14)
        end })
        return fs
    end

    local guildsCard = board:Card(L["Guilds"], { col = 1 })
    local guildsFS = textRow(guildsCard, 12)
    local alertsCard = board:Card(L["Alerts"], { col = 2 })
    local alertsFS = textRow(alertsCard, 12)

    local chanCard = board:Card(L["Family channel"], { col = 2 })
    local chanFS = textRow(chanCard, 12)
    local rejoinBtn = Forms:Button(chanCard, L["Rejoin"])
    -- A hardware click: the ping goes as a line of the channel from it where addon messages are limited.
    local testBtn = Forms:Button(chanCard, L["Test path"], "primary")
    chanCard:Actions({ rejoinBtn, testBtn })
    local pingFS = textRow(chanCard, 12)

    local sharedCard = board:Card(L["Shared /g"], { col = 2 })
    local sharedFS = textRow(sharedCard, 12)

    local logCard = board:Card(L["Forwarded recruits"], { col = 1 })
    local logFS = textRow(logCard, 12)

    local meCard = board:Card(L["This character"], { col = 2 })
    local aiChk = meCard:Check(L["Auto-invite (whisper keyword and family jobs)"], nil,
        { shown = function() return GuildOS:IsOfficer() and FH():AutoInvite() ~= nil end })
    aiChk.checkbox.onChanged = function(_, checked) FH():SetAutoInvite(checked) end
    local whChk = meCard:Check(L["Whisper the player when I send them to a family guild"],
        L["They read which guild of the family invites them, and that it will be soon."],
        { shown = function() return Fam():CanForward() end })
    whChk.checkbox.onChanged = function(_, checked) Fam():SetForwardWhispers(checked) end
    -- The whisper's own text, where Family has one (Family:WhisperTemplate); nothing is invented here.
    local hasText = function() return Fam().WhisperTemplate ~= nil and Fam():CanForward() end
    local textBox = UI:CreateInput(meCard, 300, Forms.FIELD_H, { max = Fam().WHISPER_MAX or 200 })
    local textSave = Forms:Button(meCard, L["Save"])
    meCard:Field(L["Whisper text:"], textBox, { button = textSave, shown = hasText,
        hint = L["%s: our guild, then theirs. Empty: the default."] })
    local pctBox = UI:CreateInput(meCard, 60, Forms.FIELD_H, { numeric = true, max = 3 })
    local daysBox = UI:CreateInput(meCard, 60, Forms.FIELD_H, { numeric = true, max = 2 })
    meCard:Pair(Forms:MakeField(meCard, L["Nearly full at"] .. " (%)", pctBox, { w = 80 }),
                Forms:MakeField(meCard, L["No officer heard for"] .. " (" .. L["days"] .. ")", daysBox, { w = 80 }))
    local saveBtn = Forms:Button(meCard, L["Save"])
    meCard:Actions({ saveBtn })

    local routeCard = board:Card(L["Family-wide routing"], { col = 1 })
    local routeFS = textRow(routeCard, 12)

    local ticker
    local function refresh()
        local H = FH()
        if not (H and Fam() and parent:IsVisible()) then return end
        local rows = H:Rows()
        local parts = {}
        for i, r in ipairs(rows) do parts[i] = guildText(r) end
        guildsFS:SetText(#parts > 0 and table.concat(parts, "\n\n") or soft(L["This guild is in no family."]))
        local alerts = H:CurrentAlerts(rows)
        local al = {}
        for i, a in ipairs(alerts) do al[i] = alertText(a) end
        alertsFS:SetText(#al > 0 and table.concat(al, "\n") or paint(C.ok, L["No alerts."]))
        chanFS:SetText(channelText(H:Channel(), H:Source()))
        local routing = H:Routing()
        pingFS:SetText(pingText(H:Ping(), routing))
        sharedFS:SetText(sharedText(Fam()))
        logFS:SetText(logText(H:Log()))
        routeFS:SetText(routingText(routing, H:CanEdit()))
        testBtn:SetEnabled(Fam():CanForward())
        aiChk.checkbox:SetChecked(H:AutoInvite() == true)
        whChk.checkbox:SetChecked(Fam():ForwardWhispers())
        if hasText() and not textBox:HasFocus() then textBox:SetText(Fam():WhisperTemplate() or "") end
        if not pctBox:HasFocus() then pctBox:SetText(tostring(H:Pref("fullPct"))) end
        if not daysBox:HasFocus() then daysBox:SetText(tostring(H:Pref("quietDays"))) end
        board:Layout()
        local p = H:Ping()
        if p and not p.done and not ticker then
            ticker = GuildOS.Compat.NewTicker(TICK, function()
                local q = FH():Ping()
                if not (q and not q.done and parent:IsVisible()) then
                    if ticker then ticker:Cancel() end
                    ticker = nil
                end
                refresh()
            end)
        end
    end

    rejoinBtn:SetScript("OnClick", function()
        Fam():HandleCommand("join")
        refresh()
    end)
    testBtn:SetScript("OnClick", function()
        local ok, why, left = FH():TestPath()
        if not ok then
            GuildOS:Print(why == "wait" and string.format(L["Wait %ds before testing again."], left or 0) or (WHY[why] or WHY.channel))
        end
        refresh()
    end)
    textSave:SetScript("OnClick", function()
        if Fam().SetWhisperTemplate then Fam():SetWhisperTemplate(textBox:GetText() or "") end
        textBox:ClearFocus()
        refresh()
    end)
    local function saveThresholds()
        FH():SetPref("fullPct", pctBox:GetText())
        FH():SetPref("quietDays", daysBox:GetText())
        pctBox:ClearFocus()
        daysBox:ClearFocus()
        refresh()
    end
    saveBtn:SetScript("OnClick", saveThresholds)
    pctBox:SetScript("OnEnterPressed", saveThresholds)
    daysBox:SetScript("OnEnterPressed", saveThresholds)

    -- Only while it is on screen (memory audit): showing it refreshes it anyway.
    FH().onChange = function() if parent:IsVisible() then refresh() end end
    parent:HookScript("OnShow", refresh)
    return refresh
end
