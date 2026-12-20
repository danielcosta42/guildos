----------------------------------------------------------------------
-- Guild OS - Recruitment Engagement
-- Officer-facing analytics data layer: who is actively recruiting, how
-- many invites they issued, and how many joins came from their OWN
-- invites, plus guild totals and a week-over-week trend.
--
-- Two sources, kept apart:
--   * self-reports (posts, invites, the joins of one's own invites): what a
--     client running Guild OS observes about ITSELF and syncs. A member without
--     Guild OS, or an invite made with /ginvite, never shows here.
--   * the guild's own record of who recruited whom: the game's Guild Log
--     (Modules/GuildEventLog.lua) names the inviter of each join and folds it
--     into the audit log's join line (RosterLog, `author`). Every member's
--     recruits come from there, whoever made the invite and with whatever
--     client. The log's invites, and this client's own "You have invited X"
--     line, are kept in db.recruitSeenInvites (NoteInvite).
-- The screen shows the greater of the two for invites and joins, never the sum.
--
-- Security: the sync is self-reported vanity data (a member can inflate
-- their OWN numbers, and no permission ever rides on it). The one guarantee
-- is that identity is bound to the comm ENVELOPE sender, never the payload
-- body: db.recruitStats is keyed by the envelope sender, so nobody can file
-- a report under someone else's name. Accepted only over GUILD, and every
-- incoming number is clamped to a sane ceiling so a hostile or corrupt
-- packet cannot break the officer UI. Same rules as LFGBoard/RECRUIT_INFO.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local RecruitEngagement = {}
GuildOS.RecruitEngagement = RecruitEngagement
local LibSerialize = LibStub("GuildOS-LibSerialize")

local DAY         = 86400
local WEEK        = 7 * DAY          -- 604800: this-week window
local KEEP        = 14 * DAY         -- 1209600: prune posts/invites/joins and stats entries older than this
local JOIN_WINDOW = 1800             -- 30 min: pending-invite lifetime and the join-match window
local DAILY_MAX   = 500              -- per-day count ceiling on receipt
local PREV_MAX    = 5000             -- prev-week total ceiling on receipt
local STALE       = 86400            -- a row is "stale" when its report is older than this
local LOG_AGE     = 90 * DAY         -- the audit log's and the game log's reach: the "Recruited" total
local SAME_JOIN   = 2 * 3600         -- two join lines of one member this close (or within their `tol`) are one join
local SEEN_CAP    = 1000             -- invites kept in db.recruitSeenInvites
RecruitEngagement.LOG_AGE = LOG_AGE

----------------------------------------------------------------------
-- Pure helpers (unit tested; take an explicit `now`, touch no db/time/comm)
----------------------------------------------------------------------

-- Count timestamps whose AGE (now - ts) falls in the half-open window
-- [toSecAgo, fromSecAgo). fromSecAgo is the far (older) bound, toSecAgo the
-- near (newer) bound. This week = (list, now, WEEK, 0); prev week =
-- (list, now, KEEP, WEEK). The boundaries are chosen so a ts exactly 7 days
-- old lands in prev, never double-counted in this week.
function RecruitEngagement:_CountSince(list, now, fromSecAgo, toSecAgo)
    now = now or 0
    fromSecAgo = fromSecAgo or 0
    toSecAgo = toSecAgo or 0
    local n = 0
    for _, ts in ipairs(list or {}) do
        local age = now - ts
        if age >= toSecAgo and age < fromSecAgo then
            n = n + 1
        end
    end
    return n
end

-- Daily counts for the last 7 days as a 7-element array. Index 1 = today
-- (age 0..<1 day), index 7 = 6 days ago. A ts in the future (clock skew)
-- clamps into today so it can never produce a negative/zero index. sum of
-- the array equals _CountSince(list, now, WEEK, 0), by construction.
function RecruitEngagement:_Bucketize(list, now)
    now = now or 0
    local b = { 0, 0, 0, 0, 0, 0, 0 }
    for _, ts in ipairs(list or {}) do
        local age = now - ts
        if age < 0 then age = 0 end
        local idx = math.floor(age / DAY) + 1
        if idx >= 1 and idx <= 7 then
            b[idx] = b[idx] + 1
        end
    end
    return b
end

-- Was `short` invited by THIS client within `window` seconds of `now`?
-- Pins the join-credit rule: a join is only credited when a matching pending
-- invite exists and is still in window. Inclusive upper bound so an invite
-- exactly `window` old still matches (prune uses a strict >, so the two agree).
function RecruitEngagement:_MatchJoin(pending, short, now, window)
    if not pending or not short then return false end
    local ts = pending[short]
    if not ts then return false end
    return (now - ts) <= (window or 0)
end

-- Clamp one self-reported count to a non-negative integer in [0, ceiling].
-- nil / NaN / non-number / negative all collapse to 0; anything over the
-- ceiling is capped. This is the whole defence against a hostile packet
-- driving the officer UI with absurd numbers.
function RecruitEngagement:_ClampCount(n, ceiling)
    n = tonumber(n)
    if not n or n ~= n then return 0 end   -- nil / not a number / NaN
    if n < 0 then return 0 end
    ceiling = ceiling or 0
    if n > ceiling then return ceiling end
    return math.floor(n)
end

-- Sanitize a claimed daily array into exactly 7 clamped counts. A non-array
-- (or a forged 10000-entry array) becomes seven zeros / is read only at
-- 1..7, so the stored shape is always fixed-size regardless of the payload.
function RecruitEngagement:_SanitizeDaily(arr, ceiling)
    if type(arr) ~= "table" then arr = {} end
    local out = {}
    for i = 1, 7 do
        out[i] = self:_ClampCount(arr[i], ceiling)
    end
    return out
end

-- Turn a received packet into the entry we store. Pure (explicit `now`), so
-- a self test pins the clamp without comm/db. Every count is clamped; `last`
-- is a timestamp clamped to [0, now] (a forged far-future stamp cannot make
-- a member look permanently active); `part` defaults to participating unless
-- an explicit false was sent (opt-out semantics). receivedAt = now.
function RecruitEngagement:_SanitizeStats(p, now)
    now = now or 0
    if type(p) ~= "table" then p = {} end
    local d  = type(p.daily) == "table" and p.daily or {}
    local pv = type(p.prev) == "table" and p.prev or {}
    local last = tonumber(p.last)
    if not last or last ~= last or last < 0 then
        last = 0
    elseif last > now then
        last = now
    end
    return {
        daily = {
            posts   = self:_SanitizeDaily(d.posts, DAILY_MAX),
            invites = self:_SanitizeDaily(d.invites, DAILY_MAX),
            joins   = self:_SanitizeDaily(d.joins, DAILY_MAX),
        },
        prev = {
            posts   = self:_ClampCount(pv.posts, PREV_MAX),
            invites = self:_ClampCount(pv.invites, PREV_MAX),
            joins   = self:_ClampCount(pv.joins, PREV_MAX),
        },
        part = p.part ~= false,
        last = last,
        receivedAt = now,
    }
end

-- Drop timestamps older than maxAge, preserving order. Returns a new list.
function RecruitEngagement:_PruneList(list, now, maxAge)
    now = now or 0
    local out = {}
    for _, ts in ipairs(list or {}) do
        if (now - ts) <= maxAge then out[#out + 1] = ts end
    end
    return out
end

-- Drop pending invites older than `window` (they can no longer match a join).
-- Returns a new map.
function RecruitEngagement:_PrunePending(pending, now, window)
    now = now or 0
    local out = {}
    for short, ts in pairs(pending or {}) do
        if (now - ts) <= window then out[short] = ts end
    end
    return out
end

-- Drop stored member reports whose receivedAt is older than KEEP (the member
-- went quiet or left). Mutates store in place; returns how many were removed.
function RecruitEngagement:_PruneStore(store, now)
    if not store then return 0 end
    now = now or 0
    local removed = 0
    for k, e in pairs(store) do
        local recv = (type(e) == "table" and tonumber(e.receivedAt)) or 0
        if (now - recv) > KEEP then
            store[k] = nil
            removed = removed + 1
        end
    end
    return removed
end

-- Which window a timestamp falls in at `now`: "week" (age under 7 days), "prev" (7 to 14 days), "old" (14 to
-- LOG_AGE days) or nil (older, or no time). A time in the future (clock skew) counts as now.
local function windowOf(ts, now)
    ts = tonumber(ts)
    if not ts then return nil end
    local age = now - ts
    if age < 0 then age = 0 end
    if age < WEEK then return "week" end
    if age < KEEP then return "prev" end
    if age <= LOG_AGE then return "old" end
    return nil
end

local function tally(map, key, ts, now, w)
    local c = map[key]
    if not c then
        c = { week = 0, prev = 0, total = 0, last = 0, daily = { 0, 0, 0, 0, 0, 0, 0 } }
        map[key] = c
    end
    if w == "week" then
        c.week = c.week + 1
        local age = math.max(0, now - ts)
        local idx = math.floor(age / DAY) + 1
        if idx >= 1 and idx <= 7 then c.daily[idx] = c.daily[idx] + 1 end
    elseif w == "prev" then
        c.prev = c.prev + 1
    end
    c.total = c.total + 1
    if ts > c.last then c.last = ts end
end

-- Who recruited whom, from the audit log's lines (RosterLog's store, any order). A recruit is a "join" line
-- that names an inviter (`author`): the game's Guild Log folded the invite into it (GuildEventLog). Each
-- member's join counts once: two join lines of the same member within SAME_JOIN (or the wider `tol` an
-- approximate line carries) are the same join, credited to the first inviter met. A member who left and was
-- recruited again later counts again. `keyOf(name)` turns the inviter's name into the row's key (identity
-- when nil). Pure. Returns { [key] = { week, prev, total, last, daily } }, and whether any line named an
-- inviter at all (`known`, even an older one).
function RecruitEngagement:_Recruits(events, now, keyOf)
    now = now or 0
    keyOf = keyOf or function(n) return n end
    local joins = {}
    for _, e in ipairs(events or {}) do
        if type(e) == "table" and e.action == "join" and type(e.author) == "string" and e.author ~= ""
            and type(e.target) == "string" and e.target ~= "" and e.author ~= e.target and tonumber(e.timestamp) then
            joins[#joins + 1] = e
        end
    end
    table.sort(joins, function(a, b)
        if a.timestamp ~= b.timestamp then return a.timestamp < b.timestamp end
        return tostring(a.id or "") < tostring(b.id or "")
    end)
    local out, seen, known = {}, {}, #joins > 0
    for _, e in ipairs(joins) do
        local ts = tonumber(e.timestamp)
        local tol = math.max(SAME_JOIN, tonumber(e.tol) or 0)
        local prior = seen[e.target]
        local dup = false
        for _, p in ipairs(prior or {}) do
            if math.abs(ts - p.ts) <= math.max(tol, p.tol) then dup = true; break end
        end
        if not dup then
            prior = prior or {}
            prior[#prior + 1] = { ts = ts, tol = tol }
            seen[e.target] = prior
            local w = windowOf(ts, now)
            local key = w and keyOf(e.author)
            if key then tally(out, key, ts, now, w) end
        end
    end
    return out, known
end

-- Invites seen in the game's Guild Log or in this client's own "You have invited X" line (db.recruitSeenInvites:
-- { by, target, t, tol }), counted per inviter like _Recruits. Pure.
function RecruitEngagement:_SeenInvites(list, now, keyOf)
    now = now or 0
    keyOf = keyOf or function(n) return n end
    local out = {}
    for _, inv in ipairs(list or {}) do
        if type(inv) == "table" and type(inv.by) == "string" and inv.by ~= "" and tonumber(inv.t) then
            local w = windowOf(inv.t, now)
            local key = w and keyOf(inv.by)
            if key then tally(out, key, tonumber(inv.t), now, w) end
        end
    end
    return out
end

-- Adds one invite to `list` unless it is already there: the same inviter and member within the wider of the
-- two tolerances (the Guild Log says "N hours ago", so the same invite comes back at every login a little
-- apart, and the system line of the invite this client made comes before the log's copy). Drops what is older
-- than LOG_AGE and keeps the newest SEEN_CAP. Pure on `list`. True when added.
function RecruitEngagement:_AddSeenInvite(list, inv, now)
    if type(list) ~= "table" or type(inv) ~= "table" then return false end
    local by, target, t = inv.by, inv.target, tonumber(inv.t)
    if type(by) ~= "string" or by == "" or type(target) ~= "string" or target == "" or not t then return false end
    now = now or t
    if now - t > LOG_AGE then return false end
    local tol = math.max(SAME_JOIN, tonumber(inv.tol) or 0)
    for _, e in ipairs(list) do
        if e.by == by and e.target == target and math.abs((tonumber(e.t) or 0) - t) <= math.max(tol, tonumber(e.tol) or 0) then
            return false
        end
    end
    list[#list + 1] = { by = by, target = target, t = math.floor(t), tol = tol }
    for i = #list, 1, -1 do
        if now - (tonumber(list[i].t) or 0) > LOG_AGE then table.remove(list, i) end
    end
    if #list > SEEN_CAP then
        table.sort(list, function(a, b) return (a.t or 0) < (b.t or 0) end)
        while #list > SEEN_CAP do table.remove(list, 1) end
    end
    return true
end

-- Aggregate a fake-able store into the shape the officer UI renders. Pure
-- (explicit store + now + evidence) so a self test pins the sums/sort/conversion.
--   store: the self-reports (db.recruitStats, plus the viewer's own).
--   ev (optional): { recruits = _Recruits' map, invites = _SeenInvites' map, known = any inviter seen }.
--   rows: one per member who reported or whom the guild log credits { key, name, part, reported,
--         posts7, invites7, joins7, joinsPrev, recruited, dailyInvites, dailyJoins (7-arrays), last,
--         stale }. invites7 and joins7 are the greater of the self-report and the guild log's, never the
--         sum; recruited is the log's total over LOG_AGE (at least the self-reported joins of 14 days).
--         Sorted recruited desc, then joins7 desc, then posts7 desc, then key asc (a total order so rows
--         never swap places between repaints).
--   totals: { posts7, invites7, joins7, postsPrev, invitesPrev, joinsPrev, recruited, conv = joins7/invites7
--         (0 without invites, at most 1), top = up to 3 { name, recruited }, known }.
function RecruitEngagement:_Aggregate(store, now, ev)
    now = now or 0
    ev = ev or {}
    local recruits, seenInv = ev.recruits or {}, ev.invites or {}
    local function sumArr(a)
        local s = 0
        for i = 1, 7 do s = s + (tonumber(a and a[i]) or 0) end
        return s
    end
    local zero = { week = 0, prev = 0, total = 0, last = 0, daily = { 0, 0, 0, 0, 0, 0, 0 } }
    local rows = {}
    local totals = {
        posts7 = 0, invites7 = 0, joins7 = 0,
        postsPrev = 0, invitesPrev = 0, joinsPrev = 0, recruited = 0, conv = 0,
        top = {}, known = ev.known and true or false,
    }
    local keys = {}
    for key, e in pairs(store or {}) do if type(e) == "table" then keys[key] = true end end
    for key in pairs(recruits) do keys[key] = true end
    for key in pairs(seenInv) do keys[key] = true end
    for key in pairs(keys) do
        local e = store and store[key]
        local reported = type(e) == "table"
        e = reported and e or {}
        local d = e.daily or {}
        local prev = e.prev or {}
        local rc, si = recruits[key] or zero, seenInv[key] or zero
        local posts7     = sumArr(d.posts)
        local invites7   = math.max(sumArr(d.invites), si.week)
        local invitesPrv = math.max(tonumber(prev.invites) or 0, si.prev)
        local selfJoins7 = sumArr(d.joins)
        local selfJoinsP = tonumber(prev.joins) or 0
        local joins7     = math.max(selfJoins7, rc.week)
        local joinsPrev  = math.max(selfJoinsP, rc.prev)
        local recruited  = math.max(rc.total, selfJoins7 + selfJoinsP)
        local dailyJoins = {}
        for i = 1, 7 do dailyJoins[i] = math.max(tonumber(d.joins and d.joins[i]) or 0, rc.daily[i] or 0) end
        local recv = tonumber(e.receivedAt) or 0
        rows[#rows + 1] = {
            key          = key,
            name         = key:match("^([^-]+)") or key,
            part         = e.part ~= false,
            reported     = reported,
            posts7       = posts7,
            invites7     = invites7,
            joins7       = joins7,
            joinsPrev    = joinsPrev,
            recruited    = recruited,
            dailyInvites = d.invites or { 0, 0, 0, 0, 0, 0, 0 },
            dailyJoins   = dailyJoins,
            last         = math.max(tonumber(e.last) or 0, rc.last, si.last),
            stale        = reported and (now - recv) > STALE or false,
        }
        totals.posts7      = totals.posts7 + posts7
        totals.invites7    = totals.invites7 + invites7
        totals.joins7      = totals.joins7 + joins7
        totals.postsPrev   = totals.postsPrev + (tonumber(prev.posts) or 0)
        totals.invitesPrev = totals.invitesPrev + invitesPrv
        totals.joinsPrev   = totals.joinsPrev + joinsPrev
        totals.recruited   = totals.recruited + recruited
    end
    if totals.invites7 > 0 then
        totals.conv = math.min(1, totals.joins7 / totals.invites7)
    end
    table.sort(rows, function(a, b)
        if a.recruited ~= b.recruited then return a.recruited > b.recruited end
        if a.joins7 ~= b.joins7 then return a.joins7 > b.joins7 end
        if a.posts7 ~= b.posts7 then return a.posts7 > b.posts7 end
        return a.key < b.key
    end)
    for _, r in ipairs(rows) do
        if #totals.top >= 3 or r.recruited <= 0 then break end
        totals.top[#totals.top + 1] = { name = r.name, recruited = r.recruited }
    end
    return { rows = rows, totals = totals }
end

----------------------------------------------------------------------
-- Layer 1: local self-tracking (db.myRecruitStats, this client only)
----------------------------------------------------------------------
function RecruitEngagement:_Stats()
    GuildOS.db.myRecruitStats = GuildOS.db.myRecruitStats or {}
    local s = GuildOS.db.myRecruitStats
    s.posts   = s.posts   or {}
    s.invites = s.invites or {}
    s.joins   = s.joins   or {}
    s.pending = s.pending or {}
    return s
end

function RecruitEngagement:_PruneLocal(now)
    now = now or time()
    local s = self:_Stats()
    s.posts   = self:_PruneList(s.posts, now, KEEP)
    s.invites = self:_PruneList(s.invites, now, KEEP)
    s.joins   = self:_PruneList(s.joins, now, KEEP)
    s.pending = self:_PrunePending(s.pending, now, JOIN_WINDOW)
end

-- One successful recruitment send (called from DoSendRecruitmentMessage).
function RecruitEngagement:RecordPost()
    local s = self:_Stats()
    local now = time()
    s.posts[#s.posts + 1] = now
    self:_PruneLocal(now)
end

-- One GuildInvite THIS client issued. Records the invite and opens a pending
-- match keyed by the short name, so a later join can be credited.
function RecruitEngagement:RecordInvite(name)
    local s = self:_Stats()
    local now = time()
    s.invites[#s.invites + 1] = now
    local short = (type(name) == "string") and (name:match("^([^-]+)") or name) or nil
    if short and short ~= "" then s.pending[short] = now end
    self:_PruneLocal(now)
end

-- A detected guild join. Credits a join ONLY when this client has an in-window
-- pending invite for that name (no pending -> no credit, per the honesty rule).
-- Clears the pending on a match so a duplicate system message cannot double-count.
function RecruitEngagement:RecordJoin(name)
    local s = self:_Stats()
    local now = time()
    local short = (type(name) == "string") and (name:match("^([^-]+)") or name) or nil
    local matched = false
    if short and self:_MatchJoin(s.pending, short, now, JOIN_WINDOW) then
        s.joins[#s.joins + 1] = now
        s.pending[short] = nil
        matched = true
    end
    self:_PruneLocal(now)
    return matched
end

-- An invite the guild's record shows: one of the game's Guild Log (GuildEventLog:Merge, any member's) or this
-- client's own "You have invited X to join your guild." line (a /ginvite, the game's menus, or Guild OS).
-- `by` and `target` as the audit log spells names (RosterLog:_NormShort), `t` a server time, `tol` how far
-- it may be off. Kept 90 days in db.recruitSeenInvites; the same invite seen twice is one.
function RecruitEngagement:NoteInvite(by, target, t, tol)
    if not GuildOS.db then return false end
    GuildOS.db.recruitSeenInvites = GuildOS.db.recruitSeenInvites or {}
    local now = GetServerTime and GetServerTime() or time()
    local added = self:_AddSeenInvite(GuildOS.db.recruitSeenInvites,
        { by = by, target = target, t = t or now, tol = tol }, now)
    if added and GuildOS.recruitEngagementRefresh then GuildOS:SafeCall(GuildOS.recruitEngagementRefresh) end
    return added
end

-- "You have invited X to join your guild.": the game's only word that this client's invite went, whoever
-- sent it (/ginvite, a right-click, Guild OS). A secret line, or none, is nothing.
function RecruitEngagement:_OnSystem(msg)
    if type(msg) ~= "string" or GuildOS.Compat.IsSecret(msg) or not ERR_GUILD_INVITE_S then return end
    local args = GuildOS:MatchFormat(msg, ERR_GUILD_INVITE_S)
    local name = args and args[1]
    if not name or name == "" then return end
    local RL = GuildOS.RosterLog
    local norm = function(n) return (RL and RL._NormShort) and RL:_NormShort(n) or n end
    self:NoteInvite(norm(GuildOS.Compat.PlayerName()), norm(name))
end

----------------------------------------------------------------------
-- Layer 2: sync (CommSystem RECRUIT_STATS)
----------------------------------------------------------------------

-- This client's own self-report: what BroadcastStats sends, and what the screen shows for
-- the viewer (GetAggregate).
function RecruitEngagement:_OwnPacket(now)
    self:_PruneLocal(now)
    local s = self:_Stats()
    local function lastOf(list) return (#list > 0) and list[#list] or 0 end
    local last = math.max(lastOf(s.posts), lastOf(s.invites), lastOf(s.joins))
    local part = true
    if GuildOS.Recruitment and GuildOS.Recruitment.IsParticipating then
        part = GuildOS.Recruitment:IsParticipating()
    end
    local packet = {
        daily = {
            posts   = self:_Bucketize(s.posts, now),
            invites = self:_Bucketize(s.invites, now),
            joins   = self:_Bucketize(s.joins, now),
        },
        prev = {
            posts   = self:_CountSince(s.posts, now, KEEP, WEEK),
            invites = self:_CountSince(s.invites, now, KEEP, WEEK),
            joins   = self:_CountSince(s.joins, now, KEEP, WEEK),
        },
        part = part,
        last = last,
    }
    return packet
end

-- Derive and broadcast this client's compact self-report over GUILD.
-- Answered from CommSystem:HandleRequest (login + periodic pull), so an
-- officer logging in converges on a fresh picture. Small; no throttle need.
function RecruitEngagement:BroadcastStats()
    if not GuildOS.CommSystem or not IsInGuild() then return end
    GuildOS.CommSystem:SendMessage(GuildOS.CommSystem.MSG_TYPES.RECRUIT_STATS,
        LibSerialize:Serialize(self:_OwnPacket(time())))
end

-- Incoming self-report. Identity is the ENVELOPE sender (never the payload):
-- the entry is keyed by the sender's short-Realm key, so a member can only
-- ever file under their own name. Accepted only over GUILD. Only officers
-- store (members drop it). Every number is clamped in _SanitizeStats.
function RecruitEngagement:HandleStats(sender, data, channel)
    if channel ~= "GUILD" then return end
    if not sender then return end
    if not (GuildOS.IsOfficer and GuildOS:IsOfficer()) then return end
    local ok, p = LibSerialize:Deserialize(data)
    if not ok or type(p) ~= "table" then return end
    local now = time()
    local entry = self:_SanitizeStats(p, now)
    -- The roster's key of the sender: on WoW: Forever "Chehul-Costa" is "Chehul Costa" (audit N12).
    local key = GuildOS:SenderKey(sender)
    if not key then return end
    GuildOS.db.recruitStats = GuildOS.db.recruitStats or {}
    GuildOS.db.recruitStats[key] = entry
    self:_PruneStore(GuildOS.db.recruitStats, now)
    if GuildOS.recruitEngagementRefresh then GuildOS.recruitEngagementRefresh() end
end

----------------------------------------------------------------------
-- Layer 3: aggregate for the UI (thin wrapper over the pure _Aggregate)
----------------------------------------------------------------------
function RecruitEngagement:GetAggregate(now)
    now = now or time()
    local store = {}
    for key, entry in pairs((GuildOS.db and GuildOS.db.recruitStats) or {}) do store[key] = entry end
    -- My own numbers from here, never from the wire: CommSystem drops my own messages, so a
    -- report that relied on the echo never arrived on Anniversary, and on WoW: Forever
    -- stopped arriving the day PlayerName learned the surname (issue #51). Shown, not stored.
    if GuildOS.db then
        local me = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName(), GetRealmName())
        if me then store[me] = self:_SanitizeStats(self:_OwnPacket(now), now) end
    end
    -- Who recruited whom, from the guild's record: the audit log's joins with their inviter, and the invites
    -- the game's log and this client saw. A name there is the audit log's spelling; its row is the roster's key.
    local keyOf = function(n) return GuildOS:KeyOfRosterName(n) end
    local rl = GuildOS.db and GuildOS.db.rosterLog
    local recruits, known = self:_Recruits(rl and rl.events, now, keyOf)
    local invites = self:_SeenInvites(GuildOS.db and GuildOS.db.recruitSeenInvites, now, keyOf)
    local agg = self:_Aggregate(store, now, { recruits = recruits, invites = invites, known = known })
    -- No inviter anywhere and no guild log to read on this client: the recruit columns would be zeros that
    -- look like data. The screen says so instead.
    agg.totals.noLog = not known and not GuildOS.Compat.HasGuildEventLog()
    return agg
end

----------------------------------------------------------------------
-- Init
----------------------------------------------------------------------
function RecruitEngagement:Initialize()
    GuildOS.db.recruitStats = GuildOS.db.recruitStats or {}
    GuildOS.db.recruitSeenInvites = GuildOS.db.recruitSeenInvites or {}
    self:_Stats()
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_SYSTEM")
    f:SetScript("OnEvent", function(_, _, msg) GuildOS:SafeCall(RecruitEngagement._OnSystem, RecruitEngagement, msg) end)
    local now = time()
    self:_PruneLocal(now)
    self:_PruneStore(GuildOS.db.recruitStats, now)
    self:_RegisterTests()
end

----------------------------------------------------------------------
-- Self tests (pure helpers only; no db/time/comm touched)
----------------------------------------------------------------------
function RecruitEngagement:_RegisterTests()
    if not GuildOS.SelfTest then return end
    local S = GuildOS.SelfTest

    S:Register("recruiteng.count_since", function()
        local now = 2000000
        -- fresh, 3d, 8d, 20d, exactly-7d
        local list = { now, now - 3 * DAY, now - 8 * DAY, now - 20 * DAY, now - 7 * DAY }
        -- this week [0, 7d): fresh + 3d
        if RecruitEngagement:_CountSince(list, now, WEEK, 0) ~= 2 then return false, "this-week window" end
        -- prev week [7d, 14d): 8d + exactly-7d (7d lands in prev, not this week)
        if RecruitEngagement:_CountSince(list, now, KEEP, WEEK) ~= 2 then return false, "prev window" end
        if RecruitEngagement:_CountSince({}, now, WEEK, 0) ~= 0 then return false, "empty list" end
        return true
    end)

    S:Register("recruiteng.bucketize", function()
        local now = 2000000
        local list = { now, now - 100, now - DAY - 5, now - 6 * DAY, now - 7 * DAY, now - 20 * DAY }
        local b = RecruitEngagement:_Bucketize(list, now)
        if #b ~= 7 then return false, "seven buckets" end
        if b[1] ~= 2 then return false, "today holds fresh + 100s" end
        if b[2] ~= 1 then return false, "yesterday bucket" end
        if b[7] ~= 1 then return false, "sixth-day bucket" end
        if b[3] ~= 0 or b[4] ~= 0 or b[5] ~= 0 or b[6] ~= 0 then return false, "empty middle buckets" end
        local s = 0
        for i = 1, 7 do s = s + b[i] end
        if s ~= 4 then return false, "7d/20d fall outside the window" end
        local fb = RecruitEngagement:_Bucketize({ now + 500 }, now)
        if fb[1] ~= 1 then return false, "future ts clamps into today" end
        return true
    end)

    S:Register("recruiteng.match_join", function()
        local pending = { Ann = 1000, Bob = 500 }
        if not RecruitEngagement:_MatchJoin(pending, "Ann", 1000 + JOIN_WINDOW, JOIN_WINDOW) then
            return false, "exactly in-window matches"
        end
        if RecruitEngagement:_MatchJoin(pending, "Ann", 1000 + JOIN_WINDOW + 1, JOIN_WINDOW) then
            return false, "one second past misses"
        end
        if not RecruitEngagement:_MatchJoin(pending, "Bob", 600, JOIN_WINDOW) then
            return false, "well inside matches"
        end
        if RecruitEngagement:_MatchJoin(pending, "Cara", 600, JOIN_WINDOW) then
            return false, "never-invited name misses"
        end
        if RecruitEngagement:_MatchJoin(nil, "Ann", 600, JOIN_WINDOW) then return false, "nil pending" end
        if RecruitEngagement:_MatchJoin(pending, nil, 600, JOIN_WINDOW) then return false, "nil short" end
        return true
    end)

    S:Register("recruiteng.prune", function()
        local now = 2000000
        local kept = RecruitEngagement:_PruneList({ now, now - 10 * DAY, now - 15 * DAY }, now, KEEP)
        if #kept ~= 2 then return false, "list prune count" end
        if kept[1] ~= now or kept[2] ~= now - 10 * DAY then return false, "order kept, 15d dropped" end
        local pk = RecruitEngagement:_PrunePending(
            { Ann = now - 100, Bob = now - (JOIN_WINDOW + 10) }, now, JOIN_WINDOW)
        if pk.Ann ~= now - 100 then return false, "fresh pending kept" end
        if pk.Bob ~= nil then return false, "stale pending dropped" end
        local store = { ["A-R"] = { receivedAt = now - 5 * DAY }, ["B-R"] = { receivedAt = now - 15 * DAY } }
        local removed = RecruitEngagement:_PruneStore(store, now)
        if removed ~= 1 or store["A-R"] == nil or store["B-R"] ~= nil then return false, "store prune" end
        return true
    end)

    S:Register("recruiteng.clamp", function()
        if RecruitEngagement:_ClampCount(5, 500) ~= 5 then return false, "in range kept" end
        if RecruitEngagement:_ClampCount(-3, 500) ~= 0 then return false, "negative -> 0" end
        if RecruitEngagement:_ClampCount(9999, 500) ~= 500 then return false, "over ceiling clamped" end
        if RecruitEngagement:_ClampCount(3.9, 500) ~= 3 then return false, "floored to int" end
        if RecruitEngagement:_ClampCount("nope", 500) ~= 0 then return false, "garbage -> 0" end
        if RecruitEngagement:_ClampCount(nil, 500) ~= 0 then return false, "nil -> 0" end
        local nan = math.huge - math.huge
        if RecruitEngagement:_ClampCount(nan, 500) ~= 0 then return false, "NaN -> 0" end
        return true
    end)

    S:Register("recruiteng.sanitize", function()
        local now = 2000000
        local hostile = {
            daily = {
                posts   = { 9999, -5, 3, 0, 0, 0, 0 },
                invites = { 1, 2, 3, 4, 5, 6, 7 },
                joins   = "not a table",
            },
            prev = { posts = 999999, invites = -10, joins = 4 },
            part = false,
            last = now + 999999,
        }
        local e = RecruitEngagement:_SanitizeStats(hostile, now)
        if e.daily.posts[1] ~= 500 or e.daily.posts[2] ~= 0 or e.daily.posts[3] ~= 3 then
            return false, "daily clamp"
        end
        if #e.daily.joins ~= 7 or e.daily.joins[1] ~= 0 then return false, "bad daily -> seven zeros" end
        if e.prev.posts ~= 5000 or e.prev.invites ~= 0 or e.prev.joins ~= 4 then return false, "prev clamp" end
        if e.part ~= false then return false, "explicit false opts out" end
        if e.last ~= now then return false, "far-future last clamped to now" end
        if e.receivedAt ~= now then return false, "receivedAt stamped" end
        local g = RecruitEngagement:_SanitizeStats("garbage", now)
        if g.prev.posts ~= 0 or #g.daily.invites ~= 7 or g.part ~= true then return false, "garbage defaults" end
        return true
    end)

    S:Register("recruiteng.aggregate", function()
        local now = 2000000
        local store = {
            ["Ann-R"] = {
                daily = { posts = { 1, 1, 0, 0, 0, 0, 0 }, invites = { 2, 0, 0, 0, 0, 0, 0 }, joins = { 1, 0, 0, 0, 0, 0, 0 } },
                prev = { posts = 3, invites = 4, joins = 1 },
                part = true, last = now - 100, receivedAt = now - 10,
            },
            ["Bob-R"] = {
                daily = { posts = { 5, 0, 0, 0, 0, 0, 0 }, invites = { 1, 1, 0, 0, 0, 0, 0 }, joins = { 0, 0, 0, 0, 0, 0, 0 } },
                prev = { posts = 0, invites = 2, joins = 0 },
                part = false, last = now - 5000, receivedAt = now - 2 * DAY,
            },
        }
        local agg = RecruitEngagement:_Aggregate(store, now)
        local t = agg.totals
        if t.posts7 ~= 7 then return false, "posts7 total" end
        if t.invites7 ~= 4 then return false, "invites7 total" end
        if t.joins7 ~= 1 then return false, "joins7 total" end
        if t.postsPrev ~= 3 then return false, "postsPrev total" end
        if t.invitesPrev ~= 6 then return false, "invitesPrev total" end
        if t.joinsPrev ~= 1 then return false, "joinsPrev total" end
        if math.abs(t.conv - 0.25) > 1e-9 then return false, "conversion joins7/invites7" end
        if #agg.rows ~= 2 then return false, "row count" end
        -- No guild log here: Ann's own reported join is her recruit, and it sorts her first.
        if agg.rows[1].name ~= "Ann" or agg.rows[2].name ~= "Bob" then return false, "sorted recruited desc" end
        if agg.rows[1].recruited ~= 2 then return false, "self-reported joins of 14 days are the floor" end
        if agg.rows[2].part ~= false then return false, "participation carried" end
        if agg.rows[2].stale ~= true then return false, "Bob report stale" end
        if agg.rows[1].stale ~= false then return false, "Ann report fresh" end
        if agg.rows[1].dailyInvites[1] ~= 2 then return false, "dailyInvites passthrough" end
        if not agg.rows[1].reported then return false, "a self-report is a reported row" end
        local empty = RecruitEngagement:_Aggregate({}, now)
        if empty.totals.conv ~= 0 or #empty.rows ~= 0 then return false, "empty aggregate is safe" end
        return true
    end)

    -- The audit log's joins with an inviter: the guild's record of who recruited whom (synthetic names).
    S:Register("recruiteng.recruits", function()
        local now = 20000000
        local events = {
            { action = "join", target = "Newa", author = "Ivo", timestamp = now - 3600, id = "a" },
            -- the same join twice (the game's line, then the log's approximate copy): one recruit
            { action = "join", target = "Newa", author = "Ivo", timestamp = now - 5000, approx = true, tol = 7200, id = "b" },
            { action = "join", target = "Newb", author = "Ivo", timestamp = now - 8 * DAY, id = "c" },
            { action = "join", target = "Newc", author = "Pia", timestamp = now - 40 * DAY, id = "d" },
            { action = "join", target = "Newd", timestamp = now - DAY, id = "e" },                -- no inviter: nobody's
            { action = "leave", target = "Newe", author = "Ivo", timestamp = now - DAY, id = "f" },
            { action = "join", target = "Newf", author = "Ivo", timestamp = now - 100 * DAY, id = "g" },  -- past 90 days
            -- left and recruited again a month later: a second recruit
            { action = "join", target = "Newc", author = "Ivo", timestamp = now - 5 * DAY, id = "h" },
        }
        local r, known = RecruitEngagement:_Recruits(events, now)
        if not known then return false, "an inviter was seen" end
        local ivo, pia = r.Ivo, r.Pia
        if not ivo or ivo.week ~= 2 then return false, "Ivo: two recruits this week, the duplicate once" end
        if ivo.prev ~= 1 then return false, "Ivo: one last week" end
        if ivo.total ~= 3 then return false, "Ivo: three in 90 days, the 100-day one out" end
        if ivo.daily[1] ~= 1 or ivo.daily[6] ~= 1 then return false, "Ivo: by day" end
        if not pia or pia.week ~= 0 or pia.prev ~= 0 or pia.total ~= 1 then return false, "Pia: one, 40 days ago" end
        if r.Newd ~= nil then return false, "a join without inviter credits nobody" end
        local keyed = RecruitEngagement:_Recruits(events, now, function(n) return n .. "-Realm" end)
        if not keyed["Ivo-Realm"] or keyed.Ivo then return false, "keyOf names the row" end
        local _, none = RecruitEngagement:_Recruits({ { action = "join", target = "X", timestamp = now } }, now)
        if none then return false, "no inviter anywhere: not known" end
        return true
    end)

    S:Register("recruiteng.seen_invites", function()
        local now = 20000000
        local list = {}
        if not RecruitEngagement:_AddSeenInvite(list, { by = "Ivo", target = "Newa", t = now - 60 }, now) then
            return false, "the system line's invite is kept"
        end
        -- the guild log's copy of the same invite, an hour off: the same one
        if RecruitEngagement:_AddSeenInvite(list, { by = "Ivo", target = "Newa", t = now - 3600, tol = 7200 }, now) then
            return false, "the log's copy is not a second invite"
        end
        RecruitEngagement:_AddSeenInvite(list, { by = "Ivo", target = "Newb", t = now - 9 * DAY }, now)
        RecruitEngagement:_AddSeenInvite(list, { by = "Pia", target = "Newc", t = now - 2 * DAY }, now)
        if RecruitEngagement:_AddSeenInvite(list, { by = "Pia", target = "Old", t = now - 91 * DAY }, now) then
            return false, "older than 90 days is not kept"
        end
        if RecruitEngagement:_AddSeenInvite(list, { by = "", target = "X", t = now }, now) then return false, "no inviter" end
        if #list ~= 3 then return false, "three invites kept" end
        local c = RecruitEngagement:_SeenInvites(list, now)
        if c.Ivo.week ~= 1 or c.Ivo.prev ~= 1 or c.Ivo.total ~= 2 then return false, "Ivo's invites by week" end
        if c.Pia.week ~= 1 then return false, "Pia's invite" end
        return true
    end)

    -- Self-reports and the guild's record together: the greater of the two, never the sum.
    S:Register("recruiteng.aggregate_log", function()
        local now = 20000000
        local zeros = { 0, 0, 0, 0, 0, 0, 0 }
        local store = {
            -- runs Guild OS, posts a lot, invited 3 through Guild OS, one of them joined while this client watched
            ["Ivo-R"] = {
                daily = { posts = { 40, 0, 0, 0, 0, 0, 0 }, invites = { 3, 0, 0, 0, 0, 0, 0 }, joins = { 1, 0, 0, 0, 0, 0, 0 } },
                prev = { posts = 10, invites = 0, joins = 0 }, part = false, last = now - 50, receivedAt = now - 10,
            },
            -- runs Guild OS, posts, never recruited
            ["Zed-R"] = {
                daily = { posts = { 90, 0, 0, 0, 0, 0, 0 }, invites = zeros, joins = zeros },
                prev = {}, part = true, last = now - 50, receivedAt = now - 10,
            },
        }
        local ev = {
            recruits = {
                ["Ivo-R"] = { week = 2, prev = 1, total = 5, last = now - 100, daily = { 2, 0, 0, 0, 0, 0, 0 } },
                -- no Guild OS at all: only the guild log knows her
                ["Pia-R"] = { week = 1, prev = 0, total = 7, last = now - 200, daily = { 0, 1, 0, 0, 0, 0, 0 } },
            },
            invites = {
                ["Ivo-R"] = { week = 2, prev = 4, total = 6, last = now - 100, daily = zeros },
                ["Pia-R"] = { week = 6, prev = 0, total = 9, last = now - 200, daily = zeros },
            },
            known = true,
        }
        local agg = RecruitEngagement:_Aggregate(store, now, ev)
        local by = {}
        for _, r in ipairs(agg.rows) do by[r.name] = r end
        if #agg.rows ~= 3 then return false, "a member known only to the guild log has a row" end
        if agg.rows[1].name ~= "Pia" or agg.rows[2].name ~= "Ivo" or agg.rows[3].name ~= "Zed" then
            return false, "sorted by Recruited, not by posts"
        end
        if by.Pia.reported ~= false or by.Pia.posts7 ~= 0 or by.Pia.stale ~= false then return false, "Pia: no report" end
        if by.Pia.invites7 ~= 6 or by.Pia.joins7 ~= 1 or by.Pia.recruited ~= 7 then return false, "Pia: from the log" end
        if by.Ivo.invites7 ~= 3 then return false, "Ivo: invites the greater of 3 reported and 2 seen" end
        if by.Ivo.joins7 ~= 2 then return false, "Ivo: joins the greater of 1 reported and 2 in the log, not 3" end
        if by.Ivo.recruited ~= 5 or by.Ivo.joinsPrev ~= 1 then return false, "Ivo: 90 days and last week from the log" end
        if by.Ivo.part ~= false then return false, "off the post rotation, still counted" end
        if by.Ivo.dailyJoins[1] ~= 2 or by.Pia.dailyJoins[2] ~= 1 then return false, "recruits by day" end
        if by.Zed.recruited ~= 0 or by.Zed.posts7 ~= 90 then return false, "Zed: posts, no recruits" end
        local t = agg.totals
        if t.joins7 ~= 3 or t.joinsPrev ~= 1 or t.recruited ~= 12 then return false, "guild recruits this week, last, 90 days" end
        if t.invites7 ~= 9 or t.invitesPrev ~= 4 then return false, "guild invites" end
        if t.posts7 ~= 130 or t.postsPrev ~= 10 then return false, "guild posts" end
        if #t.top ~= 2 or t.top[1].name ~= "Pia" or t.top[1].recruited ~= 7 or t.top[2].name ~= "Ivo" then
            return false, "top recruiters, nobody with zero"
        end
        if not t.known then return false, "known carried" end
        if math.abs(t.conv - 3 / 9) > 1e-9 then return false, "conversion" end
        return true
    end)
end
