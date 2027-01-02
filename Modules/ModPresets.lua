----------------------------------------------------------------------
-- Guild OS - Moderation Presets (Leadership Suite)
-- Built-in bulk-moderation preset TYPES with adjustable thresholds:
--   * purge_inactive   -- inactive too long AND at/below a rank
--   * promote_regulars -- strong raid attendance
--   * trial_cleanup    -- long-running trials with weak attendance
--   * promote_rank_time -- N days or more in a rank (and, optionally, in the guild): specs/salao/manutencao-roster.md
-- Business logic only, no UI frames (Rule 2 / Rule 10). Each preset is a saved
-- Bulk actions rule set (audit B8): it matches through BulkActions.Match (the
-- safe list, the rank limits, an unknown attendance meeting no attendance
-- rule) and Apply queues it in Bulk actions, one click of Next per member.
-- A SAVED preset (type "saved") is any rule set of the Bulk actions screen kept under a name, with its action. It
-- can look by itself, at login or every N hours, and then only tells the officer or asks: nothing is ever queued
-- without the confirmation that names who (ADR-0066, ADR-0070). specs/bulk-actions/spec.md.
-- This module NEVER calls a protected guild API directly.
----------------------------------------------------------------------
local ModPresets = {}
GuildOS.ModPresets = ModPresets
local L = GuildOS.L

-- The attendance (%) that makes a regular worth promoting: the promote preset's default, and what Suggestions
-- read (PromoteAttendance), where it was 80 and the preset 90 (audit B8).
ModPresets.PROMOTE_ATTENDANCE = 80

-- Built-in preset TYPES. `defaults` seeds a new instance's thresholds;
-- `action` is the Bulk actions queue Apply starts ("remove" / "promote").
ModPresets.TYPES = {
    purge_inactive = {
        name     = L["Purge inactive"],
        defaults = { days = 30, minRankIndex = 4 },
        action   = "remove",
    },
    promote_regulars = {
        name     = L["Promote regulars"],
        defaults = { minAttendance = ModPresets.PROMOTE_ATTENDANCE },
        action   = "promote",
    },
    trial_cleanup = {
        name     = L["Trial cleanup"],
        defaults = { minDays = 14, maxAttendance = 50 },
        action   = "remove",
    },
    -- "Promote who has been N days in <rank>": the rank's index (the guild's lowest but one by default, set when
    -- the officer picks it), the days in it and, 0 for none, the days in the guild.
    promote_rank_time = {
        name     = L["Promote after days in rank"],
        defaults = { days = 30, rankIndex = 4, tenureDays = 0 },
        action   = "promote",
    },
}

-- Stable order for seeding + the "+ New" chooser.
ModPresets.TYPE_ORDER = { "purge_inactive", "promote_regulars", "trial_cleanup", "promote_rank_time" }

----------------------------------------------------------------------
-- Init + model (db.modPresets = list of { type, name, thresholds = {...} })
----------------------------------------------------------------------
function ModPresets:Initialize()
    if GuildOS.db.modPresets == nil then
        GuildOS.db.modPresets = {}
        for _, key in ipairs(self.TYPE_ORDER) do
            self:_AppendDefault(key)
        end
    end
    -- The old default of 90% becomes the one threshold Suggestions use too (audit B8), once.
    if not GuildOS.db.modPresetsB8 then
        GuildOS.db.modPresetsB8 = true
        for _, p in ipairs(GuildOS.db.modPresets) do
            if p.type == "promote_regulars" and p.thresholds and p.thresholds.minAttendance == 90 then
                p.thresholds.minAttendance = self.PROMOTE_ATTENDANCE
            end
        end
    end
    -- The "promote after days in rank" preset (specs/salao/manutencao-roster.md), once, for a guild seeded before it.
    if not GuildOS.db.modPresetsRankTime then
        GuildOS.db.modPresetsRankTime = true
        local has = false
        for _, p in ipairs(GuildOS.db.modPresets) do if p.type == "promote_rank_time" then has = true end end
        if not has then self:_AppendDefault("promote_rank_time") end
    end
    self:_RegisterTests()
    -- The presets that look by themselves: once the login's other windows had their turn, then every few minutes.
    local C = GuildOS.Compat
    if C.After and C.NewTicker then
        C.After(25, function() self:RunDue(GuildOS.freshLogin == true) end)   -- a /reload is no login
        C.NewTicker(self.TICK, function() self:RunDue(false) end)
    end
