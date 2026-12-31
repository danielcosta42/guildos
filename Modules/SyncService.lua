----------------------------------------------------------------------
-- Guild OS - Sync Service (protocol v2)
--
-- A thin, versioned publish/subscribe layer that sits ON TOP of
-- CommSystem's transport (serialize -> compress -> chunk). New
-- shared-state features (points/DKP, calendar events, guild bank,
-- polls, ...) publish through here instead of inventing ad-hoc message
-- strings, so they automatically get:
--   * a versioned envelope (protocol version + addon version)
--   * messageId dedup (drops echoes and re-deliveries)
--   * per-entity revision checks (highest revision wins)
--   * officer-domain write-permission enforcement
--   * optional ACK for critical messages (award/delete) with one retry
--
-- Backward compatible: this is carried as a single new CommSystem wire
-- type ("SV"). Every legacy message type keeps working untouched.
--
-- Addresses ADR-0010 (central type inventory) and ADR-0012 (protocol
-- versioning) for all *new* domains.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local C_Timer = GuildOS.Timer or C_Timer   -- timed by /gos debug spikes (Core/Core.lua)
local SyncService = {}
GuildOS.SyncService = SyncService

local LibSerialize = LibStub("GuildOS-LibSerialize")

SyncService.PROTOCOL_VERSION = 2
SyncService.ENVELOPE_MSGTYPE = "SV"   -- CommSystem wire tag carrying a v2 envelope

