----------------------------------------------------------------------
-- Guild OS - Recruit contacts: who the scanner whispered or invited, and the do-not-whisper list (issue #686)
--
-- The scanner used to remember a whisper for 30 minutes, in memory, on one officer's client: a /reload, another
-- officer or a changed filter offered the same player again, and they were whispered twice. Now every whisper or
-- invite the scanner sends is kept here, per guild, in the saved variables, and shared with the other officers:
--
--   db.recruitContacts = { sent  = { [key] = { at, by, n } },            -- the last contact: when, which officer, name
--                          block = { [key] = { v = true|false, at, by, n } },  -- do not whisper (a neutral opt-out)
--                          rev   = { sent = { [key] = at }, block = { [key] = at } } }
--
-- `key` is the player as the scanner tells players apart: the whole name, realm and all, on retail; the name alone
-- elsewhere (issue #184), lower case. `n` is the name to show.
--
-- The do-not-whisper list is no ban: it never blocks an invite by hand or the keyword auto-invite; it only keeps
-- the player out of the scanner's results and batches.
--
-- Synced over the officer domain "rcontact" (SyncService: only an officer's write counts). It goes over GUILD, as
-- the bans do, because WoW: Forever has no OFFICER addon channel: only a name, a time and an officer's name travel,
-- and only an officer's client keeps them. The later `at` wins; a cleared block is a tombstone for TOMBSTONE_TTL,
-- its time kept in `rev` for good, so an old copy never brings it back. Officers send every block and the recent
-- contacts again on a sync request (Backfill), in batches.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local RecruitContacts = {}
GuildOS.RecruitContacts = RecruitContacts

RecruitContacts.DOMAIN = "rcontact"
RecruitContacts.KINDS = { sent = true, block = true }
RecruitContacts.KEEP = 400 * 86400            -- a contact older than this is forgotten ("never again" lasts this long)
RecruitContacts.TOMBSTONE_TTL = 90 * 86400    -- a cleared block's tombstone
RecruitContacts.BACKFILL_SENT = 90 * 86400    -- the contacts a backfill sends: this recent,
RecruitContacts.BACKFILL_MAX = 1500           -- at most this many, the newest first
RecruitContacts.BATCH = 80                    -- entries per envelope
RecruitContacts.BATCH_GAP = 2                 -- seconds between envelopes
RecruitContacts.BACKFILL_GAP = 1800           -- seconds between two backfills (a /gos sync forces one)
local KEY_MAX = 80
local NAME_MAX = 48
local FUTURE_SLACK = 300

local function now() return (GetServerTime and GetServerTime()) or 0 end

local function store()
    local d = GuildOS.db
    if type(d) ~= "table" then return { sent = {}, block = {}, rev = { sent = {}, block = {} } } end
    if type(d.recruitContacts) ~= "table" then d.recruitContacts = {} end
    local s = d.recruitContacts
    if type(s.sent) ~= "table" then s.sent = {} end
    if type(s.block) ~= "table" then s.block = {} end
    if type(s.rev) ~= "table" then s.rev = {} end
    if type(s.rev.sent) ~= "table" then s.rev.sent = {} end
    if type(s.rev.block) ~= "table" then s.rev.block = {} end
    return s
end
RecruitContacts._store = store

local function lastAt(s, kind, key)
    local e = s[kind][key]
    if type(e) == "table" and type(e.at) == "number" then return e.at end
    return tonumber(s.rev[kind][key]) or 0
end

function RecruitContacts:Initialize()
    if GuildOS.SyncService then
        GuildOS.SyncService:On(self.DOMAIN, function(env, sender) RecruitContacts:OnSync(env, sender) end)
    end
    self:Prune()
end

----------------------------------------------------------------------
-- Keys and names
----------------------------------------------------------------------
--- The key a player is kept under: the whole name on retail (a name without a realm is this realm's), the name
--- alone elsewhere; lower case. "" for nothing.
function RecruitContacts.Key(name)
    if type(name) ~= "string" or name == "" then return "" end
    if GuildOS.Client.isRetail then return (GuildOS:KeyOfRosterName(name) or ""):lower() end
    return (name:match("^([^-]+)") or name):lower()
end

--- The name shown for a player: as given, realm and all on retail, the name alone elsewhere.
function RecruitContacts.Shown(name)
    if type(name) ~= "string" then return "?" end
    if GuildOS.Client.isRetail then return name end
    return name:match("^([^-]+)") or name
end

----------------------------------------------------------------------
-- Reading
----------------------------------------------------------------------
--- The last contact with the player: its time and the officer, or nil.
function RecruitContacts:Last(name)
    local e = store().sent[self.Key(name)]
    if type(e) == "table" and type(e.at) == "number" then return e.at, e.by end
    return nil
end

--- Whether the player was contacted within `days` (0: ever, as far as KEEP goes).
function RecruitContacts:Recent(name, days, t)
    local at = self:Last(name)
    if not at then return false end
    days = tonumber(days) or 0
    if days <= 0 then return true end
    return (t or now()) - at < days * 86400
end

--- Whether the player is on the do-not-whisper list.
function RecruitContacts:IsBlocked(name)
    local e = store().block[self.Key(name)]
    return type(e) == "table" and e.v == true
end

--- The do-not-whisper list, the newest first: { key, name, at, by }.
function RecruitContacts:Blocked()
    local out = {}
    for k, e in pairs(store().block) do
        if type(e) == "table" and e.v == true then
            out[#out + 1] = { key = k, name = e.n or k, at = e.at, by = e.by }
        end
    end
    table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return out
end

function RecruitContacts:BlockedCount()
    local n = 0
    for _, e in pairs(store().block) do
        if type(e) == "table" and e.v == true then n = n + 1 end
    end
    return n
end

----------------------------------------------------------------------
-- Writing (officers)
----------------------------------------------------------------------
local function wire(kind, key, e)
    return { s = kind, k = key, t = e.at, b = e.by, n = e.n, v = (kind == "block") and e.v or nil }
end

local function publish(items)
    local SS = GuildOS.SyncService
    if not SS or #items == 0 then return end
    SS:Publish(RecruitContacts.DOMAIN, "set", { items = items }, { priority = "BULK" })
end

local function stamp(s, kind, key)
    local at = now()
    local last = lastAt(s, kind, key)
    if last >= at then at = last + 1 end
    return at
end

--- The scanner contacted these players (a whisper or an invite), now, as this officer: kept and published in one
--- envelope. How many were recorded.
function RecruitContacts:Record(names)
    if not GuildOS:IsOfficer() then return 0 end
    local s, items, me = store(), {}, GuildOS.Compat.PlayerName()
    for _, name in ipairs(type(names) == "table" and names or { names }) do
        local key = self.Key(name)
        if key ~= "" then
            local e = { at = stamp(s, "sent", key), by = me, n = self.Shown(name) }
            s.sent[key] = e
            items[#items + 1] = wire("sent", key, e)
        end
    end
    publish(items)
    if #items > 0 then self:Refresh() end
    return #items
end

--- Put the player on the do-not-whisper list, or take them off. Officers only. Whether it changed.
function RecruitContacts:SetBlocked(name, on)
    if not GuildOS:IsOfficer() then return false end
    on = on and true or false
    local key = self.Key(name)
    if key == "" or self:IsBlocked(name) == on then return false end
    local s = store()
    local held = s.block[key]
    local e = { v = on, at = stamp(s, "block", key), by = GuildOS.Compat.PlayerName(),
                n = (on and self.Shown(name)) or (type(held) == "table" and held.n) or self.Shown(name) }
    s.block[key] = e
    publish({ wire("block", key, e) })
    self:Refresh()
    return true
end

--- Forget old contacts and old tombstones; their time stays in `rev`.
function RecruitContacts:Prune(t)
    t = t or now()
    local s = store()
    for k, e in pairs(s.sent) do
        if type(e) ~= "table" or type(e.at) ~= "number" or t - e.at > self.KEEP then
            if type(e) == "table" and type(e.at) == "number" then
                s.rev.sent[k] = math.max(tonumber(s.rev.sent[k]) or 0, e.at)
            end
            s.sent[k] = nil
        end
    end
    for k, e in pairs(s.block) do
        if type(e) ~= "table" or (e.v ~= true and t - (e.at or 0) > self.TOMBSTONE_TTL) then
            if type(e) == "table" and type(e.at) == "number" then
                s.rev.block[k] = math.max(tonumber(s.rev.block[k]) or 0, e.at)
            end
            s.block[k] = nil
        end
    end
    -- A forgotten contact's time is only needed while a copy of it could still come: KEEP after it.
    for k, at in pairs(s.rev.sent) do
        if type(at) ~= "number" or t - at > self.KEEP then s.rev.sent[k] = nil end
    end
end

----------------------------------------------------------------------
-- Receiving
----------------------------------------------------------------------
--- An entry off the network ({ s, k, t, b, n, v }) checked field by field: kind, key, entry; or nil.
function RecruitContacts.Valid(it, t, sender)
    if type(it) ~= "table" or not RecruitContacts.KINDS[it.s] then return nil end
    local k = it.k
    if type(k) ~= "string" or k == "" or #k > KEY_MAX or k:find("|", 1, true) or k ~= k:lower() then return nil end
    local at = GuildOS.Finite(it.t)
    if not at or at <= 0 or at > t + FUTURE_SLACK then return nil end
    at = math.floor(at)
    local v
    if it.s == "block" then
        if type(it.v) ~= "boolean" then return nil end
        v = it.v
    end
    local by = (type(it.b) == "string" and it.b ~= "") and GuildOS:SanitizeUserText(it.b, NAME_MAX) or sender
    local n = (type(it.n) == "string" and it.n ~= "") and GuildOS:SanitizeUserText(it.n, NAME_MAX) or k
    return it.s, k, { v = v, at = at, by = by, n = n }
end

--- Entries from an officer (SyncService checked it): kept on an officer's client only, the later winning. How many.
function RecruitContacts:Apply(items, sender)
    if type(items) ~= "table" or not GuildOS:IsOfficer() then return 0 end
    local s, t, n = store(), now(), 0
    for _, it in ipairs(items) do
        local kind, key, e = self.Valid(it, t, sender)
        if kind and e.at > lastAt(s, kind, key) and not (kind == "sent" and t - e.at > self.KEEP) then
            s[kind][key] = e
            n = n + 1
        end
    end
    return n
end

function RecruitContacts:OnSync(env, sender)
    if type(env) ~= "table" or env.act ~= "set" or type(env.data) ~= "table" then return end
    if self:Apply(env.data.items, sender) > 0 then self:Refresh() end
end

--- Every block (tombstones too) and the recent contacts, in batches: on a sync request (CommSystem) at most once a
--- BACKFILL_GAP, `force` (/gos sync) always. Officers only; one at a time.
function RecruitContacts:Backfill(force)
    if not GuildOS:IsOfficer() or not GuildOS.SyncService or self._backfilling then return end
    local clock = (GetTime and GetTime()) or 0
    if not force and self._backfillAt and clock - self._backfillAt < self.BACKFILL_GAP then return end
    self._backfillAt = clock
    self:Prune()
    local s, t, items, sent = store(), now(), {}, {}
    for k, e in pairs(s.block) do
        if type(e) == "table" then items[#items + 1] = wire("block", k, e) end
    end
    for k, e in pairs(s.sent) do
        if type(e) == "table" and t - e.at <= self.BACKFILL_SENT then sent[#sent + 1] = wire("sent", k, e) end
    end
    table.sort(sent, function(a, b) return a.t > b.t end)
    for i = 1, math.min(#sent, self.BACKFILL_MAX) do items[#items + 1] = sent[i] end
    if #items == 0 then return end
    self._backfilling = true
    local function send(i)
        local batch = {}
        for j = i, math.min(i + self.BATCH - 1, #items) do batch[#batch + 1] = items[j] end
        publish(batch)
        if items[i + self.BATCH] then
            GuildOS.Compat.After(self.BATCH_GAP, function() send(i + self.BATCH) end)
        else
            self._backfilling = nil
        end
    end
    send(1)
end

----------------------------------------------------------------------
-- Screens
----------------------------------------------------------------------
--- Who is told of a change: the scanner's panels.
function RecruitContacts:Refresh()
    local RS = GuildOS.RecruitScanner
    if RS and RS.RefreshPanels then RS:RefreshPanels() end
end

--- "3d ago", "5h ago", "just now": how long since `at`.
function RecruitContacts.Ago(at, t)
    local L = GuildOS.L
    local d = math.max(0, (t or now()) - (at or 0))
    if d >= 86400 then return string.format(L["%dd ago"], math.floor(d / 86400)) end
    if d >= 3600 then return string.format(L["%dh ago"], math.floor(d / 3600)) end
    if d >= 60 then return string.format(L["%dm ago"], math.floor(d / 60)) end
    return L["just now"]
end
