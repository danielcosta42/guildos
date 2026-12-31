----------------------------------------------------------------------
-- Guild OS - The declared absence (guildos-web#1400, the site's specs/154)
--
-- A member says they will be away: from one calendar day to another, at most 60 days both counted,
-- with an optional reason only officers read on guildos.me. While it runs the member is kept out of
-- Bulk actions' removal and demotion, the "Purge inactive" and "Trial cleanup" presets and the
-- Inactivity list (like the safe list, #429, but with an end date); a promotion still goes. Lockouts
-- they missed while away leave their attendance denominator, by the site's rule (§5).
--
-- Three writers: guildos.me, Discord's /ausencia and this addon (Daniel, "Addon também escreve"). So
-- two copies of one absence (`id`) meet by a rule, the warnings' (Discipline, specs/116): the newer
-- `changedAt` wins, on a tie the ended one; an absence an officer ended (`officer`) is undone only by
-- an officer's copy. The order copies arrive in never decides.
--
-- Where copies come from:
--   * this client: the member's own profile (Settings › Profile) or an officer's "End now";
--   * the guild, over the member domain "absence" (GUILD only): a member for their own characters, an
--     officer for anybody. Never the reason: it stays on the writer's client and goes up only in its
--     own export (`ForExport`), as the site's door asks;
--   * the site, in the GOSGILD1 (`absences`, read by CompanionImport:Absences), never with a reason.
-- Dates are calendar days in UTC ("YYYY-MM-DD"): an absence covers its first day 00:00 UTC to the end
-- of its last, or to `endedAt`. Nothing expires it: it is over when its end passes, offline too.
--
-- The store: db.absences[id] = { id, key, from, to, by, changedAt, endedAt?, endedBy?, officer?, reason? }.
--
-- An officer's OK (off by default): a guild may ask that an absence counts only once an officer approved it. The answer
-- is a record of its own, db.absenceOk[id] = { ok, from, to, by, at }, sent as the act "ok" of the same domain: the
-- absence itself never changes, so a client before this, Discord and the site read it as they always did. An answer is
-- for the days it was given for. The setting travels as the act "cfg" (an older client reads only "set").
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local Absences = {}
GuildOS.Absences = Absences
local L = GuildOS.L

Absences.DOMAIN = "absence"
Absences.MAX_DAYS = 60           -- both days counted (the site's MAX_DAYS)
Absences.BACK_DAYS = 7           -- a start this many days back is accepted (who forgot to say on the day)
Absences.AHEAD_DAYS = 60         -- and this far ahead
Absences.REASON_MAX = 200        -- bytes, the site's AWAY_CAPS.reason
Absences.NAME_MAX = 48
Absences.KEY_MAX = 80
Absences.EXPORT_MAX = 500        -- what the site reads from one upload
Absences.BATCH = 40              -- absences per sync envelope
Absences.RECENT = 30 * 86400     -- how long after its end one is still sent to who missed it, and still asked about
Absences.BACKFILL_GAP = 600      -- seconds between two answers to a login
Absences.KEEP = 365 * 86400      -- an absence over this long is forgotten: until then its days are taken off the days offline
local DAY = 86400
local SKEW = 600                 -- a writer's clock a little ahead is a clock (the site's CLOCK_SKEW_S)
local CLOCK_MAX = 4294967295
local MAX_ITEMS = 500            -- read from one envelope or block

----------------------------------------------------------------------
-- Pure (tools/absences.lua)
----------------------------------------------------------------------
local function isInt(v, lo, hi)
    return type(v) == "number" and v == v and v == math.floor(v) and v >= lo and v <= hi
end

-- Days since 1970-01-01 of a civil date (proleptic Gregorian, any year), with no clock or time zone.
local function daysFromCivil(y, m, d)
    y = m <= 2 and y - 1 or y
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (m + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

local function civilFromDays(z)
    z = z + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    return m <= 2 and y + 1 or y, m, d
end

--- A real calendar date between 2020 and 2099 as "YYYY-MM-DD": its UTC midnight in seconds, or nil.
function Absences.DateSec(v)
    if type(v) ~= "string" then return nil end
    local y, m, d = v:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if not y or y < 2020 or y > 2099 or m < 1 or m > 12 or d < 1 then return nil end
    local days = daysFromCivil(y, m, d)
    local y2, m2, d2 = civilFromDays(days)
    if y2 ~= y or m2 ~= m or d2 ~= d then return nil end
    return days * DAY
end

--- "YYYY-MM-DD" of a moment, in UTC.
function Absences.IsoDay(sec)
    local y, m, d = civilFromDays(math.floor(sec / DAY))
    return string.format("%04d-%02d-%02d", y, m, d)
end

--- The date `n` days after an ISO date.
function Absences.AddDays(iso, n)
    local s = Absences.DateSec(iso)
    return s and Absences.IsoDay(s + n * DAY) or nil
end

--- Days covered, both ends counted: 1 for a single day, 0 when either date is not one.
function Absences.SpanDays(from, to)
    local a, b = Absences.DateSec(from), Absences.DateSec(to)
    if not a or not b then return 0 end
    return math.floor((b - a) / DAY + 0.5) + 1
end

--- Whether a range is one the rules allow: an end on or after the start, at most MAX_DAYS.
function Absences.SpanOk(from, to)
    local n = Absences.SpanDays(from, to)
    return n >= 1 and n <= Absences.MAX_DAYS
end

--- One line of text the site's door takes: not blank, within `max` bytes, no control character, no bar.
function Absences.IsLine(v, max)
    return type(v) == "string" and v:match("%S") ~= nil and #v <= max and not v:find("%c") and not v:find("|", 1, true)
        and v ~= "__proto__" and v ~= "constructor" and v ~= "prototype"
end

local ID_OURS = "^g:[%w_%-]+$"
local ID_SITE = "^s:[%w_%-]+$"
local function idOk(id)
    return type(id) == "string" and #id >= 3 and #id <= 40 and (id:find(ID_OURS) ~= nil or id:find(ID_SITE) ~= nil)
end

--- One absence off the network (or a box), checked as the site's door checks it (away-wire.ts cleanAbsence),
--- or nil and the field it failed on. `now`: this client's clock. Unknown fields are not carried.
function Absences.Clean(raw, now)
    if type(raw) ~= "table" then return nil, "object" end
    if not idOk(raw.id) then return nil, "id" end
    if not Absences.IsLine(raw.key, Absences.KEY_MAX) then return nil, "key" end
    if not Absences.DateSec(raw.from) then return nil, "from" end
    if not Absences.DateSec(raw.to) then return nil, "to" end
    if not Absences.SpanOk(raw.from, raw.to) then return nil, "span" end
    if raw.by ~= nil and not Absences.IsLine(raw.by, Absences.NAME_MAX) then return nil, "by" end
    if raw.reason ~= nil and not Absences.IsLine(raw.reason, Absences.REASON_MAX) then return nil, "reason" end
    local ceiling = math.min(CLOCK_MAX, (now or 0) + SKEW)
    if not isInt(raw.changedAt, 1, ceiling) then return nil, "changedAt" end
    local ended = raw.endedAt ~= nil
    if ended and not isInt(raw.endedAt, 1, ceiling) then return nil, "endedAt" end
    if ended and raw.changedAt < raw.endedAt then return nil, "changedAt" end
    if raw.endedBy ~= nil and (not ended or not Absences.IsLine(raw.endedBy, Absences.NAME_MAX)) then return nil, "endedBy" end
    return {
        id = raw.id, key = raw.key, from = raw.from, to = raw.to, by = raw.by, reason = raw.reason,
        changedAt = raw.changedAt, endedAt = ended and raw.endedAt or nil,
        endedBy = ended and raw.endedBy or nil, officer = (ended and raw.officer == true) or nil,
    }
end

--- Whether copy `a` beats copy `b`: the newer change, and on a tie the ended one (the site's `newer`).
function Absences.Newer(a, b)
    if not b then return true end
    local ca, cb = a.changedAt or 0, b.changedAt or 0
    if ca ~= cb then return ca > cb end
    return a.endedAt ~= nil and b.endedAt == nil
end

--- Folds `a` into `s` (a table by id). `fromOfficer`: the copy is an officer's. An absence an officer ended is undone
--- only by an officer's copy. A reason held here stays with a newer copy that has none (the wire never carries it).
--- Whether it changed anything.
function Absences.Merge(s, a, fromOfficer)
    local held = s[a.id]
    if held then
        if not Absences.Newer(a, held) then return false end
        if held.officer and held.endedAt and not a.endedAt and not fromOfficer then return false end
        if held.key ~= a.key then return false end   -- an id never moves to somebody else
        if a.reason == nil and held.reason then a.reason = held.reason end
    end
    if a.officer and not fromOfficer then a.officer = nil end
    s[a.id] = a
    return true
end

--- The moments it covers: from its first day's 00:00 UTC to the end of its last, or to when it ended early.
function Absences.Window(a)
    local from, to = Absences.DateSec(a.from), Absences.DateSec(a.to)
    if not from or not to then return nil end
    local last = to + DAY
    return from, a.endedAt and math.min(last, a.endedAt) or last
end

--- Whether `t` (seconds) falls inside the absence.
function Absences.Covers(a, t)
    local from, untilT = Absences.Window(a)
    return from ~= nil and t >= from and t < untilT
end

--- Running now: today is inside it and nobody ended it.
Absences.Active = Absences.Covers

--- Still to come or running: what the screens show.
function Absences.CurrentOrNext(a, now)
    local _, untilT = Absences.Window(a)
    return untilT ~= nil and untilT > now and not (a.endedAt and a.endedAt <= now)
end

--- A new id of ours: "g:" and 1 to 38 of [A-Za-z0-9_-], unique enough in a guild.
function Absences.NewId(now)
    return string.format("g:%x-%04x%04x", now, math.random(0, 0xFFFF), math.random(0, 0xFFFF))
end

--- A date typed in a box: "DD/MM" or "DD/MM/YYYY" (MM/DD in a month-first language), or "YYYY-MM-DD". With no year,
--- the first one that is not more than BACK_DAYS before `today` (ISO). ISO or nil.
function Absences.ParseDate(text, monthFirst, today)
    text = type(text) == "string" and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if Absences.DateSec(text) then return text end
    local a, b, y = text:match("^(%d%d?)[/%.%-](%d%d?)[/%.%-](%d%d%d?%d?)$")
    if not a then a, b = text:match("^(%d%d?)[/%.%-](%d%d?)$") end
    if not a then return nil end
    local d, m = tonumber(a), tonumber(b)
    if monthFirst then d, m = m, d end
    local todaySec = Absences.DateSec(today)
    if not todaySec then return nil end
    if y then
        y = tonumber(y)
        if y < 100 then y = 2000 + y end
        local iso = string.format("%04d-%02d-%02d", y, m, d)
        return Absences.DateSec(iso) and iso or nil
    end
    local year = tonumber(today:sub(1, 4))
    for yy = year, year + 1 do
        local iso = string.format("%04d-%02d-%02d", yy, m, d)
        local s = Absences.DateSec(iso)
        if s and s >= todaySec - Absences.BACK_DAYS * DAY then return iso end
    end
    return nil
end

--- What a member may declare from today (ISO): nil when fine, else "span", "past" or "ahead".
function Absences.Refusal(from, to, today)
    if not Absences.DateSec(from) or not Absences.DateSec(to) or not Absences.SpanOk(from, to) then return "span" end
    local t = Absences.DateSec(today)
    if Absences.DateSec(from) < t - Absences.BACK_DAYS * DAY then return "past" end
    if Absences.DateSec(from) > t + Absences.AHEAD_DAYS * DAY then return "ahead" end
    return nil
end

--- The attendance rule (the site's withAbsences, specs/154 §5), pure: of the lockouts given as
--- { start = <first recording's start>, present = <bool> }, how many the person missed while away by `spans`.
function Absences.Excused(lockouts, spans)
    if not spans or #spans == 0 then return 0 end
    local n = 0
    for _, l in ipairs(lockouts) do
        if not l.present then
            for _, a in ipairs(spans) do
                if Absences.Covers(a, l.start) then n = n + 1; break end
            end
        end
    end
    return n
end

----------------------------------------------------------------------
-- Keys and the store
----------------------------------------------------------------------
local function now() return GetServerTime() end
local function today() return Absences.IsoDay(now()) end
local function myName() return GuildOS.Compat.PlayerName() end
local function myKey() return GuildOS:GetPlayerKey(myName()) end
local function localKey(k)
    if type(k) ~= "string" then return nil end
    return GuildOS.LocalMemberKey and GuildOS:LocalMemberKey(k) or k
end
local function group(key)
    local out = GuildOS.GetLinkedChars and GuildOS:GetLinkedChars(key)
    return (type(out) == "table" and #out > 0) and out or { key }
end
local function sameGroup(a, b)
    if a == b then return true end
    for _, k in ipairs(group(a)) do if k == b then return true end end
    return false
end

local function store()
    GuildOS.db.absences = GuildOS.db.absences or {}
    return GuildOS.db.absences
end

local function okStore()
    GuildOS.db.absenceOk = GuildOS.db.absenceOk or {}
    return GuildOS.db.absenceOk
end

local revision = 0
local function changed()
    revision = revision + 1
    Absences._byKey = nil
    if Absences.uiRefresh then GuildOS:SafeCall(Absences.uiRefresh) end
end

-- The store by key, built once per change.
local function byKey()
    if Absences._byKey then return Absences._byKey end
    local out = {}
    for _, a in pairs(store()) do
        local list = out[a.key]
        if not list then list = {}; out[a.key] = list end
        list[#list + 1] = a
    end
    Absences._byKey = out
    return out
end

--- Whether this guild counts an absence only once an officer approved it.
function Absences:NeedsOk()
    local s = GuildOS.db and GuildOS.db.settings
    return (s and s.absenceNeedsOk == true) or false
end

--- Where an absence stands with the officers: "ok" (it counts), "waiting" or "refused". An OK covers any days inside
--- the ones it was given for; a refusal only those very days. With no OK asked for, every one counts.
function Absences:StateOf(a)
    if not self:NeedsOk() then return "ok" end
    local r = GuildOS.db.absenceOk and GuildOS.db.absenceOk[a.id]
    if r and r.ok and a.from >= r.from and a.to <= r.to then return "ok" end
    if r and not r.ok and a.from == r.from and a.to == r.to then return "refused" end
    return "waiting"
end

--- Who approved an absence, while the guild asks for it and the OK still holds, or nil.
function Absences:ApprovedBy(a)
    local r = self:NeedsOk() and GuildOS.db.absenceOk and GuildOS.db.absenceOk[a.id]
    return r and self:StateOf(a) == "ok" and r.by or nil
end

-- Every absence of a character, counted or not.
local function allOf(key)
    return (GuildOS.db and GuildOS.db.absences and byKey()[key]) or {}
end

--- Every absence of a character that counts (its own key only, as the site keeps them), running or over.
function Absences:SpansOf(key)
    local all = allOf(key)
    if #all == 0 or not self:NeedsOk() then return all end
    local out = {}
    for _, a in ipairs(all) do if self:StateOf(a) == "ok" then out[#out + 1] = a end end
    return out
end

--- How many of the days between `since` and `t` a character's group was away on an absence that counts, each day once.
function Absences:AwayDays(key, since, t)
    if not (GuildOS.db and GuildOS.db.absences) or type(key) ~= "string" or not since then return 0 end
    t = t or now()
    local spans = {}
    for _, k in ipairs(group(key)) do
        for _, a in ipairs(self:SpansOf(k)) do
            local from, untilT = Absences.Window(a)
            if from then
                from, untilT = math.max(from, since), math.min(untilT, t)
                if untilT > from then spans[#spans + 1] = { from, untilT } end
            end
        end
    end
    table.sort(spans, function(x, y) return x[1] < y[1] end)
    local total, reached = 0, since
    for _, s in ipairs(spans) do
        local from = math.max(s[1], reached)
        if s[2] > from then total = total + s[2] - from; reached = s[2] end
    end
    return total / DAY
end

--- The absence running now, and counting, for a character or any character of its alt group, or nil.
function Absences:ActiveFor(key, t)
    if not (GuildOS.db and GuildOS.db.absences) or type(key) ~= "string" then return nil end
    t = t or now()
    local idx = byKey()
    for _, k in ipairs(group(key)) do
        for _, a in ipairs(idx[k] or {}) do
            if Absences.Active(a, t) and self:StateOf(a) == "ok" then return a end
        end
    end
    return nil
end

--- Whether a character is away now (the exclusions ask this).
function Absences:IsAway(key, t) return self:ActiveFor(key, t) ~= nil end

--- The absence running or next to come for a character's group, the soonest first, or nil.
function Absences:CurrentFor(key, t)
    if not (GuildOS.db and GuildOS.db.absences) or type(key) ~= "string" then return nil end
    t = t or now()
    local best
    for _, k in ipairs(group(key)) do
        for _, a in ipairs(byKey()[k] or {}) do
            if Absences.CurrentOrNext(a, t) and (not best or a.from < best.from) then best = a end
        end
    end
    return best
end

--- My own, running or next.
function Absences:Mine() return self:CurrentFor(myKey()) end

--- Every absence running or to come, for the officers' list, the soonest end first; with the officer's OK on, also one
--- over in the last RECENT that nobody answered, since its days and its raids count once approved.
function Absences:Current(t)
    t = t or now()
    local out = {}
    for _, a in pairs(GuildOS.db and GuildOS.db.absences or {}) do
        local _, untilT = Absences.Window(a)
        if Absences.CurrentOrNext(a, t) or (untilT and untilT > t - self.RECENT and self:StateOf(a) == "waiting") then out[#out + 1] = a end
    end
    table.sort(out, function(a, b) if a.to ~= b.to then return a.to < b.to end return a.key < b.key end)
    return out
end

--- "dd/mm" of an ISO date, in the language's order.
local MONTH_FIRST = { enUS = true }
function Absences.DateText(iso, monthFirst)
    local y, m, d = tostring(iso or ""):match("^(%d+)%-(%d+)%-(%d+)$")
    if not y then return "?" end
    if monthFirst then return m .. "/" .. d end
    return d .. "/" .. m
end
function Absences:MonthFirst() return MONTH_FIRST[GetLocale and GetLocale() or "enUS"] == true end
function Absences:Hint() return self:MonthFirst() and L["MM/DD"] or L["DD/MM"] end

--- "Away until <date>" for a character, or nil.
function Absences:Chip(key)
    local a = self:ActiveFor(key)
    if not a then return nil end
    return string.format(L["Away until %s"], Absences.DateText(a.to, self:MonthFirst()))
end

----------------------------------------------------------------------
-- Writing
----------------------------------------------------------------------
-- An absence as the guild hears it: never the reason.
local function wire(a)
    return { id = a.id, key = a.key, from = a.from, to = a.to, by = a.by, changedAt = a.changedAt,
             endedAt = a.endedAt, endedBy = a.endedBy, officer = a.officer }
end

function Absences:_Publish(list)
    if not GuildOS.SyncService or #list == 0 then return end
    for i = 1, #list, self.BATCH do
        local batch = {}
        for j = i, math.min(i + self.BATCH - 1, #list) do batch[#batch + 1] = wire(list[j]) end
        GuildOS.SyncService:Publish(self.DOMAIN, "set", { list = batch }, { priority = "BULK" })
    end
end

local function stampAfter(held)
    return math.max(now(), (held and held.changedAt or 0) + 1)
end

-- Whether `key` has another absence on those days, whatever its state with the officers.
function Absences:_Overlaps(key, from, to, held)
    for _, a in ipairs(allOf(key)) do
        if a ~= held and not a.endedAt and a.from <= to and from <= a.to then return true end
    end
    return false
end

--- Declares my absence, or changes the one running or to come (`id`). The absence, or nil and why: "guild", "span",
--- "past", "ahead", "reason" or "overlap".
function Absences:Declare(from, to, reason, id)
    if not (GuildOS.IsOnGuildDB and GuildOS:IsOnGuildDB()) then return nil, "guild" end
    local why = Absences.Refusal(from, to, today())
    if why then return nil, why end
    if reason ~= nil then
        reason = GuildOS.SanitizeUserText and GuildOS:SanitizeUserText(reason, self.REASON_MAX) or reason
        if reason == "" then reason = nil end
        if reason and not Absences.IsLine(reason, self.REASON_MAX) then return nil, "reason" end
    end
    local me, s = myKey(), store()
    local held = id and s[id] or nil
    if held and (held.key ~= me or held.endedAt) then held = nil end
    -- Two absences of one person never overlap (the site refuses it too).
    if self:_Overlaps(me, from, to, held) then return nil, "overlap" end
    local a = { id = held and held.id or Absences.NewId(now()), key = me, from = from, to = to,
                by = myName(), reason = reason, changedAt = stampAfter(held) }
    s[a.id] = a
    changed()
    self:_Publish({ a })
    return a
end

--- Renews my absence `id`: a new one from the day after its end, as long as it was (at most MAX_DAYS).
function Absences:Renew(id)
    local held = store()[id]
    if not held or held.key ~= myKey() then return nil, "span" end
    local from = Absences.AddDays(held.to, 1)
    local to = Absences.AddDays(from, math.min(Absences.SpanDays(held.from, held.to), self.MAX_DAYS) - 1)
    return self:Declare(from, to, nil)
end

-- Ends `held`, as `officer` or as its own member.
local function finish(self, held, officer)
    local t = now()
    local a = {}
    for f, v in pairs(held) do a[f] = v end
    a.changedAt = stampAfter(held)
    a.endedAt, a.endedBy, a.officer = math.min(t, a.changedAt), myName(), officer or nil
    a.by = a.by or myName()   -- one of the site's goes up again: the site wants whoever wrote it
    store()[a.id] = a
    changed()
    self:_Publish({ a })
    return true
end

--- "I'm back": ends my own absence `id` now. Whether it did.
function Absences:EndMine(id)
    local held = store()[id]
    if not held or held.endedAt or not sameGroup(held.key, myKey()) then return false end
    return finish(self, held, false)
end

--- An officer ends somebody's absence early. Whether it did (false: not an officer, or none running by that id).
function Absences:EndFor(id)
    if not GuildOS:IsOfficer() then return false end
    local held = store()[id]
    if not held or held.endedAt then return false end
    return finish(self, held, true)
end

----------------------------------------------------------------------
-- An officer's OK
----------------------------------------------------------------------
local publishOk

-- An officer's answer to `a`, for the days it has now.
local function answer(a, yes)
    local held = okStore()[a.id]
    okStore()[a.id] = { ok = yes == true, from = a.from, to = a.to, by = myName(), at = math.max(now(), (held and held.at or 0) + 1) }
end

--- An officer turns the guild's "an absence needs an officer's OK" on or off. Whether it was taken. What was declared
--- before it was on is approved with it, by that officer: nobody away, nor the raids they were excused, loses it.
function Absences:SetNeedsOk(on)
    local s = GuildOS.db and GuildOS.db.settings
    if not s or not GuildOS:IsOfficer() then return false end
    local was = self:NeedsOk()
    s.absenceNeedsOk = on and true or nil
    s.absenceNeedsOkAt = math.max(now(), (s.absenceNeedsOkAt or 0) + 1)
    local ids = {}
    if on and not was then
        for id, a in pairs(store()) do
            if self:StateOf(a) == "waiting" then answer(a, true); ids[#ids + 1] = id end
        end
    end
    changed()
    self:PublishConfig()
    publishOk(self, ids)
    return true
end

--- To the guild: when it changes, and with the officers' settings (CommSystem:PublishOfficerConfig). Nothing where nobody ever set it.
function Absences:PublishConfig()
    local s = GuildOS.db and GuildOS.db.settings
    if not (s and s.absenceNeedsOkAt and GuildOS.SyncService and GuildOS:IsOfficer()) then return end
    GuildOS.SyncService:Publish(self.DOMAIN, "cfg", { need = s.absenceNeedsOk == true }, { rev = s.absenceNeedsOkAt })
end

function publishOk(self, ids)
    if not GuildOS.SyncService or #ids == 0 then return end
    for i = 1, #ids, self.BATCH do
        local batch = {}
        for j = i, math.min(i + self.BATCH - 1, #ids) do
            local r = okStore()[ids[j]]
            batch[#batch + 1] = { id = ids[j], ok = r.ok, from = r.from, to = r.to, by = r.by, at = r.at }
        end
        GuildOS.SyncService:Publish(self.DOMAIN, "ok", { list = batch }, { priority = "BULK" })
    end
end

--- An officer's answer to absence `id`, for the days it has now. Whether it was taken.
function Absences:Approve(id, yes)
    if not GuildOS:IsOfficer() then return false end
    local a = store()[id]
    if not a then return false end
    answer(a, yes)
    changed()
    publishOk(self, { id })
    return true
end

--- An officer writes down the absence of somebody who told them (on Discord, in a whisper), approved as it is written.
--- The absence, or nil and why: "officer", "guild", "span", "past", "ahead" or "overlap".
function Absences:DeclareFor(key, from, to)
    if not GuildOS:IsOfficer() then return nil, "officer" end
    if not (GuildOS.IsOnGuildDB and GuildOS:IsOnGuildDB()) then return nil, "guild" end
    local why = Absences.Refusal(from, to, today())
    if why then return nil, why end
    if self:_Overlaps(key, from, to) then return nil, "overlap" end
    local a = { id = Absences.NewId(now()), key = key, from = from, to = to, by = myName(), changedAt = now() }
    store()[a.id] = a
    changed()
    self:_Publish({ a })
    self:Approve(a.id, true)
    return a
end

-- An answer off the network, or nil.
local function cleanOk(raw, t)
    if type(raw) ~= "table" or not idOk(raw.id) or type(raw.ok) ~= "boolean" then return nil end
    if not Absences.SpanOk(raw.from, raw.to) or not isInt(raw.at, 1, t + SKEW) then return nil end
    return { ok = raw.ok, from = raw.from, to = raw.to, at = raw.at,
             by = Absences.IsLine(raw.by, Absences.NAME_MAX) and raw.by or nil }
end

-- The guild's setting ("cfg") and the officers' answers ("ok"), from an officer only; the newest stamp wins, a tie keeps
-- what is held.
function Absences:_OnOfficer(env)
    local t = now()
    if env.act == "cfg" then
        local s, at = GuildOS.db.settings, GuildOS.Finite(env.rev)
        if not at or at < 1 or type(env.data.need) ~= "boolean" then return end
        at = math.min(at, t + SKEW)
        if at <= (s.absenceNeedsOkAt or 0) then return end
        s.absenceNeedsOk, s.absenceNeedsOkAt = env.data.need or nil, at
        return changed()
    end
    local list, any = env.data.list, false
    if type(list) ~= "table" then return end
    for i = 1, math.min(#list, MAX_ITEMS) do
        local r = cleanOk(list[i], t)
        local held = r and okStore()[list[i].id]
        if r and (not held or r.at > held.at) then okStore()[list[i].id] = r; any = true end
    end
    if any then changed() end
end

----------------------------------------------------------------------
-- The guild's copies
----------------------------------------------------------------------
function Absences:OnSync(env, sender)
    local d = type(env) == "table" and type(env.data) == "table" and env.data or nil
    if not d or type(sender) ~= "string" or sender == "" then return end
    if GuildOS.IsOnGuildDB and not GuildOS:IsOnGuildDB() then return end
    local from = GuildOS.SenderKey and GuildOS:SenderKey(sender) or sender
    local officer = GuildOS.IsOfficerByName and GuildOS:IsOfficerByName(sender) or false
    if (env.act == "cfg" or env.act == "ok") and officer then return self:_OnOfficer(env) end
    if env.act ~= "set" then return end
    local list, t, s, any = d.list, now(), store(), false
    if type(list) ~= "table" then return end
    for i = 1, math.min(#list, MAX_ITEMS) do
        local raw = list[i]
        if type(raw) == "table" then
            raw.reason = nil   -- the guild never carries one
            local a = Absences.Clean(raw, t)
            if a then
                a.key = localKey(a.key)
                -- A member writes only for their own characters; an officer for anybody.
                if a.key and (officer or sameGroup(a.key, from)) and Absences.Merge(s, a, officer) then any = true end
            end
        end
    end
    if any then changed() end
end

--- My own absences to the guild, at login: a client that missed them gets them.
function Absences:PublishSelf()
    local me, list = myKey(), {}
    for _, a in pairs(GuildOS.db and GuildOS.db.absences or {}) do
        if sameGroup(a.key, me) then list[#list + 1] = a end
    end
    self:_Publish(list)
end

--- Every absence held and the officers' answers, for an officer's answer to a sync request (every login's, at most once
--- a BACKFILL_GAP; `force`, /gos sync, always): running, to come, or ended in the last RECENT. Another officer who was
--- offline when one was approved, or written down for somebody away, would otherwise still see a member to remove.
function Absences:Backfill(force)
    if not GuildOS:IsOfficer() then return end
    local t, list = now(), {}
    if not force and self._backfillAt and t - self._backfillAt < self.BACKFILL_GAP then return end
    self._backfillAt = t
    for _, a in pairs(GuildOS.db and GuildOS.db.absences or {}) do
        local _, untilT = Absences.Window(a)
        if untilT and untilT > t - self.RECENT then list[#list + 1] = a end
    end
    self:_Publish(list)
    self:PublishConfig()
    local ids = {}
    for _, a in ipairs(list) do if okStore()[a.id] then ids[#ids + 1] = a.id end end
    publishOk(self, ids)
end

--- The site's copies (GOSGILD1.absences), folded into the store by the same rule. An officer's end there is an
--- officer's copy. Whether anything changed.
function Absences:TakeSite(list)
    local Import = GuildOS.CompanionImport
    list = list or (Import and Import.Absences and Import:Absences()) or nil
    if type(list) ~= "table" then return false end
    local s, any = store(), false
    for _, a in ipairs(list) do
        if Absences.Merge(s, a, a.officer == true) then any = true end
    end
    if any then changed() end
    return any
end

--- Drops what is long over. The number dropped.
function Absences:Prune(t)
    local s = GuildOS.db and GuildOS.db.absences
    if not s then return 0 end
    t = t or now()
    local n = 0
    for id, a in pairs(s) do
        local _, untilT = Absences.Window(a)
        if not untilT or untilT < t - self.KEEP then
            s[id], okStore()[id] = nil, nil
            n = n + 1
        end
    end
    -- An answer to an absence this client never had.
    for id, r in pairs(okStore()) do if not s[id] and (r.at or 0) < t - self.KEEP then okStore()[id] = nil end end
    if n > 0 then changed() end
    return n
end

----------------------------------------------------------------------
-- Up to the site (GOSCOMP1.absences)
----------------------------------------------------------------------
--- The absences this client holds, the newest change first, at most EXPORT_MAX: running, to come or ended in the
--- last week. `own`: only my own characters' (the character's own pack). A reason only where this client wrote it.
function Absences:ForExport(own)
    local t, me, out = now(), myKey(), {}
    for _, a in pairs(GuildOS.db and GuildOS.db.absences or {}) do
        local _, untilT = Absences.Window(a)
        if untilT and untilT > t - 7 * DAY and (not own or sameGroup(a.key, me)) and a.by then
            out[#out + 1] = {
                id = a.id, key = a.key, from = a.from, to = a.to, by = a.by, reason = a.reason,
                changedAt = a.changedAt, endedAt = a.endedAt, endedBy = a.endedAt and a.endedBy or nil,
            }
        end
    end
    table.sort(out, function(a, b) return a.changedAt > b.changedAt end)
    for i = #out, self.EXPORT_MAX + 1, -1 do out[i] = nil end
    if #out == 0 then return nil end
    return out
end

function Absences:Revision() return revision end

function Absences:Initialize()
    store()
    if GuildOS.SyncService then
        GuildOS.SyncService:On(self.DOMAIN, function(env, sender) Absences:OnSync(env, sender) end)
    end
    self:Prune()
    if GuildOS.Compat and GuildOS.Compat.After then
        GuildOS.Compat.After(8, function() GuildOS:SafeCall(Absences.TakeSite, Absences) end)
        GuildOS.Compat.After(25, function() GuildOS:SafeCall(Absences.PublishSelf, Absences) end)
    end
end