-- Domains whose WRITES require the sender to be a verified guild officer.
-- Reads (snapshots applied locally) are still gated by these because the
-- sender is the writer. Member-level actions inside an officer domain are
-- whitelisted per domain in MEMBER_ACTIONS below.
SyncService.OFFICER_DOMAINS = {
    points   = true,   -- DKP / EPGP / loot council economy
    event    = true,   -- calendar event create/update/delete (rsvp is member-level)
    poll     = true,   -- poll create/close (vote is member-level)
    bulletin = true,   -- officer announcements
    cta      = true,   -- an officer's call to arms (answering it is a member action, issue #108)
    ban      = true,   -- blacklist add/remove (officer-authoritative)
    alt      = true,   -- alt links, one entry per alt with a tombstone on unlink (issue #424)
    osheet   = true,   -- a member's officer sheet, the long text (issue #427): officers write, and only officers keep it
    hnote    = true,   -- a player's permanent officer note, kept with their history (#449, specs/salao/saidas.md)
    discipline = true, -- the disciplinary record (issue #402): officers write, and only officers keep it
    reminder  = true,  -- when an officer reminded a member to install GuildOS (issue #422)
    modalert  = true,  -- an officer claiming a flagged chat line, so the others do not alert (issue #404)
    audit    = true,   -- guild audit trail (officer-authoritative, id-deduped)
    allyhide  = true,  -- lines an officer hid from the alliance room
    guildcfg  = true,  -- the guild's officer threshold (issue #81), its loot system (#185) and rule (audit L7), its trials (#249)
    founding  = true,  -- WoW: Forever's founding and an officer's suggested date (issue #208)
    allylink  = true,  -- the alliance code an officer saved (issue #348); ask/have are member relays
    family    = true,  -- the guild family from guildos.me, relayed by an officer (site spec 127); ask is a member's
    gbankneed = true,  -- how much of each item the guild bank should hold (issue #380)
    gbankclean = true, -- what officers marked to take out of the guild bank and sell (issue #380)
    marks     = true,  -- the officers' safe list and nicknames (issue #429)
    trial     = true,  -- one trial and its evaluation notes, or a pruned trial's tombstone (audit N5)
    trialg    = true,  -- the same without its notes, over GUILD, where the client has no OFFICER channel (Forever)
    rcontact  = true,  -- who the recruit scanner whispered and the do-not-whisper list (#686), over GUILD (Forever)
    veilev    = true,  -- Winter Veil's event, its public part, from an officer's inbox to members without the companion
}

-- Domains outside OFFICER_DOMAINS whose handlers trust IsOfficerByName(sender) themselves.
-- Handlers never see the channel, so the GUILD rule is held here (issue #81).
SyncService.GUILD_ONLY_DOMAINS = {
    ["core.roster"] = true,  -- CoreManager's officer roster updates
    journal        = true,   -- each member's own journal (#205): from the guild, never a whisper
    foundingSelf   = true,   -- each member's own join date (#208), filed under its sender
    birthday       = true,   -- a member's birthday, for their own characters; officers correct it (#428)
    absence        = true,   -- a member's declared absence, for their own characters; officers end it early (guildos-web#1400)
    fallen         = true,   -- a death on a Hardcore realm, for the member's own characters; officers mark and undo anybody (#786)
    gbank          = true,   -- the guild bank's picture, its ledger and asks for them (#380)
    gbankreq       = true,   -- a member's request for an item; officers close it (#380)
    craftorder     = true,   -- a member's craft order and its crafter's answers (#389)
    wanted         = true,   -- a member's want for an item and guildmates' mails on the way (#678)
    pvp            = true,   -- a member's world PvP line for the season, and officers' bounties (#694)
}

-- Officer domains that travel only over the game's OFFICER addon channel (issue #427): free text about a person,
-- whose bytes a member's client must never get. Published there, accepted only from there; never over GUILD or a
-- whisper. On a client without that channel (Compat.OfficerAddonChannel) they are not sent at all.
SyncService.OFFICER_CHANNEL_DOMAINS = {
    osheet = true,
    hnote  = true,   -- the permanent note about a player who left or came back (#449)
    marks  = true,   -- the safe list and nicknames (#429): what officers call a member
    trial  = true,   -- a trial's evaluation notes (audit N5): never the whole table over GUILD again
}

-- Actions any guild member may perform inside an officer domain, over GUILD. Keyed by domain:
-- an action word that opened every domain let a member send the guild's officer threshold
-- dressed as an RSVP, and so become an officer everywhere (issue #108).
SyncService.MEMBER_ACTIONS = {
    event = { rsvp = true, ask = true },   -- event signup, and a member asking for the upcoming events at login
    allylink = { ask = true, have = true },   -- asking for the alliance code, and relaying an officer's
    family = { ask = true, have = true },     -- asking for the family an officer's block names, and handing on a copy
                                              -- that names its officer (Family:_TakeSite checks it, ADR-0049)
    veilev = { ask = true },                  -- a member with no Winter Veil event asking for it
    poll  = { vote = true },    -- poll vote
    cta   = { going = true },   -- "On my way" to an officer's call to arms (issue #108)
    points = { probe = true },  -- a member's client asking what points entries it missed (no standings, launch blocker 1)
}

-- Actions inside an officer domain that whoever the guild lets do them may send over GUILD (issue #283).
-- The domain's handler holds the rest of the rule: a creator who is not an officer writes only their own events.
SyncService.RANKED_ACTIONS = {
    -- `rsvps`: an event's answers in the catch-up; a creator who is not an officer, for their own events only.
    event = { create = true, update = true, cancel = true, delete = true, rsvps = true },
}

SyncService.handlers    = {}   -- [domain] = function(env, sender)
SyncService.seenIds     = {}   -- messageId dedup set
SyncService.seenCount   = 0
SyncService.pendingAcks = {}   -- [id] = { tries, payload, target, priority, dom, act }

----------------------------------------------------------------------
-- Lifecycle
----------------------------------------------------------------------
function SyncService:Initialize()
    -- Persistent revision store: db.sync.rev[domain][entityKey] = number
    GuildOS.db.sync = GuildOS.db.sync or {}
    GuildOS.db.sync.rev = GuildOS.db.sync.rev or {}
    self.seenIds = {}
    self.seenCount = 0
    self.pendingAcks = {}
    -- The guild's settings an officer decides: the officer threshold (issue #81) and, on retail, the
    -- loot system (issue #185). A client before #185 reads a loot system as a threshold with no `max`.
    self:On("guildcfg", function(env, sender)
        if env.act == "lootsys" then return GuildOS:OnLootSystemSync(env) end
        -- The guild's own loot rule (issue #333); a client before it reads a threshold with no `max`.
        if env.act == "lootrule" then
            if GuildOS.LootRule then GuildOS.LootRule:OnSync(env) end
            return
        end
        -- WoW: Forever's minimum item level for a 60 (issue #206); a client before it reads a
        -- threshold with no `max`, which it ignores.
        if env.act == "readymin" then
            if GuildOS.Readiness then GuildOS.Readiness:OnMinIlvlSync(env) end
            return
        end
        -- The guild's trial length and its switch for new members (issue #249); neither carries `max`.
        if env.act == "trialdays" or env.act == "trialauto" then
            if GuildOS.TrialTracker then GuildOS.TrialTracker:OnConfigSync(env) end
            return
        end
        -- The disciplinary record's term and ladder (issue #402); neither carries `max`.
        if env.act == "discterm" or env.act == "discladder" or env.act == "disctpl" or env.act == "discrank" then
            if GuildOS.Discipline then GuildOS.Discipline:OnConfigSync(env) end
            return
        end
        -- The officers' list of chat alerts (issue #404); it carries no `max`.
        if env.act == "modrules" then
            if GuildOS.ModAlerts then GuildOS.ModAlerts:OnConfigSync(env) end
            return
        end
        -- And the anti-flood's limits (issue #405); it carries no `max`.
        if env.act == "modflood" then
            if GuildOS.ModFlood then GuildOS.ModFlood:OnConfigSync(env) end
            return
        end
        -- And the newcomer's quarantine (issue #406); it carries no `max`.
        if env.act == "newcomer" then
            if GuildOS.Newcomer then GuildOS.Newcomer:OnConfigSync(env) end
            return
        end
        -- The guild's welcome (#449): the switch, the messages, the Discord; it carries no `max`.
        if env.act == "welcome" then
            if GuildOS.Recruitment and GuildOS.Recruitment.OnWelcomeConfigSync then
                GuildOS.Recruitment:OnWelcomeConfigSync(env, sender)
            end
            return
        end
        -- The guild's rules (issue #407), kept on every client; it carries no `max`.
        if env.act == "rules" then
            if GuildOS.GuildRules then GuildOS.GuildRules:OnConfigSync(env) end
            return
        end
        -- The guild bank's tax (Ley), set by the Guild Master; it carries no `max`.
        if env.act == "banktax" then
            if GuildOS.GuildBank and GuildOS.GuildBank.OnTaxSync then GuildOS.GuildBank:OnTaxSync(env) end
            return
        end
        -- Who creates calendar events (issue #283).
        if env.act == "events" then
            GuildOS:OnEventMaxRankSync(env)
            return
        end
        -- And which kinds of event the ranks below the officers create (issue #308); it carries no `max`.
        if env.act == "eventkinds" then
            if GuildOS.Calendar then GuildOS.Calendar:OnMemberKindsSync(env) end
            return
        end
        -- The officers from the game (#464): the Guild Master's reading, and an officer's reset to it. Neither
        -- carries `max`, so a client before 2.8 drops both in OnOfficerMaxRankSync.
        if env.act == "offauto" then return GuildOS:OnOfficerAutoSync(env, sender) end
        if env.act == "offreset" then return GuildOS:OnOfficerResetSync(env) end
        GuildOS:OnOfficerMaxRankSync(env)
    end)
end

local function newId()
    return string.format("%04X%04X", math.random(0, 0xFFFF), math.random(0, 0xFFFF))
end

----------------------------------------------------------------------
-- Register a domain handler. fn(env, sender) is called for each valid,
-- non-duplicate envelope addressed to `domain`.
----------------------------------------------------------------------
function SyncService:On(domain, fn)
    self.handlers[domain] = fn
end

----------------------------------------------------------------------
-- Publish an envelope to the guild (or a single target).
-- opts (all optional):
--   target     send to a single player (WHISPER) instead of GUILD
--   priority   ChatThrottleLib priority ("BULK"|"NORMAL"|"ALERT")
--   rev        entity revision (receiver applies only if newer)
--   pv         payload schema version (default 1)
--   src        origin tag ("local"|"sync"|"migration"|"import")
--   requireAck request an ACK from `target` (target required); 1 retry
-- Returns the messageId, or nil if it could not be sent.
----------------------------------------------------------------------
function SyncService:Publish(domain, action, data, opts)
    if not IsInGuild() then return nil end
    opts = opts or {}

    local env = {
        v   = self.PROTOCOL_VERSION,
        id  = newId(),
        av  = GuildOS.VERSION,
        dom = domain,
        act = action,
        ts  = (GetTime and GetTime()) or 0,
        rev = opts.rev,
        pv  = opts.pv or 1,
        src = opts.src or "local",
        data = data,
    }
    if opts.requireAck and opts.target then
        env.ack = true
    end

    local officersOnly = self.OFFICER_CHANNEL_DOMAINS[domain]
    if officersOnly then
        -- No channel, or a rank that may not speak there (told once a session, shared with the notes, #430).
        local chan = GuildOS.CommSystem and GuildOS.CommSystem:OfficerChannel()
        if opts.target or not chan then return nil end
    end

    -- D1: inside CommSystem:PublishOfficerConfig (`self._configScope`), each payload sent is remembered for the
    -- session; on its regular tick (`skip`) one already sent unchanged, stamp included, does not go again.
    local scope, sig = self._configScope, nil
    if scope and not opts.target then
        local okSig, s = pcall(function() return LibSerialize:Serialize({ domain, action, opts.rev or false, data }) end)
        if okSig then
            sig = s
            if scope.skip and scope.sent[sig] then
                if GuildOS.Perf and GuildOS.Perf.Count then GuildOS.Perf:Count("officer config unchanged") end
                return nil
            end
            -- The rest of the way in the paced queue (#764): a guild of 20 cores has some 40 of these, and all of
            -- them serialized and compressed in one frame held it for 25 to 30 ms.
            self._configScope = nil
            local queued = C_Timer and C_Timer.After and self:PublishPaced(domain, action, data, opts)
            self._configScope = scope
            if queued then
                scope.sent[sig] = true
                return true
            end
        end
    end

    -- Serialized in this frame when it fits in its share of work, else over the next frames (CommSystem:SerializeFor,
    -- the 2.9.16 login spike: a points snapshot was serialized and compressed in one frame); the same string.
    local CS = GuildOS.CommSystem
    local done, serialized = true
    if CS and CS.SerializeFor then
        local ok, d, r = pcall(CS.SerializeFor, CS, env)
        if not ok then return nil end
        done, serialized = d, r
    else
        local ok, r = pcall(function() return LibSerialize:Serialize(env) end)
        if not ok then return nil end
        serialized = r
    end
    if done and type(serialized) ~= "string" then return nil end
    if not CS then return nil end
    if sig then scope.sent[sig] = true end

    if not done then
        local function onReady(str)
            if env.ack then
                self.pendingAcks[env.id] = {
                    tries = 1, payload = str, target = opts.target,
                    priority = opts.priority, dom = domain, act = action,
                }
                local id = env.id
                GuildOS.Compat.After(10, function() self:RetryAck(id) end)
            end
        end
        local kind = self.ENVELOPE_MSGTYPE .. " " .. tostring(domain)
        if officersOnly then
            local chan = CS:OfficerChannel()
            if not chan then return nil end
            CS:SendSerializing(self.ENVELOPE_MSGTYPE, serialized, nil, opts.priority, kind, chan, onReady)
        else
            CS:SendSerializing(self.ENVELOPE_MSGTYPE, serialized, opts.target, opts.priority, kind, nil, onReady)
        end
        return env.id
    end

    if officersOnly then
        GuildOS.CommSystem:SendToOfficers(self.ENVELOPE_MSGTYPE, serialized, opts.priority,
            self.ENVELOPE_MSGTYPE .. " " .. tostring(domain))
        return env.id
    end

    GuildOS.CommSystem:SendMessage(self.ENVELOPE_MSGTYPE, serialized, opts.target, opts.priority,
        self.ENVELOPE_MSGTYPE .. " " .. tostring(domain))   -- /gos perf counts it by domain (issue #324)

    if env.ack then
        self.pendingAcks[env.id] = {
            tries = 1, payload = serialized, target = opts.target,
            priority = opts.priority, dom = domain, act = action,
        }
        local id = env.id
        GuildOS.Compat.After(10, function() self:RetryAck(id) end)
    end
    return env.id
end

----------------------------------------------------------------------
-- Publish, paced (2.9.5): the envelope waits its turn in one queue and the queue sends one every PACE seconds, the
-- first at once. For the officers' backfills and a roster diff's records: dozens of envelopes, each serialized and
-- compressed, all in one frame were a 25 to 240 ms stutter at login. Same arguments as Publish; the envelope is
-- the same and goes to the same channel. Without a timer (off the game) it is sent at once.
----------------------------------------------------------------------
SyncService.PACE = 0.15
SyncService.PACED_MAX = 400   -- envelopes waiting at most: past it PublishPaced refuses (never drops one queued)

-- `onSent(id)`, when given, is called once the envelope was handed to Publish: with its messageId, or nil when it
-- could not be sent. Returns true when queued (or, without a timer, sent), false when the queue is full: the caller
-- keeps what it wanted sent and tries again later.
function SyncService:PublishPaced(domain, action, data, opts, onSent)
    if not (C_Timer and C_Timer.After) then
        local id = self:Publish(domain, action, data, opts)
        if onSent then GuildOS:SafeCall(onSent, id) end
        return id ~= nil
    end
    local q = self._paced
    if not q then
        q = { head = 1, tail = 0 }
        self._paced = q
    end
    if q.tail - q.head + 1 >= self.PACED_MAX then return false end
    q.tail = q.tail + 1
    q[q.tail] = { domain, action, data, opts, onSent }
    if not q.running then
        q.running = true
        self:_PacedStep()
    end
    return true
end

function SyncService:_PacedStep()
    local q = self._paced
    local item = q and q[q.head]
    if not item then
        if q then q.running, q.head, q.tail = false, 1, 0 end
        return
    end
    q[q.head] = nil
    q.head = q.head + 1
    local ok, id = GuildOS:SafeCall(self.Publish, self, item[1], item[2], item[3], item[4])
    if item[5] then GuildOS:SafeCall(item[5], ok and id or nil) end
    -- The next one PACE seconds on, even when none waits yet: one queued meanwhile waits its turn too.
    GuildOS.Compat.After(self.PACE, function() self:_PacedStep() end)
end

-- How many envelopes wait in the paced queue (tests, /gos perf).
function SyncService:PacedPending()
    local q = self._paced
    return q and (q.tail - q.head + 1) or 0
end

----------------------------------------------------------------------
-- ACK retry: resend the IDENTICAL envelope (same id) so a receiver that
-- already applied it dedups it (no double-apply) but one that missed it
-- gets a second chance. Gives up after one retry.
----------------------------------------------------------------------
function SyncService:RetryAck(id)
    local p = self.pendingAcks[id]
    if not p then return end   -- already acked
    if p.tries >= 2 then
        self.pendingAcks[id] = nil
        GuildOS.Logger.Warn(string.format("Sync: no ACK for %s/%s", tostring(p.dom), tostring(p.act)))
        return
    end
    p.tries = p.tries + 1
    GuildOS.CommSystem:SendMessage(self.ENVELOPE_MSGTYPE, p.payload, p.target, p.priority)
    GuildOS.Compat.After(10, function() self:RetryAck(id) end)
end

local function sendAck(refId, target)
    SyncService:Publish("ack", "ok", { ref = refId }, { target = target })
end

----------------------------------------------------------------------
-- Entry point called by CommSystem when an "SV" wire message arrives.
-- `raw` is the serialized v2 envelope (already de-chunked/decompressed).
----------------------------------------------------------------------
-- "SV <domain>", /gos perf's name for an envelope's domain, made once per domain (issue #499: joined per message).
local kindLabels, nKindLabels = {}, 0
local function kindLabel(self, dom)
    local l = kindLabels[dom]
    if l then return l end
    l = self.ENVELOPE_MSGTYPE .. " " .. tostring(dom)
    -- Any value a peer put there: only short strings are kept, and past 128 the cache starts again.
    if type(dom) == "string" and #dom <= 32 then
        if nKindLabels >= 128 then kindLabels, nKindLabels = {}, 0 end
        kindLabels[dom], nKindLabels = l, nKindLabels + 1
    end
    return l
end

function SyncService:OnEnvelope(sender, raw, channel)
    local ok, env = LibSerialize:Deserialize(raw)
    if not ok or type(env) ~= "table" then return end
    if GuildOS.State.comm then GuildOS.State.comm.recvKind = kindLabel(self, env.dom) end

    -- ACK frames clear a pending entry and never dispatch.
    if env.dom == "ack" then
        local ref = env.data and env.data.ref
        if ref then self.pendingAcks[ref] = nil end
        return
    end

    -- A copy already taken, with no ACK asked, ends here either way: before Validate, whose officer check is
    -- the costly part (issue #473). It is only marked seen once it passed (IsDuplicate below).
    if env.id ~= nil and self.seenIds[env.id] and not env.ack then return end

    if not self:Validate(env, sender, channel) then return end

    -- Duplicate: drop, but honour a re-ack request so a lost ACK recovers.
    if env.id and self:IsDuplicate(env.id) then
        if env.ack then sendAck(env.id, sender) end
        return
    end

    local handler = self.handlers[env.dom]
    if handler then
        local q = self:_InboundQueue(env.dom)
        if q then
            local keyed = self.COALESCE_ACTS[env.dom]
            q:Push(handler, env, sender, nil, (keyed and keyed[env.act]) and sender or nil)
        else
            GuildOS:SafeCall(handler, env, sender)
        end
    end

    if env.ack then sendAck(env.id, sender) end
end

-- Domains whose handling waits out of the receive frame and out of combat (issue #501, the guild bank's way of
-- #499): the professions (65 a minute measured, a list's recipes checked and hashed) and the audit trail (140 a
-- minute). Their envelope is still read, checked and deduplicated, and acknowledged, in the frame it comes; only
-- the handler waits (GuildOS.WorkQueue). Nothing they do is urgent.
SyncService.DEFERRED_DOMAINS = { prof = true, audit = true }
-- Acts whose newer envelope from the same sender replaces one still waiting: a profession summary holds all an
-- older one did.
SyncService.COALESCE_ACTS = { prof = { sum = true } }

-- The queue a deferred domain's handling waits in (made on first use), or nil when the domain runs at once.
function SyncService:_InboundQueue(dom)
    if not self.DEFERRED_DOMAINS[dom] or not GuildOS.NewWorkQueue then return nil end
    self._inbound = self._inbound or {}
    local q = self._inbound[dom]
    if not q then
        q = GuildOS:NewWorkQueue(kindLabel(self, dom))
        self._inbound[dom] = q
    end
    return q
end

-- How many handlings wait, all deferred domains together (tests, /gos debug perf).
function SyncService:InboundPending()
    local n = 0
    for _, q in pairs(self._inbound or {}) do n = n + q:Pending() end
    return n
end

-- Every handling waiting, now (tests; a reader that needs the result).
function SyncService:DrainInbound()
    for _, q in pairs(self._inbound or {}) do q:Drain() end
end

----------------------------------------------------------------------
-- Validation: structure, protocol ceiling, and officer-domain writes.
----------------------------------------------------------------------
-- An officer write counts only over GUILD: IsOfficerByName drops the realm, so a namesake on
-- another realm could otherwise whisper as the officer (issue #81, as #78 for the rest).
function SyncService:Validate(env, sender, channel)
    if type(env) ~= "table" then return false end
    if not env.v or not env.id or not env.dom or not env.act then return false end
    if env.v > self.PROTOCOL_VERSION then return false end   -- newer protocol than we speak
    if self.GUILD_ONLY_DOMAINS[env.dom] and channel ~= "GUILD" then return false end
    if self.OFFICER_DOMAINS[env.dom] then
        if channel ~= (self.OFFICER_CHANNEL_DOMAINS[env.dom] and "OFFICER" or "GUILD") then return false end
        local member = self.MEMBER_ACTIONS[env.dom]
        local ranked = self.RANKED_ACTIONS[env.dom]
        if not (member and member[env.act]) and not GuildOS:IsOfficerByName(sender)
            and not (ranked and ranked[env.act] and GuildOS:MayCreateEventsByName(sender)) then
            return false
        end
    end
    return true
end

----------------------------------------------------------------------
-- Dedup: circular set of the last ~500 messageIds.
----------------------------------------------------------------------
function SyncService:IsDuplicate(id)
    if self.seenIds[id] then return true end
    self.seenIds[id] = true
    self.seenCount = self.seenCount + 1
    if self.seenCount > 500 then
        wipe(self.seenIds)
        self.seenCount = 0
    end
    return false
end

----------------------------------------------------------------------
-- Revision helpers (highest revision wins per entity, per domain).
----------------------------------------------------------------------
function SyncService:GetRevision(domain, key)
    local rev = GuildOS.db.sync and GuildOS.db.sync.rev and GuildOS.db.sync.rev[domain]
    return (rev and rev[key]) or 0
end

-- True if an incoming revision should be applied. Unversioned (nil) always applies.
function SyncService:ShouldApply(domain, key, rev)
    if not rev then return true end
    return rev > self:GetRevision(domain, key)
end

-- Record a revision we have applied (only ever increases).
function SyncService:SetRevision(domain, key, rev)
    if not rev then return end
    GuildOS.db.sync = GuildOS.db.sync or {}
    GuildOS.db.sync.rev = GuildOS.db.sync.rev or {}
    GuildOS.db.sync.rev[domain] = GuildOS.db.sync.rev[domain] or {}
    local cur = GuildOS.db.sync.rev[domain][key] or 0
    if rev > cur then GuildOS.db.sync.rev[domain][key] = rev end
end

-- Allocate the next revision for an entity we are about to write+publish.
function SyncService:NextRevision(domain, key)
    GuildOS.db.sync = GuildOS.db.sync or {}
    GuildOS.db.sync.rev = GuildOS.db.sync.rev or {}
    GuildOS.db.sync.rev[domain] = GuildOS.db.sync.rev[domain] or {}
    local nxt = (GuildOS.db.sync.rev[domain][key] or 0) + 1
    GuildOS.db.sync.rev[domain][key] = nxt
    return nxt
end
