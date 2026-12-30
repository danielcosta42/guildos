----------------------------------------------------------------------
-- Guild OS - Trial Member Tracker
-- Tracks trial/recruit members: start date, evaluation notes, status
-- Progress snapshots for iLvl and attunement tracking
--
-- The length of a trial is the guild's (issue #249): whole days, set by an officer in the Trials
-- panel and kept on every client the way the officer threshold is (guildcfg, newest stamp wins).
-- A trial's end is never read from the record: it is its start plus the guild's length, worked out
-- every time, so a change of length moves every running trial, up or down, and an officer still on a
-- version before it, who keeps sending whole trials with the end they had, cannot undo that.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local TrialTracker = {}
GuildOS.TrialTracker = TrialTracker
local L = GuildOS.L

-- Trial status values
TrialTracker.STATUS = {
    TRIAL    = "trial",
    APPROVED = "approved",
    DENIED   = "denied",
    -- Written only by clients before #249, when their own end passed. Read as a trial nobody has
    -- decided yet: whether it is still running is worked out like any other's.
    EXPIRED  = "expired",
}

local DAY = 86400
TrialTracker.DEFAULT_DAYS = 30   -- a guild that never chose a length
TrialTracker.MIN_DAYS = 1
TrialTracker.MAX_DAYS = 90
local STAMP_FUTURE_SLACK = 300   -- seconds a stamp may run ahead of this client's clock, as the officer threshold's
-- Seconds after a login or /reload before the roster is compared: the guild's settings and the other
-- officers' trials arrive a few seconds after login (CommSystem's request answers), and a catch-up run
-- before them reads a switch or a trial list the guild has already changed.
TrialTracker.SETTLE_SECONDS = 60

-- Who a trial started for a newcomer names as its sponsor: no officer vouched for them, and the same
-- name on every client lets two officers' copies of one join meet as one (Merge).
-- Stored on the trial and synced as it was before the addon was spelled "GuildOS" (2.8): 2.7 clients compare
-- against it, and so do the trials already saved. Shown through SponsorLabel.
TrialTracker.AUTO_SPONSOR = "Guild OS"

-- A trial's sponsor as a player reads it: the addon's own name for a trial it opened itself.
function TrialTracker.SponsorLabel(sponsor)
    if sponsor == TrialTracker.AUTO_SPONSOR then return "GuildOS" end
    return sponsor or "?"
end

-- Session state (Rule 6): `settled`, whether this login's settle window is over (nil until Arm's timer fires).
local function session()
    GuildOS.State.trials = GuildOS.State.trials or {}
    return GuildOS.State.trials
end

-- Forgets what was sent of `k` (pruned, removed, its tombstone gone): what it holds is no use any more.
local function forgetSent(k)
    local st = GuildOS.State and GuildOS.State.trials
    if st and st.everSent then st.everSent[k] = nil end
    if st and st.echoed then st.echoed[k] = nil end
end

