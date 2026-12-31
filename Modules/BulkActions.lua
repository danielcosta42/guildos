----------------------------------------------------------------------
-- Guild OS - Bulk actions (issue #420; Leadership > Bulk actions)
-- Promote, demote or remove the members a set of rules picks (offline for
-- days, current rank, level, raid attendance, without GuildOS), one member
-- per click of the officer (several on WoW: Forever).
--
-- GuildPromote / GuildDemote / GuildUninvite are protected: the addon never
-- calls them (ADR-0010). Each click of the Next button (a secure action
-- button, UI/BulkPanel.lua), its key (F8 by default, an override binding
-- while a queue waits) or a `/click GuildOSBulkNext` macro runs the game's
-- own /gpromote, /gdemote or /gremove for ONE member, the line this module
-- wrote for that click only (ADR-0038); on WoW: Forever, for the Bulk panel's
-- confirmed queue only, one line each for as many members as fit in one
-- macrotext, one rank step each (ADR-0046, ADR-0066).
-- Nothing here loops or runs from a timer. Where a client refuses that (a
-- block seen during a click), the line goes into the copy box
-- (UI/BulkCopyBox.lua) for the officer to copy and send himself: the addon
-- never sends it (ADR-0046).
--
-- Before each click the member is read again from the roster: who left or
-- whose rank changed since the list was made is skipped. A change the roster
-- then shows goes to the Roster Log. Session state only (GuildOS.State).
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local BulkActions = {}
GuildOS.BulkActions = BulkActions
local L = GuildOS.L

BulkActions.ACTIONS = { "promote", "demote", "remove" }
-- The secure button's global name: what `/click` presses.
BulkActions.BUTTON = "GuildOSBulkNext"

-- The Roster Log's word for each action (RosterLog:_ParseSystem files a removal as "kick").
local LOG_ACTION = { promote = "promote", demote = "demote", remove = "kick" }
local UNCONFIRMED_AFTER = 15  -- seconds after a click with no change in the roster before the member reads "not confirmed"
local ROSTER_ASK_DELAY = 1.5  -- seconds after a click before asking the server for the roster again
local LOGGED_SLACK = 10       -- seconds before a click within which a Roster Log line already counts as it
local MAX_LEVEL_RULE = 200    -- a level rule above any game's cap is taken as no rule
local MAX_DAYS_RULE = 3650    -- ten years offline: anything above is taken as no rule
local MAX_RECENT_RULE = 365   -- the attendance of late reads at most a year back

local function state()
    GuildOS.State.bulk = GuildOS.State.bulk or {}
    return GuildOS.State.bulk
end

local function short(name)
    return name and (name:match("^([^-]+)") or name) or "?"
end

function BulkActions:Initialize()
    state()
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "GUILD_ROSTER_UPDATE")
    GuildOS.Compat.RegisterEvent(f, "ADDON_ACTION_BLOCKED")
    GuildOS.Compat.RegisterEvent(f, "ADDON_ACTION_FORBIDDEN")
    GuildOS.Compat.RegisterEvent(f, "MACRO_ACTION_BLOCKED")
    GuildOS.Compat.RegisterEvent(f, "MACRO_ACTION_FORBIDDEN")
    f:SetScript("OnEvent", function(_, event, arg1, arg2)
        if event == "GUILD_ROSTER_UPDATE" then
            GuildOS:SafeCall(BulkActions.Confirm, BulkActions)
        else
            GuildOS:SafeCall(BulkActions.OnBlocked, BulkActions, event, arg1, arg2)
        end
    end)
end

----------------------------------------------------------------------
-- Rules (pure; tools/bulk-actions.lua)
----------------------------------------------------------------------
local function num(v, lo, hi)
    v = GuildOS.Finite(v)
    if not v or v < lo or v > hi then return nil end
    return math.floor(v)
end

-- A 0-based rank, or nil for "any" (nil or negative).
local function rankOf(v)
    v = GuildOS.Finite(v)
    return (v and v >= 0) and math.floor(v) or nil
end

