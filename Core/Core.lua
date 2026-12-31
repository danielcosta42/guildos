----------------------------------------------------------------------
-- Guild OS - Core
-- Global namespace bootstrap, database lifecycle, event handling.
-- Constants are defined in Core/Config.lua (loaded first).
----------------------------------------------------------------------
local ADDON_NAME, ns = ...

-- Safety net: Config.lua should have run first, but guard defensively.
_G.GuildOS = _G.GuildOS or {}
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)

-- Attach the file-local namespace table (only accessible from this file)
GuildOS.ns = ns

-- The frames Guild OS made this session (/gos debug mem, memory audit). The client never frees a frame, so
-- the number only grows: a screen that redraws while it stays put reuses what it made. Every GuildOS file
-- that makes frames takes CreateFrame through this counter, by a local at its top
--   local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end
-- The global is never replaced: a hook on it would run for every addon and the game itself. Not counted: the
-- libraries and the children a template makes for a frame.
GuildOS.framesMade = 0

-- Which file runs at stack `level` (1: the function that asks), as "Modules/GuildMap": /gos debug mem who names
-- by it whose scripts and timers allocate (Core/MemWho.lua, issue #501). Nil without a stack reader.
function GuildOS._CallerLabel(level)
    local line
    if debugstack then
        line = debugstack((level or 1) + 1, 1, 0)
    elseif type(debug) == "table" and debug.getinfo then
        local info = debug.getinfo((level or 1) + 1, "S")
        line = info and info.source
    end
    if type(line) ~= "string" then return nil end
    local dir, file, at = line:match("([%w_%-]+)[/\\]([%w_%-]+)%.lua\"?%]?:?(%d*)")
    if not dir then return nil end
    return dir .. "/" .. file, at ~= "" and at or nil   -- and the line, where the stack says it (Spikes:Caller)
end

-- Each frame made here, with the file that made it (weak keys: the game never frees a frame, a test may).
local framesBy = setmetatable({}, { __mode = "k" })
GuildOS._FramesBy = framesBy
function GuildOS.CountedCreateFrame(...)
    GuildOS.framesMade = GuildOS.framesMade + 1
    local f = _G.CreateFrame(...)
    if f then
        framesBy[f] = GuildOS._CallerLabel(2) or false
        local S = rawget(GuildOS, "Spikes")
        if S and S.active then S:OnFrameMade(f, framesBy[f] or "?") end
    end
    return f
end
local CreateFrame = GuildOS.CountedCreateFrame

-- The game's C_Timer as GuildOS files take it, by a local at their top (2.16.0-perf3):
--   local C_Timer = GuildOS.Timer or C_Timer
-- While /gos debug spikes records, a callback given to After, NewTimer or NewTicker is timed under the file that
-- started it; otherwise the game's own function is called with the callback as given. The global is never replaced
-- (the game's secure code calls it too), and the game's table is read at each call (tests swap it). A function the
-- game's table lacks reads nil here too, so `C_Timer.After and ...` tests still work.
do
    local function timed(name)
        return function(delay, fn, ...)
            local S = rawget(GuildOS, "Spikes")
            if S and S.active and type(fn) == "function" then
                fn = S.Timed("timer " .. S:Caller(2), fn)
            end
            return _G.C_Timer[name](delay, fn, ...)
        end
    end
    local wrapped = { After = timed("After"), NewTimer = timed("NewTimer"), NewTicker = timed("NewTicker") }
    GuildOS.Timer = setmetatable({}, { __index = function(_, k)
        local real = _G.C_Timer
        local f = type(real) == "table" and real[k] or nil
        if type(f) == "function" and wrapped[k] then return wrapped[k] end
        return f
    end })
end
local C_Timer = GuildOS.Timer

local L = GuildOS.L

----------------------------------------------------------------------
-- Session state (runtime-only, never persisted)
----------------------------------------------------------------------
GuildOS.State = {
    comm        = { lastBroadcast = 0, pendingMessages = {} },
    lootMaster  = {},
    recruitment = {},
    raid        = {},
    consumables = {},
    raidCD      = { state = {}, members = {} },
    errors      = {},  -- session error ring (see GuildOS:RecordError / /guildos errors)
    -- What failed to start (GuildOS:RunStartup) and what this client lacks
    -- (GuildOS:RecordMissing). Feeds /guildos errors and the login line.
    startup     = { failed = {}, failedFeatures = {}, stacks = {}, dropped = {} },
    missing     = {},
    perf        = { rows = {} },              -- GuildOS.Perf: calls and ms per label (issue #324)
    coalesce    = { at = {}, waiting = {} },  -- GuildOS:Coalesce: last run and the call held, per name
}

-- Confirmation dialogs, by name, in StaticPopup's own field names. Shown by GuildOS:ShowDialog
-- (UI/Helpers.lua) in GuildOS's own frame, never by StaticPopup (#315).
GuildOS.Dialogs = {}

----------------------------------------------------------------------
-- Database defaults
----------------------------------------------------------------------
local DB_DEFAULTS = {
    version = 1,
    members = {},    -- [name-realm] = { gear, professions, attunements, ... }
    settings = {
        sortBy = "level",
        sortAsc = false,
        showOffline = true,
        minimap = { hide = false },
        hijackGuildButton = true,  -- guild micro button / "J" opens Guild OS; an install that predates the quiet defaults keeps it. A fresh install is saved false (QuietDefaults)
        itemTooltip = "shift",     -- guild lines on item tooltips: "always", "shift" or "off"
        itemTooltipV2 = true,      -- the one-time move of "always" to "shift" is done (QuietDefaults)
        officerMaxRank = 1,  -- rank indexes 0..officerMaxRank are officers (GM + rank 1 by default)
        -- Web companion. Off until someone turns it on: the export carries the
        -- whole guild's gear, attunements and attendance, and a guild that does
        -- not use the site should not have that one mistyped command away.
        companion = false,
        modules = {
            raidTracker = true,
            lootTracker = true,
            lootMaster = true,
            consumableChecker = true,
            recruitment = true,
            trialTracker = true,
            officerNotes = true,
            commSystem = true,
            guildManager = true,
        },
    },
    myData = {},
    guildWishlists = {},  -- [lowerName] = { name, class, wishlist = {} }
    lootPrios = {},       -- [itemId(num)] = { {name, class, order}, ... } officer-set priorities
    raidTracker = {
        sessions = {},
        attendance = {},
        currentGroupTag = "",
        deletedSessions = {},  -- [sessionID] = true; permanent tombstone set
        mergedSessions = {},   -- [sessionID] = id it was folded into here; never sent (issue #197)
    },
    lootHistory = {},
    lootMaster = {
        rollDuration = 30,
        autoAnnounce = true,
        wishlistOnlyMode = false,
        awardHistory = {},
        disenchanter = "",
    },
    officerNotes = {},
    managementLog = {},  -- leadership action log (ring buffer; capped in GuildManager)
    firstSeen = {},      -- [playerKey] = timestamp first observed by GuildOS
    trials = {},
    altLinks = {},  -- [altKey] = mainKey  (officer-maintained, for account-wide attunement propagation)
    consumableChecks = { lastResults = {} },
    wishlists = {},   -- [charKey] = [{ itemId, itemLink, order, isOffspec }] — per-character wishlists
    cores = {},       -- [coreName] = { lootMaster, attendance, points, members }
}

----------------------------------------------------------------------
-- Event frame
----------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
eventFrame:RegisterEvent("PLAYER_GUILD_UPDATE")
-- pcall: a client that lacks an event raises on it (Compat.RegisterEvent, which loads later), and this
-- frame drives the whole addon.
pcall(eventFrame.RegisterEvent, eventFrame, "UI_SCALE_CHANGED")
pcall(eventFrame.RegisterEvent, eventFrame, "GUILD_RANKS_UPDATE")   -- a rank's officer chat flags (#464)
pcall(eventFrame.RegisterEvent, eventFrame, "DISPLAY_SIZE_CHANGED")

-- Borders and rules are one screen pixel at the scale they were drawn at (#369): size them again a
-- frame after a scale change, once UIParent has taken it in its own handler for the same event.
local function refreshHairlines()
    C_Timer.After(0, function() if GuildOS.UI then GuildOS.UI:RefreshHairlines() end end)
end

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local addon = ...
        if addon == ADDON_NAME then
            -- The files' load (issue #484): from Config.lua's first line to the TOC's last file; then, to this event,
            -- mostly the SavedVariables the client reads (whatever else the client did between counts too). Each stamp
            -- is debugprofilestop's, when the client has it.
            local t = GuildOS.Perf:Start()
            local first, last = rawget(GuildOS, "_loadStart"), rawget(GuildOS, "_loadEnd")
            if first and last then GuildOS.Perf:BootSpan("boot files", last - first) end
            if last and t then GuildOS.Perf:BootSpan("boot SavedVariables", t - last) end
            -- The load's steps with the Lua heap at each (/gos debug spikes): the files, the SavedVariables, the events.
            local S = GuildOS.Spikes
            if S then
                S:Mark("start", first, rawget(GuildOS, "_loadStartKB"))
                S:Mark("files", last, rawget(GuildOS, "_loadEndKB"))
                S:Mark("SavedVariables", t)
                S:OnAddonLoaded()
            end
            GuildOS:Initialize()
            GuildOS.Perf:Boot("boot ADDON_LOADED", t)
        end
    elseif event == "PLAYER_LOGIN" then
        local t = GuildOS.Perf:Start()
        if GuildOS.Spikes then GuildOS.Spikes:Mark("to PLAYER_LOGIN (every addon)") end
        GuildOS:OnLogin()
        GuildOS.Perf:Boot("boot PLAYER_LOGIN", t)
        if GuildOS.Spikes then GuildOS.Spikes:Mark("PLAYER_LOGIN") end
    elseif event == "PLAYER_ENTERING_WORLD" then
        local isInitialLogin, isReloadingUi = ...
        if isInitialLogin or isReloadingUi then refreshHairlines() end
        local t = (isInitialLogin or isReloadingUi) and GuildOS.Perf:Start()
        if t and GuildOS.Spikes then GuildOS.Spikes:Mark("to PLAYER_ENTERING_WORLD") end
        GuildOS:OnEnterWorld(isInitialLogin, isReloadingUi)
        if t then
            GuildOS.Perf:Boot("boot PLAYER_ENTERING_WORLD", t)
            if GuildOS.Spikes then GuildOS.Spikes:Mark("PLAYER_ENTERING_WORLD") end
        end
    elseif event == "GUILD_ROSTER_UPDATE" then
        GuildOS:OnGuildRosterUpdate()
    elseif event == "PLAYER_GUILD_UPDATE" then
        -- Joined, left or changed guild: asked again (StillOnGuildDB, #471).
        GuildOS:ForgetOnGuildDB()
        GuildOS:OnGuildRosterUpdate()
    elseif event == "GUILD_RANKS_UPDATE" then
        if GuildOS.db then GuildOS:ScheduleOfficerDetection() end
    elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
        refreshHairlines()
    end
end)

----------------------------------------------------------------------
-- Initialization
----------------------------------------------------------------------
function GuildOS:Initialize()
    -- WoW leaves a SavedVariable nil until it is first written. Lite saves under its own name (DB_GLOBAL,
    -- GuildOSLiteDB) and GuildOSDB is pointed at it, so every reader of GuildOSDB reads Lite's.
    if self.DB_GLOBAL == "GuildOSLiteDB" then
        if type(GuildOSLiteDB) ~= "table" then GuildOSLiteDB = {} end
        GuildOSDB = GuildOSLiteDB
    end
    if not GuildOSDB then GuildOSDB = {} end

    -- From now on our channels join after the game's own (issue #494).
    self:ArmChannelGate()

    -- The interface style is the account's, and is settled before anything is drawn (#122).
    if self.Style then self.Style:Resolve() end

    self:RegisterSyncPrefix()

    self:Print("v" .. self.VERSION .. " |cffFFD700by Chehul|r" .. L[" loaded. Type |cffFFD700/guildos|r to open."])
end

----------------------------------------------------------------------
-- Per-guild DB resolution
----------------------------------------------------------------------
-- The realm a db key is made with, and a guild's db key, "<guild>-<realm>": the one place each is built.
-- On retail a guild spans connected realms, so it is the guild's home realm (`GuildOS:GuildRealm`):
-- one guild, one database, whichever of its realms a character is on (ADR-0026).
local function dbRealm()
    return GuildOS:GuildRealm() or "Unknown"
end
local function guildDBKey(guildName) return guildName .. "-" .. dbRealm() end

-- Quieter defaults: the item tooltip's guild line on Shift, the guild button left to the game for a new install.
-- A saved "always" is the same whether the player chose it or the old default wrote it, so every guild db
-- on "always" (or with no value) moves to "shift" once, flagged by settings.itemTooltipV2; "shift" and "off" are
-- choices and stay, and so does an "always" picked again after the move (the flag is set by then).
-- The guild button: an account is a fresh install when its saved variables hold no guild database yet.
-- Only then is GuildOSDB._quietButton set, and every guild db created on the account after that is saved
-- with `hijackGuildButton = false`. An older install keeps what it had (nothing saved reads as on).
function GuildOS.IsFreshInstall(root)
    if root._quietButton ~= nil or root._dbVersion then return false end
    if root.version or root.members or root.settings then return false end
    for _, v in pairs(root) do
        if type(v) == "table" and type(v.settings) == "table" then return false end
    end
    return true
end

-- Runs on a guild db once its defaults are applied. `isNew`: its settings were just created.
function GuildOS.QuietDefaults(guildDB, root, isNew)
    local s = guildDB.settings
    if type(s) ~= "table" then return end
    if isNew then
        if root._quietButton == true then s.hijackGuildButton = false end
    elseif s.itemTooltipV2 == nil then
        if s.itemTooltip == nil or s.itemTooltip == "always" then s.itemTooltip = "shift" end
        s.itemTooltipV2 = true
    end
end

function GuildOS:ResolveGuildDB()
    local t = self.Perf:Start()
    local ok = self:_ResolveGuildDB()
    self.Perf:Boot("boot ResolveGuildDB", t)
    return ok
end

function GuildOS:_ResolveGuildDB()
    local realmName = dbRealm()
    local dbKey, guilded, guildName
    if IsInGuild() then
        guildName = GetGuildInfo("player")
        if not guildName then return false end  -- in a guild but name not ready; caller retries
        dbKey = guildDBKey(guildName)
        guilded = true
    else
        -- Guildless: boot against a per-realm fallback DB so the guild finder,
        -- minimap and commands still work. Guild-scoped data just stays
        -- empty, and the player switches to the real guild DB once they join one.
        dbKey = "_noguild-" .. realmName
        guilded = false
    end

    -- Already resolved to this key
    if self.guildKey == dbKey and self.db then
        self.isGuilded = guilded
        self.dbGuildName = guildName
        return true
    end

    local freshInstall = self.IsFreshInstall(GuildOSDB)
    if freshInstall then GuildOSDB._quietButton = true end

    -- Migration from the pre-guild-keyed flat structure. Only meaningful when
    -- guilded, so legacy data lands under the real guild key (never _noguild);
    -- a guildless boot leaves _dbVersion untouched so a later guilded boot migrates.
    if guilded and not GuildOSDB._dbVersion then
        if GuildOSDB.version or GuildOSDB.members or GuildOSDB.settings then
            local oldData = {}
            for k, v in pairs(GuildOSDB) do
                oldData[k] = v
            end
            wipe(GuildOSDB)
            GuildOSDB[dbKey] = oldData
        end
        GuildOSDB._dbVersion = 2
    end

    if not GuildOSDB[dbKey] then
        GuildOSDB[dbKey] = {}
        -- GuildOS Lite (issue #480): a database made now has read no roster whole yet (CompanionExport).
        if self.IS_LITE then self.liteFreshDB = true end
    end

    -- Apply defaults
    local guildDB = GuildOSDB[dbKey]
    local newSettings = guildDB.settings == nil
    for k, v in pairs(DB_DEFAULTS) do
        if guildDB[k] == nil then
            if type(v) == "table" then
                guildDB[k] = self:DeepCopy(v)
            else
                guildDB[k] = v
            end
        end
    end

    self.QuietDefaults(guildDB, GuildOSDB, newSettings)

    -- Every guildless character on the account and realm shares this db. A guild's recruitment ad
    -- that reached it (a character who joined mid-session stays on it until the next login) made the
    -- next character with no guild at all be asked to post it (#150): it never stays here.
    if not guilded then guildDB.guildRecruitment = nil end
    -- Audit #448 (alianca.md §3.4): the ambassador pact and its whisper sync are gone, and what they kept goes
    -- too. The old pact's public channel (GOS<TAG>) is the client's saved channel: its name is kept until
    -- each of the account's characters has left it once (AllianceChat, per character).
    -- The guilds blocked here stay blocked (db.allianceLinkBlocked), the old pact's own list joining them.
    local pact = guildDB.alliance
    if type(pact) == "table" and type(pact.tag) == "string" and not guildDB.allianceLeaveChannel then
        local tag = pact.tag:upper():gsub("[^A-Z0-9]", "")
        if tag ~= "" then guildDB.allianceLeaveChannel = "GOS" .. tag:sub(1, 12) end
    end
    if type(pact) == "table" and type(pact.blocked) == "table" then
        guildDB.allianceLinkBlocked = type(guildDB.allianceLinkBlocked) == "table" and guildDB.allianceLinkBlocked or {}
        for name, on in pairs(pact.blocked) do
            if type(name) == "string" and on == true then guildDB.allianceLinkBlocked[name] = true end
        end
    end
    guildDB.alliance, guildDB.allianceData, guildDB.allianceBoard = nil, nil, nil

    -- Before any module converts it to the compact format (release safety S2): what the conversion replaces is
    -- kept as the previous version had it, for a few days (Modules/Backup.lua).
    if self.Backup and self.Backup.KeepBeforeUpgrade then
        local t = self.Perf:Start()
        self:SafeCall(self.Backup.KeepBeforeUpgrade, self.Backup, guildDB, dbKey)
        self.Perf:Boot("boot Backup", t)
    end

    self.db = guildDB
    self.guildKey = dbKey
    self.isGuilded = guilded
    -- The guild's name as the game gave it when the db was chosen: StillOnGuildDB compares the guild against it (#471).
    self.dbGuildName = guildName
    self._onDB, self._onDBName = nil, nil
    -- When each of the account's databases was last opened (Settings › Data and support, memoria.md).
    if self.StampGuildDBs then
        local t = self.Perf:Start()
        self:SafeCall(self.StampGuildDBs, self)
        self.Perf:Boot("boot StampGuildDBs", t)
    end
    return true
end

-- True while this character is in the guild whose db is loaded. The db is resolved at login only:
-- a character who joins, leaves or changes guild mid-session keeps the old one until the next, and
-- one guild's data must not be written into another's, nor into the guildless db (#150).
function GuildOS:IsOnGuildDB()
    if not (IsInGuild() and self.isGuilded) then return false end
    local name = GetGuildInfo("player")
    return name ~= nil and guildDBKey(name) == self.guildKey
end

-- Whether the character is still in the guild whose db is loaded, for the hidden channels (#471), asked on every
-- channel line: its guild's name against the one the db was chosen with (SameGuildName, whatever the realm's spelling),
-- answered again whenever the game's name changes and on every PLAYER_GUILD_UPDATE (ForgetOnGuildDB). The game
-- answers no guild for a moment during a reload, a zone change or a login while IsInGuild() still says yes: the last
-- answer stands then. Only IsInGuild() false that lasts GUILD_SETTLE seconds is no guild (a /gquit, a removal).
-- True with no db resolved (a harness's db), as nothing then says it is another guild's.
GuildOS.GUILD_SETTLE = 60
function GuildOS:ForgetOnGuildDB()
    self._onDB, self._onDBName = nil, nil
end
function GuildOS:StillOnGuildDB()
    if self.guildKey == nil then return true end
    local name = GetGuildInfo and GetGuildInfo("player")
    if self.Compat and self.Compat.IsSecret and self.Compat.IsSecret(name) then return self._onDB ~= false end
    if type(name) ~= "string" or name == "" then
        if IsInGuild and IsInGuild() then
            self._onDBGone = nil
            return self._onDB ~= false
        end
        local t = (GetTime and GetTime()) or 0
        self._onDBGone = self._onDBGone or t
        if t - self._onDBGone < self.GUILD_SETTLE then return self._onDB ~= false end
        name = false
    else
        self._onDBGone = nil
    end
    if self._onDB ~= nil and name == self._onDBName then return self._onDB end
    local on
    if not name then
        on = false
    elseif self.dbGuildName then
        on = self.isGuilded ~= false and self.SameGuildName ~= nil and self.SameGuildName(name, self.dbGuildName)
    else
        on = self:IsOnGuildDB()
    end
    self._onDBName, self._onDB = name, on and true or false
    return self._onDB
end

-- The hidden channels (the alliance's, the family's) each of the account's characters joined, at the account's root
-- (#471): { [character] = { [lower-case name] = true } }. A guild's db holds its own record, and a character that
-- changed guild logs in with another db and the game rejoining the old channel; this one it still holds.
function GuildOS:HiddenChannels()
    if type(GuildOSDB) ~= "table" then return nil end
    GuildOSDB._hiddenChannels = type(GuildOSDB._hiddenChannels) == "table" and GuildOSDB._hiddenChannels or {}
    local me = self:GetPlayerKey((self.Compat and self.Compat.PlayerName and self.Compat.PlayerName()) or "?", GetRealmName and GetRealmName())
    local mine = GuildOSDB._hiddenChannels[me]
    if type(mine) ~= "table" then
        mine = {}
        GuildOSDB._hiddenChannels[me] = mine
    end
    return mine
end

function GuildOS:NoteHiddenChannel(name, joined)
    local mine = type(name) == "string" and self:HiddenChannels()
    if mine then mine[name:lower()] = joined and true or nil end
end

-- Leaves every channel this character is in that starts with `prefix` ("GOSA", "GOSF"), is one of ours (recorded
-- here, or of the exact shape `isShape` says) and is not `current`, the one in force. Of `prefix`'s names, the record
-- keeps only what is still joined. How many it left.
function GuildOS:LeaveForeignChannels(prefix, isShape, current)
    -- `current` may also be a list of names: the channel in force and the one still listened on (specs/156 §4).
    local keep = {}
    for _, n in ipairs(type(current) == "table" and current or { current }) do
        if type(n) == "string" then keep[n:lower()] = true end
    end
    prefix = prefix:lower()
    local mine = self:HiddenChannels() or {}
    local joined, left = {}, 0
    for _, ch in ipairs(self.Compat.JoinedChannels and self.Compat.JoinedChannels() or {}) do
        local name = ch.name
        local low = type(name) == "string" and name:lower()
        if low and low:sub(1, #prefix) == prefix then
            if not keep[low] and (mine[low] or isShape(name)) then
                self.Compat.LeaveChannel(name)
                mine[low] = nil
                left = left + 1
            else
                joined[low] = true
            end
        end
    end
    for low in pairs(mine) do
        if low:sub(1, #prefix) == prefix and not joined[low] and not keep[low] then mine[low] = nil end
    end
    return left
end

----------------------------------------------------------------------
-- Our channels join after the game's own (issue #494). The game numbers a channel with the lowest free number, and
-- ours (the alliance's, the family's) used to join at login before General and Trade did: the player found them on
-- /1 and /2. Every join of ours goes through GuildOS:JoinChannelLate, held from the addon's load until the game's
-- channels (General, and Trade and LocalDefense where the zone has them) are listed, or CHANNEL_WAIT seconds after the
-- first PLAYER_ENTERING_WORLD in a place with none (an instance). Held in combat too.
--
-- Nothing is ever left to move it: the game never numbers a joined channel again, so a number we gave up would only
-- stay empty, and the rejoin would take it back.
--
-- The gate alone is not enough (#537): it opens once, at the first of the game's channels, and the game joins
-- others later: Trade and LocalDefense only on reaching a city, LookingForGroup and a zone's General after a loading
-- screen, a saved channel whenever the server answers. Each takes the lowest free number, after ours: the family's
-- channel on /2 and Trade on /3. So once the gate is open, every change to the channel list (CHANNEL_UI_UPDATE, a
-- YOU_JOINED / YOU_CHANGED notice, a loading screen) is looked at a moment later, and when a channel that is not ours
-- sits after one of ours, ours are moved to the end with the game's own reorder (Compat.SwapChannels, the chat
-- settings' arrows): never in combat or a chat lockdown, the others keeping their order among themselves.
----------------------------------------------------------------------
GuildOS.CHANNEL_WAIT = 12     -- seconds after the first PLAYER_ENTERING_WORLD the game's channels are waited for
GuildOS.CHANNEL_SETTLE = 2    -- seconds from the first of the game's channels listed, for the rest of the zone's

local chan = { armed = false, open = false, queue = {}, providers = {} }
local reorderLater   -- the reorder's look, a moment later (below)

local function chanClock() return (GetTime and GetTime()) or 0 end

-- `fn()` answers the name of a channel a module holds as GuildOS's own right now and the password it joins with; nil
-- when it holds none (no alliance, the room turned off, no family). A held join asked with `opts.own` goes only while
-- its channel is still claimed so, and with the password claimed then.
function GuildOS:RegisterOwnChannel(fn)
    if type(fn) == "function" then chan.providers[#chan.providers + 1] = fn end
end

-- The channels the modules claim now, by lower-case name: { name, password }.
function GuildOS:OwnChannels()
    local out = {}
    for _, fn in ipairs(chan.providers) do
        local ok, name, password = pcall(fn)
        if ok and type(name) == "string" and name ~= "" then
            out[name:lower()] = { name = name, password = password }
        end
    end
    return out
end

-- Whether a join asked for now waits: before the game's channels are in, and in combat. Not before the gate is armed
-- (GuildOS:Initialize, at ADDON_LOADED): a test that never loads the addon joins at once.
function GuildOS:ChannelJoinsHeld()
    if not chan.armed then return false end
    return not chan.open or self.Compat.InCombat()
end

-- Whether a join of `name` is waiting in the queue (the probe says "held", not "no number").
function GuildOS:ChannelJoinHeld(name)
    if type(name) ~= "string" then return false end
    for _, item in ipairs(chan.queue) do
        if item.name:lower() == name:lower() then return true end
    end
    return false
end

local function joinNow(item)
    local Compat = GuildOS.Compat
    chan.joined = chan.joined or {}
    chan.joined[item.name:lower()] = true   -- ours from here on, for the reorder (the probe's included)
    if Compat.ChannelId(item.name) > 0 then return true end   -- in already: a /reload, or the game rejoined it
    if item.permanent then return Compat.JoinChannel(item.name) end
    return Compat.JoinPrivateChannel(item.name, item.password)
end

-- The join `item` stands for, as it should go now: nil when its owner no longer claims the channel (`own`).
local function wanted(item, own)
    if not item.own then return item end
    local still = own[item.name:lower()]
    if not still then return nil end
    return { name = item.name, password = still.password, permanent = item.permanent }
end

-- Joins channel `name` (with `password`, not saved by the client for the next login; `opts.permanent` joins it as a
-- saved channel, as JoinChannelByName does) now, or once the game's own channels are in. `opts.owner` names who asks:
-- a later ask of the same owner replaces one still held, so a channel renamed meanwhile is not joined too, and
-- GuildOS:CancelChannelJoin(nil, owner) calls it off. `opts.own`: the channel must be one a module claims
-- (GuildOS:RegisterOwnChannel), now and when a held join goes. True when the join went now; false and true when it is
-- held; false when it is not wanted or the client could not join.
function GuildOS:JoinChannelLate(name, password, opts)
    if type(name) ~= "string" or name == "" then return false, false end
    opts = type(opts) == "table" and opts or {}
    local item = { name = name, password = password, permanent = opts.permanent and true or false, owner = opts.owner,
                   own = opts.own and true or false }
    local low = name:lower()
    for i = #chan.queue, 1, -1 do
        local q = chan.queue[i]
        if q.name:lower() == low or (item.owner ~= nil and q.owner == item.owner) then table.remove(chan.queue, i) end
    end
    if self:ChannelJoinsHeld() then
        chan.queue[#chan.queue + 1] = item
        return false, true
    end
    local now = wanted(item, item.own and self:OwnChannels() or nil)
    if not now then return false, false end
    return joinNow(now) and true or false, false
end

-- Calls off a held join: of channel `name`, or every one `owner` asked for (an alliance or a family that ended, the
-- room turned off, a probe over).
function GuildOS:CancelChannelJoin(name, owner)
    local low = type(name) == "string" and name:lower() or nil
    for i = #chan.queue, 1, -1 do
        local q = chan.queue[i]
        if (low and q.name:lower() == low) or (owner ~= nil and q.owner == owner) then table.remove(chan.queue, i) end
    end
end

local function flush()
    if GuildOS:ChannelJoinsHeld() or #chan.queue == 0 then return end
    local queue, own = chan.queue, nil
    chan.queue = {}
    for _, item in ipairs(queue) do
        if item.own then own = own or GuildOS:OwnChannels() end
        local now = wanted(item, own)
        if now then GuildOS:SafeCall(joinNow, now) end
    end
end

local function anyGameChannel(list)
    for _, ch in ipairs(list) do
        if GuildOS.Compat.IsZoneChannel(ch.name) then return true end
    end
    return false
end

local checkChannels

-- The gate opens: the channel list is not looked at any more, and only the end of a fight lets held joins go.
local function openGate()
    chan.open = true
    if chan.frame then
        for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "CHANNEL_UI_UPDATE", "CHAT_MSG_CHANNEL_NOTICE" }) do
            pcall(chan.frame.UnregisterEvent, chan.frame, event)
        end
    end
    flush()
    if chan.orderFrame then reorderLater() end
end

checkChannels = function()
    if not chan.armed then return end
    if chan.open then
        flush()
        return
    end
    if not chan.deadline then return end   -- nothing to look at before the world
    local now = chanClock()
    if now >= chan.deadline then
        -- No channel of the game's in sight (an instance login): ours join anyway, since the family's and the
        -- alliance's chat matter in a dungeon too. They take the low numbers for this session only: they are
        -- temporary, and on the next login the game's channels join first and ours after them.
        openGate()
        return
    end
    if not anyGameChannel(GuildOS.Compat.JoinedChannels()) then
        chan.zoneSince = nil
        return
    end
    chan.zoneSince = chan.zoneSince or now
    if now - chan.zoneSince >= GuildOS.CHANNEL_SETTLE then
        openGate()
    elseif not chan.recheck then
        chan.recheck = true
        GuildOS.Compat.After(GuildOS.CHANNEL_SETTLE - (now - chan.zoneSince) + 0.1, function()
            chan.recheck = nil
            GuildOS:SafeCall(checkChannels)
        end)
    end
end

function GuildOS:_OnChannelGateEvent(event)
    if event == "PLAYER_ENTERING_WORLD" and not chan.deadline then
        chan.deadline = chanClock() + self.CHANNEL_WAIT
        self.Compat.After(self.CHANNEL_WAIT + 0.1, function() GuildOS:SafeCall(checkChannels) end)
    end
    checkChannels()
end

-- From ADDON_LOADED: every join from here on waits for the game's channels. Once.
function GuildOS:ArmChannelGate()
    if chan.armed then return end
    chan.armed = true
    local f = CreateFrame("Frame")
    chan.frame = f
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "CHANNEL_UI_UPDATE", "CHAT_MSG_CHANNEL_NOTICE",
                              "PLAYER_REGEN_ENABLED" }) do
        self.Compat.RegisterEvent(f, event)
    end
    f:SetScript("OnEvent", function(_, event) GuildOS:SafeCall(GuildOS._OnChannelGateEvent, GuildOS, event) end)
    self:WatchChannelOrder()
    self:WatchChannelPasswords()
end

-- For /gos debug and the tests: where the gate stands.
function GuildOS:ChannelGateState()
    return { armed = chan.armed, open = chan.open, held = #chan.queue, swaps = chan.swaps or 0,
             reorderPending = chan.reorderTimer and true or false, reorderOff = chan.reorderOff and true or false,
             passwordBoxes = chan.passwordBoxes or 0 }
end

----------------------------------------------------------------------
-- Ours to the end (#537): see the gate's header above.
----------------------------------------------------------------------
GuildOS.CHANNEL_REORDER_DELAY = 1     -- seconds after a change to the channel list before it is looked at
GuildOS.CHANNEL_REORDER_RETRY = 5     -- seconds until a look a chat lockdown put off is tried again
GuildOS.CHANNEL_REORDER_STRIKES = 3   -- looks that find the fix just sent still to do: the client is not moving them
GuildOS.CHANNEL_REORDER_MAX = 40      -- swaps at most a session, whatever happens
GuildOS.CHANNEL_REORDER_STEP = 0.5    -- seconds between two swaps of one fix: one swap a look, never a batch a frame

-- Whether channel `name` is one of GuildOS's hidden channels: one a module claims now (the alliance's, the family's),
-- one recorded as joined (GuildOS:NoteHiddenChannel), one joined through GuildOS:JoinChannelLate this session (the
-- probe's), or a probe's a /reload cut short (its saved name, or the probes' exact shape). A player's channel is not.
function GuildOS:IsOwnHiddenChannel(name)
    if type(name) ~= "string" or name == "" or self.Compat.IsSecret(name) then return false end
    local low = name:lower()
    if chan.joined and chan.joined[low] then return true end
    if type(GuildOSDB) == "table" and type(GuildOSDB.probeChannelOpen) == "string"
        and GuildOSDB.probeChannelOpen:lower() == low then
        return true
    end
    if low:match("^gosprobe%d%d%d%d$") or low:match("^gosinv%d%d%d%d$") then return true end   -- the probes' shapes
    if self:OwnChannels()[low] then return true end
    local ok, mine = pcall(self.HiddenChannels, self)
    return ok and type(mine) == "table" and mine[low] == true
end

-- The game's password box for a hidden channel of ours (#564). A join of the family's or the alliance's channel with a
-- key that is no longer the channel's (a rotated key, an officer's relay older than the channel, another code), or the
-- game rejoining such a channel by itself, can make the client fire CHANNEL_PASSWORD_REQUEST and show its own box
-- asking the player for the channel's password: a box the player never asked for, about a channel they cannot see,
-- whose OK would join it as a saved channel. For a channel of ours (IsOwnHiddenChannel, or the family's or the
-- alliance's exact shape) the box is closed at once (the game's handler may run before or after ours, so a frame
-- later too), and the owner takes it as a refused key: said once, not joined again until the key changes or the
-- player asks, and a fresh key asked of the guild. A player's own channel keeps its box. The password is never read
-- or printed.
function GuildOS:IsHiddenChannelName(name)
    if not self:IsOwnHiddenChannel(name) then
        local F, A = rawget(self, "Family"), rawget(self, "AllianceLink")
        if not ((F and F.IsChannelShape and F.IsChannelShape(name))
                or (A and A.IsChannelShape and A.IsChannelShape(name))) then
            return false
        end
    end
    return true
end

function GuildOS:_OnChannelPasswordRequest(name)
    if type(name) ~= "string" or name == "" or self.Compat.IsSecret(name) then return false end
    name = name:match("^%d+%.%s*(.+)$") or name
    if not self:IsHiddenChannelName(name) then return false end
    chan.passwordBoxes = (chan.passwordBoxes or 0) + 1
    self.Compat.HideChannelPasswordBox(name)
    self.Compat.After(0, function() GuildOS.Compat.HideChannelPasswordBox(name) end)
    local low = name:lower()
    for _, key in ipairs({ "Family", "AllianceLink" }) do
        local M = rawget(self, key)
        if M and M.ChannelName and M._Refuse then
            local okName, mine = pcall(M.ChannelName, M)
            if okName and type(mine) == "string" and mine:lower() == low then
                self:SafeCall(M._Refuse, M, mine, "WRONG_PASSWORD")
                if M.Ask then self:SafeCall(M.Ask, M) end
            end
        end
    end
    return true
end

-- From ArmChannelGate: the watch on the game's password box. Once.
function GuildOS:WatchChannelPasswords()
    if chan.passwordFrame then return end
    local f = CreateFrame("Frame")
    chan.passwordFrame = f
    self.Compat.RegisterEvent(f, "CHANNEL_PASSWORD_REQUEST", true)
    f:SetScript("OnEvent", function(_, _, name)
        GuildOS:SafeCall(GuildOS._OnChannelPasswordRequest, GuildOS, name)
    end)
end

-- The swaps that put every channel of ours (`isOurs(name)`) after every channel that is not, for `list` as
-- Compat.JoinedChannels gives it: { { a, b }, ... } in order. Each takes the highest of ours with another channel
-- after it, to the number of the first of those others: only empty numbers lie between, so the others keep their
-- order among themselves, and so do ours. Empty when the order is right. Pure: the tests read it.
function GuildOS.PlanChannelOrder(list, isOurs)
    local slots, top = {}, 0
    for _, ch in ipairs(list or {}) do
        local n = tonumber(ch.num)
        if n and n > 0 then
            slots[n] = { name = ch.name, ours = isOurs(ch.name) and true or false }
            if n > top then top = n end
        end
    end
    local swaps = {}
    for _ = 1, top * top + 1 do
        local lastOther = 0
        for n = top, 1, -1 do
            if slots[n] and not slots[n].ours then lastOther = n break end
        end
        local mover
        for n = lastOther - 1, 1, -1 do
            if slots[n] and slots[n].ours then mover = n break end
        end
        if not mover then return swaps end
        local target
        for n = mover + 1, lastOther do
            if slots[n] and not slots[n].ours then target = n break end
        end
        slots[mover], slots[target] = slots[target], slots[mover]
        swaps[#swaps + 1] = { mover, target }
    end
    return swaps
end

local function planKey(swaps)
    local parts = {}
    for _, s in ipairs(swaps) do parts[#parts + 1] = s[1] .. ">" .. s[2] end
    return table.concat(parts, ",")
end

local reorderNow

reorderLater = function(delay)
    if chan.reorderTimer or chan.reorderOff then return end
    chan.reorderTimer = true
    GuildOS.Compat.After(delay or GuildOS.CHANNEL_REORDER_DELAY, function()
        chan.reorderTimer = nil
        GuildOS:SafeCall(reorderNow)
    end)
end

-- One look at the order, and the swaps it needs. Not before the gate opens (nothing of ours is in, and the game's
-- channels are still coming), not in combat (the end of the fight looks again), not in a chat lockdown (looked at
-- again a moment later). A fix is sent once; CHANNEL_REORDER_MAX swaps in the session and it stops for good: a client
-- that does not move them is never asked in a loop.
reorderNow = function()
    local Compat = GuildOS.Compat
    if chan.reorderOff or not chan.armed or not chan.open or not Compat.CanSwapChannels() then return end
    if Compat.InCombat() then
        chan.reorderAfterCombat = true
        return
    end
    if Compat.InChatLockdown and Compat.InChatLockdown() then
        reorderLater(GuildOS.CHANNEL_REORDER_RETRY)
        return
    end
    local swaps = GuildOS.PlanChannelOrder(Compat.JoinedChannels(), function(name)
        return GuildOS:IsOwnHiddenChannel(name)
    end)
    if #swaps == 0 then
        chan.lastPlan, chan.strikes = nil, 0
        return
    end
    local key = planKey(swaps)
    if chan.lastPlan == key then
        -- The same fix as last time: the client has not answered it yet, or did not take it. A swap is its own undo,
        -- so it is never sent twice; looked at again a little later, and given up after a few looks (the next
        -- loading screen tries once more).
        chan.strikes = (chan.strikes or 0) + 1
        if chan.strikes >= GuildOS.CHANNEL_REORDER_STRIKES then return end
        reorderLater(GuildOS.CHANNEL_REORDER_RETRY)
        return
    end
    chan.lastPlan, chan.strikes = key, 0
    if (chan.swaps or 0) >= GuildOS.CHANNEL_REORDER_MAX then
        chan.reorderOff = true
        return
    end
    -- One swap a look, never the whole plan in one frame (v2.15.0 hitch, StutterAlert 842 ms on GuildOS): each swap
    -- makes the client redraw its channel lists and fire CHANNEL_UI_UPDATE to every chat addon at once, and a login
    -- with ours on /1 and /2 before eight of the game's channels planned 16 of them. The next look plans again from
    -- the client's own list, CHANNEL_REORDER_STEP seconds later.
    chan.swaps = (chan.swaps or 0) + 1
    Compat.SwapChannels(swaps[1][1], swaps[1][2])
    -- The client's list may answer only on its next CHANNEL_UI_UPDATE; a look after the delay sees the result.
    reorderLater(#swaps > 1 and GuildOS.CHANNEL_REORDER_STEP or nil)
end

local REORDER_NOTICES = { YOU_JOINED = true, YOU_CHANGED = true }

function GuildOS:_OnChannelOrderEvent(event, notice)
    if event == "CHAT_MSG_CHANNEL_NOTICE" and not REORDER_NOTICES[notice] then return end
    if event == "PLAYER_REGEN_ENABLED" then
        if not chan.reorderAfterCombat then return end
        chan.reorderAfterCombat = nil
    end
    if event == "PLAYER_ENTERING_WORLD" then chan.strikes, chan.lastPlan = 0, nil end
    reorderLater()
end

-- From ArmChannelGate: the watch on the order, where the client can reorder at all (nothing else reads the list).
function GuildOS:WatchChannelOrder()
    if chan.orderFrame or not self.Compat.CanSwapChannels() then return end
    local f = CreateFrame("Frame")
    chan.orderFrame = f
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "CHANNEL_UI_UPDATE", "CHAT_MSG_CHANNEL_NOTICE",
                              "PLAYER_REGEN_ENABLED" }) do
        self.Compat.RegisterEvent(f, event)
    end
    f:SetScript("OnEvent", function(_, event, notice)
        GuildOS:SafeCall(GuildOS._OnChannelOrderEvent, GuildOS, event, notice)
    end)
end

-- Whether the order is being fixed or waits to be looked at (the probe holds its run meanwhile).
function GuildOS:ChannelReorderPending()
    return (chan.reorderTimer or chan.reorderAfterCombat) and true or false
end

function GuildOS:OnLogin()
    -- Boots whether or not we're in a guild: ResolveGuildDB falls back to a
    -- guildless DB so the guild finder + minimap still work.
    -- A false return only means "in a guild but the name isn't ready yet".
    if not self:ResolveGuildDB() then
        local attempts = 0
        local function tryResolve()
            attempts = attempts + 1
            if GuildOS:ResolveGuildDB() then
                GuildOS:InitModules()
                return
            end
            if attempts < 5 then
                C_Timer.After(2, tryResolve)
            else
                GuildOS:Print(L["|cffFF4444Could not load guild info. Try /reload.|r"])
            end
        end
        C_Timer.After(2, tryResolve)
        return
    end

    self:InitModules()
end

----------------------------------------------------------------------
-- Module start-up list. Order matters (DataCollector before the sync that
-- reads it), so this is a list, not a set. Per entry:
--   [1]      module name under GuildOS
--   feature  Settings toggle that can switch the module off
--   ui       window the module backs: if the module fails to start, the
--            window refuses to open instead of erroring while it builds
--   method   start function, when it is not Initialize
--   after    second function, run only when the first one succeeded
--   drop     switched off, the module goes from GuildOS for the session, as on a client without it:
--            every caller already reads its absence, so nothing it syncs is sent or taken (audit B25)
----------------------------------------------------------------------
local MODULE_START = {
    { "DataCollector" },
    { "AttunementTracker" },
    { "SyncService" },
    -- The alliance (specs/salao/alianca.md): the code, its hidden channel and the shared /g (issues #344,
    -- #348), the room, and what guildos.me sends of it.
    { "Alliance", ui = "alliance" },
    { "AllianceChat" },
    { "AllianceLink" },
    -- The guild family (site spec 127): one community over a main guild and its branches, and their shared /g.
    { "Family" },
    -- Every client carries the guild's /g to the alliance's and the family's channels (audit C1, #618).
    { "ChatRelay" },
    -- The alliance managed from the game, through the companion (guildos-web specs/156 §6, #617).
    { "AllianceDesk" },
    -- The Family tab's health, log and test path (ADR-0048): after Family, whose handlers it chains.
    { "FamilyHealth", ui = "family" },
    { "GuildChat" },
    { "RosterLog" },
    -- Each member's passages and rank changes, kept past the log's 90 days (issue #425).
    { "MemberHistory" },
    -- A member's rename, the same GUID or a likely one asked about (specs/salao/log-e-renomes.md).
    { "MemberRename" },
    -- The game's guild event log, read once a login: who did what while this officer was away.
    { "GuildEventLog" },
    -- Who left or was removed, asked about on every officer's client, and who comes back (#449, specs/salao/saidas.md).
    { "Departure" },
    -- The officers' safe list and nicknames (issue #429), synced among them; dates in the notes.
    { "MemberMarks" },
    { "NoteDates" },
    { "BanList" },
    -- The alt links, one synced entry per alt (issue #424): before the readers of db.altLinks.
    { "AltSync" },
    -- The disciplinary record (issue #402): officers only, synced among them.
    { "Discipline" },
    -- The officers' chat alerts (issue #404): after GuildChat, whose log gives the context.
    { "ModAlerts" },
    -- And the anti-flood (issue #405), delivering into the same panel.
    { "ModFlood" },
    -- And the newcomer's quarantine (issue #406): stricter alerts in a member's first days.
    { "Newcomer" },
    -- The guild's rules (issue #407): written by the officers, read by everybody.
    { "GuildRules" },
    { "CommSystem", feature = "commSystem" },
    { "Wishlist", ui = "wishlist" },
    { "SoftRes" },
    -- Soft reserves taken in the game (issue #544): after SoftRes, whose sheet it adds to.
    { "SoftResGame" },
    { "CoreManager" },
    -- A core's "Invite all" (Raids › Cores): the game's answers to its invites, the groups put right as people join.
    { "CoreInvite" },
    { "RaidTracker", feature = "raidTracker", ui = "raids" },
    -- Always started (audit B17): every award is recorded; the "lootTracker" switch only hides its screens.
    { "LootTracker" },
    { "LootMaster", feature = "lootMaster", ui = "loot" },
    -- The night's plan from the site, shown out of combat (issue #296).
    { "RaidPlan" },
    -- The DKP switch (Settings' "DKP", the export's "dkp") is the points' switch too (audit B25).
    { "Points", feature = "dkp", ui = "dkp", drop = true },
    -- Retail only (issue #185): the loot council by trade; the module does not exist elsewhere.
    { "TradeCouncil" },
    { "Digest" },
    { "Bulletin" },
    -- The guild bank (issue #380): where the client has one.
    { "GuildBank", feature = "bank", ui = "bank" },
    { "GuildBankCleanup", feature = "bank" },
    { "CallToArms" },
    { "Polls" },
    { "Calendar" },
    -- The game's own calendar, its guild events and their answers, kept for the companion export (WoW: Forever).
    { "CalendarSnapshot" },
    -- Each member's birthday and join anniversary (issue #428): drawn on the calendar, never stored as events.
    { "Birthdays" },
    -- A member's declared absence (guildos-web#1400): kept out of removals and the attendance denominator while away.
    { "Absences" },
    -- Who died on a Hardcore realm (issue #786): out of the invites, the cores' seats and the promotions.
    { "Fallen" },
    -- Ask the officers (issue #700): a member's ticket, waiting for the companion's next export.
    { "Tickets" },
    { "Milestones" },
    -- WoW: Forever only (issue #205): what happened to me, for the guild's feed on guildos.me.
    { "Journal", feature = "journal" },
    -- WoW: Forever only (issue #208): the guild's founding and its founding members.
    { "Founding", feature = "founding" },
    -- WoW: Forever only (issue #217): the guild's setup, for its GM and officers.
    { "Activation" },
    -- WoW: Forever only (issue #210): a clear of a new dungeon, into my journal.
    { "DungeonLog", feature = "journal" },
    { "ConsumableChecker", feature = "consumableChecker" },
    { "SpecChecker" },
    -- WoW: Forever only (issue #756): the GuildOS Score on a player's tooltip, by their data or an inspect.
    { "ScoreTip" },
    -- Retail only (issue #187): my keystone, rating and vault, carried by the member broadcast.
    { "MythicPlus" },
    { "GuildAnalytics" },
    { "Mentions" },
    { "NoteCommand" },
    { "LevelQuery" },
    { "LFGBoard" },
    -- The groups being formed (issue #341). After the board, whose listings and cooldown line it shares.
    { "Groups" },
    -- The live guild map (issue #449, specs/salao/mapa.md): positions only while somebody looks.
    { "GuildMap" },
    -- The alliance's guilds on the world map, same zone only, when the site shares the map (site spec 123).
    { "AllianceMap" },
    { "PugInspector" },
    -- The Crafts switch stops every crafts module and its sync, not only the tab (audit B25).
    { "RecipeTracker", feature = "recipes", ui = "recipes", drop = true },
    -- Craft orders (issue #389): ask the guild's crafters to make an item, deliver by trade or mail.
    { "CraftOrders", feature = "recipes", ui = "recipes", drop = true },
    -- The orders' shopping list, at the auction house and at vendors (issue #766). After the orders it reads.
    { "CraftShopping", feature = "recipes", ui = "recipes", drop = true },
    -- Wanted (issue #678): a member asks guildmates for any item; what arrives lowers it by itself.
    { "Wanted", feature = "wanted", ui = "wanted", drop = true },
    -- The PvP board (issue #694): world honorable kills, bounties and nemeses, by season.
    { "PvPBoard", feature = "pvp", ui = "pvp", drop = true },
    -- Winter Veil's Secret Santa (issue #437): shown while the site sends this year's event.
    { "WinterVeil", ui = "winterveil" },
    -- WoW: Forever only (issue #31); on Anniversary the module does not exist and is skipped.
    { "Professions", feature = "recipes", drop = true },
    { "ProfSync", feature = "recipes", drop = true },
    -- WoW: Forever only (issue #37): the look, read in the barber's chair.
    { "Look" },
    -- WoW: Forever and retail: the request to join a guild, from both sides, through the companion and the site.
    { "JoinRequests" },
    -- Leaves the channel of a /gos probe channel that a /reload cut short, a moment after login.
    { "Probe" },
    -- Who the scanner whispered and the do-not-whisper list, shared among officers (#686).
    { "RecruitContacts" },
    { "RecruitScanner" },
    -- Recruitment participation runs for EVERY player (the officer-only
    -- Initialize in OFFICER_START handles just the auto-post/welcome flow).
    { "Recruitment", feature = "recruitment", method = "InitParticipation" },
    -- Recruitment engagement stats: every client tracks its own activity and
    -- self-reports; officers aggregate for the Leadership dashboard.
    { "RecruitEngagement" },
    -- Raider roster (officer-curated, everyone stores/views it).
    { "RaiderRoster" },
    { "AltRoster" },
    { "AltAutoDetect" },
    { "ChatTweaks" },
    { "GuildManager", feature = "guildManager", ui = "management" },
    { "ModPresets" },
    -- Promote, demote or remove by rules, one member a click (issue #420).
    { "BulkActions", feature = "guildManager" },
    -- Who has no GuildOS, and a reminder whispered one member a click (issue #422).
    { "AddonReminder", feature = "guildManager" },
    -- The roster is not compared for new members' trials until the guild's settings have arrived (#249).
    { "TrialTracker", method = "Arm" },
}

-- Officer-only modules, started once guild info is available.
local OFFICER_START = {
    { "Recruitment", feature = "recruitment" },
    { "OfficerNotes", feature = "officerNotes" },
    { "TrialTracker", feature = "trialTracker", ui = "trials", after = "CheckReady" },
    -- What the Discord's cores changed at login, to the other officers (#135).
    { "CoreManager", method = "SendDiscordChanges" },
    -- A linked guild with no package from the site for 30 days hears it once (#339).
    { "CoreManager", method = "TellQuietLink" },
    -- The requests from the site: read at the start with no rank known, they reached no officer's notice.
    { "JoinRequests", method = "Refresh" },
    -- Repeating events: the next weeks of every series, filled in by an officer's client (#267).
    { "Calendar", method = "TopUpSeries" },
    -- And the upcoming events once, at their own revisions: a member who was offline when one was made gets it.
    { "Calendar", method = "ResendUpcoming" },
}

local OFFICER_START_DELAY = 5  -- seconds; the guild rank is not known at PLAYER_LOGIN
GuildOS.COPY_NOTICE_DELAY = 20 -- seconds from login to the line about an older copy of this guild's data (issue #484)
local RAID_PROMPT_DELAY = 4    -- seconds from the inbox read to the raid owner's prompt; the login digest comes at 9
local OFFICER_START_TRIES = 12 -- asks, OFFICER_START_DELAY apart, before giving up on the rank

-- The rank IsOfficer reads, or no guild at all: either way there is an answer to act on.
local function rankKnown()
    if not IsInGuild() then return true end
    local _, _, rankIndex = GetGuildInfo("player")
    return rankIndex ~= nil
end

-- Asked once at five seconds, a rank the client had not loaded yet read as "not an officer",
-- and the officer's welcome, notes and trials stayed off all session, silently (issue #79).
-- It asks again until the rank is known; the start-up report waits for the answer.
local function startOfficerModules(try)
    if not rankKnown() and try < OFFICER_START_TRIES then
        GuildOS.Compat.After(OFFICER_START_DELAY, function() startOfficerModules(try + 1) end)
        return
    end
    if not rankKnown() then
        GuildOS.State.startup.failed.OfficerModules = "not started, the guild rank was still unknown after "
            .. (OFFICER_START_DELAY * OFFICER_START_TRIES) .. "s"
    elseif GuildOS:IsOfficer() then
        for _, entry in ipairs(OFFICER_START) do
            GuildOS:StartModule(entry)
        end
    end
    -- The site's raids wait for the same answer: an officer's client puts them on the calendar,
    -- and read before the rank was known they were skipped for the session (#146).
    if GuildOS.CompanionImport and GuildOS.CompanionImport.CalendarFromInbox then
        GuildOS.CompanionImport:CalendarFromInbox()
    end
    GuildOS:ReportStartup()
end

function GuildOS:InitModules()
    local t = self.Perf:Start()
    self:_InitModules()
    self.Perf:Boot("boot InitModules", t)
end

-- What ChehulNet (gone in 2.9.8) kept in the saved variables, dropped: the peers it had heard (names), its alerts,
-- the gossip's counters, and the recruit beacon's ad, cache and relay in the guild's db. The campfire answers (camps)
-- stay: a rollback to 2.9.7 would otherwise turn a player's opted-out campfire announces back on.
local MESH_KEPT = { "meshPeers", "alertDismissed", "recruitAudit" }
local MESH_KEPT_GUILD = { "recruitAds", "recruitBeacon", "recruitRelay" }
function GuildOS:DropMeshData()
    if type(GuildOSDB) == "table" then
        for _, k in ipairs(MESH_KEPT) do GuildOSDB[k] = nil end
    end
    if type(self.db) == "table" then
        for _, k in ipairs(MESH_KEPT_GUILD) do self.db[k] = nil end
    end
end

function GuildOS:_InitModules()
    -- Core helper tests (Utils loads before SelfTest, so it cannot self-register).
    self:RunStartup("UtilTests", nil, self.RegisterUtilTests, self)
    self:DropMeshData()

    -- What the companion left, as soon as the guild's db is known: the raid tracker stamps tonight's
    -- raid from it when the session starts (a second after login at the soonest: RaidTracker's
    -- ResumeAtLogin and CheckZone). Its calendar half waits for the rank, below (#146).
    -- From the next frame, a roster a frame (issue #484, CompanionImport:ReadInboxSliced): ten raids decoded and
    -- parsed were some 100 ms of the stub's login, in the one frame of every module's start.
    -- Started here, so that whatever reads the inbox from now on finishes the read first (FinishInbox).
    local Import = GuildOS.CompanionImport
    if Import and Import.ReadInbox then
        GuildOS:SafeCall(Import.ReadInboxSliced or Import.ReadInbox, Import)
    end
    -- The owner of a raid about to start is asked, once the inbox is read (issue #400): a moment later, so the guild
    -- roster asked for below is in for the button, and before the digest, which gives way to it.
    if GuildOS.RaidStart and GuildOS.RaidStart.OnLogin then
        GuildOS.Compat.After(RAID_PROMPT_DELAY, function() GuildOS:SafeCall(GuildOS.RaidStart.OnLogin, GuildOS.RaidStart) end)
    end

    for _, entry in ipairs(MODULE_START) do
        self:StartModule(entry)
    end
    if GuildOS.CreateMinimapButton then
        self:RunStartup("MinimapButton", nil, self.CreateMinimapButton, self)
    end
    -- First-run welcome (once); delayed so guild info + frames are ready.
    if GuildOS.MaybeShowOnboarding then
        GuildOS.Compat.After(6, function() GuildOS:MaybeShowOnboarding() end)
    end
    -- WoW: Forever: the founding letter to a GM whose guild has none yet (issue #208).
    if GuildOS.MaybeShowFoundingLetter then
        GuildOS.Compat.After(12, function() GuildOS:MaybeShowFoundingLetter() end)
    end
    -- An older copy of this guild on the account (#460), said once a copy (issue #484), once the login's work is done.
    if GuildOS.TellUnmergedCopies then
        GuildOS.Compat.After(GuildOS.COPY_NOTICE_DELAY, function() GuildOS:SafeCall(GuildOS.TellUnmergedCopies, GuildOS) end)
    end
    -- Login digest: shown a bit later so guild/roster data is ready and it
    -- doesn't collide with the first-run onboarding wizard.
    if GuildOS.Digest then
        -- A stage of the roster pass (RosterStage): the roster read in a frame of its own, the digest's counts (the
        -- birthdays, the inactive, the stuck in rank) from it in the next.
        GuildOS.Compat.After(9, function()
            if GuildOS.RosterStage then
                GuildOS:RosterStage(function() GuildOS.Digest:ShowOnLogin() end)
            else
                GuildOS.Digest:ShowOnLogin()
            end
        end)
    end

    -- Officer-only modules: defer init until guild info is available. The
    -- start-up report waits for them, so it counts every problem exactly once.
    GuildOS.Compat.After(OFFICER_START_DELAY, function() startOfficerModules(1) end)

    -- Hook chat player links for guild invite
    self:RunStartup("ChatInviteHook", nil, self.HookChatInvite, self)

    -- Request guild roster
    if IsInGuild() then
        local t = self.Perf:Start()
        GuildOS.Compat.GuildRoster()
        self.Perf:Boot("boot GuildRoster", t)
    end

    -- Hook into default guild frame so Guild OS opens instead. Not in GuildOS Lite (issue #480): it has no window,
    -- and the guild button stays the game's.
    if not self.IS_LITE then self:RunStartup("GuildFrameHook", nil, self.HookGuildFrame, self) end
end

----------------------------------------------------------------------
-- Start-up isolation. One API missing on a new client (WoW: Forever) is
-- enough to make a module raise while it starts, and every module after
-- it in the list used to stay unstarted: the addon was dead.
----------------------------------------------------------------------

-- xpcall handler: keeps the stack a bare pcall would throw away, so a real
-- bug in a module's start-up is still traceable.
local function withStack(err)
    return { msg = tostring(err), stack = debugstack and debugstack(2) or nil }
end

-- Run one start-up step. A failure is recorded against `name`, and against
-- the features `entry` names (their windows then refuse to open); the
-- caller carries on with the next step. Returns true when the step ran.
function GuildOS:RunStartup(name, entry, fn, ...)
    local t0 = self.Perf:Start()
    local ok, res
    if type(fn) == "function" then
        local args, n = { ... }, select("#", ...)
        ok, res = xpcall(function() return fn(unpack(args, 1, n)) end, withStack)
        -- When the handler itself fails (out of memory, an error object whose
        -- __tostring raises), xpcall returns a plain value, not our table.
        if not ok and type(res) ~= "table" then
            local printable, text = pcall(tostring, res)
            res = { msg = printable and text or "start-up error" }
        end
    else
        ok, res = false, { msg = "no start-up function" }
    end
    if not ok then
        local startup = self.State.startup
        startup.failed[name] = res.msg
        startup.stacks[name] = res.stack
        if entry and entry.feature then startup.failedFeatures[entry.feature] = name end
        if entry and entry.ui then startup.failedFeatures[entry.ui] = name end
        self:RecordError(name .. ": " .. res.msg)
        -- Debug mode hands the whole error to the client's handler (BugSack,
        -- scriptErrors), the way an unguarded start-up always did.
        if self.Logger.debug and geterrorhandler then
            geterrorhandler()(name .. ": " .. res.msg .. (res.stack and ("\n" .. res.stack) or ""))
        end
    end
    -- Where the load's time goes (issue #484): a module's start is a "boot" row; a tab built on its first open
    -- (UI/Window.lua, "Tab:<key>") is one of the session's rows.
    if type(name) == "string" and name:sub(1, 4) == "Tab:" then
        self.Perf:Stop("build " .. name, t0)
    else
        self.Perf:Boot("boot " .. tostring(name), t0)
    end
    return ok
end

-- Start one module from a start-list entry. A module that is not loaded or
-- is switched off in Settings is skipped, which is not a failure.
function GuildOS:StartModule(entry)
    local name = entry[1]
    local mod = self[name]
    if not mod then return false end
    if entry.feature and not self:IsFeatureEnabled(entry.feature) then
        if entry.drop then
            self[name] = nil
            self.State.startup.dropped[entry.feature] = true
        end
        return false
    end
    local method = entry.method or "Initialize"
    -- "Module:Method" for anything but Initialize, so two stages of one
    -- module (Recruitment, TrialTracker) never overwrite each other's record.
    local label = method == "Initialize" and name or (name .. ":" .. method)
    local ok = self:RunStartup(label, entry, mod[method], mod)
    if ok and entry.after then
        ok = self:RunStartup(name .. ":" .. entry.after, entry, mod[entry.after], mod)
    end
    return ok
end

-- Name of the module whose failed start-up took feature `id` down, or nil.
function GuildOS:FeatureStartFailed(id)
    return self.State.startup.failedFeatures[id]
end

-- Record something this client does not have (an event, a tooltip script),
-- once per session, so /guildos errors lists it without repeating it.
--
-- `expected` marks one only some clients ever had — the old craft window's
-- event on a client that never had a craft window. It is still remembered, so
-- the second caller is not recorded either, and left out of the start-up list:
-- a client being itself is not a problem with the addon. What exists on this
-- client is the probe's inventory to answer (Core/Probe.lua), not this one's.
function GuildOS:RecordMissing(what, expected)
    local seen = self.State.missing[what]
    if seen == true or (seen and expected) then return end  -- a real miss still wins over an expected one
    self.State.missing[what] = expected and "expected" or true
    if expected then return end
    self:RecordError(what .. " is not available on this client")
end

-- Every start-up failure and every missing capability, one line each,
-- sorted. /guildos errors prints these before the error ring, which is
-- capped and shared with runtime errors and can already have lost them.
function GuildOS:ListStartupProblems()
    local lines = {}
    for name, err in pairs(self.State.startup.failed) do
        lines[#lines + 1] = name .. ": " .. err
    end
    for what, how in pairs(self.State.missing) do
        if how == true then lines[#lines + 1] = what .. " is not available on this client" end
    end
    table.sort(lines)
    return lines
end

-- One chat line when start-up hit problems; silent when everything started.
function GuildOS:ReportStartup()
    local n = #self:ListStartupProblems()
    if n > 0 then
        self:Print(string.format(L["%d start-up problem(s) on this client. Type /guildos errors for details."], n))
    end
end

function GuildOS:OnEnterWorld(isInitialLogin, isReloadingUi)
    if not self.db or not self.guildKey then return end

    -- Only run the full startup sequence on the initial login or UI reload.
    -- PLAYER_ENTERING_WORLD also fires on every zone/instance transition —
    -- we don't want to re-collect, re-broadcast, or re-check professions then.
    if not isInitialLogin and not isReloadingUi then return end

    -- Collect own data after a short delay. This feeds the profession-freshness
    -- check and the officer wishlist broadcast. The member-data NETWORK broadcast
    -- is owned by CommSystem:Initialize (which runs after the guild DB resolves,
    -- so it fires reliably even on a cold login) — do NOT broadcast here too, or
    -- a /reload would double-send.
    C_Timer.After(3, function()
        if GuildOS.DataCollector then
            GuildOS.DataCollector:CollectMyData()
        end
        -- Broadcast our wishlist so guildies can see our priorities (officer-only while in testing)
        if GuildOS:IsOfficer() then
            C_Timer.After(5, function()
                if GuildOS.Wishlist then
                    GuildOS.Wishlist:BroadcastMyWishlist()
                end
            end)
        end
        -- Check profession freshness after data is collected
        C_Timer.After(4, function()
            GuildOS:CheckProfessionFreshness()
        end)
    end)
end

-- The passes over the whole roster, each a loop over every member (issue #324: on a 700-member guild the
-- event comes in bursts, and four passes ran on every one of them).
local function dropDeparted() GuildOS:DropDeparted() end
GuildOS.DEPARTED_GAP = 60   -- seconds between two passes that drop who left the guild

----------------------------------------------------------------------
-- The roster, read once a pass (the 2.9.15 launch pass). A roster update ran up to five whole-roster passes in one
-- frame (first-seen, departed, trials, the member history, the window's roster), each calling GetGuildRosterInfo
-- for every member, and the Members tab four more. Inside a pass (GuildOS:InRosterPass) the first reader reads the
-- roster into one snapshot and every reader after it gets the same lines from it: GuildOS.RosterCount() and
-- GuildOS.RosterInfo(i) answer as GetNumGuildMembers() and GetGuildRosterInfo(i) do. Outside a pass they ARE those
-- calls, so a reader works the same anywhere. A snapshot serves its pass, and the roster pass's staged parts in the
-- frames right after it (RosterStage: until a roster update, STAGE_KEEP seconds at most), which read names, ranks and
-- notes from it, never act on its indexes; any other pass reads afresh, as a roster line's index can change from one
-- frame to the next (a sort). The online count outlives it until the next roster update (RosterOnline).
----------------------------------------------------------------------
local rsnap = { depth = 0, read = false, n = 0, online = 0, mobile = 0, rows = {}, gen = 0, onlineGen = -1, onlineN = 0 }
local wipeRows = function(rows, n) for i = #rows, n + 1, -1 do rows[i] = nil end end

local function readSnapshot()
    local n, online, mobile
    if GetNumGuildMembers then n, online, mobile = GetNumGuildMembers() end
    n = (GetGuildRosterInfo and tonumber(n)) or 0
    local rows = rsnap.rows
    local count = 0
    for i = 1, n do
        local r = rows[i]
        if not r then r = {}; rows[i] = r end
        r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10], r[11], r[12], r[13], r[14], r[15], r[16], r[17]
            = GetGuildRosterInfo(i)
        r.lo = nil   -- GetGuildRosterLastOnline, read on demand
        if r[1] and r[9] then count = count + 1 end
    end
    wipeRows(rows, n)
    rsnap.n, rsnap.online, rsnap.mobile, rsnap.read, rsnap.fresh = n, online, mobile, true, true
    rsnap.onlineGen, rsnap.onlineN = rsnap.gen, count
end

-- Runs fn(...) with the roster read once for everything it reads through RosterCount / RosterInfo. Nested passes
-- share the outer one's snapshot. Returns what fn returns; an error in fn closes the pass and is raised again.
-- An error inside a pass keeps where it happened (/guildos errors): xpcall with a traceback, raised again with it.
local function withTrace(e)
    e = tostring(e)
    if e:find("stack traceback:", 1, true) or not (debug and debug.traceback) then return e end   -- a nested pass's
    return debug.traceback(e, 2)
end
local XPCALL_ARGS = select(2, xpcall(function(a) return a end, withTrace, true)) == true   -- the game's passes them on
local function trapped(fn, ...)
    if XPCALL_ARGS then return xpcall(fn, withTrace, ...) end
    local n, args = select("#", ...), { ... }
    return xpcall(function() return fn(unpack(args, 1, n)) end, withTrace)
end
local function closePass(ok, ...)
    rsnap.depth = rsnap.depth - 1
    if rsnap.depth == 0 then
        -- Kept for the roster pass's later parts (GuildOS:RosterStage), a frame each, until the roster changes.
        -- Only a pass that read the roster restarts the keep: a reuse does not stretch STAGE_KEEP.
        if rsnap.fresh then rsnap.keptGen, rsnap.keptAt = rsnap.gen, GetTime and GetTime() or 0 end
        rsnap.read, rsnap.reuse, rsnap.fresh = false, false, false
    end
    if not ok then error((...), 0) end
    return ...
end
-- GetPlayerKey's answers inside a pass (Core/Utils.lua): the same name and realm give the same key while the
-- client's realm stays what it was, so a pass's readers key each member once, not once each. Kept between passes;
-- dropped when what the key reads changes (the client's realm answers, the client, the account's characters).
local keyMemo, keyMemoSig, keyMemoN = {}, nil, 0
local function realmSig()
    local bound = GuildOS.RealmBound and GuildOS:RealmBound()
    local c = GuildOS.Client
    return tostring(GetRealmName and GetRealmName()) .. "\1" .. tostring(GetNormalizedRealmName and GetNormalizedRealmName())
        .. "\1" .. tostring(bound) .. tostring(c and c.isRetail) .. "\1" .. tostring(type(GuildOSDB) == "table" and GuildOSDB.accountChars)
end
function GuildOS:InRosterPass(fn, ...)
    rsnap.depth = rsnap.depth + 1
    if rsnap.depth == 1 then
        local sig = realmSig()
        if sig ~= keyMemoSig or keyMemoN > 20000 then keyMemo, keyMemoSig, keyMemoN = {}, sig, 0 end
        -- A staged part (RosterStage) reads the snapshot its pass read, while no roster update came since and for
        -- at most STAGE_KEEP seconds; its rows are what the client said then, all of a piece.
        if rsnap.reuse and rsnap.keptGen == rsnap.gen and rsnap.keptAt and GetTime and GetTime() - rsnap.keptAt <= GuildOS.STAGE_KEEP
            and #rsnap.rows == rsnap.n then
            rsnap.read = true
        end
    end
    return closePass(trapped(fn, ...))
end

----------------------------------------------------------------------
-- The roster pass in stages (the 2.9.15 launch pass): its parts (first-seen, departed, trials, the member history)
-- ran in the frame of the roster update, together up to ~10 ms at 1000 members, and the coalesced ones whose windows
-- ended together ran together again. Each part now runs in a frame of its own, in the order queued, reading the
-- pass's snapshot. Without a timer (a harness) a part runs at once; GuildOS:FlushRosterStage runs what waits now.
----------------------------------------------------------------------
GuildOS.STAGE_KEEP = 2
local stage = { q = {}, head = 1, tail = 0, armed = false }
local stageStep
local function runStaged(fn)
    rsnap.reuse = true
    stage.running = (stage.running or 0) + 1
    GuildOS:InRosterPass(GuildOS.SafeCall, GuildOS, fn)
    stage.running = stage.running - 1
end
-- Whether a staged part is running (a part may queue the rest of its work for the next frame).
function GuildOS:InRosterStage() return (stage.running or 0) > 0 end
-- Whether a staged part opened now would read the pass's kept snapshot (InRosterPass's reuse test).
local function snapshotKept()
    return rsnap.keptGen == rsnap.gen and rsnap.keptAt ~= nil and GetTime ~= nil
        and GetTime() - rsnap.keptAt <= GuildOS.STAGE_KEEP and #rsnap.rows == rsnap.n
end
stageStep = function()
    stage.armed = false
    if stage.head > stage.tail then return end
    -- The roster is read in a frame of its own when no part of this pass has read it yet (at 1000 members the read
    -- and a part together passed a frame); the part runs in the next one, on that read.
    local fn = stage.q[stage.head]
    if stage.readFor ~= fn and not snapshotKept() then
        stage.readFor = fn   -- once a part: a roster update every frame would otherwise hold it for good
        GuildOS:InRosterPass(GuildOS.SafeCall, GuildOS, GuildOS.RosterCount)
        stage.armed = true
        GuildOS.Compat.After(0, stageStep)
        return
    end
    stage.readFor = nil
    stage.q[stage.head], stage.head = nil, stage.head + 1
    if stage.head > stage.tail then stage.head, stage.tail = 1, 0 end
    runStaged(fn)
    if stage.head <= stage.tail and not stage.armed then
        stage.armed = true
        GuildOS.Compat.After(0, stageStep)
    end
end
function GuildOS:RosterStage(fn)
    local after = GuildOS.Compat and GuildOS.Compat.After
    if not after or not C_Timer.After then return runStaged(fn) end
    stage.tail = stage.tail + 1
    stage.q[stage.tail] = fn
    if not stage.armed then
        stage.armed = true
        after(0, stageStep)
    end
end
-- Every part still waiting, now (the tests; /reload has nothing to flush).
function GuildOS:FlushRosterStage()
    while stage.head <= stage.tail do
        local fn = stage.q[stage.head]
        stage.q[stage.head], stage.head = nil, stage.head + 1
        runStaged(fn)
    end
    stage.head, stage.tail, stage.armed = 1, 0, false
end

-- The memo of GetPlayerKey for (name, realm), or nil outside a pass: memo[realm or false][name].
function GuildOS._PassKeyMemo()
    if rsnap.depth == 0 then return nil end
    return keyMemo
end
function GuildOS._PassKeyStored() keyMemoN = keyMemoN + 1 end

function GuildOS.RosterCount()
    if rsnap.depth == 0 then return GetNumGuildMembers() end
    if not rsnap.read then readSnapshot() end
    return rsnap.n, rsnap.online, rsnap.mobile
end

function GuildOS.RosterInfo(i)
    if rsnap.depth == 0 then return GetGuildRosterInfo(i) end
    if not rsnap.read then readSnapshot() end
    local r = rsnap.rows[i]
    if not r then return nil end
    return r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10], r[11], r[12], r[13], r[14], r[15], r[16], r[17]
end

-- GetGuildRosterLastOnline(i), once a line a pass.
function GuildOS.RosterLastOnline(i)
    if not GetGuildRosterLastOnline then return nil end
    if rsnap.depth == 0 then return GetGuildRosterLastOnline(i) end
    if not rsnap.read then readSnapshot() end
    local r = rsnap.rows[i]
    if not r then return nil end
    if not r.lo then
        r.lo, r.lo1, r.lo2, r.lo3, r.lo4 = true, GetGuildRosterLastOnline(i)
    end
    return r.lo1, r.lo2, r.lo3, r.lo4
end

-- How many members are online (a roster line with a name and its online flag): the last snapshot's count until a
-- roster update, else counted now (one pass, which then serves until the next update).
function GuildOS:RosterOnline()
    if rsnap.onlineGen ~= rsnap.gen then
        GuildOS:InRosterPass(GuildOS.RosterCount)
    end
    return rsnap.onlineN
end

-- A roster update (or a guild change): the online count is read again at its next ask.
function GuildOS:RosterChanged()
    rsnap.gen = rsnap.gen + 1
end

GuildOS.FIRST_SEEN_GAP = 60   -- seconds between two first-seen passes over a roster of the same size

-- Who is new is read off the whole roster (#473): on a pass where the member count moved, else at most once a
-- minute (one who left and one who joined between two passes keep the count). A pass that recorded nothing
-- (the roster not whole yet) leaves the count unread, so the next one tries again.
local function recordFirstSeen()
    if GuildOS:RecordFirstSeen() then GuildOS.State.firstSeenCount = GetNumGuildMembers and GetNumGuildMembers() or 0 end
end

-- A coalesced part run later (out of the pass that asked) reads the roster once for itself.
local function recordFirstSeenPass() GuildOS:RosterStage(recordFirstSeen) end
local function dropDepartedPass() GuildOS:RosterStage(dropDeparted) end

local function refreshRosterWindow()
    local t = GuildOS.Perf:Start()
    GuildOS:RefreshRosterUI()
    GuildOS.Perf:Stop("roster window", t)
end

local function rosterPassBody()
    local t = GuildOS.Perf:Start()
    if GuildOS.RecordFirstSeen then
        if (GetNumGuildMembers and GetNumGuildMembers() or 0) ~= GuildOS.State.firstSeenCount then
            GuildOS.State.coalesce.at.firstSeen = GetTime()
            recordFirstSeenPass()
        else
            GuildOS:Coalesce("firstSeen", GuildOS.FIRST_SEEN_GAP, recordFirstSeenPass)
        end
    end
    -- At most once a minute (audit D2): the first pass at once, a burst's last at the minute's end.
    if GuildOS.DropDeparted then GuildOS:Coalesce("departed", GuildOS.DEPARTED_GAP, dropDepartedPass) end
    -- Who joined since this client last saw the whole roster: a trial each, with the guild's switch on (#249).
    -- At most a pass a minute too (memory audit: a table a member every 5 s): the first at once, a burst's last later.
    local TT = GuildOS.TrialTracker
    if TT then
        GuildOS:Coalesce("trials", TT.SCAN_GAP or 60, function() GuildOS:RosterStage(function() TT:ScanRoster() end) end)
    end
    -- What changed since the roster last seen (#425): at most a pass a minute, whatever the bursts.
    if GuildOS.MemberHistory then GuildOS.MemberHistory:Schedule() end
    -- Which ranks the game lets read officer chat (#464): its own coalesce, every 30 s at most.
    GuildOS:ScheduleOfficerDetection()
    GuildOS.Perf:Stop("roster pass", t)
    -- The window's roster after the parts queued above (first-seen, trials: a new joiner's trial shows on this
    -- drawing), in a frame of its own. Not on screen, the window only notes it is due (RefreshRoster), now.
    local win = GuildOS.RosterFrame
    if win and win:IsShown() and win.RosterOnScreen and win:RosterOnScreen() then
        GuildOS:RosterStage(refreshRosterWindow)
    else
        refreshRosterWindow()
    end
end
-- Everything a pass runs now reads the roster once (InRosterPass).
local function rosterPass() GuildOS:InRosterPass(rosterPassBody) end

-- At most one pass every ROSTER_GAP seconds: the first of a burst at once, the rest as one at its end.
GuildOS.ROSTER_GAP = 5

function GuildOS:OnGuildRosterUpdate()
    self.Perf:Count("roster event")
    self:RosterChanged()
    self:ForgetRosterRanks()
    self:Coalesce("roster", self.ROSTER_GAP, rosterPass)
end

----------------------------------------------------------------------
-- Hook into the default Blizzard guild frame
----------------------------------------------------------------------
function GuildOS:HookGuildFrame()
    -- CRITICAL: never overwrite ToggleGuildFrame / ToggleFriendsFrame with our own
    -- closures. Replacing those Blizzard globals TAINTS the shared social-frame
    -- code, and the Raid window is a FriendsFrame tab, so a raid leader could not
    -- open the raid frame or move a unit between subgroups DURING COMBAT (the
    -- protected action fails with "Interface action failed because of an addon").
    -- The taint is installed at load, which is why toggling the guild-button
    -- option off never cleared it. hooksecurefunc keeps Blizzard's functions
    -- secure; we only react AFTER they run, mirroring the native guild frame's
    -- open/close onto Guild OS. We deliberately do NOT touch ToggleFriendsFrame at
    -- all, so the Raid tab (and every other tab) stays completely untainted.
    if ToggleGuildFrame and not self._guildHookInstalled then
        self._guildHookInstalled = true
        hooksecurefunc("ToggleGuildFrame", function()
            if self._suppressGuildHijack then return end
            -- In combat the game will not let an addon hide Blizzard's guild frame, which holds protected
            -- pieces: hijacking then left both windows open side by side (#261). The key opens Blizzard's.
            if InCombatLockdown() then return end
            if not (IsInGuild() and self:IsGuildButtonHijacked()) then return end
            local blizShown = (GuildFrame and GuildFrame:IsShown())
                or (CommunitiesFrame and CommunitiesFrame:IsShown())
            if blizShown then
                -- Swap to Guild OS. The hide runs in the same frame as the native
                -- Show (hooksecurefunc is synchronous), so nothing actually renders.
                --
                -- CRITICAL: use HideUIPanel, never frame:Hide(). Both of these are
                -- UIPanels (registered in UIPanelWindows), and a bare :Hide() skips
                -- the panel manager, so the slot they occupy is never released. The
                -- panel stays "open" as far as GetUIPanel is concerned while being
                -- invisible, and HideUIPanel later early-returns on a frame that is
                -- already hidden, so the slot leaks for the rest of the session.
                -- CloseAllWindows() then reports "I closed something" on every call,
                -- and ToggleGameMenu never reaches ShowUIPanel(GameMenuFrame): ESC
                -- still closes windows but stops opening the game menu, with no Lua
                -- error, until /reload.
                if GuildFrame then HideUIPanel(GuildFrame) end
                if CommunitiesFrame then HideUIPanel(CommunitiesFrame) end
                -- With Guild OS already up this press is a close: we hid Blizzard's frame on
                -- the press that opened us, so its toggle shows it again instead of hiding
                -- it, and the key never closed anything (issue #66).
                if self:IsFrontDoorShown() then
                    self:HideFrontDoor()
                else
                    self:ToggleRoster()
                end
            elseif self:IsFrontDoorShown() then
                -- The toggle just closed the native frame: close ours to match.
                self:HideFrontDoor()
            end
        end)
    end

    -- Add a "Guild OS" button to Blizzard's own guild frames so you can jump from
    -- the native UI to Guild OS (and back via the "Blizzard" button in our header),
    -- rather than the addon fully replacing the guild pane.
    GuildOS:SetupNativeGuildButtons()
end

----------------------------------------------------------------------
-- Guild-button takeover (opt-out) + native <-> Guild OS toggle buttons
----------------------------------------------------------------------

-- Does the guild micro button / "J" open Guild OS? Yes for an install that predates the quiet defaults, no for a new one (opt-in in Settings or onboarding)
-- (General) or via /guildos guildbutton, so players can keep the modern Blizzard
-- guild UI (chat history, news) as the guild button's target and use both.
function GuildOS:IsGuildButtonHijacked()
    return self:GetSetting("hijackGuildButton") ~= false
end

-- Open Blizzard's own guild UI (classic GuildFrame or the modern Communities frame,
-- whichever the client is set to) — the "Blizzard" button in our header calls this so
-- a Guild OS user can still reach guild chat history / the news feed.
function GuildOS:OpenBlizzardGuildUI()
    -- Open the native guild UI without our hijack redirect swapping it back to
    -- Guild OS. We call the real (unreplaced) ToggleGuildFrame with a guard flag
    -- our hooksecurefunc handler checks.
    if not ToggleGuildFrame then return end
    self._suppressGuildHijack = true
    ToggleGuildFrame()
    self._suppressGuildHijack = false
end

-- Attach a "Guild OS" button to a Blizzard guild frame ONCE (guarded — a shape change
-- in a future client never errors us). Attached state is tracked in a local table, NOT
-- as a field on the Blizzard global frame (which would trip luacheck's undefined-field).
local nativeGuildOSButtons = {}
local function AttachGuildOSButton(parent, point, xOff, yOff)
    if not parent or nativeGuildOSButtons[parent] then
        return
    end
    nativeGuildOSButtons[parent] = true
    local ok, btn = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
    if not ok or not btn then
        return
    end
    btn:SetSize(84, 22)
    btn:SetText("GuildOS")
    btn:SetFrameLevel((parent:GetFrameLevel() or 0) + 10)
    -- Anchor is per-frame: the classic GuildFrame and the modern CommunitiesFrame have
    -- different top-bar layouts (the classic "Show Offline Members" checkbox and the
    -- Communities online counter each sit where a shared corner offset would overlap),
    -- so each caller picks its own corner + offset.
    point = point or "TOPRIGHT"
    btn:SetPoint(point, parent, point, xOff or -56, yOff or -32)
    btn:SetScript("OnClick", function() GuildOS:ToggleRoster() end)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("|cffFFD700Guild|r |cffD4AC0DOS|r")
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Put the "Guild OS" button on BOTH the classic GuildFrame and the modern
-- CommunitiesFrame. Both are load-on-demand, so attach now if already present and again
-- when their addon loads. Runs once.
function GuildOS:SetupNativeGuildButtons()
    if self._nativeButtonsSetup then
        return
    end
    self._nativeButtonsSetup = true
    local function tryAttach()
        -- Classic GuildFrame: top-LEFT — the top-right there holds the "Show Offline
        -- Members" checkbox, so we sit on the empty left side under the title.
        if GuildFrame then AttachGuildOSButton(GuildFrame, "TOPLEFT", 16, -28) end
        -- Modern CommunitiesFrame: top-right, pushed in so it clears the "x/y Online"
        -- member counter in the top bar.
        if CommunitiesFrame then AttachGuildOSButton(CommunitiesFrame, "TOPRIGHT", -12, -32) end
    end
    tryAttach()
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("ADDON_LOADED")
    watcher:SetScript("OnEvent", function(_, _, name)
        if name == "Blizzard_GuildUI" or name == "Blizzard_Communities" then
            tryAttach()
        end
    end)
end

----------------------------------------------------------------------
-- Toggle the Guild OS window
----------------------------------------------------------------------
-- What a character with no guild looks at to find one: the guild finder on WoW: Forever and retail, and
-- the site's list of guilds as a link to copy on Anniversary or when the finder cannot be built (specs/071).
function GuildOS:OpenGuildFinder()
    if self.GuildFinder and self.GuildFinder:Available() and self.ShowGuildFinder then
        local ok, err = pcall(self.ShowGuildFinder, self)
        if ok then return end
        self:RecordError("GuildFinder: " .. tostring(err))
    end
    if self.ShowGuildSiteLink then self:ShowGuildSiteLink() end
end

function GuildOS:ToggleRoster()
    if not self.db then
        self:Print(L["|cff888888Not in a guild \226\128\148 addon inactive.|r"])
        return
    end
    if not IsInGuild() then
        -- Guildless: the roster is guild data — open the recruitment finder,
        -- which is exactly what a guildless player is here for.
        self:OpenGuildFinder()
        return
    end
    self.Compat.GuildRoster()
    if GuildOS.UI and GuildOS.UI.ToggleMain then
        GuildOS.UI:ToggleMain()
    end
end

----------------------------------------------------------------------
-- Is the Guild OS window on screen? The guild-frame hook mirrors
-- Blizzard's open and close onto it.
----------------------------------------------------------------------
function GuildOS:IsFrontDoorShown()
    return (self.RosterFrame and self.RosterFrame:IsShown()) and true or false
end

function GuildOS:HideFrontDoor()
    if self.RosterFrame then self.RosterFrame:Hide() end
end

-- Refresh the roster when the window is up and the roster tab has been built.
function GuildOS:RefreshRosterUI()
    local f = self.RosterFrame
    if f and f:IsShown() and f.RefreshRoster then f:RefreshRoster() end
end

----------------------------------------------------------------------
-- Utility — print
----------------------------------------------------------------------
function GuildOS:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffFFD700[GuildOS]|r " .. tostring(msg))
end

----------------------------------------------------------------------
-- Structured logger + error resilience
-- Logger.debug gates verbose output (toggle via /guildos debug).
-- SafeCall pcall-wraps risky callbacks so a single failure never breaks
-- the rest of the UI or spams the default error frame; failures land in a
-- session ring buffer viewable via /guildos errors.
----------------------------------------------------------------------
GuildOS.Logger = { debug = false }

function GuildOS.Logger.Debug(msg)
    if GuildOS.Logger.debug then
        GuildOS:Print("|cff888888[debug]|r " .. tostring(msg))
    end
end

function GuildOS.Logger.Info(msg)
    GuildOS:Print(tostring(msg))
end

function GuildOS.Logger.Warn(msg)
    GuildOS:Print("|cffFF8800[warn]|r " .. tostring(msg))
end

local ERROR_RING_MAX = 50

-- Push one message into the session error ring shown by /guildos errors.
-- The sync prefix, and the game's answer (#664): a refused one receives no guildmate's data, so it is recorded and
-- said once a session instead of leaving "not synced yet" with no reason. The reason, or nil when registered.
function GuildOS:RegisterSyncPrefix()
    local ok, result = pcall(function() return self.Compat.RegisterAddonPrefix(self.PREFIX) end)
    local why = ok and self.Compat.PrefixRefusal(result) or (not ok and "error") or nil
    if self.State then self.State.prefixRefused = why end
    if why and not self._prefixTold then
        self._prefixTold = true
        self:RecordError("Addon prefix " .. tostring(self.PREFIX) .. " was refused (" .. why .. ")")
        self:Print(why == "max" and L["The game refused GuildOS's sync channel: your addons together registered the most it allows. Turn off a few addons you do not use, then /reload."]
            or L["The game refused GuildOS's sync channel, so no guild data can arrive. Type /reload; if it says this again, type /guildos errors."])
    end
    return why
end

function GuildOS:RecordError(msg)
    local ring = GuildOS.State.errors
    ring[#ring + 1] = { msg = tostring(msg), when = (GetServerTime and GetServerTime()) or 0 }
    while #ring > ERROR_RING_MAX do table.remove(ring, 1) end
    if GuildOS.Logger.debug then
        GuildOS:Print("|cffFF4444[error]|r " .. tostring(msg))
    end
end

-- pcall a function, capturing any error into GuildOS.State.errors.
-- Returns (ok, errOrResult). Use for event handlers and panel refreshes.
function GuildOS:SafeCall(fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, err = pcall(fn, ...)
    if not ok then GuildOS:RecordError(err) end
    return ok, err
end

----------------------------------------------------------------------
-- Coalesce (issue #324): runs `fn` now, or, when `name` ran less than `gap` seconds ago, once at the
-- end of that window, with the last `fn` it was handed. A burst of calls costs two runs and the last
-- call is never lost. True when it ran now.
----------------------------------------------------------------------
function GuildOS:Coalesce(name, gap, fn)
    local st = self.State.coalesce
    local now, last = GetTime(), st.at[name]
    if not last or now - last >= gap then
        st.at[name], st.waiting[name] = now, nil
        fn()
        return true
    end
    local held = st.waiting[name] ~= nil
    st.waiting[name] = fn
    if not held then
        self.Compat.After(last + gap - now, function()
            local w = st.waiting[name]
            if not w then return end
            st.at[name], st.waiting[name] = GetTime(), nil
            w()
        end)
    end
    return false
end

----------------------------------------------------------------------
-- Inbound work out of the receive frame (issue #501, GuildBank's queue of #499 made general): a message's
-- handling waits in a queue, and the queue works off what fits in BUDGET ms a step, at least one item, then gives
-- the frame back for GAP seconds. While in combat it waits (COMBAT_WAIT seconds between looks): nothing it holds is
-- urgent, and a pull is where a stutter is felt. An item pushed with a key replaces the one of that key still
-- waiting (a member's newer broadcast holds all the older one did). Without a timer (off the game) it is worked at
-- once. Each item is timed under "<label> work" in /gos debug perf.
----------------------------------------------------------------------
local WorkQueue = {}
WorkQueue.__index = WorkQueue
GuildOS.WorkQueue = WorkQueue
WorkQueue.BUDGET = 4         -- ms of work a step, past the first item
WorkQueue.GAP = 0.05         -- seconds between two steps
WorkQueue.COMBAT_WAIT = 2    -- seconds between two looks while in combat

-- `opts.onStep(changed)` runs after each step that worked something (a refresh, once for the step's items);
-- `opts.combat == false` keeps working in combat.
function GuildOS:NewWorkQueue(label, opts)
    opts = opts or {}
    local q = setmetatable({ label = label, workLabel = label .. " work", coalescedLabel = label .. " coalesced",
        head = 1, tail = 0, keyed = {}, onStep = opts.onStep, holdInCombat = opts.combat ~= false }, WorkQueue)
    q.stepFn = function() q:Step() end   -- made once: a step is not a closure a message
    return q
end

function WorkQueue:Pending() return self.tail - self.head + 1 end

-- Queue `fn(a, b, c)`; it returns whether it changed something (onStep's argument).
function WorkQueue:Push(fn, a, b, c, key)
    if key ~= nil then
        local waiting = self.keyed[key]
        if waiting then
            waiting[1], waiting[2], waiting[3], waiting[4] = fn, a, b, c
            GuildOS.Perf:Count(self.coalescedLabel)
            return
        end
    end
    local item = { fn, a, b, c, key }
    if key ~= nil then self.keyed[key] = item end
    self.tail = self.tail + 1
    self[self.tail] = item
    if not (C_Timer and C_Timer.After) then return self:Drain() end
    if not self.running then
        self.running = true
        GuildOS.Compat.After(0, self.stepFn)
    end
end

local function workOne(q, item)
    local key = item[5]
    if key ~= nil and q.keyed[key] == item then q.keyed[key] = nil end
    local t = GuildOS.Perf:Start()
    local ok, did = GuildOS:SafeCall(item[1], item[2], item[3], item[4])
    GuildOS.Perf:Stop(q.workLabel, t)
    return ok and did
end

local stepClock = debugprofilestop
function WorkQueue:Step()
    if self.holdInCombat and InCombatLockdown and InCombatLockdown() then
        GuildOS.Compat.After(self.COMBAT_WAIT, self.stepFn)
        return
    end
    local t0, changed = stepClock and stepClock(), false
    while self.head <= self.tail do
        local item = self[self.head]
        self[self.head], self.head = nil, self.head + 1
        if workOne(self, item) then changed = true end
        if t0 and stepClock() - t0 >= self.BUDGET then break end
    end
    if changed and self.onStep then GuildOS:SafeCall(self.onStep, true) end
    if self.head > self.tail then
        self.head, self.tail, self.running = 1, 0, false
        return
    end
    GuildOS.Compat.After(self.GAP, self.stepFn)
end

-- Everything waiting, now (no timer; tests; a reader that needs the result).
function WorkQueue:Drain()
    local changed = false
    while self.head <= self.tail do
        local item = self[self.head]
        self[self.head], self.head = nil, self.head + 1
        if workOne(self, item) then changed = true end
    end
    self.head, self.tail = 1, 0
    if changed and self.onStep then GuildOS:SafeCall(self.onStep, true) end
end

----------------------------------------------------------------------
-- Where the time goes (issue #324): calls, milliseconds and bytes per label since login or the last
-- reset, for /gos perf and Audit > Sync. A report of high CPU came with no logs, and nothing kept
-- how often the guild's traffic or the roster events arrive. Session only; two clock reads a call.
----------------------------------------------------------------------
local Perf = {}
GuildOS.Perf = Perf
local clock = debugprofilestop   -- the client's milliseconds; absent off the game, and only counts then

-- While /gos debug mem who measures (Core/MemWho.lua), each timed section also says what it allocated.
function Perf:Start()
    local t = clock and clock() or nil
    local W = GuildOS.MemWho
    if t and W and W.active then W:SectionStart(t) end
    return t
end

local function perfRow(label)
    local st = GuildOS.State.perf
    st.since = st.since or GetTime()
    local row = st.rows[label]
    if not row then
        row = { n = 0, ms = 0, max = 0, bytes = 0 }
        st.rows[label] = row
    end
    return row
end

function Perf:Count(label)
    local row = perfRow(label)
    row.n = row.n + 1
end

function Perf:Stop(label, t0, bytes)
    local W = GuildOS.MemWho
    if t0 and W and W.active then W:SectionStop(label, t0) end
    local row = perfRow(label)
    row.n = row.n + 1
    if t0 and clock then
        local ms = clock() - t0
        row.ms = row.ms + ms
        if ms > row.max then row.max = ms end
    end
    if bytes then row.bytes = row.bytes + bytes end
end

-- The load's own rows (issue #484): "boot <step>" for each step of ADDON_LOADED, PLAYER_LOGIN and each module's start,
-- kept apart from the rows above and never zeroed, so /gos debug perf lists them under "Since load" whenever it is read.
function Perf:Boot(label, t0)
    local st = GuildOS.State.perf
    st.boot = st.boot or {}
    local row = st.boot[label]
    if not row then
        row = { n = 0, ms = 0, max = 0 }
        st.boot[label] = row
    end
    row.n = row.n + 1
    if t0 and clock then
        local ms = clock() - t0
        row.ms = row.ms + ms
        if ms > row.max then row.max = ms end
    end
end

-- A row measured elsewhere (the files' load, from the stamps Config.lua and the TOC's last file take).
function Perf:BootSpan(label, ms)
    if type(ms) ~= "number" or ms < 0 then return end
    local st = GuildOS.State.perf
    st.boot = st.boot or {}
    st.boot[label] = { n = 1, ms = ms, max = ms }
end

function Perf:Reset()
    local boot = GuildOS.State.perf and GuildOS.State.perf.boot
    GuildOS.State.perf = { rows = {}, since = GetTime(), boot = boot }
end

-- The `n` slowest boot rows (default 3), as { label, ms }: /gos debug spikes lists them under its own.
function Perf:BootRows(n)
    local st, list = GuildOS.State.perf, {}
    for label, row in pairs(st and st.boot or {}) do
        if type(row) == "table" and tonumber(row.max) then list[#list + 1] = { label = tostring(label), ms = row.max } end
    end
    table.sort(list, function(a, b) return a.ms > b.ms end)
    for i = (n or 3) + 1, #list do list[i] = nil end
    return list
end

-- The boot rows, slowest first, BOOT_SHOWN of them: the whole load first ("boot files", "boot PLAYER_LOGIN").
Perf.BOOT_SHOWN = 15
local function bootLines(st, line)
    local list = {}
    for label, row in pairs(st.boot or {}) do list[#list + 1] = { label = label, row = row } end
    if #list == 0 then return end
    pcall(table.sort, list, function(a, b)
        if a.row.ms ~= b.row.ms then return a.row.ms > b.row.ms end
        return a.label < b.label
    end)
    line(function() return L["Since load:"] end)
    for i = 1, math.min(#list, Perf.BOOT_SHOWN) do
        local r = list[i]
        line(function()
            local row = r.row
            local text = string.format("%s: %.0f ms", tostring(r.label), row.ms)
            if row.n > 1 then text = text .. string.format(" (%d, max %.1f)", row.n, row.max) end
            return text
        end)
    end
end

-- What /gos perf says: the game's own profiler when this client has one, then every label by time spent. Each line
-- goes to `emit` as soon as it is made, and each is made apart (2.9.5): one that raises is skipped, the others are
-- still said, and the header is said before anything else is read.
function Perf:EachLine(emit)
    local st = GuildOS.State.perf
    local mins = 1
    pcall(function() mins = math.max(1, math.floor((GetTime() - (st.since or GetTime())) / 60 + 0.5)) end)
    local function line(build)
        local ok, text = pcall(build)
        if ok and type(text) == "string" then emit(text) end
    end
    line(function() return string.format(L["GuildOS performance, last %d min:"], mins) end)
    line(function()
        local cpu = GuildOS.Compat.AddOnCPU(GuildOS.ADDON_NAME or "GuildOS")
        if cpu then
            return string.format(L["Game profiler: GuildOS %.2f ms a frame now, %.2f this session, peak %.1f ms; every addon %.2f ms a frame."],
                cpu.recent or 0, cpu.session or 0, cpu.peak or 0, cpu.all or 0)
        end
        return L["This client has no addon profiler; the times below are GuildOS's own."]
    end)
    local rows = {}
    for label, row in pairs(st.rows or {}) do rows[#rows + 1] = { label = label, row = row } end
    if #rows == 0 then
        line(function() return L["Nothing measured yet."] end)
        bootLines(st, line)
        return
    end
    pcall(table.sort, rows, function(a, b)
        if a.row.ms ~= b.row.ms then return a.row.ms > b.row.ms end
        if a.row.n ~= b.row.n then return a.row.n > b.row.n end
        return a.label < b.label
    end)
    for _, r in ipairs(rows) do
        line(function()
            local row = r.row
            local text = string.format("%s: %d (%.1f/min)", tostring(r.label), row.n, row.n / mins)
            if row.ms > 0 then text = text .. string.format(", %.0f ms, max %.1f", row.ms, row.max) end
            if row.bytes > 0 then text = text .. string.format(", %.1f KB", row.bytes / 1024) end
            return text
        end)
    end
    bootLines(st, line)
end

function Perf:Lines()
    local lines = {}
    self:EachLine(function(text) lines[#lines + 1] = text end)
    return lines
end

function Perf:Print()
    self:EachLine(function(text) GuildOS:Print(text) end)
end

----------------------------------------------------------------------
-- Permission checks
----------------------------------------------------------------------
function GuildOS:IsOfficer()
    if not IsInGuild() then return false end
    local _, _, rankIndex = GetGuildInfo("player")
    if not rankIndex then return false end
    local maxRank = (self.db and self.db.settings and self.db.settings.officerMaxRank) or 1
    return rankIndex <= maxRank
end

-- The officer threshold is the guild's, not each account's (issue #81). Stored per account, it
-- let an officer tick an "Officer Alt" rank that no other client knew of, and since #78 every
-- officer message from that alt was dropped everywhere else. An officer's change is stamped and
-- published; every client keeps the newest stamp an officer sent over GUILD (SyncService's
-- officer-domain check). Until somebody changes it, each client keeps the value it had.
local RANK_FUTURE_SLACK = 300   -- seconds a stamp may run ahead of this client's clock, as RI's
local MAX_RANK_INDEX = 9        -- guild ranks are 0..9

-- The stamp only moves forward, past the one this client holds: a clock a second behind, or
-- two clicks in one second, would otherwise stamp a change the rest of the guild rejects as
-- old, and the guild would stay split. Only an officer changes it, and the change goes out
-- even when it demotes that officer: the receivers judge the sender by their own threshold,
-- which still counts them. This is always a choice made by hand: the game's reading never
-- travels here (#464), so everything a client hears on "officers" is a hand-set threshold.
function GuildOS:SetOfficerMaxRank(maxRank)
    if not self:IsOfficer() then return false end
    local s = self.db.settings
    s.officerMaxRank = maxRank
    s.officerMaxRankAuto = nil
    local at = math.max(GetServerTime(), (s.officerMaxRankAt or 0) + 1, (s.officerMaxRankResetAt or 0) + 1)
    -- Never the stamp and ranks of an event limit: receivers would take it for an old client's copy (#331).
    while self:_IsEventLimitCopy(at, maxRank) do at = at + 1 end
    s.officerMaxRankAt = at
    self:PublishOfficerMaxRank(true)
    return true
end

-- Officers re-send it on the 5-minute sync and when asked, so a client that missed the change
-- still gets it. `justChanged` skips the officer check for the change SetOfficerMaxRank has
-- just made, which may have demoted the sender. The game's reading and the reset to it go on
-- actions of their own, which a client before 2.8 hands to OnOfficerMaxRankSync and drops there
-- for having no `max`.
function GuildOS:PublishOfficerMaxRank(justChanged)
    local s = self.db and self.db.settings
    if not (s and self.SyncService and (justChanged or self:IsOfficer())) then return end
    if s.officerMaxRankAt then
        self.SyncService:Publish("guildcfg", "officers", { max = s.officerMaxRank }, { rev = s.officerMaxRankAt })
    end
    if justChanged then return end
    if s.officerMaxRankResetAt then
        self.SyncService:Publish("guildcfg", "offreset", {}, { rev = s.officerMaxRankResetAt })
    end
    if s.officerAutoAt and self:IsGuildMaster() then
        self.SyncService:Publish("guildcfg", "offauto", { top = s.officerAutoMax }, { rev = s.officerAutoAt })
    end
end

-- A stamp from the wire: a real time, held to RANK_FUTURE_SLACK ahead of this client's clock; nil otherwise.
-- `at > 0` also turns away NaN, which compares false to everything and would switch newest-wins off for
-- good on the client that stored it.
local function wireStamp(rev)
    local at = tonumber(rev)
    if not (at and at > 0 and at < math.huge) then return nil end
    return math.min(at, GetServerTime() + RANK_FUTURE_SLACK)
end
local function wireRank(v)
    if type(v) ~= "number" or v < 0 or v > MAX_RANK_INDEX or v ~= math.floor(v) then return nil end
    return v
end

-- A hand-set threshold, as 2.7 keeps it: newest wins, a tie goes to the lower. One made before an
-- officer reset the guild to the game's permission is void (#464): a 2.7 client still holding it
-- re-sends it on its 5-minute sync, with its old stamp.
function GuildOS:OnOfficerMaxRankSync(env)
    local data = env and env.data
    local at = wireStamp(env and env.rev)
    local max = type(data) == "table" and wireRank(data.max)
    if not (at and max) then return end
    local s = self.db.settings
    if s.officerMaxRankResetAt and at <= s.officerMaxRankResetAt then return end
    -- Newest wins; two changes stamped in the same second settle on the lower threshold, the
    -- same answer on every client whatever order they arrive in.
    local held = s.officerMaxRankAt
    if held and (at < held or (at == held and max >= (s.officerMaxRank or 1))) then return end
    -- A client up to 1.12 read the event limit as this one and its officers re-send it as
    -- theirs, with the event limit's own stamp (#331): that copy is not an officer change.
    if GuildOS:_IsEventLimitCopy(at, max) then return end
    -- Kept so the event limit, arriving after such a copy, can put the officers back.
    s.officerMaxRankPrev, s.officerMaxRankPrevAt = s.officerMaxRank, s.officerMaxRankAt
    s.officerMaxRankPrevAuto = s.officerMaxRankAuto
    s.officerMaxRank, s.officerMaxRankAt, s.officerMaxRankAuto = max, at, nil
end

----------------------------------------------------------------------
-- Officers from the game (#464): the ranks that may read officer chat
----------------------------------------------------------------------
-- Until somebody sets the threshold by hand, it follows the game: rank 0 and every rank after it,
-- without a gap, whose rank flags let it listen to officer chat. Three things, kept apart:
--   * the hand-set threshold (officerMaxRank/officerMaxRankAt, the "officers" action 2.7 knows),
--     which always wins, newest first;
--   * the game's reading, which only the Guild Master's client publishes ("offauto": `top`, never
--     `max`), newest first, applied where nothing is hand-set; another officer's client uses its
--     own reading only until the Guild Master's arrives, and never sends it, so two clients that
--     read the flags differently cannot re-stamp each other;
--   * the reset to the game's permission ("offreset"), an officer's click, that voids every hand-set
--     threshold stamped before it.
-- officerMaxRank always holds the threshold in force, since every module reads it; officerMaxRankAuto
-- says it came from the game. A client that cannot read the flags (WoW: Forever, or a client with only
-- the global that reads the selected rank) changes nothing, and tells its Guild Master once.
GuildOS.OFFICER_DETECT_GAP = 30      -- seconds between two reads of the ranks' flags
GuildOS.OFFICER_DETECT_SETTLE = 60   -- seconds after the first roster before a read is stamped: the
                                     -- guild's own threshold arrives with the login sync first

function GuildOS:IsGuildMaster()
    if not IsInGuild() then return false end
    return select(3, GetGuildInfo("player")) == 0
end

-- Somebody chose this guild's threshold by hand: an officer's change (also one stamped before 2.8), or a
-- choice made on this account before the threshold was the guild's (issue #81), which "Share" still offers.
function GuildOS:IsOfficerMaxRankManual()
    local s = self.db and self.db.settings
    if not s then return false end
    if s.officerMaxRankAt then return true end
    if s.officerMaxRankAuto then return false end
    return (s.officerMaxRank or 1) ~= 1
end

-- The highest rank index from 0 whose ranks, all of them up to it, may read officer chat; nil when
-- this client cannot tell (no ranks yet, or a rank's flags it may not read).
function GuildOS:DetectOfficerMaxRank()
    local n = GuildControlGetNumRanks and GuildControlGetNumRanks() or 0
    if type(n) ~= "number" or n < 1 then return nil end
    local last = math.min(n - 1, MAX_RANK_INDEX)
    for i = 1, last do
        local listen = self.Compat.RankCanListenOfficerChat(i)
        if listen == nil then return nil end
        if not listen then return i - 1 end
    end
    return last
end

-- What the game says for this guild: the Guild Master's published reading, else this client's own.
function GuildOS:GameOfficerMaxRank()
    local s = self.db and self.db.settings
    if s and s.officerAutoAt then return s.officerAutoMax end
    return self.State.officerDetected
end

-- Puts the game's reading in force where nothing is hand-set.
function GuildOS:_ApplyOfficerAuto()
    local s = self.db and self.db.settings
    if not s or self:IsOfficerMaxRankManual() then return end
    local game = self:GameOfficerMaxRank()
    if game == nil then return end
    s.officerMaxRank, s.officerMaxRankAuto = game, true
end

-- The Guild Master's reading: from rank 0 only (by the roster), newest wins.
function GuildOS:OnOfficerAutoSync(env, sender)
    local data = env and env.data
    local at = wireStamp(env and env.rev)
    local top = type(data) == "table" and wireRank(data.top)
    if not (at and top and sender and self:HasRankUpToByName(sender, 0)) then return end
    local s = self.db.settings
    if s.officerAutoAt and at <= s.officerAutoAt then return end
    s.officerAutoMax, s.officerAutoAt = top, at
    self:_ApplyOfficerAuto()
end

-- An officer's reset to the game's permission: every hand-set threshold stamped up to it is void.
function GuildOS:OnOfficerResetSync(env)
    local at = wireStamp(env and env.rev)
    if not at then return end
    local s = self.db.settings
    if s.officerMaxRankResetAt and at <= s.officerMaxRankResetAt then return end
    s.officerMaxRankResetAt = at
    if s.officerMaxRankAt and s.officerMaxRankAt <= at then s.officerMaxRankAt = nil end
    if not s.officerMaxRankAt then
        s.officerMaxRankAuto = true          -- also a choice ticked on this account before #81
        if self:GameOfficerMaxRank() == nil then s.officerMaxRank = 1 end
        self:_ApplyOfficerAuto()
    end
end

-- One read of the flags. The Guild Master's client stamps and publishes a reading that differs from
-- the one the guild holds; everyone else keeps theirs for itself. True when it published.
function GuildOS:RunOfficerDetection()
    local s = self.db and self.db.settings
    if not (s and IsInGuild()) then return false end
    local detected = self:DetectOfficerMaxRank()
    self.State.officerDetected = detected
    local gm = self:IsGuildMaster()
    if detected == nil then
        if gm and not self:IsOfficerMaxRankManual() and (GuildControlGetNumRanks and (GuildControlGetNumRanks() or 0) > 1)
            and not s.officerRanksHintShown then
            s.officerRanksHintShown = true
            self:Print(L["The game doesn't tell GuildOS which ranks can read officer chat here. Choose your officer ranks in Settings › Guild rules."])
        end
        return false
    end
    local published = false
    if gm and detected ~= s.officerAutoMax then
        s.officerAutoMax = detected
        s.officerAutoAt = math.max(GetServerTime(), (s.officerAutoAt or 0) + 1)
        if self.SyncService then
            self.SyncService:Publish("guildcfg", "offauto", { top = detected }, { rev = s.officerAutoAt })
        end
        published = true
    end
    self:_ApplyOfficerAuto()
    return published
end

-- "Use the game's officer chat permission": an officer's click, stamped past the hand-set threshold it
-- voids; false when no reading is known here, or this is no officer's client.
function GuildOS:UseGameOfficerRanks()
    if not self:IsOfficer() then return false end
    if self:GameOfficerMaxRank() == nil then self.State.officerDetected = self:DetectOfficerMaxRank() end
    if self:GameOfficerMaxRank() == nil then return false end
    local s = self.db.settings
    local at = math.max(GetServerTime(), (s.officerMaxRankAt or 0) + 1, (s.officerMaxRankResetAt or 0) + 1)
    self:OnOfficerResetSync({ rev = at })
    if self.SyncService then self.SyncService:Publish("guildcfg", "offreset", {}, { rev = at }) end
    if self:IsGuildMaster() then self:RunOfficerDetection() end
    return true
end

-- One timer holds every event of its window (a roster burst, a rank edited): the first read waits
-- OFFICER_DETECT_SETTLE, each later one OFFICER_DETECT_GAP, and a read due in combat waits for the next
-- window. No frame script, and nothing on the event itself but a flag.
function GuildOS:ScheduleOfficerDetection()
    local st = self.State
    if st.officerDetectHeld then return end
    st.officerDetectHeld = true
    local wait = st.officerDetectSettled and self.OFFICER_DETECT_GAP or self.OFFICER_DETECT_SETTLE
    self.Compat.After(wait, function()
        st.officerDetectHeld, st.officerDetectSettled = nil, true
        if InCombatLockdown and InCombatLockdown() then return GuildOS:ScheduleOfficerDetection() end
        GuildOS:SafeCall(GuildOS.RunOfficerDetection, GuildOS)
    end)
end

-- Every event limit an officer stamped, held a while (#331): an old client's officer copy carries one of
-- these exact (stamp, ranks) pairs, also of a limit that has since been replaced.
local EVENT_SEEN_KEEP = 8
function GuildOS:_SeeEventLimit(at, max)
    local s = self.db.settings
    s.eventMaxRankSeen = s.eventMaxRankSeen or {}
    s.eventMaxRankSeen[at] = max
    local stamps = {}
    for k in pairs(s.eventMaxRankSeen) do stamps[#stamps + 1] = k end
    if #stamps <= EVENT_SEEN_KEEP then return end
    table.sort(stamps)
    for i = 1, #stamps - EVENT_SEEN_KEEP do s.eventMaxRankSeen[stamps[i]] = nil end
end

function GuildOS:_IsEventLimitCopy(at, max)
    local s = self.db and self.db.settings
    if not (s and at and max) then return false end
    if s.eventMaxRankAt == at and s.eventMaxRank == max then return true end
    return s.eventMaxRankSeen ~= nil and s.eventMaxRankSeen[at] == max
end

-- Who creates calendar events (issue #283): ranks 0 to this. The guild's, stamped and published as the
-- officer threshold is, and never fewer ranks than the officers: unset, the officers alone.
function GuildOS:EventMaxRank()
    local s = self.db and self.db.settings
    local officers = (s and s.officerMaxRank) or 1
    return math.max(officers, (s and s.eventMaxRank) or officers)
end

function GuildOS:MayCreateEvents()
    if not IsInGuild() then return false end
    local _, _, rankIndex = GetGuildInfo("player")
    return rankIndex ~= nil and rankIndex <= self:EventMaxRank()
end

-- A named player whose rank lets them create events, read off the roster as IsOfficerByName reads it.
function GuildOS:MayCreateEventsByName(fullName)
    return self:HasRankUpToByName(fullName, self:EventMaxRank())
end

-- Only an officer changes it, as the officer threshold; the stamp only moves forward.
function GuildOS:SetEventMaxRank(maxRank)
    if not self:IsOfficer() then return false end
    if type(maxRank) ~= "number" or maxRank < 0 or maxRank > MAX_RANK_INDEX or maxRank ~= math.floor(maxRank) then return false end
    local s = self.db.settings
    s.eventMaxRank = maxRank
    local at = math.max(GetServerTime(), (s.eventMaxRankAt or 0) + 1)
    while s.officerMaxRankAt == at and s.officerMaxRank == maxRank do at = at + 1 end
    s.eventMaxRankAt = at
    self:_SeeEventLimit(s.eventMaxRankAt, maxRank)
    self:PublishEventMaxRank(true)
    return true
end

function GuildOS:PublishEventMaxRank(justChanged)
    local s = self.db and self.db.settings
    if not (s and s.eventMaxRankAt and self.SyncService and (justChanged or self:IsOfficer())) then return end
    self.SyncService:Publish("guildcfg", "events", { max = s.eventMaxRank }, { rev = s.eventMaxRankAt })
end

-- Newest wins, as OnOfficerMaxRankSync; two changes in the same second settle on the fewer ranks.
function GuildOS:OnEventMaxRankSync(env)
    local data = env and env.data
    local at = env and tonumber(env.rev)
    local max = type(data) == "table" and type(data.max) == "number" and data.max
    if not (at and at > 0 and at < math.huge and max) then return end
    if max < 0 or max > MAX_RANK_INDEX or max ~= math.floor(max) then return end
    at = math.min(at, GetServerTime() + RANK_FUTURE_SLACK)
    local s = self.db.settings
    self:_SeeEventLimit(at, max)
    -- The officer threshold we hold is an old client's copy of this change (#331), even of one
    -- older than the limit we keep: back to the one before it, unless that was a copy too.
    if s.officerMaxRankAt == at and s.officerMaxRank == max then
        local prev, prevAt = s.officerMaxRankPrev, s.officerMaxRankPrevAt
        if self:_IsEventLimitCopy(prevAt, prev) then prev, prevAt = nil, nil end
        s.officerMaxRank, s.officerMaxRankAt = prev, prevAt
        if not prevAt then
            s.officerMaxRankAuto = s.officerMaxRankPrevAuto
            self:_ApplyOfficerAuto()
        end
    end
    local held = s.eventMaxRankAt
    if held and (at < held or (at == held and max >= (s.eventMaxRank or 0))) then return end
    s.eventMaxRank, s.eventMaxRankAt = max, at
    -- An open calendar shows the New Event button the moment the limit lets this rank in.
    if self.Calendar and self.Calendar.Refresh then self.Calendar:Refresh() end
end

-- Check whether a named player (may include realm, e.g. "Name-Realm") is an officer
-- by scanning the guild roster. Used to validate incoming officer-only messages.
function GuildOS:IsOfficerByName(fullName)
    local maxRank = (self.db and self.db.settings and self.db.settings.officerMaxRank) or 1
    return self:HasRankUpToByName(fullName, maxRank)
end

-- Whether a named player's guild rank is 0 to `maxRank`, by the roster: the officer check, with its
-- threshold as a parameter (issue #283).
function GuildOS:HasRankUpToByName(fullName, maxRank)
    if not IsInGuild() or not fullName then return false end
    local rankIndex
    -- Retail: connected realms put namesakes in one guild, so only the whole key is trusted: an
    -- officer's name on another realm carries no rank (ADR-0026). No realm means this client's.
    if GuildOS.Client and GuildOS.Client.isRetail then
        local key = self:RankName("key", fullName)
        rankIndex = key ~= nil and self:RosterRanks("key")[key]
    else
        -- Normalise: strip realm if present. On WoW: Forever a sender's "Chehul-Costa" is the roster's "Chehul Costa",
        -- never every officer named Chehul (audit N1).
        local shortName = self:RankName("short", fullName)
        rankIndex = shortName ~= nil and self:RosterRanks("short")[shortName]
    end
    return type(rankIndex) == "number" and rankIndex <= maxRank
end

-- The roster's rank of each name, as the officer checks match it (issue #473): every officer write that
-- arrives asks one, and each ask read the whole roster. Read once, and again after a roster event
-- (OnGuildRosterUpdate: GUILD_ROSTER_UPDATE, a guild joined or left), or when the member count or this
-- client's realm (which the names are matched with) is not the one it was read with. `kind`:
--   "key"   (retail) the member key: the first line with it wins, false for a line with no rank;
--   "short" ShortName (Forever's surname included): the lowest rank of the lines with it.
-- A line whose name or rank the client keeps secret matches nobody.
local rosterRanks = {}
local RANK_MATCH = {
    key = function(name) return GuildOS:KeyOfRosterName(name) end,
    short = function(name) return GuildOS:ShortName(name) end,
}
-- A name as `kind` matches it (RANK_MATCH), worked out once per name and realm (issue #499): the roster read again
-- after every roster event cut and joined every member's name, and every officer write that arrived its sender's,
-- a string or three each, in the frame the message came. The answer depends only on the name and this client's
-- realm (the client's flavour does not change in a session).
local rankNames, rankNamesRealm, rankNamesN = { key = {}, short = {} }, nil, 0
local RANK_NAMES_MAX = 8192
function GuildOS:RankName(kind, name)
    if type(name) ~= "string" or self.Compat.IsSecret(name) then return RANK_MATCH[kind](name) end
    local realm = self:GetClientRealm()
    if realm ~= rankNamesRealm or rankNamesN >= RANK_NAMES_MAX then
        rankNames, rankNamesRealm, rankNamesN = { key = {}, short = {} }, realm, 0
    end
    local memo = rankNames[kind]
    local k = memo[name]
    if k == nil then
        k = RANK_MATCH[kind](name)
        memo[name], rankNamesN = (k == nil) and false or k, rankNamesN + 1
        return k
    end
    if k == false then return nil end
    return k
end

function GuildOS:RosterRanks(kind)
    local n = GetNumGuildMembers() or 0
    local realm = self:GetClientRealm()
    local c = rosterRanks[kind]
    if c and not c.stale and c.n == n and c.realm == realm then return c.map end
    local lowest = kind == "short"
    -- The same table read again in place: a roster event a few seconds apart made a new map of every member each time.
    local map = c and c.map
    if map then for k in pairs(map) do map[k] = nil end else map = {} end
    for i = 1, n do
        local name, _, rankIndex = GetGuildRosterInfo(i)
        if name and not self.Compat.IsSecret(name, rankIndex) then
            local k = self:RankName(kind, name)
            if k ~= nil then
                local had = map[k]
                if lowest then
                    if rankIndex and (had == nil or rankIndex < had) then map[k] = rankIndex end
                elseif had == nil then
                    map[k] = rankIndex or false
                end
            end
        end
    end
    if c then
        c.map, c.n, c.realm, c.stale = map, n, realm, nil
    else
        rosterRanks[kind] = { map = map, n = n, realm = realm }
    end
    return map
end

-- The roster changed: every map above is read again on its next ask (into the same table).
function GuildOS:ForgetRosterRanks()
    for _, c in pairs(rosterRanks) do c.stale = true end
    -- And the roster's name index (Compat.FindGuildRosterIndex, issue #501).
    if self.Compat and self.Compat.ForgetRosterIndex then self.Compat.ForgetRosterIndex() end
end

----------------------------------------------------------------------
-- Config accessors (Rule 8 — never read db.settings.* directly from UI)
----------------------------------------------------------------------
function GuildOS:GetSetting(key)
    return self.db and self.db.settings and self.db.settings[key]
end

function GuildOS:SetSetting(key, value)
    if self.db and self.db.settings then
        self.db.settings[key] = value
    end
end

-- Do the guild's lines (crafters, wishlist, soft reserves) go on this item tooltip?
-- "always", "shift" (the default, also with nothing saved) or "off" (issue #39). A link clicked in chat counts as asked for:
-- shift-clicking it pastes it into the chat box instead.
-- ponytail: pressing Shift mid-hover only shows up where the owner refreshes its
-- tooltip (bags, character, action bars, every 0.2s); elsewhere hover again.
function GuildOS:ShowsItemTooltipInfo(tooltip)
    local mode = self:GetSetting("itemTooltip")
    if mode == "off" then return false end
    return mode == "always" or tooltip == ItemRefTooltip or IsShiftKeyDown()
end

----------------------------------------------------------------------
-- Dates in the client's language (issue #307)
----------------------------------------------------------------------
-- The game's date() names the weekday and the month (%a %A %b %B) in English on every client, so a
-- frFR calendar said "Monday, 09 Nov 2026". LocalDate takes date()'s own format and fills those four
-- from the translations; the rest (%d %H %M %Y, %%) is date()'s. A whole date's layout is the
-- translation's too: callers pass it as L["%A, %d %b %Y"], which a language may reorder, put the year
-- first or name the month in full (%B). tools/date-names.lua fails on a date() whose format names one.
-- "May" is the month's one key for both: every language's full name, short enough for either.
local dateNames   -- built at the first call, once every Locales file has filled L
local function namesOfDates()
    dateNames = dateNames or {
        a = { L["Sun"], L["Mon"], L["Tue"], L["Wed"], L["Thu"], L["Fri"], L["Sat"] },
        A = { L["Sunday"], L["Monday"], L["Tuesday"], L["Wednesday"], L["Thursday"], L["Friday"], L["Saturday"] },
        b = { L["Jan"], L["Feb"], L["Mar"], L["Apr"], L["May"], L["Jun"],
              L["Jul"], L["Aug"], L["Sep"], L["Oct"], L["Nov"], L["Dec"] },
        B = { L["January"], L["February"], L["March"], L["April"], L["May"], L["June"],
              L["July"], L["August"], L["September"], L["October"], L["November"], L["December"] },
    }
    return dateNames
end

-- One replacement function for every call (no closure each time: a chat card dates 40 lines a redraw), reading
-- the date being written from `dateNow`.
local dateNow
local function localName(c)
    local list = dateNames[c]
    if not list then return "%" .. c end   -- date()'s own, %% included
    local name = list[(c == "a" or c == "A") and dateNow.wday or dateNow.month] or ""
    return (name:gsub("%%", "%%%%"))       -- a name is text to date(), never a format
end
function GuildOS:LocalDate(fmt, timestamp)
    fmt = tostring(fmt or "")
    -- Nothing to name ("%H:%M", "%d/%m"): date()'s own, without the table of the date.
    if not fmt:find("%%[aAbB]") then return date(fmt, timestamp) end
    namesOfDates()
    dateNow = date("*t", timestamp)
    local localized = fmt:gsub("%%(.)", localName)
    return date(localized, timestamp)
end

----------------------------------------------------------------------
-- Feature toggles (Rule 8 — never read db.settings.modules directly).
-- Keys are the feature ids from UI/FeatureRegistry.lua. Default is ON:
-- an absent key means "never touched", not "off". `core` features can
-- never be turned off — that is how a user would lock themselves out of
-- the Settings window that would turn them back on.
----------------------------------------------------------------------
function GuildOS:IsFeatureEnabled(id)
    if type(id) ~= "string" then return false end
    -- UI loads after Core, so the registry is resolved per call, not per load.
    local def = self.UI and self.UI.GetFeature and self.UI:GetFeature(id)
    if def and def.core then return true end
    local mods = self.db and self.db.settings and self.db.settings.modules
    if not mods then return true end
    return mods[id] ~= false
end

function GuildOS:SetFeatureEnabled(id, enabled)
    if type(id) ~= "string" then return end
    local def = self.UI and self.UI.GetFeature and self.UI:GetFeature(id)
    if def and def.core then return end
    if not (self.db and self.db.settings) then return end
    self.db.settings.modules = self.db.settings.modules or {}
    -- GetChecked() returns true or nil (never false) in TBC, so store an
    -- explicit boolean — IsFeatureEnabled compares against false.
    enabled = enabled and true or false
    self.db.settings.modules[id] = enabled
    if self.UI and self.UI.OnFeatureToggled then self.UI:OnFeatureToggled(id, enabled) end
end

----------------------------------------------------------------------
-- Loot distribution system chosen by the guild (Settings, officer).
-- Drives the default Loot Master flow; read by features that present
-- loot UI. "rolls" = /roll MS/OS (default), "wishlist" = interest
-- lists, "dkp" = the Points economy.
--
-- "tmb" is no longer one (audit R8, B16): it was the wishlist under another name. A guild or a core saved
-- with it, or an officer's client from before that sends it, reads as "wishlist" (LootSystemKey).
----------------------------------------------------------------------
-- `retail = false`: not offered on retail.
-- "plus1", "dkpbid" and "dkpsealed" (issue #334) are ready-made loot rules of the loot master
-- (LootRule:FromLegacy), which retail does not have: the +1 counter, and DKP won by an open bid or by
-- a sealed one that pays the second price. "sk" and "karma" (issue #337) are two more: Suicide Kings,
-- a list whose winner drops to the end, and karma, a bonus added to the roll of which the winner
-- loses half. "council" (issue #336): the guild's officers vote among whoever asked, and the master
-- looter confirms.
GuildOS.LOOT_SYSTEMS = {
    { key = "rolls",    label = "/roll (MS/OS)" },
    { key = "plus1",    label = "MS > OS +1", retail = false },
    -- The Plus One (ADR-0057): in main spec the lowest +1 wins, a contested win adds one, weekly reset.
    { key = "plusone",  label = "Plus One (+1)", retail = false },
    { key = "wishlist", label = "Wishlist" },
    { key = "dkp",      label = "DKP / Points" },
    { key = "dkpbid",   label = "DKP bidding", retail = false },
    { key = "dkpsealed", label = "DKP sealed second-price", retail = false },
    { key = "epgp",     label = "EPGP" },
    { key = "sk",       label = "Suicide Kings", retail = false },
    { key = "karma",    label = "Karma", retail = false },
    { key = "council",  label = "Loot council", retail = false },
    { key = "external", label = "External / Off" },
}

-- The loot systems this client offers, in order.
function GuildOS:LootSystemsHere()
    local out = {}
    for _, sys in ipairs(self.LOOT_SYSTEMS) do
        if not (sys.retail == false and self.Client.isRetail) then out[#out + 1] = sys end
    end
    return out
end

-- A loot system's key as this version reads it: the old "tmb" is the wishlist (audit R8, B16).
function GuildOS.LootSystemKey(sys)
    if sys == "tmb" then return "wishlist" end
    return sys
end

-- Whether `key` is a loot system this client offers.
local function lootSystemHere(key)
    for _, sys in ipairs(GuildOS:LootSystemsHere()) do
        if sys.key == key then return true end
    end
    return false
end
function GuildOS:IsLootSystemHere(key) return lootSystemHere(key) end

-- The loot system in force (issue #338): the one the raid's active core chose for itself, else the
-- guild's. `coreName` asks for another core; "" is the guild's own, whatever core is active.
-- With the raid night's own rule in force (the site's, guildos-web#516), the loot system of before
-- that rule reads closest to, so the announce and the screens follow the rule being played.
function GuildOS:GetLootSystem(coreName)
    if coreName == nil then
        local LR = self.LootRule
        -- A night whose loot the site says is outside GuildOS (audit L5) is "external", whatever was chosen here.
        if LR and LR.NightExternal and self.db and LR:NightExternal() then return "external" end
        local night = LR and LR.Night and self.db and LR:Night()
        if night then return LR:SystemOf(night) end
        -- L5: the site named only a loot system for tonight: that one, the saved choice untouched.
        local sys = LR and LR.NightSystem and self.db and LR:NightSystem()
        if sys then return sys end
    end
    return self:BaseLootSystem(coreName)
end

-- The same without the night's rule: what the core, or the guild, chose.
function GuildOS:BaseLootSystem(coreName)
    local CM = self.CoreManager
    if coreName ~= "" and CM and CM.GetLootSystem and self.db and self.db.cores then
        local own = CM:GetLootSystem(coreName)
        if own and lootSystemHere(own) then return own end
    end
    -- The guild's rule saved on the site (#613) names the guild's system: the screens follow the rule played.
    local LR = self.LootRule
    local site = LR and LR.SiteGuild and self.db and LR:SiteGuild()
    if site then return LR:SystemOf(site) end
    return GuildOS.LootSystemKey(self:GetSetting("lootSystem")) or "rolls"
end

-- A loot system's name on its button. On retail nobody /rolls: "rolls" is the free roll, where whoever
-- received a tradeable item awards it to the raid's best answer (TradeCouncil, issue #185).
function GuildOS:LootSystemLabel(sys)
    if sys.key == "rolls" and self.Client.isRetail then return L["Free roll"] end
    if sys.key == "dkpbid" then return L["DKP bidding"] end
    if sys.key == "dkpsealed" then return L["DKP sealed second-price"] end
    if sys.key == "sk" then return L["Suicide Kings"] end
    if sys.key == "karma" then return L["Karma"] end
    if sys.key == "plusone" then return L["Plus One (+1)"] end
    if sys.key == "council" then return L["Loot council"] end
    return sys.label
end

-- True unless the loot system in force has opted out of GuildOS loot handling entirely
-- ("external": loot is run by Gargul/RCLootCouncil/etc.).
function GuildOS:LootSystemActive()
    return self:GetLootSystem() ~= "external"
end

-- The guild's loot system, or with `coreName` that core's own (issue #338; nil for a core goes back to
-- following the guild). Returns false when a core's choice was not saved.
function GuildOS:SetLootSystem(sys, coreName)
    local ofCore = coreName ~= nil and coreName ~= ""
    -- The guild's is the site's while it sends a rule (#613): chosen on guildos.me, never here.
    if not ofCore and self.LootRule and self.LootRule.SiteGuild and self.LootRule:SiteGuild() then return false end
    if ofCore then
        if not (self.CoreManager and self.CoreManager:SetLootSystem(coreName, sys)) then return false end
    else
        self:SetSetting("lootSystem", sys)
    end
    -- EPGP is its own system (issue #319): choosing it puts the points in EPGP, and going back to DKP
    -- takes them out of it. The standings are the same rows either way: nothing is lost.
    -- A core's choice moves that core's own pool.
    local pool = ofCore and coreName or nil
    if self.Points and self.Points.GetMode and self.db and self.db.points and self:IsOfficer() then
        local mode = (self.Points.SavedMode or self.Points.GetMode)(self.Points, pool)
        if sys == "epgp" and mode ~= "epgp" then self.Points:SetMode("epgp", pool)
        elseif (sys == "dkp" or sys == "dkpbid" or sys == "dkpsealed") and mode == "epgp" then
            self.Points:SetMode("dkp", pool)
        end
    end
    -- A loot system is a ready-made loot rule: choosing one puts its rule in force again, over the
    -- changes an officer had made to the one before (issue #334). A core's own rule went with its
    -- choice (CoreManager:SetLootSystem).
    if not ofCore and self.LootRule and self.db and self.db.settings and self.db.settings.lootRule ~= nil
        and self:IsOfficer() then
        self.LootRule:Set(nil)
    end
    -- The system decides who may award an offered item and whether the master looter's popups open,
    -- on every member's client: an officer's choice is stamped and published, as the officer threshold
    -- is (issue #185; on every client since audit R1).
    if not ofCore and self:IsOfficer() then
        local s = self.db.settings
        s.lootSystemAt = math.max(GetServerTime(), (s.lootSystemAt or 0) + 1)
        self:PublishLootSystem()
    end
    self:OnLootSystemChanged()
    return true
end

-- The loot system in force may be another one: the guild's or a core's changed, or another core is
-- now the raid's (issue #338).
function GuildOS:OnLootSystemChanged()
    -- Loot Master follows the system: "external" silences it entirely (no
    -- roll popups, ML window, council, or /roll capture — and with no awards
    -- the loot history stops growing too). SetEnabled hides any open frames
    -- immediately; the runtime gate keeps new ones from opening.
    if self.LootMaster and self.LootMaster.SetEnabled then
        self.LootMaster:SetEnabled(self.LootMaster:IsModuleEnabled())
    end
    -- Re-surface only the access points the new system needs (no reload).
    if self.UpdateLootSystemUI then self:UpdateLootSystemUI() end
end

-- R1: the stamp of a loot system chosen before stamps existed.
local LOOTSYS_MIGRATED = 1

-- An officer's loot system to the guild (issue #185, every client since audit R1): when it changes,
-- and again on the officers' regular sync, for a client that missed it.
function GuildOS:PublishLootSystem()
    local s = self.db and self.db.settings
    if not (s and self.SyncService and self:IsOfficer()) then return end
    -- R1 migration, once: a system chosen before the stamp existed gets the lowest one, so any real
    -- later choice beats it, and it publishes.
    if not s.lootSystemAt and s.lootSystem ~= nil then s.lootSystemAt = LOOTSYS_MIGRATED end
    if not s.lootSystemAt then return end
    self.SyncService:Publish("guildcfg", "lootsys", { sys = self:GetLootSystem("") }, { rev = s.lootSystemAt })
end

-- The guild's loot system from an officer (SyncService has checked the officer and GUILD): the newest
-- stamp wins, and two in the same second settle on the same one on every client. Every client (audit
-- R1): a raider whose guild runs "external" must not get the master looter's popups.
function GuildOS:OnLootSystemSync(env)
    local data = env and env.data
    local at = env and tonumber(env.rev)
    local sys = type(data) == "table" and data.sys
    if self.Compat.IsSecret(sys) or type(sys) ~= "string" then return end
    sys = GuildOS.LootSystemKey(sys)   -- an officer's client from before sends "tmb" (audit R8, B16)
    if not lootSystemHere(sys) then return end
    if not (at and at > 0 and at < math.huge) then return end
    at = math.min(at, GetServerTime() + RANK_FUTURE_SLACK)
    local s = self.db.settings
    local held = s.lootSystemAt
    if held and (at < held or (at == held and sys >= self:GetLootSystem(""))) then return end
    s.lootSystem, s.lootSystemAt = sys, at
    -- A guild rule older than the system just chosen gives way to it (audit L7): the officer who chose the
    -- system dropped the rule (SetLootSystem), and a client that never heard that, or heard it from an
    -- officer whose client did not send rules, must not keep master-looting by the old one. Its stamp moves
    -- up with it, so the old rule re-sent later is turned away.
    -- R1: a migrated stamp says nothing of when the system was chosen, so it drops no rule.
    if at > LOOTSYS_MIGRATED and s.lootRule ~= nil and (tonumber(s.lootRuleAt) or 0) < at then s.lootRule, s.lootRuleAt = nil, at end
    self:OnLootSystemChanged()   -- Loot Master follows it ("external" silences it), then the UI
end

-- Each loot system exposes only its own UI so players never see screens
-- that don't apply: wishlist -> wishlist access; DKP -> DKP access;
-- plain /roll -> neither. A system whose module is absent (retail, ADR-0026) shows nothing.
function GuildOS:LootSystemShowsWishlist()
    if not self.Wishlist then return false end
    local s = self:GetLootSystem()
    -- A loot council (issue #336) lists its candidates by the wishlist too.
    return s == "wishlist" or s == "council"
end

-- Whether the loot system in force (or `sys`, the one an item was announced under) runs on the points
-- economy: DKP, or EPGP (issue #319). And DKP by bids (issue #334), which spends the same points.
function GuildOS:LootSystemUsesPoints(sys)
    local s = sys or self:GetLootSystem()
    return s == "dkp" or s == "epgp" or s == "dkpbid" or s == "dkpsealed"
end

-- And where the rule in force keeps a queue or a bonus account (Suicide Kings, karma, issue #337): the
-- points window is where each one is looked at.
function GuildOS:LootSystemNeedsPoints()
    if self:LootSystemUsesPoints() then return true end
    local LR = self.LootRule
    return (LR and LR.ShowsAccounts and self.db and self:LootSystemActive() and LR:ShowsAccounts()) and true or false
end

-- Whether the points module was left out of this session by its switch (Settings › Modules, "dkp"), off at login.
function GuildOS:PointsSwitchedOff()
    local startup = self.State and self.State.startup
    return (self.Points == nil and startup and startup.dropped and startup.dropped.dkp) and true or false
end

-- The points' switch shows where the rule in force needs them. Switched off at login the module is gone for the
-- session, and the switch still shows (#650): reading the module here hid the only way to turn it back on.
function GuildOS:LootSystemShowsDKP()
    if not self.Points and not self:PointsSwitchedOff() then return false end
    return self:LootSystemNeedsPoints()
end

----------------------------------------------------------------------
-- Player self-service profile: the roles this character is willing to
-- play. Stored locally, mirrored into our own member row, and broadcast
-- so the Raider Roster + guildmates pick it up with no officer input.
----------------------------------------------------------------------
function GuildOS:GetMyRoles()
    return (self.db and self.db.profile and self.db.profile.prefRoles) or {}
end

function GuildOS:SetMyRoles(roles)
    self.db.profile = self.db.profile or {}
    self.db.profile.prefRoles = roles or {}
    local key = self:GetPlayerKey(GuildOS.Compat.PlayerName(), GetRealmName())
    self.db.members = self.db.members or {}
    self.db.members[key] = self.db.members[key] or {}
    self.db.members[key].prefRoles = self.db.profile.prefRoles
    if self.CommSystem and self.CommSystem.BroadcastMyData then
        self.CommSystem:BroadcastMyData(true)
    end
    if self.RaiderRoster then self.RaiderRoster:Refresh() end
end

