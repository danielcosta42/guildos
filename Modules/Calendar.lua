----------------------------------------------------------------------
-- Guild OS - Calendar / Signups
-- Officers create events; members RSVP (Yes/Tentative/No) with their role.
-- Synced via SyncService (domain "event"): create/update/cancel are officer
-- actions, rsvp is a member action recorded per player on every client. This is
-- the "Plan A" synced addon board — it does NOT depend on C_Calendar (which is
-- unreliable on the Anniversary client).
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local Calendar = {}
GuildOS.Calendar = Calendar
local L = GuildOS.L

Calendar.STATUS = { YES = "yes", TENTATIVE = "tentative", NO = "no" }
Calendar.ROLES  = { "TANK", "HEALER", "DPS" }

-- The sizes an event of a kind offers (issue #283): a dungeon is a party of five, every other kind the
-- game's raid sizes.
function Calendar.SizesFor(kind, raidSizes)
    if kind == "DUNGEON" then return { 5 } end
    return raidSizes
end

-- The same character, whether or not a realm is written: on retail the whole key, as IsOfficerByName.
local function sameName(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if GuildOS.Client and GuildOS.Client.isRetail and GuildOS.KeyOfRosterName then
        return GuildOS:KeyOfRosterName(a) == GuildOS:KeyOfRosterName(b)
    end
    return (a:match("^([^-]+)") or a) == (b:match("^([^-]+)") or b)
end

-- Whether a write from `sender` may touch an event (issue #283): an officer any; a creator who is not
-- one only an event under their own name, never a raid from the site. `existing` is the stored event
-- (nil for a new one), `incoming` what the write carries.
function Calendar.MayWriteRemote(existing, incoming, sender, officer)
    if officer then return true end
    -- Each one on its own: ipairs over { existing, incoming } stops at a nil existing, and a new event
    -- under somebody else's name went through unread.
    local function theirs(e)
        if type(e) ~= "table" then return true end
        if type(e.id) == "string" and e.id:sub(1, 4) == "web:" then return false end
        return sameName(e.author, sender)
    end
    return (existing ~= nil or incoming ~= nil) and theirs(existing) and theirs(incoming)
end

-- Whether this client may change or delete an event: an officer any, a creator their own (issue #283).
function Calendar:MayManage(e)
    if GuildOS:IsOfficer() then return true end
    return type(e) == "table" and not self:IsWebEvent(e) and GuildOS:MayCreateEvents()
        and sameName(e.author, GuildOS.Compat.PlayerName())
end

-- Event categories. Order drives the picker; RAID is the default so legacy
-- events (created before kinds existed) read back as raids.
Calendar.KINDS = { "RAID", "DUNGEON", "PVP", "FARM", "SOCIAL", "OTHER" }
Calendar.DEFAULT_KIND = "RAID"

local KIND_SET = {}
for _, k in ipairs(Calendar.KINDS) do KIND_SET[k] = true end
local function normalizeKind(k) return (k and KIND_SET[k]) and k or Calendar.DEFAULT_KIND end

-- Localized display label for a category token.
function Calendar:KindLabel(k)
    k = normalizeKind(k)
    local map = {
        RAID = L["Raid"], DUNGEON = L["Dungeon"], PVP = L["PvP"],
        FARM = L["Farm"], SOCIAL = L["Social"], OTHER = L["Other"],
    }
    return map[k] or k
end

----------------------------------------------------------------------
-- The kinds a creator who is not an officer may create (issue #308)
----------------------------------------------------------------------
-- The guild's, as the ranks that create events are: an officer's choice, stamped and published on
-- guildcfg (`eventkinds`, newest wins, two in one second settle on the fewer kinds) and re-sent with
-- the ranks. Unset, every kind, as before #308; an officer always creates every kind. Held when an
-- event is created or changed here and again when one arrives (OnSync). The payload carries no `max`:
-- a client before this reads an unknown guildcfg action as the officer threshold, and one with no
-- `max` it ignores, so it goes on taking every kind from a member, as it always did.
local KINDS_FUTURE_SLACK = 300   -- seconds a stamp may run ahead of this client's clock, as the ranks'

-- Known kinds only, once each, in KINDS order; nil when `list` is no list.
function Calendar.CleanKinds(list)
    if type(list) ~= "table" then return nil end
    local want = {}
    for _, k in pairs(list) do
        if type(k) == "string" and KIND_SET[k] then want[k] = true end
    end
    local out = {}
    for _, k in ipairs(Calendar.KINDS) do
        if want[k] then out[#out + 1] = k end
    end
    return out
end

local function settings() return GuildOS.db and GuildOS.db.settings end

-- The kinds open to members, as a set; nil when the guild never chose (every kind).
function Calendar:MemberKinds()
    local s = settings()
    local list = s and Calendar.CleanKinds(s.eventKinds)
    if not list then return nil end
    local set = {}
    for _, k in ipairs(list) do set[k] = true end
    return set
end

function Calendar:KindOpenToMembers(kind)
    local set = self:MemberKinds()
    return set == nil or set[normalizeKind(kind)] == true
end

-- Whether this client creates an event of `kind`: an officer every kind, a rank that creates events
-- only a kind open to members.
function Calendar:MayCreateKind(kind)
    if GuildOS:IsOfficer() then return true end
    return GuildOS:MayCreateEvents() and self:KindOpenToMembers(kind)
end

-- Whether the editor tells an officer to open a raid on guildos.me to share it with the alliance (#541). The
-- calendar shares nothing with one (specs/salao/audit.md B29): alliance raids are the site's, reaching the allies
-- through GOSALLY1 under the leader's `raids` switch. So: a raid, an officer, an alliance in force that sends raids.
function Calendar.AllyShareHintFor(kind, officer, link)
    if kind ~= "RAID" or not officer or type(link) ~= "table" then return false end
    if type(link.Active) ~= "function" or type(link.Shares) ~= "function" then return false end
    return link:Active() == true and link:Shares("raids", "send") == true
end

function Calendar:ShowsAllyShareHint(kind)
    return Calendar.AllyShareHintFor(kind, GuildOS:IsOfficer(), GuildOS.AllianceLink)
end

-- The kinds this client creates, in KINDS order: the editor's pills.
function Calendar:CreatableKinds()
    local out = {}
    for _, k in ipairs(self.KINDS) do
        if self:MayCreateKind(k) then out[#out + 1] = k end
    end
    return out
end

-- Only an officer changes it; the stamp only moves forward. Whether it was taken.
function Calendar:SetMemberKinds(list)
    if not GuildOS:IsOfficer() then return false end
    local kinds = Calendar.CleanKinds(list)
    local s = settings()
    if not (kinds and s) then return false end
    s.eventKinds = kinds
    s.eventKindsAt = math.max(GetServerTime(), (s.eventKindsAt or 0) + 1)
    self:PublishMemberKinds()
    return true
end

-- To the guild when it changes, and on the officers' regular sync and their answer to a request. Only
-- a choice somebody made: a guild that never chose sends nothing.
function Calendar:PublishMemberKinds()
    local s = settings()
    local kinds = s and s.eventKindsAt and Calendar.CleanKinds(s.eventKinds)
    if not (kinds and GuildOS.SyncService and GuildOS:IsOfficer()) then return end
    GuildOS.SyncService:Publish("guildcfg", "eventkinds", { kinds = kinds }, { rev = s.eventKindsAt })
end

-- From an officer over GUILD (SyncService checked both). Two changes in the same second settle on the
-- fewer kinds, then on the list that, written in KINDS order and joined by commas, sorts first as text
-- ("DUNGEON" before "RAID"): the same answer on every client whatever the order.
function Calendar:OnMemberKindsSync(env)
    local data = type(env) == "table" and env.data
    local s = settings()
    if type(data) ~= "table" or not s then return end
    local kinds = Calendar.CleanKinds(data.kinds)
    local at = tonumber(env.rev)
    -- `at > 0` also turns away NaN, which compares false to everything.
    if not (kinds and at and at > 0 and at < math.huge) then return end
    at = math.min(at, GetServerTime() + KINDS_FUTURE_SLACK)
    local held, heldKinds = s.eventKindsAt, Calendar.CleanKinds(s.eventKinds)
    if held and at < held then return end
    if held and at == held and heldKinds then
        if #kinds > #heldKinds then return end
        if #kinds == #heldKinds and table.concat(kinds, ",") >= table.concat(heldKinds, ",") then return end
    end
    s.eventKinds, s.eventKindsAt = kinds, at
    self:Refresh()
end

-- The dungeons the editor offers for a Dungeon event (issue #308), as guildos.me offers them to book
-- (#491): the game's own that have a boss to clear, by name, then the classic ones guilds book most.
-- Names only: a pick becomes the title, and "Other" leaves the title to be typed. Empty where the game
-- has no catalogue (Anniversary, retail), where the title is typed as before.
function Calendar:DungeonChoices()
    local cat = GuildOS.ForeverDungeons
    if not cat then return {} end
    local out = {}
    for _, d in pairs(cat.byInstance or {}) do
        -- The classic ones are offered by `classic`, in the order guilds book them.
        if not d.classic and type(d.name) == "string" and type(d.bosses) == "table" and #d.bosses > 0 then out[#out + 1] = d.name end
    end
    table.sort(out)
    for _, name in ipairs(cat.classic or {}) do out[#out + 1] = name end
    return out
end

function Calendar:Initialize()
    GuildOS.db.calendar = GuildOS.db.calendar or { events = {} }
    GuildOS.db.calendar.events = GuildOS.db.calendar.events or {}
    GuildOS.db.calendar.deleted = GuildOS.db.calendar.deleted or {}
    self:PruneTombstones()
    if GuildOS.SyncService then
        GuildOS.SyncService:On("event", function(env, sender) Calendar:OnSync(env, sender) end)
    end
    -- Repeating events (#267): an officer's client fills the next weeks in from OFFICER_START
    -- (Core/Core.lua), which waits for the rank as long as it takes.
    -- Catch-up: once the guild's roster is read, this client asks for the upcoming events (AskUpcoming).
    if CreateFrame and GuildOS.Compat.HasTimer() then
        local f = CreateFrame("Frame")
        GuildOS.Compat.RegisterEvent(f, "GUILD_ROSTER_UPDATE")
        f:SetScript("OnEvent", function()
            if Calendar._askArmed then return end
            Calendar._askArmed = true
            GuildOS.Compat.After(Calendar.ASK_DELAY + math.random() * Calendar.ASK_JITTER,
                function() GuildOS:SafeCall(Calendar.AskUpcoming, Calendar) end)
        end)
    end
end

function Calendar:GetEvents() return GuildOS.db.calendar.events end

-- Deletion tombstones: a small id->timestamp set so a hard delete cannot be
-- undone by a straggling create/update for the same event still in flight on
-- the guild channel, and so old events truly disappear instead of lingering
-- forever as canceled records. Pruned after TOMBSTONE_TTL.
local TOMBSTONE_TTL = 30 * 86400
local YEARLY_DAYS = 733   -- how far ahead a yearly series is filled in (#358)
function Calendar:Tombstones() return GuildOS.db.calendar.deleted end
function Calendar:IsDeleted(id) return self:Tombstones()[id] ~= nil end

-- Series ended (#267): series id -> when. Kept far longer than a tombstone, since a series can be
-- ended weeks before a stale officer's client tries to fill it in again.
local ENDED_TTL = 365 * 86400
function Calendar:EndedSeries()
    GuildOS.db.calendar.ended = GuildOS.db.calendar.ended or {}
    return GuildOS.db.calendar.ended
end
function Calendar:IsSeriesEnded(sid) return sid ~= nil and self:EndedSeries()[sid] ~= nil end

function Calendar:PruneTombstones()
    local now = GetServerTime()
    for id, ts in pairs(self:Tombstones()) do
        -- A series date deleted ahead of time stays deleted until its day has passed: a yearly date
        -- is filled in up to a year ahead, far past TOMBSTONE_TTL (#358).
        -- Only a real date, no further ahead than a series is ever filled in.
        local y, m, d = tostring(id):match(":(%d%d%d%d)(%d%d)(%d%d)$")
        y, m, d = tonumber(y), tonumber(m), tonumber(d)
        local dayOf = y and m >= 1 and m <= 12 and d >= 1 and d <= 31
            and time({ year = y, month = m, day = d, hour = 23, min = 59 })
        local ahead = dayOf and dayOf > now and dayOf <= now + YEARLY_DAYS * 86400
        if (ts or 0) < now - TOMBSTONE_TTL and not ahead then self:Tombstones()[id] = nil end
    end
    for sid, ts in pairs(self:EndedSeries()) do
        if (ts or 0) < now - ENDED_TTL then self:EndedSeries()[sid] = nil end
    end
end

local function newId()
    return string.format("%X%04X", GetServerTime(), math.random(0, 0xFFFF))
end

local function uptime() return (GetTime and GetTime()) or 0 end

local function keyOf(name)
    name = GuildOS:SenderName(name)   -- Forever's sender "Ana-Costa" is "Ana Costa" (#482); elsewhere as given
    local short = (name or ""):match("^([^-]+)") or name
    -- Retail: the sender's own realm, or two connected-realm namesakes are one person (ADR-0026).
    local realm = GuildOS.Client.isRetail and (name or ""):match("^[^-]+%-(.+)$") or GetRealmName()
    return GuildOS:GetPlayerKey(short, realm)
end

----------------------------------------------------------------------
-- Queries
----------------------------------------------------------------------
-- Upcoming events (not canceled; drops those >3h past), soonest first.
function Calendar:GetUpcoming(includePast)
    local nowT = GetServerTime()
    local list = {}
    for _, e in pairs(self:GetEvents()) do
        if not e.canceled and (includePast or (e.when or 0) > nowT - 3 * 3600) then
            list[#list + 1] = e
        end
    end
    table.sort(list, function(a, b) return (a.when or 0) < (b.when or 0) end)
    return list
end

function Calendar:NextEvent()
    return self:GetUpcoming(false)[1]
end

-- Signup rollup for one event: status counts + role/class tallies over YES.
function Calendar:GetComposition(e)
    local comp = { yes = 0, tentative = 0, no = 0, roles = { TANK = 0, HEALER = 0, DPS = 0 }, classes = {} }
    -- A raid planned on the site counts the site's answers: nobody signs up for it in the game (#146).
    -- An allied seat is still approved in the game, and counts with them.
    -- One of the site's events that is not a raid (#652): the site's counts, with nobody's name or role.
    if self:IsSiteEvent(e) then
        comp.yes, comp.tentative = e.site.going or 0, e.site.maybe or 0
        return comp
    end
    local answers
    if self:IsWebEvent(e) then
        answers = self:WebAnswers(e)   -- one answer per person, the site's first
    else
        answers = self:Answers(e)   -- one answer per person, whichever way their key was spelled
    end
    for _, r in pairs(answers) do
        comp[r.status] = (comp[r.status] or 0) + 1
        if r.status == "yes" then
            if r.role then comp.roles[r.role] = (comp.roles[r.role] or 0) + 1 end
            if r.class then comp.classes[r.class] = (comp.classes[r.class] or 0) + 1 end
        end
    end
    return comp
end

-- Digest line when the next event is within the next 24h.
function Calendar:GetDigestLines()
    local e = self:NextEvent()
    if not e then return nil end
    local nowT = GetServerTime()
    local dt = (e.when or 0) - nowT
    if dt > 0 and dt < 24 * 3600 then
        return { string.format(L["%s soon: %s at %s"], self:KindLabel(e.kind), e.title, GuildOS:LocalDate("%a %H:%M", e.when)) }
    end
    return nil
end

----------------------------------------------------------------------
-- Mutations (officer: create/cancel · member: rsvp)
----------------------------------------------------------------------
local function newEvent(title, when, size, note, kind, shareAlliance)
    return {
        id = newId(), title = title, when = when, size = tonumber(size) or GuildOS.Client.defaultRaidSize,
        note = note or "", kind = normalizeKind(kind),
        author = GuildOS.Compat.PlayerName(), createdAt = GetServerTime(),
        canceled = false, rsvps = {},
        -- OPT IN. An event is private to the guild unless an officer says so,
        -- and a MISSING field means private, so every event that existed
        -- before this feature stays inside the guild.
        shareAlliance = shareAlliance and true or false,
    }
end

-- Stores a new event and tells the guild.
function Calendar:_Add(e)
    self:GetEvents()[e.id] = e
    if GuildOS.SyncService then
        local rev = GuildOS.SyncService:NextRevision("event", e.id)
        GuildOS.SyncService:Publish("event", "create", { event = {
            id = e.id, title = e.title, when = e.when, size = e.size,
            note = e.note, kind = e.kind, author = e.author, createdAt = e.createdAt,
            shareAlliance = e.shareAlliance, series = e.series,
        } }, { rev = rev })
    end
end

-- The rank, the kind (issue #308) and the fields every new event needs; nil, with the reason said, when
-- one is missing.
local function validNew(title, when, kind)
    if not GuildOS:MayCreateEvents() then
        GuildOS:Print(L["|cffFF4444Your rank cannot create events.|r"])
        return nil
    end
    if not Calendar:MayCreateKind(kind) then
        GuildOS:Print(L["|cffFF4444Your rank cannot create this type of event.|r"])
        return nil
    end
    title = strtrim(title or "")
    when = tonumber(when)
    if title == "" or not when then
        GuildOS:Print(L["An event needs a title and a date/time."])
        return nil
    end
    return title, when
end

function Calendar:Create(title, when, size, note, kind, shareAlliance)
    title, when = validNew(title, when, kind)
    if not title then return end
    local e = newEvent(title, when, size, note, kind, shareAlliance)
    self:_Add(e)
    self:Refresh()
    return e
end

----------------------------------------------------------------------
-- Events that repeat (#267). A series is plain events, one per date, each carrying the rule in
-- `series` = { id, rep, first, hour, min, untilT? }: a client from before this sees ordinary events,
-- every date keeps its own answers, and the id is the series' plus the date, so two officers filling
-- the same series in reach the same events. The calendar holds SERIES_DAYS ahead, and an officer's
-- client fills the rest in as days pass (TopUpSeries). A date deleted by hand leaves a tombstone, which
-- outlives the window, so it is not brought back.
----------------------------------------------------------------------
Calendar.REPEATS = { "none", "weekly", "biweekly", "daily", "everyother", "monthnth", "monthday", "yearly" }
local SERIES_DAYS = 28    -- under TOMBSTONE_TTL
local SERIES_CAP = 16     -- dates per fill, whatever the rule
local STEP_DAYS = { weekly = 7, biweekly = 14, daily = 1, everyother = 2 }
local MONTHLY = { monthnth = true, monthday = true }
-- A yearly date (#358) is a year apart: the window reaches two years and a fill makes the next two,
-- so a birthday is always on the calendar, and skipping one year (deleting that date) still leaves the
-- series a date to be found by and filled in from. A client from before this reads the rule as unknown
-- and keeps the date as an ordinary event.
local YEARLY_CAP = 2
local function knownRep(rep) return STEP_DAYS[rep] or MONTHLY[rep] or rep == "yearly" end

local function noonOf(y, m, d) return time({ year = y, month = m, day = d, hour = 12 }) end
local function daysIn(y, m) return date("*t", noonOf(y, m + 1, 0)).day end

-- What a repeat reads off its first date: the weekday, which one of the month it is, the day.
function Calendar.RepeatOf(rep, first)
    local t = date("*t", first)
    return { rep = rep, nth = math.floor((t.day - 1) / 7) + 1, wday = t.wday, day = t.day }
end

-- Pure: the dates of `rule` from `first`, within [fromT, toT], at most `cap`. On the wall clock: the
-- hour stays the hour across a summer-time change. A month without the day is skipped, never moved.
function Calendar._Occurrences(rule, first, fromT, toT, cap)
    local base = date("*t", first)
    local hour, min = rule.hour or base.hour, rule.min or base.min
    local out = {}
    local function keep(ts)
        if ts >= first and ts >= fromT and ts <= toT and #out < cap then out[#out + 1] = ts end
    end
    local step = STEP_DAYS[rule.rep]
    if step then
        -- One step early: a summer-time change can move a date an hour across fromT.
        local k = math.max(0, math.floor((fromT - first) / (step * 86400)) - 1)
        while #out < cap do
            local ts = time({ year = base.year, month = base.month, day = base.day + k * step, hour = hour, min = min })
            if ts > toT then break end
            keep(ts)
            k = k + 1
        end
    elseif MONTHLY[rule.rep] then
        local r = Calendar.RepeatOf(rule.rep, first)
        for k = 0, 600 do
            local m1 = date("*t", noonOf(base.year, base.month + k, 1))
            local day = rule.rep == "monthday" and r.day or (1 + (r.wday - m1.wday) % 7 + (r.nth - 1) * 7)
            if day <= daysIn(m1.year, m1.month) then
                local ts = time({ year = m1.year, month = m1.month, day = day, hour = hour, min = min })
                if ts > toT or #out >= cap then break end
                keep(ts)
            end
        end
    elseif rule.rep == "yearly" then
        -- The same day every year; 29 February falls on the 28th when the year has none.
        for k = 0, 200 do
            local y = base.year + k
            local day = math.min(base.day, daysIn(y, base.month))
            local ts = time({ year = y, month = base.month, day = day, hour = hour, min = min })
            if ts > toT or #out >= cap then break end
            keep(ts)
        end
    else
        keep(first)
    end
    return out
end

local function occurrenceId(sid, ts) return sid .. ":" .. date("%Y%m%d", ts) end

-- A series' rule, cleaned like anything off the guild channel, or nil.
local function cleanSeries(s)
    if type(s) ~= "table" or type(s.id) ~= "string" or not tonumber(s.first) then return nil end
    if not knownRep(s.rep) then return nil end
    local function n(v, lo, hi) v = tonumber(v); return (v and v >= lo and v <= hi) and math.floor(v) or nil end
    return { id = s.id:sub(1, 40), rep = s.rep, first = tonumber(s.first), hour = n(s.hour, 0, 23),
             min = n(s.min, 0, 59), untilT = tonumber(s.untilT) }
end

-- Creates the dates of `template`'s series from now (or its first date) to SERIES_DAYS on, the ones
-- not there yet and never deleted. Returns how many.
function Calendar:_FillSeries(template, now)
    local s = template.series
    local from = math.max(now, s.first)
    local yearly = s.rep == "yearly"
    local to = from + (yearly and YEARLY_DAYS or SERIES_DAYS) * 86400 - 1   -- four weeks, the fifth week's date not yet
    if s.untilT then to = math.min(to, s.untilT) end
    local n = 0
    for _, ts in ipairs(Calendar._Occurrences(s, s.first, from, to, yearly and YEARLY_CAP or SERIES_CAP)) do
        local id = occurrenceId(s.id, ts)
        if not self:GetEvents()[id] and not self:IsDeleted(id) then
            local e = newEvent(template.title, ts, template.size, template.note, template.kind, template.shareAlliance)
            e.id = id
            e.series = cleanSeries(s)
            self:_Add(e)
            n = n + 1
        end
    end
    return n
end

-- An officer's event that repeats: `rep` one of REPEATS. "none" is an ordinary event. Returns how
-- many dates were created, nil when nothing could be.
function Calendar:CreateSeries(title, when, size, note, kind, shareAlliance, rep)
    if not knownRep(rep) then
        return self:Create(title, when, size, note, kind, shareAlliance) and 1 or nil
    end
    title, when = validNew(title, when, kind)
    if not title then return nil end
    local t = date("*t", when)
    local template = newEvent(title, when, size, note, kind, shareAlliance)
    template.series = { id = newId(), rep = rep, first = when, hour = t.hour, min = t.min }
    local n = self:_FillSeries(template, GetServerTime())
    self:Refresh()
    return n
end

-- An officer's client fills every series in up to SERIES_DAYS ahead, from its latest date (whose
-- title, hour and the rest the new ones copy). An ended series is never filled in, and one that
-- stops at a date stops there. Only a client on the series' own clock fills it in: the hour is a wall
-- clock, and an officer in another time zone would put the dates at their own 20:00 and name them
-- after their own calendar day. A date of the series that reads its hour here proves the clock.
-- Returns how many.
function Calendar:TopUpSeries()
    if not GuildOS:IsOfficer() then return 0 end
    local latest, untilT, sameClock = {}, {}, {}
    for _, e in pairs(self:GetEvents()) do
        local s = cleanSeries(e.series)
        if s and not self:IsSeriesEnded(s.id) then
            if s.untilT then untilT[s.id] = math.min(untilT[s.id] or s.untilT, s.untilT) end
            if not latest[s.id] or (e.when or 0) > (latest[s.id].when or 0) then latest[s.id] = e end
            local t = date("*t", e.when or 0)
            if s.hour == nil or (t.hour == s.hour and t.min == (s.min or 0)) then sameClock[s.id] = true end
        end
    end
    local n = 0
    for sid, e in pairs(latest) do
        if sameClock[sid] then
            local template = { title = e.title, size = e.size, note = e.note, kind = e.kind,
                               shareAlliance = e.shareAlliance, series = cleanSeries(e.series) }
            template.series.untilT = untilT[sid]
            n = n + self:_FillSeries(template, GetServerTime())
        end
    end
    if n > 0 then self:Refresh() end
    return n
end

local function sameSeries(e, sid) return type(e.series) == "table" and e.series.id == sid end

-- An officer's edit of one date and every later one of its series: each keeps its own day and takes
-- the new hour, title and the rest. Earlier dates stay; answers survive. Not a series: Update.
function Calendar:UpdateSeries(id, title, when, size, note, kind, shareAlliance)
    local e = self:GetEvents()[id]
    if not e or type(e.series) ~= "table" or not self:MayManage(e) then
        return self:Update(id, title, when, size, note, kind, shareAlliance)
    end
    when = tonumber(when) or e.when
    local t = date("*t", when)
    local sid, from = e.series.id, e.when
    local later = {}
    for oid, o in pairs(self:GetEvents()) do
        if sameSeries(o, sid) and (o.when or 0) >= from and not o.canceled then later[#later + 1] = oid end
    end
    for _, oid in ipairs(later) do
        local o = self:GetEvents()[oid]
        local d = date("*t", o.when)
        local at = oid == id and when or time({ year = d.year, month = d.month, day = d.day, hour = t.hour, min = t.min })
        o.series.hour, o.series.min = t.hour, t.min
        self:Update(oid, title, at, size, note, kind, shareAlliance)
    end
end

-- An officer ends a series from one date on: that date and every later one go, and the series is
-- marked ended for every client, a `delete` of the series' own id (a client before this keeps it as a
-- harmless tombstone). The latest date before the end also says where it ended. Not a series: Delete.
function Calendar:EndSeries(id)
    local e = self:GetEvents()[id]
    if not e or type(e.series) ~= "table" or not self:MayManage(e) then return self:Delete(id) end
    local sid, cut = e.series.id, e.when
    local drop, last = {}, nil
    for oid, o in pairs(self:GetEvents()) do
        if sameSeries(o, sid) then
            if (o.when or 0) >= cut then
                drop[#drop + 1] = oid
            elseif not o.canceled and (not last or (o.when or 0) > (last.when or 0)) then
                last = o
            end
        end
    end
    for _, oid in ipairs(drop) do self:Delete(oid) end
    self:EndedSeries()[sid] = GetServerTime()
    if GuildOS.SyncService then
        local rev = GuildOS.SyncService:NextRevision("event", sid)
        GuildOS.SyncService:Publish("event", "delete", { id = sid, series = true }, { rev = rev })
    end
    if last then
        last.series.untilT = cut - 1
        self:Update(last.id, last.title, last.when, last.size, last.note, last.kind, last.shareAlliance)
    end
end

----------------------------------------------------------------------
-- A raid planned on the website, as one guild event.
--
-- The id is derived from the site's raidId rather than minted, and that
-- is the whole point: Calendar:Create mints a random one and publishes
-- it, so every officer running the companion would have turned the same
-- night into a different event and broadcast it. Sharing the id lets the
-- sync converge on one, whoever gets there first.
--
-- Officers only, like every other write here. A member running the
-- companion simply does not publish; the event reaches them the ordinary
-- way, from an officer who did.
----------------------------------------------------------------------
local WEB_ID_PREFIX = "web:"

-- A raid planned on the site. Its id is the site's, so every client can tell, whoever imported it;
-- `e.web` only ever existed on the importing officer's (#146).
function Calendar:IsWebEvent(e)
    return type(e) == "table" and type(e.id) == "string" and e.id:sub(1, #WEB_ID_PREFIX) == WEB_ID_PREFIX
end

-- Who answered on the site, as the guild's calendar shows it (#146): a copy for reading, since
-- signing up happens there. Built from the companion's roster on an officer's client, and cleaned
-- wherever it is read, like anything off the guild channel: the names end up in text, and a client
-- from before this kept what it was sent as it came.
local WEB_STATUS = { yes = true, pending = true, tentative = true, wait = true, no = true }
local WEB_ROLE = { TANK = "TANK", HEALER = "HEALER", DPS = "DPS", MELEE = "DPS", RANGED = "DPS" }
local WEB_SIGNUPS_MAX = 80

local function cleanWebSignups(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for _, s in ipairs(list) do
        if #out >= WEB_SIGNUPS_MAX then break end
        if type(s) == "table" and type(s.name) == "string" and WEB_STATUS[s.status] then
            local name = GuildOS:SanitizeUserText(s.name, 48)
            if name ~= "" then
                out[#out + 1] = {
                    name = name,
                    class = type(s.class) == "string" and GuildOS:SanitizeUserText(s.class, 16) or "",
                    role = WEB_ROLE[s.role] or "DPS",
                    status = s.status,
                }
            end
        end
    end
    return out
end

--- The site's answers on a web raid, cleaned; an empty list for any other event.
function Calendar:WebSignups(e)
    return self:IsWebEvent(e) and cleanWebSignups(e.signups) or {}
end

-- Who a signup is, for telling one person on two lists apart from two people: the calendar's key of
-- the name (its realm, or this client's where it has none, as every answer is filed), lower case.
-- nil for no name.
function Calendar.SignupKey(name)
    if type(name) ~= "string" or name == "" then return nil end
    local key = keyOf(name)
    return key and key:lower() or nil
end

-- The answers of an event made in the game: one per person, whichever way the key they were filed under was
-- spelled (case, or the realm of the client that sent it), the newest stamp kept. Also cleans what is already stored.
function Calendar:Answers(e)
    local best, order = {}, {}
    for key, r in pairs(e and e.rsvps or {}) do
        if type(r) == "table" then
            local k = Calendar.SignupKey(type(r.name) == "string" and r.name ~= "" and r.name or key) or key
            local held = best[k]
            if not held then
                order[#order + 1] = k
                best[k] = r
            elseif (tonumber(r.ts) or 0) > (tonumber(held.ts) or 0) then
                best[k] = r
            end
        end
    end
    table.sort(order)
    local list = {}
    for _, k in ipairs(order) do list[#list + 1] = best[k] end
    return list
end

-- A web raid's answers: the site's, then each allied seat (`rsvps` marked ally) that is not somebody
-- already on the site's list. One person on both lists is one answer, the site's, so nobody is shown
-- or counted twice. `goingOnly`: only the allied seats coming. An empty list for any other event.
function Calendar:WebAnswers(e, goingOnly)
    local answers = self:WebSignups(e)
    if not self:IsWebEvent(e) then return answers end
    local seen = {}
    for _, s in ipairs(answers) do
        local k = Calendar.SignupKey(s.name)
        if k then seen[k] = true end
    end
    for key, r in pairs(e.rsvps or {}) do
        if type(r) == "table" and r.ally and (not goingOnly or r.status == "yes") then
            local k = Calendar.SignupKey(type(r.name) == "string" and r.name ~= "" and r.name or key)
            if not (k and seen[k]) then
                if k then seen[k] = true end
                answers[#answers + 1] = r
            end
        end
    end
    return answers
end

-- The site's answers grouped the way the raid's Discord post groups them: late is coming, somebody
-- waiting for the officers' approval is not counted until approved, the waitlist is its own line,
-- and somebody the officers refused is out. A roster from a site before v2 has only the invitable,
-- all of them coming.
local function webSignupsOf(roster)
    local list = {}
    for _, s in ipairs(roster.signups or roster.members or {}) do
        local status = "yes"
        if s.status == "no" or s.why == "refused" then status = "no"
        elseif s.status == "tentative" then status = "tentative"
        elseif s.why == "wait" then status = "wait"
        elseif s.why == "pending" then status = "pending" end
        list[#list + 1] = { name = s.name, class = s.class, role = s.slot, status = status }
    end
    return cleanWebSignups(list)
end

local function signupsKey(list)
    local t = {}
    for _, s in ipairs(list or {}) do t[#t + 1] = s.name .. ":" .. s.status .. ":" .. s.role end
    return table.concat(t, ",")
end

-- An event as it goes out on the guild channel: everything a create or an update replaces on every
-- client. Left out, a field goes: the site's list once did, and what the raid was put in the game's
-- calendar as would (#263).
local function wireOf(e)
    local site, canceled = type(e.site) == "table" and e.site or nil, nil
    if site then canceled = e.canceled == true end
    return {
        id = e.id, title = e.title, when = e.when, size = e.size,
        note = e.note, kind = e.kind, author = e.author, createdAt = e.createdAt,
        shareAlliance = e.shareAlliance, signups = e.signups, signupsAt = e.signupsAt,
        game = e.game, gameAt = e.gameAt, clock = e.clock, series = e.series,
        -- An event from the site that is not a raid (#652): its place and counts, and whether it is cancelled, so
        -- one the site sends again after it left comes back on every client, not only on the importing officer's.
        site = site, canceled = canceled,
    }
end

-- The raid's time on the clock it was created on (guildos-web #411): { year, month, day, hour, minute },
-- a real date and time, else nil. The game's calendar shows the raid as these numbers.
local function cleanClock(c)
    if type(c) ~= "table" then return nil end
    local y, m, d, h, mi = tonumber(c.year), tonumber(c.month), tonumber(c.day), tonumber(c.hour), tonumber(c.minute)
    local whole = function(v, lo, hi) return v and v == math.floor(v) and v >= lo and v <= hi end
    if not (whole(y, 2000, 2200) and whole(m, 1, 12) and whole(d, 1, 31) and whole(h, 0, 23) and whole(mi, 0, 59)) then return nil end
    return { year = y, month = m, day = d, hour = h, minute = mi }
end

local function sameClock(a, b)
    if a == nil or b == nil then return a == b end
    return a.year == b.year and a.month == b.month and a.day == b.day and a.hour == b.hour and a.minute == b.minute
end

-- What a site raid was put in the game's calendar as, cleaned like anything off the guild channel:
-- { title, at }, false once taken out of it, nil when unknown.
local function cleanGame(g)
    if g == false then return false end
    if type(g) ~= "table" or type(g.title) ~= "string" or not tonumber(g.at) then return nil end
    return { title = GuildOS:SanitizeUserText(g.title, 64), at = tonumber(g.at) }
end

-- What an event from the site that is not a raid carries beside a raid's fields (#652): { where?, going, maybe },
-- cleaned like anything off the guild channel; nil when it is none.
local SITE_COUNT_MAX = 100000
local function cleanSite(v)
    if type(v) ~= "table" then return nil end
    local function count(n)
        n = GuildOS.Finite(n)
        return n and n == math.floor(n) and n >= 0 and n <= SITE_COUNT_MAX and n or 0
    end
    local where = type(v.where) == "string" and GuildOS:SanitizeUserText(v.where, 240) or ""
    return { where = where ~= "" and where or nil, going = count(v.going), maybe = count(v.maybe) }
end

local function sameSite(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    return a.where == b.where and a.going == b.going and a.maybe == b.maybe
end

--- Whether an event is one of the site's that is not a raid (#652): a site event (`web:<id>`) with what only those
--- carry. Its answers are the site's counts, it has nobody to invite and it never goes to the game's own calendar.
function Calendar:IsSiteEvent(e)
    return self:IsWebEvent(e) and type(e.site) == "table"
end

function Calendar:WebEventId(roster)
    if not roster or roster.raidId == nil or roster.raidId == "" then return nil end
    return WEB_ID_PREFIX .. tostring(roster.raidId)
end

--- The site's raids for this guild (CompanionImport's inbox, this client's own companion) that the calendar does not
--- hold as events: shown read-only on everyone's calendar, marked as from guildos.me, never stored, nothing to edit,
--- delete or answer here (Discord, Brakk: a member saw them only in Settings › Web). Only an officer's client writes
--- them into the calendar and the officers' sync (UpsertWebRaid), as before; one held already, by its id or by its
--- start and title (an officer's client wrote it), or deleted or cancelled here, is not shown twice.
function Calendar:SiteRaidsToShow()
    local I = GuildOS.CompanionImport
    local raids = I and rawget(I, "_webRaids")
    if type(raids) ~= "table" then return {} end
    local events = self:GetEvents() or {}
    local out = {}
    for _, r in ipairs(raids) do
        local id = self:WebEventId(r)
        local when = tonumber(r.startsAt) or 0
        local title = strtrim(tostring(r.title or ""))
        if title == "" then title = tostring(r.instance or L["Raid"]) end
        local held = id ~= nil and (events[id] ~= nil or self:IsDeleted(id))
        if not held then
            for _, e in pairs(events) do
                -- Cancelled counts too: a raid an officer cancelled does not come back read-only.
                if math.abs((tonumber(e.when) or 0) - when) <= 60
                    and strtrim(tostring(e.title or "")):lower() == title:lower() then
                    held = true
                    break
                end
            end
        end
        if when > 0 and not held then
            local size = tonumber(r.size) or 0
            if size < 1 then size = GuildOS.Client.defaultRaidSize end
            out[#out + 1] = { siteRaid = true, id = id, kind = "RAID", when = when, title = title, size = size,
                              going = #(type(r.members) == "table" and r.members or {}), where = r.instance }
        end
    end
    table.sort(out, function(a, b) return a.when < b.when end)
    return out
end

--- Create or refresh the guild event for a roster that came from the site.
--- Returns the event, or nil when there is nothing to publish.
---
--- `answeredAt` is when the site gave this roster (the companion's ack). The list of answers only
--- moves forward: an officer whose companion stopped, with an old Inbox.lua left behind, would
--- otherwise send the guild old answers at every login, and a fresher officer send them back at
--- theirs (#146; ADR-0025 does the same for cores). Clamped to now, so a PC clock running ahead
--- cannot freeze the list.
function Calendar:UpsertWebRaid(roster, answeredAt)
    local id = self:WebEventId(roster)
    if not id then return nil end
    if not GuildOS:IsOfficer() then return nil end

    local when = tonumber(roster.startsAt) or 0
    if when <= 0 then return nil end
    local clock = cleanClock(roster.clock)

    local title = strtrim(roster.title or "")
    if title == "" then title = roster.instance or L["Raid"] end
    local size = tonumber(roster.size) or 0               -- the site's capacity for the raid
    if size < 1 then size = #(roster.members or {}) end
    if size < 1 then size = GuildOS.Client.defaultRaidSize end

    local events = self:GetEvents()
    local e = events[id]
    answeredAt = math.min(tonumber(answeredAt) or 0, GetServerTime())
    local signups, signupsAt = webSignupsOf(roster), answeredAt
    if e and e.signups and (e.signupsAt or 0) >= answeredAt then
        signups, signupsAt = self:WebSignups(e), e.signupsAt or 0
    end

    -- Nothing moved: republishing would only churn the guild channel and bump
    -- a revision for a change nobody made.
    if e and not e.canceled and e.title == title and e.when == when and e.size == size and sameClock(e.clock, clock)
        and signupsKey(self:WebSignups(e)) == signupsKey(signups) then
        -- The same answers, said again later: the time moves here and nothing goes out. The
        -- companion rewrites its inbox every hour whether or not anybody answered.
        e.signupsAt = math.max(e.signupsAt or 0, signupsAt)
        return e
    end

    local isNew = (e == nil)
    if isNew then
        e = {
            id = id, author = GuildOS.Compat.PlayerName(), createdAt = GetServerTime(),
            canceled = false, rsvps = {},
            -- Private to the guild, like anything else born here. The site
            -- hands over a roster; it does not get to widen the audience.
            shareAlliance = false,
        }
        events[id] = e
    end

    e.canceled = false
    e.title = title
    e.when  = when
    e.clock = clock
    e.size  = size
    e.kind  = "RAID"
    e.note  = L["Planned on the website."]
    -- Signing up happens on the site; the guild reads the list where it looks (#146).
    e.signups, e.signupsAt = signups, signupsAt

    if GuildOS.SyncService then
        local rev = GuildOS.SyncService:NextRevision("event", id)
        -- Paced (SyncService:PublishPaced): the site's raids and events come together at login, ten or more
        -- envelopes with their sign-ups, serialized and compressed in one frame (the 2.9.16 login spike).
        local SS = GuildOS.SyncService
        local publish = SS.PublishPaced or SS.Publish
        publish(SS, "event", isNew and "create" or "update", { event = wireOf(e) }, { rev = rev })
    end
    self:Refresh()
    return e
end

--- Create or refresh the guild event for one of the site's events that is not a raid (guildos-web #652, the
--- GOSGILD1's `events`, read by CompanionImport:SiteEvents): of its type (SOCIAL, PVP, OTHER), from the site, with
--- its place and "N going · N maybe", nobody to invite and no list of names. Officers only, like UpsertWebRaid, and
--- forward only by `answeredAt` (the companion's ack): an older inbox than the one that brought what is here
--- changes nothing. Returns the event, or nil.
function Calendar:UpsertSiteEvent(ev, answeredAt)
    if type(ev) ~= "table" or type(ev.id) ~= "string" or ev.id == "" then return nil end
    if not GuildOS:IsOfficer() then return nil end
    local id = WEB_ID_PREFIX .. ev.id
    local when = tonumber(ev.startsAt) or 0
    if when <= 0 or self:IsDeleted(id) then return nil end

    local events = self:GetEvents()
    local e = events[id]
    -- The site's id names a raid or an event, never both: a raid of this id is left as it is.
    if e and not self:IsSiteEvent(e) then return nil end
    answeredAt = math.min(tonumber(answeredAt) or 0, GetServerTime())
    if e and (tonumber(e.signupsAt) or 0) > answeredAt then return e end

    local kind = normalizeKind(ev.kind)
    local title = GuildOS:SanitizeUserText(ev.title, 192)
    if title == "" then title = self:KindLabel(kind) end
    local clock = cleanClock(ev.clock)
    local site = cleanSite(ev)

    -- Nothing moved: the same event said again later only moves its time. The note is this client's language and
    -- is not compared, or two officers reading two languages would republish it at every login.
    if e and not e.canceled and e.title == title and e.when == when and e.kind == kind and sameClock(e.clock, clock)
        and sameSite(e.site, site) then
        e.signupsAt = math.max(tonumber(e.signupsAt) or 0, answeredAt)
        return e
    end

    local isNew = (e == nil)
    if isNew then
        e = {
            id = id, author = GuildOS.Compat.PlayerName(), createdAt = GetServerTime(),
            rsvps = {}, shareAlliance = false, size = GuildOS.Client.defaultRaidSize,
        }
        events[id] = e
    end
    e.canceled = false
    e.title, e.when, e.clock, e.kind = title, when, clock, kind
    e.note = site.where and string.format(L["From the website. Where: %s"], site.where) or L["From the website."]
    -- Answered on the site, counted there: no names travel, and nobody answers it in the game.
    e.signups, e.signupsAt, e.site = {}, answeredAt, site

    if GuildOS.SyncService then
        local rev = GuildOS.SyncService:NextRevision("event", id)
        -- Paced (SyncService:PublishPaced): the site's raids and events come together at login, ten or more
        -- envelopes with their sign-ups, serialized and compressed in one frame (the 2.9.16 login spike).
        local SS = GuildOS.SyncService
        local publish = SS.PublishPaced or SS.Publish
        publish(SS, "event", isNew and "create" or "update", { event = wireOf(e) }, { rev = rev })
    end
    self:Refresh()
    return e
end

--- Takes off the calendar the site's events that are not raids which the site no longer sends (#652), where the
--- inbox can tell (`info`, CompanionImport:SiteEventsInfo; the reasoning is GameCalendar.SiteEventGone). Cancelled,
--- as an officer cancels one, so it goes on every client; it comes back if the site sends it again.
function Calendar:DropSiteEvents(info)
    local GC = GuildOS.GameCalendar
    if not (GuildOS:IsOfficer() and GC and GC.SiteEventGone and type(info) == "table") then return end
    local now, gone = GetServerTime(), {}
    for id, e in pairs(self:GetEvents()) do
        if not e.canceled and self:IsSiteEvent(e) and GC.SiteEventGone(e, info, now) then gone[#gone + 1] = id end
    end
    for _, id in ipairs(gone) do self:Cancel(id) end
end

--- What a site raid was put in the game's calendar as ({ title, at }), or false once taken out of it,
--- shared with the other officers (#263). Stamped with the time, so on another client the newer
--- answer wins and an update from a client before this, which carries none, takes nothing back.
function Calendar:SetGameEvent(id, game)
    local e = self:GetEvents()[id]
    if not e or not self:IsWebEvent(e) then return end
    e.game = game or false
    e.gameAt = GetServerTime()
    if GuildOS.SyncService then
        local rev = GuildOS.SyncService:NextRevision("event", id)
        GuildOS.SyncService:Publish("event", "update", { event = wireOf(e) }, { rev = rev })
    end
    self:Refresh()
end

function Calendar:Cancel(id)
    local e = self:GetEvents()[id]
    if not self:MayManage(e) then return end
    if not e then return end
    e.canceled = true
    if GuildOS.SyncService then
        local rev = GuildOS.SyncService:NextRevision("event", id)
        GuildOS.SyncService:Publish("event", "cancel", { id = id }, { rev = rev })
    end
    self:Refresh()
end

-- Officer edit of an existing event (title / date+time / size / description).
-- RSVPs are preserved; a fresh revision makes the change win on every client.
function Calendar:Update(id, title, when, size, note, kind, shareAlliance)
    if not self:MayManage(self:GetEvents()[id]) then
        GuildOS:Print(L["|cffFF4444Officers only.|r"])
        return
    end
    local e = self:GetEvents()[id]
    if not e or e.canceled then return end
    -- An event becomes only a kind its creator may create (#308). Kept as it is, it stays theirs to edit,
    -- reschedule and end, whatever the officers closed since.
    if normalizeKind(kind) ~= normalizeKind(e.kind) and not self:MayCreateKind(kind) then
        GuildOS:Print(L["|cffFF4444Your rank cannot create this type of event.|r"])
        return
    end
    title = strtrim(title or "")
    when = tonumber(when)
    if title == "" or not when then
        GuildOS:Print(L["An event needs a title and a date/time."])
        return
    end
    e.title = title
    e.when  = when
    e.size  = tonumber(size) or e.size or GuildOS.Client.defaultRaidSize
    e.note  = note or ""
    e.kind  = normalizeKind(kind)
    -- nil leaves the current setting alone, so a caller that does not know
    -- about sharing can never silently expose an event.
    if shareAlliance ~= nil then
        e.shareAlliance = shareAlliance and true or false
    end
    if GuildOS.SyncService then
        local rev = GuildOS.SyncService:NextRevision("event", id)
        -- An edit replaces the event on every client: wireOf leaves nothing behind.
        GuildOS.SyncService:Publish("event", "update", { event = wireOf(e) }, { rev = rev })
    end
    self:Refresh()
    return e
end

-- Officer removal of an event. Unlike Cancel (which only hides it), this drops
-- the record and records a tombstone so it cannot be resurrected by a create/
-- update that is still propagating on the guild channel.
function Calendar:Delete(id)
    local e = self:GetEvents()[id]
    if not self:MayManage(e) then return end
    if not e then return end
    self:GetEvents()[id] = nil
    self:Tombstones()[id] = GetServerTime()
    if GuildOS.SyncService then
        local rev = GuildOS.SyncService:NextRevision("event", id)
        GuildOS.SyncService:Publish("event", "delete", { id = id }, { rev = rev })
    end
    self:Refresh()
end

-- Set the local player's RSVP. status = "yes"/"tentative"/"no"; role optional.
function Calendar:Rsvp(id, status, role)
    local e = self:GetEvents()[id]
    if not e or e.canceled then return end
    e.rsvps = e.rsvps or {}
    local _, class = UnitClass("player")
    e.rsvps[keyOf(GuildOS.Compat.PlayerName())] = {
        status = status, role = role, class = class,
        name = GuildOS.Compat.PlayerName(), ts = GetServerTime(),
    }
    if GuildOS.SyncService then
        -- `ts` (server time) orders the answers when the catch-up carries them again ("rsvps"); a client before this
        -- reads the four fields it knows.
        GuildOS.SyncService:Publish("event", "rsvp",
            { id = id, status = status, role = role, class = class, ts = e.rsvps[keyOf(GuildOS.Compat.PlayerName())].ts })
    end
    self:Refresh()
end

function Calendar:MyRsvp(e)
    return e and e.rsvps and e.rsvps[keyOf(GuildOS.Compat.PlayerName())] or nil
end

----------------------------------------------------------------------
-- Sync
----------------------------------------------------------------------
-- An answer's stamp (server time): the one it carries, never ahead of now; none (a client before this): now.
local function rsvpStamp(ts)
    local now = GetServerTime()
    ts = GuildOS.Finite(tonumber(ts))
    if not ts or ts <= 0 then return now end
    return math.min(math.floor(ts), now)
end

-- Puts `answer` under `key` in `rsvps` when it is newer than the one held (an answer held with no stamp is the
-- oldest). `live`: the player's own message, taken on a tie as well. Returns true when taken.
local function mergeRsvp(rsvps, key, answer, live)
    local held = rsvps[key]
    local heldTs = held and tonumber(held.ts) or 0
    local ts = tonumber(answer.ts) or 0
    if held and (ts < heldTs or (ts == heldTs and not live)) then return false end
    rsvps[key] = answer
    return true
end

-- One row of an "rsvps" list, cleaned like anything off the guild channel: the key it is filed under and the answer,
-- or nil. A row with no stamp is taken as the oldest (0).
local function cleanField(v, max)
    if type(v) ~= "string" or v == "" or #v > max then return nil end
    return v
end
local function rsvpOfRow(row)
    if type(row) ~= "table" then return nil end
    local key, status = cleanField(row.k, 64), cleanField(row.s, 16)
    if not (key and status) then return nil end
    local ts = GuildOS.Finite(tonumber(row.t))
    ts = ts and ts > 0 and math.min(math.floor(ts), GetServerTime()) or 0
    return key, {
        status = status, role = cleanField(row.r, 16), class = cleanField(row.c, 16),
        name = cleanField(row.n, 48) and GuildOS:SanitizeUserText(row.n, 48) or key:match("^([^-]+)"), ts = ts,
    }
end

-- The event writes a creator who is not an officer may send (SyncService.RANKED_ACTIONS).
local function rankedAct(act)
    local ranked = GuildOS.SyncService and GuildOS.SyncService.RANKED_ACTIONS
    return ranked ~= nil and ranked.event ~= nil and ranked.event[act] == true
end

-- An event of the series `sid`, for a write that names the series rather than a date.
function Calendar:AnyOfSeries(sid)
    for _, e in pairs(self:GetEvents()) do
        if type(e.series) == "table" and e.series.id == sid then return e end
    end
end

function Calendar:OnSync(env, sender)
    local d = env.data
    -- A creator who is not an officer passed the wire for their own events only (issue #283).
    if rankedAct(env.act) and not GuildOS:IsOfficerByName(sender) then
        local id = type(d) == "table" and (d.id or (type(d.event) == "table" and d.event.id))
        local existing = id and (self:GetEvents()[id] or (d.series and self:AnyOfSeries(id))) or nil
        local incoming = type(d) == "table" and d.event or nil
        if not Calendar.MayWriteRemote(existing, incoming, sender, false) then return end
        -- And only a kind the officers opened to them (#308), unless the event is one this client holds
        -- already and keeps its kind: editing, rescheduling, ending, cancelling or deleting it stays theirs.
        local keeps = type(existing) == "table" and type(incoming) == "table"
            and normalizeKind(existing.kind) == normalizeKind(incoming.kind)
        if type(incoming) == "table" and not keeps and not self:KindOpenToMembers(incoming.kind) then return end
    end
    if env.act == "ask" then return self:OnAsk(sender) end
    -- An officer's catch-up (SendUpcoming), heard whether or not it brought anything new: the guild has it. Not an
    -- asker's own (an officer asks too): it holds what that officer missed.
    if env.act == "update" and type(d) == "table" and d.catchup and GuildOS:IsOfficerByName(sender) then
        local asked = self._askedBy and self._askedBy[sender]
        if not (asked and uptime() - asked < Calendar.ASK_HEARD) then self._catchupHeard = uptime() end
    end
    if (env.act == "create" or env.act == "update") and d and d.event then
        local e = d.event
        local existing = self:GetEvents()[e.id]
        -- #267: a client before this edits a date without its rule: the date keeps the rule it had.
        local had = existing and cleanSeries(existing.series)
        if e.series == nil and had and type(e.id) == "string" and e.id:sub(1, #had.id + 1) == had.id .. ":" then
            e.series = existing.series
        end
        local series = cleanSeries(e.series)
        -- A new date of a series this client knows is ended: a stale officer filled it in. Dropped.
        local ended = series and not existing and self:IsSeriesEnded(series.id)
        if not ended and not self:IsDeleted(e.id) and GuildOS.SyncService:ShouldApply("event", e.id, env.rev) then
            local wireCanceled = e.canceled == true
            -- The answers held stay; any that came before the event (or its catch-up) join them, the newer winning.
            e.rsvps    = (existing and existing.rsvps) or {}
            for key, answer in pairs(self:_TakeHeldRsvps(e.id)) do mergeRsvp(e.rsvps, keyOf(answer.name) or key, answer, true) end
            e.canceled = (existing and existing.canceled) or false
            e.shareAlliance = e.shareAlliance and true or false
            if self:IsWebEvent(e) then
                -- Forward only here too: an officer's old inbox, or an edit from a client before
                -- this one that sends no list, does not take back what the guild already has.
                local at = math.min(tonumber(e.signupsAt) or 0, GetServerTime())
                if existing and existing.signups and (existing.signupsAt or 0) > at then
                    e.signups, e.signupsAt = existing.signups, existing.signupsAt
                else
                    e.signups, e.signupsAt = cleanWebSignups(e.signups), at
                end
                -- What it was put in the game's calendar as (#263): the newer answer wins, held to now
                -- like the list, and an update that carries none (a client before this) takes nothing back.
                local gameAt = tonumber(e.gameAt)
                if gameAt then gameAt = math.min(gameAt, GetServerTime()) end
                if gameAt and (not existing or (tonumber(existing.gameAt) or 0) <= gameAt) then
                    e.game, e.gameAt = cleanGame(e.game), gameAt
                else
                    e.game, e.gameAt = existing and existing.game, existing and existing.gameAt
                end
                e.clock = cleanClock(e.clock)
                -- One of the site's events that is not a raid (#652): its counts, no names, never in the game's own
                -- calendar; and cancelled or not as the officer who sent it has it, so one the site sends again after
                -- it left comes back here too.
                e.site = cleanSite(e.site)
                if e.site then
                    e.signups, e.game, e.gameAt = {}, nil, nil
                    e.canceled = wireCanceled
                end
            else
                e.signups, e.signupsAt = nil, nil
                e.game, e.gameAt, e.clock, e.site = nil, nil, nil, nil
            end
            e.series = cleanSeries(e.series)   -- #267: the rule of a repeating event, checked
            self:GetEvents()[e.id] = e
            GuildOS.SyncService:SetRevision("event", e.id, env.rev)
            self:Refresh()
        end
    elseif env.act == "delete" and d and d.id then
        if GuildOS.SyncService:ShouldApply("event", d.id, env.rev) then
            -- #267: the end of a whole series, kept so no date of it is filled in or taken in again.
            if d.series then self:EndedSeries()[d.id] = GetServerTime() end
            self:GetEvents()[d.id] = nil
            self:Tombstones()[d.id] = GetServerTime()
            GuildOS.SyncService:SetRevision("event", d.id, env.rev)
            self:Refresh()
        end
    elseif env.act == "cancel" and d and d.id then
        if GuildOS.SyncService:ShouldApply("event", d.id, env.rev) then
            local e = self:GetEvents()[d.id]
            if e then e.canceled = true end
            GuildOS.SyncService:SetRevision("event", d.id, env.rev)
            self:Refresh()
        end
    elseif env.act == "rsvp" and d and d.id and d.status then
        local e = self:GetEvents()[d.id]
        -- The sender's own live answer: stamped when given (a client before this sends no stamp: when it came), and
        -- taken on a tie, since one sender's answers arrive in the order given.
        local answer = {
            status = d.status, role = d.role, class = d.class,
            name = GuildOS:ShortName(sender), ts = rsvpStamp(d.ts),
        }
        if e and not e.canceled then
            e.rsvps = e.rsvps or {}
            if mergeRsvp(e.rsvps, keyOf(sender), answer, true) then self:Refresh() end
        elseif not e then
            -- An event this client has not heard of yet (its catch-up is on the way): the answer waits for it.
            self:_HoldRsvp(d.id, keyOf(sender), answer, true)
        end
    elseif env.act == "rsvps" and type(d) == "table" and type(d.id) == "string" and type(d.list) == "table" then
        self:OnRsvpList(d)
    end
end

-- The answers of one event, from an officer's (or its creator's) catch-up (SendRsvps): merged, never replaced. Per
-- player the newer stamp wins, a tie keeps what this client has, and nobody missing from the list is taken out.
-- Returns how many were taken.
function Calendar:OnRsvpList(d)
    if self:IsDeleted(d.id) then return 0 end
    local e = self:GetEvents()[d.id]
    if e and e.canceled then return 0 end
    local n = 0
    for i = 1, math.min(#d.list, Calendar.RSVPS_ROWS_IN) do
        local key, answer = rsvpOfRow(d.list[i])
        if key then
            -- Filed under this client's key of the player, not the sender's: on Forever each client's keys carry its
            -- own realm string, so one player would be "Name-RealmA" and "Name-RealmB".
            key = keyOf(answer.name) or key
            if e then
                e.rsvps = e.rsvps or {}
                if mergeRsvp(e.rsvps, key, answer, false) then n = n + 1 end
            else
                self:_HoldRsvp(d.id, key, answer, false)
            end
        end
    end
    if n > 0 then self:Refresh() end
    return n
end

----------------------------------------------------------------------
-- Catch-up: a member who was offline when an event was made gets it at their next login.
--
-- A member asks once a session, a moment after the guild's roster is read ("ask", a member action), unless they
-- heard somebody else ask in the last minute: the answer goes to the whole guild. An officer answers after a random
-- 0 to ANSWER_MAX seconds, unless another officer's answer was heard since the latest ask; a creator who is not an
-- officer answers with their own events only. One answer waits at a time, and one sender's asks are answered once an
-- ASKER_GAP. An officer also sends them once at start-up (ResendUpcoming).
--
-- The answer is each upcoming event that is not cancelled, as an "update" at the revision this client holds, never a
-- new one: a client that has the event already (or a newer edit, a cancel, a delete) drops it in ShouldApply, one that
-- missed it takes it, its answers kept. Paced (PublishPaced). A client before this drops the ask and applies the
-- update as any other; `catchup` in it is only the "somebody answered" mark.
--
-- Each event's answers follow its update ("rsvps", SendRsvps): a signup was one live message, so a member offline
-- then never had it (2.9.22). Cut in lists under RSVPS_BYTES, merged on receipt per player by the answer's stamp,
-- nobody taken out. A client before this drops the act unread (no branch in OnSync; a creator's, at Validate).
----------------------------------------------------------------------
Calendar.ASK_DELAY = 20        -- seconds after the roster is read before asking
Calendar.ASK_JITTER = 20       -- random seconds on top
Calendar.ASK_HEARD = 60        -- somebody asked this recently: wait for that answer instead
Calendar.ANSWER_MAX = 6        -- an answer goes after 0 to this many seconds
Calendar.ASKER_GAP = 120       -- one sender's asks answered at most once in this many seconds
Calendar.RESEND_DELAY = 15     -- seconds after the officer start before the start-up re-send
Calendar.RESEND_JITTER = 30
Calendar.CATCHUP_MAX = 40      -- the soonest events an answer carries
Calendar.HELD_RSVPS_MAX = 200  -- answers waiting for their event, at most
Calendar.RSVPS_ROWS = 12       -- answers in one "rsvps" envelope, at most
Calendar.RSVPS_BYTES = 640     -- estimated serialized bytes of one envelope's list, at most (2 to 3 wire chunks)
Calendar.RSVPS_ROWS_IN = 64    -- rows a received list is read for, at most

-- What this client re-sends: an officer every upcoming event, a creator who is not one only their own.
function Calendar:Resendable()
    local officer = GuildOS:IsOfficer()
    local me = GuildOS.Compat.PlayerName()
    local out = {}
    if not (officer or GuildOS:MayCreateEvents()) then return out end
    for _, e in ipairs(self:GetUpcoming(false)) do
        if #out >= Calendar.CATCHUP_MAX then break end
        if officer or (not self:IsWebEvent(e) and sameName(e.author, me)) then out[#out + 1] = e end
    end
    return out
end

-- Each one at the revision held. One never stamped (0) is not sent: an envelope without a revision always applies.
-- Returns how many.
function Calendar:SendUpcoming()
    local SS = GuildOS.SyncService
    if not (SS and IsInGuild and IsInGuild()) then return 0 end
    local n = 0
    for _, e in ipairs(self:Resendable()) do
        local rev = SS:GetRevision("event", e.id)
        if rev > 0 and not self:IsDeleted(e.id) then
            SS:PublishPaced("event", "update", { event = wireOf(e), catchup = true }, { rev = rev })
            n = n + 1
            self:SendRsvps(e)
        end
    end
    return n
end

-- One answer as an "rsvps" row: { k = key, n = name, s = status, r = role, c = class, t = stamp }, or nil when it
-- has no status or a field is longer than a receiver takes.
local function rowOfRsvp(key, r)
    if type(key) ~= "string" or type(r) ~= "table" then return nil end
    local row = { k = key, s = r.status, r = r.role, c = r.class, n = r.name, t = tonumber(r.ts) }
    if type(row.n) ~= "string" or #row.n > 48 then row.n = nil end
    if not rsvpOfRow(row) or (row.r ~= nil and not cleanField(row.r, 16)) or (row.c ~= nil and not cleanField(row.c, 16)) then
        return nil
    end
    if row.n == key:match("^([^-]+)") then row.n = nil end   -- the receiver reads it off the key
    if row.t then row.t = math.floor(row.t) end
    return row
end

-- What one row weighs serialized, at most (LibSerialize writes a key or a short string as its bytes plus at most 3,
-- a number in at most 9): the lists are cut by it, so no envelope grows past RSVPS_BYTES.
local function rowBytes(row)
    local b = 4
    for k, v in pairs(row) do
        b = b + #k + 3 + (type(v) == "string" and #v + 3 or 9)
    end
    return b
end
Calendar.rowBytes = rowBytes   -- tests

-- The answers of one event as "rsvps" lists, each under RSVPS_BYTES and RSVPS_ROWS, oldest key order fixed
-- (sorted) so two officers cut the same lists. Pure; tests.
function Calendar:RsvpChunks(e)
    local keys = {}
    for key in pairs(type(e) == "table" and type(e.rsvps) == "table" and e.rsvps or {}) do
        if type(key) == "string" then keys[#keys + 1] = key end
    end
    table.sort(keys)
    local chunks, list, bytes = {}, nil, 0
    for _, key in ipairs(keys) do
        local row = rowOfRsvp(key, e.rsvps[key])
        if row then
            local w = rowBytes(row)
            if list and (#list >= Calendar.RSVPS_ROWS or bytes + w > Calendar.RSVPS_BYTES) then list = nil end
            if not list then
                list, bytes = {}, 0
                chunks[#chunks + 1] = list
            end
            list[#list + 1] = row
            bytes = bytes + w
        end
    end
    return chunks
end

-- The event's answers after its catch-up update, paced the same way. Not for a web raid (its answers are the site's)
-- or one of the site's events with counts only. Returns how many envelopes.
function Calendar:SendRsvps(e)
    if self:IsWebEvent(e) or self:IsSiteEvent(e) then return 0 end
    local chunks = self:RsvpChunks(e)
    for i, list in ipairs(chunks) do
        GuildOS.SyncService:PublishPaced("event", "rsvps", { id = e.id, list = list, part = i, of = #chunks })
    end
    return #chunks
end

function Calendar:AskUpcoming()
    if self._asked then return false end
    local SS = GuildOS.SyncService
    if not (SS and IsInGuild and IsInGuild() and GuildOS:StillOnGuildDB()) then return false end
    self._asked = true
    if self._askHeard and uptime() - self._askHeard < Calendar.ASK_HEARD then return false end
    return SS:Publish("event", "ask", {}) ~= nil
end

function Calendar:OnAsk(sender)
    local t = uptime()
    self._askHeard = t
    if type(sender) ~= "string" or sender == "" then return false end
    self._askedBy = self._askedBy or {}
    self._askedBy[sender] = t
    self._askers = self._askers or {}
    local last = self._askers[sender]
    if last and t - last < Calendar.ASKER_GAP then return false end
    if self._answerPending or #self:Resendable() == 0 then return false end
    self._askers[sender] = t
    self._answerPending = true
    local officer = GuildOS:IsOfficer()
    local function answer()
        self._answerPending = nil
        -- An officer's answer heard since this ask (or a later one) reached every asker: an officer stays quiet.
        if officer and (self._catchupHeard or -1) >= (self._askHeard or t) then return end
        self:SendUpcoming()
    end
    if GuildOS.Compat.HasTimer() then
        GuildOS.Compat.After(math.random() * Calendar.ANSWER_MAX, function() GuildOS:SafeCall(answer) end)
    else
        answer()
    end
    return true
end

-- Once, from OFFICER_START, a random moment later; not when another officer's catch-up was just heard.
function Calendar:ResendUpcoming()
    if self._resent then return end
    self._resent = true
    local function send()
        if self._catchupHeard and uptime() - self._catchupHeard < Calendar.ASK_HEARD then return end
        self:SendUpcoming()
    end
    if GuildOS.Compat.HasTimer() then
        GuildOS.Compat.After(Calendar.RESEND_DELAY + math.random() * Calendar.RESEND_JITTER,
            function() GuildOS:SafeCall(send) end)
    else
        send()
    end
end

-- Answers that came before their event, this session only.
function Calendar:_HoldRsvp(id, key, answer, live)
    if type(id) ~= "string" or self:IsDeleted(id) then return end
    local held = self._heldRsvps or {}
    self._heldRsvps = held
    if not held[id] then
        if (self._heldCount or 0) >= Calendar.HELD_RSVPS_MAX then return end
        held[id] = {}
    end
    if not held[id][key] then
        if (self._heldCount or 0) >= Calendar.HELD_RSVPS_MAX then return end
        self._heldCount = (self._heldCount or 0) + 1
    end
    mergeRsvp(held[id], key, answer, live)
end

function Calendar:_TakeHeldRsvps(id)
    local held = self._heldRsvps and self._heldRsvps[id]
    if not held then return {} end
    self._heldRsvps[id] = nil
    for _ in pairs(held) do self._heldCount = self._heldCount - 1 end
    return held
end

function Calendar:Refresh()
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
end