-- An open Trials panel's refresh, set by the panel (UI/FeaturePanels.lua); nil while none was built.
-- The window's officers' counts (its Trials badge) are counted again at its next layout (#449).
function TrialTracker:RefreshUI()
    local w = GuildOS.RosterFrame
    if w and w.InvalidateOfficerCounts then w:InvalidateOfficerCounts() end
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
end

TrialTracker.SNAPSHOTS_MAX = 30     -- snapshots a trial keeps: the first (the baseline) and the newest after it
TrialTracker.PRUNE_DAYS = 90        -- days after its decision, or its member leaving, a trial is pruned (audit N5)
TrialTracker.TOMB_DAYS = 180        -- days a pruned trial's tombstone holds back an older copy from coming back
TrialTracker.FULL_SEND_GAP = 600    -- seconds between two sends of every trial; in between only what changed

function TrialTracker:Initialize()
    if not GuildOS.db.trials then
        GuildOS.db.trials = {}  -- [playerKey] = { startDate, endDate, status, notes, sponsor, snapshots }
    end
    -- Migrate old trials missing snapshots
    for _, trial in pairs(GuildOS.db.trials) do
        if type(trial) == "table" and not trial.snapshots then trial.snapshots = {} end
        if type(trial) == "table" then self.CapSnapshots(trial) end
    end
    self:Prune(GetServerTime())
    self:_SeedSent()
    if GuildOS.SyncService then
        GuildOS.SyncService:On("trial", function(env) TrialTracker:OnTrialSync(env) end)
        GuildOS.SyncService:On("trialg", function(env) TrialTracker:OnTrialSync(env) end)   -- Forever, no notes
    end
end

-- A trial's snapshots cut to SNAPSHOTS_MAX: the first one stays (progress is read from it), then the newest.
function TrialTracker.CapSnapshots(trial)
    local s = type(trial) == "table" and trial.snapshots
    if type(s) ~= "table" then return end
    while #s > TrialTracker.SNAPSHOTS_MAX do table.remove(s, 2) end
end

-- When a trial last moved: its start, its last note or its decision.
function TrialTracker.LastActivity(t)
    local at = tonumber(t.startDate) or 0
    local last = type(t.notes) == "table" and t.notes[#t.notes]
    if type(last) == "table" and (tonumber(last.timestamp) or 0) > at then at = tonumber(last.timestamp) end
    if (tonumber(t.resolvedDate) or 0) > at then at = tonumber(t.resolvedDate) end
    return at
end

-- The tombstones of pruned trials: { [playerKey] = when it was pruned }.
local function tombs()
    local db = GuildOS.db
    if type(db.trialTombs) ~= "table" then db.trialTombs = {} end
    return db.trialTombs
end

-- Prunes what nobody needs any more (audit N5): a decided trial PRUNE_DAYS after its decision, and one whose member
-- left PRUNE_DAYS after they left. A tombstone stays TOMB_DAYS, so another officer's older copy does not bring it
-- back. Returns the keys pruned.
function TrialTracker:Prune(now)
    local db = GuildOS.db
    if type(db) ~= "table" or type(db.trials) ~= "table" then return {} end
    local cut, out = now - self.PRUNE_DAYS * DAY, {}
    for key, t in pairs(db.trials) do
        if type(t) ~= "table" then
            db.trials[key] = nil
        else
            local decidedAt = not self:IsUnresolved(t) and (tonumber(t.resolvedDate) or tonumber(t.startDate) or 0)
            local leftAt = self:IsUnresolved(t) and tonumber(t.leftAt)
            if (decidedAt and decidedAt < cut) or (leftAt and leftAt < cut) then out[#out + 1] = key end
        end
    end
    local tb = tombs()
    for _, key in ipairs(out) do
        db.trials[key] = nil
        tb[key] = now
        forgetSent(key)
    end
    local tombCut = now - self.TOMB_DAYS * DAY
    for key, at in pairs(tb) do
        if type(at) ~= "number" or at < tombCut then tb[key] = nil; forgetSent(key) end
    end
    return out
end

----------------------------------------------------------------------
-- The guild's settings: the length and the switch for new members
----------------------------------------------------------------------
-- A trial length in whole days, or nil when `v` is not one: 1 to 90, a number or digits typed in a
-- box. Anything else is refused as it is, never clamped or read for what it might have meant.
function TrialTracker.ValidDays(v)
    if type(v) == "string" then
        if not v:match("^%s*%d+%s*$") then return nil end
        v = tonumber(v)
    end
    if type(v) ~= "number" or v ~= v or v ~= math.floor(v) then return nil end   -- v ~= v: NaN
    if v < TrialTracker.MIN_DAYS or v > TrialTracker.MAX_DAYS then return nil end
    return v
end

local function settings() return GuildOS.db and GuildOS.db.settings end

-- The guild's trial length in days: the officers' choice, 30 until one is made.
function TrialTracker:GetDays()
    local s = settings()
    return (s and self.ValidDays(s.trialDays)) or self.DEFAULT_DAYS
end

-- Whether every new member starts as a trial. Off until an officer turns it on.
function TrialTracker:IsAutoOn()
    local s = settings()
    return s ~= nil and s.trialAuto == true
end

-- A stamp that only moves forward, past the one held: a clock a second behind, or two clicks in one
-- second, would otherwise stamp a change the rest of the guild turns away as old.
local function stamp(s, field)
    s[field] = math.max(GetServerTime(), (s[field] or 0) + 1)
end

-- An officer sets the guild's length; what is not 1 to 90 whole days is refused. Whether it was taken,
-- and when not why: "officer" (this client is not one) or "range" (no length of days).
function TrialTracker:SetDays(v)
    if not GuildOS:IsOfficer() then return false, "officer" end
    local days = self.ValidDays(v)
    if not days then return false, "range" end
    local s = settings()
    s.trialDays = days
    stamp(s, "trialDaysAt")
    self:PublishConfig()
    return true
end

-- An officer turns the switch for new members on or off. Turning it on only takes the roster as it is:
-- nobody already in the guild becomes a trial. Whether it was taken.
function TrialTracker:SetAuto(on)
    if not GuildOS:IsOfficer() then return false end
    on = on and true or false
    local s = settings()
    local was = s.trialAuto == true
    s.trialAuto = on
    stamp(s, "trialAutoAt")
    if on and not was then self:ResetBaseline() end
    self:PublishConfig()
    return true
end

-- To the guild: when it changes, and again on the officers' regular sync and their answer to a request,
-- for a client that missed it. Only a setting somebody made: a guild that never chose sends nothing.
-- Neither payload has `max`: a client before #249 reads an unknown guildcfg action as the officer
-- threshold, and one with no `max` it ignores.
function TrialTracker:PublishConfig()
    local s = settings()
    if not (s and GuildOS.SyncService and GuildOS:IsOfficer()) then return end
    if s.trialDaysAt then
        GuildOS.SyncService:Publish("guildcfg", "trialdays", { days = self:GetDays() }, { rev = s.trialDaysAt })
    end
    if s.trialAutoAt then
        GuildOS.SyncService:Publish("guildcfg", "trialauto", { on = self:IsAutoOn() }, { rev = s.trialAutoAt })
    end
end

-- A stamp off the network, held to five minutes past this client's clock, or nil when it is no time.
-- `at > 0` also turns away NaN, which compares false to everything.
local function stampOf(env)
    local at = tonumber(env.rev)
    if not (at and at > 0 and at < math.huge) then return nil end
    return math.min(at, GetServerTime() + STAMP_FUTURE_SLACK)
end

-- From an officer (SyncService checked the officer and GUILD): the newest stamp wins. Two in the same
-- second settle on the shorter length and on the switch off, the same on every client whatever the order.
function TrialTracker:OnConfigSync(env)
    local data = type(env) == "table" and env.data
    local s = settings()
    if type(data) ~= "table" or not s then return end
    local at = stampOf(env)
    if not at then return end
    if env.act == "trialdays" then
        local days = type(data.days) == "number" and self.ValidDays(data.days)
        if not days then return end
        local held = s.trialDaysAt
        if held and (at < held or (at == held and days >= self:GetDays())) then return end
        s.trialDays, s.trialDaysAt = days, at
    elseif env.act == "trialauto" then
        if type(data.on) ~= "boolean" then return end
        local held = s.trialAutoAt
        if held and (at < held or (at == held and (data.on or not self:IsAutoOn()))) then return end
        local was = self:IsAutoOn()
        s.trialAuto, s.trialAutoAt = data.on, at
        if data.on and not was then self:ResetBaseline() end
    else
        return
    end
    self:RefreshUI()
end

----------------------------------------------------------------------
-- A trial's state, worked out
----------------------------------------------------------------------
-- A trial nobody has approved or denied: running, ready to review, or of somebody who left.
function TrialTracker:IsUnresolved(trial)
    return type(trial) == "table" and (trial.status == self.STATUS.TRIAL or trial.status == self.STATUS.EXPIRED)
end

-- Whether the trial's member was missing from the last whole roster an officer's client read: `leftAt`,
-- a field and not a status, so a client before #249 carries it untouched. Cleared when they are back.
function TrialTracker:HasLeft(trial)
    return type(trial) == "table" and trial.leftAt ~= nil
end

-- When a trial ends: its start plus the guild's length. The record's own endDate is never read.
function TrialTracker:EndOf(trial)
    return (tonumber(trial.startDate) or 0) + self:GetDays() * DAY
end

-- Whether a trial waits for a decision: nobody made one, its end has passed, and its member is still here.
function TrialTracker:IsReady(trial, now)
    return self:IsUnresolved(trial) and not self:HasLeft(trial) and (now or GetServerTime()) >= self:EndOf(trial)
end

-- "trial" while it runs, "review" once it is ready to review, "left" when its member left the guild
-- with nobody having decided, "approved" or "denied" once decided, the record's own word for anything
-- else; nil when the player has no trial.
function TrialTracker:GetState(playerKey)
    local trial = GuildOS.db.trials[playerKey]
    if type(trial) ~= "table" then return nil end
    if self:IsUnresolved(trial) then
        if self:HasLeft(trial) then return "left" end
        return self:IsReady(trial) and "review" or "trial"
    end
    return trial.status
end

-- How many trials wait for a decision, nobody's who left counted.
function TrialTracker:CountReady()
    local now, n = GetServerTime(), 0
    for _, trial in pairs(GuildOS.db.trials or {}) do
        if self:IsReady(trial, now) then n = n + 1 end
    end
    return n
end

----------------------------------------------------------------------
-- Adding and deciding
----------------------------------------------------------------------
-- A new trial for `playerKey`, starting now, without telling the other officers yet. Over an older
-- trial (approved or denied, and back in the guild) it keeps that one's notes: what officers wrote stays.
local function newTrial(self, playerKey, sponsor)
    local now = GetServerTime()
    local old = GuildOS.db.trials[playerKey]
    GuildOS.db.trials[playerKey] = {
        startDate = now,
        -- Never read here (EndOf works it out): kept for clients before #249, which read it.
        endDate = now + self:GetDays() * DAY,
        status = self.STATUS.TRIAL,
        notes = type(old) == "table" and type(old.notes) == "table" and old.notes or {},
        sponsor = sponsor,
        snapshots = {},
    }

    -- Take initial snapshot
    self:TakeSnapshot(playerKey)
    if type(GuildOS.db.trialTombs) == "table" then GuildOS.db.trialTombs[playerKey] = nil end

    GuildOS:Print(playerKey .. L[" marked as trial by "] .. sponsor)
end

function TrialTracker:AddTrial(playerKey, sponsor)
    if not GuildOS:IsOfficer() then return false end
    newTrial(self, playerKey, sponsor or GuildOS.Compat.PlayerName())
    self:BroadcastTrials(playerKey)
    return true
end

function TrialTracker:UpdateStatus(playerKey, newStatus)
    if not GuildOS:IsOfficer() then return end
    local trial = GuildOS.db.trials[playerKey]
    if not trial then return end

    trial.status = newStatus
    if newStatus == self.STATUS.APPROVED or newStatus == self.STATUS.DENIED then
        trial.resolvedDate = GetServerTime()
        trial.resolvedBy = GuildOS.Compat.PlayerName()
    end
    self:BroadcastTrials(playerKey)
    -- Approved: the promotion can be queued in Bulk actions (audit B9), on the officer's click.
    if newStatus == self.STATUS.APPROVED then self:OfferPromotion(playerKey) end
end

-- After an approval (audit B9): "Queue the promotion?" A yes starts a one-member promotion in Bulk actions, one
-- click of Next as every rank change (BulkActions:StartOne); nothing changes rank by itself. Whether it asked.
function TrialTracker:OfferPromotion(playerKey)
    if not (GuildOS.BulkActions and GuildOS.ShowDialog and GuildOS.Dialogs) then return false end
    if not GuildOS.Dialogs["GUILDOS_TRIAL_PROMOTE"] then
        GuildOS.Dialogs["GUILDOS_TRIAL_PROMOTE"] = {
            text = L["%s is approved. Queue their promotion in Bulk actions?"],
            button1 = L["Queue promotion"],
            button2 = L["Not now"],
            OnAccept = function(_, data)
                if type(data) == "string" then TrialTracker:QueuePromotion(data) end
            end,
            timeout = 0, whileDead = true, hideOnEscape = true,
        }
    end
    GuildOS:ShowDialog("GUILDOS_TRIAL_PROMOTE", playerKey:match("^([^-]+)") or playerKey, nil, playerKey)
    return true
end

-- The approved trial's promotion, one step, into Bulk actions' queue. Returns what StartOneAndSay does.
function TrialTracker:QueuePromotion(playerKey)
    local BA = GuildOS.BulkActions
    if not BA then return false end
    return BA:StartOneAndSay("promote", playerKey, nil, playerKey:match("^([^-]+)") or playerKey)
end

function TrialTracker:AddTrialNote(playerKey, text)
    if not GuildOS:IsOfficer() then return end
    local trial = GuildOS.db.trials[playerKey]
    if not trial then return end

    table.insert(trial.notes, {
        text = text,
        author = GuildOS.Compat.PlayerName(),
        timestamp = GetServerTime(),
    })
    self:BroadcastTrials(playerKey)
end

function TrialTracker:GetTrial(playerKey)
    return GuildOS.db.trials[playerKey]
end

local function byStart(a, b)
    local sa, sb = tonumber(a.data.startDate) or 0, tonumber(b.data.startDate) or 0
    if sa ~= sb then return sa > sb end
    return a.key < b.key
end

-- Every trial: the ones ready to review first, then the running ones, then the decided, each the newest first.
function TrialTracker:GetAllTrials()
    local now, result = GetServerTime(), {}
    for key, trial in pairs(GuildOS.db.trials) do
        if type(trial) == "table" then
            -- Somebody who left sits with the decided: nothing there waits on the officers.
            local group = 3
            if self:IsUnresolved(trial) and not self:HasLeft(trial) then group = self:IsReady(trial, now) and 1 or 2 end
            table.insert(result, { key = key, data = trial, group = group })
        end
    end
    table.sort(result, function(a, b)
        if a.group ~= b.group then return a.group < b.group end
        return byStart(a, b)
    end)
    return result
end

-- The trials nobody has decided yet, running and ready to review, of members still here, the newest first.
function TrialTracker:GetActiveTrials()
    local result = {}
    for key, trial in pairs(GuildOS.db.trials) do
        if self:IsUnresolved(trial) and not self:HasLeft(trial) then
            table.insert(result, { key = key, data = trial })
        end
    end
    table.sort(result, byStart)
    return result
end

-- Whether the player is on a trial nobody has decided yet (running, ready to review, or left meanwhile).
function TrialTracker:IsTrial(playerKey)
    return self:IsUnresolved(GuildOS.db.trials[playerKey])
end

-- Whole days left, rounded down, of a trial nobody has decided: 0 once it is ready to review. Nil for a
-- decided trial and for one whose member left.
function TrialTracker:GetDaysRemaining(playerKey)
    local trial = GuildOS.db.trials[playerKey]
    if not self:IsUnresolved(trial) or self:HasLeft(trial) then return nil end
    local remaining = self:EndOf(trial) - GetServerTime()
    return math.max(0, math.floor(remaining / DAY))
end

function TrialTracker:GetDaysSinceStart(playerKey)
    local trial = GuildOS.db.trials[playerKey]
    if not trial then return nil end
    return math.floor((GetServerTime() - (tonumber(trial.startDate) or 0)) / DAY)
end

-- At an officer's login: one line when trials wait for a decision. Nothing is written: a trial is ready
-- to review because of its start and the guild's length, worked out each time (issue #249).
function TrialTracker:CheckReady()
    if not GuildOS:IsOfficer() then return end
    local n = self:CountReady()
    if n > 0 then
        GuildOS:Print(string.format(L["|cffFF6600%d trial(s) ready to review.|r Approve or deny them in %s > %s."], n,
            L["Recruitment"], L["Trials"]))
    end
end

-- Removed by hand: a tombstone tells the other officers, so their copies do not bring it back (audit N5).
function TrialTracker:RemoveTrial(playerKey)
    if GuildOS.db.trials[playerKey] == nil then return end
    GuildOS.db.trials[playerKey] = nil
    tombs()[playerKey] = GetServerTime()
    forgetSent(playerKey)
    self:BroadcastTrials(playerKey)
end

----------------------------------------------------------------------
-- New members (issue #249): with the guild's switch on, an officer's client starts a trial for
-- whoever is on the roster and was not on the one it last saw whole, whether they joined a moment ago
-- (the join line only asks for a fresh roster) or while nobody's addon watched. ScanRoster is the only
-- path that starts one, so every key comes from the roster.
----------------------------------------------------------------------
-- Whether a newcomer becomes a trial here: the switch is on, this is an officer's client with the
-- tracker on and in the guild whose database it holds, the newcomer is somebody else, not on an
-- officer rank, and has no trial at all. Not a decided one either: an officer who never saw the join
-- would otherwise reopen an approval, and somebody who comes back after a decision is the officers'
-- to put on trial again, by hand (Mark as Trial).
function TrialTracker:MayAutoTrial(playerKey, onOfficerRank)
    if not (self:IsAutoOn() and GuildOS:IsOfficer() and GuildOS:IsFeatureEnabled("trialTracker")) then return false end
    if type(playerKey) ~= "string" or playerKey == "" or onOfficerRank then return false end
    if not GuildOS:IsOnGuildDB() then return false end
    if playerKey == GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName()) then return false end
    return GuildOS.db.trials[playerKey] == nil
end

-- Somebody joined (RosterLog read the game's line): with the switch on, an officer's client asks for a
-- fresh roster, and ScanRoster starts the trial from it. The line's name is never made into a key: on
-- WoW: Forever it need not be the roster's spelling ("Chehul-Costa" against "Chehul Costa"), and two
-- strings for one person would be two trials. Keys come from the roster alone. Whether it asked.
function TrialTracker:OnJoin(name)
    if type(name) ~= "string" or name == "" then return false end
    if not (self:IsAutoOn() and GuildOS:IsOfficer() and GuildOS:IsFeatureEnabled("trialTracker")) then return false end
    GuildOS.Compat.GuildRoster()   -- the game throttles it; a later GUILD_ROSTER_UPDATE is as good
    -- The roster that answers is compared at once, whatever the minute between passes (SCAN_GAP).
    local co = GuildOS.State and GuildOS.State.coalesce
    if co and co.at then co.at.trials = nil end
    return true
end

-- At every login and /reload (Core's MODULE_START): the roster is not compared for SETTLE_SECONDS, so
-- the guild's switch and the other officers' trials have arrived, and then it is, once, by itself,
-- whether a roster event comes or not.
function TrialTracker:Arm()
    local st = session()
    st.settled = nil
    GuildOS.Compat.After(self.SETTLE_SECONDS, function()
        st.settled = true
        GuildOS:SafeCall(self.ScanRoster, self)
    end)
end

-- Forget the roster seen, so the next whole one is only taken, never compared: when the switch turns on.
-- The baseline is an officer's client's: on any other (an alt on the account, which shares this
-- database) the switch going on leaves `db.trialBaselinePending`, and the next officer's look honours
-- it as a look that only takes the roster, so nobody who joined before the switch becomes a trial.
function TrialTracker:ResetBaseline()
    local db = GuildOS.db
    if not db then return end
    if not GuildOS:IsOfficer() then
        db.trialBaselinePending = true
        return
    end
    db.trialBaseline, db.trialBaselinePending = nil, nil
    self:ScanRoster()
end

-- Somebody left or was removed (RosterLog read the game's line): out of the roster seen, so coming
-- back is joining again. The only way a key leaves it, so a short roster takes nobody out; who leaves
-- while no officer's addon sees it stays in, and is not a newcomer if they come back.
function TrialTracker:OnLeave(name)
    local db = GuildOS.db
    if type(name) ~= "string" or name == "" or not db or type(db.trialBaseline) ~= "table" then return false end
    if not GuildOS:IsOfficer() then return false end
    db.trialBaseline[GuildOS:KeyOfRosterName(name)] = nil
    return true
end

-- Every undecided trial is marked by whether its member is on this whole roster: `leftAt` when missing,
-- cleared when back. Whether anything changed.
local function markLeft(self, present, now)
    local changed = false
    for key, trial in pairs(GuildOS.db.trials or {}) do
        if self:IsUnresolved(trial) then
            if present[key] then
                if trial.leftAt ~= nil then trial.leftAt, changed = nil, true end
            elseif trial.leftAt == nil then
                trial.leftAt, changed = now, true
            end
        end
    end
    return changed
end

-- On every roster update, on an officer's client only: the whole roster against the roster seen
-- (`db.trialBaseline`, keys only, kept between sessions, the account's for this guild). Whoever is new
-- to it is a newcomer, and the first look (a fresh install, the switch just turned on, a character
-- whose last look was not an officer's) only takes the roster. A non-officer client neither reads nor
-- writes it: an alt on the same account would otherwise take the officer's newcomers in. Each
-- character's last look is remembered (`db.trialScannedAsOfficer`, by character, since the account
-- shares the database): while demoted, or outside a narrowed threshold, a character's look forgets it,
-- so its first look as an officer again does not read a month of members as new. The baseline only
-- grows (OnLeave takes a key out), so a roster that comes short never reads the rest of the guild as
-- new. Nothing moves in a login's settle window (Arm), while the roster is not whole (a row missing
-- would read as gone) or while the client does not know its own rank yet. ponytail: a full pass on
-- every GUILD_ROSTER_UPDATE, like DropDeparted's.
-- The roster pass's scratch tables (ScanRoster), and how often it runs: at most once a SCAN_GAP, as
-- MemberHistory's (Core's roster pass coalesces it; a newcomer's trial waits a minute at most).
local wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end return t end   -- the game's; a stub may lack it
local scratch = { keys = {}, officers = {}, present = {}, newcomers = {} }
TrialTracker.SCAN_GAP = 60
function TrialTracker:ScanRoster()
    local db = GuildOS.db
    if not session().settled then return end
    if not (db and IsInGuild() and GuildOS:IsOnGuildDB()) then return end
    if select(3, GetGuildInfo("player")) == nil then return end
    local me = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName())
    local asOfficer = db.trialScannedAsOfficer
    if not GuildOS:IsOfficer() then
        if type(asOfficer) == "table" and asOfficer[me] then asOfficer[me] = nil end
        return
    end
    if type(asOfficer) ~= "table" then asOfficer = {}; db.trialScannedAsOfficer = asOfficer end
    local wasOfficer = asOfficer[me] == true
    local n = GuildOS.RosterCount() or 0
    if n == 0 then return end
    local maxRank = GuildOS:GetSetting("officerMaxRank") or 1
    -- The pass's own tables are the last pass's, emptied (memory audit: a table a member every pass was
    -- garbage at every roster update of a big guild). `present` is copied where it is kept.
    local keys, officers, present, newcomers = scratch.keys, scratch.officers, wipe(scratch.present), scratch.newcomers
    local nNew = 0
    for i = 1, n do
        local full, _, rankIndex = GuildOS.RosterInfo(i)
        if not full then return end
        keys[i], officers[i] = GuildOS:KeyOfRosterName(full), rankIndex ~= nil and rankIndex <= maxRank
    end
    for i = #keys, n + 1, -1 do keys[i], officers[i] = nil, nil end
    for i = #newcomers, 1, -1 do newcomers[i] = nil end
    local base, shared = db.trialBaseline, false
    for i = 1, n do
        local key = keys[i]
        present[key] = true
        if type(base) == "table" then
            if base[key] then shared = true else nNew = nNew + 1; newcomers[nNew] = i end
        end
    end
    asOfficer[me] = true
    -- The first look, the first since this character was not an officer, or the first since the switch
    -- went on where only a non-officer heard it (ResetBaseline's pending mark): only the roster is taken.
    if type(base) ~= "table" or not wasOfficer or db.trialBaselinePending then
        db.trialBaselinePending = nil
        if type(base) == "table" then
            for _, i in ipairs(newcomers) do base[keys[i]] = true end
        else
            local kept = {}
            for key in pairs(present) do kept[key] = true end
            db.trialBaseline = kept
        end
        if markLeft(self, present, GetServerTime()) then self:BroadcastTrials() end
        return
    end
    for _, i in ipairs(newcomers) do base[keys[i]] = true end
    -- A roster that shares nobody with the one seen is no guild of newcomers: the keys changed under it.
    if not shared then return end
    local changed = markLeft(self, present, GetServerTime())
    for _, i in ipairs(newcomers) do
        if self:MayAutoTrial(keys[i], officers[i]) then
            newTrial(self, keys[i], self.AUTO_SPONSOR)
            changed = true
        end
    end
    if changed then self:BroadcastTrials() end
end

----------------------------------------------------------------------
-- Progress Snapshots
-- Records iLvl and attunement completion at a point in time
----------------------------------------------------------------------
function TrialTracker:TakeSnapshot(playerKey)
    local trial = GuildOS.db.trials[playerKey]
    if not trial then return end
    if not trial.snapshots then trial.snapshots = {} end

    local memberData = GuildOS.db.members[playerKey]
    if not memberData then return end

    local attDone, attTotal = 0, 0
    if memberData.attunements then
        for _, att in ipairs(memberData.attunements) do
            attTotal = attTotal + 1
            if att.complete then
                attDone = attDone + 1
            end
        end
    end

    local profData = {}
    if memberData.professions then
        for _, prof in ipairs(memberData.professions) do
            table.insert(profData, { name = prof.name, rank = prof.rank, maxRank = prof.maxRank })
        end
    end

    local said = GuildOS.GearScore and GuildOS.GearScore:Of(memberData)
    table.insert(trial.snapshots, {
        timestamp   = GetServerTime(),
        score       = said and said.score or nil,   -- the GuildOS Score (issue #756), WoW: Forever
        avgIlvl     = memberData.avgIlvl or 0,
        attDone     = attDone,
        attTotal    = attTotal,
        professions = profData,
        level       = memberData.level or 0,
    })
    self.CapSnapshots(trial)
end

function TrialTracker:GetProgress(playerKey)
    local trial = GuildOS.db.trials[playerKey]
    if not trial or not trial.snapshots or #trial.snapshots == 0 then
        return nil
    end

    local first = trial.snapshots[1]
    local last = trial.snapshots[#trial.snapshots]
    local memberData = GuildOS.db.members[playerKey]

    -- Current live values
    local curIlvl = memberData and memberData.avgIlvl or last.avgIlvl
    local curAttDone, curAttTotal = 0, 0
    if memberData and memberData.attunements then
        for _, att in ipairs(memberData.attunements) do
            curAttTotal = curAttTotal + 1
            if att.complete then curAttDone = curAttDone + 1 end
        end
    else
        curAttDone = last.attDone
        curAttTotal = last.attTotal
    end

    -- The GuildOS Score: from the first snapshot that has one (issue #756).
    local startScore
    for _, s in ipairs(trial.snapshots) do startScore = startScore or tonumber(s.score) end
    local said = GuildOS.GearScore and GuildOS.GearScore:Of(memberData)

    return {
        startScore   = startScore,
        currentScore = said and said.score or nil,
        startIlvl    = first.avgIlvl,
        currentIlvl  = curIlvl,
        ilvlDelta    = curIlvl - first.avgIlvl,
        startAttDone = first.attDone,
        currentAttDone = curAttDone,
        attTotal     = curAttTotal,
        attDelta     = curAttDone - first.attDone,
        startLevel   = first.level,
        currentLevel = memberData and memberData.level or last.level,
        snapCount    = #trial.snapshots,
    }
end

-- Auto-snapshot the trials nobody has decided yet (call periodically, e.g. on data sync)
function TrialTracker:UpdateSnapshots()
    if not GuildOS:IsOfficer() then return end
    local now = GetServerTime()
    for key, trial in pairs(GuildOS.db.trials) do
        if self:IsUnresolved(trial) then
            if not trial.snapshots then trial.snapshots = {} end
            local lastSnap = trial.snapshots[#trial.snapshots]
            -- Take at most one snapshot per day (86400s)
            if not lastSnap or (now - lastSnap.timestamp) > 86400 then
                self:TakeSnapshot(key)
            end
        end
    end
end

----------------------------------------------------------------------
-- Trial Sync — broadcast and receive trial data between officers
----------------------------------------------------------------------
-- Audit N5: a trial's evaluation notes are officers' words about a person. They go over the game's OFFICER addon
-- channel only (SyncService's "trial" domain, an OFFICER_CHANNEL_DOMAINS one), one trial per message, never the
-- whole table over GUILD to every member. On a client with no OFFICER channel (WoW: Forever) the trial still goes,
-- over GUILD as the "trialg" domain, WITHOUT its notes: the status, the sponsor and the dates keep every officer in
-- step, and the notes stay on the client that wrote them.
--
-- What goes out (2.9.5, #481: an officer's client on Forever sent 63 trialg a minute): a trial only when what would
-- go differs from what this session last sent or received of it (the payload itself, compared), a trial at most
-- once every SEND_GAP seconds (a change inside the window goes at its end, as it then is), what a roster pass or the
-- regular sync finds changed paced (SyncService:PublishPaced), and every trial and tombstone only to answer a sync
-- request (BackfillTrials), at most once a FULL_SEND_GAP, paced. A trial received is taken as sent: this client never
-- sends back what it was just told. Before, every trial and every tombstone went out whole every 10 minutes from the
-- regular sync too, all in one frame, and any change of a field the old signature did not cover was missed.
TrialTracker.SEND_GAP = 30
local function officerChannel()
    return GuildOS.CommSystem and GuildOS.CommSystem.OfficerChannel and GuildOS.CommSystem:OfficerChannel() or nil
end

-- A value written out the same way whatever order its table was filled in: what tells two payloads apart.
local function sigOf(v, out)
    local t = type(v)
    if t ~= "table" then
        out[#out + 1] = t == "string" and string.format("%q", v) or tostring(v)
        return
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(x, y)
        local tx, ty = type(x), type(y)
        if tx ~= ty then return tx < ty end
        if tx == "number" or tx == "string" then return x < y end
        return tostring(x) < tostring(y)
    end)
    out[#out + 1] = "{"
    for _, k in ipairs(keys) do
        sigOf(k, out); out[#out + 1] = "="; sigOf(v[k], out); out[#out + 1] = ","
    end
    out[#out + 1] = "}"
end

-- What would go out for `k`: its domain, action and data, or nil (no trial, no tombstone).
function TrialTracker:_Payload(k)
    local t = GuildOS.db.trials and GuildOS.db.trials[k]
    local chan = officerChannel()
    if type(t) == "table" then
        local domain, body = "trial", t
        if not chan then
            domain, body = "trialg", {}
            for f, v in pairs(t) do if f ~= "notes" then body[f] = v end end
        end
        return domain, "set", { k = k, t = body }
    end
    local at = tombs()[k]
    if at then return chan and "trial" or "trialg", "drop", { k = k, at = at } end
    return nil
end

local function payloadSig(domain, act, data)
    local out = { domain, ":", act, ":" }
    sigOf(data, out)
    return table.concat(out)
end

local function sendState()
    local st = session()
    st.sent = st.sent or {}         -- [key] = the payload last sent (Publish gave an id) or received
    st.sentAt = st.sentAt or {}     -- [key] = GetTime() of the last send
    st.waiting = st.waiting or {}   -- [key] = true while a change waits for its window
    st.queued = st.queued or {}     -- [key] = the payload waiting in the paced queue
    st.sentSeq = st.sentSeq or {}   -- [key] = the order of its last send (st.seq): what a backfill already covered
    st.everSent = st.everSent or {} -- [key] = { sig, ... }: the last EVER_SENT payloads this session sent of it
    st.echoed = st.echoed or {}     -- [key] = { ours .. "\0" .. theirs, ... }: a copy of theirs already answered with ours
    return st
end

-- The payloads of `k` this session already sent (the last EVER_SENT of them), and which copies of the others' it
-- already answered with which of ours. Each copy heard different from ours is answered with ours once (whoever sent
-- it may have missed ours: offline then, say); the same copy again, not: two officers whose copies the merge does not
-- settle trade them a couple of times, not every pass until the trial is pruned.
TrialTracker.EVER_SENT = 4
local function remember(lists, k, sig)
    local list = lists[k]
    if not list then list = {}; lists[k] = list end
    for i = #list, 1, -1 do if list[i] == sig then table.remove(list, i) end end
    list[#list + 1] = sig
    while #list > TrialTracker.EVER_SENT do table.remove(list, 1) end
end
local function holds(lists, k, sig)
    local list = lists and lists[k]
    if not list then return false end
    for i = 1, #list do if list[i] == sig then return true end end
    return false
end

-- Trials changed here and not sent yet (waiting for their window or in the paced queue), kept in the db: a logout
-- before the send does not lose them (the next login's _SeedSent leaves them to be sent).
local function dirty()
    local db = GuildOS.db
    if type(db.trialDirty) ~= "table" then db.trialDirty = {} end
    return db.trialDirty
end

local function currentSig(self, k)
    local domain, act, data = self:_Payload(k)
    return domain and payloadSig(domain, act, data) or nil
end

-- `k` out when its payload changed (or `force`), now or into the paced queue. It counts as sent only once Publish
-- gave it an id. Returns true when it went or was queued; false, "full" when the paced queue refused it.
function TrialTracker:_SendOne(k, force, paced)
    local st = sendState()
    local domain, act, data = self:_Payload(k)
    if not domain then
        dirty()[k] = nil
        return false
    end
    local sig = payloadSig(domain, act, data)
    if st.queued[k] == sig then return true end   -- already waiting in the paced queue, as it is
    if not force and st.sent[k] == sig then return false end
    if st.sent[k] ~= sig then dirty()[k] = true end
    local function done(id)
        if st.queued[k] == sig then st.queued[k] = nil end
        if not id then
            -- Not sent (Publish could not): it counts as not sent, and the next pass tries again.
            if st.sent[k] == sig then st.sent[k] = nil end
            dirty()[k] = true
            return
        end
        st.seq = (st.seq or 0) + 1
        st.sent[k], st.sentAt[k], st.sentSeq[k] = sig, GetTime(), st.seq
        remember(st.everSent, k, sig)
        if currentSig(self, k) == sig then dirty()[k] = nil end
    end
    local SS = GuildOS.SyncService
    if paced and SS.PublishPaced then
        st.queued[k] = sig
        if not SS:PublishPaced(domain, act, data, { priority = "BULK" }, done) then
            if st.queued[k] == sig then st.queued[k] = nil end
            return false, "full"
        end
        return true
    end
    done(SS:Publish(domain, act, data, { priority = "BULK" }))
    return st.sent[k] == sig
end

-- `k` when it changed: now, or at the end of its SEND_GAP window.
function TrialTracker:_Request(k, paced)
    local st = sendState()
    if st.waiting[k] then return end
    local sig = currentSig(self, k)
    if not sig then dirty()[k] = nil; return end
    if st.sent[k] == sig or st.queued[k] == sig then return end
    dirty()[k] = true
    local now, last = GetTime(), st.sentAt[k]
    if last and now - last < self.SEND_GAP then
        st.waiting[k] = true
        GuildOS.Compat.After(last + self.SEND_GAP - now, function()
            st.waiting[k] = nil
            if GuildOS:IsOfficer() and IsInGuild() then GuildOS:SafeCall(self._SendOne, self, k, false, true) end
        end)
        return
    end
    self:_SendOne(k, false, paced)
end

-- `key` given: that trial (or its tombstone), when it changed. None: every trial that changed since this session
-- last sent or received it, and every one left unsent (db.trialDirty, tombstones too), paced (the regular sync, a
-- roster pass).
function TrialTracker:BroadcastTrials(key)
    if not GuildOS:IsOfficer() then return end
    if not (GuildOS.SyncService and IsInGuild()) then return end
    local trials = GuildOS.db.trials
    if not trials then return end
    if key ~= nil then return self:_Request(key, false) end
    for k in pairs(trials) do self:_Request(k, true) end
    for k in pairs(dirty()) do if trials[k] == nil then self:_Request(k, true) end end
end

-- The answer to a sync request (a late officer's login, /gos sync): every trial and tombstone, fed into the paced
-- queue BACKFILL_CHUNK at a time so it never fills, at most once a FULL_SEND_GAP. A request inside the window gets
-- one backfill at its end (whoever asked then still gets the whole set); `now` (/gos sync, a NOW request): whenever.
TrialTracker.BACKFILL_CHUNK = 50
function TrialTracker:BackfillTrials(now)
    if not GuildOS:IsOfficer() then return end
    if not (GuildOS.SyncService and IsInGuild()) then return end
    local trials = GuildOS.db.trials
    if not trials then return end
    local st = sendState()
    if st.feeding then return end   -- one under way: this request gets it too
    local t = GetServerTime()
    if not now and st.fullAt and t - st.fullAt < self.FULL_SEND_GAP then
        if not st.fullDue then
            st.fullDue = true
            GuildOS.Compat.After(st.fullAt + self.FULL_SEND_GAP - t, function()
                st.fullDue = nil
                GuildOS:SafeCall(self.BackfillTrials, self)
            end)
        end
        return self:BroadcastTrials()
    end
    st.fullAt = t
    local list = {}
    for k in pairs(trials) do list[#list + 1] = k end
    for k in pairs(tombs()) do if trials[k] == nil then list[#list + 1] = k end end
    table.sort(list)
    st.feeding = { list = list, i = 1, seq = st.seq or 0 }
    self:_FeedBackfill()
end

function TrialTracker:_FeedBackfill()
    local st = sendState()
    local f = st.feeding
    if not f then return end
    local SS = GuildOS.SyncService
    if not (GuildOS:IsOfficer() and IsInGuild() and SS) then st.feeding = nil; return end
    local room = (SS.PACED_MAX or 400) - (SS.PacedPending and SS:PacedPending() or 0)
    local n = math.min(self.BACKFILL_CHUNK, room)
    while n > 0 and f.i <= #f.list do
        local k = f.list[f.i]
        -- Sent since this backfill began (a pass found it changed): it went as it is, not twice.
        local fresh = (st.sentSeq[k] or 0) > f.seq and st.sent[k] == currentSig(self, k)
        if not fresh then
            local ok, why = self:_SendOne(k, true, true)
            if not ok and why == "full" then break end
            n = n - 1
        end
        f.i = f.i + 1
    end
    if f.i > #f.list then st.feeding = nil; return end
    GuildOS.Compat.After((SS.PACE or 0.15) * self.BACKFILL_CHUNK, function() GuildOS:SafeCall(self._FeedBackfill, self) end)
end

-- At login, what the db holds is what the other officers were last told (live, or by this client's answers to their
-- requests): the regular sync sends what changes from here on, not every trial once a session. What was left unsent
-- (db.trialDirty) is not: the next pass sends it.
function TrialTracker:_SeedSent()
    local st = sendState()
    local d = dirty()
    for k in pairs(GuildOS.db.trials or {}) do
        if not d[k] then st.sent[k] = currentSig(self, k) end
    end
end

-- What `d` (a "set" or "drop" of `k` just received) would read as, sent by this client: what its sender holds. Worked
-- out before the merge, which may keep the received table itself and write into it.
function TrialTracker:_HeardSig(k, act, d)
    local chan = officerChannel()
    local domain = chan and "trial" or "trialg"
    if act == "set" then
        local body = d.t
        if domain == "trialg" then
            body = {}
            for f, v in pairs(d.t) do if f ~= "notes" then body[f] = v end end
        end
        return payloadSig(domain, act, { k = k, t = body })
    end
    return payloadSig(domain, act, { k = k, at = tombs()[k] == GuildOS.Finite(d.at) and d.at or false })
end

-- What was just received of `k` is what its sender holds: taken as sent, so it is never sent back for that. A merge
-- that kept something only this client had (an earlier start, more snapshots, its own mark) differs from it, and
-- goes at the next pass. `got`: what the sender holds (_HeardSig), worked out before the merge.
function TrialTracker:_Heard(k, act, d, got)
    local domain, ourAct, data = self:_Payload(k)
    if not domain or ourAct ~= act then return end
    got = got or self:_HeardSig(k, act, d)
    -- What the sender holds is what it sent: when it differs from ours, the next pass sends ours; but once only when
    -- this session already sent ours as it is (EVER_SENT): a second time, the sender heard it and kept its own, and
    -- sending it again would only start it over.
    local st = sendState()
    st.sent[k] = got
    local ours = payloadSig(domain, ourAct, data)
    if got == ours then
        dirty()[k] = nil
    elseif holds(st.everSent, k, ours) and holds(st.echoed, k, ours .. "\0" .. got) then
        st.sent[k] = ours
        dirty()[k] = nil
    else
        -- The answer is to this copy of theirs: another (the sender changed it, still without ours) gets one too.
        if holds(st.everSent, k, ours) then remember(st.echoed, k, ours .. "\0" .. got) end
        dirty()[k] = true
    end
end

-- One trial, or a tombstone, from an officer over OFFICER (SyncService checked both).
function TrialTracker:OnTrialSync(env)
    if not GuildOS:IsOfficer() or type(env) ~= "table" or type(env.data) ~= "table" then return end
    local d = env.data
    if type(d.k) ~= "string" or d.k == "" then return end
    local key = GuildOS:LocalMemberKey(d.k)   -- the sender's key, as this client's (#97)
    if env.act == "set" then
        if type(d.t) ~= "table" then return end
        self.Normalize(d.t)
        local got = self:_HeardSig(key, "set", d)
        self:Receive(key, d.t)
        self:_Heard(key, "set", d, got)
    elseif env.act == "drop" then
        local at = GuildOS.Finite(d.at)
        if not at then return end
        local held = GuildOS.db.trials[key]
        if type(held) == "table" and self.LastActivity(held) > at then return end   -- a trial newer than the prune
        GuildOS.db.trials[key] = nil
        local tb = tombs()
        tb[key] = math.max(tb[key] or 0, math.min(at, GetServerTime()))
        self:_Heard(key, "drop", d)
    else
        return
    end
    GuildOS:RefreshRosterUI()
    self:RefreshUI()
end

-- A received copy as this client holds one: notes and snapshots tables, the snapshots capped.
function TrialTracker.Normalize(incoming)
    if type(incoming.notes) ~= "table" then incoming.notes = {} end
    if type(incoming.snapshots) ~= "table" then incoming.snapshots = {} end
    TrialTracker.CapSnapshots(incoming)
end

-- A copy of one trial off the network, merged into what is held. A copy no newer than this key's tombstone is
-- dropped; a newer one (somebody put on trial again) clears the tombstone.
function TrialTracker:Receive(key, incoming)
    if type(incoming) ~= "table" then return end
    self.Normalize(incoming)
    local tb = tombs()
    if tb[key] then
        if self.LastActivity(incoming) <= tb[key] then return end
        tb[key] = nil
    end
    local existing = GuildOS.db.trials[key]
    GuildOS.db.trials[key] = type(existing) == "table" and self:Merge(existing, incoming) or incoming
end

-- The whole table, from an officer on a client before audit N5 (CommSystem's "TR", over GUILD: it checked the
-- sender is an officer and the channel GUILD, issue #78). Read so their trials are not lost; never sent any more.
function TrialTracker:HandleIncoming(data)
    if not GuildOS:IsOfficer() then return end

    local LibSerialize = LibStub("GuildOS-LibSerialize")
    local ok, incomingTrials = LibSerialize:Deserialize(data)
    if not ok or type(incomingTrials) ~= "table" then return end

    if not GuildOS.db.trials then GuildOS.db.trials = {} end

    for incomingKey, incoming in pairs(incomingTrials) do
        if type(incomingKey) == "string" then
            self:Receive(GuildOS:LocalMemberKey(incomingKey), incoming)   -- the sender's key, as this client's (#97)
        end
    end

    -- Refresh UI if open
    GuildOS:RefreshRosterUI()
    self:RefreshUI()
end

-- A tie between two copies (the same start, or the same last activity): the one whose fields, notes aside (both
-- sides keep the notes of both), write out first. Both officers' clients pick the same one whichever copy each
-- held, so they end with the same trial and neither sends its own back to the other forever (before, each kept its
-- own: two officers' own `leftAt` or `resolvedBy` went back and forth every pass).
local function noteless(t)
    local out = {}
    local body = {}
    for f, v in pairs(t) do if f ~= "notes" then body[f] = v end end
    sigOf(body, out)
    return table.concat(out)
end
local function tieFirst(a, b) return noteless(a) < noteless(b) end

-- The trial to keep when two copies of one meet; the notes of both are always kept (audit N4). Both undecided
-- ("trial" or "expired"): the earlier start and the longer snapshots, so a second officer whose catch-up started
-- the same person's trial later neither restarts it nor drops what was written (#249). A decided copy (approved
-- or denied) against an undecided one: the decision, whatever notes came after it, so a late note from one
-- officer never undoes another's approval; only a trial an officer started by hand after the decision (the member
-- came back and was put on trial again) beats it. Both decided: the more recent activity (start, last note or decision). On receipt
-- and in the stored-key migration (#97).
function TrialTracker:Merge(existing, incoming)
    local eu, iu = self:IsUnresolved(existing), self:IsUnresolved(incoming)
    if eu and iu then
        local es, is = tonumber(existing.startDate) or 0, tonumber(incoming.startDate) or 0
        local keep, other = existing, incoming
        -- On a tie the winner is whichever writes out first: the same on every client, and it means nothing else.
        if is < es or (is == es and tieFirst(incoming, existing)) then keep, other = incoming, existing end
        self:MergeNotes(keep, other)
        if type(other.snapshots) == "table" and (type(keep.snapshots) ~= "table" or #other.snapshots > #keep.snapshots) then
            keep.snapshots = other.snapshots
        end
        -- Same start, both marked left (each client writes its own clock's time): the earlier, on both sides.
        local kl, ol = tonumber(keep.leftAt), tonumber(other.leftAt)
        if is == es and kl and ol and ol < kl then keep.leftAt = other.leftAt end
        return keep
    end
    local function decided(t) return t.status == self.STATUS.APPROVED or t.status == self.STATUS.DENIED end
    local open, done = (eu and existing) or (iu and incoming), (eu and incoming) or (iu and existing)
    if open and decided(done) then
        local decidedAt = tonumber(done.resolvedDate) or tonumber(done.startDate) or 0
        local keep, other = done, open
        -- An automatic copy never does (an officer whose client missed the decision started it), whatever its start.
        if open.sponsor ~= self.AUTO_SPONSOR and (tonumber(open.startDate) or 0) > decidedAt then keep, other = open, done end
        self:MergeNotes(keep, other)
        return keep
    end
    local it, et = self.LastActivity(incoming), self.LastActivity(existing)
    local keep, other = existing, incoming
    -- A tie: the same deterministic, meaningless pick (tieFirst), so both clients keep the same copy.
    if it > et or (it == et and tieFirst(incoming, existing)) then keep, other = incoming, existing end
    self:MergeNotes(keep, other)
    if it == et and type(other.snapshots) == "table" and type(keep.snapshots) == "table" and #other.snapshots > #keep.snapshots then
        keep.snapshots = other.snapshots
    end
    return keep
end

-- Merge notes from incoming into existing, avoiding duplicates
function TrialTracker:MergeNotes(existing, incoming)
    if type(incoming.notes) ~= "table" or #incoming.notes == 0 then return end
    if type(existing.notes) ~= "table" then existing.notes = {} end

    -- Build a set of existing note signatures (author+timestamp)
    local seen = {}
    for _, note in ipairs(existing.notes) do
        if type(note) == "table" then seen[(note.author or "") .. ":" .. (note.timestamp or 0)] = true end
    end

    for _, note in ipairs(incoming.notes) do
        local sig = type(note) == "table" and ((note.author or "") .. ":" .. (note.timestamp or 0))
        if sig and not seen[sig] then
            table.insert(existing.notes, note)
            seen[sig] = true
        end
    end

    -- Re-sort notes by timestamp (anything that is not a note sorts first, as time 0)
    local function at(n) return type(n) == "table" and tonumber(n.timestamp) or 0 end
    -- Equal times by author, then text: table.sort is not stable, and two clients must end in the same order.
    local function str(n, f) return type(n) == "table" and tostring(n[f] or "") or "" end
    table.sort(existing.notes, function(a, b)
        local ta, tb = at(a), at(b)
        if ta ~= tb then return ta < tb end
        local aa, ab = str(a, "author"), str(b, "author")
        if aa ~= ab then return aa < ab end
        return str(a, "text") < str(b, "text")
    end)
end
