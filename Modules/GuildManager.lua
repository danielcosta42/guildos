----------------------------------------------------------------------
-- Guild OS - Guild Manager (Leadership Suite)
-- Officer-gated guild leadership tools: rank changes, kicks, MOTD / Guild
-- Info editing, inactivity reports, promotion suggestions, and a local
-- action log. Business logic only — no UI frames (Rule 2 / Rule 10).
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local GuildManager = {}
GuildOS.GuildManager = GuildManager
local L = GuildOS.L

-- Cap on the locally-stored action log (ring buffer; oldest entries dropped).
local LOG_MAX = 200
-- Default inactivity threshold (days) for the purge report.
local DEFAULT_INACTIVE_DAYS = 30
GuildManager.DEFAULT_INACTIVE_DAYS = DEFAULT_INACTIVE_DAYS
GuildManager.INACTIVE_DAYS_MAX = 3650   -- ten years: the box takes 4 digits

-- The Inactivity screen's threshold, saved (db.settings.inactiveDays): it was the screen's own field and went back
-- to 30 on every /reload. The digest and the home counts read the same days. A bad saved value reads as the default.
function GuildManager:InactiveDays()
    local n = GuildOS.Finite and GuildOS.Finite(GuildOS:GetSetting("inactiveDays")) or tonumber(GuildOS:GetSetting("inactiveDays"))
    if not n or n < 1 or n > GuildManager.INACTIVE_DAYS_MAX then return DEFAULT_INACTIVE_DAYS end
    return math.floor(n)
end

-- 1 to INACTIVE_DAYS_MAX whole days (a fraction is floored); what is kept.
function GuildManager:SetInactiveDays(n)
    n = tonumber(n)
    if not n or n ~= n then return self:InactiveDays() end
    n = math.floor(n)
    if n < 1 then n = 1 elseif n > GuildManager.INACTIVE_DAYS_MAX then n = GuildManager.INACTIVE_DAYS_MAX end
    GuildOS:SetSetting("inactiveDays", n)
    return n
end

