----------------------------------------------------------------------
-- Guild OS - Roster Log (guild audit trail)
-- Captures join/leave/kick/promote/demote (with actor) from system
-- messages; synced officer-authoritative (domain "audit"); absorbs the
-- old GuildManager action log. What happened while this officer was offline comes at login from the
-- game's own guild event log (Modules/GuildEventLog.lua): the officer a diff's line lacked, and the
-- changes nobody here saw, as approximate events (`approx`, `tol`: the game says "N hours ago").
-- A rename (Modules/MemberRename.lua) is a "rename" line. An officer may delete a line on this client
-- (`hidden`): the audit domain is append-only, with no tombstone, so the other officers keep theirs.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local RosterLog = {}
GuildOS.RosterLog = RosterLog

local CAP = 1000        -- the guild's events: what the game's messages say and what officers sync
local LOCAL_CAP = 500   -- this client's own diff lines (`loc`: a level, a note, a return): a quota of their own
local MAX_AGE = 90 * 86400
local BACKFILL_N = 25   -- cold-sync re-broadcast is capped to the last N events
local NEAR_DUP = 30     -- seconds within which the same change, seen twice, is one event
local NEAR_DUP_SCAN = 20  -- how many of the latest events that check looks back over
local APPROX_TOL = 2 * 3600   -- an approximate event (the game's log: "N hours ago") is the same one within this
local HIDDEN_CAP = 500        -- lines deleted on this client remembered, so a backfill does not bring them back
RosterLog.CAP, RosterLog.LOCAL_CAP, RosterLog.BACKFILL_N = CAP, LOCAL_CAP, BACKFILL_N
RosterLog.BACKFILL_GAP = 600   -- an unchanged audit backfill goes at most this often (seconds, issue #499)

function RosterLog:Initialize()
    GuildOS.db.rosterLog = GuildOS.db.rosterLog or { events = {} }
    GuildOS.db.rosterLog.events = GuildOS.db.rosterLog.events or {}
    if type(GuildOS.db.rosterLog.hidden) ~= "table" then GuildOS.db.rosterLog.hidden = {} end
    if GuildOS.SyncService then
        GuildOS.SyncService:On("audit", function(env, sender) RosterLog:OnSync(env, sender) end)
    end
    self:_MigrateManagementLog()
    self:_SetupDetection()
    self:Prune()
    self:_RegisterTests()
end

----------------------------------------------------------------------
-- Pure helpers (deterministic; unit-tested via /gos selftest)
----------------------------------------------------------------------
-- Who an event is about: the short name, except on retail, where a guild spans connected realms
-- and two members can share a name: there it is the whole key, a name without a realm on this
-- client's. Officers on different realms then file the same event under the same id (issue #184).
function RosterLog:_NormShort(name)
    if not name or name == "" then return name end
    if GuildOS.Client and GuildOS.Client.isRetail then return GuildOS:KeyOfRosterName(name) end
    return GuildOS:ShortName(name)   -- the whole "First Surname" on WoW: Forever (audit M1)
end

function RosterLog:_EventId(action, target, author, ts)
    local bucket = math.floor((ts or 0) / 5)
    return string.format("%s|%s|%s|%d", tostring(action), tostring(target or ""),
        tostring(author or ""), bucket)
end

-- Each message read through GuildOS:MatchFormat, which takes "%s" and German's numbered
-- "%1$s" alike and hands the arguments back by number, whatever order the language says
-- them in (#160).
function RosterLog:_ParseSystem(msg)
    if not msg then return nil end
    msg = strtrim(msg)
    -- join: ERR_GUILD_JOIN_S = "%s has joined the guild."
    local a = GuildOS:MatchFormat(msg, ERR_GUILD_JOIN_S)
    if a and a[1] then return { action = "join", target = self:_NormShort(a[1]) } end
    -- leave: ERR_GUILD_LEAVE_S = "%s has left the guild."
    a = GuildOS:MatchFormat(msg, ERR_GUILD_LEAVE_S)
    if a and a[1] then return { action = "leave", target = self:_NormShort(a[1]) } end
    -- kick: ERR_GUILD_REMOVE_SS = "%s has been kicked out of the guild by %s."  (target, actor)
    a = GuildOS:MatchFormat(msg, ERR_GUILD_REMOVE_SS)
    if a and a[1] and a[2] then
        return { action = "kick", target = self:_NormShort(a[1]), author = self:_NormShort(a[2]) }
    end
    -- promote: ERR_GUILD_PROMOTE_SSS = "%s has promoted %s to %s."  (actor, target, rank)
    a = GuildOS:MatchFormat(msg, ERR_GUILD_PROMOTE_SSS)
    if a and a[1] and a[2] then
        return { action = "promote", target = self:_NormShort(a[2]), author = self:_NormShort(a[1]), detail = a[3] }
    end
    -- demote: ERR_GUILD_DEMOTE_SSS = "%s has demoted %s to %s."  (actor, target, rank)
    a = GuildOS:MatchFormat(msg, ERR_GUILD_DEMOTE_SSS)
    if a and a[1] and a[2] then
        return { action = "demote", target = self:_NormShort(a[2]), author = self:_NormShort(a[1]), detail = a[3] }
    end
    return nil
end

-- What _Insert knows of a store without reading it whole (2.9.5): every id it holds (a count each, for an old store
-- holding one twice), how many of each kind (`loc` or the guild's) and, for each kind, an index at or before its
-- oldest line. A store is any list (the db's, or a test's); its index is built from it the first time, and again
-- whenever something else changed it (a Prune, a Hide, a Clear's new list): the length or the last line differs.
local INDEX = setmetatable({}, { __mode = "k" })

local function kindOf(e) return (e.loc and true or false) end

local function indexOf(store)
    local ix = INDEX[store]
    local n = #store
    if ix and ix.n == n and ix.last == store[n] then return ix end
    ix = { ids = {}, count = { [true] = 0, [false] = 0 }, first = { [true] = 1, [false] = 1 } }
    for i = 1, n do
        local e = store[i]
        local id = e.id
        if id ~= nil then ix.ids[id] = (ix.ids[id] or 0) + 1 end
        local k = kindOf(e)
        ix.count[k] = ix.count[k] + 1
    end
    ix.n, ix.last = n, store[n]
    INDEX[store] = ix
    return ix
end

local function forget(ix, e)
    local id = e.id
    if id == nil then return end
    local c = ix.ids[id]
    if c and c > 1 then ix.ids[id] = c - 1 else ix.ids[id] = nil end
end

-- Takes `excess` of the oldest lines of kind `k` out of `store`, keeping the order: one table.remove for one (the
-- usual case, a line in at the cap), else a single pass that closes the gaps.
local function trimKind(store, ix, k, excess)
    local n = #store
    local i = ix.first[k]
    if excess == 1 then
        while i <= n and kindOf(store[i]) ~= k do i = i + 1 end
        if i > n then return end
        forget(ix, store[i])
        table.remove(store, i)
        -- The other kind's oldest line moved down by one if it was past this one; this kind's is at i or after.
        local o = not k
        if ix.first[o] > i then ix.first[o] = ix.first[o] - 1 end
        ix.first[k] = i
        ix.count[k] = ix.count[k] - 1
        return
    end
    local w, left = 1, excess
    for r = 1, n do
        local e = store[r]
        if left > 0 and kindOf(e) == k then
            forget(ix, e)
            left = left - 1
        else
            store[w] = e
            w = w + 1
        end
    end
    for r = n, w, -1 do store[r] = nil end
    ix.count[k] = ix.count[k] - (excess - left)
    ix.first[true], ix.first[false] = 1, 1
end

function RosterLog:_Insert(evt, store)
    store = store or (GuildOS.db.rosterLog and GuildOS.db.rosterLog.events)
    if not store or not evt then return false end
    evt.timestamp = evt.timestamp or GetServerTime()
    evt.id = evt.id or self:_EventId(evt.action, evt.target, evt.author, evt.timestamp)
    -- An id already held: one lookup, not a pass over the store (2.9.5: a roster diff of 700 lines at login read
    -- the whole log 700 times in one frame).
    local ix = indexOf(store)
    if ix.ids[evt.id] then return false end   -- dedup
    local dbStore = GuildOS.db and GuildOS.db.rosterLog and GuildOS.db.rosterLog.events
    if store == dbStore and self:IsHidden(evt) then return false end
    -- The game's log read on two officers' clients, or at two logins: the same line with times an hour or so
    -- apart. One approximate event against any line of the same action and member within the tolerance; the
    -- officer it lacked is filled in.
    if evt.approx then
        local tol = math.max(APPROX_TOL, tonumber(evt.tol) or 0)
        for i = #store, 1, -1 do
            local e = store[i]
            if e.action == evt.action and e.target == evt.target and (e.detail == nil or evt.detail == nil or e.detail == evt.detail)
                and math.abs((e.timestamp or 0) - evt.timestamp) <= tol then
                if evt.author and not e.author then e.author = evt.author end
                return false
            end
        end
    end
    -- The same change seen twice a few seconds apart, across a 5s bucket: a bulk action's line (issue #420) and
    -- the game's guild message about it. Same action, member, officer and rank, within NEAR_DUP seconds. Only an
    -- officer's change has an author: a join or a leave is never folded into another.
    if evt.author ~= nil then
        for i = #store, math.max(1, #store - NEAR_DUP_SCAN), -1 do
            local e = store[i]
            if e.action == evt.action and e.target == evt.target and e.author == evt.author and e.detail == evt.detail
                and math.abs((e.timestamp or 0) - evt.timestamp) <= NEAR_DUP then
                return false
            end
        end
    end
    local n = #store + 1
    store[n] = evt
    ix.ids[evt.id] = (ix.ids[evt.id] or 0) + 1
    -- Each kind makes room in its own quota: a round of note dates or an evening of level-ups (issue #425)
    -- never pushes a join or a kick out of the log. The counts are kept, not counted again for every line.
    local k = kindOf(evt)
    ix.count[k] = ix.count[k] + 1
    local cap = k and LOCAL_CAP or CAP
    if ix.count[k] > cap then trimKind(store, ix, k, ix.count[k] - cap) end
    ix.n = #store
    ix.last = store[ix.n]
    return true
end

function RosterLog:Prune(now, store)
    store = store or (GuildOS.db.rosterLog and GuildOS.db.rosterLog.events)
    if not store then return 0 end
    now = now or GetServerTime()
    local removed = 0
    for i = #store, 1, -1 do
        if (store[i].timestamp or 0) < now - MAX_AGE then
            table.remove(store, i); removed = removed + 1
        end
    end
    return removed
end

function RosterLog:GetLog(store)
    store = store or (GuildOS.db.rosterLog and GuildOS.db.rosterLog.events) or {}
    local out = {}
    for i = #store, 1, -1 do out[#out + 1] = store[i] end
    return out
end

-- Tally join/leave/kick events strictly after `since` (a server timestamp).
-- Used to feed the login digest with audit counts.
function RosterLog:CountsSince(since, store)
    store = store or (GuildOS.db.rosterLog and GuildOS.db.rosterLog.events) or {}
    local c = { join = 0, leave = 0, kick = 0 }
    for _, e in ipairs(store) do
        if (e.timestamp or 0) > (since or 0) and c[e.action] ~= nil then
            c[e.action] = c[e.action] + 1
        end
    end
    return c
end

-- The guild's events strictly after `since`, oldest first: what the game's messages said and officers synced,
-- not this client's own diff lines (`loc`). The Chronicle's Activity names who left, was removed or promoted (#449).
function RosterLog:EventsSince(since, store)
    store = store or (GuildOS.db.rosterLog and GuildOS.db.rosterLog.events) or {}
    local out = {}
    for _, e in ipairs(store) do
        if not e.loc and (e.timestamp or 0) > (since or 0) then out[#out + 1] = e end
    end
    return out
end

-- Pure: the most recent up-to-N events (chronological order), only those `keep(evt)` accepts when
-- given. Bounds the cold-sync backfill so a late officer converges on the tail of the log
-- instead of us re-broadcasting the whole history every login.
function RosterLog:_Recent(store, n, keep)
    store = store or (GuildOS.db.rosterLog and GuildOS.db.rosterLog.events) or {}
    n = n or BACKFILL_N
    local out = {}
    for i = #store, 1, -1 do
        if #out >= n then break end
        if not keep or keep(store[i]) then table.insert(out, 1, store[i]) end
    end
    return out
end

local function synced(evt) return not evt.loc end

function RosterLog:_MigrateManagementLog()
    if GuildOS.db.rosterLog.migrated then return end
    GuildOS.db.rosterLog.migrated = true
    local old = GuildOS.db.managementLog
    if type(old) == "table" then
        for _, e in ipairs(old) do
            self:_Insert({
                action = e.action, target = e.target, author = e.author,
                detail = e.detail, timestamp = e.timestamp,
            })
        end
    end
end

-- Whether `evt` is a line an officer deleted on this client: its id, or for an approximate event the same action
-- and member within its tolerance (the game's log hands it back at every login with a time a little apart).
function RosterLog:IsHidden(evt)
    local hidden = GuildOS.db and GuildOS.db.rosterLog and GuildOS.db.rosterLog.hidden
    if type(hidden) ~= "table" or type(evt) ~= "table" then return false end
    local tol = math.max(APPROX_TOL, tonumber(evt.tol) or 0)
    for _, h in ipairs(hidden) do
        if h.id == evt.id then return true end
        if evt.approx and h.action == evt.action and h.target == evt.target
            and math.abs((h.t or 0) - (evt.timestamp or 0)) <= tol then return true end
    end
    return false
end

-- An officer deletes one line on this client (the log's "Delete line"). The audit domain is append-only and keeps
-- no tombstone, so the other officers keep theirs; this client remembers the line and refuses it when a backfill
-- sends it again. True when a line went.
function RosterLog:Hide(id)
    if not GuildOS:IsOfficer() or type(id) ~= "string" then return false end
    local rl = GuildOS.db.rosterLog
    local store = rl.events
    for i = 1, #store do
        local e = store[i]
        if e.id == id then
            table.remove(store, i)
            if type(rl.hidden) ~= "table" then rl.hidden = {} end
            rl.hidden[#rl.hidden + 1] = { id = id, action = e.action, target = e.target, t = e.timestamp }
            while #rl.hidden > HIDDEN_CAP do table.remove(rl.hidden, 1) end
            self:Refresh()
            return true
        end
    end
    return false
end

function RosterLog:Clear()
    if not GuildOS:IsOfficer() then return end
    GuildOS.db.rosterLog.events = {}
    self:Refresh()
end

function RosterLog:OnSync(env, sender)
    if env.act == "dh" then
        -- Another officer answered the departure popup (#449): their window closed, ours says who. A client before
        -- it ignores the act.
        if GuildOS.Departure then GuildOS.Departure:OnHandled(env.data, sender) end
    elseif env.act == "add" and env.data and env.data.evt then
        if self:_Insert(env.data.evt) then
            self:_ToHistory(env.data.evt)
            self:Refresh()
        end
    elseif env.act == "hist" and GuildOS.MemberHistory then
        -- A member's passage from another officer's roster diff (issue #425); a client before it ignores the act.
        GuildOS.MemberHistory:OnSync(env.data)
    end
end

-- Every event taken, into the member's durable history (issue #425): officers only, MemberHistory checks.
function RosterLog:_ToHistory(evt)
    if GuildOS.MemberHistory then GuildOS:SafeCall(GuildOS.MemberHistory.FromAudit, GuildOS.MemberHistory, evt) end
end

----------------------------------------------------------------------
-- Recording + detection
----------------------------------------------------------------------
function RosterLog:Add(evt)
    local inserted = self:_Insert(evt)
    if inserted then
        self:_ToHistory(evt)
        self:_Publish(evt)     -- broadcasts to officers if we are one; no-op for members
        -- A join, a leave or a rank change moves the officers' counts: not a minute late (UI/Agora.lua).
        local A = GuildOS.UI and GuildOS.UI.Agora
        if A and A.ResetRosterCounts then A:ResetRosterCounts() end
        self:Refresh()
    end
    return inserted
end

function RosterLog:Record(action, target, author, detail)
    return self:Add({
        action = action, target = target and self:_NormShort(target) or nil,
        author = author and self:_NormShort(author) or nil, detail = detail,
        timestamp = GetServerTime(),
    })
end

function RosterLog:Refresh()
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
end

function RosterLog:_SetupDetection()
    self._ready = false
    GuildOS.Compat.After(8, function() RosterLog._ready = true end)
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_SYSTEM")
    f:SetScript("OnEvent", function(_, _, msg)
        if GuildOS.Compat.IsSecret(msg) then return end  -- chat in lockdown: nothing readable
        if not RosterLog._ready then return end
        local evt = RosterLog:_ParseSystem(msg)
        -- Somebody the history says was a member before (issue #425): the log files it as a rejoin, still a
        -- "join" with the mark (the id, and every client before it, stay the same), and the officer is told.
        local MH = GuildOS.MemberHistory
        local past = evt and evt.action == "join" and MH and GuildOS:IsOfficer() and MH:Describe(evt.target)
        -- What the welcome back says (#449): read before the join opens a passage.
        local backKey = past and MH:KeyOf(evt.target)
        local back = backKey and MH.ReturnInfo and MH:ReturnInfo(backKey)
        if past then evt.rejoin = true end
        if evt then RosterLog:Add(evt) end
        if past then MH:Say(past) end
        if back and GuildOS.Departure then
            GuildOS:SafeCall(GuildOS.Departure.OnReturn, GuildOS.Departure, backKey, evt.target, back)
        end
        -- Whoever leaves or is removed: every officer's popup (#449), one per happening.
        if evt and (evt.action == "leave" or evt.action == "kick") and GuildOS.Departure then
            GuildOS:SafeCall(GuildOS.Departure.OnRosterEvent, GuildOS.Departure, evt)
        end
        -- With the guild's switch for new members on, an officer's client asks for a fresh roster: the
        -- trial starts from the roster line, never from this one's name (#249).
        if evt and evt.action == "join" and GuildOS.TrialTracker then
            GuildOS:SafeCall(GuildOS.TrialTracker.OnJoin, GuildOS.TrialTracker, evt.target)
        end
        -- And whoever leaves or is removed leaves the roster it compares against: back, they are new.
        if evt and (evt.action == "leave" or evt.action == "kick") and GuildOS.TrialTracker then
            GuildOS:SafeCall(GuildOS.TrialTracker.OnLeave, GuildOS.TrialTracker, evt.target)
        end
        -- Somebody with alts removed by this client's character, or a main who left (#426): only asked about.
        local AD = GuildOS.AltDeparture
        if evt and AD and evt.action == "kick" then
            GuildOS:SafeCall(AD.OnKick, AD, evt)
        elseif evt and AD and evt.action == "leave" then
            GuildOS:SafeCall(AD.OnLeave, AD, evt)
        end
    end)
end

function RosterLog:_Publish(evt)
    if not GuildOS.SyncService or not GuildOS:IsOfficer() then return end
    -- broadcast; convergence is by id-dedup on receipt (no rev, no ACK).
    GuildOS.SyncService:Publish("audit", "add", { evt = evt })
end

-- Cold-sync backfill: re-broadcast the last BACKFILL_N audit events so an
-- officer offline when they were recorded fills the tail of the log on login.
-- The audit domain is append-only and id-deduped (no revision), so this is
-- idempotent: _Insert drops an event a peer already holds and inserts one it
-- missed. No revision is involved and none is bumped. Bounded by _Recent to
-- avoid dumping unbounded history. Officers only. Called from HandleRequest.
function RosterLog:Backfill(force)
    if not GuildOS.SyncService or not GuildOS:IsOfficer() then return end
    -- A line of this client's own roster diff (issue #425) stays here: every officer's client sees
    -- the same change, and a note's text is not for the guild channel. Left out before the last
    -- BACKFILL_N are picked, so a run of them never leaves the backfill with nothing to send.
    -- One envelope every SyncService.PACE seconds, not the whole tail in one frame (2.9.5: with the history's and
    -- the departures' after it, some 65 envelopes made a 25 ms frame). Who receives them is unchanged.
    local recent = self:_Recent(nil, nil, synced)
    -- Unchanged since this client's last audit backfill, and that one under BACKFILL_GAP ago: not sent again (issue
    -- #499: every officer re-sent its ~65 audit envelopes on every request answer, at most every 2 minutes each, 140
    -- a minute arriving at an officer, every one already held). What goes is the same; an officer who logs in meanwhile
    -- gets it from another officer's answer, the next changed one, or this one's after the gap. The officer notes
    -- (their own domain) are not held back.
    local sig = self:_BackfillSig(recent)
    local st = GuildOS.State
    local t = GetTime()
    if not force and sig == st.auditBackfillSig and st.auditBackfillAt and t - st.auditBackfillAt < self.BACKFILL_GAP then
        if GuildOS.Perf and GuildOS.Perf.Count then GuildOS.Perf:Count("audit backfill unchanged") end
        if GuildOS.MemberHistory and GuildOS.MemberHistory.BackfillNotes then GuildOS.MemberHistory:BackfillNotes() end
        return
    end
    st.auditBackfillSig, st.auditBackfillAt = sig, t
    local SS = GuildOS.SyncService
    for i = 1, #recent do
        if SS.PublishPaced then SS:PublishPaced("audit", "add", { evt = recent[i] }) else self:_Publish(recent[i]) end
    end
    if GuildOS.MemberHistory then GuildOS.MemberHistory:Backfill() end
    if GuildOS.Departure then GuildOS.Departure:Backfill() end
end

-- What an audit backfill would send, as one string: the Roster Log's ids, the history outbox's ids and the
-- departure claims' members and times (BACKFILL_GAP's "unchanged").
function RosterLog:_BackfillSig(recent)
    local parts = {}
    for i = 1, #recent do parts[#parts + 1] = tostring(recent[i].id) end
    parts[#parts + 1] = "/"
    local out = GuildOS.db and GuildOS.db.memberHistoryOut
    if type(out) == "table" then
        for i = 1, #out do parts[#parts + 1] = tostring(type(out[i]) == "table" and out[i].id) end
    end
    parts[#parts + 1] = "/"
    local dep = GuildOS.db and GuildOS.db.departure
    if type(dep) == "table" and type(dep.handled) == "table" then
        local claims = {}
        for k, c in pairs(dep.handled) do
            if type(c) == "table" then claims[#claims + 1] = tostring(k) .. "@" .. tostring(c.at) .. tostring(c.f) end
        end
        table.sort(claims)
        for i = 1, #claims do parts[#parts + 1] = claims[i] end
    end
    return table.concat(parts, "\n")
end

----------------------------------------------------------------------
-- Self-tests
----------------------------------------------------------------------
function RosterLog:_RegisterTests()
    if not GuildOS.SelfTest then return end
    local S = GuildOS.SelfTest
    -- The names as this client files them: with the realm on retail (#184).
    local grefer, daniel = RosterLog:_NormShort("Grefer"), RosterLog:_NormShort("Daniel")
    S:Register("rosterlog.parse_join", function()
        local e = RosterLog:_ParseSystem("Grefer has joined the guild.")
        if not e or e.action ~= "join" or e.target ~= grefer then return false, "join" end
        return true
    end)
    S:Register("rosterlog.parse_kick", function()
        local e = RosterLog:_ParseSystem("Grefer has been kicked out of the guild by Daniel.")
        if not e or e.action ~= "kick" or e.target ~= grefer or e.author ~= daniel then return false, "kick" end
        return true
    end)
    S:Register("rosterlog.parse_promote", function()
        local e = RosterLog:_ParseSystem("Daniel has promoted Grefer to Officer.")
        if not e or e.action ~= "promote" or e.target ~= grefer or e.author ~= daniel then return false, "promote" end
        return true
    end)
    S:Register("rosterlog.dedup", function()
        local store = {}
        local a = RosterLog:_Insert({ action = "join", target = "X", timestamp = 100 }, store)
        local b = RosterLog:_Insert({ action = "join", target = "X", timestamp = 101 }, store)  -- same 5s bucket
        if not a or b or #store ~= 1 then return false, "dedup" end
        return true
    end)
    S:Register("rosterlog.prune", function()
        local store = { { action = "join", target = "Y", timestamp = 1, id = "y" } }
        local n = RosterLog:Prune(1 + MAX_AGE + 1, store)
        if n ~= 1 or #store ~= 0 then return false, "prune" end
        return true
    end)
    S:Register("rosterlog.counts", function()
        local store = { { action="join", timestamp=10 }, { action="kick", timestamp=20 }, { action="join", timestamp=5 } }
        local c = RosterLog:CountsSince(8, store)
        if c.join ~= 1 or c.kick ~= 1 then return false, "counts" end
        return true
    end)
    S:Register("rosterlog.recent_window", function()
        local store = {}
        for i = 1, 5 do store[i] = { action = "join", target = "P" .. i, timestamp = i, id = "e" .. i } end
        local out = RosterLog:_Recent(store, 3)
        if #out ~= 3 or out[1].id ~= "e3" or out[3].id ~= "e5" then
            return false, "should return the last 3 in order"
        end
        local few = RosterLog:_Recent({ { id = "z" } }, 3)
        if #few ~= 1 or few[1].id ~= "z" then return false, "fewer than N returns all" end
        if #RosterLog:_Recent({}, 3) ~= 0 then return false, "empty store" end
        return true
    end)
end