end

-- Append a fresh instance of a built-in type with a COPY of its defaults.
function ModPresets:_AppendDefault(typeKey)
    local t = self.TYPES[typeKey]
    if not t then return end
    GuildOS.db.modPresets = GuildOS.db.modPresets or {}
    local th = {}
    for k, v in pairs(t.defaults) do th[k] = v end
    table.insert(GuildOS.db.modPresets, { type = typeKey, name = t.name, thresholds = th })
end

function ModPresets:GetPresets()
    return GuildOS.db.modPresets or {}
end

-- A built-in preset reads in the language of now: the name it was saved with is the language
-- it was created in, English for every guild seeded before its translation (issue #114).
function ModPresets:Name(preset)
    local t = preset and self.TYPES[preset.type]
    return (t and t.name) or (preset and preset.name) or "?"
end

--- Whether `preset` is a rule set the officer saved from the Bulk actions screen, not a ready one.
function ModPresets.IsSaved(preset)
    return preset ~= nil and preset.type == "saved"
end

function ModPresets:GetAction(preset)
    if self.IsSaved(preset) then return preset.action end
    local t = preset and self.TYPES[preset.type]
    return (t and t.action) or "remove"
end

-- Officer-gated mutations (Rule: officer-only actions).
function ModPresets:AddPreset(typeKey)
    if not GuildOS:IsOfficer() then GuildOS:Print(L["Officers only."]) return false end
    if not self.TYPES[typeKey] then return false end
    self:_AppendDefault(typeKey)
    return true
end

function ModPresets:RemovePreset(index)
    if not GuildOS:IsOfficer() then GuildOS:Print(L["Officers only."]) return false end
    local list = GuildOS.db.modPresets
    if list and list[index] then
        table.remove(list, index)
        return true
    end
    return false
end

function ModPresets:SetThreshold(index, key, value)
    if not GuildOS:IsOfficer() then return false end
    local p = GuildOS.db.modPresets and GuildOS.db.modPresets[index]
    if not p or not key then return false end
    value = tonumber(value)
    if not value then return false end
    if value < 0 then value = 0 end
    p.thresholds = p.thresholds or {}
    p.thresholds[key] = math.floor(value)
    return true
end

-- One-line criteria summary shown beside the preset name.
function ModPresets:Summarize(preset)
    if self.IsSaved(preset) then return self:SavedSummary(preset) end
    local th = (preset and preset.thresholds) or {}
    if preset.type == "purge_inactive" then
        local rn = (GuildOS.GuildManager and GuildOS.GuildManager:GetRankName(th.minRankIndex or 0)) or "?"
        return format(L["inactive >= %dd, rank <= %s"], th.days or 0, rn)
    elseif preset.type == "promote_regulars" then
        return format(L["attendance >= %d%%"], th.minAttendance or 0)
    elseif preset.type == "trial_cleanup" then
        return format(L["trial, joined >= %dd, attendance < %d%%"], th.minDays or 0, th.maxAttendance or 0)
    elseif preset.type == "promote_rank_time" then
        local rn = (GuildOS.GuildManager and GuildOS.GuildManager:GetRankName(th.rankIndex or 0)) or "?"
        local line = format(L["%s for %d+ days"], rn, th.days or 0)
        if (th.tenureDays or 0) > 0 then line = line .. ", " .. format(L["in the guild %d+ days"], th.tenureDays) end
        return line
    end
    return ""
end

----------------------------------------------------------------------
-- Audit B8: a preset is a saved Bulk actions rule set. It matches through BulkActions.Match, so it keeps every
-- rule the Bulk tab keeps: never oneself nor a rank at or above one's own (the rank limits), never a member on the
-- safe list in a removal (#429), and an unknown attendance meets no attendance rule (a trial with no raids tracked
-- is no "low attendance" removal). It runs as Bulk actions' queue, one member per click of Next.
----------------------------------------------------------------------
-- `fn` over every rank the rules name, its answer in the rank's place.
local function eachRank(rules, fn)
    if rules.rank then rules.rank = fn(rules.rank) end
    if rules.target then rules.target = fn(rules.target) end
    local ranks
    for _, r in ipairs(rules.ranks or {}) do
        local to = fn(r)
        if to then ranks = ranks or {}; ranks[#ranks + 1] = to end
    end
    rules.ranks = ranks
end

local function ranksHere()
    return GuildOS.GuildManager and GuildOS.GuildManager:GetRanks() or {}
end

--- A saved preset's rules with its ranks as this guild numbers them now: they are kept by name (preset.rankNames),
--- since the game numbers every rank again when one is added or taken away. Returns the rules, and nil or, with a rank
--- the guild no longer has, { ranks, target, names }: which of them lacks one, and their names. Those rules are then
--- for the Bulk actions screen only, where the officer picks again: fewer ranks would read as other people.
function ModPresets.Resolve(preset)
    local rules, names, here = {}, preset.rankNames or {}, {}
    for k, v in pairs(preset.rules or {}) do rules[k] = v end
    local ranks = ranksHere()
    for _, r in ipairs(ranks) do
        if here[r.name] == nil then here[r.name] = r.index end
    end
    for _, r in ipairs(ranks) do
        if names[r.index] == r.name then here[r.name] = r.index end   -- two ranks of one name: the one it had
    end
    local gone = {}
    local target = rules.target
    eachRank(rules, function(i)
        local to = names[i] and here[names[i]]
        if not to then gone[i] = names[i] or "?" end
        return to
    end)
    if next(gone) == nil then return rules end
    local lost, list = { target = target ~= nil and gone[target] ~= nil or nil }, {}
    for i, name in pairs(gone) do list[#list + 1] = name; if i ~= target then lost.ranks = true end end
    for _, i in ipairs(preset.rules.ranks or { preset.rules.rank }) do if gone[i] then lost.ranks = true end end
    table.sort(list)
    lost.names = table.concat(list, ", ")
    return rules, lost
end

-- The Bulk actions rules a preset stands for (BulkActions.Rules' raw shape), from its thresholds. For a saved one that
-- names a rank the guild no longer has: nil, and what is lost (Resolve).
function ModPresets.BulkRules(preset)
    if ModPresets.IsSaved(preset) then
        local kept, lost = ModPresets.Resolve(preset)
        if lost then return nil, lost end
        -- The two settings of the Inactivity screen are the guild's, as on the Bulk actions screen: never the preset's.
        local RM = GuildOS.RosterMaint
        local raw = kept
        raw.countAlts = (RM and RM:CountAlts()) or nil
        raw.wholeGroup = (RM and preset.action == "remove" and RM:WholeGroup()) or nil
        return raw
    end
    local th = (preset and preset.thresholds) or {}
    if preset.type == "purge_inactive" then
        -- The player's alts count as the Inactivity screen says (specs/salao/manutencao-roster.md).
        local RM = GuildOS.RosterMaint
        return { days = math.max(1, th.days or 0), countAlts = (RM and RM:CountAlts()) or nil }
    elseif preset.type == "promote_regulars" then
        return { attMin = th.minAttendance or ModPresets.PROMOTE_ATTENDANCE }
    elseif preset.type == "trial_cleanup" then
        return { attMax = math.max(0, (th.maxAttendance or 0) - 1) }   -- strictly below the threshold
    elseif preset.type == "promote_rank_time" then
        return { rank = th.rankIndex, rankDaysMin = math.max(1, th.days or 0),
                 tenureDaysMin = (th.tenureDays or 0) > 0 and th.tenureDays or nil }
    end
    return {}
end

-- What a preset asks beyond the Bulk rules, on member `m` (Collect's line, with `trial`, `trialDays` added):
-- the removal of the inactive only at or below its rank; promotion never of a trial or an officer's rank; the
-- trial clean-up only trials running at least its days. Pure.
function ModPresets.Extra(preset, m, officerMaxRank)
    if ModPresets.IsSaved(preset) then return true end
    local th = (preset and preset.thresholds) or {}
    if preset.type == "purge_inactive" then
        return (m.rankIndex or 0) >= (th.minRankIndex or 0)
    elseif preset.type == "promote_regulars" or preset.type == "promote_rank_time" then
        return not m.trial and m.rankIndex ~= nil and m.rankIndex > (officerMaxRank or 1)
    elseif preset.type == "trial_cleanup" then
        return m.trial == true and (m.trialDays or 0) >= (th.minDays or 0)
    end
    return false
end

-- The members of `members` the preset touches, through BulkActions.Match with `ctx` (BulkActions:Context()). Pure.
function ModPresets.Match(preset, members, ctx, officerMaxRank)
    local BA = GuildOS.BulkActions
    if not (BA and preset and (ModPresets.IsSaved(preset) or ModPresets.TYPES[preset.type])) then return {} end
    local action = ModPresets:GetAction(preset)
    local raw = ModPresets.BulkRules(preset)
    if not raw then return {} end
    local out = {}
    for _, m in ipairs((BA.Match(members, BA.Rules(raw), action, ctx))) do
        if ModPresets.Extra(preset, m, officerMaxRank) then out[#out + 1] = m end
    end
    return out
end

-- The attendance the promotion suggestions read: the guild's promote preset's, so both say the same (audit B8).
function ModPresets:PromoteAttendance()
    for _, p in ipairs(self:GetPresets()) do
        if p.type == "promote_regulars" and p.thresholds and p.thresholds.minAttendance then
            return p.thresholds.minAttendance
        end
    end
    return self.PROMOTE_ATTENDANCE
end

----------------------------------------------------------------------
-- GetMatches: the live roster (BulkActions:Collect, attendance included) through Match. Rows
-- { name, fullName, key, detail, member }, and { skipped = how many the officer left out for now (SkipMember),
-- unknown = the names a saved preset cannot judge, lost = the ranks it names that the guild no longer has }.
----------------------------------------------------------------------
function ModPresets:GetMatches(preset)
    local BA = GuildOS.BulkActions
    if not (preset and BA) then return {}, { skipped = 0, unknown = {} } end
    local TT = GuildOS.TrialTracker
    local raw, lost = self.BulkRules(preset)
    if not raw then return {}, { skipped = 0, unknown = {}, lost = lost.names } end
    local rules, ctx = BA.Rules(raw), BA:Context()
    local members = BA:Collect(true, rules)
    for _, m in ipairs(members) do
        if TT and TT:IsTrial(m.key) then m.trial, m.trialDays = true, TT:GetDaysSinceStart(m.key) or 0 end
    end
    local matched = self.Match(preset, members, ctx, GuildOS:GetSetting("officerMaxRank") or 1)
    local out, more = {}, { skipped = 0, unknown = {} }
    if self.IsSaved(preset) then
        for _, m in ipairs(members) do
            if BA.Eligible(m, preset.action, ctx) and BA.Unknown(m, rules) then more.unknown[#more.unknown + 1] = m.name end
        end
        table.sort(more.unknown)
    end
    local kept = {}
    for _, m in ipairs(matched) do
        if self:Skipped(preset, m.key) then more.skipped = more.skipped + 1 else kept[#kept + 1] = m end
    end
    for _, m in ipairs(kept) do
        local detail
        if self.IsSaved(preset) then
            detail = (m.rankName or "?") .. "  " .. BA.DetailText(m)
        elseif preset.type == "purge_inactive" then
            detail = (m.daysOffline or 0) .. L["d offline"] .. "  " .. (m.rankName or "?")
        elseif preset.type == "promote_regulars" then
            detail = format(L["%d%% attendance"], m.attendance or 0)
        elseif preset.type == "promote_rank_time" then
            detail = format(L["%d days in rank"], m.rankDays or 0) .. "  " .. (m.rankName or "?")
        else
            detail = format(L["day %d, %d%% att"], m.trialDays or 0, m.attendance or 0)
        end
        out[#out + 1] = { name = m.name, fullName = m.fullName, key = m.key, detail = detail, member = m }
    end
    return out, more
end

--- The members of GetMatches' rows as BulkActions reads them (its `shown` list).
function ModPresets:Members(rows)
    local out = {}
    for i, row in ipairs(rows or {}) do out[i] = row.member end
    return out
end

----------------------------------------------------------------------
-- Apply: the matched members into Bulk actions' queue (one click of Next each, the only way the game takes a rank
-- change or a removal from an addon, ADR-0038). Officer-gated; the panel's confirmation is the officer's yes.
-- The queue runs on the Presets screen itself (#1393): the officer is not taken to the Bulk actions tab. It is a
-- list queue, never the Bulk panel's confirmed one, so one member per press and no key (ADR-0066).
----------------------------------------------------------------------
function ModPresets:ApplyPreset(preset, matches)
    if not GuildOS:IsOfficer() then GuildOS:Print(L["Officers only."]) return false end
    if not preset then return false end
    matches = matches or self:GetMatches(preset)
    if #matches == 0 then return false end
    local BA = GuildOS.BulkActions
    if not BA then return false end
    local keys = {}
    for _, m in ipairs(matches) do keys[#keys + 1] = m.key or GuildOS:KeyOfRosterName(m.fullName or m.name) end
    local ok, why = BA:StartList(self:GetAction(preset), BA:ListFor(keys))
    if not ok then
        GuildOS:Print(BA:WhyText(why == "empty" and "listEmpty" or why))
        return false
    end
    self.running = { preset = preset, queue = BA:Queue() }
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
    return true
end

--- A saved preset's queue, once the officer said yes to the Bulk actions question that listed `shown`: the same
--- confirmed queue the Bulk screen starts from the same rules, so each member is checked against them again before
--- their press and goes on to the preset's rank (ADR-0070). Never without the list, never over a queue running.
function ModPresets:StartSaved(preset, shown)
    if not GuildOS:IsOfficer() then GuildOS:Print(L["Officers only."]) return false end
    local BA = GuildOS.BulkActions
    if not (BA and self.IsSaved(preset) and type(shown) == "table") then return false end
    if BA:Busy() then GuildOS:Print(BA:WhyText("busy")) return false end
    local raw, lost = self.BulkRules(preset)
    if not raw then GuildOS:Print(self:LostText(preset, lost.names)) return false end
    if not BA:StartAndSay(raw, preset.action, true, shown) then return false end
    self.running = { preset = preset, queue = BA:Queue() }
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
    return true
end

--- The preset whose queue runs now, or nil: the queue Apply started, while it is still Bulk actions' queue (stopped
--- there, or replaced by another, it is no longer the preset's). The queue lives in the session: leaving the screen
--- keeps it, and coming back shows it where it was.
function ModPresets:Running()
    local r = self.running
    local BA = GuildOS.BulkActions
    if not (r and BA and BA:Queue() and BA:Queue() == r.queue) then
        self.running = nil
        return nil
    end
    return r.preset
end

----------------------------------------------------------------------
-- Saved presets: a rule set of the Bulk actions screen under a name.
-- { type = "saved", name, action, rules = BulkActions.Rules' raw shape, rankNames = { [index in rules] = name }, when,
-- hours, ask, lastRun, skips }
----------------------------------------------------------------------
ModPresets.NAME_MAX = 40
local RULE_KEYS = { "days", "seenDays", "who", "levelMin", "levelMax", "attMin", "attMax", "recentDays", "recentRaids",
    "noAddon", "rankDaysMin", "tenureDaysMin", "rank", "target" }

-- `raw` with only the rules Bulk actions knows, as it reads them; nil when that leaves no rule. Pure.
local function cleanRules(raw)
    local BA = GuildOS.BulkActions
    local r = BA and BA.Rules(raw)
    if not r or not BA.HasRule(r) then return nil end
    local out = {}
    for _, k in ipairs(RULE_KEYS) do out[k] = r[k] end
    if r.ranks then
        out.ranks = {}
        for rank in pairs(r.ranks) do out.ranks[#out.ranks + 1] = rank end
        table.sort(out.ranks)
    end
    return out
end

-- A name as typed or received: one line, no colour codes, NAME_MAX bytes and never half a letter; nil when empty.
local function cleanName(name)
    if type(name) ~= "string" then return nil end
    name = name:gsub("[%c|]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if #name > ModPresets.NAME_MAX then name = GuildOS:CutBytes(name, ModPresets.NAME_MAX) end
    return name ~= "" and name or nil
end

-- The names of the ranks `rules` speak of, by the numbers they have there.
local function rankNames(rules)
    local names, by = {}, {}
    for _, r in ipairs(ranksHere()) do by[r.index] = r.name end
    for _, i in ipairs(rules.ranks or {}) do names[i] = by[i] end
    if rules.rank then names[rules.rank] = by[rules.rank] end
    if rules.target then names[rules.target] = by[rules.target] end
    return names
end

--- What the officer reads of a preset that names a rank the guild no longer has.
function ModPresets:LostText(preset, names)
    return string.format(L["Preset \"%s\" names a rank the guild no longer has (%s): edit it to pick again."], self:Name(preset), names)
end

--- Keep the Bulk actions screen's rules `raw` for `action` under `name`; a saved preset of that name takes them.
--- Returns its place in the list, or false and why: "officer", "name", "action" or "rule".
function ModPresets:SavePreset(name, action, raw)
    if not GuildOS:IsOfficer() then GuildOS:Print(L["Officers only."]) return false, "officer" end
    name = cleanName(name)
    if not name then return false, "name" end
    if action ~= "promote" and action ~= "demote" and action ~= "remove" then return false, "action" end
    local rules = cleanRules(raw)
    if not rules then return false, "rule" end
    if action == "remove" then rules.target = nil end
    GuildOS.db.modPresets = GuildOS.db.modPresets or {}
    local list = GuildOS.db.modPresets
    for i, p in ipairs(list) do
        if self.IsSaved(p) and p.name:lower() == name:lower() then
            p.name, p.action, p.rules, p.rankNames = name, action, rules, rankNames(rules)
            return i
        end
    end
    list[#list + 1] = { type = "saved", name = name, action = action, rules = rules, rankNames = rankNames(rules) }
    return #list
end

--- One place up: the presets that look by themselves do it in this order, and the first that picks a member keeps them.
function ModPresets:MovePreset(index)
    if not GuildOS:IsOfficer() then return false end
    local list = self:GetPresets()
    if not (index and index > 1 and list[index]) then return false end
    list[index - 1], list[index] = list[index], list[index - 1]
    return true
end

--- What a saved preset asks, in the Bulk actions screen's own words.
function ModPresets:SavedSummary(preset)
    local BA = GuildOS.BulkActions
    local r = preset.rules or {}
    local function rankName(i) return preset.rankNames and preset.rankNames[i] or "?" end   -- as they were picked
    local parts = { BA and BA:ActionText(preset.action) or preset.action }
    if r.target then parts[1] = parts[1] .. " > " .. rankName(r.target) end
    local function add(label, v) if v ~= nil then parts[#parts + 1] = label .. " " .. v end end
    local function span(lo, hi)
        if lo and hi then return lo .. " " .. L["to"] .. " " .. hi end
        return (lo and ">= " .. lo) or (hi and "<= " .. hi) or nil
    end
    if r.ranks or r.rank then
        local names = {}
        for _, i in ipairs(r.ranks or { r.rank }) do names[#names + 1] = rankName(i) end
        parts[#parts + 1] = table.concat(names, ", ")
    end
    if r.who then parts[#parts + 1] = r.who == "main" and L["Main"] or L["Alt"] end
    add(L["Offline at least"], r.days and r.days .. " " .. L["days"])
    add(L["Seen in the last"], r.seenDays and r.seenDays .. " " .. L["days"])
    add(L["In the rank at least"], r.rankDaysMin and r.rankDaysMin .. " " .. L["days"])
    add(L["In the guild at least"], r.tenureDaysMin and r.tenureDaysMin .. " " .. L["days"])
    add(L["Level"], span(r.levelMin, r.levelMax))
    local att = span(r.attMin, r.attMax)
    add(L["Raid attendance"], att and att .. "%")
    if att and r.recentDays then add(L["Attendance over the last"], r.recentDays .. " " .. L["days"]) end
    if r.noAddon then parts[#parts + 1] = L["Without GuildOS only"] end
    return table.concat(parts, "  \194\183  ")
end

----------------------------------------------------------------------
-- Leaving a member out of one preset for some days.
----------------------------------------------------------------------
ModPresets.SKIP_DAYS = 30

function ModPresets:Skipped(preset, key)
    local till = preset.skips and preset.skips[key]
    if not till then return false end
    if till > GetServerTime() then return true end
    preset.skips[key] = nil
    return false
end

function ModPresets:SkipMember(preset, key, days)
    if not GuildOS:IsOfficer() or not (preset and key) then return false end
    preset.skips = preset.skips or {}
    preset.skips[key] = GetServerTime() + (days or self.SKIP_DAYS) * 86400
    return true
end

function ModPresets:ClearSkips(preset)
    if not GuildOS:IsOfficer() or not preset then return false end
    preset.skips = nil
    return true
end

----------------------------------------------------------------------
-- When a preset looks by itself: by hand only, at login, or every N hours; then it tells the officer in the chat, or
-- asks with the same question as Apply. It never starts a queue (ADR-0066): the officer's yes to the listed names does.
----------------------------------------------------------------------
ModPresets.WHEN = { "hand", "login", "hours" }
ModPresets.HOURS_MAX = 168
ModPresets.TICK = 300   -- seconds between two looks at which presets are due

function ModPresets.When(preset)
    local w = preset and preset.when
    return (w == "login" or w == "hours") and w or "hand"
end

function ModPresets:SetWhen(preset, when, hours)
    if not GuildOS:IsOfficer() or not preset then return false end
    if when ~= "hand" and when ~= "login" and when ~= "hours" then return false end
    preset.when = when ~= "hand" and when or nil
    if when == "hours" then
        preset.hours = math.min(self.HOURS_MAX, math.max(1, math.floor(GuildOS.Finite(hours) or preset.hours or 24)))
    end
    return true
end

function ModPresets:SetAsk(preset, on)
    if not GuildOS:IsOfficer() or not preset then return false end
    preset.ask = on and true or nil
    return true
end

--- Whether `preset` should look now. `login`: this is the login's look. Pure.
function ModPresets.IsDue(preset, now, login)
    local w = ModPresets.When(preset)
    if w == "login" then return login == true end
    if w == "hours" then
        local last = preset.lastRun
        return not last or last > now or now - last >= (preset.hours or 24) * 3600
    end
    return false
end

--- The chat line of a preset that looked: how many match.
function ModPresets:Tell(preset, n)
    GuildOS:Print(string.format(L["Preset \"%s\": %d member(s) match. See Officers' Room, Presets."], self:Name(preset), n))
end

--- The presets due now, in the list's order; a member goes to the first that picks them. One question at a time, and
--- none over a queue that is running or a question already open: the others are told in the chat. A login's look that
--- cannot be done yet (in combat, or the guild's ranks not here) waits for the next tick.
function ModPresets:RunDue(login)
    local BA = GuildOS.BulkActions
    login = login or self.loginWaits or false
    self.loginWaits = nil
    if not BA or not GuildOS:IsOfficer() then return end
    if GuildOS.Compat.InCombat() or #ranksHere() == 0 then self.loginWaits = login; return end
    local now = GetServerTime()
    local taken, asked = {}, (self.askOpen and self.askOpen()) or false
    self.told = setmetatable({}, { __mode = "k" })
    for _, p in ipairs(self:GetPresets()) do
        if self.IsDue(p, now, login) and BA:Allowed(self:GetAction(p)) then
            p.lastRun = now
            local rows = {}
            local found, more = self:GetMatches(p)
            if more.lost then GuildOS:Print(self:LostText(p, more.lost)) end
            for _, row in ipairs(found) do
                if not taken[row.key] then
                    taken[row.key] = true
                    rows[#rows + 1] = row
                end
            end
            self.told[p] = #rows
            if #rows > 0 then
                if p.ask and self.askUI and not asked and not BA:Busy() then
                    asked = true
                    GuildOS:SafeCall(self.askUI, p, rows)
                else
                    self:Tell(p, #rows)
                end
            end
        end
    end
end

--- How many members the last look gave `preset`, or nil.
function ModPresets:Told(preset)
    return self.told and self.told[preset]
end

----------------------------------------------------------------------
-- A saved preset as a line of text for another officer: its name, action and rules, with the ranks' names (another
-- guild numbers them its own way). Never when it runs, nor whom it leaves out.
----------------------------------------------------------------------
local WIRE = "GOSPRE1:"
local WIRE_MAX = 8192

function ModPresets:Export(preset)
    local LS, LD = LibStub("GuildOS-LibSerialize"), LibStub("GuildOS-LibDeflate")
    if not (self.IsSaved(preset) and LS and LD) then return nil end
    local rules = cleanRules(preset.rules)
    if not rules then return nil end
    return WIRE .. LD:EncodeForPrint(LD:CompressDeflate(LS:Serialize({ v = 1, name = preset.name, action = preset.action, rules = rules, ranks = preset.rankNames })))
end

-- Whether every rule of `raw`, off somebody's text, is in `rules`, what was read of it: one dropped, for being malformed
-- or of a newer version, would leave a preset that picks more people than its author's.
local function allRead(raw, rules)
    for k in pairs(raw) do if rules[k] == nil then return false end end
    if raw.ranks then
        local n, seen, distinct = 0, {}, 0
        for _, v in pairs(raw.ranks) do
            n = n + 1
            if not seen[v] then seen[v] = true; distinct = distinct + 1 end
        end
        if n ~= #raw.ranks or distinct ~= #rules.ranks then return false end
    end
    return true
end

-- `name`, or with " 2", " 3" and so on behind it while a saved preset has it.
local function freeName(self, name)
    local taken = {}
    for _, p in ipairs(self:GetPresets()) do if self.IsSaved(p) then taken[p.name:lower()] = true end end
    local out, n = name, 1
    while taken[out:lower()] do
        n = n + 1
        out = GuildOS:CutBytes(name, self.NAME_MAX - #tostring(n) - 1) .. " " .. n
    end
    return out
end

--- A preset from such a line, beside one that has its name already (never over it: that one may look by itself).
--- Returns its place in the list, or false and why: "officer", "code" (not a preset, or with a rule this version cannot
--- read), "rank" (a rank this guild does not have, which must never read as any rank) or SavePreset's.
function ModPresets:Import(text)
    if not GuildOS:IsOfficer() then GuildOS:Print(L["Officers only."]) return false, "officer" end
    local LS, LD = LibStub("GuildOS-LibSerialize"), LibStub("GuildOS-LibDeflate")
    local code = type(text) == "string" and #text <= WIRE_MAX and text:gsub("%s", ""):match("^" .. WIRE .. "(.+)$")
    local packed = code and LD:DecodeForPrint(code)
    local plain = packed and LD:DecompressDeflate(packed)
    if not plain then return false, "code" end
    local ok, t = LS:Deserialize(plain)
    if not ok or type(t) ~= "table" or t.v ~= 1 or type(t.rules) ~= "table" then return false, "code" end
    local rules = cleanRules(t.rules)
    if not rules or not allRead(t.rules, rules) then return false, "code" end
    local names, here, missing = type(t.ranks) == "table" and t.ranks or {}, {}, false
    for _, r in ipairs(ranksHere()) do here[r.name:lower()] = r.index end
    eachRank(rules, function(i)
        local to = type(names[i]) == "string" and here[names[i]:lower()]
        if not to then missing = true end
        return to or i
    end)
    if missing then return false, "rank" end
    local name = cleanName(t.name)
    local at, why = self:SavePreset(name and freeName(self, name), t.action, rules)
    return at, why == "action" and "code" or why
end

----------------------------------------------------------------------
-- Self-tests (pure: injected members and context, never the live roster).
----------------------------------------------------------------------
function ModPresets:_RegisterTests()
    if not GuildOS.SelfTest then return end
    local S = GuildOS.SelfTest
    local ctx = { myRank = 1, lowestRank = 9, meKey = "Me" }

    S:Register("modpresets.unknown_attendance", function()
        local p = { type = "trial_cleanup", thresholds = { minDays = 14, maxAttendance = 50 } }
        local members = {
            { key = "A", name = "A", rankIndex = 8, trial = true, trialDays = 20, attendance = 10 },
            { key = "B", name = "B", rankIndex = 8, trial = true, trialDays = 20, attendance = nil },  -- no raid tracked
            { key = "C", name = "C", rankIndex = 8, trial = true, trialDays = 20, attendance = 50 },  -- not below
        }
        local out = ModPresets.Match(p, members, ctx, 1)
        if #out ~= 1 or out[1].key ~= "A" then return false, "only the known low attendance" end
        return true
    end)

    S:Register("modpresets.safe_and_ranks", function()
        local p = { type = "purge_inactive", thresholds = { days = 30, minRankIndex = 4 } }
        local members = {
            { key = "A", name = "A", rankIndex = 5, daysOffline = 40 },
            { key = "S", name = "S", rankIndex = 5, daysOffline = 40, safe = true },   -- on the safe list
            { key = "O", name = "O", rankIndex = 1, daysOffline = 99 },                -- my own rank
            { key = "Me", name = "Me", rankIndex = 6, daysOffline = 99 },
        }
        local out = ModPresets.Match(p, members, ctx, 1)
        if #out ~= 1 or out[1].key ~= "A" then return false, "the safe list and the rank limits hold" end
        return true
    end)
end