--- The rules from what the screen holds: { days, rank, levelMin, levelMax, attMin, attMax, noAddon, rankDaysMin,
--- tenureDaysMin, countAlts, wholeGroup }, each nil when not set. days: offline at least that many days (1+); rank: the
--- current 0-based rank (any when nil or negative); level and attendance (%) bounds, inclusive; noAddon: only members
--- whose GuildOS this client never heard; rankDaysMin: at least that many days in the current rank, tenureDaysMin in
--- the guild (the member history's, specs/salao/manutencao-roster.md). countAlts and wholeGroup only change how the
--- days rule reads (the player's alts) and are no rule of their own.
--- seenDays: seen in at most that many days (online now counts); ranks: a list of 0-based ranks, any of them; who:
--- "main" or "alt". recentDays: attMin and attMax read the raid nights of that many days instead of the whole history,
--- and nobody with fewer than recentRaids (1) of them; target: the 0-based rank a promotion or a demotion goes on to
--- (#732). Those three change how a rule reads and pick nobody alone.
function BulkActions.Rules(raw)
    raw = type(raw) == "table" and raw or {}
    local ranks
    for _, v in ipairs(type(raw.ranks) == "table" and raw.ranks or {}) do
        local r = rankOf(v)
        if r then ranks = ranks or {}; ranks[r] = true end
    end
    return {
        days = num(raw.days, 1, MAX_DAYS_RULE),
        rank = rankOf(raw.rank), ranks = ranks, target = rankOf(raw.target),
        seenDays = num(raw.seenDays, 1, MAX_DAYS_RULE),
        who = (raw.who == "main" or raw.who == "alt") and raw.who or nil,
        recentDays = num(raw.recentDays, 1, MAX_RECENT_RULE), recentRaids = num(raw.recentRaids, 1, MAX_RECENT_RULE),
        levelMin = num(raw.levelMin, 1, MAX_LEVEL_RULE), levelMax = num(raw.levelMax, 1, MAX_LEVEL_RULE),
        attMin = num(raw.attMin, 0, 100), attMax = num(raw.attMax, 0, 100),
        noAddon = raw.noAddon and true or nil,
        rankDaysMin = num(raw.rankDaysMin, 1, MAX_DAYS_RULE), tenureDaysMin = num(raw.tenureDaysMin, 1, MAX_DAYS_RULE),
        countAlts = raw.countAlts and true or nil, wholeGroup = raw.wholeGroup and true or nil,
    }
end

--- Whether `rules` set anything: with none, nothing is picked (never the whole guild by accident).
function BulkActions.HasRule(rules)
    return rules ~= nil and (rules.days or rules.rank or rules.ranks or rules.seenDays or rules.who or rules.levelMin or rules.levelMax
        or rules.attMin or rules.attMax or rules.noAddon or rules.rankDaysMin or rules.tenureDaysMin) ~= nil
end

--- Whether this rank may do `action` to member `m` at all, whatever the rules: never oneself, never someone at or
--- above one's own rank, a promotion never up to one's own rank, a demotion never below the lowest one, and a member
--- on the safe list (`m.safe`, issue #429) or away (`m.away`, a declared absence running, guildos-web#1400) never
--- removed or demoted. ctx: { myRank, lowestRank, meKey }.
function BulkActions.Eligible(m, action, ctx)
    local r = m and m.rankIndex
    if not r or not ctx or not ctx.myRank or m.key == ctx.meKey then return false end
    if (m.safe or m.away) and action ~= "promote" then return false end
    if r <= ctx.myRank then return false end
    if action == "promote" then return r - 1 > ctx.myRank end
    if action == "demote" then return ctx.lowestRank ~= nil and r < ctx.lowestRank end
    return action == "remove"
end

--- Whether member `m` meets every rule set. An unknown attendance meets no attendance rule, an unknown time in rank or
--- in the guild no rule on them. With countAlts the days rule reads the player's (m.playerDays: the least of the
--- character's and its group's other characters', RosterMaint.PlayerDays).
function BulkActions.Meets(m, rules)
    local off = m.daysOffline
    if rules.countAlts and off and m.playerDays then off = m.playerDays end
    if rules.days and not (off and off >= rules.days) then return false end
    if rules.seenDays and not (m.online or (off and off <= rules.seenDays)) then return false end
    if rules.ranks and not rules.ranks[m.rankIndex] then return false end
    -- A main: the main of a group, or a character with no alts linked.
    if rules.who and ((m.group == nil or m.group == m.key) ~= (rules.who == "main")) then return false end
    if rules.rankDaysMin and not (m.rankDays and m.rankDays >= rules.rankDaysMin) then return false end
    if rules.tenureDaysMin and not (m.tenureDays and m.tenureDays >= rules.tenureDaysMin) then return false end
    if rules.rank and m.rankIndex ~= rules.rank then return false end
    local lvl = m.level or 0
    if rules.levelMin and lvl < rules.levelMin then return false end
    if rules.levelMax and lvl > rules.levelMax then return false end
    if rules.attMin or rules.attMax then
        local att = m.attendance
        if rules.recentDays then att = (m.recentTotal or 0) >= (rules.recentRaids or 1) and m.recent or nil end
        if att == nil then return false end
        if rules.attMin and att < rules.attMin then return false end
        if rules.attMax and att > rules.attMax then return false end
    end
    if rules.noAddon and m.hasAddon then return false end
    return true
end

--- Whether member `m` fails `rules` only for what nobody knows about them (the last visit, the days in the rank or in
--- the guild, the attendance): told apart from who does not meet them. Pure.
function BulkActions.Unknown(m, rules)
    if BulkActions.Meets(m, rules) then return false end
    local rest, dropped = {}, false
    for k, v in pairs(rules) do rest[k] = v end
    local function drop(...)
        for _, k in ipairs({ ... }) do if rest[k] ~= nil then rest[k] = nil; dropped = true end end
    end
    if not m.online and not m.daysOffline then drop("days", "seenDays") end
    if not m.rankDays then drop("rankDaysMin") end
    if not m.tenureDays then drop("tenureDaysMin") end
    local att = m.attendance
    if rules.recentDays then att = (m.recentTotal or 0) >= (rules.recentRaids or 1) and m.recent or nil end
    if att == nil then drop("attMin", "attMax") end
    return dropped and BulkActions.Meets(m, rest)
end

--- Whether a member at `rank` still has a step to go toward `target` (0-based ranks: a promotion lowers the index).
function BulkActions.Toward(rank, action, target)
    if not rank or not target then return false end
    if action == "promote" then return rank > target end
    if action == "demote" then return rank < target end
    return false
end

--- The alts of a group (issue #424) that `action` moves toward rank `target`: every key of `group` but `mainKey`,
--- on the roster, still short of the target and that Eligible lets this rank touch. By name.
function BulkActions.GroupMatch(members, group, mainKey, action, target, ctx)
    local want = {}
    for _, k in ipairs(group or {}) do if k ~= mainKey then want[k] = true end end
    local out = {}
    for _, m in ipairs(members or {}) do
        if want[m.key] and BulkActions.Toward(m.rankIndex, action, target) and BulkActions.Eligible(m, action, ctx) then
            out[#out + 1] = m
        end
    end
    table.sort(out, function(a, b) return (a.name or ""):lower() < (b.name or ""):lower() end)
    return out
end

-- A removal by days with wholeGroup (specs/salao/manutencao-roster.md): a matched member's alt group goes whole, and only
-- when every character of it on the roster is offline for the rule's days; a group with one still about stays. The
-- characters it adds that the rules alone did not pick are marked viaGroup (their click checks only the days).
local function wholeGroups(members, out, rules, action, ctx)
    local byGroup = {}
    for _, m in ipairs(members or {}) do
        if m.group then
            local g = byGroup[m.group] or {}
            g[#g + 1] = m
            byGroup[m.group] = g
        end
    end
    local picked, kept = {}, {}
    for _, m in ipairs(out) do picked[m] = true end
    local done = {}
    for _, m in ipairs(out) do
        local g = m.group and byGroup[m.group]
        if not g or #g < 2 then
            kept[#kept + 1] = m
        elseif not done[m.group] then
            done[m.group] = true
            local all = true
            for _, x in ipairs(g) do
                if not (x.daysOffline and x.daysOffline >= rules.days) then all = false break end
            end
            if all then
                for _, x in ipairs(g) do
                    if picked[x] then kept[#kept + 1] = x
                    elseif BulkActions.Eligible(x, action, ctx) then x.viaGroup = true; kept[#kept + 1] = x end
                end
            end
        end
    end
    return kept
end

-- Whether member `m` has a step to go to the rank the rules move to (rules.target); true when they name none.
local function towardTarget(m, rules, action)
    if not rules.target or action == "remove" then return true end
    return BulkActions.Toward(m.rankIndex, action, rules.target)
end

--- The members of `members` that `action` would touch under `rules`: longest offline first, then by name.
--- Returns the list, and "rule" when no rule is set (then the list is empty). With rules.target only who still has a
--- step to go there, and nobody when a promotion would go up to one's own rank.
function BulkActions.Match(members, rules, action, ctx)
    local out = {}
    if not BulkActions.HasRule(rules) then return out, "rule" end
    if rules.target and action == "promote" and not (ctx and ctx.myRank and rules.target > ctx.myRank) then return out, "permission" end
    for _, m in ipairs(members or {}) do
        m.viaGroup = nil
        if BulkActions.Eligible(m, action, ctx) and BulkActions.Meets(m, rules) and towardTarget(m, rules, action) then out[#out + 1] = m end
    end
    if rules.wholeGroup and rules.days and action == "remove" then out = wholeGroups(members, out, rules, action, ctx) end
    table.sort(out, function(a, b)
        local da, db = a.daysOffline or -1, b.daysOffline or -1
        if da ~= db then return da > db end
        return (a.name or ""):lower() < (b.name or ""):lower()
    end)
    return out
end

----------------------------------------------------------------------
-- The live roster
----------------------------------------------------------------------
--- Whether raid attendance is known on this client (the raid tracker runs).
function BulkActions:HasAttendance()
    local RT = GuildOS.RaidTracker
    return RT ~= nil and RT.GetAttendance25ManPercent ~= nil and RT.GetTotal25ManSessions ~= nil
        and RT.GetPlayerGroup ~= nil
end

-- A member's 25-man attendance, or nil when no raid of their group was ever tracked (0% would then be a lie).
local function attendanceOf(key)
    local RT = GuildOS.RaidTracker
    local group = RT:GetPlayerGroup(key, "raids25")
    if (RT:GetTotal25ManSessions(group) or 0) == 0 then return nil end
    return RT:GetAttendance25ManPercent(key, group)
end

--- What Eligible needs about this character: { myRank, lowestRank, meKey }.
function BulkActions:Context()
    local ranks = GuildOS.GuildManager and GuildOS.GuildManager:GetRanks() or {}
    return {
        myRank = GuildOS.Compat.MyGuildRankIndex(),
        lowestRank = #ranks > 0 and (#ranks - 1) or nil,
        meKey = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName()),
    }
end

-- Roster line `i` as Match reads it, or nil. Attendance only when `att`.
local function memberAt(i, att)
    local name, rankName, rankIndex, level, _, _, note, onote, online, _, classFile = GetGuildRosterInfo(i)
    if not name then return nil end
    local GM = GuildOS.GuildManager
    local members = GuildOS.db and GuildOS.db.members or {}
    local key = GuildOS:KeyOfRosterName(name)
    local d = members[key]
    local off = (not online and GM) and GM:GetDaysOffline(i) or nil
    local RM = GuildOS.RosterMaint
    local now = GetServerTime()
    return {
        fullName = name, name = short(name), key = key,
        rankIndex = rankIndex, rankName = rankName or "?", level = level or 0,
        online = online and true or false, class = classFile or "",
        daysOffline = off and math.floor(off) or nil,
        hasAddon = (d and (d.lastUpdate or 0) > 0) and true or false,
        attendance = att and attendanceOf(key) or nil,
        safe = (GuildOS.MemberMarks and GuildOS.MemberMarks:IsSafe(key, note, onote)) or nil,   -- issue #429
        -- A declared absence running (guildos-web#1400): its end, "YYYY-MM-DD", while it runs.
        away = GuildOS.Absences and (GuildOS.Absences:ActiveFor(key, now) or {}).to or nil,
        -- Time in rank and in the guild (the member history's; nil when it does not know).
        rankDays = RM and (RM:RankDays(key, now)) or nil,
        tenureDays = RM and RM:TenureDays(key, now) or nil,
    }
end

-- The alt groups on `out` (Collect's lines): each member's group main (m.group, in a group of two or more), the
-- group's most recently seen other character (m.seen) and the player's days offline (m.playerDays). One pass.
local function annotateGroups(out)
    local RM = GuildOS.RosterMaint
    if not RM then return out end
    local rows = {}
    for k, m in ipairs(out) do rows[k] = { key = m.key, name = m.name, days = m.online and 0 or m.daysOffline } end
    local seen, mainOf = RM.GroupSeen(rows, GuildOS.db and GuildOS.db.altLinks)
    for _, m in ipairs(out) do
        m.group, m.seen = mainOf[m.key], seen[m.key]
        m.playerDays = RM.PlayerDays(m.daysOffline, m.seen)
    end
    return out
end

-- Whether the rules read the raid attendance.
local function usesAttendance(rules)
    return rules ~= nil and (rules.attMin ~= nil or rules.attMax ~= nil)
end

-- The raid nights of the rules' last days on `out` (Collect's lines, their groups known): m.recent (%) and
-- m.recentTotal (of how many nights), the player's linked characters together with countAlts. Read once a frame: a
-- redraw and a press look at the queue several times, and each look would walk every session for the whole guild.
local recentRead = {}
local function annotateRecent(out, rules)
    local RT = GuildOS.RaidTracker
    local clock, countAlts = GetTime(), rules.countAlts == true
    if recentRead.at ~= clock or recentRead.days ~= rules.recentDays or recentRead.countAlts ~= countAlts then
        recentRead = { at = clock, days = rules.recentDays, countAlts = countAlts, of = {} }
    end
    local of, nights = recentRead.of, nil
    local byGroup = {}
    if rules.countAlts then
        for _, m in ipairs(out) do
            if m.group then
                local g = byGroup[m.group] or {}
                g[#g + 1] = m.key
                byGroup[m.group] = g
            end
        end
    end
    for _, m in ipairs(out) do
        local r = of[m.key]
        if not r then
            nights = nights or RT:RecentNights(rules.recentDays, GetServerTime())
            local pct, total = RT:RecentAttendance(m.group and byGroup[m.group] or { m.key }, nights)
            r = { pct, total or 0 }
            of[m.key] = r
        end
        m.recent, m.recentTotal = r[1], r[2]
    end
end

--- The guild roster as Match reads it. Attendance is read only when `withAttendance`; with `rules` that read it over
--- the last days (rules.recentDays), those days' too.
function BulkActions:Collect(withAttendance, rules)
    local out = {}
    local att = withAttendance and self:HasAttendance()
    for i = 1, GetNumGuildMembers() or 0 do
        out[#out + 1] = memberAt(i, att)
    end
    annotateGroups(out)
    if att and rules and rules.recentDays then annotateRecent(out, rules) end
    return out
end

--- Whether this character's rank may do `action` in the game.
function BulkActions:Allowed(action)
    local C = GuildOS.Compat
    if action == "promote" then return C.CanGuildPromote() end
    if action == "demote" then return C.CanGuildDemote() end
    if action == "remove" then return C.CanGuildRemove() end
    return false
end

--- Who `action` would touch under the raw rules, from the live roster. Returns the list and why it is empty:
--- "action", "permission", "rule" or nil.
function BulkActions:Preview(raw, action)
    if not LOG_ACTION[action] then return {}, "action" end
    if not self:Allowed(action) then return {}, "permission" end
    local rules = self.Rules(raw)
    return self.Match(self:Collect(usesAttendance(rules), rules), rules, action, self:Context())
end

--- The line a member's row says about them: offline days, attendance, time in the rank.
function BulkActions.DetailText(m)
    local parts = {}
    if m.daysOffline then parts[#parts + 1] = m.daysOffline .. L["d offline"] end
    if m.recent then parts[#parts + 1] = string.format(L["%d%% of the last %d raids"], math.floor(m.recent), m.recentTotal or 0)
    elseif m.attendance then parts[#parts + 1] = string.format(L["%d%% attendance"], m.attendance) end
    if m.hasAddon == false then parts[#parts + 1] = L["no GuildOS"] end
    if m.rankDays then parts[#parts + 1] = string.format(L["%d days in rank"], m.rankDays) end
    -- The group's most recently seen other character (specs/salao/manutencao-roster.md).
    local RM = GuildOS.RosterMaint
    local seen = RM and m.seen and RM.SeenText(m.seen)
    if seen then parts[#parts + 1] = seen end
    if m.viaGroup then parts[#parts + 1] = L["with its group"] end
    return table.concat(parts, "  ")
end

----------------------------------------------------------------------
-- The queue
----------------------------------------------------------------------
--- The queue running, or nil: { action, items = { { fullName, name, key, rankIndex, rankName, status, why } }, pos }.
--- status: "pending", "sent" (clicked, the roster has not shown it yet), "unconfirmed" (clicked, and the roster
--- showed no change in UNCONFIRMED_AFTER seconds: never sent again, the officer checks it), "done" or "skipped"
--- (why: "left", "rank", "rules", "name" or "you").
function BulkActions:Queue()
    return state().queue
end

--- Start a queue from the rules. A removal starts only `confirmed` (the screen asks first). `shown`, optional: the
--- exact list the confirmation showed, queued as it is (each member is still checked again before their click).
--- Only such a queue, `confirmed` with its `shown` list (the Bulk panel's confirmation, which lists who), is
--- `explicit`: the one queue that takes several members a press (_Batch) and the key for Next (HotkeyWanted).
--- Every other queue (a popup's, a screen's, a command's) is one member a press, no key (ADR-0066).
--- Returns true, or false and why: "action", "permission", "rule", "confirm", "empty" or "combat".
function BulkActions:Start(raw, action, confirmed, shown)
    if not LOG_ACTION[action] then return false, "action" end
    if GuildOS.Compat.InCombat() then return false, "combat" end
    if action == "remove" and not confirmed then return false, "confirm" end
    if not self:Allowed(action) then return false, "permission" end
    local rules = self.Rules(raw)
    if not self.HasRule(rules) then return false, "rule" end
    local list, why = shown, nil
    if type(list) ~= "table" then list, why = self:Preview(raw, action) end
    if why then return false, why end
    if #list == 0 then return false, "empty" end
    local explicit = (confirmed == true and type(shown) == "table") or nil
    self:_Queue({ action = action, rules = rules, explicit = explicit,
        target = action ~= "remove" and rules.target or nil }, list)
    return true
end

local function itemOf(m)
    return { fullName = m.fullName, name = m.name, key = m.key, rankIndex = m.rankIndex,
             rankName = m.rankName, class = m.class, level = m.level, daysOffline = m.daysOffline,
             attendance = m.attendance, recent = m.recent, recentTotal = m.recentTotal, hasAddon = m.hasAddon, viaGroup = m.viaGroup, seen = m.seen, status = "pending" }
end

-- The queue `q` ({ action, rules } or { action, target }) of the members of `list`, from its first.
function BulkActions:_Queue(q, list)
    local items = {}
    for i, m in ipairs(list) do items[i] = itemOf(m) end
    q.items, q.pos = items, 1
    local s = state()
    s.queue, s.armed, s.blocked = q, nil, nil
    s.box, s.boxLine, s.boxOn = nil, nil, nil
    if self:Typed() then
        -- The copy box says it all, from the first member (ADR-0046): no chat line.
        self:Refresh()
        self:OpenBox()
        return
    end
    GuildOS:Print(string.format(L["%s: %d member(s) in the queue, one per click of Next."], self:ActionText(q.action), #items))
    self:Refresh()
end

--- Start a queue that takes the alts of `key`'s group (issue #424) to rank `target` (0-based), by default the main's
--- own: a promotion for the alts below it, a demotion for those above, one step per click; a member done with a step
--- still short of the target is queued again. The main is never in it. Returns true, or false and why: "action",
--- "combat", "permission", "group" (no alts linked), "main" (the main is not on the roster) or "empty".
function BulkActions:StartGroup(key, action, target)
    if action ~= "promote" and action ~= "demote" then return false, "action" end
    if GuildOS.Compat.InCombat() then return false, "combat" end
    if not self:Allowed(action) then return false, "permission" end
    local group = key and GuildOS:GetLinkedChars(key) or {}
    if #group < 2 then return false, "group" end
    local mainKey = group[1]
    local members = self:Collect(false)
    if target == nil then
        for _, m in ipairs(members) do
            if m.key == mainKey then target = m.rankIndex break end
        end
        if target == nil then return false, "main" end
    end
    local list = self.GroupMatch(members, group, mainKey, action, target, self:Context())
    if #list == 0 then return false, "empty" end
    self:_Queue({ action = action, target = target }, list)
    return true
end

--- The roster lines (Collect's) of the members whose key is in `keys`, by name.
function BulkActions:ListFor(keys)
    local want = {}
    for _, k in ipairs(keys or {}) do want[k] = true end
    local out = {}
    for _, m in ipairs(self:Collect(false)) do
        if want[m.key] then out[#out + 1] = m end
    end
    table.sort(out, function(a, b) return (a.name or ""):lower() < (b.name or ""):lower() end)
    return out
end

--- Whether a queue still has a member to click (pending) or one clicked the roster has not shown yet.
function BulkActions:Busy()
    if not self:Queue() then return false end
    local c = self:Counts()
    return self:Current() ~= nil or c.sent > 0
end

--- Start a queue of exactly the members of `list` (Collect's lines): the alts of a removed member, the banned still
--- in the guild (issue #426). The officer's click on the screen that listed them is the confirmation; each member is
--- still checked by Eligible here and again before their click. Never replaces a queue still running. Returns true,
--- or false and why: "action", "combat", "permission", "busy" or "empty".
function BulkActions:StartList(action, list)
    if not LOG_ACTION[action] then return false, "action" end
    if GuildOS.Compat.InCombat() then return false, "combat" end
    if not self:Allowed(action) then return false, "permission" end
    if self:Busy() then return false, "busy" end
    local ctx = self:Context()
    local picked = {}
    for _, m in ipairs(list or {}) do
        if self.Eligible(m, action, ctx) then picked[#picked + 1] = m end
    end
    if #picked == 0 then return false, "empty" end
    self:_Queue({ action = action, list = true }, picked)
    return true
end

--- StartList, and say why not when it does not; started, the Bulk actions tab opens on the queue.
function BulkActions:StartListAndSay(action, list)
    local ok, why = self:StartList(action, list)
    if not ok then
        GuildOS:Print(self:WhyText(why == "empty" and "listEmpty" or why))
    elseif GuildOS.UI and GuildOS.UI.OpenWindow then
        GuildOS.UI:OpenWindow("management", "bulk")
    end
    return ok
end

--- Start a queue of one member, `key` (audit M11): the roster's right-click menu, Ranks, Inactivity, Suggestions and
--- Discipline's rank step act on one member through this queue, one click of Next, the only way the game takes a rank
--- change or a removal from an addon (ADR-0038). `target`, optional, a 0-based rank for a promotion or a demotion: the
--- member is taken there one step per click, as a group's alts are (#424). Never replaces a queue still running.
--- Returns true, or false and why: "action", "combat", "permission", "busy", "member", "safe", "one" or "at".
function BulkActions:StartOne(action, key, target)
    if not LOG_ACTION[action] then return false, "action" end
    if action == "remove" then target = nil end
    if GuildOS.Compat.InCombat() then return false, "combat" end
    if not self:Allowed(action) then return false, "permission" end
    if self:Busy() then return false, "busy" end
    local m = key and self:ListFor({ key })[1]
    if not m then return false, "member" end
    if target ~= nil and not self.Toward(m.rankIndex, action, target) then return false, "at", m end
    if not self.Eligible(m, action, self:Context()) then
        if action ~= "promote" and m.away then return false, "away", m end
        return false, (m.safe and action ~= "promote") and "safe" or "one", m
    end
    if target ~= nil then
        self:_Queue({ action = action, target = target }, { m })
    else
        self:_Queue({ action = action, list = true }, { m })
    end
    return true
end

--- StartOne, and say why not when it does not; started, the Bulk actions tab opens on the queue. `name` is how a
--- refusal names the member when the roster does not.
function BulkActions:StartOneAndSay(action, key, target, name)
    local ok, why, m = self:StartOne(action, key, target)
    if ok then
        if GuildOS.UI and GuildOS.UI.OpenWindow then GuildOS.UI:OpenWindow("management", "bulk") end
        return true
    end
    local who = (m and m.name) or name or (key and short(key)) or "?"
    if why == "busy" then
        -- Never the running queue's members instead (ADR-0066): this member is not queued, and the panel is not
        -- opened on the other queue's Next.
        GuildOS:Print(string.format(L["%s was not queued: another bulk action is still running. Finish or stop it in Leadership > Bulk actions first."], who))
    elseif why == "member" then
        GuildOS:Print(string.format(L["%s is not in the guild roster."], who))
    elseif why == "safe" then
        GuildOS:Print(string.format(L["%s is on the safe list: never in a bulk removal or demotion."], who))
    elseif why == "away" then
        local A = GuildOS.Absences
        GuildOS:Print(string.format(L["%s is away until %s: never removed or demoted while the absence runs."], who,
            A and A.DateText(m and m.away, A:MonthFirst()) or "?"))
    elseif why == "one" then
        GuildOS:Print(string.format(L["Your guild rank may not do this to %s."], who))
    elseif why == "at" then
        GuildOS:Print(string.format(L["%s is already at that rank."], who))
    else
        GuildOS:Print(self:WhyText(why))
    end
    return false
end

local WHY = {
    busy = L["A bulk action is still running: finish it or stop it first."],
    listEmpty = L["Your guild rank may not do this to any of them."],
    action = L["Not available on this client."],
    permission = L["Your guild rank may not do this."],
    rule = L["Set at least one rule."],
    empty = L["No members match these rules."],
    combat = L["Not during combat."],
    confirm = L["Confirm the removal first."],
    group = L["No alts are linked to this character."],
    main = L["The main is not in the guild roster."],
    groupEmpty = L["No alt of this group needs that change."],
}

--- What a refusal of Start or Preview says to the player.
function BulkActions:WhyText(why)
    return WHY[why] or WHY.empty
end

--- StartGroup, and say why not when it does not; started, the Bulk actions tab opens on the queue.
function BulkActions:StartGroupAndSay(key, action, target)
    local ok, why = self:StartGroup(key, action, target)
    if not ok then
        GuildOS:Print(self:WhyText(why == "empty" and "groupEmpty" or why))
    elseif GuildOS.UI and GuildOS.UI.OpenWindow then
        GuildOS.UI:OpenWindow("management", "bulk")
    end
    return ok
end

--- `/gos altgroup <promote | demote> <name> [rank]`: the rank by its name or its number in the game's list (1 is the
--- guild master's); none is the main's.
function BulkActions:CommandGroup(rest)
    local action, tail = strtrim(rest or ""):match("^(%S+)%s+(.+)$")
    action = action and action:lower()
    if (action ~= "promote" and action ~= "demote") or not tail then
        GuildOS:Print(L["Usage: /gos altgroup <promote | demote> <name> [rank]"])
        return
    end
    -- The whole rest as a roster name first: a WoW: Forever surname has a space ("Chehul Druida").
    local key, rank = GuildOS:RosterKey(tail), ""
    if not key then
        local who, r = tail:match("^(.-)%s+(%S+)$")
        if not who then who = tail end
        rank = r or ""
        key = GuildOS:RosterKey(who) or GuildOS:GetPlayerKey(who)
    end
    local target
    if rank ~= "" then
        local ranks = GuildOS.GuildManager and GuildOS.GuildManager:GetRanks() or {}
        local n = GuildOS.Finite(rank)
        for i, r in ipairs(ranks) do
            if (n and n == i) or r.name:lower() == rank:lower() then target = r.index break end
        end
        if target == nil then
            GuildOS:Print(string.format(L["No guild rank called %s."], rank))
            return
        end
    end
    self:StartGroupAndSay(key, action, target)
end

--- Start, and say why not when it does not.
function BulkActions:StartAndSay(raw, action, confirmed, shown)
    local ok, why = self:Start(raw, action, confirmed, shown)
    if not ok then GuildOS:Print(self:WhyText(why)) end
    return ok
end

--- Drop the queue.
function BulkActions:Stop()
    local s = state()
    s.queue, s.armed, s.blocked = nil, nil, nil
    s.box, s.boxLine, s.boxOn = nil, nil, nil
    self:_BoxUI(nil)
    self:Refresh()
end

-- The member's roster line now: its index and rank, or nil when they are not in the guild. By the whole name the
-- roster gave, never a short one: on retail Bob-A gone while Bob-B stays must read as gone.
local function live(item)
    for i = 1, GetNumGuildMembers() or 0 do
        local name, _, rankIndex = GetGuildRosterInfo(i)
        if name == item.fullName then return i, rankIndex end
    end
    return nil
end

-- The rules a member already on the way to the queue's rank must still meet: all but those on the rank they started
-- from and the time in it, which the first step ended. Who logged in since a demotion began still stays where they are.
local function laterRules(q)
    if not q.later then
        q.later = {}
        for k, v in pairs(q.rules) do q.later[k] = v end
        q.later.rank, q.later.ranks, q.later.rankDaysMin = nil, nil, nil
    end
    return q.later
end

-- Whether pending `item` of queue `q` may still be acted on, read again from the roster now; if not, it is marked
-- skipped with why. `cache` holds what one pass reads once ({ ctx, players }).
function BulkActions:_Check(item, q, cache)
    local idx, rank = live(item)
    local att = q.rules and usesAttendance(q.rules) and self:HasAttendance()
    local m = idx and (q.rules or q.target or q.list) and memberAt(idx, att)
    cache.ctx = cache.ctx or self:Context()
    -- A queue from rules checks them again; one for a group of alts, that the target is still ahead (#424);
    -- one of a list (#426), only that this rank may still do it.
    local still
    if m and q.rules and (q.rules.countAlts or q.rules.wholeGroup or q.rules.who or (att and q.rules.recentDays)) then
        -- The player's days as the roster reads them now: an alt seen since keeps the character.
        if not cache.players then
            cache.players = {}
            for _, p in ipairs(self:Collect(att and q.rules.recentDays ~= nil, q.rules)) do cache.players[p.key] = p end
        end
        local p = cache.players[m.key]
        if p then
            m.playerDays, m.seen, m.group = p.playerDays, p.seen, p.group
            m.recent, m.recentTotal = p.recent, p.recentTotal
        end
    end
    local groupOut = not (q.rules and q.rules.wholeGroup and q.rules.days) or m == nil
        or (m.playerDays or m.daysOffline or -1) >= q.rules.days
    if m and q.rules and item.viaGroup then
        -- Taken with its group (wholeGroup): only still as long offline as the rule's days, the whole group too.
        local off = m.daysOffline
        still = off ~= nil and off >= (q.rules.days or 0) and groupOut
    elseif m and q.rules then
        still = self.Meets(m, item.step and laterRules(q) or q.rules) and groupOut and towardTarget(m, q.rules, q.action)
    elseif m and q.target then
        still = self.Toward(m.rankIndex, q.action, q.target)
    else
        still = m ~= nil
    end
    if not idx then
        item.status, item.why = "skipped", "left"
    elseif rank ~= item.rankIndex then
        item.status, item.why = "skipped", "rank"
    elseif m and not (self.Eligible(m, q.action, cache.ctx) and still) then
        item.status, item.why = "skipped", "rules"
    else
        return true
    end
    return false
end

--- The member the next click acts on, read again from the roster, or nil when the queue is through. Who left, whose
--- rank moved, or who no longer meets the rules (logged in since, say) is skipped on the way.
function BulkActions:Current()
    local q = self:Queue()
    if not q then return nil end
    local cache = {}
    while q.items[q.pos] do
        local item = q.items[q.pos]
        if item.status == "pending" and self:_Check(item, q, cache) then return item end
        q.pos = q.pos + 1
    end
    return nil
end

--- The members one press runs after `first` (Current's, whose line is `firstLine`): where the client takes several
--- (Compat.SecureGuildBatch), the next pending members in order, each checked again, as many as fit in one
--- macrotext (Compat.MACRO_TEXT_MAX, lines joined by a line break); never a member twice, nor one whose earlier step
--- the roster has not shown yet (the game counts every line from the old rank: one step per member per press).
--- Returns the items and their lines.
function BulkActions:_Batch(first, firstLine)
    local items, lines = { first }, { firstLine }
    local q = self:Queue()
    local C = GuildOS.Compat
    -- Several a press only for the Bulk panel's confirmed queue (ADR-0066): a popup's or a screen's is one member.
    if not (q and q.explicit and C.SecureGuildBatch()) then return items, lines end
    local max = C.MACRO_TEXT_MAX or 255
    local taken = { [first.fullName] = true }
    for _, it in ipairs(q.items) do
        if it.status == "sent" and it.fullName then taken[it.fullName] = true end
    end
    local len, cache = #firstLine, {}
    local start
    for i, it in ipairs(q.items) do
        if it == first then start = i break end
    end
    for i = (start or q.pos) + 1, #q.items do
        local it = q.items[i]
        if it.status == "pending" and not taken[it.fullName] then
            local line = C.GuildRankCommand(q.action, it.fullName)
            if not line then
                it.status, it.why = "skipped", "name"
            elseif len + 1 + #line > max then
                break
            elseif self:_Check(it, q, cache) then
                items[#items + 1], lines[#lines + 1] = it, line
                len = len + 1 + #line
                taken[it.fullName] = true
            end
        end
    end
    return items, lines
end

--- Counts of the queue's items by status: { pending, sent, unconfirmed, done, skipped, total }.
function BulkActions:Counts()
    local c = { pending = 0, sent = 0, unconfirmed = 0, done = 0, skipped = 0, total = 0 }
    local q = self:Queue()
    for _, item in ipairs(q and q.items or {}) do
        c[item.status] = (c[item.status] or 0) + 1
        c.total = c.total + 1
    end
    return c
end

function BulkActions:ActionText(action)
    if action == "promote" then return L["Promote"] end
    if action == "demote" then return L["Demote"] end
    return L["Remove"]
end

--- The member the officer acts on now: the one in the copy box while it waits for the roster, else Current's.
function BulkActions:Focus()
    local s = state()
    if s.boxOn and s.box and s.box.status == "sent" then return s.box end
    return self:Current()
end

--- Where the queue is: the step the focused member is (counting every member handled so far), and the total.
function BulkActions:Progress()
    local c = self:Counts()
    local n = c.done + c.sent + c.skipped + c.unconfirmed
    local f = self:Focus()
    if f and f.status == "pending" then n = n + 1 end
    return n, c.total
end

--- What the Next button says: the action and the member it is for, or why there is nothing to click.
function BulkActions:NextLabel()
    local q = self:Queue()
    if not q then return L["Next"] end
    local item = self:Focus()
    if not item then return L["Done"] end
    return self:ActionText(q.action) .. " " .. item.name
end

-- Whether the line goes to the copy box for the officer to type instead of the button running it (ADR-0046).
function BulkActions:Typed()
    local q = self:Queue()
    return state().typed == true or not GuildOS.Compat.SecureGuildMacro(q and q.action or nil)
end

local function finishLine()
    local c = BulkActions:Counts()
    GuildOS:Print(string.format(L["Bulk actions done: %d done, %d waiting for the roster, %d skipped."],
        c.done, c.sent, c.skipped))
    if c.unconfirmed > 0 then
        GuildOS:Print(string.format(L["%d not confirmed: check them in the guild roster."], c.unconfirmed))
    end
end

-- The line for the current member, after the checks every click makes; nil (and why, printed) otherwise.
function BulkActions:_Line()
    local q = self:Queue()
    if not q then
        GuildOS:Print(L["No bulk action is running. Set one up in Leadership > Bulk actions."])
        return nil
    end
    if GuildOS.Compat.InCombat() then GuildOS:Print(L["Not during combat."]) return nil end
    if not self:Allowed(q.action) then
        GuildOS:Print(L["Your guild rank may not do this."])
        return nil
    end
    local item = self:Current()
    if not item then finishLine() return nil end
    local line = GuildOS.Compat.GuildRankCommand(q.action, item.fullName)
    if not line then
        item.status, item.why = "skipped", "name"
        q.pos = q.pos + 1
        self:Refresh()
        return nil
    end
    return line, item
end

--- The secure button's PreClick: the line this click runs, or nil (the button then runs nothing). Only on the click
--- event the button acts on (Compat.SecureClickActs). Where the click cannot run it, prints it to type instead.
function BulkActions:Arm(down)
    if not GuildOS.Compat.SecureClickActs(down) then return nil end
    local s = state()
    s.armed, s.blocked = nil, nil
    if self:Typed() then return self:_TypedNext() end
    local line, item = self:_Line()
    if not line then return nil end
    -- This press's members (one, or as many as fit where the client takes several: _Batch), from now until
    -- PostClick: a block the game raises while it runs the lines is about them.
    local items, lines = self:_Batch(item, line)
    s.armed, s.armedLine = items, lines
    return table.concat(lines, "\n")
end

-- Where the click cannot run the line: the copy box shows it (ADR-0046). Never a macro line.
function BulkActions:_TypedNext()
    self:OpenBox()
    return nil
end

--- The secure button's PostClick: the click ran the armed lines, unless the game blocked them while they ran. Then
--- no member of the press was sent: they stay next, and the copy box shows the first one's line to type (ADR-0046).
function BulkActions:AfterClick(down)
    if not GuildOS.Compat.SecureClickActs(down) then return end
    local s = state()
    local items, lines, blocked = s.armed, s.armedLine, s.blocked
    s.armed, s.armedLine, s.blocked = nil, nil, nil
    if not items then return end
    if blocked then
        -- Still next, never sent: typed mode is on now, and the copy box shows this member's line (ADR-0046).
        self:Refresh()
        self:OpenBox()
        return
    end
    self:_Sent(items, lines)
end

--- `/gos bulk next`. A typed command is the addon's code, which may not run the game's protected command: it says who
--- is next and how to act (where the line is typed anyway, it is the click's twin).
function BulkActions:CommandNext()
    if self:Typed() then return self:_TypedNext() end
    local line, item = self:_Line()
    if not line then return nil end
    GuildOS:Print(string.format(L["Next: %s (%s). Click Next in Leadership > Bulk actions, or a macro with %s."],
        item.name, item.rankName or "?", GuildOS.Compat.ClickMacro(self.BUTTON)))
    return nil
end

--- Skip the current member (the copy box's, while it shows one: the box then goes on to the next).
function BulkActions:Skip()
    local q = self:Queue()
    local s = state()
    if q and s.boxOn and s.box and (s.box.status == "sent" or s.box.status == "unconfirmed") then
        s.box.status, s.box.why = "skipped", "you"
        s.box, s.boxLine = nil, nil
        self:Refresh()
        self:_ShowBox()
        return true
    end
    local item = self:Current()
    if not (q and item) then return false end
    item.status, item.why = "skipped", "you"
    q.pos = q.pos + 1
    self:Refresh()
    if s.boxOn then self:_ShowBox() end
    return true
end

--- Put every member the roster never showed changed ("unconfirmed") back in the queue, next (audit M13). In the copy
--- box a member is marked sent as soon as their line shows, typed or not; one the officer never typed, or whose
--- line the game refused, would otherwise stay out for good. Checked again before their click like any other.
--- Returns how many went back.
function BulkActions:RetryUnconfirmed()
    local q = self:Queue()
    if not q then return 0 end
    local n, first = 0, nil
    for i, item in ipairs(q.items) do
        if item.status == "unconfirmed" then
            item.status, item.why, item.sentAt, item.sentClock = "pending", nil, nil, nil
            n = n + 1
            first = first or i
        end
    end
    if first and first < q.pos then q.pos = first end
    if n > 0 then
        self:Refresh()
        -- Where the line is typed, the copy box takes the first of them now (ADR-0046).
        if self:Typed() and not (state().boxOn and self:Focus()) then self:OpenBox() end
    end
    return n
end

--- The game's lines that undo a press of `action` on `items` (a promotion's /gdemote, a demotion's /gpromote, one
--- each), or nil: a removal has no line that undoes it.
function BulkActions.UndoLines(action, items)
    local back = (action == "promote" and "demote") or (action == "demote" and "promote") or nil
    if not back then return nil end
    local out = {}
    for _, it in ipairs(items or {}) do
        local line = it.fullName and GuildOS.Compat.GuildRankCommand(back, it.fullName)
        if line then out[#out + 1] = line end
    end
    return #out > 0 and out or nil
end

-- Mark sent the member `items` (one item, or a press's list) whose `lines` (one line, or the list) went.
function BulkActions:_Sent(items, lines)
    if items.fullName then items = { items } end
    if type(lines) ~= "table" then lines = { lines } end
    local q = self:Queue()
    local now, clock = GetServerTime(), GetTime()
    for _, item in ipairs(items) do item.status, item.sentAt, item.sentClock = "sent", now, clock end
    if q and items[1] then
        for i, it in ipairs(q.items) do if it == items[1] then q.pos = i + 1 break end end
    end
    local nextItem = self:Current()
    if not self:Typed() then
        local said = #lines > 0 and table.concat(lines, ", ") or "?"
        GuildOS:Print(nextItem and string.format(L["Sent %s. Next: %s."], said, nextItem.name)
            or string.format(L["Sent %s. That was the last one."], said))
        -- The lines that undo this press, for the officer to type (ADR-0066): a promotion's demotion and back.
        local undo = q and self.UndoLines(q.action, items)
        if undo then GuildOS:Print(string.format(L["To undo this press, type: %s"], table.concat(undo, ", "))) end
    end
    -- Timers only ask and look: the roster again, then whether it showed the change. Never another action.
    GuildOS.Compat.After(ROSTER_ASK_DELAY, function() GuildOS.Compat.GuildRoster() end)
    GuildOS.Compat.After(UNCONFIRMED_AFTER, function() GuildOS:SafeCall(BulkActions.Confirm, BulkActions) end)
    self:Refresh()
end

----------------------------------------------------------------------
-- What the roster then shows
----------------------------------------------------------------------
-- Whether the Roster Log already holds this change, from the game's own guild message (RosterLog's detection).
local function alreadyLogged(act, item)
    local RL = GuildOS.RosterLog
    local events = GuildOS.db and GuildOS.db.rosterLog and GuildOS.db.rosterLog.events or {}
    local target = RL and RL:_NormShort(item.fullName) or short(item.fullName)
    for i = #events, 1, -1 do
        local e = events[i]
        if (e.timestamp or 0) < (item.sentAt or 0) - LOGGED_SLACK then break end
        if e.action == act and e.target == target then return true end
    end
    return false
end

--- Put a change the roster confirmed in the Roster Log, unless the game's own guild message already did: `action`
--- ("promote", "demote", "remove"), `item` ({ fullName, sentAt }: when it was clicked), `rank` the 0-based rank the
--- roster shows now (nil for a removal). Bulk actions' queue and the Officers' Room's one-click row buttons log the
--- same way through this (ADR-0068).
function BulkActions:LogConfirmed(action, item, rank)
    local act = LOG_ACTION[action]
    if not (act and GuildOS.RosterLog and item and item.fullName) or alreadyLogged(act, item) then return false end
    local detail = rank and GuildOS.GuildManager and GuildOS.GuildManager:GetRankName(rank) or nil
    GuildOS.RosterLog:Record(act, item.fullName, GuildOS.Compat.PlayerName(), detail)
    return true
end

--- On a roster update: each clicked member whose rank moved the asked way (or who is gone, for a removal) is done,
--- and goes to the Roster Log unless the game's own guild message already put it there.
function BulkActions:Confirm()
    local q = self:Queue()
    if not q then return end
    local changed = false
    local now = GetTime()
    local s = state()
    for _, item in ipairs(q.items) do
        if item.status == "sent" or item.status == "unconfirmed" then
            local idx, rank = live(item)
            local done = (q.action == "remove" and not idx)
                or (idx and q.action == "promote" and rank and rank < item.rankIndex)
                or (idx and q.action == "demote" and rank and rank > item.rankIndex)
            if done then
                item.status, changed = "done", true
                self:LogConfirmed(q.action, item, rank)
                -- A member this officer removed: their alts still in the guild are asked about once the queue is
                -- through (#426). Only asked: nothing is removed or banned without the officer's click.
                if q.action == "remove" and GuildOS.AltDeparture then
                    GuildOS:SafeCall(GuildOS.AltDeparture.OnRemoved, GuildOS.AltDeparture, item.key)
                end
                -- One step on and still short of the queue's rank (a group's alt, #424; the rules' target, #732): queued
                -- again for the next step.
                if q.target and idx and self.Toward(rank, q.action, q.target) then
                    local again = {}
                    for f, v in pairs(item) do again[f] = v end
                    again.status, again.why, again.sentAt, again.sentClock = "pending", nil, nil, nil
                    again.step = true
                    again.rankIndex = rank
                    again.rankName = GuildOS.GuildManager and GuildOS.GuildManager:GetRankName(rank) or item.rankName
                    q.items[#q.items + 1] = again
                end
            elseif item.status == "sent" and now - (item.sentClock or now) >= UNCONFIRMED_AFTER
                and not (s.boxOn and item == s.box) then
                -- The copy box's member waits as long as the officer takes to type the line.
                item.status, changed = "unconfirmed", true
            end
        end
    end
    if changed then self:Refresh() end
    -- The roster showed the copy box's member changed: on to the next one, by itself (ADR-0046).
    if s.boxOn and s.box and s.box.status ~= "sent" then
        s.box, s.boxLine = nil, nil
        self:_ShowBox()
    end
end

-- A guild rank function's name, as a blocked-action event names it ("GuildPromote", "C_GuildInfo.Demote", ...).
local function rankFunction(fn)
    return type(fn) == "string" and (fn:find("Promote") or fn:find("Demote") or fn:find("Uninvite")
        or fn:find("Remove")) ~= nil
end

--- A blocked-action event. It counts only while a click of Next runs its line (between PreClick and PostClick: the
--- game raises it there), only for GuildOS (ADDON_*: arg1 is the addon) and only for a rank function. Then that
--- click's member is not marked sent by a click that did nothing, and from now on the line goes to the copy box.
--- A member already sent is never put back.
function BulkActions:OnBlocked(event, arg1, arg2)
    local s = state()
    if not s.armed then return end
    local fn = arg1
    if event:find("^ADDON_") then
        if arg1 ~= "GuildOS" then return end
        fn = arg2
    end
    if not rankFunction(fn) then return end
    s.blocked, s.typed = true, true
end

function BulkActions:Refresh()
    if self.hotkeyUI then GuildOS:SafeCall(self.hotkeyUI) end -- the key for Next: bound while a queue waits
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
    if self.presetsUI then GuildOS:SafeCall(self.presetsUI) end   -- a preset's queue run on the Presets screen
    if self.marksUI then GuildOS:SafeCall(self.marksUI) end   -- the marks on the game's guild panel, when on
    -- Members removed while a queue ran are asked about once it is through, skipped or stopped (#426).
    local AD = GuildOS.AltDeparture
    if AD and AD.HasPending and AD:HasPending() then GuildOS:SafeCall(AD.Flush, AD) end
end

--- `/gos bulk [next | skip | retry | stop]`.
function BulkActions:Command(rest)
    rest = strtrim(rest or ""):lower()
    if rest == "" then
        GuildOS.UI:OpenWindow("management", "bulk")
    elseif rest == "next" then
        self:CommandNext()
    elseif rest == "retry" then
        if self:RetryUnconfirmed() == 0 then GuildOS:Print(L["No member is waiting to be retried."]) end
    elseif rest == "skip" then
        if not self:Skip() then GuildOS:Print(L["No bulk action is running. Set one up in Leadership > Bulk actions."]) end
    elseif rest == "stop" then
        self:Stop()
        GuildOS:Print(L["Bulk action stopped."])
    else
        GuildOS:Print(L["Usage: /gos bulk [next | skip | retry | stop]"])
    end
end

----------------------------------------------------------------------
-- The copy box (after a blocked click, or where Compat.SecureGuildMacro is
-- false; ADR-0046). The game takes the rank line there only typed by the officer. The box
-- (UI/BulkCopyBox.lua) shows one member's line at a time, selected to copy;
-- the officer sends it himself (Ctrl+C, Enter, Ctrl+V, Enter). The addon
-- never sends it and never writes it into the chat box (that taints the
-- chat box: ADDON_ACTION_FORBIDDEN, measured on Forever). When the roster
-- shows the change (Confirm), the box goes on to the next member by itself.
----------------------------------------------------------------------
-- The UI's draw call, guarded: `step` (BoxStep's) or nil to hide.
function BulkActions:_BoxUI(step)
    if self.boxUI then GuildOS:SafeCall(self.boxUI, step) end
end

-- The member the box is on, and their line: the one it shows while the roster has not shown the change, else the
-- next member Current gives, marked sent as the box shows it (the officer copies it from there). A name no line can
-- carry is skipped on the way. nil when the queue is through.
function BulkActions:_BoxPick()
    local s, q = state(), self:Queue()
    if not q then
        s.box, s.boxLine = nil, nil
        return nil
    end
    local b = s.box
    if b and s.boxQueue == q and (b.status == "sent" or b.status == "unconfirmed") then
        -- Hidden by hand and opened again: still this member's line, waiting again.
        if b.status == "unconfirmed" then b.status, b.sentClock = "sent", GetTime() end
        return b, s.boxLine
    end
    s.box, s.boxLine = nil, nil
    while true do
        local item = self:Current()
        if not item then return nil end
        local line = GuildOS.Compat.GuildRankCommand(q.action, item.fullName)
        if line then
            s.box, s.boxLine, s.boxQueue = item, line, q
            self:_Sent(item, line)
            return item, line
        end
        item.status, item.why = "skipped", "name"
        q.pos = q.pos + 1
    end
end

--- What the copy box shows, or nil when the queue is through: { item, line, action, actionText, pos, total }.
function BulkActions:BoxStep()
    local q = self:Queue()
    if not q then return nil end
    local item, line = self:_BoxPick()
    if not item then return nil end
    local pos, total = self:Progress()
    return { item = item, line = line, action = q.action, actionText = self:ActionText(q.action),
             pos = pos, total = total }
end

-- Draw the box on its member; with none left, hide it and say once what was done (the one chat line of the run).
function BulkActions:_ShowBox()
    local s = state()
    if not s.boxOn or s.boxBusy then return nil end
    s.boxBusy = true
    local ok, step = pcall(self.BoxStep, self)
    s.boxBusy = nil
    if not ok then step = nil end
    if not step then
        s.boxOn = nil
        self:_BoxUI(nil)
        if self:Queue() then finishLine() end
        self:Refresh()
        return nil
    end
    self:_BoxUI(step)
    return step
end

--- Open the copy box on the queue's current member (Next where the line is typed, `/gos bulk next`, a queue started
--- there, a blocked click). Returns BoxStep's step, or nil (and why, printed).
function BulkActions:OpenBox()
    local q = self:Queue()
    if not q then
        GuildOS:Print(L["No bulk action is running. Set one up in Leadership > Bulk actions."])
        return nil
    end
    if not self:Allowed(q.action) then
        GuildOS:Print(L["Your guild rank may not do this."])
        return nil
    end
    state().boxOn = true
    return self:_ShowBox()
end

--- The box closed by hand: its member stays as they are (sent, waiting for the roster); Next opens it again on them.
function BulkActions:HideBox()
    local s = state()
    if not s.boxOn then return end
    s.boxOn = nil
    self:_BoxUI(nil)
    self:Refresh()
end

--- Whether the copy box is open.
function BulkActions:BoxOpen()
    return state().boxOn == true
end

--- The box's Stop: the one summary of the run, then the queue dropped.
function BulkActions:StopBox()
    if self:Queue() then finishLine() end
    self:Stop()
end

----------------------------------------------------------------------
-- Marks on the game's own guild panel (opt-in; UI/BulkGuildMarks.lua, ADR-0046)
----------------------------------------------------------------------
--- What the mark beside a queued member says: "next" (the one to act on now), "pending", "sent" (waiting for the
--- roster), "done", or nil for no mark (skipped, or not confirmed: the Members list says why). Pure.
function BulkActions.MarkKind(item, focus)
    if not item then return nil end
    if item == focus then return "next" end
    local st = item.status
    if st == "pending" or st == "sent" or st == "done" then return st end
    return nil
end

--- The marks of the running queue by the roster's whole name: { [fullName] = kind }, empty without a queue.
function BulkActions:Marks()
    local out = {}
    local q = self:Queue()
    if not q then return out, nil end
    local focus = self:Focus()
    for _, item in ipairs(q.items) do
        local kind = self.MarkKind(item, focus)
        -- A member queued twice (a group's alt taken a step at a time) shows its latest step.
        if kind and item.fullName then out[item.fullName] = kind end
    end
    return out, q.action
end

--- The roster's whole names by short name, for a row that shows only the name: { [short] = fullName }. Pure.
function BulkActions.ByShort(marks)
    local out = {}
    for full in pairs(marks or {}) do out[short(full)] = full end
    return out
end

--- The mark of one row of the game's guild panel: by the roster index the row carries (`guildIndex`, through
--- `indexName`, the roster's whole names by index), else by the name it shows. Returns the kind, or nil. Pure.
function BulkActions.RowMark(marks, byShort, indexName, guildIndex, text)
    local full = guildIndex and indexName and indexName[guildIndex]
    if full then return marks[full] end
    if type(text) ~= "string" or text == "" then return nil end
    if marks[text] then return marks[text] end
    local f = byShort and byShort[short(text)]
    return f and marks[f] or nil
end

--- Whether the marks on the game's guild panel are on (the Bulk actions panel's opt-in).
function BulkActions:GuildMarksOn()
    return GuildOS:GetSetting("bulkGuildMarks") == true
end

function BulkActions:SetGuildMarks(on)
    GuildOS:SetSetting("bulkGuildMarks", on and true or false)
    self:Refresh()
end


----------------------------------------------------------------------
-- The key for Next (an override binding while a queue waits; UI/BulkPanel.lua binds it)
----------------------------------------------------------------------
BulkActions.HOTKEYS = { "F6", "F7", "F8", "F9", "F10", "F11", "F12" }
BulkActions.HOTKEY_OFF = "OFF"
local HOTKEY_DEFAULT = "F8"

--- The key the Bulk actions panel chose for Next: one of HOTKEYS, or HOTKEY_OFF. F8 until chosen.
function BulkActions:HotkeySetting()
    local v = GuildOS:GetSetting("bulkHotkey")
    if v == self.HOTKEY_OFF then return v end
    for _, k in ipairs(self.HOTKEYS) do if k == v then return v end end
    return HOTKEY_DEFAULT
end

function BulkActions:SetHotkey(key)
    GuildOS:SetSetting("bulkHotkey", key)
    self:Refresh()
end

--- The key to bind to Next now, or nil: while the Bulk panel's confirmed queue (`explicit`, never a popup's or a
--- screen's: ADR-0066) has a member waiting for a press, where the button runs the line (never for the copy box),
--- out of combat, and unless the officer turned the key off. Pure of side effects.
function BulkActions:HotkeyWanted()
    local key = self:HotkeySetting()
    if key == self.HOTKEY_OFF then return nil end
    local q = self:Queue()
    if not (q and q.explicit) or self:Typed() or GuildOS.Compat.InCombat() then return nil end
    if self:Counts().pending == 0 then return nil end
    return key
end
