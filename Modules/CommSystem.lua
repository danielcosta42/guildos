----------------------------------------------------------------------
-- Guild OS - Communication System
-- Handles addon-to-addon communication for syncing member data
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local C_Timer = GuildOS.Timer or C_Timer   -- timed by /gos debug spikes (Core/Core.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local CommSystem = {}
GuildOS.CommSystem = CommSystem
local L = GuildOS.L

local LibSerialize = LibStub("GuildOS-LibSerialize")
local LibDeflate = LibStub("GuildOS-LibDeflate")

-- Message types
CommSystem.MSG_TYPES = {
    BROADCAST = "BC",    -- Full data broadcast
    REQUEST   = "RQ",    -- Request data from someone
    RESPONSE  = "RS",    -- Response to a request
    PING      = "PI",    -- Presence ping
    PONG      = "PO",    -- Presence response
    VERSION   = "VR",    -- Version check
    ALT_LINK  = "AL",    -- Alt/main link table, for clients before #424; received only as a merge (AltSync)
    SELF_ALT  = "SA",    -- member self-claim of own alts (officers replay via LinkAlt)
    RAID_DATA = "RD",    -- Raid attendance + session sync (officer only)
    RAID_DELETE = "RX",  -- Delete a raid session (officer only; sender verified)
    NOTES_ALL = "OA",    -- Bulk officer notes sync (officer only)
    WELCOME_INTENT = "WI",-- Officer declares intent to welcome a member (race coordination)
    WELCOME_CLAIM = "WC",-- Welcome message sent (suppresses remaining timers)
    WELCOME_SENT = "WS", -- the welcome went out in /g (any guildmate; closes the others' popups). Older clients ignore it.
    SYNC_V2   = "SV",    -- SyncService v2 versioned envelope (points/events/bank/polls)
    RECRUIT_INFO = "RI", -- Recruitment status broadcast (officer → all members)
    LFG       = "LG",    -- member self-declared LFG availability (sender bound)
    -- NOT "LP": that code is the wishlist's loot prio, matched by its literal further down.
    LFG_GROUP = "GF",    -- a group being formed (sender bound; GUILD only; issue #341)
    LFG_JOIN  = "GJ",    -- a request for a spot and its answer (WHISPER only; issue #341)
    RECRUIT_STATS = "RE",-- self-reported recruitment engagement (sender bound; officers aggregate).
                         -- NOT "RS": that code is already RESPONSE above; "RE" is the free code.
    MAP_POS   = "MP",    -- live guild-map position (sender bound; GUILD only; specs/salao/mapa.md)
    MAP_WATCH = "MW",    -- "I have the guild map open on this map" (sender bound; GUILD only)
}

-- Throttle settings
CommSystem.THROTTLE_INTERVAL = 5  -- seconds between broadcasts
CommSystem.lastBroadcast = 0

-- The alt links' old "AL" table (issue #424): sent only while a client before #424 was heard within
-- LEGACY_WINDOW (its broadcast's version at or below LEGACY_ALT_MAX, or an "AL" without the mark).
CommSystem.LEGACY_ALT_MAX = "1.38.0"   -- 1.38.0 shipped before #424
CommSystem.LEGACY_WINDOW = 1800
local ALT_LINK_MARK = { v = 2 }
-- The officers' safe list and nicknames (issue #429) on a sync request's answer at most once per 10 minutes.
CommSystem.MARKS_BACKFILL_GAP = 600

-- /gos perf's row names, made once per kind (issue #499: a string joined for every message, 900 a minute, on the
-- path where GuildOS's garbage was measured at 640 KB/s).
-- A peer chooses the type it sends: past LABELS_MAX names a cache starts again.
local inLabels, outLabels, nLabels, LABELS_MAX = {}, {}, 0, 256
local function label(cache, prefix, kind)
    local l = cache[kind]
    if l then return l end
    l = prefix .. tostring(kind)
    if kind ~= nil then
        if nLabels >= LABELS_MAX then inLabels, outLabels, nLabels = {}, {}, 0; return l end
        cache[kind], nLabels = l, nLabels + 1
    end
    return l
end
local function inLabel(kind) return label(inLabels, "guild sync in ", kind) end
local function outLabel(kind) return label(outLabels, "guild sync out ", kind) end
CommSystem._InLabel, CommSystem._OutLabel = inLabel, outLabel

-- Whether a sender is this client's own character, worked out once per sender and character (on WoW: Forever,
-- SenderName cuts, strips and lowers strings: every message did it). Reset when the character's name or key changes.
local selfSenders, selfSendersName, selfSendersKey, nSelfSenders = {}, nil, nil, 0
local function isOwnSender(sender)
    local myName = GuildOS.Compat.PlayerName()
    local myKey = GuildOS:GetPlayerKey(myName)   -- the realm it carries can come late (a key without one at first)
    if myName ~= selfSendersName or myKey ~= selfSendersKey or nSelfSenders >= 4096 then
        selfSenders, selfSendersName, selfSendersKey, nSelfSenders = {}, myName, myKey, 0
    end
    local mine = selfSenders[sender]
    if mine == nil then
        -- WoW: Forever writes a surname with a hyphen ("Ana-Costa") where PlayerName says "Ana Costa" (#448).
        mine = sender == myName or sender == myKey
            or (GuildOS.SenderName and GuildOS:SenderName(sender) == myName) or false
        selfSenders[sender], nSelfSenders = mine, nSelfSenders + 1
    end
    return mine
end

-- The chunks of a long message joined into this one buffer, emptied after (a new table a message before).
local chunkParts = {}

function CommSystem:Initialize()
    -- Addon messages on Guild OS's prefix.
    local frame = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(frame, "CHAT_MSG_ADDON")
    frame:SetScript("OnEvent", function(_, _, prefix, msg, channel, sender)
        if prefix == GuildOS.PREFIX and CommSystem:IsOn() then
            -- Timed by the type it carried (issue #324); a chunk still waiting for the rest says "chunk".
            local st, t = GuildOS.State.comm, GuildOS.Perf:Start()
            st.recvKind = nil
            CommSystem:OnMessageReceived(msg, channel, sender)
            GuildOS.Perf:Stop(inLabel(st.recvKind or "chunk"), t, #msg)
        end
    end)

    -- Periodic sync timer (every 5 minutes): PUSH our own data.
    GuildOS.Compat.NewTicker(300, function()
        if IsInGuild() then
            CommSystem:BroadcastMyData(false, true)   -- only when it changed (audit D1)
            if GuildOS:IsOfficer() then
                if GuildOS.TrialTracker then
                    C_Timer.After(5, function()
                        GuildOS.TrialTracker:BroadcastTrials()
                    end)
                end
                if GuildOS.RaidTracker then
                    C_Timer.After(10, function()
                        GuildOS.RaidTracker:BroadcastRaidData(true)   -- only when it changed
                    end)
                end
                -- Keep members' copy of the recruitment ad fresh while enabled.
                if GuildOS.Recruitment and GuildOS.db.recruitment and GuildOS.db.recruitment.enabled then
                    C_Timer.After(13, function()
                        GuildOS.Recruitment:BroadcastStatus(true)
                    end)
                end
                -- And the guild's officer threshold, for a client that missed the change (issue #81),
                -- and on retail its loot system (issue #185).
                C_Timer.After(15, function() CommSystem:PublishOfficerConfig(true) end)   -- what changed (D1)
            end
        end
    end)

    -- No periodic REQUEST (audit D1, #285): with a few clients online it made everybody re-send everything
    -- every ~2 minutes. A member logging in asks (below) and everybody answers; /gos sync asks again.

    -- Reliable startup sync (first-open PUSH). Initialize() only runs AFTER the
    -- guild DB is resolved (via InitModules), so this fires even on a COLD login
    -- where OnEnterWorld bailed out before self.db existed. This is what makes a
    -- freshly-installed member's data reach the guild promptly instead of waiting
    -- up to 5 minutes for the first periodic tick.
    -- The login's one collection is GuildOS:OnEnterWorld's at 3 s (audit D9): the broadcast collects again
    -- only when nothing was collected within DataCollector.FRESH.
    C_Timer.After(5, function()
        if IsInGuild() then CommSystem:BroadcastMyData() end
    end)

    -- First-open PULL: a small staggered burst (not a single shot) so a newly
    -- installed member reliably pulls existing members' data even if the first
    -- request is dropped or peers are still loading when it goes out.
    for _, delay in ipairs({ 8, 25, 60 }) do
        C_Timer.After(delay, function()
            if IsInGuild() then CommSystem:RequestAllData() end
        end)
    end
end

-- Whether the guild sync runs: the Settings' "Comm System" switch (audit D5). Off, this client neither
-- sends nor receives on the sync prefix, and says "sync off" when asked to sync.
function CommSystem:IsOn()
    return GuildOS:IsFeatureEnabled("commSystem")
end

-- Chunking settings
CommSystem.CHUNK_SIZE = 230  -- Leave room for chunk header + "M:xxxx:nn:nn:"
CommSystem.pendingMessages = {}  -- [sender] = { chunks = {}, total = 0, received = 0, last = GetTime() }
-- Seconds a half-received message waits for its next chunk. A whisper's chunks come at the sender's
-- WhisperQueue pace (issue #393): one every 4 s, up to 64 s while the server throttles, and a "high"
-- whisper may pass between two of them; so two of its slowest steps.
CommSystem.CHUNK_SECONDS = 30
CommSystem.WHISPER_CHUNK_SECONDS = 128
-- Most chunks one message may claim (~14 KB on the wire; the largest seen are ~40). A header past it, an index
-- outside 1..total or a total other than the first chunk's is dropped and counted: a sender can't make this
-- client hold or walk a table of any size it names.
CommSystem.MAX_CHUNKS = 64

----------------------------------------------------------------------
-- Member-data counters (issue #312). Every drop on the way from a guildmate's broadcast to
-- db.members was silent, so "sync does nothing" could not be told apart from "nobody sent".
-- Per sender, this session only: what arrived, what was stored, what was dropped and why.
-- A message lost before its type is known (it would not decode, decompress or reassemble)
-- counts as dropped too, whatever it carried, so the Audit line says "messages", not member data.
----------------------------------------------------------------------
CommSystem.MAX_STAT_SENDERS = 200   -- a busy guild's worth; past it only the totals grow
CommSystem.syncStats = { senders = {}, nSenders = 0, received = 0, stored = 0, dropped = 0, reasons = {} }

function CommSystem:_CountPayload(sender, outcome, reason)
    local st = self.syncStats
    local s = st.senders[sender or "?"]
    if not s and st.nSenders < self.MAX_STAT_SENDERS then
        s = { received = 0, stored = 0, dropped = 0, reasons = {} }
        st.senders[sender or "?"] = s
        st.nSenders = st.nSenders + 1
    end
    st.received = st.received + 1
    if s then s.received = s.received + 1 end
    if outcome == "stored" then
        st.stored = st.stored + 1
        if s then s.stored = s.stored + 1 end
        -- The sync the player asked for counts members, not messages.
        if self._syncWindow and sender then self._syncWindow[sender] = true end
    else
        reason = reason or "rejected"
        st.dropped = st.dropped + 1
        st.reasons[reason] = (st.reasons[reason] or 0) + 1
        if s then
            s.dropped = s.dropped + 1
            s.reasons[reason] = (s.reasons[reason] or 0) + 1
        end
    end
end

-- The session's counters: totals, the reason most drops had (or nil), and the per-sender table.
function CommSystem:SyncCounters()
    local st = self.syncStats
    local top, topN = nil, 0
    for r, n in pairs(st.reasons) do
        if n > topN or (n == topN and top and r < top) then top, topN = r, n end
    end
    return { received = st.received, stored = st.stored, dropped = st.dropped,
             topReason = top, topCount = topN, senders = st.senders }
end

-- How a drop reason reads to the player (Audit > Sync).
CommSystem.DROP_REASON_TEXT = {
    decode = L["could not decode"], decompress = L["could not decompress"], chunks = L["chunks lost"],
    rejected = L["missing name or class"], stale = L["older than stored"],
}

----------------------------------------------------------------------
-- Send a message to guild (with chunking for large payloads)
----------------------------------------------------------------------
-- `kind`, optional, names it in /gos perf (SyncService passes its domain); else the type does.
-- `channel`, optional: "OFFICER" for what only officers may receive (SendToOfficers); GUILD otherwise.
----------------------------------------------------------------------
-- Big payloads compressed over frames (the 2.9.16 login spike). A points probe or snapshot at login (40 to 90 KB),
-- the calendar's publish, an answer to a sync request: each was compressed in the frame that sent it, in Lua, and
-- the compression is most of a send's cost. A payload past ASYNC_BYTES, and every message sent while one waits (the
-- order they go out in is kept), joins the outbound queue: it is compressed UNITS KiB a frame (LibDeflate._pace,
-- called after every KiB matched) and sent as before once done. Counted in work units, the same on every machine:
-- `outStats` (the most KiB compressed in one frame, the largest payload compressed at once). Without a timer (off the
-- game) a message is compressed and sent at once. CommSystem:FlushOutbound sends what waits, now.
----------------------------------------------------------------------
CommSystem.ASYNC_BYTES = 4096
CommSystem.UNITS = 4
local outQ = { head = 1, tail = 0, armed = false }
CommSystem.outStats = { maxUnits = 0, maxSync = 0, maxStep = 0, frameAt = nil, frameUnits = 0, queued = 0 }

-- Units of compression work in the current frame (GetTime is the frame's), for outStats.
local function countUnits(n)
    local st, now = CommSystem.outStats, GetTime and GetTime() or 0
    if st.frameAt ~= now then st.frameAt, st.frameUnits = now, 0 end
    st.frameUnits = st.frameUnits + n
    if st.frameUnits > st.maxUnits then st.maxUnits = st.frameUnits end
end

-- Serializing a big envelope over frames too (SyncService:Publish): SER_ITEMS values serialized are one unit.
-- LibSerialize's own asynchronous mode, the same string as its Serialize; errors on what it cannot serialize as the
-- synchronous one does.
CommSystem.SER_ITEMS = 512
local serBudget = 0
local function serYield(t)
    t._gosN = (t._gosN or 0) + 1
    if t._gosN < CommSystem.SER_ITEMS then return false end
    t._gosN = 0
    countUnits(1)
    serBudget = serBudget - 1
    return serBudget <= 0
end
-- `value` serialized: true and the string when it fit in UNITS units (most envelopes do), else false and
-- a handler (LibSerialize's) that SendSerializing carries on over the next frames. Off the game, always done.
function CommSystem:SerializeFor(value, stable)
    local LS = LibSerialize
    if not LS.SerializeAsyncEx then   -- a LibSerialize from before its async mode
        return true, stable and LS.SerializeEx and LS:SerializeEx({ stable = true }, value) or LS:Serialize(value)
    end
    local handler = LS:SerializeAsyncEx({ errorOnUnserializableType = true, yieldCheck = serYield, stable = stable }, value)
    local timers = GuildOS.Compat and GuildOS.Compat.After and C_Timer
    serBudget = timers and self.UNITS or math.huge
    local done, result = handler()
    while not done and not timers do done, result = handler() end
    if done then return true, result end
    return false, handler
end

-- `value` serialized over as many frames as it takes, then onDone(string); at once when it fits in one, or off the game
-- (#764). `stable`: the same data is the same string whatever order its tables were filled in. An error on the way
-- (a table that changed under it) serializes it again in one go. Returns a job; job.dropped = true calls it off.
function CommSystem:SerializeOver(value, stable, onDone)
    local job = {}
    local function whole()
        local LS = LibSerialize
        onDone(stable and LS.SerializeEx and LS:SerializeEx({ stable = true }, value) or LS:Serialize(value))
    end
    local ok, done, r = pcall(self.SerializeFor, self, value, stable)
    if not ok then whole(); return job end
    if done then onDone(r); return job end
    local handler = r
    local function step()
        if job.dropped then return end
        serBudget = CommSystem.UNITS
        local okS, doneS, str = pcall(handler)
        if not okS then return whole() end
        if doneS then return onDone(str) end
        GuildOS.Compat.After(0, step)
    end
    GuildOS.Compat.After(0, step)
    return job
end

-- One frame of the queue: compress what fits in UNITS, send what is done, come back next frame for the rest.
local pumpStep
local paceLeft = 0
local function pace()
    countUnits(1)
    paceLeft = paceLeft - 1
    if paceLeft <= 0 then coroutine.yield() end
end
-- One item's work in this frame, within paceLeft: its serialization, then its compression, then its sending. True
-- when the item is finished (sent, or dropped on an error).
local function workOn(item)
    if item.ser then
        serBudget = paceLeft
        local ok, done, result = pcall(item.ser)
        paceLeft = serBudget
        if not ok then GuildOS:RecordError(done); return true end
        if not done then return false end
        item.ser, item.payload = nil, item.msgType .. ":" .. result
        if item.onReady then GuildOS:SafeCall(item.onReady, result) end
        if paceLeft <= 0 then return false end
    end
    if not item.co then
        item.co = coroutine.create(function() return LibDeflate:CompressDeflate(item.payload) end)
    end
    LibDeflate._pace = pace
    local ok, compressed = coroutine.resume(item.co)
    LibDeflate._pace = nil
    if ok and coroutine.status(item.co) ~= "dead" then return false end
    if ok and compressed then
        GuildOS:SafeCall(CommSystem._Deliver, CommSystem, compressed, item.target, item.priority, item.kind,
            item.channel, item.msgType)
    elseif not ok then
        GuildOS:RecordError(compressed)
    end
    return true
end

pumpStep = function()
    outQ.armed = false
    paceLeft = CommSystem.UNITS
    while outQ.head <= outQ.tail and paceLeft > 0 do
        if workOn(outQ[outQ.head]) then outQ[outQ.head], outQ.head = nil, outQ.head + 1 end
    end
    local used = CommSystem.UNITS - paceLeft
    if used > CommSystem.outStats.maxStep then CommSystem.outStats.maxStep = used end
    if outQ.head > outQ.tail then
        outQ.head, outQ.tail = 1, 0
    elseif not outQ.armed then
        outQ.armed = true
        GuildOS.Compat.After(0, pumpStep)
    end
end

-- Everything still waiting, compressed and sent now (the tests; nothing in the game needs it).
function CommSystem:FlushOutbound()
    while outQ.head <= outQ.tail do
        local item = outQ[outQ.head]
        outQ[outQ.head], outQ.head = nil, outQ.head + 1
        paceLeft = math.huge
        while not workOn(item) do paceLeft = math.huge end
    end
    outQ.head, outQ.tail, outQ.armed = 1, 0, false
end
function CommSystem:OutboundWaiting() return outQ.tail - outQ.head + 1 end

-- An envelope still being serialized (SerializeFor gave a handler): queued as SendMessage would queue it, sent once
-- serialized and compressed. `onReady(serialized)` once its string is known (SyncService keeps it for a retry).
function CommSystem:SendSerializing(msgType, handler, target, priority, kind, channel, onReady)
    if not self:IsOn() then return end
    if self.OFFICER_TYPES[msgType] and (target or channel ~= "OFFICER") then return end
    outQ.tail = outQ.tail + 1
    outQ[outQ.tail] = { ser = handler, target = target, priority = priority, kind = kind, channel = channel,
        msgType = msgType, onReady = onReady }
    self.outStats.queued = self.outStats.queued + 1
    if not outQ.armed then
        outQ.armed = true
        GuildOS.Compat.After(0, pumpStep)
    end
end

function CommSystem:SendMessage(msgType, data, target, priority, kind, channel)
    -- Comm System off: nothing goes out either, as nothing comes in (audit D5).
    if not self:IsOn() then return end
    -- The officers' notes never leave by GUILD or a whisper, whoever calls (#430): SendToOfficers sends them.
    if self.OFFICER_TYPES[msgType] and (target or channel ~= "OFFICER") then return end
    local payload = msgType .. ":" .. (data or "")

    -- Big, or behind one that is: compressed over frames, in the order sent.
    local after = GuildOS.Compat and GuildOS.Compat.After
    if after and C_Timer.After and (#payload > self.ASYNC_BYTES or outQ.head <= outQ.tail) then
        outQ.tail = outQ.tail + 1
        outQ[outQ.tail] = { payload = payload, target = target, priority = priority, kind = kind, channel = channel,
            msgType = msgType }
        self.outStats.queued = self.outStats.queued + 1
        if not outQ.armed then
            outQ.armed = true
            after(0, pumpStep)
        end
        return
    end

    -- Compress
    local t = GuildOS.Perf:Start()
    countUnits(math.ceil(#payload / 1024))
    if #payload > self.outStats.maxSync then self.outStats.maxSync = #payload end
    local compressed = LibDeflate:CompressDeflate(payload)
    GuildOS.Perf:Stop(outLabel(kind or msgType), t, #compressed)
    self:_Deliver(compressed, target, priority, kind, channel, msgType)
end

-- A compressed payload out: encoded, then in one message or in chunks.
function CommSystem:_Deliver(compressed, target, priority, kind, channel, msgType)   -- luacheck: ignore kind msgType
    local encoded = LibDeflate:EncodeForWoWAddonChannel(compressed)

    local len = #encoded
    if len <= 250 then
        -- Single message, no chunking needed (prefix with "S:").
        -- Cap at 250 so "S:" + payload stays safely under the 255-byte addon-message limit.
        local msg = "S:" .. encoded
        self:SendRaw(msg, target, priority, channel)
    else
        -- Multi-chunk: prefix each with "M:msgId:chunkIndex:totalChunks:"
        local msgId = string.format("%X", math.random(0, 0xFFFF))
        local totalChunks = math.ceil(len / self.CHUNK_SIZE)
        local msgs = {}
        for i = 1, totalChunks do
            local startPos = (i - 1) * self.CHUNK_SIZE + 1
            local endPos = math.min(i * self.CHUNK_SIZE, len)
            local header = string.format("M:%s:%d:%d:", msgId, i, totalChunks)
            msgs[i] = header .. encoded:sub(startPos, endPos)
        end
        -- A whisper on WoW: Forever waits in the WhisperQueue, which paces it: the chunks go in as one
        -- message, all or none, since a message missing one is lost whole (issue #393).
        local queue = GuildOS.WhisperQueue
        if target and queue and queue.Active() then
            self:SendRawGroup(msgs, target, priority)
            return
        end
        for i, msg in ipairs(msgs) do
            C_Timer.After((i - 1) * 0.1, function()
                self:SendRaw(msg, target, priority, channel)
            end)
        end
    end
end

-- The chunks of one whisper, into the WhisperQueue together. Never "low", as SendRaw.
function CommSystem:SendRawGroup(msgs, target, priority)
    return GuildOS.WhisperQueue:PushAddonGroup(GuildOS.PREFIX, msgs, target,
        priority == "ALERT" and "high" or "normal", function(msg) self:_Whisper(msg, target) end)
end

-- One addon whisper on the sync prefix.
function CommSystem:_Whisper(msg, target)
    GuildOS:NoteWhisper(target) -- a guildmate gone since they asked answers "No player named" (issue #326)
    GuildOS.Compat.SendAddonMessage(GuildOS.PREFIX, msg, "WHISPER", target, "NORMAL")
end

function CommSystem:SendRaw(msg, target, priority, channel)
    if target then
        local function send() self:_Whisper(msg, target) end
        -- WoW: Forever throttles a client that whispers too fast (issue #393): every whisper waits its turn.
        -- Never "low": a chunk the queue let go stale would cost the whole message.
        local queue = GuildOS.WhisperQueue
        if queue then
            queue:PushAddon(GuildOS.PREFIX, msg, target, priority == "ALERT" and "high" or "normal", send)
        else
            send()
        end
    else
        GuildOS.Compat.SendAddonMessage(GuildOS.PREFIX, msg, channel or "GUILD", nil, priority or "BULK")
    end
end

-- Message types that travel only over the OFFICER addon channel, as SyncService.OFFICER_CHANNEL_DOMAINS for
-- envelopes (issue #430): the officers' dated notes and tags. Sent there only; received over OFFICER, except "ON"
-- over GUILD from an officer for the clients before #430 (OFFICER_TYPES_LEGACY_GUILD), never over a whisper.
CommSystem.OFFICER_TYPES = { ON = true, OA = true }
-- Transition only (#430, ADR-0045): an officer on a client before #430 still sends "ON" over GUILD; a new client
-- reads it, so a note written there is not lost. Remove in the next version. "OA" over GUILD is not read.
CommSystem.OFFICER_TYPES_LEGACY_GUILD = { ON = true }

-- The OFFICER addon channel (Compat.OfficerAddonChannel), or nil when what goes to officers stays on this client.
-- A rank that may not speak in officer chat is told so once a session, whatever wrote (#427, #430).
function CommSystem:OfficerChannel()
    local chan, why = GuildOS.Compat.OfficerAddonChannel()
    if why == "no-permission" and not CommSystem._warnedNoOfficerChat then
        CommSystem._warnedNoOfficerChat = true
        GuildOS:Print(GuildOS.L["Your rank cannot speak in officer chat: what you write for the officers stays on this client."])
    end
    return chan, why
end

-- Whether an OFFICER_TYPES message counts over `channel`: OFFICER; GUILD for the legacy "ON" only (#430). Pure.
function CommSystem:OfficerTypeChannelOk(msgType, channel)
    if channel == "OFFICER" then return true end
    return channel == "GUILD" and self.OFFICER_TYPES_LEGACY_GUILD[msgType] == true
end

-- To the officers only, over the game's OFFICER addon channel: a member's client never gets the bytes (issue #427).
-- False, and nothing sent, on a client without that channel (Compat.OfficerAddonChannel).
function CommSystem:SendToOfficers(msgType, data, priority, kind)
    local channel = self:OfficerChannel()
    if not channel then return false end
    self:SendMessage(msgType, data, nil, priority, kind, channel)
    return true
end

----------------------------------------------------------------------
-- Receive a message
----------------------------------------------------------------------
-- channel is the addon-message distribution ("GUILD", "WHISPER", "PARTY", ...)
-- from CHAT_MSG_ADDON. Threaded to the type dispatch so handlers can bind trust
-- to how a message arrived, not just to who claims to have authored the body.
-- For a reassembled multi-chunk message this is the channel of the arriving
-- chunk; every chunk of one message travels over the same distribution.
function CommSystem:OnMessageReceived(msg, channel, sender)
    -- Don't process our own messages
    if type(sender) ~= "string" or isOwnSender(sender) then return end

    local encoded
    local prefix = msg:sub(1, 2)

    if prefix == "S:" then
        -- Single (non-chunked) message
        encoded = msg:sub(3)
    elseif prefix == "M:" then
        -- Multi-chunk message: "M:msgId:chunkIndex:totalChunks:data"
        local msgId, idx, total, chunkData = msg:match("^M:(%x+):(%d+):(%d+):(.+)$")
        if not msgId then return end
        idx = tonumber(idx)
        total = tonumber(total)
        if total < 1 or total > self.MAX_CHUNKS or idx < 1 or idx > total then
            self:_CountPayload(sender, "dropped", "chunks")
            return
        end

        local key = sender .. ":" .. msgId
        local opened = self.pendingMessages[key]
        if opened and opened.total ~= total then
            -- Not a chunk of the message this id opened: dropped, and that message keeps waiting for its own.
            self:_CountPayload(sender, "dropped", "chunks")
            return
        end
        if not opened then
            local started = { chunks = {}, total = total, received = 0, last = GetTime() }
            self.pendingMessages[key] = started
            -- Timeout: given up once no chunk came for the window. Still waiting then, a chunk was
            -- lost: counted, not silent (issue #312). A finished message has left the table already.
            -- Each chunk renews it: a whisper's chunks leave the sender's WhisperQueue one every few
            -- seconds on WoW: Forever, more slowly when the server throttles (issue #393).
            local window = channel == "WHISPER" and self.WHISPER_CHUNK_SECONDS or self.CHUNK_SECONDS
            local function expire()
                if self.pendingMessages[key] ~= started then return end
                local left = started.last + window - GetTime()
                if left > 0 then C_Timer.After(left, expire); return end
                self.pendingMessages[key] = nil
                self:_CountPayload(sender, "dropped", "chunks")
            end
            C_Timer.After(window, expire)
        end

        local pending = self.pendingMessages[key]
        pending.last = GetTime()
        if not pending.chunks[idx] then
            pending.chunks[idx] = chunkData
            pending.received = pending.received + 1
        end

        if pending.received < pending.total then
            return  -- Still waiting for more chunks
        end

        -- All chunks received, reassemble
        local parts = chunkParts
        local n = pending.total
        for i = 1, n do
            parts[i] = pending.chunks[i] or ""
        end
        encoded = table.concat(parts, "", 1, n)
        for i = #parts, 1, -1 do parts[i] = nil end
        self.pendingMessages[key] = nil
    else
        -- Legacy (untagged) message — treat as single
        encoded = msg
    end

    -- Decode and decompress
    -- A message that fails here is lost with its type unknown: counted (issue #312).
    local decoded = LibDeflate:DecodeForWoWAddonChannel(encoded)
    if not decoded then self:_CountPayload(sender, "dropped", "decode"); return end

    local decompressed = LibDeflate:DecompressDeflate(decoded)
    if not decompressed then self:_CountPayload(sender, "dropped", "decompress"); return end

    -- Parse message type
    local msgType, data = decompressed:match("^(%w+):(.*)$")
    if not msgType then return end
    GuildOS.State.comm.recvKind = msgType   -- for /gos perf; SyncService narrows SV to its domain

    if msgType == CommSystem.MSG_TYPES.BROADCAST then
        self:QueueBroadcast(sender, data, channel)
    elseif msgType == CommSystem.MSG_TYPES.REQUEST then
        self:HandleRequest(sender, data)
    elseif msgType == CommSystem.MSG_TYPES.RESPONSE then
        self:HandleResponse(sender, data)
    elseif msgType == CommSystem.MSG_TYPES.PING then
        self:HandlePing(sender)
    elseif msgType == "WL" then
        if GuildOS.Wishlist then
            GuildOS.Wishlist:HandleWishlistBroadcast(sender, data, channel)
        end
    elseif msgType == "LP" then
        -- Officer-set priorities, stored by everyone: only an officer's, over GUILD, replace them.
        -- The channel matters as much as the name: IsOfficerByName drops the realm, so a
        -- namesake on another realm could whisper as the officer (issue #78).
        if GuildOS.Wishlist and channel == "GUILD" and GuildOS:IsOfficerByName(sender) then
            GuildOS.Wishlist:HandleLootPriosBroadcast(sender, data)
        end
    elseif msgType == "ON" then
        -- Only an officer writes officer notes, and only an officer keeps them (issue #78). Over OFFICER, or over
        -- GUILD from a client before #430 (OFFICER_TYPES_LEGACY_GUILD); never a whisper.
        if GuildOS.OfficerNotes and GuildOS:IsOfficer() and self:OfficerTypeChannelOk(msgType, channel)
            and GuildOS:IsOfficerByName(sender) then
            GuildOS.OfficerNotes:HandleIncoming(data)
        end
    elseif msgType == "RC" then
        if GuildOS.RecipeTracker then
            GuildOS.RecipeTracker:HandleIncoming(sender, data)
        end
    elseif msgType == "RA" then
        -- A guildmate asks for one of my recipe lists, whose hash they hold differently (audit D3).
        if GuildOS.RecipeTracker then
            GuildOS.RecipeTracker:OnAsk(sender, data)
        end
    elseif msgType == "TR" then
        if GuildOS.TrialTracker and GuildOS:IsOfficer() and channel == "GUILD" and GuildOS:IsOfficerByName(sender) then
            GuildOS.TrialTracker:HandleIncoming(data)
        end
    elseif msgType == "RR" then
        -- Raider roster: everyone stores it (members view); HandleIncoming
        -- trusts it only when the sender is a verified officer, and only over GUILD (issue #81).
        if GuildOS.RaiderRoster and channel == "GUILD" then
            GuildOS.RaiderRoster:HandleIncoming(sender, data)
        end
    elseif msgType == CommSystem.MSG_TYPES.ALT_LINK then
        -- The whole table, from an officer on a client before #424 (or this one's copy for them). Over GUILD
        -- only (issue #81). It used to replace this client's table and wiped everybody's links; now it is
        -- only merged in, never removing or changing a link, and an empty one is nothing (AltSync).
        -- A client since #424 adds a second value an old one never reads (ALT_LINK_MARK): its "AL" is for the old
        -- clients only, and is ignored here, so new clients never merge each other's views.
        if channel == "GUILD" and GuildOS:IsOfficerByName(sender) and GuildOS.AltSync then
            local ok, links, mark = LibSerialize:Deserialize(data)
            if ok and type(links) == "table" and not (type(mark) == "table" and mark.v == ALT_LINK_MARK.v) then
                self:_HeardLegacy()
                GuildOS.AltSync:OnLegacyList(links, sender)
            end
        end
    elseif msgType == CommSystem.MSG_TYPES.SELF_ALT then
        if GuildOS.AltAutoDetect then GuildOS.AltAutoDetect:HandleSelfClaim(sender, data) end
    elseif msgType == CommSystem.MSG_TYPES.LFG then
        if GuildOS.LFGBoard then GuildOS.LFGBoard:HandleEntry(sender, data, channel) end
    elseif msgType == CommSystem.MSG_TYPES.LFG_GROUP then
        if GuildOS.Groups then GuildOS.Groups:HandleGroup(sender, data, channel) end
    elseif msgType == CommSystem.MSG_TYPES.LFG_JOIN then
        if GuildOS.Groups then GuildOS.Groups:HandleJoin(sender, data, channel) end
    elseif msgType == CommSystem.MSG_TYPES.RAID_DATA then
        if GuildOS:IsOfficer() and channel == "GUILD" and GuildOS:IsOfficerByName(sender) and GuildOS.RaidTracker then
            -- Contained: a broadcast this client cannot take (the Raid tracker off) never raises.
            GuildOS:SafeCall(GuildOS.RaidTracker.HandleIncoming, GuildOS.RaidTracker, data)
        end
    elseif msgType == CommSystem.MSG_TYPES.RAID_DELETE then
        -- Only apply if the sender is a verified officer in the guild roster, over GUILD (issue #81)
        if channel == "GUILD" and GuildOS:IsOfficerByName(sender) and GuildOS.RaidTracker then
            GuildOS:SafeCall(GuildOS.RaidTracker.HandleDeleteIncoming, GuildOS.RaidTracker, data)
        end
    elseif msgType == CommSystem.MSG_TYPES.NOTES_ALL then
        -- Over OFFICER only (#430).
        if GuildOS:IsOfficer() and self:OfficerTypeChannelOk(msgType, channel) and GuildOS:IsOfficerByName(sender)
            and GuildOS.OfficerNotes then
            GuildOS.OfficerNotes:HandleAllIncoming(data)
        end
    elseif msgType == CommSystem.MSG_TYPES.SYNC_V2 then
        -- Versioned envelope (protocol v2): dedup/validation/dispatch is
        -- handled entirely by SyncService.
        if GuildOS.SyncService then
            GuildOS.SyncService:OnEnvelope(sender, data, channel)
        end
    elseif msgType == CommSystem.MSG_TYPES.WELCOME_INTENT then
        -- Another officer is also considering welcoming this member; record their intent. The
        -- welcome race is the officers', over GUILD: anybody else could win the tie-break with a
        -- low-sorting name, or suppress a welcome with a claim (issue #78).
        if GuildOS.Recruitment and data and data ~= "" and channel == "GUILD" and GuildOS:IsOfficerByName(sender) then
            GuildOS.Recruitment._welcomeIntents = GuildOS.Recruitment._welcomeIntents or {}
            GuildOS.Recruitment._welcomeIntents[data] = GuildOS.Recruitment._welcomeIntents[data] or {}
            GuildOS.Recruitment._welcomeIntents[data][sender] = true
        end
    elseif msgType == CommSystem.MSG_TYPES.WELCOME_CLAIM then
        -- Another officer already sent the welcome — suppress ours. Every client gets this, and
        -- only an officer's Recruitment:Initialize creates the table (issue #77).
        if GuildOS.Recruitment and data and data ~= "" and channel == "GUILD" and GuildOS:IsOfficerByName(sender) then
            GuildOS.Recruitment._welcomedRecently = GuildOS.Recruitment._welcomedRecently or {}
            GuildOS.Recruitment._welcomedRecently[data] = true
            GuildOS.Recruitment._welcomedRecently[data .. "_sent"] = true
            GuildOS.Recruitment:OnWelcomeClaim(data, sender)
        end
    elseif msgType == CommSystem.MSG_TYPES.WELCOME_SENT then
        -- The welcome went out (a click, or the automatic one): the popup closes here, whoever sent it, so long as
        -- they are on this guild's roster (any rank: the line is in /g for everybody anyway). Nothing is sent for it.
        if GuildOS.Recruitment and data and data ~= "" and channel == "GUILD" and GuildOS:HasRankUpToByName(sender, math.huge) then
            GuildOS.Recruitment:OnWelcomeSent(data, sender)
        end
    elseif msgType == CommSystem.MSG_TYPES.RECRUIT_INFO then
        -- Direct officer broadcast OR a member relay. Trust is bound to the
        -- envelope (sender + channel) in Recruitment:ApplyIncoming: it must
        -- arrive over GUILD, name a current officer as author, and be sent by a
        -- current guildmate. Passing channel is what kills the whisper-injection.
        local ok, info = LibSerialize:Deserialize(data)
        if ok and GuildOS.Recruitment then
            GuildOS.Recruitment:ApplyIncoming(info, sender, channel)
        end
    elseif msgType == CommSystem.MSG_TYPES.RECRUIT_STATS then
        -- Self-reported engagement stats. Identity is the envelope sender and it
        -- must arrive over GUILD; HandleStats keys the entry by that sender and
        -- clamps every number, so a member can only file under their own name and
        -- a hostile packet cannot break the officer UI.
        if GuildOS.RecruitEngagement then
            GuildOS.RecruitEngagement:HandleStats(sender, data, channel)
        end
    elseif msgType == CommSystem.MSG_TYPES.MAP_POS then
        -- A guildmate's own position (issue #449). Keyed by the envelope sender, GUILD only, every number
        -- clamped (GuildMap:HandlePosition): a peer can place only its own pin.
        if GuildOS.GuildMap then GuildOS.GuildMap:HandlePosition(sender, data, channel) end
    elseif msgType == CommSystem.MSG_TYPES.MAP_WATCH then
        -- A guildmate opened the guild map: who is on it owes them positions for WATCH_TTL seconds.
        if GuildOS.GuildMap then GuildOS.GuildMap:HandleWatch(sender, data, channel) end
    end
end

----------------------------------------------------------------------
-- Broadcast own data
----------------------------------------------------------------------
-- force=true bypasses the throttle (used for corrective re-broadcasts once a
-- cold-cache snapshot finally resolves, which would otherwise be swallowed by
-- the 5s window right after the startup broadcast).
-- ifChanged=true (the 5-minute push, audit D1): nothing goes when the data is what this client last sent,
-- its timestamp aside. An answer to a request and the login push always go: the asker may have nothing.
function CommSystem:BroadcastMyData(force, ifChanged)
    if not IsInGuild() then return end

    -- Throttle
    local now = GetTime()
    if not force and now - self.lastBroadcast < self.THROTTLE_INTERVAL then return end

    -- Collect fresh data, unless it was collected a moment ago (audit D9)
    local DC = GuildOS.DataCollector
    if DC and not (DC.Fresh and DC:Fresh()) then
        DC:CollectMyData()
    end
    if GuildOS.AttunementTracker then
        GuildOS.AttunementTracker:ScanAttunements()
    end

    local data = DC:GetBroadcastData()
    local stamp = data.lastUpdate
    data.lastUpdate = nil
    local same = LibSerialize:Serialize(data)
    data.lastUpdate = stamp
    if ifChanged and same == self._lastSent then
        GuildOS.Perf:Count("guild sync broadcast unchanged")
        return
    end
    self.lastBroadcast, self._lastSent = now, same
    local serialized = LibSerialize:Serialize(data)

    self:SendMessage(self.MSG_TYPES.BROADCAST, serialized)
end

-- The guild's officer settings, published by an officer: on the 5-minute push and in the answer to a
-- request (audit D8: one list, not two copies). `ifChanged` (the 5-minute push, audit D1): a payload this
-- session already sent unchanged stays home; the answer to a request and a manual Sync send everything.
function CommSystem:PublishOfficerConfig(ifChanged)
    if not GuildOS:IsOfficer() then return end
    local SS = GuildOS.SyncService
    if not SS then return self:_PublishOfficerConfig() end
    self._configSent = self._configSent or {}
    SS._configScope = { sent = self._configSent, skip = ifChanged and true or false }
    local ok, err = pcall(self._PublishOfficerConfig, self)
    SS._configScope = nil
    if not ok then error(err, 0) end
end

function CommSystem:_PublishOfficerConfig()
    GuildOS:PublishOfficerMaxRank()
    GuildOS:PublishEventMaxRank()   -- who creates events (issue #283)
    if GuildOS.Calendar then GuildOS.Calendar:PublishMemberKinds() end   -- and which kinds (issue #308)
    GuildOS:PublishLootSystem()
    if GuildOS.LootRule then GuildOS.LootRule:Publish() end   -- and the guild's own rule, on every client (audit L7)
    if GuildOS.CoreManager then GuildOS.CoreManager:PublishAllLoot() end   -- each core's own (issue #338)
    if GuildOS.CoreManager then GuildOS.CoreManager:PublishAllPenalties() end   -- the attendance weights (#487)
    if GuildOS.Readiness then GuildOS.Readiness:PublishMinIlvl() end  -- Forever (issue #206)
    if GuildOS.Founding and GuildOS:IsFeatureEnabled("founding") then GuildOS.Founding:Publish() end  -- Forever (issue #208)
    if GuildOS.TrialTracker then GuildOS.TrialTracker:PublishConfig() end  -- the trials' length and switch (#249)
    if GuildOS.Discipline then GuildOS.Discipline:PublishConfig() end  -- the record's term and ladder (#402)
    if GuildOS.ModAlerts then GuildOS.ModAlerts:PublishConfig() end  -- the chat alerts' list (#404)
    if GuildOS.GuildRules then GuildOS.GuildRules:PublishConfig() end  -- the guild's rules (#407)
    if GuildOS.Absences then GuildOS.Absences:PublishConfig() end  -- whether an absence needs an officer's OK
    if GuildOS.GuildBank and GuildOS.GuildBank.PublishTax then GuildOS.GuildBank:PublishTax() end  -- the bank tax (Ley)
    if GuildOS.Recruitment and GuildOS.Recruitment.PublishWelcome then GuildOS.Recruitment:PublishWelcome() end  -- the welcome (#449)
end

----------------------------------------------------------------------
-- Handle incoming broadcast
----------------------------------------------------------------------
-- A member's broadcast waits out of the receive frame and out of combat (issue #501: 49 a minute measured, up to
-- 40 ms in the frame it came), undecoded: a newer one from the same sender replaces it while it waits (it holds
-- all the older one did, and the older would be refused as stale anyway), so a burst is read once.
local function handleQueued(sender, data, channel)
    CommSystem:HandleBroadcast(sender, data, channel)
end
function CommSystem:QueueBroadcast(sender, data, channel)
    if not GuildOS.NewWorkQueue then return self:HandleBroadcast(sender, data, channel) end
    self._bcQueue = self._bcQueue or GuildOS:NewWorkQueue("guild sync BC")
    self._bcQueue:Push(handleQueued, sender, data, channel, sender)
end

-- Every broadcast waiting, now (tests; a reader that needs the result).
function CommSystem:DrainBroadcasts()
    if self._bcQueue then self._bcQueue:Drain() end
end

function CommSystem:HandleBroadcast(sender, data, channel)
    local ok, playerData = LibSerialize:Deserialize(data)
    if not ok or type(playerData) ~= "table" then self:_CountPayload(sender, "dropped", "decode"); return end

    -- Build player key: the payload's realm, else the client's, as in 0.53.0. Only a client with no
    -- realm at all takes the sender's own suffix, so it agrees with a roster that suffixes names (issue #8).
    -- On WoW: Forever GetPlayerKey takes this client's realm whatever is passed (issue #95).
    local realm = playerData.realm
    if (not realm or realm == "") and not GuildOS:GetClientRealm() then realm = sender:match("^[^-]+%-(.+)$") end
    -- The name is the sender's: a broadcast is always its own author's data, and on WoW: Forever
    -- 0.56.0 sends only the first name while the sender carries the surname (issue #26). There the sender is
    -- "First-Surname" (#448): ShortName turns it into the roster's "First Surname", where a cut at the hyphen
    -- filed the member under the first name alone, a key no roster line has (2.9.5). Elsewhere it is that cut.
    local name = GuildOS:ShortName(sender) or playerData.name
    playerData.name = name
    local key = GuildOS:GetPlayerKey(name, realm)

    -- Store the data, and count what became of it (issue #312).
    local stored, why = GuildOS.DataCollector:StoreReceivedData(key, playerData)
    self:_CountPayload(sender, stored and "stored" or "dropped", why)
    -- Anniversary's recipes travel by hash (audit D3): a list this client lacks, or holds older, is asked for.
    if stored and GuildOS.RecipeTracker and type(playerData.rh) == "table" then
        GuildOS.RecipeTracker:OnHashes(key, sender, playerData.rh)
    end
    -- A guildmate's own version, over GUILD only: a whisper can come from anyone (#377).
    if channel == "GUILD" then self:HandleVersionCheck(sender, playerData.addonVersion) end
end

----------------------------------------------------------------------
-- Request data from all online guildies
----------------------------------------------------------------------
-- `now` (a /gos sync) asks to be answered within NOW_GAP rather than ANSWER_GAP.
function CommSystem:RequestAllData(now)
    if not IsInGuild() then return end
    self:SendMessage(self.MSG_TYPES.REQUEST, now and "NOW" or "ALL")
end

----------------------------------------------------------------------
-- Handle data request
----------------------------------------------------------------------
-- How often this client answers (issue #324). Every client answered every request and every officer
-- re-sent its ~36 backfills each time, with three requests a login and one a client every ten minutes,
-- all decoded by the whole guild, and an officer of a 700-member guild reported high CPU. A request inside
-- the window gets one answer at its end, so nothing asked goes unanswered. A /gos sync (NOW) waits
-- NOW_GAP at most, so its report still counts who answered. A client before #324 sends ALL for
-- everything, and answers NOW as it answers ALL.
CommSystem.ANSWER_GAP = 120
CommSystem.NOW_GAP = 15

-- `now`: a NOW request (somebody's /gos sync) is among those answered: the trials go whole whatever their window.
local function answer(self, now)
    local st = GuildOS.State.comm
    st.answeredAt, st.answerDue = GetTime(), nil
    now = now or st.answerNow
    st.answerNow = nil
    GuildOS.Perf:Count("guild sync request answered")
    self:_Answer(now)
end

function CommSystem:HandleRequest(_sender, data)
    local st = GuildOS.State.comm
    GuildOS.Perf:Count("guild sync request")
    local now = GetTime()
    local forced = data == "NOW"
    local gap = forced and self.NOW_GAP or self.ANSWER_GAP
    if not st.answeredAt or now - st.answeredAt >= gap then return answer(self, forced) end
    GuildOS.Perf:Count("guild sync request held")
    if forced then st.answerNow = true end   -- whichever answer comes next is a NOW one
    local at = st.answeredAt + gap
    if st.answerDue and st.answerDue <= at then return end   -- an answer comes by then already
    st.answerDue = at
    GuildOS.Compat.After(at - now, function()
        if st.answerDue == at then answer(self) end   -- else answered meanwhile, or brought forward
    end)
end

function CommSystem:_Answer(now)
    -- Respond with a broadcast to the GUILD channel instead of a direct
    -- WHISPER to the sender.  Using WHISPER caused "No player named X"
    -- spam whenever the requester logged off between their REQUEST and our
    -- staggered response — ChatThrottleLib would keep sending each queued
    -- chunk even after the player went offline.  Broadcasting to GUILD is
    -- safe and already happens every 5 minutes anyway.
    C_Timer.After(math.random() * 3, function()  -- Stagger responses
        -- Collected in this frame, serialized and sent in the next (#764).
        local DC = GuildOS.DataCollector
        if DC and DC.Fresh and not DC:Fresh() then DC:CollectMyData() end
        C_Timer.After(0, function() self:BroadcastMyData() end)

        -- Officers also send the alt/main link table, only while a client before #424 is around
        -- (BroadcastAltLinks). The new clients' links come from AltSync:Backfill below.
        if GuildOS:IsOfficer() then
            C_Timer.After(0.5, function()
                self:BroadcastAltLinks()
            end)
        end

        -- Officers also send trial data
        if GuildOS:IsOfficer() and GuildOS.TrialTracker then
            C_Timer.After(1, function()
                GuildOS.TrialTracker:BackfillTrials(now)   -- every trial, paced, once a FULL_SEND_GAP (2.9.5)
            end)
        end

        -- Officers also send raid attendance data
        if GuildOS:IsOfficer() and GuildOS.RaidTracker then
            C_Timer.After(2, function()
                GuildOS.RaidTracker:BroadcastRaidData()
            end)
        end

        -- And the guild's officer threshold (issue #81), and on retail its loot system (issue #185)
        if GuildOS:IsOfficer() then
            C_Timer.After(3, function() self:PublishOfficerConfig() end)
        end

        -- Share the guild recruitment config so alts/late-loggers reliably get
        -- it: officers push their own, members relay the cached copy.
        if GuildOS.Recruitment then
            C_Timer.After(2.5, function()
                GuildOS.Recruitment:RespondToSync()
            end)
        end

        -- Officers answer with the curated raider roster (login backfill).
        if GuildOS:IsOfficer() and GuildOS.RaiderRoster then
            C_Timer.After(3, function()
                GuildOS.RaiderRoster:RespondToSync()
            end)
        end

        -- Every member answers with their own live LFG listing. Availability
        -- is otherwise only ever sent once, so a guildmate who logged in after
        -- the post would see an empty board until it was posted again.
        -- Rebroadcast carries the age of the entry, not a fresh timestamp, so
        -- answering requests can never extend a listing.
        if GuildOS.LFGBoard and GuildOS.LFGBoard:AmAvailable() then
            C_Timer.After(3.5, function()
                GuildOS.LFGBoard:Rebroadcast()
            end)
        end
        -- And a leader with the group they are forming (issue #341), for the same reason.
        if GuildOS.Groups and GuildOS.Groups:Mine() then
            C_Timer.After(4, function()
                GuildOS.Groups:Rebroadcast()
            end)
        end

        -- Every member answers with its own recruitment engagement self-report,
        -- so an officer logging in converges on a fresh picture of who is active.
        if GuildOS.RecruitEngagement then
            C_Timer.After(4, function()
                GuildOS.RecruitEngagement:BroadcastStats()
            end)
        end


        -- Officers re-broadcast their authoritative shared state (blacklist,
        -- audit trail, bulletin board) so a peer who was offline when it last
        -- changed converges on login instead of waiting for the next mutation.
        -- Each backfill preserves its stored revision and never bumps it, so
        -- the SyncService revision check (or audit id-dedup) drops it for a
        -- peer already current and applies it only for one that missed the
        -- change. Members must never re-broadcast these, hence the gate.
        if GuildOS:IsOfficer() and GuildOS.BanList then
            C_Timer.After(5, function()
                GuildOS.BanList:Backfill()
            end)
        end

        -- Who the recruit scanner contacted and the do-not-whisper list (#686), at most once a BACKFILL_GAP.
        if GuildOS:IsOfficer() and GuildOS.RecruitContacts then
            C_Timer.After(8, function()
                GuildOS.RecruitContacts:Backfill()
            end)
        end

        if GuildOS:IsOfficer() and GuildOS.Discipline then
            C_Timer.After(5.25, function()
                GuildOS.Discipline:Backfill()
            end)
        end

        if GuildOS:IsOfficer() and GuildOS.RosterLog then
            C_Timer.After(5.5, function()
                GuildOS.RosterLog:Backfill(now)  -- a NOW request (/gos sync) always gets the tail
            end)
        end

        if GuildOS:IsOfficer() and GuildOS.Bulletin then
            C_Timer.After(6, function()
                GuildOS.Bulletin:Backfill()
            end)
        end

        -- Every alt link, tombstones included, at its stored revision, in spaced batches, at most once per
        -- AltSync.BACKFILL_GAP (issue #424).
        if GuildOS:IsOfficer() and GuildOS.AltSync then
            C_Timer.After(6.5, function()
                GuildOS.AltSync:Backfill()
            end)
        end

        -- Every member's birthday, tombstones included, in spaced batches (issue #428).
        if GuildOS:IsOfficer() and GuildOS.Birthdays then
            C_Timer.After(7, function()
                GuildOS.Birthdays:Backfill()
            end)
        end

        -- The absences and the officers' answers to them.
        if GuildOS:IsOfficer() and GuildOS.Absences then
            C_Timer.After(7.25, function()
                GuildOS.Absences:Backfill()
            end)
        end

        -- Every member's officer sheet, a couple per envelope and spaced out, once per 10 minutes (issue #427).
        if GuildOS:IsOfficer() and GuildOS.OfficerNotes then
            C_Timer.After(7.5, function()
                GuildOS.OfficerNotes:BackfillSheets()
            end)
        end

        -- The officers' safe list and nicknames (issue #429), the same way, at most once per MARKS_BACKFILL_GAP.
        if GuildOS:IsOfficer() and GuildOS.MemberMarks then
            C_Timer.After(7, function()
                self:_BackfillMarks()
            end)
        end

        -- And the site's cores, which an officer's own login sends only once (issue #318).
        if GuildOS:IsOfficer() and GuildOS.CoreManager then
            C_Timer.After(6.5, function()
                GuildOS.CoreManager:BackfillDiscord()
            end)
        end
    end)
end

----------------------------------------------------------------------
-- Handle data response
----------------------------------------------------------------------
function CommSystem:HandleResponse(sender, data)
    -- Same as broadcast handling
    self:HandleBroadcast(sender, data)
end

----------------------------------------------------------------------
-- Handle ping (presence check)
----------------------------------------------------------------------
function CommSystem:HandlePing(sender)
    self:SendMessage(self.MSG_TYPES.PONG, GuildOS.VERSION, sender)
end

----------------------------------------------------------------------
-- A newer Guild OS in the guild (#377)
----------------------------------------------------------------------
-- Every member's broadcast carries its addon version, and the newest one above this client's is said in
-- chat: NOTICE_WAIT seconds after the first, so a login's wave of broadcasts says only its newest, and
-- again only if a newer one still comes. The addon cannot see CurseForge: the newest is the newest some
-- guildmate runs. Only a plain x.y.z on both sides counts, so a beta, a dev build or junk off the network
-- warns nobody.
-- At most NOTICE_MAX lines a session, and each part at most three digits: a guildmate stepping
-- 1.29.1, 1.29.2... earns a few lines, not one every 10s.
-- ponytail: one guildmate can still claim a version; ask for two senders if that is ever abused.
CommSystem.NOTICE_WAIT, CommSystem.NOTICE_MAX = 10, 3
local PLAIN = "^%d%d?%d?%.%d%d?%d?%.%d%d?%d?$"
function CommSystem:HandleVersionCheck(_sender, ver)
    if type(ver) == "string" and ver:match(PLAIN) and not self:_AfterLegacyAlt(ver) then self:_HeardLegacy() end
    -- A client from before EPGP's two sides still needs a points snapshot after a decay or a correction.
    if GuildOS.Points and GuildOS.Points.NoteVersion then GuildOS.Points:NoteVersion(ver) end
    local cur = GuildOS.VERSION
    if type(ver) ~= "string" or not ver:match(PLAIN) or type(cur) ~= "string" or not cur:match(PLAIN) then return end
    if GuildOS.CompareVersions(ver, self.newestSeen or cur) <= 0 then return end
    self.newestSeen = ver
    if self.noticeDue or (self.noticesSaid or 0) >= self.NOTICE_MAX then return end
    self.noticeDue = true
    C_Timer.After(self.NOTICE_WAIT, function()
        self.noticeDue = nil
        self.noticesSaid = (self.noticesSaid or 0) + 1
        GuildOS:Print(string.format(L["GuildOS %s is out, you have %s. Update it on CurseForge."], self.newestSeen, cur))
    end)
end

----------------------------------------------------------------------
-- Broadcast alt link table to all officers in guild
----------------------------------------------------------------------
-- For the clients before #424, which replace their whole table with it (issue #424). Only while one was
-- heard within LEGACY_WINDOW: with only new clients listening it is noise, and an old officer's unlink is not
-- undone on the old clients by a new one's view. AltSync:LegacyView is the whole view without the unconfirmed
-- links an old officer's newest table lacks; an empty one goes too (the last unlink reaches the old clients),
-- but nothing goes from a client that knows no entry at all (a new install would wipe them).
function CommSystem:BroadcastAltLinks()
    if not GuildOS:IsOfficer() then return end
    if not IsInGuild() or not GuildOS.AltSync or not self:LegacyHeard() then return end
    local links = GuildOS.AltSync:LegacyView()
    if type(links) ~= "table" then return end
    local serialized = LibSerialize:Serialize(links, ALT_LINK_MARK)
    self:SendMessage(self.MSG_TYPES.ALT_LINK, serialized)
end

-- Whether `ver` (a plain x.y.z) is a version with AltSync, after LEGACY_ALT_MAX.
function CommSystem:_AfterLegacyAlt(ver)
    local function parts(v)
        local a, b, c = v:match("^(%d+)%.(%d+)%.(%d+)$")
        return tonumber(a) or 0, tonumber(b) or 0, tonumber(c) or 0
    end
    local a1, a2, a3 = parts(ver)
    local b1, b2, b3 = parts(self.LEGACY_ALT_MAX)
    if a1 ~= b1 then return a1 > b1 end
    if a2 ~= b2 then return a2 > b2 end
    return a3 > b3
end

function CommSystem:_HeardLegacy()
    self.legacyHeardAt = GetTime()
end

--- Whether a client before #424 was heard within LEGACY_WINDOW.
function CommSystem:LegacyHeard()
    return self.legacyHeardAt ~= nil and GetTime() - self.legacyHeardAt < self.LEGACY_WINDOW
end

-- MemberMarks:Backfill on a sync request's answer, at most once per MARKS_BACKFILL_GAP (`force`: /gos sync).
function CommSystem:_BackfillMarks(force)
    if not GuildOS.MemberMarks then return end
    local now = GetTime()
    if not force and self._marksBackfillAt and now - self._marksBackfillAt < self.MARKS_BACKFILL_GAP then return end
    self._marksBackfillAt = now
    GuildOS.MemberMarks:Backfill()
end

----------------------------------------------------------------------
-- Full sync: broadcast all data types in one staggered sequence
-- Everyone: own data + request from peers
-- Officers: alt links, trials, raid data, officer notes
----------------------------------------------------------------------
function CommSystem:FullSync()
    if not IsInGuild() then
        GuildOS:Print(L["Not in a guild."])
        return
    end
    if not self:IsOn() then
        GuildOS:Print(L["Guild sync is off: turn Comm System on in Settings, Modules."])
        return
    end

    -- Broadcast own member data (gear, professions, attunements, recipes)
    self:BroadcastMyData()

    -- Request fresh data from all online guild members, answered within NOW_GAP (issue #324)
    self:RequestAllData(true)

    -- "Sync" is one thing (audit B26): the professions and the bank are asked for again too.
    if GuildOS.ProfSync then GuildOS.ProfSync:Refresh() end
    if GuildOS.GuildBank then GuildOS.GuildBank:Ask() end

    if not GuildOS:IsOfficer() then
        GuildOS:Print(L["Syncing data with guild..."])
        self:_ReportSyncLater()
        return
    end

    -- Officer-only staggered broadcasts
    GuildOS:Print(L["Syncing all guild data (officer mode)..."])
    self:_ReportSyncLater()

    C_Timer.After(1, function()
        self:BroadcastAltLinks()
        if GuildOS.AltSync then GuildOS.AltSync:Backfill(true) end   -- issue #424
        self:_BackfillMarks(true)   -- issue #429
        if GuildOS.RecruitContacts then GuildOS.RecruitContacts:Backfill(true) end   -- issue #686
    end)

    C_Timer.After(1.5, function()
        if GuildOS.Birthdays then GuildOS.Birthdays:Backfill() end   -- issue #428
        if GuildOS.Absences then GuildOS.Absences:Backfill(true) end     -- guildos-web#1400
    end)

    C_Timer.After(2, function()
        if GuildOS.TrialTracker then
            GuildOS.TrialTracker:BackfillTrials(true)   -- a manual Sync sends every trial (paced)
        end
        self:PublishOfficerConfig()   -- a manual Sync sends the officer settings whole (D1)
    end)

    C_Timer.After(3, function()
        if GuildOS.RaidTracker then
            GuildOS.RaidTracker:BroadcastRaidData()
        end
    end)

    C_Timer.After(4, function()
        if GuildOS.OfficerNotes then
            GuildOS.OfficerNotes:BroadcastAllNotes()
            GuildOS.OfficerNotes:BackfillSheets(true)   -- issue #427
        end
    end)
end

-- A sync that only ever said "Syncing..." left the player guessing (issue #312): once the guild
-- has had time to answer, say how many members' data came in and how many have the addon. 20 s:
-- peers wait up to 3 s to answer and a big guild's chunked replies are throttled after that.
CommSystem.SYNC_REPORT_DELAY = 20

function CommSystem:_ReportSyncLater()
    self._syncWindow = {}
    local window = self._syncWindow
    GuildOS.Compat.After(self.SYNC_REPORT_DELAY, function()
        -- A later sync started meanwhile has its own window and reports instead.
        if self._syncWindow ~= window then return end
        self._syncWindow = nil
        self:ReportSync(window)
    end)
end

function CommSystem:ReportSync(window)
    local arrived = 0
    for _ in pairs(window or {}) do arrived = arrived + 1 end
    local _, withAddon = self:GetSyncHealth()
    GuildOS:Print(string.format(L["Sync: data from %d member(s) arrived; %d member(s) have GuildOS."],
        arrived, withAddon or 0))
    if arrived == 0 then
        -- A client that does not receive the prefix hears nobody (#664): registered again, and said, rather than the
        -- generic hint. A refusal says itself (GuildOS:RegisterSyncPrefix).
        if GuildOS.Compat.PrefixRegistered and GuildOS.Compat.PrefixRegistered(GuildOS.PREFIX) == false then
            GuildOS._prefixTold = nil
            if not GuildOS:RegisterSyncPrefix() then
                GuildOS:Print(L["GuildOS was not listening for guild data on this character. It is now: press Sync again."])
            end
        else
            GuildOS:Print(L["No member data arrived. Check that guildmates with GuildOS are online, then type /guildos errors to see what failed."])
            GuildOS:Print(L["Officers' Room, Data audit shows what reached this client this session: received, stored and dropped."])
        end
    end
    return arrived, withAddon
end

----------------------------------------------------------------------
-- Sync health: who is running Guild OS, who is on an outdated version,
-- and when each member last synced data. Drives the Audit > Sync view.
-- Returns (rows, withAddonCount, outdatedCount). Each row:
-- { name, key, class, online, hasAddon, version, outdated, lastUpdate }
----------------------------------------------------------------------
function CommSystem:GetSyncHealth()
    local rows, withAddon, outdated = {}, 0, 0
    local cur = GuildOS.VERSION
    local n = GetNumGuildMembers() or 0
    for i = 1, n do
        local name, _, _, _, _, _, _, _, isOnline, _, classFile = GetGuildRosterInfo(i)
        if name then
            local short = name:match("^([^-]+)") or name
            local realm = name:match("-(.+)$") or GetRealmName()
            local key = GuildOS:GetPlayerKey(short, realm)
            local d = GuildOS.db.members[key]
            local has = (d and d.lastUpdate and d.lastUpdate > 0) and true or false
            local ver = d and d.addonVersion or nil
            local isOld = (has and ver and GuildOS.CompareVersions(ver, cur) < 0) and true or false
            if has then withAddon = withAddon + 1 end
            if isOld then outdated = outdated + 1 end
            rows[#rows + 1] = {
                name = short, key = key, class = classFile or "", online = isOnline,
                hasAddon = has, version = ver, outdated = isOld,
                lastUpdate = (d and d.lastUpdate) or 0,
            }
        end
    end
    table.sort(rows, function(a, b)
        -- Members WITHOUT the addon first (those are the actionable ones).
        if a.hasAddon ~= b.hasAddon then return not a.hasAddon end
        return a.name:lower() < b.name:lower()
    end)
    return rows, withAddon, outdated
end