--- Whether the Inactivity list hides who is on the safe list (#682): on unless the officer turned it off.
function GuildManager:InactiveHideSafe()
    return GuildOS:GetSetting("inactiveHideSafe") ~= false
end

function GuildManager:SetInactiveHideSafe(on)
    GuildOS:SetSetting("inactiveHideSafe", on and true or false)
end
-- Attendance % at/above which a non-officer member is flagged a promotion candidate in the suggestions view:
-- the "Promote regulars" preset's own threshold (#448 B8), so Suggestions and Presets never disagree.
local PROMO_ATTENDANCE_MIN = 80
local function promoAttendanceMin()
    local MP = GuildOS.ModPresets
    return (MP and MP.PromoteAttendance and MP:PromoteAttendance()) or PROMO_ATTENDANCE_MIN
end

function GuildManager:Initialize()
    if not GuildOS.db.managementLog then
        -- Ring buffer of { action, target, detail, author, timestamp }.
        GuildOS.db.managementLog = {}
    end
    -- The one-click row buttons (ADR-0068): the roster confirms their change; a block while one runs its line
    -- sends the rows back to the Bulk actions queue for the session.
    if not self.rowEvents then
        local f = CreateFrame("Frame")
        GuildOS.Compat.RegisterEvent(f, "GUILD_ROSTER_UPDATE")
        GuildOS.Compat.RegisterEvent(f, "ADDON_ACTION_BLOCKED")
        GuildOS.Compat.RegisterEvent(f, "ADDON_ACTION_FORBIDDEN")
        GuildOS.Compat.RegisterEvent(f, "MACRO_ACTION_BLOCKED")
        GuildOS.Compat.RegisterEvent(f, "MACRO_ACTION_FORBIDDEN")
        f:SetScript("OnEvent", function(_, event, arg1, arg2)
            if event == "GUILD_ROSTER_UPDATE" then
                GuildOS:SafeCall(GuildManager.ConfirmRows, GuildManager)
            else
                GuildOS:SafeCall(GuildManager.OnRowBlocked, GuildManager, event, arg1, arg2)
            end
        end)
        self.rowEvents = f
    end
end

----------------------------------------------------------------------
-- Permission helpers
-- The Can* guild globals may be absent on some clients: Compat nil-guards
-- them, and a missing API resolves to "permission denied".
----------------------------------------------------------------------
function GuildManager:CanPromote()
    return GuildOS.Compat.CanGuildPromote()
end

function GuildManager:CanDemote()
    return GuildOS.Compat.CanGuildDemote()
end

function GuildManager:CanKick()
    return GuildOS.Compat.CanGuildRemove()
end

function GuildManager:CanSetMOTD()
    return (CanEditMOTD and CanEditMOTD()) and true or false
end

function GuildManager:CanSetGuildInfo()
    return (CanEditGuildInfo and CanEditGuildInfo()) and true or false
end

----------------------------------------------------------------------
-- Roster / rank lookups
----------------------------------------------------------------------
-- Guild roster index for a short or full player name (realm-stripped match). On retail a guild
-- spans connected realms and namesakes share it: the whole name wins, a short one only when it is
-- the only one (Compat.FindGuildRosterIndex; issue #184).
function GuildManager:GetRosterIndex(name)
    if not name or name == "" then return nil end
    if GuildOS.Client.isRetail then return (GuildOS.Compat.FindGuildRosterIndex(name)) end
    local short = name:match("^([^-]+)") or name
    local n = GetNumGuildMembers() or 0
    for i = 1, n do
        local rosterName = GetGuildRosterInfo(i)
        if rosterName then
            local rShort = rosterName:match("^([^-]+)") or rosterName
            if rShort == short then return i end
        end
    end
    return nil
end

-- Current 0-based rank index for a player name, or nil if not found.
function GuildManager:GetRankIndex(name)
    local idx = self:GetRosterIndex(name)
    if not idx then return nil end
    local _, _, rankIndex = GetGuildRosterInfo(idx)
    return rankIndex
end

-- Ordered list of guild ranks as { index = <0-based>, name = <string> }.
-- GuildControl* is 1-based (1 = Guild Master); roster rankIndex is 0-based.
function GuildManager:GetRanks()
    local ranks = {}
    local num = (GuildControlGetNumRanks and GuildControlGetNumRanks()) or 0
    for i = 1, num do
        local nm = (GuildControlGetRankName and GuildControlGetRankName(i)) or ("Rank " .. (i - 1))
        if not nm or nm == "" then nm = "Rank " .. (i - 1) end
        ranks[i] = { index = i - 1, name = nm }
    end
    return ranks
end

-- Display name for a 0-based rank index.
function GuildManager:GetRankName(rankIndex)
    if not rankIndex then return "?" end
    local nm = GuildControlGetRankName and GuildControlGetRankName(rankIndex + 1)
    if not nm or nm == "" then return "Rank " .. rankIndex end
    return nm
end

----------------------------------------------------------------------
-- Actions
--
-- IMPORTANT: GuildPromote / GuildDemote / GuildUninvite are PROTECTED
-- (restricted) functions in the Classic / TBC Anniversary client. Only
-- Blizzard's own untainted UI may call them — any addon call raises
-- ADDON_ACTION_FORBIDDEN and does nothing. There is no hardware-event
-- escape (unlike InviteUnit / RandomRoll). So GuildOS performs the
-- "intelligence" (who to promote / kick) and hands the leader off to the
-- secure Blizzard guild panel for the final click. See decisions.md ADR-0010.
----------------------------------------------------------------------

-- Best-effort: open the default Blizzard guild window. Routes through
-- GuildOS:OpenBlizzardGuildUI, which calls the native (unreplaced) toggle with
-- the hijack redirect suppressed. Never calls a protected function.
function GuildManager:OpenNativeGuild()
    if GuildOS.OpenBlizzardGuildUI then
        GuildOS:OpenBlizzardGuildUI()
        return true
    end
    return false
end

-- Explain that a rank/membership change is Blizzard-protected and hand the
-- leader off to the native guild panel. Returns false (action not performed).
function GuildManager:_protectedNotice(actionLabel, name)
    local short = name and (name:match("^([^-]+)") or name) or "?"
    GuildOS:Print(format(
        L["\"%s\" is Blizzard-protected \226\128\148 use the official guild panel. Target: |cffFFD700%s|r."],
        actionLabel, short))
    self:OpenNativeGuild()
    return false
end

-- One member's promotion, demotion or removal (audit M11): a Bulk actions queue of that one member, done by one click
-- of its Next button, the way the game takes it from an addon (ADR-0038), never the protected call. `name` is the
-- roster's name (with its realm where it has one), `key` the member key when the caller holds it; `target`, optional,
-- a 0-based rank to take them to, one step per click. Without Bulk actions, the game's guild panel as before.
-- The Officers' Room's member rows act in one click instead (ADR-0068, below) and come here only where their own
-- secure button cannot run the line; menus, popups, presets and commands still queue here.
-- True when the queue started; otherwise it says why.
function GuildManager:QueueRankAction(action, name, key, target)
    local BA = GuildOS.BulkActions
    if not BA then
        local label = action == "promote" and L["Promote"] or action == "demote" and L["Demote"] or L["Remove from guild"]
        return self:_protectedNotice(label, name)
    end
    key = key or (type(name) == "string" and name ~= "" and GuildOS:KeyOfRosterName(name)) or nil
    return BA:StartOneAndSay(action, key, target, name and (name:match("^([^-]+)") or name))
end

function GuildManager:Promote(name, key)
    return self:QueueRankAction("promote", name, key)
end

function GuildManager:Demote(name, key)
    return self:QueueRankAction("demote", name, key)
end

function GuildManager:Kick(name, key)
    return self:QueueRankAction("remove", name, key)
end

----------------------------------------------------------------------
-- One-click row buttons (ADR-0068)
-- The Officers' Room's member rows (Suggestions, Ranks, Inactivity) carry a
-- secure action button (UI/RankButtons.lua) that runs the game's own
-- /gpromote, /gdemote or /gremove for that one member when the officer
-- clicks it, the way Bulk actions' Next does (ADR-0038). This module writes
-- the line, after the same checks Bulk actions makes (Can*, never oneself
-- nor a rank at or above one's own, the safe list, the member read again
-- from the roster by the whole name), and follows what the roster then
-- shows. It never calls the protected function and never acts from a timer.
-- Where the client cannot run the line (Compat.SecureGuildMacro), or after a
-- block seen during a click, the row queues the member in Bulk actions as
-- before (QueueRankAction).
----------------------------------------------------------------------
local ROW_ACTIONS = { promote = true, demote = true, remove = true }
local ROW_ROSTER_ASK = 1.5        -- seconds after a click before asking the server for the roster again
local ROW_UNCONFIRMED_AFTER = 10  -- seconds after a click with no change in the roster before the row says so
GuildManager.ROW_DONE_SHOWN = 4   -- seconds a row says "Promoted to <rank>" before it leaves the candidates

local function rowState()
    GuildOS.State.rankRows = GuildOS.State.rankRows or { byName = {} }
    return GuildOS.State.rankRows
end

--- Whether this client's rows run `action` ("promote", "demote", "remove") from their own secure button: the
--- client lets a secure button run that line (Compat.SecureGuildMacro), and no click was blocked this session.
--- Otherwise the row queues the member in Bulk actions, as before.
function GuildManager:RowSecure(action)
    if not ROW_ACTIONS[action] or not GuildOS.BulkActions then return false end
    if rowState().typed then return false end
    return GuildOS.Compat.SecureGuildMacro(action) and true or false
end

--- Whether the roster shows a row's change done: a removal when the member is gone, a promotion when their
--- 0-based rank is lower than `from`, a demotion when it is higher. Pure.
function GuildManager.RowDone(action, from, present, rank)
    if action == "remove" then return not present end
    if not present or rank == nil or from == nil then return false end
    if action == "promote" then return rank < from end
    if action == "demote" then return rank > from end
    return false
end

--- The line a row's click runs for live member `m` ({ fullName, key, rankIndex, safe }, read from the roster
--- now), or nil and why: "permission" (this rank may not), "member" (not in the guild), "sent" (clicked, the
--- roster has not shown it yet: never twice), "rank" (the rank moved since the row was drawn at `wantRank`),
--- "safe" / "one" (Bulk actions' Eligible: never oneself, a rank at or above one's own, a promotion to one's own
--- rank, a demotion below the last, a safe member demoted or removed), "name" (no line can carry the name).
--- Pure but for the game's spelling of the command (Compat.GuildRankCommand).
function GuildManager.RowCheck(action, m, wantRank, ctx, allowed, pending)
    if not allowed then return nil, "permission" end
    if not m then return nil, "member" end
    if pending then return nil, "sent" end
    -- A member who declared an absence (guildos-web#1400, Modules/Absences.lua once it ships) is never demoted or
    -- removed while it runs; a promotion is still allowed.
    if m.away and action ~= "promote" then return nil, "away" end
    if wantRank ~= nil and m.rankIndex ~= wantRank then return nil, "rank" end
    local BA = GuildOS.BulkActions
    if not (BA and BA.Eligible(m, action, ctx)) then
        return nil, (m.safe and action ~= "promote") and "safe" or "one"
    end
    local line = GuildOS.Compat.GuildRankCommand(action, m.fullName)
    if not line then return nil, "name" end
    return line
end

-- The member by the whole name the roster gave (never a short-name match), as a click checks them now.
function GuildManager:_LiveMember(fullName)
    if type(fullName) ~= "string" or fullName == "" then return nil end
    for i = 1, GuildOS.RosterCount() or 0 do
        local name, _, rankIndex, _, _, _, note, onote = GuildOS.RosterInfo(i)
        if name == fullName then
            local key = GuildOS:KeyOfRosterName(name)
            local MM = GuildOS.MemberMarks
            local A = GuildOS.Absences
            return { fullName = name, name = name:match("^([^-]+)") or name, key = key, rankIndex = rankIndex,
                     safe = (MM and MM:IsSafe(key, note, onote)) or nil,
                     away = (A and A.IsAway and key and A:IsAway(key)) or nil }
        end
    end
    return nil
end

--- The roster menu's one-rank step for roster name `fullName` (issue #506): { action, fullName, name, key, from, to }
--- (0-based ranks), or nil and why: "action", "permission" (this rank may not), "member" (not in the roster by that
--- whole name: an ally, someone who left), "one" (Bulk actions' Eligible: never oneself, nobody at or above one's own
--- rank, never a promotion to one's own rank nor a demotion below the last, never a safe or away member demoted).
--- The menu offers the line only with a step; the click checks the member again (ArmRow).
function GuildManager:MenuRankStep(action, fullName)
    if action ~= "promote" and action ~= "demote" then return nil, "action" end
    local BA = GuildOS.BulkActions
    if not (BA and BA:Allowed(action)) then return nil, "permission" end
    local m = self:_LiveMember(fullName)
    if not m then return nil, "member" end
    if not BA.Eligible(m, action, BA:Context()) then return nil, "one" end
    return { action = action, fullName = m.fullName, name = m.name, key = m.key, from = m.rankIndex,
             to = m.rankIndex + (action == "promote" and -1 or 1) }
end

--- The line for a row's button now, without a click (the row sets it as it is drawn, out of combat), or "" when
--- the row may not act. Cheap: the full check runs on the click (ArmRow).
function GuildManager:RowLine(action, fullName)
    if not self:RowSecure(action) or not GuildOS.BulkActions:Allowed(action) then return "" end
    local e = rowState().byName[fullName or ""]
    if e and e.status == "sent" then return "" end
    return GuildOS.Compat.GuildRankCommand(action, fullName or "") or ""
end

local function rowWhy(why, who)
    if why == "permission" then return L["Your guild rank may not do this."] end
    if why == "member" then return string.format(L["%s is not in the guild roster."], who) end
    if why == "safe" then return string.format(L["%s is on the safe list: never in a bulk removal or demotion."], who) end
    if why == "away" then return string.format(L["%s declared an absence: never demoted or removed while it runs."], who) end
    if why == "one" then return string.format(L["Your guild rank may not do this to %s."], who) end
    if why == "rank" then return who .. ": " .. L["rank changed"] end
    if why == "sent" then return who .. ": " .. L["sent"] end
    return who .. ": " .. L["unknown name"]
end

--- A row button's PreClick: the line this click runs, or nil (the button then runs nothing). Only on the click
--- event the button acts on (Compat.SecureClickActs); `rank` is the 0-based rank the row showed. Says why not.
function GuildManager:ArmRow(action, fullName, rank, down)
    if not GuildOS.Compat.SecureClickActs(down) then return nil end
    local s = rowState()
    s.armed, s.blocked = nil, nil
    if GuildOS.Compat.InCombat() or not self:RowSecure(action) then return nil end
    local BA = GuildOS.BulkActions
    local m = self:_LiveMember(fullName)
    local e = m and s.byName[m.fullName]
    local line, why = self.RowCheck(action, m, rank, BA:Context(), BA:Allowed(action), e and e.status == "sent")
    if not line then
        GuildOS:Print(rowWhy(why, (m and m.name) or (fullName and (fullName:match("^([^-]+)") or fullName)) or "?"))
        if why == "rank" or why == "member" then self:RefreshUI() end
        return nil
    end
    s.armed = { action = action, fullName = m.fullName, name = m.name, key = m.key, from = m.rankIndex, line = line }
    return line
end

--- A row button's PostClick: the click ran the armed line, unless the game blocked it while it ran. Blocked, the
--- member goes to the Bulk actions queue (its button, or its copy box) and the rows do so for the rest of the
--- session; otherwise the row reads "sent" until the roster shows the change (ConfirmRows).
function GuildManager:AfterRowClick(down)
    if not GuildOS.Compat.SecureClickActs(down) then return end
    local s = rowState()
    local a, blocked = s.armed, s.blocked
    s.armed, s.blocked = nil, nil
    if not a then return end
    if blocked then
        s.typed = true
        self:QueueRankAction(a.action, a.fullName, a.key)
        self:RefreshUI()
        return
    end
    s.byName[a.fullName] = { action = a.action, fullName = a.fullName, name = a.name, key = a.key, from = a.from,
                             status = "sent", sentAt = GetServerTime(), sentClock = GetTime() }
    -- The line that undoes it, for the officer to type (as Bulk actions says after each press, ADR-0066).
    local undo = GuildOS.BulkActions.UndoLines(a.action, { a })
    if undo then GuildOS:Print(string.format(L["To undo this press, type: %s"], table.concat(undo, ", "))) end
    -- Timers only ask and look: the roster again, then whether it showed the change. Never another action.
    GuildOS.Compat.After(ROW_ROSTER_ASK, function() GuildOS.Compat.GuildRoster() end)
    GuildOS.Compat.After(ROW_UNCONFIRMED_AFTER, function() GuildOS:SafeCall(GuildManager.ConfirmRows, GuildManager) end)
    self:RefreshUI()
end

-- A guild rank function's name, as a blocked-action event names it ("GuildPromote", "C_GuildInfo.Demote", ...).
local function rankFunction(fn)
    return type(fn) == "string" and (fn:find("Promote") or fn:find("Demote") or fn:find("Uninvite")
        or fn:find("Remove")) ~= nil
end

--- A blocked-action event: it counts only while a row's click runs its line (between PreClick and PostClick), only
--- for GuildOS (ADDON_*: arg1 is the addon) and only for a rank function, as Bulk actions reads it.
function GuildManager:OnRowBlocked(event, arg1, arg2)
    local s = rowState()
    if not s.armed then return end
    local fn = arg1
    if type(event) == "string" and event:find("^ADDON_") then
        if arg1 ~= "GuildOS" then return end
        fn = arg2
    end
    if rankFunction(fn) then s.blocked = true end
end

--- On a roster update (and once ROW_UNCONFIRMED_AFTER after each click): each clicked row whose change the roster
--- shows is done, and goes to the Roster Log as Bulk actions logs it (BulkActions:LogConfirmed); one still unchanged
--- that long reads "not confirmed, check it" (the roster may still show it later).
function GuildManager:ConfirmRows()
    local s = rowState()
    local changed, now = false, GetTime()
    for fullName, e in pairs(s.byName) do
        if e.status == "sent" or e.status == "unconfirmed" then
            local m = self:_LiveMember(fullName)
            local rank = m and m.rankIndex
            if self.RowDone(e.action, e.from, m ~= nil, rank) then
                e.status, e.to, e.doneClock, changed = "done", rank, now, true
                local BA = GuildOS.BulkActions
                if BA and BA.LogConfirmed then BA:LogConfirmed(e.action, e, rank) end
                if e.action == "remove" then
                    GuildOS:Print(e.name .. ": " .. L["Removed"])
                    local AD = GuildOS.AltDeparture
                    if AD then
                        GuildOS:SafeCall(AD.OnRemoved, AD, e.key)
                        if AD.HasPending and AD:HasPending() then GuildOS:SafeCall(AD.Flush, AD) end
                    end
                end
            elseif e.status == "sent" and now - (e.sentClock or now) >= ROW_UNCONFIRMED_AFTER then
                e.status, changed = "unconfirmed", true
            end
        end
    end
    if changed then
        self:RefreshUI()
        -- The confirmation stays a moment on the row, then the row leaves the candidates.
        GuildOS.Compat.After(GuildManager.ROW_DONE_SHOWN + 0.1, function() GuildOS:SafeCall(GuildManager.RefreshUI, GuildManager) end)
    end
end

--- What a row says about a clicked member `e` (its state), or nil: "sent", "not confirmed, check it", or once the
--- roster shows it "Promoted to <rank>", "Demoted to <rank>", "Removed". `rankName` names the rank they reached.
--- Returns the text and a colour key of the paper (green, warn, red). Pure.
function GuildManager.RowStatusText(e, rankName)
    if not e then return nil end
    if e.status == "sent" then return L["sent"], "warn" end
    if e.status == "unconfirmed" then return L["not confirmed, check it"], "red" end
    if e.status == "done" then
        if e.action == "promote" then return string.format(L["Promoted to %s"], rankName or "?"), "green" end
        if e.action == "demote" then return string.format(L["Demoted to %s"], rankName or "?"), "green" end
        return L["Removed"], "green"
    end
    return nil
end

--- The row's status for member `fullName` now (RowStatusText's), or nil: a confirmation shows ROW_DONE_SHOWN
--- seconds, "sent" and "not confirmed" until the roster answers.
function GuildManager:RowStatus(fullName)
    local e = fullName and rowState().byName[fullName]
    if not e then return nil end
    if e.status == "done" and GetTime() - (e.doneClock or 0) >= GuildManager.ROW_DONE_SHOWN then return nil end
    return self.RowStatusText(e, e.to and self:GetRankName(e.to))
end

--- Whether a row's click on `fullName` is done and its confirmation was shown: it leaves the candidates' lists
--- for the session (Suggestions).
function GuildManager:RowActed(fullName)
    local e = fullName and rowState().byName[fullName]
    return e ~= nil and e.status == "done" and GetTime() - (e.doneClock or 0) >= GuildManager.ROW_DONE_SHOWN
end

--- Whether a row's click on `fullName` waits for the roster or was confirmed (its button then hides).
function GuildManager:RowBusy(fullName)
    local e = fullName and rowState().byName[fullName]
    return e ~= nil and (e.status == "sent" or e.status == "done")
end

-- Set the guild Message of the Day.
-- On WoW: Forever only the game's own guild panel may set it: an addon's GuildSetMOTD is
-- ADDON_ACTION_FORBIDDEN, seen in game (#377). There the panel opens instead, as for a rank change.
function GuildManager:MOTDNeedsGamePanel()
    return GuildOS.Client and GuildOS.Client.game == "FOREVER" or false
end

function GuildManager:SetMOTD(text)
    if not self:CanSetMOTD() then
        GuildOS:Print(L["|cffFF4444No permission to edit the MOTD.|r"])
        return false
    end
    if self:MOTDNeedsGamePanel() then
        GuildOS:Print(L["On WoW: Forever only the game's guild panel can change the message of the day."])
        self:OpenNativeGuild()
        return false
    end
    if GuildSetMOTD then GuildSetMOTD(text or "") end
    self:LogAction("motd", nil, text)
    return true
end

-- Set the guild Information text.
function GuildManager:SetGuildInfo(text)
    if not self:CanSetGuildInfo() then
        GuildOS:Print(L["|cffFF4444No permission to edit the guild info.|r"])
        return false
    end
    if SetGuildInfoText then SetGuildInfoText(text or "") end
    self:LogAction("info", nil, L["(updated)"])
    return true
end

-- Current MOTD / Guild Info as cached by the client (may be empty until the
-- guild roster has been queried at least once this session).
function GuildManager:GetMOTD()
    return (GetGuildRosterMOTD and GetGuildRosterMOTD()) or ""
end

function GuildManager:GetGuildInfo()
    return (GetGuildInfoText and GetGuildInfoText()) or ""
end

----------------------------------------------------------------------
-- Inactivity report
----------------------------------------------------------------------
-- Days since a roster member was last online. Uses GetGuildRosterLastOnline
-- (years, months, days, hours). Returns nil for online members (API nil) or
-- when the API is unavailable.
function GuildManager:GetDaysOffline(rosterIndex)
    if not GetGuildRosterLastOnline then return nil end
    local years, months, days, hours = GuildOS.RosterLastOnline(rosterIndex)
    if not years and not months and not days and not hours then
        return nil
    end
    return (years or 0) * 365 + (months or 0) * 30 + (days or 0) + (hours or 0) / 24
end

local scratchLines, scratchRows = {}, {}   -- GetInactiveMembers' own, filled again each call
-- Roster members offline for at least `days`, sorted most-inactive first. `countAlts` (nil: the Inactivity screen's
-- setting, on by default; specs/salao/manutencao-roster.md): a character whose main or another alt of the same
-- player was seen within `days` is not inactive. Each entry carries `seen`, the group's most recently seen other
-- character ({ name, days, main }, RosterMaint.GroupSeen), when it has one, and `safe` when the member is on the
-- safe list now (MemberMarks:IsSafe: a mark past its end no longer counts). `skipSafe`: those are left out (the
-- digest's "to review" count: the officers already said to keep them).
function GuildManager:GetInactiveMembers(days, countAlts, skipSafe)
    days = days or self:InactiveDays()
    local RM = GuildOS.RosterMaint
    local MM = GuildOS.MemberMarks
    local noteOf = RM and RM.NoteText or function(v) return type(v) == "string" and v or "" end
    local onotes = MM and GuildOS.Compat.CanViewOfficerNote()
    if countAlts == nil then countAlts = not RM or RM:CountAlts() end
    -- One line a member, in tables kept between calls and filled again (memory audit, memoria.md): only the
    -- result and the groups' "seen" leave this function.
    local lines, rows = scratchLines, scratchRows
    local count = 0
    local n = GuildOS.RosterCount() or 0
    for i = 1, n do
        local name, rankName, rankIndex, level, _, _, note, onote, isOnline, _, classFile = GuildOS.RosterInfo(i)
        if name then
            local off = (not isOnline) and self:GetDaysOffline(i) or nil
            count = count + 1
            local l = lines[count]
            if not l then l = {}; lines[count] = l end
            l.i, l.name, l.rankName, l.rankIndex, l.level = i, name, rankName, rankIndex, level
            l.class, l.online, l.off, l.note, l.onote = classFile, isOnline, off, note, onote
            l.key, l.short = GuildOS:KeyOfRosterName(name), name:match("^([^-]+)") or name
            -- The days that count: without the ones away on a declared absence, as Bulk actions counts them. `l.off`,
            -- the days the list shows, stays what the game says.
            local A = off and off >= days and GuildOS.Absences
            l.counted = off and off - (A and A:AwayDays(l.key, GetServerTime() - off * 86400) or 0)
            l.days = isOnline and 0 or (off and math.floor(l.counted)) or nil
        end
    end
    for k = #lines, count + 1, -1 do lines[k] = nil end
    -- The groups in one pass over the lines (never GetLinkedChars per member: it walks every link).
    local seen = {}
    if RM then
        for k = 1, count do
            local l, r = lines[k], rows[k]
            if not r then r = {}; rows[k] = r end
            r.key, r.name, r.days = l.key, l.short, l.days
        end
        for k = #rows, count + 1, -1 do rows[k] = nil end
        seen = RM.GroupSeen(rows, GuildOS.db and GuildOS.db.altLinks)
    end
    local result = {}
    for _, l in ipairs(lines) do
        if not l.online and l.counted and l.counted >= days then
            local other = seen[l.key]
            local safe = MM and MM:IsSafe(l.key, noteOf(l.note), onotes and noteOf(l.onote) or nil) or false
            -- Away on a declared absence (guildos-web#1400): not inactive, whatever the days say.
            local away = GuildOS.Absences and GuildOS.Absences:IsAway(l.key) or false
            if not away and not (countAlts and other and other.days < days) and not (skipSafe and safe) then
                table.insert(result, {
                    index       = l.i,
                    key         = l.key,
                    name        = l.short,
                    fullName    = l.name,
                    rankName    = l.rankName,
                    rankIndex   = l.rankIndex,
                    level       = l.level or 0,
                    class       = l.class or "",
                    daysOffline = math.floor(l.off),
                    seen        = other,
                    safe        = safe or nil,
                    -- The Inactivity list's second line and its Keep (#682): the notes as this client may read them
                    -- (a Forever Secret Value: ""), the officer's only with the right to see it, and the hand mark's end.
                    note        = noteOf(l.note),
                    onote       = onotes and noteOf(l.onote) or "",
                    marked      = MM and MM:IsMarkedSafe(l.key) or nil,
                    safeUntil   = MM and MM:SafeUntil(l.key) or nil,
                })
            end
        end
    end
    table.sort(result, function(a, b) return a.daysOffline > b.daysOffline end)
    return result
end

----------------------------------------------------------------------
-- Promotion / trial suggestions
-- Combines GuildOS-only data (trial progress, raid attendance) into
-- actionable leadership prompts.
----------------------------------------------------------------------
-- Returns { trialsReady = { ... }, promoteCandidates = { ... }, stuckInRank = { ... }, rankKept = { ... } }: the last,
-- by name, those of the two lists before it an officer said to keep in their rank (MemberMarks:RankKept, #707).
function GuildManager:GetSuggestions()
    local trialsReady, promoteCandidates, kept = {}, {}, {}
    local MM = GuildOS.MemberMarks

    -- Trials ready to review (their end, from the guild's length, has passed) → officer should approve / deny.
    if GuildOS.TrialTracker then
        for _, t in ipairs(GuildOS.TrialTracker:GetActiveTrials()) do
            if GuildOS.TrialTracker:IsReady(t.data) then
                local progress = GuildOS.TrialTracker:GetProgress(t.key)
                local att = GuildOS.RaidTracker and GuildOS.RaidTracker:GetAttendance25ManPercent(t.key) or 0
                local short = t.key:match("^([^-]+)") or t.key
                table.insert(trialsReady, {
                    key        = t.key,
                    name       = short,
                    daysSince  = GuildOS.TrialTracker:GetDaysSinceStart(t.key) or 0,
                    attendance = att,
                    ilvlDelta  = progress and progress.ilvlDelta or 0,
                })
            end
        end
        table.sort(trialsReady, function(a, b) return a.attendance > b.attendance end)
    end

    -- Non-officer, non-trial members with strong attendance → promote candidates.
    if GuildOS.RaidTracker then
        local officerMaxRank = GuildOS:GetSetting("officerMaxRank") or 1
        local n = GuildOS.RosterCount() or 0
        for i = 1, n do
            local name, rankName, rankIndex, _, _, _, _, _, _, _, classFile = GuildOS.RosterInfo(i)
            if name then
                local short = name:match("^([^-]+)") or name
                local realm = name:match("-(.+)$") or GetRealmName()
                local key = GuildOS:GetPlayerKey(short, realm)
                local isTrial = GuildOS.TrialTracker and GuildOS.TrialTracker:IsTrial(key)
                local isOfficer = rankIndex and rankIndex <= officerMaxRank
                if not isTrial and not isOfficer then
                    local att = GuildOS.RaidTracker:GetAttendance25ManPercent(key)
                    if att and att >= promoAttendanceMin() then
                        local markKey = GuildOS:KeyOfRosterName(name)
                        local list = MM and MM:RankKept(markKey, rankIndex) and kept or promoteCandidates
                        table.insert(list, {
                            markKey    = markKey,
                            key        = key,
                            name       = short,
                            fullName   = name,
                            rankName   = rankName,
                            rankIndex  = rankIndex,
                            class      = classFile or "",
                            attendance = att,
                        })
                    end
                end
            end
        end
        table.sort(promoteCandidates, function(a, b) return a.attendance > b.attendance end)
    end

    -- Long in their rank (specs/salao/manutencao-roster.md): only where this rank may promote.
    local RM = GuildOS.RosterMaint
    local stuckInRank, stuckKept = {}, {}
    if RM then stuckInRank, stuckKept = RM:StuckInRank() end

    -- Kept in their rank: one line a member, though both lists would have them.
    local rankKept, seen = {}, {}
    for _, list in ipairs({ kept, stuckKept or {} }) do
        for _, m in ipairs(list) do
            local k = m.markKey or m.key
            if not seen[k] then
                seen[k] = true
                m.markKey, m.keptBy = k, select(2, MM:RankKept(k, m.rankIndex))
                rankKept[#rankKept + 1] = m
            end
        end
    end
    table.sort(rankKept, function(a, b) return a.name:lower() < b.name:lower() end)

    -- A member promoted from a row's one click leaves the candidates once the row said so (ADR-0068).
    for _, list in ipairs({ promoteCandidates, stuckInRank }) do
        for i = #list, 1, -1 do
            if self:RowActed(list[i].fullName) then table.remove(list, i) end
        end
    end

    return { trialsReady = trialsReady, promoteCandidates = promoteCandidates, stuckInRank = stuckInRank,
             rankKept = rankKept }
end

----------------------------------------------------------------------
-- Action log
----------------------------------------------------------------------
-- Append an entry to the local action log (capped ring buffer).
function GuildManager:LogAction(action, target, detail)
    if GuildOS.RosterLog then
        GuildOS.RosterLog:Record(action, target, GuildOS.Compat.PlayerName(), detail)
        return
    end
    local log = GuildOS.db.managementLog
    if not log then
        log = {}
        GuildOS.db.managementLog = log
    end
    local short = target and (target:match("^([^-]+)") or target) or nil
    table.insert(log, {
        action    = action,
        target    = short,
        detail    = detail,
        author    = GuildOS.Compat.PlayerName(),
        timestamp = GetServerTime(),
    })
    -- Trim the oldest entries beyond the cap.
    while #log > LOG_MAX do
        table.remove(log, 1)
    end
end

-- Return the action log newest-first (does not mutate stored order).
function GuildManager:GetLog()
    if GuildOS.RosterLog then return GuildOS.RosterLog:GetLog() end
    local log = GuildOS.db.managementLog or {}
    local out = {}
    for i = #log, 1, -1 do
        out[#out + 1] = log[i]
    end
    return out
end

function GuildManager:ClearLog()
    if GuildOS.RosterLog then
        GuildOS.RosterLog:Clear()
        return
    end
    GuildOS.db.managementLog = {}
end

----------------------------------------------------------------------
-- UI refresh helper
-- Logic modules already drive roster refreshes elsewhere (e.g. TrialTracker),
-- so mirroring that here keeps the management views live after an action.
----------------------------------------------------------------------
function GuildManager:RefreshUI()
    -- Routed through RefreshRosterUI (not a direct rf:RefreshRoster() call)
    -- because the Roster tab builds lazily now — RefreshRoster does not exist
    -- until that tab has been activated at least once, and RefreshRosterUI
    -- nil-guards for that and also covers the floating roster window.
    GuildOS:RefreshRosterUI()
    local rf = GuildOS.RosterFrame
    if not rf or not rf:IsShown() then return end
    local mp = rf.tabPanels and rf.tabPanels.management
    if mp and mp:IsShown() and mp.RefreshActive then
        mp.RefreshActive()
    end
end

----------------------------------------------------------------------
-- Action entry point (kept for the panel / context-menu call sites). A removal
-- is Blizzard-protected: it is queued in Bulk actions, one click of Next.
----------------------------------------------------------------------
function GuildManager:ConfirmKick(name, key)
    return self:Kick(name, key)
end
