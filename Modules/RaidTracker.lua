----------------------------------------------------------------------
-- Guild OS - Raid Attendance Tracker
-- Tracks raid attendance, logs raid sessions, computes attendance %
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local C_Timer = GuildOS.Timer or C_Timer   -- timed by /gos debug spikes (Core/Core.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local RaidTracker = {}
GuildOS.RaidTracker = RaidTracker
local L = GuildOS.L

local _mergeDebounceTimer = nil  -- debounce handle for post-broadcast dedup

-- The saved sessions, or an empty set while the Raid tracker is switched off and its db was never
-- made: a getter asked then (the roster, the export, a peer's broadcast) answers nothing (feature-off).
local NO_SESSIONS = setmetatable({}, { __newindex = function() end })
local function savedSessions()
    local rt = GuildOS.db and GuildOS.db.raidTracker
    return rt and rt.sessions or NO_SESSIONS
end

-- TBC Raid instance IDs
--
-- On Anniversary this table is also the gate (RaidTracker:IsTracked): a session only opens
-- for an id it knows, so a raid missing from here is a raid the addon records nothing about.
-- WoW: Forever tracks every raid instead (issue #90).
-- Zul'Aman was missing, and every ZA night was therefore invisible — no presence,
-- no encounters, no session at all — while the website listed it in its catalogue
-- and waited.
RaidTracker.RAID_INSTANCES = {
    [532]  = "Karazhan",
    [544]  = "Magtheridon",
    [565]  = "Gruul's Lair",
    [548]  = "Serpentshrine Cavern",
    [550]  = "Tempest Keep",
    [568]  = "Zul'Aman",
    [534]  = "Hyjal Summit",
    [564]  = "Black Temple",
    [580]  = "Sunwell Plateau",
    [509]  = "AQ20",
    [531]  = "AQ40",
    [533]  = "Naxxramas",
    [309]  = "Zul'Gurub",
    [469]  = "BWL",
    [409]  = "Molten Core",
}

-- The same places, by the website's key rather than by name.
--
-- Names are how a session used to be matched to a planned raid, and it was a
-- string comparison across two codebases: "Magtheridon" here against
-- "Magtheridon's Lair" there was enough to lose a night. Keys are shared
-- deliberately, they are short, and neither side ever translates them.
--
-- Only the ones the site plans: TBC's nine and Midnight's four, by map id (the eighth
-- answer of GetInstanceInfo; retail's names arrive in the player's language, issue #182).
-- A vanilla raid has no key because the site has no catalogue entry for it, and stamping
-- one would be inventing a raid.
RaidTracker.RAID_KEYS = {
    [532] = "kara",
    [544] = "mag",
    [565] = "gruul",
    [548] = "ssc",
    [550] = "tk",
    [568] = "za",
    [534] = "hyjal",
    [564] = "bt",
    [580] = "swp",
    [2912] = "midnight-voidspire",  -- The Voidspire
    [2939] = "midnight-dreamrift",  -- The Dreamrift
    [2913] = "midnight-queldanas",  -- March on Quel'Danas
    [3004] = "midnight-abyss",      -- The Venomous Abyss
}

-- WoW: Forever's raids, by map id and the site's key (packages/wow, forever.ts), apart from the table
-- above: Forever reuses Classic's map ids, and 534 there must never be stamped as TBC's Hyjal (issue
-- #291). Barrow Deeps and Forever's Hyjal Summit are the live client's own maps (`Map`, build
-- 1.60.1.71542, issue #690); a night in any other map goes up with no raidId, which the site matches
-- by the instance's name as it always has.
RaidTracker.FOREVER_RAID_KEYS = {
    [249]  = "forever-onyxia",
    [3052] = "barrow-deeps",   -- The Barrow Deeps
    [2981] = "forever-hyjal",  -- Hyjal Summit
}

-- This game's own table of the two above.
local function raidKeys(self)
    local client = GuildOS.Client
    if client and not client.isAnniversary and not client.isRetail then return self.FOREVER_RAID_KEYS end
    return self.RAID_KEYS
end

-- The site's key for the instance the game put this character in, in this game's own table.
function RaidTracker:RaidKeyOf(instanceID)
    return raidKeys(self)[instanceID]
end

-- Whether this client can ever stamp a session with the site's `key`: some map id of its table gives it.
-- A raid whose map id nobody has yet cannot, and its nights never match.
function RaidTracker:MakesKey(key)
    if type(key) ~= "string" then return false end
    for _, k in pairs(raidKeys(self)) do
        if k == key then return true end
    end
    return false
end

-- Raids that count for attendance (25-man progression)
RaidTracker.RAID_25MAN = {
    [544] = true,  -- Magtheridon's Lair
    [565] = true,  -- Gruul's Lair
    [548] = true,  -- Serpentshrine Cavern
    [550] = true,  -- Tempest Keep
    [534] = true,  -- Hyjal Summit
    [564] = true,  -- Black Temple
    [580] = true,  -- Sunwell Plateau
}

-- Whether a raid counts for progression attendance (the "25-man" figures). Anniversary: the
-- 25-player raids above, by instance id. WoW: Forever: by the size the game gave on the way in
-- (`size`, a session's maxPlayers), 10 and up: every raid (issue #90). It was 20 and up, TBC's rule,
-- where the 10s were side content; Forever's 10 is Barrow Deeps, a tier raid of its own (#321).
-- Forever's ids are not known until its raids open, and a size needs no list: the raids of
-- 9 December count on the day, and so does every tier after.
RaidTracker.FOREVER_PROGRESSION_SIZE = 10
-- Retail (ADR-0026): what counts is the difficulty, and every one tracked is progression. Normal,
-- Heroic and Mythic; Raid Finder, timewalking and the legacy sizes are not tracked at all. Each with
-- the letter a session shows (issue #177).
RaidTracker.RETAIL_TRACKED = { [14] = "N", [15] = "H", [16] = "M" }
local function isRetail() return GuildOS.Client and GuildOS.Client.isRetail end

-- Retail by the session's `difficulty`: a night with none (relayed by an addon before issue #177)
-- does not count, as on guildos.me (issue #182).
function RaidTracker:Is25Man(instanceID, size, difficulty)
    if isRetail() then return self.RETAIL_TRACKED[tonumber(difficulty)] ~= nil end
    if GuildOS.Client and not GuildOS.Client.isAnniversary then
        return (tonumber(size) or 0) >= self.FOREVER_PROGRESSION_SIZE
    end
    return self.RAID_25MAN[instanceID] == true
end

-- How many people the busiest snapshot of a night must hold for it to count as a progression night:
-- 10, or half the raid's size where that is fewer. Three guildmates looking around Onyxia's Lair for
-- a quarter of an hour are not a night the whole core missed. A size nobody gave asks for 10.
RaidTracker.PROGRESSION_MIN_PEOPLE = 10
function RaidTracker:MinProgressionPeople(size)
    local n = tonumber(size) or 0
    if n > 0 then return math.min(self.PROGRESSION_MIN_PEOPLE, math.ceil(n / 2)) end
    return self.PROGRESSION_MIN_PEOPLE
end

-- The most people one snapshot of a session saw. A session kept before the peak was recorded, or
-- relayed by an officer's older addon, answers with everyone who passed through (`players`), never
-- fewer than it had: a night that counted before still counts.
function RaidTracker:PeakOf(session)
    if type(session) ~= "table" then return 0 end
    local roll = session.roll
    local hasSnaps = type(session.snapshots) == "table" and #session.snapshots > 0
    local legacyRoll = type(roll) == "table" and roll.peak == nil and (tonumber(roll.n) or 0) > 0
    local peak = tonumber(self:RollUp(session).peak) or 0
    if (hasSnaps or type(roll) == "table") and not legacyRoll then return peak end
    local told = tonumber(session.peak)   -- what the relaying officer's client counted
    if not told then told = self:CountTable(type(session.players) == "table" and session.players or {}) end
    return math.max(peak, told)
end

-- Whether a session is a progression night: a raid that counts (Is25Man) whose busiest snapshot was
-- full enough (MinProgressionPeople).
function RaidTracker:IsProgressionNight(session)
    if type(session) ~= "table" then return false end
    if not self:Is25Man(session.instanceID, session.size, session.difficulty) then return false end
    return self:PeakOf(session) >= self:MinProgressionPeople(session.size)
end

-- Whether a raid instance is tracked at all: on Anniversary the ones RAID_INSTANCES knows, on
-- WoW: Forever every raid, whose ids nobody has yet (issue #90); on retail by difficulty.
function RaidTracker:IsTracked(instanceID, difficultyID)
    if isRetail() then return self.RETAIL_TRACKED[difficultyID] ~= nil end
    if GuildOS.Client and not GuildOS.Client.isAnniversary then return true end
    return self.RAID_INSTANCES[instanceID] ~= nil
end

-- The words that say "players" after the 25 in each locale's label, so retail's label names the
-- difficulties and no size: "25 jogadores" is "N/H/M", never "N/H/M jogadores" (issue #177).
-- Italian, a retail-only client, says "25 giocatori" (#186).
local SIZE_WORDS = { "%-man", "er", " jogadores", " jugadores", " joueurs", " giocatori", " чел%.", " ?인", " ?人" }

-- A "25-man" label as this game says it: unchanged on Anniversary, "10+" on WoW: Forever, where
-- every raid counts (issues #90, #321), the difficulties on retail. It
-- works on the translated text, which every locale writes with the digits ("25er", "25 jogadores",
-- "à 25").
function RaidTracker:ProgLabel(text)
    if isRetail() and type(text) == "string" then
        for _, word in ipairs(SIZE_WORDS) do text = text:gsub("25" .. word, "N/H/M") end
        return (text:gsub("25", "N/H/M"))
    end
    if GuildOS.Client and not GuildOS.Client.isAnniversary and type(text) == "string" then
        return (text:gsub("25%-man", "10+ man"):gsub("25", "10+"))
    end
    return text
end

-- The letter of a session's retail difficulty, "N", "H" or "M"; nil anywhere else (issue #177).
function RaidTracker:DifficultyLabel(session)
    return type(session) == "table" and self.RETAIL_TRACKED[session.difficulty] or nil
end

RaidTracker.currentRaid = nil
RaidTracker.trackingActive = false
RaidTracker.snapshotTimer = nil
RaidTracker.endTimer = nil       -- grace-period timer before ending a session
RaidTracker.currentGroupTag = ""  -- active raid group tag (e.g. "Core 1"); saved in DB

-- Attendance penalty weights
RaidTracker.PENALTIES = {
    LATE       = 10,  -- arrived after first snapshot
    LEFT_EARLY = 10,  -- absent from last snapshot
    NO_CONSUMES = 10, -- no consumables during raid
}
-- Max score per lockout = 100, penalties subtract from it

-- The weights a raid of this group is scored with: its core's, else the guild's (issue #55).
-- PENALTIES above are only the defaults; every screen and the score read this.
function RaidTracker:GetPenalties(groupTag)
    return (GuildOS.CoreManager and GuildOS.CoreManager:GetPenalties(groupTag or "")) or self.PENALTIES
end

-- The weekly raid reset of each region, as a moment it happened: the client's own
-- Cfg_Regions.Raidorigin, rows 1 to 4, the same in retail 12.1.5.70448 and 70529, WoW: Forever
-- 1.60.1.70450 and 70532 and TBC Anniversary 2.5.6.70006 (wago.tools/db2/Cfg_Regions, read on
-- 22 Oct 2026). Every reset since is that moment plus whole weeks, in UTC. The week used to start
-- on Tuesday 00:00 UTC, which put a Monday-night raid in Brasília, after 21:00, and a Tuesday-night
-- raid in Europe in the week after their own (guildos-web#199). guildos.me keeps the same table (its
-- packages/wow/src/reset.ts), and tools/attendance-parity.lua holds the two together.
RaidTracker.RESET_ORIGIN = {
    us = 1127228400,  -- Tuesday 20 Sep 2005, 15:00 UTC: the Americas, and Oceania with them
    kr = 1135810800,  -- Wednesday 28 Dec 2005, 23:00 UTC: Thursday 08:00 in Seoul
    eu = 1135742400,  -- Wednesday 28 Dec 2005, 04:00 UTC
    tw = 1135810800,  -- Wednesday 28 Dec 2005, 23:00 UTC: Thursday 07:00 in Taipei
}
local WEEK_SECS = 7 * 86400

-- The origin of this client's region; the Americas' when the client does not say (China, a test
-- client), which is also what guildos.me falls back to.
function RaidTracker:ResetOrigin()
    local region = GuildOS.Compat and GuildOS.Compat.Region and GuildOS.Compat.Region()
    return self.RESET_ORIGIN[region] or self.RESET_ORIGIN.us
end

----------------------------------------------------------------------
-- The lockout week a server timestamp falls in: two nights with one number share a lockout.
-- Counted from the region's weekly reset (guildos-web#199). Every place that buckets lockouts or
-- groups sessions by week asks this.
----------------------------------------------------------------------
function RaidTracker:GetWeekNum(timestamp)
    return math.floor(((timestamp or 0) - self:ResetOrigin()) / WEEK_SECS)
end

-- The moment a week from GetWeekNum starts: its region's reset.
function RaidTracker:WeekStart(weekNum)
    return self:ResetOrigin() + weekNum * WEEK_SECS
end

-- /gos selftest: the table against the client's own count of the seconds to the weekly reset,
-- where the client has one. A cross-check, never the source: the week is the table's (guildos-web#199).
function RaidTracker:_RegisterTests()
    if not GuildOS.SelfTest then return end
    GuildOS.SelfTest:Register("raidtracker.weekly_reset", function()
        local left = GuildOS.Compat.SecondsUntilWeeklyReset()
        if not left then return true end
        local now = GetServerTime()
        local gap = self:WeekStart(self:GetWeekNum(now) + 1) - (now + left)
        if math.abs(gap) <= 60 then return true end
        return false, string.format("the %s reset is %+.1f h off the client's", GuildOS.Compat.Region() or "us", gap / 3600)
    end)
end

-- A session's lockout: its core, its instance and its reset week; on retail its difficulty too,
-- since Normal and Heroic in one week are two lockouts, as in the game. Only a retail session has
-- a difficulty, so every other key is the one it always was. guildos.me builds the same key
-- (its lib/attendance.ts lockoutKey; issue #182).
function RaidTracker:LockoutKey(session)
    local key = (session.groupTag or "") .. "|" .. (session.instanceID or 0) .. "_" .. self:GetWeekNum(session.startTime or 0)
    local difficulty = tonumber(session.difficulty)
    return difficulty and (key .. "_d" .. difficulty) or key
end

-- A roster change's snapshot (the group events, coalesced): only while a session is tracked.
RaidTracker.ROSTER_SNAP_GAP = 30
local function rosterSnapshot()
    if RaidTracker.trackingActive then RaidTracker:TakeSnapshot("roster_change") end
end

function RaidTracker:Initialize()
    if not GuildOS.db.raidTracker then
        GuildOS.db.raidTracker = { sessions = {}, attendance = {}, currentGroupTag = "" }
    end

    -- Ensure currentGroupTag field exists (added later)
    local rtDB = GuildOS.db.raidTracker
    if rtDB.currentGroupTag == nil then rtDB.currentGroupTag = "" end
    self.currentGroupTag = rtDB.currentGroupTag

    -- Ensure deletedSessions tombstone set exists (added later)
    if rtDB.deletedSessions == nil then rtDB.deletedSessions = {} end

    -- One-time migration: detect old flat attendance structure and rebuild
    self:MigrateAttendanceIfNeeded()
    self:PruneHistory()   -- ended sessions compacted, old pug nights and tombstones gone (audit R5)
    self:_RegisterTests()

    local frame = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(frame, "ZONE_CHANGED_NEW_AREA")
    GuildOS.Compat.RegisterEvent(frame, "RAID_ROSTER_UPDATE")
    GuildOS.Compat.RegisterEvent(frame, "GROUP_ROSTER_UPDATE")
    GuildOS.Compat.RegisterEvent(frame, "ENCOUNTER_START")
    GuildOS.Compat.RegisterEvent(frame, "ENCOUNTER_END")
    GuildOS.Compat.RegisterEvent(frame, "LOOT_OPENED")   -- the boss's drops (RaidTracker:OnLootOpened)
    GuildOS.Compat.RegisterEvent(frame, "PLAYER_ENTERING_WORLD")
    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "ZONE_CHANGED_NEW_AREA" then
            RaidTracker:CheckZone()
        elseif event == "RAID_ROSTER_UPDATE" or event == "GROUP_ROSTER_UPDATE" then
            -- A raid's group fires these many times a minute (a role, an online flag, a subgroup); each snapshot
            -- is a table per raider kept in the session until it ends. At most one every ROSTER_SNAP_GAP
            -- seconds, the last change never lost (Coalesce; memory audit, memoria.md).
            if RaidTracker.trackingActive then
                GuildOS:Coalesce("raidRosterSnapshot", RaidTracker.ROSTER_SNAP_GAP, rosterSnapshot)
            end
        elseif event == "ENCOUNTER_START" then
            local encounterID, encounterName = ...
            RaidTracker:OnEncounterStart(encounterID, encounterName)
        elseif event == "ENCOUNTER_END" then
            local encounterID, encounterName, _, _, success = ...
            RaidTracker:OnEncounterEnd(encounterID, encounterName, success)
        elseif event == "LOOT_OPENED" then
            RaidTracker:OnLootOpened()
        elseif event == "PLAYER_ENTERING_WORLD" then
            -- Runs after the world fully loads; safe to access all DB data here.
            -- Merge any leftover duplicate sessions from old sessions.
            C_Timer.After(2, function()
                RaidTracker:MergeDuplicateSessions()
            end)
            -- A /reload or a login inside a raid fires no zone change: pick the session back up now,
            -- not at the next wipe, or attendance goes dark and an officer's kept core pick lapses
            -- before anything reads it (issue #99).
            C_Timer.After(1, function() RaidTracker:CheckZone() end)
            -- Only fire once per session
            frame:UnregisterEvent("PLAYER_ENTERING_WORLD")
        end
    end)

    -- Here and not on PLAYER_ENTERING_WORLD: a cold login that waits for the guild's name gets here
    -- after that event. Nothing starts a session until this is done, or it would replace the open one.
    self.resuming = true
    C_Timer.After(1, function() RaidTracker:ResumeAtLogin(15) end)
end

function RaidTracker:CheckZone()
    if self.resuming then return end   -- ResumeAtLogin asks when it is done
    local _, instanceType, difficultyID, _, _, _, _, instanceID = GetInstanceInfo()
    if instanceType == "raid" and self:IsTracked(instanceID, difficultyID) then
        -- We're inside a raid instance. On retail the same raid on another difficulty is another
        -- lockout: Heroic after Normal is a new session, never the Normal one resumed (issue #177).
        local same = self.currentRaid and self.currentRaid.instanceID == instanceID
            and (not isRetail() or self.currentRaid.difficulty == tonumber(difficultyID))
        -- Another difficulty of the same raid: an officer's core pick, made in the raid or on the
        -- run-back, carries over to the new session, as after a /reload (issue #177).
        local rtDB = GuildOS.db.raidTracker
        local pick = rtDB and rtDB.corePick
        local keep = not same and self.currentRaid and self.currentRaid.instanceID == instanceID
            and (self.gracePick or (type(pick) == "table" and pick.instanceID == instanceID and pick.tag)) or nil
        if self.endTimer then
            -- There was a pending end-of-session timer
            if same then
                -- Same raid: cancel the pending end and resume
                self.endTimer:Cancel()
                self.endTimer = nil
                GuildOS:Print(L["|cffFFAA00Raid resumed — session continuing.|r"])
                if self.gracePick then   -- picked on the run-back: this raid's, now it is back (issue #99)
                    local name = self.gracePick
                    self.gracePick = nil
                    self:PickCore(name)
                    self:SayPicked()
                end
                self:TakeSnapshot("raid_resumed")
                return
            else
                -- Different raid: end the old session immediately then start new. Asked before the
                -- timer is cleared: the group here is not the old session's (issue #183).
                local away = self:ElsewhereInGrace()
                self.endTimer:Cancel()
                self.endTimer = nil
                self:EndSession(away)
            end
        elseif isRetail() and self.trackingActive and not same then
            self:EndSession()
        end
        if keep and rtDB then
            rtDB.corePick = { instanceID = instanceID, tag = keep, char = GuildOS.Compat.PlayerName(), at = GetServerTime() }
        end
        if not self.trackingActive then
            self:StartSession(instanceID)
        end
    else
        -- Outside any tracked raid instance
        if self.trackingActive and not self.endTimer then
            -- Start a 20-minute grace period before actually ending the session.
            -- This covers wipes (zone to graveyard + run back) and short DCs.
            GuildOS:Print(L["|cffFFAA00Left raid zone — session ends in 20 min if you don't return.|r"])
            self.endTimer = C_Timer.NewTimer(1200, function()
                -- Where the twenty minutes ran out, asked while the grace still stands (issue #183).
                local away = RaidTracker:ElsewhereInGrace()
                self.endTimer = nil
                RaidTracker:EndSession(away)
            end)
        end
    end
end

-- How long an officer's pick outlives its session's last snapshot: long enough for a /reload or a
-- disconnect to find it, never long enough to reach another raid (issue #99).
local PICK_HOLD = 1800

function RaidTracker:StartSession(instanceID)
    -- The name and size the game gives: a Forever raid is in no list here (issue #90).
    local zoneName, _, difficultyID, difficultyName, maxPlayers = GetInstanceInfo()
    -- On WoW: Forever the game's own name first: its map ids are Classic's, and the TBC/vanilla table
    -- here could name a Forever raid wrongly.
    local raidName
    if GuildOS.Client and GuildOS.Client.game == "FOREVER" and type(zoneName) == "string" and zoneName ~= "" then
        raidName = zoneName
    end
    raidName = raidName or self.RAID_INSTANCES[instanceID] or zoneName or L["Unknown"]
    local now = GetServerTime()

    -- Which planned raid this is, if the site planned one.
    --
    -- Stamped now rather than worked out later: "what was booked for tonight" has a clean
    -- answer at 21:03 and a murky one three days after, when the website has to guess from
    -- an instance name and a clock. It is a hint, not a claim — the site verifies the raid
    -- belongs to this guild before believing any of it.
    local raidId
    local key = self:RaidKeyOf(instanceID)
    if key and GuildOS.CompanionImport then
        GuildOS:SafeCall(function()
            -- On retail a raid planned on another difficulty is another night (issue #182).
            raidId = GuildOS.CompanionImport:RaidFor(key, now, isRetail() and tonumber(difficultyID) or nil)
        end)
    end

    -- A new raid: which core it is gets asked again, unless this character picked one inside this
    -- instance moments ago and a /reload or a disconnect started the session over (issue #99).
    self.coreSettled, self.coreAnnounced, self.gracePick = nil, nil, nil
    local rtDB = GuildOS.db.raidTracker
    local pick = rtDB and rtDB.corePick
    local kept = type(pick) == "table" and pick.instanceID == instanceID and pick.char == GuildOS.Compat.PlayerName()
        and now - (tonumber(pick.at) or 0) <= PICK_HOLD
    if kept then
        self:SetGroupTag(pick.tag)
        self.coreSettled = true
    elseif rtDB then
        rtDB.corePick = nil
    end

    self.trackingActive = true
    self.currentRaid = {
        instanceID = instanceID,
        name = raidName,
        size = (tonumber(maxPlayers) or 0) > 0 and tonumber(maxPlayers) or nil,   -- Is25Man on Forever (#90)
        difficulty = isRetail() and tonumber(difficultyID) or nil,                -- what counts on retail
        raidId = raidId,
        groupTag = self:GetCurrentGroup(),  -- tag this session with the active group
        startTime = now,
        endTime = nil,
        snapshots = {},
        encounters = {},
        players = {},
    }
    if rtDB then   -- this very table: whatever a /reload finds is the session as it stood (issue #170)
        rtDB.openSession, rtDB.openChar = self.currentRaid, GuildOS.Compat.PlayerName()
    end
    -- On Forever the size is what decides whether the night counts, so it is said (issue #90).
    local said = raidName
    -- Midnight may keep the name secret, and a secret is never compared or joined (issue #177).
    if isRetail() and type(difficultyName) == "string" and not GuildOS.Compat.IsSecret(difficultyName)
        and difficultyName ~= "" then
        said = raidName .. " (" .. difficultyName .. ")"
    elseif GuildOS.Client and not GuildOS.Client.isAnniversary and self.currentRaid.size then
        said = raidName .. " (" .. self.currentRaid.size .. ")"
    end
    GuildOS:Print(L["Raid tracking started: |cffFFD700"] .. said .. "|r")
    if kept then self:SayPicked() end
    self:TakeSnapshot("session_start")
    self:StartSnapshots()
end

-- Periodic snapshots every 5 minutes
function RaidTracker:StartSnapshots()
    self.snapshotTimer = GuildOS.Compat.NewTicker(300, function()
        if self.trackingActive then
            self:TakeSnapshot("periodic")
        end
    end)
end

-- How long a night in progress can be picked back up after its last snapshot: the grace period
-- plus the five minutes that snapshot can be old.
local OPEN_HOLD = 1500

-- A session used to be saved only when it ended, so a /reload or a logout lost all it had noted
-- (issue #170). It now sits in the saved table while it runs. Back in time, on the same character,
-- it goes on, and CheckZone gives it its grace if this is outside the raid. Otherwise it ends where
-- its last snapshot left it: another raid, a later day or an alt are no part of that night.
function RaidTracker:ReopenSession()
    local rtDB = GuildOS.db.raidTracker
    local open = rtDB and rtDB.openSession
    if type(open) ~= "table" or self.currentRaid then return end
    self.currentRaid, self.trackingActive = open, true
    local last = open.snapshots[#open.snapshots]
    local lastAt = last and last.time or open.startTime
    -- A boss pulled before the /reload and still going keeps its row for ENCOUNTER_END; any other is
    -- over, or the next pull of that boss would read as the same fight.
    if not GuildOS.Compat.IsEncounterInProgress() then
        for _, enc in ipairs(open.encounters) do enc.endTime = enc.endTime or lastAt end
    end
    local _, instanceType, difficultyID, _, _, _, _, instanceID = GetInstanceInfo()
    local elsewhere = instanceType == "raid" and (instanceID ~= open.instanceID
        or (open.difficulty ~= nil and tonumber(difficultyID) ~= open.difficulty))
    if elsewhere or rtDB.openChar ~= GuildOS.Compat.PlayerName() or GetServerTime() - lastAt > OPEN_HOLD then
        local pick = rtDB.corePick   -- StartSession judges it, as after any /reload (#99, #177)
        self:EndSession(true, lastAt)
        rtDB.corePick = pick
        return
    end
    self.coreSettled = rtDB.corePick ~= nil or #open.encounters > 0 or nil
    -- A core picked on the run-back was this session's only in memory (gracePick).
    local active = self:GetCurrentGroup()
    if active ~= (open.groupTag or "") then
        if instanceType == "raid" then
            self:PickCore(active)
            self:SayPicked()
        else
            self.gracePick = active
        end
    end
    self:StartSnapshots()
    GuildOS:Print(L["|cffFFAA00Raid resumed — session continuing.|r"])
    if instanceType == "raid" then self:TakeSnapshot("raid_resumed") end
end

-- Whether a session that ends here was a guild's asks who is in the guild, and a second after a
-- login the roster may not be here yet: an open session waits for it, two seconds at a time.
function RaidTracker:ResumeAtLogin(tries)
    if GuildOS.db.raidTracker.openSession and tries > 0 and not GuildOS:WholeRoster() then
        C_Timer.After(2, function() RaidTracker:ResumeAtLogin(tries - 1) end)
        return
    end
    self.resuming = nil
    self:ReopenSession()
    self:CheckZone()
end

function RaidTracker:IsGuildRaid(session)
    local myGuild = GetGuildInfo("player")
    if not myGuild then return false end

    -- Who is in the guild is the roster's answer, never db.members (audit R2): a pug inspected or
    -- heard once has a record there too. On retail by the whole key, since a guildmate's namesake on
    -- another connected realm is not one (issue #184); elsewhere by the name.
    local retail = GuildOS.Client.isRetail
    local onRoster = {}
    for i = 1, GetNumGuildMembers() or 0 do
        local fullName = GetGuildRosterInfo(i)
        if fullName then
            onRoster[retail and GuildOS:KeyOfRosterName(fullName) or (fullName:match("^([^-]+)") or fullName)] = true
        end
    end

    local total = 0
    local guildCount = 0
    for key in pairs(session.players or {}) do
        total = total + 1
        if onRoster[retail and key or (key:match("^([^-]+)") or key)] then guildCount = guildCount + 1 end
    end

    if total == 0 then return false end
    -- Require at least 50% guild members
    return (guildCount / total) >= 0.5
end

-- End the current session and save it. `away` (retail, ElsewhereInGrace when the grace ran out or another
-- raid began; ReopenSession): the group this client stands in is not the session's, so no last snapshot of
-- it (issue #183). `at`: when it ended, if that was not now.
function RaidTracker:EndSession(away, at)
    if not self.currentRaid then return end
    -- An officer's pick is its session's: the next raid is asked afresh (issue #99).
    self.gracePick = nil
    if GuildOS.db.raidTracker then
        GuildOS.db.raidTracker.corePick, GuildOS.db.raidTracker.openSession = nil, nil
    end

    if not away then self:TakeSnapshot("session_end") end
    local endTime = at or GetServerTime()
    self.currentRaid.endTime = endTime
    self.currentRaid.duration = endTime - (self.currentRaid.startTime or endTime)
    self.trackingActive = false

    if self.snapshotTimer then
        self.snapshotTimer:Cancel()
        self.snapshotTimer = nil
    end

    -- Discard sessions shorter than 10 minutes (likely disconnects / quick zone-ins)
    local MIN_SESSION_DURATION = 600
    if self.currentRaid.duration < MIN_SESSION_DURATION then
        GuildOS:Print(string.format(L["|cffFFAA00Raid session discarded (too short: %ds < %ds).|r"],
            self.currentRaid.duration, MIN_SESSION_DURATION))
        self.currentRaid = nil
        return
    end

    -- Save session
    local sessionID = self.currentRaid.startTime
    GuildOS.db.raidTracker.sessions[sessionID] = self.currentRaid
    self:TotalsChanged()

    -- Only count attendance if this was a guild raid (≥50% guild members)
    if self:IsGuildRaid(self.currentRaid) then
        self.currentRaid.isGuildRaid = true
        -- Rebuild from scratch so lockout-dedup logic always applies
        self:RebuildAttendanceFromSessions()
        -- The points a raid night gives beyond its bosses: on time, to the end, the raid (issue #309).
        if GuildOS.Points and GuildOS.Points.OnRaidEnd then GuildOS.Points:OnRaidEnd(self.currentRaid) end
    else
        self.currentRaid.isGuildRaid = false
        GuildOS:Print(L["|cffFF9900Raid ended — less than 50% guild members, attendance not counted.|r"])
    end

    GuildOS:Print(L["Raid tracking ended: |cffFFD700"] .. self.currentRaid.name .. "|r")
    -- The night's guests leave with it, but those marked to stay (issue #340).
    if GuildOS.CoreManager and GuildOS.CoreManager.EndNight then
        GuildOS:SafeCall(GuildOS.CoreManager.EndNight, GuildOS.CoreManager, self.currentRaid.groupTag, self.currentRaid)
    end
    -- Its attendance is built: the snapshots give way to their roll-up, and old history goes (audit R5).
    local ended = self.currentRaid
    self.currentRaid = nil
    self:CompactSession(ended)
    self:PruneHistory()

    -- Broadcast updated raid data to all officer clients
    C_Timer.After(1, function()
        RaidTracker:BroadcastRaidData()
    end)
end

-- Retail: whether this client, while the session waits out its grace, stands in another instance or in
-- the session's raid on another difficulty (Raid Finder queued after the guild's Heroic, a dungeon). That
-- group and those bosses are not the session's (issue #183). The open world is the run-back, still the
-- raid's group, as before; Forever and Anniversary never ask.
function RaidTracker:ElsewhereInGrace()
    local session = self.currentRaid
    if not (isRetail() and self.endTimer and session) then return false end
    local _, instanceType, difficultyID, _, _, _, _, instanceID = GetInstanceInfo()
    if instanceType == "none" then return false end
    return instanceID ~= session.instanceID
        or (session.difficulty ~= nil and tonumber(difficultyID) ~= session.difficulty)
end

function RaidTracker:TakeSnapshot(reason)
    if not self.currentRaid or self:ElsewhereInGrace() then return end

    local members = {}
    local numMembers = GetNumGroupMembers()
    if numMembers == 0 then return end

    local isRaid = IsInRaid()
    for i = 1, numMembers do
        local unit = isRaid and ("raid" .. i) or ("party" .. i)
        -- I am added below under my whole name; my raid unit may carry only the first (issue #26).
        if UnitExists(unit) and not GuildOS.Compat.IsPlayer(unit) then
            -- The whole name: on WoW: Forever a unit may answer its surname apart (issue #26).
            local name, realm, classFile = GuildOS.Compat.UnitWholeName(unit)
            if name then
                local key = GuildOS:GetPlayerKey(name, realm)
                members[key] = {
                    name = name,
                    class = classFile or "UNKNOWN",
                    online = UnitIsConnected(unit),
                    hasConsumes = self:CheckPlayerConsumes(unit, key),
                }
                self.currentRaid.players[key] = true
            end
        end
    end

    -- Include self
    local myName = GuildOS.Compat.PlayerName()
    local myKey = GuildOS:GetPlayerKey(myName)
    -- Who leads the raid now: whose client pays what the raid's end gives (Points:RaidEndPayer). Kept
    -- from the last snapshot that saw one, since the raid is often disbanded before the session closes.
    if isRaid and UnitIsGroupLeader then
        local mine = UnitIsGroupLeader("player")
        if not GuildOS.Compat.IsSecret(mine) and mine then
            self.currentRaid.leader = myKey
        else
            for i = 1, numMembers do
                local unit = "raid" .. i
                local leads = UnitExists(unit) and UnitIsGroupLeader(unit)
                if not GuildOS.Compat.IsSecret(leads) and leads and not GuildOS.Compat.IsPlayer(unit) then
                    local name, realm = GuildOS.Compat.UnitWholeName(unit)
                    if name then self.currentRaid.leader = GuildOS:GetPlayerKey(name, realm) end
                    break
                end
            end
        end
    end
    members[myKey] = {
        name = myName,
        class = select(2, UnitClass("player")),
        online = true,
        hasConsumes = self:CheckPlayerConsumes("player", myKey),
    }
    self.currentRaid.players[myKey] = true

    table.insert(self.currentRaid.snapshots, {
        time = GetServerTime(),
        reason = reason,
        members = members,
        count = self:CountTable(members),
    })
    -- A size the game had not given at the start is read again while in the same raid (#90),
    -- before the detection, which tells a raid's format by it (#132).
    if not self.currentRaid.size then
        local _, _, _, _, maxPlayers, _, _, id = GetInstanceInfo()
        if id == self.currentRaid.instanceID and (tonumber(maxPlayers) or 0) > 0 then
            self.currentRaid.size = tonumber(maxPlayers)
        end
    end
    GuildOS:SafeCall(self.DetectCore, self, members, reason)   -- after the snapshot is kept (issue #99)
    local pick = GuildOS.db.raidTracker and GuildOS.db.raidTracker.corePick
    if type(pick) == "table" and pick.instanceID == self.currentRaid.instanceID and pick.char == myName then
        pick.at = GetServerTime()   -- the pick lives as long as its raid does
    end
end

----------------------------------------------------------------------
-- Whether a raider has their flask (or TBC's battle elixir) and food at this snapshot: the
-- checker's verdict, true or false, and on retail nil when the client could not read it (issue
-- #187). Where the game has no checker (WoW: Forever), true: nobody is docked for what is not read.
----------------------------------------------------------------------
function RaidTracker:CheckPlayerConsumes(unit, key)
    if not GuildOS.ConsumableChecker then return true end
    return GuildOS.ConsumableChecker:RaidVerdict(unit, key)
end

-- A boss name the client keeps secret (Midnight's Secret Values, ADR-0026) can be passed along but not
-- read: concatenated it raises, stored it would raise wherever it is shown. It is kept as nothing.
local function readableName(name)
    if GuildOS.Compat.IsSecret(name) then return nil end
    return name
end

function RaidTracker:OnEncounterStart(encounterID, encounterName)
    if not self.currentRaid or self:ElsewhereInGrace() then return end
    encounterName = readableName(encounterName)
    self:TakeSnapshot("encounter_start")
    -- Guard: ignore duplicate ENCOUNTER_START for the same fight (can fire twice
    -- on some TBC bosses such as Magtheridon due to phase transitions).
    for _, enc in ipairs(self.currentRaid.encounters) do
        if enc.id == encounterID and enc.endTime == nil then
            return  -- already tracking this encounter
        end
    end
    table.insert(self.currentRaid.encounters, {
        id        = encounterID,
        name      = encounterName,
        startTime = GetServerTime(),
        endTime   = nil,
        success   = nil,
    })
end

function RaidTracker:OnEncounterEnd(encounterID, encounterName, success)
    if not self.currentRaid or self:ElsewhereInGrace() then return end
    encounterName = readableName(encounterName)
    self:TakeSnapshot("encounter_end")

    -- Update the last encounter with this ID
    for i = #self.currentRaid.encounters, 1, -1 do
        local enc = self.currentRaid.encounters[i]
        if enc.id == encounterID and not enc.endTime then
            enc.endTime = GetServerTime()
            enc.success = (success == 1)
            break
        end
    end

    local status = (success == 1) and L["|cff00ff00KILL|r"] or L["|cffff3333WIPE|r"]
    GuildOS:Print((encounterName or L["Unknown"]) .. " - " .. status)

    -- Optional DKP auto-award on a kill (raid-leader gated inside Points).
    if success == 1 and GuildOS.Points then
        GuildOS.Points:OnBossKill(encounterName)
    end
end

----------------------------------------------------------------------
-- What a boss dropped (issue #1081 of the site: WoW: Forever's loot table from GuildOS users' drops)
-- Raid loot is hidden in the client until it drops and Warcraft Logs records none, so the boss's own
-- loot window is the one witness. When it opens within BOSS_LOOT_WINDOW of a kill, the ids of what it
-- holds (Uncommon and up, every one, awarded or not) are kept on that kill's encounter (`loot`), and
-- go up with the night to the site. Only items: never who looked, who won or who was there.
----------------------------------------------------------------------
RaidTracker.BOSS_LOOT_WINDOW = 600   -- seconds after a kill its loot window still names the boss
local DROP_MIN_QUALITY = 2           -- Uncommon: a boss's patterns and greens count, the trash's grey never
local DROP_MAX = 40                  -- ids one kill keeps: a real boss drops a handful
-- What a loot window can belong to: a creature (a boss), a vehicle, a chest (an event's).
local DROP_SOURCES = { Creature = true, Vehicle = true, GameObject = true }

-- The kill this client's open loot window is the loot of: the session's last encounter, when it was a kill
-- that ended at most BOSS_LOOT_WINDOW ago, in the session's own raid. Nil otherwise.
function RaidTracker:RecentKill()
    local raid = self.currentRaid
    if not raid or type(raid.encounters) ~= "table" or self:ElsewhereInGrace() then return nil end
    local last = raid.encounters[#raid.encounters]
    if not (last and last.success and last.endTime) then return nil end
    if GetServerTime() - last.endTime > self.BOSS_LOOT_WINDOW then return nil end
    return last
end

-- The corpse each kill's drops were read from (runtime only): another corpse within the window is trash.
local dropSource = setmetatable({}, { __mode = "k" })

-- LOOT_OPENED: the drops of the boss just killed, on its encounter. Not on retail, where the window shows
-- only one's own personal loot (LootTracker:OnEncounterLoot keeps that). The first corpse looted after the
-- kill names its source; a window of another one (trash killed after the boss) adds nothing. Reopening the
-- boss adds what was not seen yet: the record is the union, sorted, never shrinks.
function RaidTracker:OnLootOpened()
    if GuildOS.Client.isRetail then return end
    local enc = self:RecentKill()
    if not enc then return end
    local _, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
    if instanceType ~= "raid" or (self.currentRaid.instanceID and instanceID ~= self.currentRaid.instanceID) then return end
    local n = GetNumLootItems and GetNumLootItems() or 0
    if n <= 0 then return end
    local guid = GuildOS.Compat.LootSourceGUID(1)
    if guid then
        if not DROP_SOURCES[guid:match("^(%a+)%-") or ""] then return end
        local was = dropSource[enc]
        if was and was ~= guid then return end
        dropSource[enc] = guid
    end
    local have, ids = {}, {}
    for _, id in ipairs(type(enc.loot) == "table" and enc.loot or {}) do
        if not have[id] then have[id] = true; ids[#ids + 1] = id end
    end
    for slot = 1, n do
        local link = GetLootSlotLink(slot)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        local quality = select(5, GetLootSlotInfo(slot))
        if id and id > 0 and (tonumber(quality) or 0) >= DROP_MIN_QUALITY and not have[id] and #ids < DROP_MAX then
            have[id] = true
            ids[#ids + 1] = id
        end
    end
    if #ids == 0 then return end
    table.sort(ids)
    enc.loot = ids
end

-- Two copies of one kill (a merge, a duplicate ENCOUNTER_END): the one kept takes the other's drops.
local function keepDrops(kept, dup)
    if type(dup.loot) ~= "table" or #dup.loot == 0 then return end
    local have, ids = {}, {}
    for _, list in ipairs({ type(kept.loot) == "table" and kept.loot or {}, dup.loot }) do
        for _, id in ipairs(list) do
            if not have[id] then have[id] = true; ids[#ids + 1] = id end
        end
    end
    table.sort(ids)
    kept.loot = ids
end
RaidTracker._KeepDrops = keepDrops

----------------------------------------------------------------------
-- Raid Group management
-- groupTag is a persistent per-officer label ("Core 1", "Core 2", …).
-- It tags sessions so attendance is tracked independently per group.
----------------------------------------------------------------------
function RaidTracker:GetCurrentGroup()
    return self.currentGroupTag or ""
end

function RaidTracker:SetGroupTag(name)
    name = name or ""
    local systemBefore = GuildOS.GetLootSystem and GuildOS:GetLootSystem()
    self.currentGroupTag = name
    if GuildOS.db and GuildOS.db.raidTracker then
        GuildOS.db.raidTracker.currentGroupTag = name
    end
    -- Loot rules cached from the old core's config follow the new one (issue #99).
    if GuildOS.LootMaster and GuildOS.LootMaster.LoadCfg then GuildOS.LootMaster:LoadCfg() end
    -- And what the loot system shows, when the new core runs another one (issue #338).
    if systemBefore and GuildOS:GetLootSystem() ~= systemBefore and GuildOS.OnLootSystemChanged then
        GuildOS:OnLootSystemChanged()
    end
end

-- An officer picking the active core (Raid Core's "Set Active"), issue #99.
--  * Inside a raid it is that raid's core: the session moves to it, the roster detection stops
--    for the rest of the raid, and the pick is kept for this character and instance while the
--    raid goes on, so a /reload or a disconnect, which start the session over, keep it too.
--  * On a run-back (the grace period after leaving the zone) it is the raid's once it resumes.
--  * Outside any raid it is only the core the next raid falls back to.
function RaidTracker:PickCore(name)
    self:SetGroupTag(name)
    local rtDB = GuildOS.db.raidTracker
    local raid = self.currentRaid
    if raid and self.endTimer then
        self.gracePick = self:GetCurrentGroup()
        return
    end
    if not raid then
        rtDB.corePick = nil
        return
    end
    raid.groupTag = self:GetCurrentGroup()
    self.coreSettled = true
    rtDB.corePick = {
        instanceID = raid.instanceID, tag = raid.groupTag, char = GuildOS.Compat.PlayerName(), at = GetServerTime(),
    }
end

-- A pick applied with no click right then (kept across a /reload, or made on the run-back) is
-- named in chat, so a pick never takes a raid silently (issue #99).
function RaidTracker:SayPicked()
    GuildOS:Print(string.format(L["Raid core: |cffFFD700%s|r, as you set it."], self:GetCurrentGroup()))
end

-- Which core this raid is, from who is in it now (issue #99): `group` is a snapshot's members,
-- never everyone the session has seen. Until the first boss is pulled, each snapshot inside the
-- raid follows the core whose roster covers the group, so a raid still being invited ends up on
-- the roster that showed up; the pull settles it. The answer becomes the active core, so the
-- session, the DKP pool and the loot rules all follow it. Never once the raid is left (the grace
-- period and the session's last snapshot), and never after an officer picked one.
function RaidTracker:DetectCore(group, reason)
    if not self.currentRaid or self.coreSettled or self.endTimer or reason == "session_end" then return end
    if not GuildOS.CoreManager then return end
    local name, count, size = GuildOS.CoreManager:CoreForGroup(group, self.currentRaid.size)
    if name and name ~= self.coreAnnounced then
        self:SetGroupTag(name)
        self.currentRaid.groupTag = name
        self.coreAnnounced = name
        GuildOS:Print(string.format(L["Raid core: |cffFFD700%s|r, with %d of the %d in the group on its roster."], name, count, size))
    end
    if reason == "encounter_start" then self.coreSettled = true end
end

-- Returns the group tag where the player has the most raids recorded.
-- Used to auto-select the correct denominator when no group is specified.
-- `field` counts which raids: all of them by default, `raids25` for the ones that count (#134).
function RaidTracker:GetPlayerGroup(playerKey, field)
    field = field or "raids"
    local att = GuildOS.db.raidTracker and GuildOS.db.raidTracker.attendance or {}
    local bestGroup = ""
    local bestRaids = 0
    for groupTag, groupAtt in pairs(att) do
        if type(groupAtt) == "table" then
            local data = groupAtt[playerKey]
            if data and (data[field] or 0) > bestRaids then
                bestRaids = data[field] or 0
                bestGroup = groupTag
            end
        end
    end
    return bestGroup
end

----------------------------------------------------------------------
-- Attendance accessors (all group-aware)
-- groupTag = nil → auto-detect from the player's primary group
----------------------------------------------------------------------
function RaidTracker:GetAttendance(playerKey, groupTag)
    local att = GuildOS.db.raidTracker and GuildOS.db.raidTracker.attendance or {}
    if not groupTag then groupTag = self:GetPlayerGroup(playerKey) end
    local groupAtt = att[groupTag]
    if groupAtt and groupAtt[playerKey] then
        return groupAtt[playerKey]
    end
    return { raids = 0, lastRaid = 0 }
end

-- The two counts below walk every session (a lockout key and a peak of each): the Raids tab sorted its members by
-- them, and the companion export asked once per member, a few thousand walks in one frame for a guild of a thousand
-- (the 2.15.1 reload spike). Kept for the frame they were counted in (GetTime is the frame's), and dropped whenever
-- this file changes the sessions (TotalsChanged).
local totalsCache = { at = nil, of = nil, all = {}, p25 = {} }
function RaidTracker:TotalsChanged()
    totalsCache.at = nil
end
local function cachedTotals()
    local now = GetTime and GetTime() or 0
    local sessions = savedSessions()
    if totalsCache.at ~= now or totalsCache.of ~= sessions then
        totalsCache.at, totalsCache.of, totalsCache.all, totalsCache.p25 = now, sessions, {}, {}
    end
    return totalsCache
end

RaidTracker.totalsWalks = 0   -- how many times the counts below walked every session (tools/login-spike.lua)
local function countLockouts(self, groupTag, only25)
    RaidTracker.totalsWalks = RaidTracker.totalsWalks + 1
    local seen = {}
    for _, session in pairs(savedSessions()) do
        -- isGuildRaid ~= false: include old sessions without the flag (legacy data)
        if session.isGuildRaid ~= false and (not only25 or self:IsProgressionNight(session)) then
            local sg = session.groupTag or ""
            if not groupTag or sg == groupTag then
                seen[self:LockoutKey(session)] = true
            end
        end
    end
    local count = 0
    for _ in pairs(seen) do count = count + 1 end
    return count
end

-- Count unique guild-raid lockouts for a group (or all groups if nil).
function RaidTracker:GetTotalSessions(groupTag)
    local c = cachedTotals().all
    local k = groupTag or false
    local n = c[k]
    if n == nil then n = countLockouts(self, groupTag, false); c[k] = n end
    return n
end

-- Count unique 25-man guild-raid lockouts for a group (or all groups if nil).
function RaidTracker:GetTotal25ManSessions(groupTag)
    local c = cachedTotals().p25
    local k = groupTag or false
    local n = c[k]
    if n == nil then n = countLockouts(self, groupTag, true); c[k] = n end
    return n
end

-- The lockouts a player missed while away on a declared absence (guildos-web#1400, the site's specs/154 §5): each
-- counted lockout of the group the player was not at, whose first recording started inside one of their absences,
-- leaves their denominator. Going while away counts as ever. 0 with no absence at all: the rule is the old one.
function RaidTracker:ExcusedLockouts(playerKey, groupTag, only25)
    local A = GuildOS.Absences
    local spans = A and A:SpansOf(playerKey)
    if not spans or #spans == 0 then return 0 end
    local byLockout, order = {}, {}
    for _, session in pairs(savedSessions()) do
        if session.isGuildRaid ~= false and (not only25 or self:IsProgressionNight(session)) then
            local sg = session.groupTag or ""
            if not groupTag or sg == groupTag then
                local k = self:LockoutKey(session)
                local l = byLockout[k]
                if not l then
                    l = { start = session.startTime or 0, present = false }
                    byLockout[k] = l
                    order[#order + 1] = l
                end
                if (session.startTime or 0) < l.start then l.start = session.startTime or 0 end
                if type(session.players) == "table" and session.players[playerKey] then l.present = true end
            end
        end
    end
    return A.Excused(order, spans)
end

function RaidTracker:GetAttendancePercent(playerKey, groupTag)
    if not groupTag then groupTag = self:GetPlayerGroup(playerKey) end
    local total = self:GetTotalSessions(groupTag) - self:ExcusedLockouts(playerKey, groupTag, false)
    if total <= 0 then return 0 end
    local att = self:GetAttendance(playerKey, groupTag)
    if att.raids == 0 then return 0 end
    if att.totalScore then
        return math.floor(att.totalScore / (total * 100) * 100 + 0.5)
    end
    return math.floor((att.raids / total) * 100 + 0.5)
end

-- With no core given, the core where the player has the most nights that count: one where they raid
-- most can be a 10, whose nights never count on Forever, and would read 0% (#134).
-- `totals`, optional, keeps each core's count across calls: the roster asks once per member (#178),
-- and counting walks every session.
function RaidTracker:GetAttendance25ManPercent(playerKey, groupTag, totals)
    if not groupTag then groupTag = self:GetPlayerGroup(playerKey, "raids25") end
    local total = totals and totals[groupTag] or self:GetTotal25ManSessions(groupTag)
    if totals then totals[groupTag] = total end
    total = total - self:ExcusedLockouts(playerKey, groupTag, true)
    if total <= 0 then return 0 end
    local att = self:GetAttendance(playerKey, groupTag)
    local raids25 = att.raids25 or 0
    if raids25 == 0 then return 0 end
    if att.totalScore25 then
        return math.floor(att.totalScore25 / (total * 100) * 100 + 0.5)
    end
    return math.floor((raids25 / total) * 100 + 0.5)
end

-- Consecutive most-recent 25-man guild raids the player missed (capped).
-- A simple "recent form" signal: counts recent guild 25-man sessions newer
-- than the player's last attended raid, stopping at the first they attended.
-- Only the nights of the player's own group: with two teams, the other team's night is not one they missed (#731).
function RaidTracker:GetMissedStreak(playerKey, groupTag, cap)
    cap = cap or 5
    if not groupTag then groupTag = self:GetPlayerGroup(playerKey) end
    local att = self:GetAttendance(playerKey, groupTag)
    local lastRaid = att.lastRaid or 0
    -- The group's newest guild progression nights, walked once a frame for every member asked (the Raids tab asks each).
    local c = cachedTotals()
    c.recent = c.recent or {}
    local k = cap .. "|" .. groupTag
    local sessions = c.recent[k]
    if not sessions then
        sessions = self:GetRecentSessions(cap, true, true, groupTag)
        c.recent[k] = sessions
    end
    local missed = 0
    for _, s in ipairs(sessions) do
        local t = s.id or (s.data and s.data.startTime) or 0
        if t > lastRaid then
            missed = missed + 1
        else
            break
        end
    end
    return missed
end

-- The attendance of the last days (Bulk actions' "over the last N days"): how many of the nights of late a player was
-- at, each night whole. The figure above counts lockouts over the whole history and takes points off for lateness.
local NIGHT_GAP = 6 * 3600   -- a raid of the same core starting this soon after the last one ended is the same night

--- The guild nights that count (IsProgressionNight) among `sessions` that started in [from, to], oldest first, the
--- raids of one evening of a core together: { { at, core, present = { [key] = true } }, ... }.
function RaidTracker:NightsOf(sessions, from, to)
    local list = {}
    for _, s in pairs(sessions or {}) do
        local at = type(s) == "table" and tonumber(s.startTime) or nil
        if at and at >= from and at <= to and s.isGuildRaid ~= false and self:IsProgressionNight(s) then list[#list + 1] = s end
    end
    table.sort(list, function(a, b) return a.startTime < b.startTime end)
    local out, last = {}, {}
    for _, s in ipairs(list) do
        local core = s.groupTag or ""
        local n = last[core]
        if not n or s.startTime - n.ended > NIGHT_GAP then
            n = { at = s.startTime, core = core, present = {}, ended = s.startTime }
            out[#out + 1], last[core] = n, n
        end
        n.ended = math.max(n.ended, tonumber(s.endTime) or s.startTime)
        for key in pairs(type(s.players) == "table" and s.players or {}) do n.present[key] = true end
    end
    return out
end

--- What share (%) of `nights` (NightsOf's) the player of the characters `keys` was at, and of how many: those of the
--- core they came to most, else of `core` (none came: 0%). A night missed while `away(at)` is left out. nil when no
--- night is theirs to judge by.
function RaidTracker.NightsAttendance(keys, nights, core, away)
    local function there(n)
        for _, k in ipairs(keys) do if n.present[k] then return true end end
        return false
    end
    local count, best = {}, nil
    for _, n in ipairs(nights) do
        if there(n) then
            count[n.core] = (count[n.core] or 0) + 1
            if not best or count[n.core] > count[best] then best = n.core end
        end
    end
    best = best or core
    local came, total = 0, 0
    for _, n in ipairs(nights) do
        if n.core == best then
            if there(n) then came, total = came + 1, total + 1
            elseif not (away and away(n.at)) then total = total + 1 end
        end
    end
    if total == 0 then return nil end
    return came / total * 100, total
end

--- NightsOf the saved sessions over the last `days`.
function RaidTracker:RecentNights(days, now)
    now = now or GetServerTime()
    return self:NightsOf(savedSessions(), now - days * 86400, now)
end

-- When the player of `keys` joined, the first of them; nil when that is not known of one of them (they were there
-- before GuildOS, as far as anybody knows).
local function joinedAt(keys)
    local MH = GuildOS.MemberHistory
    local first
    for _, k in ipairs(keys) do
        local t = MH and MH:JoinedAt(k)
        if not t then return nil end
        if not first or t < first then first = t end
    end
    return first
end

--- NightsAttendance of the player of `keys` over `nights` (RecentNights'): the nights they missed before they joined,
--- or on a declared absence, are left out.
function RaidTracker:RecentAttendance(keys, nights)
    local A = GuildOS.Absences
    local spans = {}
    for _, k in ipairs(keys) do
        for _, a in ipairs(A and A:SpansOf(k) or {}) do spans[#spans + 1] = a end
    end
    local joined = joinedAt(keys)
    return RaidTracker.NightsAttendance(keys, nights, self:GetPlayerGroup(keys[1], "raids25"), (joined or #spans > 0) and function(at)
        if joined and at < joined then return true end
        for _, a in ipairs(spans) do if A.Covers(a, at) then return true end end
        return false
    end or nil)
end

-- `groupTag`: only that group's sessions ("" the ones with none); nil, every group's.
function RaidTracker:GetRecentSessions(limit, only25, guildOnly, groupTag)
    limit = limit or 20
    local sessions = {}
    for id, session in pairs(savedSessions()) do
        -- guildOnly: exclude sessions explicitly marked as non-guild raids.
        -- Sessions without the flag (legacy data) are treated as guild raids.
        local skipNonGuild = guildOnly and session.isGuildRaid == false
        local ofGroup = groupTag == nil or (session.groupTag or "") == groupTag
        if ofGroup and not skipNonGuild and (not only25 or self:IsProgressionNight(session)) then
            table.insert(sessions, { id = id, data = session })
        end
    end
    table.sort(sessions, function(a, b) return a.id > b.id end)
    local result = {}
    for i = 1, math.min(limit, #sessions) do
        result[i] = sessions[i]
    end
    return result
end

----------------------------------------------------------------------
-- Merge duplicate sessions: same instanceID within a 2-hour window
-- (repairs old DB data from before the grace-period fix was added)
--
-- IMPORTANT: we group by instanceID FIRST, then do adjacent-pair merge
-- within each group. The naive all-sessions-sorted approach fails when
-- sessions from different instances interleave chronologically (e.g.
-- Karazhan run between two Magtheridon wipe sessions).
----------------------------------------------------------------------
function RaidTracker:MergeDuplicateSessions()
    local sessions = GuildOS.db.raidTracker and GuildOS.db.raidTracker.sessions
    if not sessions then return 0 end
    -- What this client folded away. A peer whose copy of the kept session is older does not fold
    -- the same pair, and re-sends the other half every five minutes: taken back, it was merged and
    -- announced again, forever (issue #197). Kept here only: sent as a tombstone, it would make that
    -- peer drop a half whose players its own copy does not have.
    local merged = GuildOS.db.raidTracker.mergedSessions
    if merged == nil then merged = {}; GuildOS.db.raidTracker.mergedSessions = merged end

    local MERGE_WINDOW = 1800  -- 30 min: covers wipe→run-back; separates distinct raid attempts
    local ENC_PROX    = 300   -- 5 min proximity = same encounter event
    local totalMerged = 0

    -- Helper: dedup an encounter list in-place (collect+sort+adjacent-dedup).
    -- Fixes any duplicates already present in a single session's data.
    local function deduplicateEncounters(encounters)
        if not encounters or #encounters <= 1 then return encounters end
        table.sort(encounters, function(x, y) return (x.startTime or 0) < (y.startTime or 0) end)
        local result = {}
        for _, enc in ipairs(encounters) do
            local isDup = false
            local encT  = enc.startTime or 0
            for i = #result, 1, -1 do
                local prev = result[i]
                if encT - (prev.startTime or 0) > ENC_PROX then break end
                if prev.id == enc.id and prev.success == enc.success then
                    isDup = true; keepDrops(prev, enc); break
                end
            end
            if not isDup then tinsert(result, enc) end
        end
        return result
    end

    -- First pass: clean up duplicate encounters within each existing session
    -- (repairs data corrupted by previous ENCOUNTER_START double-fires or bad merges).
    for _, s in pairs(sessions) do
        if s and s.encounters and #s.encounters > 1 then
            s.encounters = deduplicateEncounters(s.encounters)
        end
    end

    -- Group sessions by instanceID AND groupTag (don't merge sessions from different groups)
    local byInstance = {}
    for id, s in pairs(sessions) do
        if s and s.instanceID then
            -- A retail raid's Normal and Heroic are two lockouts, never one session (issue #177).
            local bucketKey = (s.groupTag or "") .. "|" .. s.instanceID .. "|" .. (s.difficulty or "")
            if not byInstance[bucketKey] then
                byInstance[bucketKey] = {}
            end
            table.insert(byInstance[bucketKey], { id = id, data = s })
        end
    end

    -- For each instance, sort chronologically and merge overlapping/close sessions
    for _, list in pairs(byInstance) do
        table.sort(list, function(a, b) return a.id < b.id end)

        local changed = true
        while changed do
            changed = false
            -- Rebuild list from current sessions (removes deleted entries)
            local fresh = {}
            for _, entry in ipairs(list) do
                if sessions[entry.id] then
                    table.insert(fresh, entry)
                end
            end
            list = fresh

            for i = 1, #list - 1 do
                local a = list[i]
                local b = list[i + 1]
                if a.data and b.data then
                    local aEnd   = a.data.endTime or (a.id + (a.data.duration or 0))
                    local bStart = b.data.startTime or b.id

                    if bStart - aEnd <= MERGE_WINDOW then
                        -- Extend time range to cover both sessions
                        local newEnd = math.max(
                            a.data.endTime or a.id,
                            b.data.endTime or b.id
                        )
                        a.data.endTime  = newEnd
                        a.data.duration = newEnd - (a.data.startTime or a.id)

                        -- The larger size either half had; 0 is no size (issue #90).
                        local sz = math.max(tonumber(a.data.size) or 0, tonumber(b.data.size) or 0)
                        a.data.size = sz > 0 and sz or nil

                        -- Merge player sets
                        for k in pairs(b.data.players or {}) do
                            a.data.players[k] = true
                        end


                        -- Merge encounters.
                        -- Collect all encounters from both sessions, sort by startTime,
                        -- then single-pass dedup: skip if a previous kept encounter has
                        -- the same (encounterID, success) within ENC_PROX seconds.
                        -- This avoids the mutation-while-iterating bug of the old approach
                        -- and correctly handles nil startTimes and multi-wipe scenarios.
                        if not a.data.encounters then a.data.encounters = {} end
                        if not b.data.encounters then b.data.encounters = {} end

                        local allEncs = {}
                        for _, e in ipairs(a.data.encounters) do tinsert(allEncs, e) end
                        for _, e in ipairs(b.data.encounters) do tinsert(allEncs, e) end
                        table.sort(allEncs, function(x, y)
                            return (x.startTime or 0) < (y.startTime or 0)
                        end)

                        local dedupedEncs = {}
                        for _, enc in ipairs(allEncs) do
                            local isDup = false
                            local encT  = enc.startTime or 0
                            for j = #dedupedEncs, 1, -1 do
                                local prev = dedupedEncs[j]
                                if encT - (prev.startTime or 0) > ENC_PROX then break end
                                if prev.id == enc.id and prev.success == enc.success then
                                    isDup = true; keepDrops(prev, enc); break
                                end
                            end
                            if not isDup then tinsert(dedupedEncs, enc) end
                        end
                        a.data.encounters = dedupedEncs

                        -- Merge the two nights' presence: their snapshots, or what is kept of
                        -- them, as one roll-up (audit R5).
                        local roll = self:MergeRolls({ self:RollUp(a.data), self:RollUp(b.data) })
                        a.data.roll = roll.n > 0 and roll or nil
                        a.data.snapshots = nil

                        -- Preserve isGuildRaid: if either session was a guild raid, mark merged as such
                        if b.data.isGuildRaid then
                            a.data.isGuildRaid = true
                        end

                        sessions[b.id] = nil
                        RaidTracker:TotalsChanged()
                        merged[b.id] = a.id
                        totalMerged = totalMerged + 1
                        changed = true
                        break
                    end
                end
            end
        end
    end

    if totalMerged > 0 then
        GuildOS:Print(string.format(L["|cff00FF00GuildOS: merged %d duplicate raid session(s).|r"], totalMerged))
    end
    -- Always rebuild so attendance stays consistent with the session DB
    self:RebuildAttendanceFromSessions()
    return totalMerged
end

-- How many sessions MergeDuplicateSessions would fold now, changing nothing: Data audit's Merge asks
-- with the number first (issue #596). The same buckets, order and window, run over copies of the times.
function RaidTracker:CountDuplicateSessions()
    local sessions = GuildOS.db.raidTracker and GuildOS.db.raidTracker.sessions
    if not sessions then return 0 end
    local MERGE_WINDOW = 1800   -- MergeDuplicateSessions' window
    local byInstance = {}
    for id, s in pairs(sessions) do
        if s and s.instanceID then
            local bucketKey = (s.groupTag or "") .. "|" .. s.instanceID .. "|" .. (s.difficulty or "")
            local list = byInstance[bucketKey] or {}
            byInstance[bucketKey] = list
            list[#list + 1] = { id = id, startTime = s.startTime, endTime = s.endTime, duration = s.duration }
        end
    end
    local total = 0
    for _, list in pairs(byInstance) do
        table.sort(list, function(a, b) return a.id < b.id end)
        -- Folding b into a only moves a's end, so one pass that keeps folding into the open session counts
        -- what the restart-after-each-merge loop of MergeDuplicateSessions does.
        local a = list[1]
        for i = 2, #list do
            local b = list[i]
            local aEnd = a.endTime or (a.id + (a.duration or 0))
            local bStart = b.startTime or b.id
            if bStart - aEnd <= MERGE_WINDOW then
                a.endTime = math.max(a.endTime or a.id, b.endTime or b.id)
                total = total + 1
            else
                a = b
            end
        end
    end
    return total
end

----------------------------------------------------------------------
-- Rebuild attendance table from scratch using saved sessions.
-- Sessions are grouped by lockout (groupTag + instanceID + reset week, and
-- retail's difficulty: `LockoutKey`) so that multiple sessions in the same
-- raid week count as ONE event, and Core 1 / Core 2 lockouts are tracked
-- independently.
----------------------------------------------------------------------
function RaidTracker:RebuildAttendanceFromSessions()
    if not GuildOS.db.raidTracker then return end
    self:TotalsChanged()   -- the counts are made again with the attendance (a region's week, a session set by hand)
    GuildOS.db.raidTracker.attendance = {}

    local lockouts = {}
    local lockoutOrder = {}
    for _, session in pairs(savedSessions()) do
        -- isGuildRaid ~= false: include old sessions without the flag (legacy data)
        if session.isGuildRaid ~= false then
            local groupTag   = session.groupTag or ""
            -- Each group+instance+week (+difficulty) is its own lockout; groups never share a lockout
            local lockoutKey = self:LockoutKey(session)
            if not lockouts[lockoutKey] then
                lockouts[lockoutKey] = {
                    instanceID = session.instanceID,
                    difficulty = tonumber(session.difficulty),
                    groupTag   = groupTag,
                    sessions   = {},
                }
                table.insert(lockoutOrder, lockoutKey)
            end
            table.insert(lockouts[lockoutKey].sessions, session)
        end
    end

    for _, key in ipairs(lockoutOrder) do
        self:UpdateAttendanceForLockout(lockouts[key])
    end
end

----------------------------------------------------------------------
-- A night's presence, rolled up (audit R5). A session's five-minute snapshots are its evidence of
-- who was there, and a four-hour night of 25 is over a thousand entries kept forever; once the
-- session has ended its attendance is built and the snapshots give way to this, which holds
-- everything the score, the raids panel and the site's export read of them:
--   { n = snapshots, firstAt, lastAt, first = { [key] = true }, last = { [key] = true },
--     people = { [key] = { n, first, last, chits, offline, consumes } } }
-- `first`/`last`: who the earliest and the latest snapshot saw (nil when that snapshot named nobody).
-- A person's `chits`: the snapshots whose consumables did not read missing (unread counts, #187).
----------------------------------------------------------------------
local function rollUpSnapshots(snaps)
    local roll = { n = 0, people = {} }
    local firstSnap, lastSnap
    for _, snap in ipairs(type(snaps) == "table" and snaps or {}) do
        if type(snap) == "table" then
            roll.n = roll.n + 1
            local count = 0
            for _ in pairs(type(snap.members) == "table" and snap.members or {}) do count = count + 1 end
            if count > (roll.peak or 0) then roll.peak = count end
            local at = tonumber(snap.time) or 0
            if not firstSnap or at < (tonumber(firstSnap.time) or 0) then firstSnap = snap end
            if not lastSnap or at >= (tonumber(lastSnap.time) or 0) then lastSnap = snap end
            for key, m in pairs(type(snap.members) == "table" and snap.members or {}) do
                local p = roll.people[key]
                if not p then
                    p = { n = 0, first = at, last = at }
                    roll.people[key] = p
                end
                p.n = p.n + 1
                if at < p.first then p.first = at end
                if at > p.last then p.last = at end
                local hasConsumes = type(m) == "table" and m.hasConsumes
                if type(m) == "table" and m.online == false then p.offline = true end
                if hasConsumes then p.consumes = true end
                if hasConsumes ~= false then p.chits = (p.chits or 0) + 1 end
            end
        end
    end
    local function keysOf(snap)
        if not (snap and type(snap.members) == "table") then return nil end
        local set = {}
        for key in pairs(snap.members) do set[key] = true end
        return set
    end
    if firstSnap then
        roll.firstAt, roll.first = tonumber(firstSnap.time) or 0, keysOf(firstSnap)
        roll.lastAt, roll.last = tonumber(lastSnap.time) or 0, keysOf(lastSnap)
    end
    return roll
end

-- Several rolls as one, as if their snapshots had been one list: a lockout's sessions, or two halves
-- of a night merged.
function RaidTracker:MergeRolls(rolls)
    local out = { n = 0, people = {} }
    for _, r in ipairs(rolls) do
        if type(r) == "table" and (tonumber(r.n) or 0) > 0 then
            out.n = out.n + r.n
            if tonumber(r.peak) and r.peak > (out.peak or 0) then out.peak = r.peak end
            if r.firstAt and (not out.firstAt or r.firstAt < out.firstAt) then out.firstAt, out.first = r.firstAt, r.first end
            if r.lastAt and (not out.lastAt or r.lastAt >= out.lastAt) then out.lastAt, out.last = r.lastAt, r.last end
            for key, p in pairs(type(r.people) == "table" and r.people or {}) do
                local o = out.people[key]
                if not o then
                    o = { n = 0, first = p.first, last = p.last }
                    out.people[key] = o
                end
                o.n = o.n + (tonumber(p.n) or 0)
                if p.chits then o.chits = (o.chits or 0) + p.chits end
                if (p.first or 0) < (o.first or 0) then o.first = p.first end
                if (p.last or 0) > (o.last or 0) then o.last = p.last end
                if p.offline then o.offline = true end
                if p.consumes then o.consumes = true end
            end
        end
    end
    return out
end

-- A session's roll-up: from its snapshots while it has them, else the one kept when they went.
function RaidTracker:RollUp(session)
    if type(session) ~= "table" then return { n = 0, people = {} } end
    local snaps = session.snapshots
    if type(snaps) == "table" and #snaps > 0 then
        if type(session.roll) == "table" then return self:MergeRolls({ session.roll, rollUpSnapshots(snaps) }) end
        return rollUpSnapshots(snaps)
    end
    return type(session.roll) == "table" and session.roll or { n = 0, people = {} }
end

-- An ended session's snapshots give way to their roll-up (audit R5). Nothing that reads presence
-- changes: every reader asks RollUp. The open session keeps its own.
function RaidTracker:CompactSession(session)
    if type(session) ~= "table" or session == self.currentRaid then return end
    local rtDB = GuildOS.db.raidTracker
    if rtDB and session == rtDB.openSession then return end
    if type(session.snapshots) == "table" and #session.snapshots > 0 then
        session.roll = self:RollUp(session)
    end
    session.snapshots = nil
end

-- One player's score for a night, or a lockout's merged nights: 100, less the core's weights for
-- arriving late, leaving early and raiding dry. The attendance and the raids panel both read it
-- (audit R17). Returns score, wasLate, leftEarly, noConsumes, consumeHits, consumeChecks.
function RaidTracker:NightScore(playerKey, roll, penalties)
    local wasLate   = roll.first ~= nil and not roll.first[playerKey]
    local leftEarly = roll.last ~= nil and not roll.last[playerKey]
    local p = roll.people and roll.people[playerKey]
    local checks, hits = p and p.n or 0, p and p.chits or 0
    -- A snapshot whose consumables the client could not read (retail, nil) counts for the player:
    -- unknown is never missing, and the site counts the same way (CompanionExport's chits; #187).
    local noConsumes = checks > 0 and (hits / checks) < 0.5
    local score = 100
    if wasLate then score = score - penalties.LATE end
    if leftEarly then score = score - penalties.LEFT_EARLY end
    if noConsumes then score = score - penalties.NO_CONSUMES end
    return math.max(0, math.min(100, score)), wasLate, leftEarly, noConsumes, hits, checks
end

-- Raid history kept within bounds (audit R5): a pug night (not a guild raid, never counted) goes
-- after PUG_SESSION_AGE; a tombstone, or the note of a half merged away, after TOMBSTONE_AGE, past
-- which no session that old is taken from a peer (HandleIncoming); every ended session is compacted.
-- Guild nights stay: attendance is counted over all of them.
local PUG_SESSION_AGE = 90 * 86400    -- seconds a pug night is kept
local TOMBSTONE_AGE   = 180 * 86400   -- seconds a deletion or merge is remembered
local SEND_AGE        = 28 * 86400    -- seconds back the officers' broadcast carries sessions
function RaidTracker:PruneHistory(now)
    local rtDB = GuildOS.db.raidTracker
    if not rtDB then return end
    now = now or GetServerTime()
    for id, s in pairs(rtDB.sessions or {}) do
        if type(s) == "table" then
            local at = tonumber(s.startTime) or tonumber(id) or 0
            if s.isGuildRaid == false and at < now - PUG_SESSION_AGE then
                rtDB.sessions[id] = nil
                self:TotalsChanged()
            else
                self:CompactSession(s)
            end
        end
    end
    for _, set in ipairs({ rtDB.deletedSessions or {}, rtDB.mergedSessions or {} }) do
        for id in pairs(set) do
            local at = tonumber(id)
            if at and at < now - TOMBSTONE_AGE then set[id] = nil end
        end
    end
end

----------------------------------------------------------------------
-- Compute attendance for ONE lockout.
-- Results are stored under attendance[groupTag][playerKey].
----------------------------------------------------------------------
function RaidTracker:UpdateAttendanceForLockout(lockout)
    local att        = GuildOS.db.raidTracker.attendance
    local instanceID = lockout.instanceID
    local groupTag   = lockout.groupTag or ""

    -- Ensure the group sub-table exists
    if not att[groupTag] then att[groupTag] = {} end
    local groupAtt = att[groupTag]

    local allPlayers   = {}
    local rolls        = {}
    local lastRaid     = 0
    local size         = 0   -- the lockout's raid size, from its sessions (issue #90)
    local peak         = 0   -- the most people one snapshot of the lockout saw

    for _, session in ipairs(lockout.sessions) do
        size = math.max(size, tonumber(session.size) or 0)
        peak = math.max(peak, self:PeakOf(session))
        for playerKey in pairs(session.players or {}) do
            allPlayers[playerKey] = true
        end
        rolls[#rolls + 1] = self:RollUp(session)
        if (session.startTime or 0) > lastRaid then
            lastRaid = session.startTime or 0
        end
    end
    -- The lockout's snapshots as one list: its earliest and latest, and every check of consumables.
    local roll = self:MergeRolls(rolls)

    local penalties = self:GetPenalties(groupTag)
    -- A visit too small to be a night counts as a raid, never as a progression night (IsProgressionNight).
    local progression = self:Is25Man(instanceID, size, lockout.difficulty)
        and peak >= self:MinProgressionPeople(size)

    for playerKey in pairs(allPlayers) do
        if not groupAtt[playerKey] then
            groupAtt[playerKey] = { raids = 0, lastRaid = 0, totalScore = 0 }
        end
        if not groupAtt[playerKey].totalScore then
            groupAtt[playerKey].totalScore = groupAtt[playerKey].raids * 100
        end

        groupAtt[playerKey].raids   = groupAtt[playerKey].raids + 1
        groupAtt[playerKey].lastRaid = math.max(groupAtt[playerKey].lastRaid, lastRaid)

        local score = self:NightScore(playerKey, roll, penalties)
        groupAtt[playerKey].totalScore = groupAtt[playerKey].totalScore + score

        if progression then
            groupAtt[playerKey].raids25      = (groupAtt[playerKey].raids25 or 0) + 1
            groupAtt[playerKey].totalScore25 = (groupAtt[playerKey].totalScore25 or 0) + score
        end
    end
end

function RaidTracker:DeleteSession(sessionID)
    if not GuildOS:IsOfficer() then
        GuildOS:Print(L["|cffFF4444Only officers can delete raids.|r"])
        return
    end

    local session = savedSessions()[sessionID]
    if not session then return end

    GuildOS.db.raidTracker.sessions[sessionID] = nil
    self:TotalsChanged()
    -- Tombstone so peers can't re-insert this session via broadcast
    if GuildOS.db.raidTracker.deletedSessions == nil then
        GuildOS.db.raidTracker.deletedSessions = {}
    end
    GuildOS.db.raidTracker.deletedSessions[sessionID] = true
    -- Rebuild from scratch so attendance stays consistent
    self:RebuildAttendanceFromSessions()

    -- Broadcast the deletion to all other officer clients
    self:BroadcastDeleteSession(sessionID)
end

----------------------------------------------------------------------
-- Broadcast a session deletion to guild (officers apply it on receive)
----------------------------------------------------------------------
function RaidTracker:BroadcastDeleteSession(sessionID)
    if not GuildOS:IsOfficer() then return end
    if not GuildOS.CommSystem then return end
    if not IsInGuild() then return end

    local LibSerialize = LibStub("GuildOS-LibSerialize")
    local serialized = LibSerialize:Serialize({ sessionID = sessionID })
    GuildOS.CommSystem:SendMessage(GuildOS.CommSystem.MSG_TYPES.RAID_DELETE, serialized)
end

----------------------------------------------------------------------
-- Handle an incoming session deletion broadcast from another officer.
-- Sender is already verified as officer before this is called.
----------------------------------------------------------------------
function RaidTracker:HandleDeleteIncoming(data)
    local LibSerialize = LibStub("GuildOS-LibSerialize")
    local ok, payload = LibSerialize:Deserialize(data)
    if not ok or type(payload) ~= "table" then return end

    local sessionID = payload.sessionID
    if not sessionID then return end

    local raidDB = GuildOS.db.raidTracker
    if not raidDB or not raidDB.sessions then return end
    if not raidDB.sessions[sessionID] then return end  -- already gone

    raidDB.sessions[sessionID] = nil
    RaidTracker:TotalsChanged()
    -- Tombstone so re-broadcasts from outdated peers won't re-insert this session
    if raidDB.deletedSessions == nil then raidDB.deletedSessions = {} end
    raidDB.deletedSessions[sessionID] = true
    self:RebuildAttendanceFromSessions()

    -- Refresh UI if the raids panel is open
    if GuildOS.RaidsPanelOpen then
        GuildOS:RefreshRaidsPanel(
            GuildOS.RaidsPanelOpen.sessionContent,
            GuildOS.RaidsPanelOpen.attContent,
            GuildOS.RaidsPanelOpen.statusText
        )
    end
end

function RaidTracker:CountTable(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

----------------------------------------------------------------------
-- Sync raid data with other officer clients
----------------------------------------------------------------------
-- `ifChanged` (the five-minute tick): nothing goes out when the payload is the one sent last, by its
-- hash. A login, a manual sync or a raid's end sends it whatever.
function RaidTracker:BroadcastRaidData(ifChanged)
    if not GuildOS:IsOfficer() then return end
    if not GuildOS.CommSystem then return end
    if not IsInGuild() then return end

    local raidDB = GuildOS.db.raidTracker
    if not raidDB then return end

    -- Build a compact payload: full attendance + session metadata (no snapshots), of the recent
    -- sessions only (audit R5): every older one went out at its own time, after each raid since.
    local payload = {
        attendance = raidDB.attendance or {},
        sessions   = {},
        -- Each core's Discord tag, by the name its attendance and nights go under (web #928): a client
        -- from before ignores it.
        coreTags   = {},
    }
    local CM = GuildOS.CoreManager
    local function tagFor(name)
        local tag = CM and CM.TagOf and CM:TagOf(name)
        if tag then payload.coreTags[name] = tag end
    end
    for name in pairs(payload.attendance) do tagFor(name) end
    local since = GetServerTime() - SEND_AGE
    for sessionID, session in pairs(raidDB.sessions or {}) do
        if (tonumber(session.startTime) or tonumber(sessionID) or 0) >= since then payload.sessions[sessionID] = {
            instanceID = session.instanceID,
            name       = session.name,
            size       = session.size,   -- issue #90
            difficulty = session.difficulty,   -- retail, issue #177
            -- A pug night stays one on every officer's client: without it a peer counted it
            -- as a guild raid and exported it as one.
            isGuildRaid = session.isGuildRaid,
            groupTag   = session.groupTag or "",
            coreTag    = CM and CM.TagOf and CM:TagOf(session.groupTag) or nil,   -- web #928
            startTime  = session.startTime,
            endTime    = session.endTime,
            players    = session.players,
            peak       = self:PeakOf(session),   -- the busiest snapshot (IsProgressionNight)
            encounters = session.encounters,
        } end
    end

    -- Include tombstone set so peers learn about deletions even if they
    -- missed the point-in-time RAID_DELETE message.
    payload.deletedSessions = raidDB.deletedSessions or {}

    -- Stable: the same data serializes to the same string whatever order its tables were filled in,
    -- so its hash tells "unchanged" from "changed".
    local function send(serialized)
        self._raidJob = nil
        local hash
        if type(serialized) == "string" then
            local LD = LibStub("GuildOS-LibDeflate", true)
            hash = #serialized .. ":" .. tostring((LD and LD.Adler32) and LD:Adler32(serialized) or serialized)
        end
        if ifChanged and hash and hash == self._lastSentHash then
            if GuildOS.Perf and GuildOS.Perf.Count then GuildOS.Perf:Count("raid data broadcast unchanged") end
            return
        end
        self._lastSentHash = hash
        GuildOS.CommSystem:SendMessage(GuildOS.CommSystem.MSG_TYPES.RAID_DATA, serialized)
    end
    -- Over frames (#764): a month of raids held one for 20 to 30 ms. A newer broadcast takes the place of one still
    -- being written, and keeps its "whatever changed" (somebody asked for it).
    local CS, before = GuildOS.CommSystem, self._raidJob
    if before then
        before.job.dropped = true
        ifChanged = ifChanged and before.ifChanged
        self._raidJob = nil
    end
    if CS.SerializeOver then
        local mine = { ifChanged = ifChanged, job = {} }
        self._raidJob = mine
        local job = CS:SerializeOver(payload, true, send)
        mine.job = job
        return
    end
    local LibSerialize = LibStub("GuildOS-LibSerialize")
    send(LibSerialize.SerializeEx and LibSerialize:SerializeEx({ stable = true }, payload) or LibSerialize:Serialize(payload))
end

-- Reached only through CommSystem:OnMessageReceived, which has checked the sender is an officer
-- and the channel GUILD (issue #78). Any other caller must check the same.
function RaidTracker:HandleIncoming(data)
    if not GuildOS:IsOfficer() then return end

    local LibSerialize = LibStub("GuildOS-LibSerialize")
    local ok, payload = LibSerialize:Deserialize(data)
    if not ok or type(payload) ~= "table" then return end

    -- The Raid tracker switched off: its db was never made, and a peer's data has nowhere to go.
    local raidDB = GuildOS.db and GuildOS.db.raidTracker
    if type(raidDB) ~= "table" then return end
    if not raidDB.attendance then raidDB.attendance = {} end
    if not raidDB.sessions   then raidDB.sessions   = {} end
    -- Whether this broadcast changed anything here: a session, or a peer's attendance record taken over
    -- this client's. Only then is there a merge pass and a rebuild of attendance to run (the five-minute
    -- rebroadcast, most of the time, changes nothing). A taken record must be rebuilt over: attendance is
    -- this client's sessions' answer, and an older client's inflated count would otherwise stay.
    local changed = false

    -- Merge attendance.
    -- New format: attendance[groupTag][playerKey] = { raids, ... }
    -- Old format (peers not yet updated): attendance[playerKey] = { raids, ... }
    -- Detect by checking whether the first value is a player record (has .raids/.lastRaid).
    local function mergePlayerRecord(localGroup, playerKey, incoming)
        if type(incoming) ~= "table" then return end
        local existing = localGroup[playerKey]
        local inRaids, exRaids = incoming.raids or 0, existing and existing.raids or 0
        if not existing or inRaids > exRaids
            or (inRaids == exRaids and (incoming.lastRaid or 0) > (existing.lastRaid or 0)) then
            localGroup[playerKey] = incoming
            changed = true
        end
    end

    -- A core's name as this client has it (web #928). By the Discord tag the sender gives with it first:
    -- the core holding that tag here, whatever either client calls it (after two cores swapped names on
    -- Discord, the old "Alfa" is the other core here). With no tag (a client from before, an officers'
    -- core), by the name: an officer whose client has not followed a rename yet still sends the old one,
    -- or the tag an older addon named the core by, and Points:CoreNamed walks this client's renames and
    -- the Discord names and tags its cores carry. A name it does not know stays as it came.
    local P, CM = GuildOS.Points, GuildOS.CoreManager
    local sentTags = type(payload.coreTags) == "table" and payload.coreTags or {}
    local function hereName(tag, discordTag)
        if type(tag) ~= "string" or tag == "" then return tag end
        local held = CM and CM.TagHolder and CM:TagHolder(discordTag or sentTags[tag])
        if held then return held end
        if not (P and P.CoreNamed) then return tag end
        return P:CoreNamed(tag) or tag
    end

    for rawKey, outerVal in pairs(payload.attendance or {}) do
        if type(outerVal) == "table" then
            if outerVal.raids ~= nil or outerVal.lastRaid ~= nil then
                -- Old flat format: the key is playerKey, outerVal is attendance data
                if not raidDB.attendance[""] then raidDB.attendance[""] = {} end
                mergePlayerRecord(raidDB.attendance[""], GuildOS:LocalMemberKey(rawKey), outerVal)
            else
                -- New nested format: the key is groupTag, outerVal is { playerKey → data }
                local outerKey = hereName(rawKey)
                if not raidDB.attendance[outerKey] then
                    raidDB.attendance[outerKey] = {}
                end
                local localGroup = raidDB.attendance[outerKey]
                for playerKey, incoming in pairs(outerVal) do
                    -- The sending officer's key, as this client keys the member (issue #97).
                    mergePlayerRecord(localGroup, GuildOS:LocalMemberKey(playerKey), incoming)
                end
            end
        end
    end

    -- Apply tombstones sent by the peer (sessions they deleted)
    local deleted = raidDB.deletedSessions
    if deleted == nil then deleted = {}; raidDB.deletedSessions = deleted end
    for sessionID, _ in pairs(payload.deletedSessions or {}) do
        deleted[sessionID] = true
        if raidDB.sessions[sessionID] ~= nil then
            raidDB.sessions[sessionID] = nil  -- purge if we still had it
            RaidTracker:TotalsChanged()
            changed = true
        end
    end

    -- Merge sessions: add any session we don't already have,
    -- but never re-insert sessions that have been tombstoned or that we merged away (issue #197).
    -- A folded half comes back only when the session it went into is gone here (a peer deleted
    -- it), or its night would be lost. Each fold points to an earlier id, so the walk ends.
    local merged = raidDB.mergedSessions or {}
    local function foldedHere(id)
        local into = merged[id]
        while into and not raidDB.sessions[into] do into = merged[into] end
        return into ~= nil
    end
    for sessionID, session in pairs(payload.sessions or {}) do
        -- A copy relayed by an officer on an older addon lost what that addon did not know to
        -- send: the size, the pug-night mark and the difficulty. The next copy that carries them
        -- fills them in.
        local mine = raidDB.sessions[sessionID]
        if type(mine) == "table" and type(session) == "table" then
            local sz = tonumber(session.size)
            if mine.size == nil and sz and sz > 0 then mine.size, changed = sz, true end
            if mine.difficulty == nil and tonumber(session.difficulty) then
                mine.difficulty, changed = tonumber(session.difficulty), true
            end
            if mine.isGuildRaid == nil and session.isGuildRaid ~= nil then
                mine.isGuildRaid, changed = session.isGuildRaid == true, true
            end
        end
        -- Past TOMBSTONE_AGE a deletion here may have been forgotten: a session that old is not taken
        -- (audit R5), or an officer on an older addon, who sends everything, would bring it back.
        local tooOld = (tonumber(type(session) == "table" and session.startTime) or tonumber(sessionID) or 0)
            < GetServerTime() - TOMBSTONE_AGE
        if not tooOld and not deleted[sessionID] and not raidDB.sessions[sessionID] and not foldedHere(sessionID) then
            if type(session) == "table" and type(session.players) == "table" then
                session.players = GuildOS:LocalizeMemberTable(session.players)   -- issue #97
            end
            if type(session) == "table" then
                session.groupTag = hereName(session.groupTag, session.coreTag)   -- web #928
                session.coreTag = nil
            end
            raidDB.sessions[sessionID] = session
            RaidTracker:TotalsChanged()
            changed = true
        end
    end

    if not changed then return end

    -- Deduplicate: multiple officers may have broadcast the same raid with
    -- slightly different startTimes. Run a debounced merge so all incoming
    -- broadcasts are collected before the merge pass fires.
    if _mergeDebounceTimer then
        _mergeDebounceTimer:Cancel()
    end
    _mergeDebounceTimer = C_Timer.NewTimer(3, function()
        _mergeDebounceTimer = nil
        RaidTracker:MergeDuplicateSessions()
        -- Refresh UI if the raids panel is open
        if GuildOS.RaidsPanelOpen then
            GuildOS:RefreshRaidsPanel(
                GuildOS.RaidsPanelOpen.sessionContent,
                GuildOS.RaidsPanelOpen.attContent,
                GuildOS.RaidsPanelOpen.statusText
            )
        end
    end)
end

----------------------------------------------------------------------
-- Export attendance data as TMB-compatible JSON.
-- groupTag = nil → use the current active group tag.
----------------------------------------------------------------------
function RaidTracker:ExportForTMB(groupTag)
    groupTag = groupTag or self:GetCurrentGroup()
    local total = self:GetTotal25ManSessions(groupTag)
    if total == 0 then
        local label = groupTag ~= "" and groupTag or L["default"]
        return nil, self:ProgLabel(L["No 25-man raids recorded for group: "]) .. label
    end

    local att = GuildOS.db.raidTracker and GuildOS.db.raidTracker.attendance or {}
    local groupAtt = att[groupTag] or {}
    local lines = {}
    table.insert(lines, "{")

    local entries = {}
    for playerKey, data in pairs(groupAtt) do
        local name = playerKey:match("^([^-]+)")
        local raids25 = data.raids25 or 0
        if name and raids25 > 0 then
            local pct = self:GetAttendance25ManPercent(playerKey, groupTag)
            table.insert(entries, {
                name = name,
                pct = pct,
                raids = raids25,
            })
        end
    end
    table.sort(entries, function(a, b) return a.name < b.name end)

    for i, e in ipairs(entries) do
        local comma = (i < #entries) and "," or ""
        table.insert(lines, string.format('  "%s": {"attendance_percentage": %d, "raids_attended": %d, "raids_total": %d}%s',
            e.name, e.pct, e.raids, total, comma))
    end

    table.insert(lines, "}")
    return table.concat(lines, "\n"), nil
end

----------------------------------------------------------------------
-- One-time migration: detect old flat attendance format and rebuild.
-- Old format: attendance[playerKey] = { raids, lastRaid, ... }
-- New format: attendance[groupTag][playerKey] = { raids, lastRaid, ... }
----------------------------------------------------------------------
function RaidTracker:MigrateAttendanceIfNeeded()
    local att = GuildOS.db.raidTracker and GuildOS.db.raidTracker.attendance or {}
    -- Inspect the first entry only to detect the old flat format
    local _, v = next(att)
    if type(v) == "table" and (v.raids ~= nil or v.lastRaid ~= nil or v.raids25 ~= nil) then
        GuildOS:Print(L["|cffFFAA00GuildOS: Old attendance format detected. Rebuilding per group…|r"])
        self:RebuildAttendanceFromSessions()
    end
end
