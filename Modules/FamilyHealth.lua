----------------------------------------------------------------------
-- Guild OS - The family's health (the Family tab, UI/FamilyPanel.lua; ADR-0048)
--
-- What the Family tab shows, read from what the addon already knows, and the few actions it takes. No UI here.
--   * Each family guild: members of its cap (ours from the roster, the others from the site's block, else from a
--     test path's answers), its guild master and officers heard on the family channel, the last time an officer of
--     it was heard (kept across sessions, db.familyHealth.seen), the addon versions its officers answered with, and
--     whether their auto-invite is on (the answers say it).
--   * The alerts: a guild nearly full (FH:Pref("fullPct"), 95 by default), no officer of another guild heard in
--     FH:Pref("quietDays") days (3), the guild forwards go to answering with its auto-invite off.
--   * The forwarded recruits' log (db.familyHealth.log, LOG_MAX entries, LOG_TTL days): a forward this officer
--     sent ("sent", then "taken" by whom when that guild's officer says "took", "lost" past LOST_AFTER), a job this
--     officer received ("received", "invited" by this officer, "taken" by another officer of ours, "lost").
--     Observed, never changed: Family:Forward and Recruitment:FamilyInvite are wrapped at start, Family's "took"
--     handler is chained, nothing of theirs is edited.
--   * The test path (FH:TestPath, from a click only): a "ping" on the family channel; every family officer of any
--     family guild who runs this version answers by itself with a "pong" (nonce, version, auto-invite, members),
--     from a timer, only where its own client's channel takes addon messages (Family:_SendReady). The sender lists
--     who answered within PING_WAIT seconds. The ping goes as an addon message from a timer where the channel takes
--     them (Compat.ChannelAddonOK), else as a line of the channel from the click (Family:SayJob, the "~" fallback:
--     Family.LINE_KINDS gets "ping"). One test a PING_GAP. An older client ignores both: an addon message of an
--     unknown kind has no handler, and a line of a kind other than "fwd" is dropped (Family:_OnAddon).
-- Honest limits: where this client's channel takes no addon message (WoW: Forever without a measured probe), nobody
-- is heard and answers cannot come back: the tab says "can't tell on this client", never "nobody".
-- The permission (ADR-0048): the family-wide settings (the routing) are the site's (Family.Read: full, recruitTo,
-- recruits); in the addon they are read-only for everybody, and only a guild master (rank 0) of a family guild is
-- told to change them on guildos.me (FH.CanEditFamily); officers see them read-only.
----------------------------------------------------------------------
local FH = {}
GuildOS.FamilyHealth = FH

FH.CAP_DEFAULT   = 1000      -- the game's guild limit, when the site sends no cap
FH.FULL_PCT      = 95        -- the "nearly full" alert's default, percent
FH.QUIET_DAYS    = 3         -- the "no officer heard" alert's default, days
FH.PCT_MIN, FH.PCT_MAX = 50, 100
FH.DAYS_MIN, FH.DAYS_MAX = 1, 60
FH.LOG_MAX       = 50        -- entries of the forwarded recruits' log
FH.LOG_TTL       = 14 * 86400
FH.LOST_AFTER    = 30 * 60   -- seconds with no "took" before a forward reads "lost"
FH.PING_WAIT     = 10        -- seconds the test path waits for answers
FH.PING_GAP      = 30        -- seconds between two tests from this client
FH.ANSWER_MAX    = 3         -- seconds an officer waits, at random, before answering
FH.ANSWER_GAP    = 5         -- seconds between two answers of this client (anybody's pings)
FH.NONCE_LEN     = 6
FH.VERSION_MAX   = 24        -- bytes of a version an answer may carry
FH.KEEP_PER_GUILD = 20       -- officers' versions kept per guild
FH.TICK          = 60

local function F() return GuildOS.Family end
local function now() return (GetServerTime and GetServerTime()) or 0 end
local function clock() return (GetTime and GetTime()) or 0 end
local function clamp(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= v then return nil end
    return math.max(lo, math.min(hi, math.floor(v)))
end

----------------------------------------------------------------------
-- Pure. Pinned by tools/family-health.lua
----------------------------------------------------------------------

-- Percent of the cap, whole, or nil when either is unknown.
function FH.Percent(members, cap)
    members, cap = tonumber(members), tonumber(cap)
    if not members or not cap or cap <= 0 then return nil end
    return math.floor(members * 100 / cap)
end

-- Whether `v` is older than `ours` (dotted numbers): true, false, or nil when either is no version.
function FH.Outdated(v, ours)
    if type(v) ~= "string" or not v:match("^%d+[%.%d]*") or type(ours) ~= "string" or not ours:match("^%d+[%.%d]*") then
        return nil
    end
    return GuildOS.CompareVersions(v:match("^[%d%.]+"), ours:match("^[%d%.]+")) < 0
end

-- A version an answer may carry: letters, digits, dots and hyphens, VERSION_MAX bytes at most; else nil.
function FH.Version(v)
    if type(v) ~= "string" or #v > FH.VERSION_MAX or not v:find("^%w") or v:find("[^%w%.%-]") then return nil end
    return v
end

-- A ping's nonce: NONCE_LEN letters or digits; else nil.
function FH.Nonce(v)
    if type(v) ~= "string" or #v ~= FH.NONCE_LEN or v:find("[^%w]") then return nil end
    return v
end

-- The answer's fields: the nonce, the addon's version, the auto-invite, the guild's members and the family key's version
-- the answering client holds (only a client on the same key hears a ping at all: the channel is the key's).
function FH.PongFields(nonce, version, autoInvite, members, keyVersion)
    return { nonce, FH.Version(version) or "-", autoInvite == nil and "-" or (autoInvite and "1" or "0"),
             tonumber(members) and tostring(math.floor(members)) or "-",
             tonumber(keyVersion) and tostring(math.floor(keyVersion)) or "-" }
end

-- An answer's fields read: { nonce, v, ai (true/false/nil), m, kv } or nil when the nonce is no nonce.
function FH.ReadPong(fields)
    if type(fields) ~= "table" then return nil end
    local nonce = FH.Nonce(fields[1])
    if not nonce then return nil end
    local m = tonumber(type(fields[4]) == "string" and fields[4]:match("^%d+$") or nil)
    if m and m > 100000 then m = nil end
    local ai
    if fields[3] == "1" then ai = true elseif fields[3] == "0" then ai = false end
    local kv = tonumber(type(fields[5]) == "string" and fields[5]:match("^%d+$") or nil)
    if kv and kv > 2147483647 then kv = nil end
    return { nonce = nonce, v = FH.Version(fields[2]), ai = ai, m = m, kv = kv }
end

-- The permission gate (ADR-0048): a family-wide setting may be changed only by a guild master (rank 0) of a guild
-- of the family. Officers and members see it read-only.
function FH.CanEditFamily(fam, guild, rankIndex)
    return type(fam) == "table" and F().GuildOf(fam, guild) ~= nil and rankIndex == 0
end

-- One row a guild of `fam` (main first). `d`: { mine, now, ownMembers, ownGM, ownOfficers = { names },
-- heard = { [who] = { g, r, at } } (at: server time), isOfficer(guild, r), seen = { [guild] = t },
-- mem = { [guild] = { m, t } }, vers = { [guild] = { [who] = { v, t } } }, inv = { [guild] = { ai, t } },
-- ours = our version, canHear }. A row: { name, main, mine, recruits, members, cap, pct, membersFrom ("roster",
-- "site", "answer" or nil), gm, officers = { names }, lastSeen (server time, or nil), versions = { { who, v,
-- outdated } }, outdated (count), autoInvite (true/false/nil), canHear }.
function FH.BuildRows(fam, d)
    local rows = {}
    if type(fam) ~= "table" or type(fam.guilds) ~= "table" then return rows end
    d = d or {}
    for _, g in ipairs(fam.guilds) do
        local mine = g.name == d.mine
        local row = { name = g.name, main = g.main or nil, mine = mine or nil, recruits = g.recruits or nil,
                      cap = g.cap or FH.CAP_DEFAULT, officers = {}, versions = {}, outdated = 0, canHear = d.canHear }
        if mine and tonumber(d.ownMembers) and d.ownMembers > 0 then
            row.members, row.membersFrom = d.ownMembers, "roster"
        elseif g.members then
            row.members, row.membersFrom = g.members, "site"
        elseif d.mem and d.mem[g.name] then
            row.members, row.membersFrom = d.mem[g.name].m, "answer"
        end
        row.pct = FH.Percent(row.members, row.cap)
        local last = d.seen and d.seen[g.name] or nil
        if mine then
            row.gm = d.ownGM
            for _, n in ipairs(d.ownOfficers or {}) do row.officers[#row.officers + 1] = n end
        else
            for who, h in pairs(d.heard or {}) do
                if h.g == g.name and (not d.isOfficer or d.isOfficer(g.name, h.r)) then
                    row.officers[#row.officers + 1] = who
                    if h.r == 0 then row.gm = who end
                    if h.at and (not last or h.at > last) then last = h.at end
                end
            end
            table.sort(row.officers)
        end
        row.lastSeen = (not mine) and last or nil
        local vs = d.vers and d.vers[g.name] or {}
        for who, e in pairs(vs) do
            local out = FH.Outdated(e.v, d.ours)
            row.versions[#row.versions + 1] = { who = who, v = e.v, outdated = out or nil }
            if out then row.outdated = row.outdated + 1 end
        end
        table.sort(row.versions, function(a, b) return a.who < b.who end)
        local inv = d.inv and d.inv[g.name]
        if inv and inv.ai ~= nil then row.autoInvite = inv.ai end
        rows[#rows + 1] = row
    end
    return rows
end

-- The alerts of `rows`: { kind = "full", guild, pct } at or over `o.fullPct`; { kind = "quiet", guild, days } for
-- another guild whose officers were last heard more than `o.quietDays` days before `o.now` (never heard: only once
-- this client has listened that long, `o.since`, and only where it can hear at all); { kind = "noinvite", guild }
-- for `o.target` (where forwards go) answering with its auto-invite off.
function FH.Alerts(rows, o)
    o = o or {}
    local out = {}
    local fullPct = o.fullPct or FH.FULL_PCT
    local quiet = (o.quietDays or FH.QUIET_DAYS) * 86400
    local t = o.now or 0
    for _, r in ipairs(rows or {}) do
        if r.pct and r.pct >= fullPct then out[#out + 1] = { kind = "full", guild = r.name, pct = r.pct } end
        if not r.mine and r.canHear then
            if r.lastSeen and t - r.lastSeen > quiet then
                out[#out + 1] = { kind = "quiet", guild = r.name, days = math.floor((t - r.lastSeen) / 86400) }
            elseif not r.lastSeen and o.since and t - o.since > quiet then
                out[#out + 1] = { kind = "quiet", guild = r.name }
            end
        end
        if o.target and r.name == o.target and r.autoInvite == false then
            out[#out + 1] = { kind = "noinvite", guild = r.name }
        end
    end
    return out
end

local function sameName(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    return (a:match("^[^-]+") or a):lower() == (b:match("^[^-]+") or b):lower()
end
FH.SameName = sameName

-- Adds `e` ({ n, g, s, dir, t }) at the log's head, dropping the oldest past `max` and any older than LOG_TTL.
function FH.LogAdd(log, e, t, max)
    max = max or FH.LOG_MAX
    e.t = e.t or t
    e.u = e.u or e.t
    table.insert(log, 1, e)
    for i = #log, 1, -1 do
        if i > max or (t and log[i].t and t - log[i].t > FH.LOG_TTL) then table.remove(log, i) end
    end
    return log
end

-- The newest open entry for `name` ("sent" or "received") takes `status` and `by`. Whether one did.
function FH.LogSet(log, name, status, by, t, dir)
    for _, e in ipairs(log) do
        if sameName(e.n, name) and (e.s == "sent" or e.s == "received" or e.s == "lost") and (not dir or e.dir == dir) then
            e.s, e.by, e.u = status, by, t
            return true
        end
    end
    return false
end

-- Open entries older than LOST_AFTER read "lost". How many did.
function FH.LogExpire(log, t)
    local n = 0
    for _, e in ipairs(log) do
        if (e.s == "sent" or e.s == "received") and e.t and t - e.t > FH.LOST_AFTER then
            e.s, e.u = "lost", t
            n = n + 1
        end
    end
    return n
end

-- Random NONCE_LEN letters and digits.
function FH.NewNonce()
    local chars = "0123456789abcdefghijklmnopqrstuvwxyz"
    local out = {}
    for i = 1, FH.NONCE_LEN do
        local k = math.random(1, #chars)
        out[i] = chars:sub(k, k)
    end
    return table.concat(out)
end

----------------------------------------------------------------------
-- Storage (db.familyHealth) and session state (GuildOS.State.familyHealth)
----------------------------------------------------------------------
function FH:Store()
    local db = GuildOS.db
    if not db then return nil end
    local s = type(db.familyHealth) == "table" and db.familyHealth or {}
    db.familyHealth = s
    s.log = type(s.log) == "table" and s.log or {}
    s.seen = type(s.seen) == "table" and s.seen or {}
    s.vers = type(s.vers) == "table" and s.vers or {}
    s.inv = type(s.inv) == "table" and s.inv or {}
    s.mem = type(s.mem) == "table" and s.mem or {}
    s.prefs = type(s.prefs) == "table" and s.prefs or {}
    s.since = tonumber(s.since) or now()
    return s
end

function FH:State()
    GuildOS.State = GuildOS.State or {}
    local st = GuildOS.State.familyHealth
    if not st then
        st = { answered = {}, answeredN = 0 }
        GuildOS.State.familyHealth = st
    end
    return st
end

local PREF = { fullPct = { FH.FULL_PCT, FH.PCT_MIN, FH.PCT_MAX }, quietDays = { FH.QUIET_DAYS, FH.DAYS_MIN, FH.DAYS_MAX } }
function FH:Pref(key)
    local p = PREF[key]
    local s = self:Store()
    local v = s and s.prefs[key]
    return p and (clamp(v, p[2], p[3]) or p[1]) or nil
end

function FH:SetPref(key, value)
    local p, s = PREF[key], self:Store()
    if not (p and s) then return nil end
    local v = clamp(value, p[2], p[3])
    if v then s.prefs[key] = v end
    self:_Changed()
    return self:Pref(key)
end

function FH:_Changed()
    if self.onChange then GuildOS:SafeCall(self.onChange) end
end

----------------------------------------------------------------------
-- What the tab reads
----------------------------------------------------------------------
-- Whether this client's channel can carry addon messages now: then officers can be heard and answers come back.
function FH:CanHear()
    return GuildOS.Compat.ChannelAddonOK() and true or false
end

-- The channel for this character: { joined, index, held (seconds left or nil), refused (reason or nil),
-- addonOK, probed (a probe result is stored), check (the channel check's line), throttled }.
function FH:Channel()
    local Fam = F()
    local out = { addonOK = self:CanHear() }
    if not (Fam and Fam:Active()) then return out end
    out.index = Fam:ChannelIndex()
    out.joined = out.index ~= nil
    local held, left = GuildOS.Compat.ChannelHeld(Fam:ChannelName())
    if held then out.held = math.ceil(tonumber(left) or 0) end
    local e = Fam.JoinError and Fam:JoinError()
    if e and e.name == Fam:ChannelName() then out.refused = e.reason end
    out.throttled = Fam:Throttled() or nil
    out.probed = type(GuildOSDB) == "table" and type(GuildOSDB.probeChannel) == "table" or false
    -- The automatic channel check's line (AllianceLink.ChannelCheckText): pending, on, or off and why (#535).
    local Link = GuildOS.AllianceLink
    out.check = Link and Link.ChannelCheckText and Link.ChannelCheckText() or nil
    return out
end

-- What /gos family status's first lines say (Family:StatusReport), for the tab: { active, source ("site" or
-- "relay"), version (the key's), ended (the version a "gone" ended, or nil) }. A key-version split between guilds shows
-- as different versions here, and as a guild that never answers a test path (only clients on our key hear it).
function FH:Source()
    local Fam = F()
    local fam = Fam and Fam:Get()
    local gone = Fam and Fam.GoneOf and Fam.GoneOf(GuildOS.db) or nil
    local out = { active = fam ~= nil, ended = type(gone) == "table" and tonumber(gone.version) or nil }
    if fam then out.source, out.version = fam.relayed and "relay" or "site", fam.version end
    return out
end

-- Whether the Family tab has anything to show: a family in force, or one that ended (its "ended at vN").
function FH:Shown()
    local s = self:Source()
    return s.active or s.ended ~= nil
end

-- Our roster: (members, guild master, officers online).
function FH:_OwnRoster()
    local n = (GuildOS.RosterCount and GuildOS.RosterCount()) or (GetNumGuildMembers and GetNumGuildMembers()) or 0
    local gm, officers = nil, {}
    local maxRank = (GuildOS.db and GuildOS.db.settings and GuildOS.db.settings.officerMaxRank) or 1
    local info = GuildOS.RosterInfo or GetGuildRosterInfo
    for i = 1, (tonumber(n) or 0) do
        local name, _, rankIndex, _, _, _, _, _, online = info(i)
        if type(name) == "string" and not GuildOS.Compat.IsSecret(name, rankIndex) then
            local short = name:match("^[^-]+") or name
            if rankIndex == 0 then gm = short end
            if online and rankIndex and rankIndex <= maxRank and #officers < 5 then officers[#officers + 1] = short end
        end
    end
    return tonumber(n) or 0, gm, officers
end

-- Family.heard as server times (its `t` is the session clock).
function FH:_Heard()
    local out, tn, tc = {}, now(), clock()
    for who, h in pairs(F().heard or {}) do
        out[who] = { g = h.g, r = h.r, at = tn - math.max(0, tc - (h.t or tc)) }
    end
    return out
end

-- Officers of other guilds heard this session go into db.familyHealth.seen (the newest time per guild).
function FH:Snapshot()
    local Fam, s = F(), self:Store()
    if not (Fam and s and Fam:Active()) then return end
    local mine = Fam:Mine()
    for _, h in pairs(self:_Heard()) do
        if h.g ~= mine and Fam:IsOfficer(h.g, h.r) and (not s.seen[h.g] or h.at > s.seen[h.g]) then s.seen[h.g] = h.at end
    end
    FH.LogExpire(s.log, now())
end

function FH:Rows()
    local Fam, s = F(), self:Store()
    if not (Fam and s) then return {} end
    local fam = Fam:Get()
    if not fam then return {} end
    self:Snapshot()
    local members, gm, officers = self:_OwnRoster()
    return FH.BuildRows(fam, {
        mine = Fam:Mine(), now = now(), ownMembers = members, ownGM = gm, ownOfficers = officers,
        heard = self:_Heard(), isOfficer = function(g, r) return Fam:IsOfficer(g, r) end,
        seen = s.seen, mem = s.mem, vers = s.vers, inv = s.inv, ours = GuildOS.VERSION, canHear = self:CanHear(),
    })
end

-- Where a forward goes by default (Family.ForwardTarget), the target the "auto-invite off" alert watches.
function FH:Target()
    local Fam = F()
    local fam = Fam and Fam:Get()
    return fam and Fam.ForwardTarget(fam, Fam:Mine()) or nil
end

function FH:CurrentAlerts(rows)
    local s = self:Store()
    return FH.Alerts(rows or self:Rows(), { now = now(), fullPct = self:Pref("fullPct"), quietDays = self:Pref("quietDays"),
        since = s and s.since, target = self:Target() })
end

-- The routing as the site set it: { order = { names }, target, main, full, recruitTo }.
function FH:Routing()
    local Fam = F()
    local fam = Fam and Fam:Get()
    if not fam then return nil end
    local order = {}
    for i, g in ipairs(fam.guilds) do order[i] = g.name end
    return { order = order, target = self:Target(), main = fam.main, full = fam.full == true, recruitTo = fam.recruitTo }
end

-- Whether this character may change the family-wide settings (on guildos.me): a guild master of a family guild.
function FH:CanEdit()
    local Fam = F()
    local fam = Fam and Fam:Get()
    local _, _, rank = GetGuildInfo("player")
    return FH.CanEditFamily(fam, Fam and Fam:Mine(), rank)
end

function FH:Log()
    local s = self:Store()
    return s and s.log or {}
end

-- This character's auto-invite (the recruitment's switch, the guild's db): true, false, or nil with none.
function FH:AutoInvite()
    local r = GuildOS.db and GuildOS.db.recruitment
    local cfg = r and r.autoInvite
    if type(cfg) ~= "table" then return nil end
    return cfg.enabled == true
end

function FH:SetAutoInvite(on)
    local r = GuildOS.db and GuildOS.db.recruitment
    local cfg = r and r.autoInvite
    if type(cfg) ~= "table" then return false end
    cfg.enabled = on and true or false
    self:_Changed()
    return true
end

----------------------------------------------------------------------
-- The forwarded recruits' log
----------------------------------------------------------------------
function FH:_LogSent(name, target)
    local s = self:Store()
    if not s then return end
    FH.LogAdd(s.log, { n = name, g = target, s = "sent", dir = "out" }, now())
    self:_Changed()
end

function FH:_LogReceived(name, from, asker)
    local s = self:Store()
    if not s then return end
    FH.LogAdd(s.log, { n = name, g = from, s = "received", dir = "in", by = asker }, now())
    self:_Changed()
end

-- A "took" heard from anybody of the family: a forward of ours, or a job we received, was taken.
function FH:_OnTook(sender, guild, fields)
    local s = self:Store()
    local name = type(fields) == "table" and fields[1]
    if not (s and type(name) == "string") then return end
    local by = GuildOS.AllianceLink.Speaker(sender) .. (guild and (" (" .. guild .. ")") or "")
    if FH.LogSet(s.log, name, "taken", by, now()) then self:_Changed() end
end

----------------------------------------------------------------------
-- The test path
----------------------------------------------------------------------
-- From a click: says "ping" on the family channel. (true) or (false, why): "family", "officer", "wait" (seconds
-- left as a second value), "channel", "throttled", "lockdown".
function FH:TestPath()
    local Fam = F()
    if not (Fam and Fam:Active()) then return false, "family" end
    if not Fam:CanForward() then return false, "officer" end
    local st, t = self:State(), clock()
    if st.ping and t - st.ping.at < FH.PING_GAP then return false, "wait", math.ceil(FH.PING_GAP - (t - st.ping.at)) end
    local nonce = FH.NewNonce()
    local ready, why = Fam:_SendReady()
    local via
    if ready then
        via = "addon"
        GuildOS.Compat.After(0, function() Fam:Send("ping", { nonce }, "NORMAL") end)
    elseif why == "addon" or why == "held" then
        if not Fam:SayJob("ping", { nonce }) then return false, "lockdown" end
        via = "line"
    else
        return false, why or "channel"
    end
    st.ping = { nonce = nonce, at = t, sentAt = now(), via = via, answers = {}, done = false }
    GuildOS.Compat.After(FH.PING_WAIT, function()
        if st.ping and st.ping.nonce == nonce then
            st.ping.done = true
            self:_Changed()
        end
    end)
    self:_Changed()
    return true, via
end

-- The test in progress or last done: { nonce, at, via, answers = { [who] = { guild, v, ai, m } }, done }, or nil.
function FH:Ping()
    return self:State().ping
end

-- A ping heard: a family officer answers by itself, only to a family officer, once a nonce, at most one answer an
-- ANSWER_GAP, and only from a timer where its own channel takes addon messages (a line needs a key press).
function FH:_OnPing(sender, _, rank, fields, gi)
    local Fam = F()
    local nonce = FH.Nonce(type(fields) == "table" and fields[1] or nil)
    if not nonce or not Fam:CanForward() then return false end
    if not Fam:IsOfficerByName(sender, gi, rank) then return false end
    local st, t = self:State(), clock()
    if st.answered[nonce] or t - (st.answerAt or -math.huge) < FH.ANSWER_GAP then return false end
    if st.answeredN >= 200 then st.answered, st.answeredN = {}, 0 end
    st.answered[nonce], st.answeredN, st.answerAt = true, st.answeredN + 1, t
    if not Fam:_SendReady() then return false end
    local members = select(1, self:_OwnRoster())
    local fam = Fam:Get()
    local fields2 = FH.PongFields(nonce, GuildOS.VERSION, self:AutoInvite(), members, fam and fam.version)
    GuildOS.Compat.After(math.random() * FH.ANSWER_MAX, function() Fam:Send("pong", fields2, "NORMAL") end)
    return true
end

-- An answer heard (anybody's test): its version, auto-invite and members are kept for its guild; ours lists it.
function FH:_OnPong(sender, guild, _, fields)
    local p = FH.ReadPong(fields)
    local s = self:Store()
    if not (p and s and type(guild) == "string") then return end
    local who = GuildOS.AllianceLink.Speaker(sender)
    local t = now()
    if p.v then
        local vs = type(s.vers[guild]) == "table" and s.vers[guild] or {}
        s.vers[guild] = vs
        if not vs[who] then
            local n, oldest, oldT = 0, nil, math.huge
            for k, e in pairs(vs) do
                n = n + 1
                if (tonumber(e.t) or 0) < oldT then oldest, oldT = k, tonumber(e.t) or 0 end
            end
            if n >= FH.KEEP_PER_GUILD and oldest then vs[oldest] = nil end
        end
        vs[who] = { v = p.v, t = t }
    end
    if p.ai ~= nil then s.inv[guild] = { ai = p.ai, t = t } end
    if p.m and guild ~= F():Mine() then s.mem[guild] = { m = p.m, t = t } end
    if not s.seen[guild] or t > s.seen[guild] then s.seen[guild] = t end
    local ping = self:State().ping
    if ping and ping.nonce == p.nonce and not ping.done then
        ping.answers[who] = { guild = guild, v = p.v, ai = p.ai, m = p.m, kv = p.kv }
    end
    self:_Changed()
end

----------------------------------------------------------------------
-- Lifecycle
----------------------------------------------------------------------
function FH:Initialize()
    local Fam = F()
    if not Fam or self._started then return end
    self._started = true
    Fam.LINE_KINDS = Fam.LINE_KINDS or { fwd = true }
    Fam.LINE_KINDS.ping = true
    Fam:OnMessage("ping", function(...) FH:_OnPing(...) end)
    Fam:OnMessage("pong", function(...) FH:_OnPong(...) end)
    -- "took": Family's own handler first (ours only, off the queue), then the log (anybody's).
    local took = Fam.handlers and Fam.handlers.took
    Fam:OnMessage("took", function(sender, guild, rank, fields, gi)
        if took then took(sender, guild, rank, fields, gi) end
        FH:_OnTook(sender, guild, fields)
    end)
    -- A forward that went: the log's "sent". Whatever arguments Family:Forward takes, passed on as they are.
    local forward = Fam.Forward
    Fam.Forward = function(fam, name, toGuild, ...)
        local sent = forward(fam, name, toGuild, ...)
        if sent then
            local full = Fam.InviteName(type(name) == "string" and strtrim(name) or nil)
            local f = fam:Get()
            local target = f and Fam.ForwardTarget(f, fam:Mine(), toGuild)
            if full and target then GuildOS:SafeCall(FH._LogSent, FH, full, target) end
        end
        return sent
    end
    -- A job received (Recruitment:FamilyInvite): the log's "received", then "invited" when this officer invites.
    local R = GuildOS.Recruitment
    if R and R.FamilyInvite then
        local invite = R.FamilyInvite
        R.FamilyInvite = function(rec, full, from, asker, onDone, ...)
            local done = function(...)
                local s = FH:Store()
                if s and FH.LogSet(s.log, full, "invited", GuildOS.Compat.PlayerName(), now(), "in") then FH:_Changed() end
                if onDone then return onDone(...) end
            end
            local ok = invite(rec, full, from, asker, done, ...)
            if ok then GuildOS:SafeCall(FH._LogReceived, FH, full, from, asker) end
            return ok
        end
    end
    GuildOS.Compat.NewTicker(FH.TICK, function()
        if GuildOS.db then GuildOS:SafeCall(FH.Snapshot, FH) end
    end)
end
