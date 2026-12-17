----------------------------------------------------------------------
-- GuildOS Lite - the prompts the shared modules raise (issue #480)
-- The questions the full addon asks in its own skinned windows, asked here in plain game windows
-- (Compat.StockWindow, UIPanelButtonTemplate, InputBoxTemplate, a check box of the game's). The decisions are the
-- modules' own, as in the full addon:
--   * GuildOS:ShowAltPrompt           your own characters: link them as alts (AltAutoDetect: Accept, Decline)
--   * GuildOS:ShowAltRemovedDialog    alts still in the guild after a removal: ban the group (AltDeparture)
--   * GuildOS:ShowMainLeftDialog      a main left: set another main, unlink, keep (AltDeparture)
--   * GuildOS:ShowDeparturePopup      who left: officer note, ban or suspend (Departure: Save, Dismiss)
--   * GuildOS:ShowWelcomeBackNotice   a former member is back (Departure)
--   * GuildOS:JoinRequestsHeard       a join request: a small notice; the list is on Lite's Options page
--   * GuildOS:ShowWarnDialog          /gos warn (Discipline:Warn)
-- What Lite cannot do from here: removing members (the full addon's bulk actions) is left to the game's /gremove.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)

local L = GuildOS.L
local UI = GuildOS.UI
local Compat = GuildOS.Compat

local PAD, W = 14, 460

local function window(name, title, h)
    local f = Compat.StockWindow(name, title, W, h or 200)
    tinsert(UISpecialFrames, name)
    return f
end

local function text(parent, font, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    fs:SetWidth(width or (W - 2 * PAD))
    return fs
end

-- A column of rows laid top down from the window's content top: place(widget, height[, x]) puts each one under
-- the last, and fit() sizes the window to them and its button row.
local function stack(f)
    local y = f.contentTop - 6
    local s = {}
    function s.place(w, h, x)
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + (x or 0), y)
        y = y - (h or 20) - 6
        return w
    end
    function s.text(fs)
        local h = math.ceil(fs:GetStringHeight() or 14)
        return s.place(fs, h)
    end
    function s.fit() f:SetHeight(-y + 44) end
    return s
end

local function check(parent, label)
    local b, fs = Compat.StockCheck(parent, label)
    b:SetSize(24, 24)
    b.labelFS = fs
    return b
end

----------------------------------------------------------------------
-- Your own characters (AltAutoDetect)
----------------------------------------------------------------------
local altPrompt

local function accountName(key)
    for k, info in pairs(type(GuildOSDB) == "table" and GuildOSDB.accountChars or {}) do
        if type(info) == "table" and GuildOS:LocalMemberKey(k) == key then return info.name, info.class end
    end
    return key:match("^([^-]+)") or key
end

function GuildOS:ShowAltPrompt(plan, manual)
    local AAD = GuildOS.AltAutoDetect
    if not AAD or type(plan) ~= "table" or type(plan.list) ~= "table" or #plan.list == 0 then return nil end
    local f = altPrompt
    if not f then
        f = window("GuildOSLiteAltPrompt", L["Your characters"], 260)
        f.text = text(f)
        f.checks = {}
        f.asLbl = text(f, "GameFontHighlight", 160)
        f.asLbl:SetText(L["Link them as alts of"])
        f.pick = UI:CreateDropdown(f, 180, 22)
        f.linkBtn = UI:CreateButton(f, L["Link selected"], 120, 22)
        f.laterBtn = UI:CreateButton(f, L["Not now"], 90, 22)
        f.neverBtn = UI:CreateButton(f, L["Don't ask again"], 130, 22)
        f.linkBtn:SetPoint("BOTTOMLEFT", PAD, 12)
        f.laterBtn:SetPoint("LEFT", f.linkBtn, "RIGHT", 6, 0)
        f.neverBtn:SetPoint("LEFT", f.laterBtn, "RIGHT", 6, 0)
        f.laterBtn:SetScript("OnClick", function() f:Hide() end)
        altPrompt = f
    end
    local lines = {}
    local function fill()
        local s = stack(f)
        lines = AAD.Candidates(plan, f.pick:GetValue() or plan.main)
        local names = {}
        for i, k in ipairs(lines) do names[i] = { key = k, name = (accountName(k)) } end
        f.text:SetText(string.format(L["These characters are on your account: %s."],
            GuildOS.AltDeparture and GuildOS.AltDeparture.ColoredNames(names) or ""))
        s.text(f.text)
        for _, cb in ipairs(f.checks) do cb:Hide() end
        for i, k in ipairs(lines) do
            local cb = f.checks[i]
            if not cb then cb = check(f, ""); f.checks[i] = cb end
            cb.key = k
            cb.labelFS:SetText(names[i].name)
            cb:SetChecked(true)
            cb:Show()
            s.place(cb, 22)
        end
        s.place(f.asLbl, 16)
        s.place(f.pick, 22)
        s.fit()
    end
    local opts = {}
    for i, k in ipairs(plan.choices or {}) do opts[i] = { value = k, text = (accountName(k)) } end
    f.pick:SetOptions(opts)
    f.pick:SetValue(plan.main)
    f.pick.onSelect = function() fill() end
    fill()
    f.linkBtn:SetScript("OnClick", function()
        local picked = {}
        for i, cb in ipairs(f.checks) do
            if lines[i] and cb:IsShown() and cb:GetChecked() then picked[cb.key] = true end
        end
        f:Hide()
        AAD:Accept(plan, f.pick:GetValue() or plan.main, picked)
    end)
    f.neverBtn:SetScript("OnClick", function()
        f:Hide()
        AAD:Decline(plan)
    end)
    f.laterBtn:SetText(manual and L["Close"] or L["Not now"])
    f:Show()
    return f
end

----------------------------------------------------------------------
-- Alts still in the guild after a removal; a main who left (AltDeparture)
----------------------------------------------------------------------
local removedDialog
function GuildOS:ShowAltRemovedDialog(groups)
    local AD = GuildOS.AltDeparture
    if not AD or type(groups) ~= "table" or #groups == 0 then return end
    local f = removedDialog
    if not f then
        f = window("GuildOSLiteAltRemoved", L["Alts still in the guild"], 260)
        f.body = text(f)
        f.banTitle = text(f, "GameFontNormal")
        f.banTitle:SetText(L["Or ban the whole group"])
        f.reasonLbl = text(f, "GameFontHighlightSmall", 200)
        f.reasonLbl:SetText(L["Reason"])
        f.reason = UI:CreateInput(f, 220, 22, { max = 80 })
        f.daysLbl = text(f, "GameFontHighlightSmall")
        f.daysLbl:SetText(L["days"] .. " " .. L["(empty: permanent)"])
        f.days = UI:CreateInput(f, 50, 22, { numeric = true, max = 4 })
        f.noteLbl = text(f, "GameFontHighlightSmall")
        f.noteLbl:SetText(L["Note (kept only on your client, never sent)"])
        f.note = UI:CreateInput(f, W - 2 * PAD - 10, 22, { max = GuildOS.BanList and GuildOS.BanList.SHARE_NOTE_MAX or 200 })
        f.banBtn = UI:CreateButton(f, L["Ban the group"], 150, 22)
        f.result = text(f, "GameFontHighlightSmall")
        f.nothing = UI:CreateButton(f, L["Do nothing"], 110, 22)
        f.nothing:SetPoint("BOTTOMRIGHT", -PAD, 12)
        f.nothing:SetScript("OnClick", function() f:Hide() end)
        removedDialog = f
    end
    local lines = {}
    for _, g in ipairs(groups) do
        lines[#lines + 1] = string.format(L["%s was removed. Still in the guild from the same player: %s"],
            g.name, AD.ColoredNames(g.others))
    end
    f.body:SetText(table.concat(lines, "\n"))
    local officer = GuildOS:IsOfficer()
    local s = stack(f)
    s.text(f.body)
    for _, w in ipairs({ f.banTitle, f.reasonLbl, f.reason, f.daysLbl, f.days, f.noteLbl, f.note, f.banBtn }) do w:SetShown(officer) end
    if officer then
        s.place(f.banTitle, 16); s.place(f.reasonLbl, 12); s.place(f.reason, 22, 6); s.place(f.daysLbl, 12)
        s.place(f.days, 22, 6); s.place(f.noteLbl, 12); s.place(f.note, 22, 6); s.place(f.banBtn, 22)
    end
    s.place(f.result, 28)
    s.fit()
    f.reason:SetText(""); f.days:SetText(""); f.note:SetText(""); f.result:SetText("")
    f.banBtn:Enable()
    f.nothing:SetText(L["Do nothing"])
    f.banBtn:SetScript("OnClick", function()
        local days = tonumber(strtrim(f.days:GetText() or ""))
        if days and days <= 0 then days = nil end
        local n = AD:BanGroups(groups, f.reason:GetText(), days, f.note:GetText())
        if n > 0 then
            f.banBtn:Disable()
            f.result:SetText(days and string.format(L["%d banned for %d days."], n, days) or string.format(L["%d banned for good."], n))
            f.nothing:SetText(L["Close"])
        else
            f.result:SetText(L["Nobody was banned."])
        end
    end)
    f:Show()
    return f
end

local leftDialog
function GuildOS:ShowMainLeftDialog(info)
    local AD = GuildOS.AltDeparture
    if not AD or type(info) ~= "table" or type(info.others) ~= "table" or #info.others == 0 then return end
    local f = leftDialog
    if not f then
        f = window("GuildOSLiteMainLeft", L["A main left the guild"], 200)
        f.body = text(f)
        f.pick = UI:CreateDropdown(f, 200, 22)
        f.setBtn = UI:CreateButton(f, "", 200, 22)
        f.result = text(f, "GameFontHighlightSmall")
        f.keepBtn = UI:CreateButton(f, L["Keep"], 100, 22)
        f.keepBtn:SetPoint("BOTTOMRIGHT", -PAD, 12)
        f.unlinkBtn = UI:CreateButton(f, L["Unlink"], 100, 22)
        f.unlinkBtn:SetPoint("RIGHT", f.keepBtn, "LEFT", -6, 0)
        leftDialog = f
    end
    local others = info.others
    f.body:SetText(string.format(info.orphan
        and L["%s is not in the guild any more and still has %d alt(s) in it: %s. Did the main change?"]
        or L["%s left and still has %d alt(s) in the guild: %s. Did the main change?"],
        info.name, #others, AD.ColoredNames(others)))
    local s = stack(f)
    s.text(f.body); s.place(f.pick, 22); s.place(f.setBtn, 22); s.place(f.result, 28); s.fit()
    local opts = {}
    for i, m in ipairs(others) do opts[i] = { value = m.key, text = m.name } end
    f.pick:SetOptions(opts)
    local function label()
        local key = f.pick:GetValue()
        f.setBtn:SetText(string.format(L["Set %s as main"], key and (key:match("^([^-]+)") or key) or "?"))
    end
    f.pick.onSelect = label
    f.pick:SetValue(others[1].key)
    label()
    f.result:SetText("")
    f.keepBtn:SetText(L["Keep"])
    f.setBtn:Enable(); f.unlinkBtn:Enable()
    local function done(ok, why, line)
        if ok then
            f.result:SetText(line)
            f.setBtn:Disable(); f.unlinkBtn:Disable()
            f.keepBtn:SetText(L["Close"])
        else
            f.result:SetText(AD.WhyText(why))
        end
    end
    f.keepBtn:SetScript("OnClick", function()
        if info.orphan and AD.KeepOrphan then AD:KeepOrphan(info.key) end
        f:Hide()
    end)
    f.setBtn:SetScript("OnClick", function()
        local key = f.pick:GetValue()
        local ok, why = AD:SetNewMain(info.key, key)
        done(ok, why, string.format(L["%s is the main now, for every officer."], key and (key:match("^([^-]+)") or key) or "?"))
    end)
    f.unlinkBtn:SetScript("OnClick", function()
        local ok, why = AD:Unlink(info.key)
        done(ok, why, L["The alts are unlinked."])
    end)
    f:Show()
    return f
end

----------------------------------------------------------------------
-- Who left (Departure): the officers' note, and ban or suspend the player's characters
----------------------------------------------------------------------
local departure
local FLAGS = { { value = "none", text = L["No flag"] }, { value = "ban", text = L["Ban permanently"] },
                { value = "suspend", text = L["Suspend for"] } }

local function fillDeparture(f, h, i, n)
    local DP = GuildOS.Departure
    local fresh = f.h ~= h
    f.h = h
    f.title:SetText((h.how == "kick" and L["Removed from the guild"] or L["Left the guild"])
        .. (n > 1 and ("  " .. string.format(L["%d of %d"], i, n)) or ""))
    local lines = { DP.Header(h) }
    if h.handledBy then lines[#lines + 1] = string.format(L["Handled by %s"], h.handledBy) end
    local chars = {}
    for _, c in ipairs(DP:Linked(h)) do
        chars[#chars + 1] = DP.Colored(c) .. " (" .. (c.me and L["you"] or (c.inGuild and L["in the guild"] or L["already gone"])) .. ")"
    end
    if #chars > 0 then lines[#lines + 1] = L["Their characters"] .. ": " .. table.concat(chars, ", ") end
    f.body:SetText(table.concat(lines, "\n"))
    if fresh then
        local MH = GuildOS.MemberHistory
        local note = MH and MH.NoteFor and MH:NoteFor(h.key)
        f.noteBox:SetText(note and note.text or "")
        f.flag:SetValue("none")
        f.daysBox:SetText("")
        f.result:SetText("")
    end
    local s = stack(f)
    s.text(f.body); s.place(f.noteLbl, 12); s.place(f.noteBox, 22, 6); s.place(f.flagLbl, 12); s.place(f.flag, 22)
    s.place(f.daysBox, 22, 6); s.place(f.result, 28); s.fit()
    if h.handledBy then f.saveBtn:Disable() else f.saveBtn:Enable() end
    f.dismissBtn:SetText(h.handledBy and L["Close"] or L["Dismiss"])
    f.nextBtn:SetShown(n > 1)
end

function GuildOS:ShowDeparturePopup()
    local DP = GuildOS.Departure
    if not DP then return nil end
    local list = DP:Shown()
    if #list == 0 then
        if departure then departure:Hide() end
        return nil
    end
    local f = departure
    if not f then
        f = window("GuildOSLiteDeparture", L["Left the guild"], 300)
        f.body = text(f)
        f.noteLbl = text(f, "GameFontHighlightSmall")
        f.noteLbl:SetText(L["Permanent officer note (officers only)"])
        f.noteBox = UI:CreateInput(f, W - 2 * PAD - 10, 22, { max = 200 })
        f.flagLbl = text(f, "GameFontHighlightSmall")
        f.flagLbl:SetText(L["Flag"])
        f.flag = UI:CreateDropdown(f, 200, 22)
        f.flag:SetOptions(FLAGS)
        f.daysBox = UI:CreateInput(f, 60, 22, { numeric = true, max = 3 })
        f.result = text(f, "GameFontHighlightSmall")
        f.saveBtn = UI:CreateButton(f, L["Save"], 100, 22)
        f.saveBtn:SetPoint("BOTTOMLEFT", PAD, 12)
        f.dismissBtn = UI:CreateButton(f, L["Dismiss"], 100, 22)
        f.dismissBtn:SetPoint("LEFT", f.saveBtn, "RIGHT", 6, 0)
        f.nextBtn = UI:CreateButton(f, L["Next"], 80, 22)
        f.nextBtn:SetPoint("BOTTOMRIGHT", -PAD, 12)
        departure = f
    end
    local function current(l)
        for i, h in ipairs(l) do if h == f.h then return h, i end end
        return l[1], 1
    end
    local h, i = current(list)
    fillDeparture(f, h, i, #list)
    f.nextBtn:SetScript("OnClick", function()
        local l = DP:Shown()
        local _, at = current(l)
        local nh = l[at % #l + 1]
        if nh then fillDeparture(f, nh, at % #l + 1, #l) end
    end)
    f.dismissBtn:SetScript("OnClick", function() DP:Dismiss(f.h) end)
    f.saveBtn:SetScript("OnClick", function()
        local h0 = f.h
        local flag = f.flag:GetValue()
        local ok, did = DP:Save(h0, { note = f.noteBox:GetText(), flag = flag ~= "none" and flag or nil,
            days = tonumber(f.daysBox:GetText() or "") })
        if not ok then
            f.result:SetText(did == "days" and string.format(L["Write the days of the suspension (1-%d)."], DP.SUSPEND_MAX)
                or L["|cffFF4444Officers only.|r"])
            return
        end
        local parts = {}
        if did.note then parts[#parts + 1] = L["note saved"] end
        if did.banned and did.banned > 0 then parts[#parts + 1] = string.format(L["%d banned"], did.banned) end
        GuildOS:Print(string.format(L["%s: handled (%s)."], h0.name, #parts > 0 and table.concat(parts, ", ") or L["nothing to write"]))
    end)
    f:Show()
    return f
end

if GuildOS.Departure then
    GuildOS.Departure.uiRefresh = function()
        if departure and departure:IsShown() then GuildOS:ShowDeparturePopup() end
    end
end

local welcome
function GuildOS:ShowWelcomeBackNotice(r)
    if type(r) ~= "table" then return nil end
    local f = welcome
    if not f then
        f = window("GuildOSLiteWelcomeBack", L["Welcome back"], 180)
        f:ClearAllPoints()
        f:SetPoint("TOP", UIParent, "TOP", 0, -160)
        f.body = text(f)
        local ok = UI:CreateButton(f, L["Close"], 100, 22)
        ok:SetPoint("BOTTOMRIGHT", -PAD, 12)
        ok:SetScript("OnClick", function() f:Hide() end)
        welcome = f
    end
    f.title:SetText(r.warn and L["A banned player is back"] or r.title or L["Welcome back"])
    local lines = {}
    if r.warn then lines[#lines + 1] = "|cffff4444" .. tostring(r.title or "") .. "|r" end
    for _, line in ipairs(r.lines or {}) do lines[#lines + 1] = line end
    f.body:SetText(table.concat(lines, "\n"))
    local s = stack(f)
    s.text(f.body)
    s.fit()
    f:Show()
    return f
end

----------------------------------------------------------------------
-- A join request (JoinRequests): a small notice; the list, Invite and Decline are on Lite's Options page
----------------------------------------------------------------------
local toast
local TOAST_SECONDS = 10

function GuildOS:ShowJoinRequests() GuildOS:OpenLiteOptions() end

function GuildOS:_JoinRequestToastNow(r)
    if not toast then
        toast = window("GuildOSLiteJoinToast", L["New guild request"], 110)
        toast:ClearAllPoints()
        toast:SetPoint("TOP", UIParent, "TOP", 0, -150)
        toast:SetWidth(300)
        toast.who = text(toast, "GameFontHighlight", 270)
        toast.who:SetPoint("TOPLEFT", PAD, toast.contentTop - 6)
        toast.open = UI:CreateButton(toast, L["Click to see"], 140, 22)
        toast.open:SetPoint("BOTTOM", 0, 12)
        toast.open:SetScript("OnClick", function() toast:Hide(); GuildOS:OpenLiteOptions() end)
    end
    local detail = {}
    if r.class or r.level then detail[#detail + 1] = ((r.class or "") .. " " .. (r.level or "")) end
    if r.note then detail[#detail + 1] = "\226\128\156" .. r.note .. "\226\128\157" end
    toast.who:SetText(tostring(r.character) .. (#detail > 0 and (", " .. table.concat(detail, ", ")) or ""))
    toast.shownAt = GetTime()
    local shownAt = toast.shownAt
    toast:Show()
    Compat.After(TOAST_SECONDS, function() if toast.shownAt == shownAt then toast:Hide() end end)
    return toast
end

function GuildOS:JoinRequestsHeard(r)
    if not r then return end
    self:ShowWhenClear("joinrequest:" .. tostring(r.character), function() return self:_JoinRequestToastNow(r) end)
end

----------------------------------------------------------------------
-- /gos warn (Discipline): the reason, the whisper from the guild's template, an officer note, "only record it"
----------------------------------------------------------------------
local OUTCOME = {
    sent = L["Warning filed and whispered."],
    silent = L["Warning filed, without a whisper."],
    offline = L["Warning filed. %s is offline: no whisper went."],
    locked = L["Warning filed. The game is holding the chat: no whisper went."],
    failed = L["Warning filed, but the whisper did not go."],
}

local warn
function GuildOS:ShowWarnDialog(playerKey, name, opts)
    local D = GuildOS.Discipline
    if not D then return end
    if not GuildOS:IsOfficer() then
        GuildOS:Print(L["|cffFF4444Officers only.|r"])
        return
    end
    opts = opts or {}
    local f = warn
    if not f then
        f = window("GuildOSLiteWarn", "", 300)
        f.sub = text(f, "GameFontHighlightSmall")
        f.reason = UI:CreateDropdown(f, 220, 22)
        local reasons = {}
        for _, r in ipairs(D.REASONS) do reasons[#reasons + 1] = { value = r, text = D.ReasonText(r) } end
        f.reason:SetOptions(reasons)
        f.msgLbl = text(f, "GameFontHighlightSmall")
        f.msgLbl:SetText(L["The whisper (you can edit it before sending)"])
        f.msg = UI:CreateInput(f, W - 2 * PAD - 10, 22, { max = D.WHISPER_MAX })
        f.noteLbl = text(f, "GameFontHighlightSmall")
        f.noteLbl:SetText(L["Officer note (only officers see it)"])
        f.note = UI:CreateInput(f, W - 2 * PAD - 10, 22, { max = D.NOTE_MAX })
        f.silent = check(f, L["Only record it, without a whisper"])
        f.result = text(f, "GameFontHighlightSmall")
        f.warnBtn = UI:CreateButton(f, L["Warn"], 100, 22)
        f.warnBtn:SetPoint("BOTTOMRIGHT", -PAD, 12)
        f.cancel = UI:CreateButton(f, L["Cancel"], 100, 22)
        f.cancel:SetPoint("RIGHT", f.warnBtn, "LEFT", -6, 0)
        f.cancel:SetScript("OnClick", function() f:Hide() end)
        f.confirm = UI:CreateButton(f, L["Confirm"], 100, 22)
        f.confirm:SetPoint("BOTTOMLEFT", PAD, 12)
        warn = f
    end
    local step = D:StepOf(playerKey)
    f.title:SetText(string.format(L["Warn %s"], name))
    f.sub:SetText(string.format(L["Now on step %d; this warning makes it %d."], step, math.min(10, step + 1)))
    local start = "conduct"
    for _, r in ipairs(D.REASONS) do if r == opts.reason then start = r end end
    f.reason:SetValue(start)
    local function refill()
        f.msg:SetText(D.Fill(D:GetTemplates()[D.TemplateFor(step + 1)], { name = name,
            reason = D.ReasonText(f.reason:GetValue()), step = math.min(10, step + 1) }))
    end
    f.reason.onSelect = refill
    refill()
    f.note:SetText(""); f.silent:SetChecked(false); f.result:SetText("")
    f.warnBtn:Show(); f.warnBtn:Enable(); f.confirm:Hide()
    f.cancel:SetText(L["Cancel"])
    local s = stack(f)
    s.text(f.sub); s.place(f.reason, 22); s.place(f.msgLbl, 12); s.place(f.msg, 22, 6); s.place(f.noteLbl, 12)
    s.place(f.note, 22, 6); s.place(f.silent, 24); s.place(f.result, 30); s.fit()
    f.warnBtn:SetScript("OnClick", function()
        local reason = f.reason:GetValue()
        local w, how = D:Warn(playerKey, name, reason, { text = f.msg:GetText(), note = f.note:GetText(),
            excerpt = opts.excerpt, silent = f.silent:GetChecked() and true or false })
        if not w then f.result:SetText(L["Nothing was filed."]); return end
        local line = string.format(OUTCOME[how] or OUTCOME.failed, name)
        f.warnBtn:Hide()
        f.cancel:SetText(L["Close"])
        local sg = D.Suggestion(D:GetLadder(), w.level, D:GetPunishRank())
        if sg then
            if sg.action == "rank" and not sg.rank then
                line = line .. "\n" .. L["The guild's ladder suggests the punishment rank, but none is set: set it on the member's record."]
            else
                line = line .. "\n" .. (sg.action == "rank" and string.format(L["Suggested: move %s to the rank %s."], name, sg.rank)
                    or string.format(L["Suggested: ban %s for %d days."], name, sg.days))
                f.confirm:Show()
                f.cancel:SetText(L["Not now"])
                f.confirm:SetScript("OnClick", function() D:ApplySuggestion(name, sg, reason, playerKey); f:Hide() end)
            end
        end
        f.result:SetText(line)
    end)
    f:Show()
    return f
end
