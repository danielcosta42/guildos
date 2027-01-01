----------------------------------------------------------------------
-- Guild OS - Compatibility Layer
-- All WoW version-sensitive API calls go through here (Rule 4).
-- Never scatter C_* guards across feature modules.
----------------------------------------------------------------------

if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
GuildOS.Compat = {}
local Compat = GuildOS.Compat

----------------------------------------------------------------------
-- Which client this is and what it can do (ADR-0014, ADR-0026). Read once, before
-- any module file loads, so a file can decide whether its content exists here.
-- WoW: Forever has no WOW_PROJECT_ID of its own yet: TBC Anniversary and retail
-- are each recognised by a project id and an interface together, and every other
-- client, an unknown one included, is WoW: Forever. Forever runs the mainline UI
-- and may answer the mainline id, but its interface is 16001 or 16002 (1.60.1, 1.60.2).
----------------------------------------------------------------------
local version, build, buildDate, interface = GetBuildInfo()
interface = tonumber(interface) or 0
local TBC_PROJECT = WOW_PROJECT_BURNING_CRUSADE_CLASSIC  -- nil on a client without the constant
local isAnniversary = TBC_PROJECT ~= nil and WOW_PROJECT_ID == TBC_PROJECT
    and interface >= 20500 and interface < 30000
local isRetail = WOW_PROJECT_MAINLINE ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE
    and interface >= 100000
-- The classes a character can be. Retail adds the four Classic never had, after the nine.
local CLASSIC_CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local RETAIL_CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID",
    "DEATHKNIGHT", "DEMONHUNTER", "MONK", "EVOKER" }
GuildOS.Client = {
    version = version,
    build = build,
    date = buildDate,
    interface = interface,
    projectId = WOW_PROJECT_ID,  -- diagnostics only; never branch on it
    isAnniversary = isAnniversary,
    isRetail = isRetail,
    -- What the companion payload says; nothing else branches on it.
    game = isAnniversary and "ANNIVERSARY" or isRetail and "RETAIL" or "FOREVER",
    -- The game's level cap: TBC's 70, WoW: Forever's 60 (issue #53), Midnight's 90. The Forever
    -- beta caps lower for a while; the game is 60, and that is what "the top" means to a guild.
    maxLevel = isAnniversary and 70 or isRetail and 90 or 60,
    -- The raid sizes an event can have, and the one it starts at: TBC's 10 and 25, with 40 for
    -- the old raids; WoW: Forever's 10 and 20 a tier, with Onyxia at 40; retail's flex 10 to 30
    -- with mythic at 20. The default is each game's main raid (issues #89, #92, #165).
    raidSizes = isAnniversary and { 10, 25, 40 } or isRetail and { 10, 20, 30 } or { 10, 20, 40 },
    defaultRaidSize = isAnniversary and 25 or 20,
    classes = isRetail and RETAIL_CLASSES or CLASSIC_CLASSES,
    -- Where a missing enchant is a real problem: TBC's nine slots (Forever's too), Midnight's
    -- head, shoulder, chest, legs (spellthread, armor kit), feet, both rings and both weapons;
    -- cloak and wrist enchants are gone. An off hand counts only as a weapon (issue #177).
    enchantSlots = isRetail and { 1, 3, 5, 7, 8, 11, 12, 16, 17 } or { 1, 3, 5, 7, 8, 9, 10, 15, 16 },
    has = {
        secrets = issecretvalue ~= nil,
        chatLockdown = (C_ChatInfo and C_ChatInfo.InChatMessagingLockdown) ~= nil,
        tradeSkillUI = C_TradeSkillUI ~= nil,
        tooltipData = TooltipDataProcessor ~= nil,
        guildSetNote = (C_GuildInfo and C_GuildInfo.SetNote) ~= nil,
        -- Never on Anniversary or retail, where UnitFullName's second slot is the realm (issue #26).
        surnames = not isAnniversary and not isRetail
            and (C_PlayerInfo and C_PlayerInfo.ShouldDisplaySurname) ~= nil,
    },
}

-- Secret Values (WoW: Forever runs the retail system): a chat payload in messaging lockdown, or a
-- unit whose identity is restricted, arrives as a value addon code may pass along but not read.
-- Matching, comparing, concatenating or indexing with one raises, so a reader asks first.
-- True when any argument is secret; always false on a client without the system.
function Compat.IsSecret(...)
    if not issecretvalue then return false end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end
    return false
end

-- A group unit's name, realm and class file, or nothing when the client keeps who it is secret.
-- The token itself can be secret (a restricted unit's tooltip), and UnitClass refuses one in
-- addon code rather than answer secret, so it is asked first (issue #116).
function Compat.UnitIdentity(unit)
    if Compat.IsSecret(unit) then return end
    local name, realm = UnitName(unit)
    local _, classFile = UnitClass(unit)
    if Compat.IsSecret(name, realm, classFile) then return end
    return name, realm, classFile
end

-- A group unit's whole name, realm and class file, as the guild roster keys the name. WoW: Forever's
-- names carry a surname, and nobody has seen whether UnitName("raidN") gives it joined ("Ana Lima") or
-- apart in the realm's slot ("Ana", "Lima") as UnitName("player") does (issue #26, docs/forever).
-- Either way the answer here is "Ana Lima" and no realm, the way Compat.GroupUnits and CompanionImport's
-- unitKey join it. Every other client: UnitIdentity unchanged. Nothing when the identity is secret.
function Compat.UnitWholeName(unit)
    local name, second, classFile = Compat.UnitIdentity(unit)
    if type(name) ~= "string" or name == "" then return nil end
    if type(second) ~= "string" or second == "" then second = nil end
    if GuildOS.Client.has.surnames then
        if second and not name:find(" ", 1, true) then name = name .. " " .. second end
        return name, nil, classFile
    end
    return name, second, classFile
end

-- Whether a boss fight is going on. The global is a deprecation fallback on all three clients, kept by a
-- CVar and bound for removal; the addon asks the namespace first and takes no for an answer without either.
function Compat.IsEncounterInProgress()
    local ask = C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress or IsEncounterInProgress
    return ask ~= nil and ask() == true
end

-- The region this client plays in, as guildos.me writes it, from GetCurrentRegion(): 1 the Americas
-- ("us"), 2 Korea, 3 Europe, 4 Taiwan. Nil for any other answer (China, a test client), which the site
-- has no world for, with the number the client gave (issue #182).
local REGIONS = { [1] = "us", [2] = "kr", [3] = "eu", [4] = "tw" }
function Compat.Region()
    local id = GetCurrentRegion and GetCurrentRegion()
    if Compat.IsSecret(id) then return nil end
    return REGIONS[id], id
end

-- The realms a character here can be invited from: its own and the ones connected to it (retail's
-- GetAutoCompleteRealms; Forever has no realms and answers nothing). A guild on any other realm
-- cannot invite this character, so the guild finder leaves it out (specs/071). Names as the client
-- writes them, never nil.
function Compat.ConnectedRealms()
    local out = {}
    local own = GetRealmName and GetRealmName()
    if type(own) == "string" and own ~= "" and not Compat.IsSecret(own) then out[1] = own end
    local linked = GetAutoCompleteRealms and GetAutoCompleteRealms()
    if type(linked) == "table" then
        for _, name in ipairs(linked) do
            if type(name) == "string" and name ~= "" and not Compat.IsSecret(name) then out[#out + 1] = name end
        end
    end
    return out
end

-- The guild's tabard as the game draws it (issue #213; read in game on retail 2026-10-29, Forever's API is
-- the same): GetGuildLogoInfo's three colours as bytes and the emblem's style, and GetGuildTabardFiles'
-- six files, whose last two are the border (its style is only in them). Nil with no guild, no tabard,
-- no such call or anything secret: the site turns this into its own code (specs/060).
function Compat.GuildTabard()
    if not (GetGuildLogoInfo and GetGuildTabardFiles) then return nil end
    local logo = { GetGuildLogoInfo() }
    local files = { GetGuildTabardFiles() }
    if #logo < 11 or #files < 6 then return nil end
    for i = 1, 11 do
        if i ~= 10 and (Compat.IsSecret(logo[i]) or type(logo[i]) ~= "number") then return nil end
    end
    for i = 1, 6 do
        if Compat.IsSecret(files[i]) or type(files[i]) ~= "number" or files[i] <= 0 then return nil end
    end
    local byte = function(v) return math.max(0, math.min(255, math.floor(v + 0.5))) end
    return {
        emblemStyle = logo[11],
        background = { byte(logo[1]), byte(logo[2]), byte(logo[3]) },
        border = { byte(logo[4]), byte(logo[5]), byte(logo[6]) },
        emblem = { byte(logo[7]), byte(logo[8]), byte(logo[9]) },
        files = { files[1], files[2], files[3], files[4], files[5], files[6] },
    }
end

-- The client's own count of the seconds to its region's weekly reset; nil where the client has no
-- such call. Only RaidTracker's self-test reads it, against the reset table (guildos-web#199).
function Compat.SecondsUntilWeeklyReset()
    local left = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset and C_DateAndTime.GetSecondsUntilWeeklyReset()
    if Compat.IsSecret(left) then return nil end
    return tonumber(left)
end

-- My own name the way the guild roster and every addon-message sender write it. WoW: Forever
-- 1.60.1.70009 cut UnitName("player") to the first name ("Chehul") while the roster says
-- "Chehul Druida"; there UnitFullName("player") returns the first name and the surname apart,
-- where every other client returns the realm in that slot (issue #26).
function Compat.PlayerName()
    if GuildOS.Client.has.surnames then
        local first, surname = UnitFullName("player")
        if not Compat.IsSecret(first, surname) and first and surname and surname ~= "" then
            return first .. " " .. surname
        end
    end
    return (UnitName("player"))
end

-- Whether a group unit is me, by identity rather than by name: on WoW: Forever the name shapes
-- disagree (UnitName gives the first name, the roster and chat the whole name; issue #26).
-- A comparison the client keeps secret counts as not me.
function Compat.IsPlayer(unit)
    local same = UnitIsUnit(unit, "player")
    if Compat.IsSecret(same) then return false end
    return same and true or false
end

-- Register the addon message prefix (C_ChatInfo, else the legacy global)
function Compat.RegisterAddonPrefix(prefix)
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        return C_ChatInfo.RegisterAddonMessagePrefix(prefix)
    end
    if RegisterAddonMessagePrefix then return RegisterAddonMessagePrefix(prefix) end
end

-- Why the game refused a prefix, from RegisterAddonPrefix's answer, or nil when it took it (#664). Retail and WoW:
-- Forever answer Enum.RegisterAddonMessagePrefixResult (0 Success, 1 DuplicatePrefix: already ours, 2 InvalidPrefix,
-- 3 MaxPrefixes: every addon together registered the most a client takes); older clients a boolean. A refused
-- prefix receives nothing: every guildmate's data is lost on this client, silently.
function Compat.PrefixRefusal(result)
    if result == nil or result == true then return nil end
    if result == false then return "refused" end
    local E = (Enum and Enum.RegisterAddonMessagePrefixResult) or {}
    if result == (E.Success or 0) or result == (E.DuplicatePrefix or 1) then return nil end
    if result == (E.MaxPrefixes or 3) then return "max" end
    if result == (E.InvalidPrefix or 2) then return "invalid" end
    return tostring(result)
end

-- Whether this client receives `prefix`: true, false, or nil when the client cannot say.
function Compat.PrefixRegistered(prefix)
    local f = C_ChatInfo and C_ChatInfo.IsAddonMessagePrefixRegistered
    if not f then return nil end
    local ok, on = pcall(f, prefix)
    if not ok or Compat.IsSecret(on) then return nil end
    return on and true or false
end

-- Whether another addon is loaded, by its folder name (C_AddOns on retail, WoW: Forever and the 2.5.5 client;
-- the old global elsewhere). False when the client cannot say.
function Compat.IsAddOnLoaded(name)
    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
    if type(name) ~= "string" or type(fn) ~= "function" then return false end
    local ok, loaded = pcall(fn, name)
    if not ok or Compat.IsSecret(loaded) then return false end
    return loaded and true or false
end

-- Guild OS's own memory in KB, as the client counts it (/gos debug mem): UpdateAddOnMemoryUsage then
-- GetAddOnMemoryUsage, in C_AddOns where the client keeps them (retail, WoW: Forever, the 2.5.5 client), the old
-- globals elsewhere. nil when the client cannot say.
function Compat.AddonMemoryKB(name)
    local update = (C_AddOns and C_AddOns.UpdateAddOnMemoryUsage) or _G.UpdateAddOnMemoryUsage
    local get = (C_AddOns and C_AddOns.GetAddOnMemoryUsage) or _G.GetAddOnMemoryUsage
    if type(get) ~= "function" then return nil end
    if type(update) == "function" then pcall(update) end
    local ok, kb = pcall(get, name or GuildOS.ADDON_NAME or "GuildOS")
    if not ok or Compat.IsSecret(kb) or type(kb) ~= "number" then return nil end
    return kb
end

-- Request a guild roster update
function Compat.GuildRoster()
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    elseif GuildRoster then
        GuildRoster()
    end
end

-- Check if a quest has been flagged as completed
function Compat.IsQuestComplete(questId)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        return C_QuestLog.IsQuestFlaggedCompleted(questId)
    end
    if IsQuestFlaggedCompleted then
        return IsQuestFlaggedCompleted(questId)
    end
    return false
end

-- A quest's title by its id, where the client can name it (nil for one it has not seen).
function Compat.QuestTitle(questId)
    if not (C_QuestLog and C_QuestLog.GetTitleForQuestID) then return nil end
    local ok, title = pcall(C_QuestLog.GetTitleForQuestID, questId)
    if not ok or Compat.IsSecret(title) or type(title) ~= "string" or title == "" then return nil end
    return title
end

----------------------------------------------------------------------
-- The player's quest log (the guild LFG's "My quests", issue #450). Modern clients read C_QuestLog:
-- GetNumQuestLogEntries, GetInfo, GetQuestTagInfo and GetSuggestedGroupSize; the Classic-era client the
-- globals GetNumQuestLogEntries, GetQuestLogTitle (title, level, suggestedGroup, isHeader, isCollapsed,
-- isComplete, frequency, questID) and GetQuestTagInfo(questID) (tagID, tagName). A header is the zone of
-- the quests under it. Anything secret (Forever's Secret Values) or of the wrong type is left out.
----------------------------------------------------------------------
local QUEST_LOG_MAX = 120        -- log lines read at most: a full log and its headers is about 60
-- The game's quest tags that are content for a group: Group, Raid, Dungeon, Heroic, Raid (10), Raid (25).
local GROUP_QUEST_TAGS = { [1] = true, [62] = true, [81] = true, [85] = true, [88] = true, [89] = true }

local function questTag(id)
    local Q = C_QuestLog
    if Q and Q.GetQuestTagInfo then
        local ok, info = pcall(Q.GetQuestTagInfo, id)
        if not ok or Compat.IsSecret(info) or type(info) ~= "table" then return nil end
        local tagID, tagName, elite = info.tagID, info.tagName, info.isElite
        if Compat.IsSecret(tagID, tagName, elite) then return nil end
        return type(tagID) == "number" and tagID or nil, type(tagName) == "string" and tagName or nil, elite == true
    end
    if GetQuestTagInfo then
        local ok, tagID, tagName = pcall(GetQuestTagInfo, id)
        if not ok or Compat.IsSecret(tagID, tagName) then return nil end
        return type(tagID) == "number" and tagID or nil, type(tagName) == "string" and tagName or nil, false
    end
    return nil
end

local function suggestedSize(id, given)
    local Q = C_QuestLog
    if Q and Q.GetSuggestedGroupSize then
        local ok, n = pcall(Q.GetSuggestedGroupSize, id)
        -- The larger of the two: either can answer 0 where the other knows.
        if ok and not Compat.IsSecret(n) and type(n) == "number" and (type(given) ~= "number" or n > given) then given = n end
    end
    if type(given) ~= "number" or given ~= given or given < 0 then return 0 end
    return math.min(40, math.floor(given))
end

-- One quest into `out[n]`, its table kept from the last read: a read makes no table it had before.
local function fillQuest(out, n, id, title, level, zone, size)
    local q = out[n]
    if not q then
        q = {}
        out[n] = q
    end
    local tagID, tagName, elite = questTag(id)
    q.id, q.title, q.zone, q.order = id, title, zone, n
    q.level = (type(level) == "number" and level > 0) and level or nil
    q.size = suggestedSize(id, size)
    q.tagID, q.tag, q.elite = tagID, tagName, elite or false
    q.group = q.size > 1 or q.elite or (tagID ~= nil and GROUP_QUEST_TAGS[tagID] == true)
end

local function okQuest(id, title)
    return type(id) == "number" and id > 0 and id == math.floor(id) and type(title) == "string" and title ~= ""
end

--- The quests in the player's log, into `out` (an array refilled in place; entries past the count are
--- cleared). Each is { id, title, level, zone, size (suggested players, 0 for none), tagID, tag (the
--- client's own name for it), elite, group (a size over one, elite, or a group tag), order }.
--- Returns `out` and the count.
function Compat.QuestLog(out)
    out = out or {}
    local n, zone = 0, nil
    local Q = C_QuestLog
    if Q and Q.GetNumQuestLogEntries and Q.GetInfo then
        local ok, total = pcall(Q.GetNumQuestLogEntries)
        if not ok or Compat.IsSecret(total) or type(total) ~= "number" then total = 0 end
        for i = 1, math.min(total, QUEST_LOG_MAX) do
            local okI, info = pcall(Q.GetInfo, i)
            if okI and not Compat.IsSecret(info) and type(info) == "table" then
                local title, id, header, hidden = info.title, info.questID, info.isHeader, info.isHidden
                local level, size = info.level, info.suggestedGroup
                if not Compat.IsSecret(title, id, header, hidden, level, size) then
                    if header then
                        zone = type(title) == "string" and title or nil
                    elseif not hidden and okQuest(id, title) then
                        n = n + 1
                        fillQuest(out, n, id, title, level, zone, size)
                    end
                end
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        local ok, total = pcall(GetNumQuestLogEntries)
        if not ok or Compat.IsSecret(total) or type(total) ~= "number" then total = 0 end
        for i = 1, math.min(total, QUEST_LOG_MAX) do
            local okI, title, level, size, header, _, _, _, id = pcall(GetQuestLogTitle, i)
            if okI and not Compat.IsSecret(title, level, size, header, id) then
                if header then
                    zone = type(title) == "string" and title or nil
                elseif okQuest(id, title) then
                    n = n + 1
                    fillQuest(out, n, id, title, level, zone, size)
                end
            end
        end
    end
    for i = n + 1, #out do out[i] = nil end
    return out, n
end

-- Schedule a one-shot callback after `delay` seconds
-- Whether this client has the game's timer (Compat.After does nothing without it).
function Compat.HasTimer()
    return C_Timer ~= nil and C_Timer.After ~= nil
end

-- (While /gos debug mem who measures, the callback is measured under the file that started it: Core/MemWho.lua.)
function Compat.After(delay, fn)
    if C_Timer and C_Timer.After then
        local W = GuildOS.MemWho
        if W and W.active then fn = W:WrapTimer(fn) end
        -- /gos debug spikes: named by the file that started it, only while the recorder is on.
        local S = GuildOS.Spikes
        if S and S.active and type(fn) == "function" then
            fn = S.Timed("timer " .. S:Caller(2), fn)
        end
        C_Timer.After(delay, fn)
    end
end

-- ChatThrottleLib's frame, whichever addon's copy runs it (/gos debug mem who measures its scripts), or nil.
function Compat.ChatThrottleFrame()
    local ctl = rawget(_G, "ChatThrottleLib")
    return type(ctl) == "table" and ctl.Frame or nil
end

-- Create a repeating ticker (returns a ticker object with :Cancel()). Named once by the file that starts it, for
-- /gos debug mem who; outside a measurement the wrapper only tests a flag.
function Compat.NewTicker(interval, fn, iterations)
    if C_Timer and C_Timer.NewTicker then
        local W = GuildOS.MemWho
        if W then fn = W:WrapTicker(fn) end
        local S = GuildOS.Spikes
        if S and S.active and type(fn) == "function" then
            fn = S.Timed("ticker " .. S:Caller(2), fn)
        end
        return C_Timer.NewTicker(interval, fn, iterations)
    end
    return nil
end

--- The game's own meter of an addon's CPU (C_AddOnProfiler, retail 11.0.2 on), in ms a frame:
--- { recent, session, peak, all } (`all` is every addon together), or nil where the client has none
--- or answers with nothing (issue #324). Each value may be nil on its own.
function Compat.AddOnCPU(addon)
    local P = C_AddOnProfiler
    local M = Enum and Enum.AddOnProfilerMetric
    if type(P) ~= "table" or type(M) ~= "table" or type(P.GetAddOnMetric) ~= "function" then return nil end
    -- A metric this client lacks reaches the API as nil, which raises: pcall makes that a nil too.
    -- The value read and tested inside the pcall (2.9.5): a secret value raises at tonumber or at a compare, and
    -- that too is a nil.
    local function read(fn, ...)
        if type(fn) ~= "function" then return nil end
        local ok, v = pcall(function(...)
            local n = tonumber((fn(...)))
            if n and n >= 0 and n < math.huge then return n end
            return nil
        end, ...)
        return ok and v or nil
    end
    local out = {
        recent  = read(P.GetAddOnMetric, addon, M.RecentAverageTime),
        session = read(P.GetAddOnMetric, addon, M.SessionAverageTime),
        peak    = read(P.GetAddOnMetric, addon, M.PeakTime),
        all     = read(P.GetOverallMetric, M.RecentAverageTime),
    }
    if not (out.recent or out.session) then return nil end
    return out
end

-- One of that meter's metrics by its enum name ("LastTime", the last frame's ms; "CountTimeOver50Ms", how many frames
-- took longer), or nil. No table and no closure: Settings > Performance reads LastTime every frame while it is open.
local function addonMetric(addon, metric)
    local v = tonumber((C_AddOnProfiler.GetAddOnMetric(addon, Enum.AddOnProfilerMetric[metric])))
    if v and v >= 0 and v < math.huge then return v end
    return nil
end
function Compat.AddOnMetric(addon, metric)
    local ok, v = pcall(addonMetric, addon, metric)
    if ok then return v end
    return nil
end

-- Every /who the client sends, through here or not (#467: the player's own, the Who list's, another addon's): a
-- count and the last one's time. The recruit sweep reads them: its gap runs from any /who, and another /who while
-- its own is out makes the answer ambiguous.
local whoSeq, whoLastAt = 0, nil
local function onAnyWho()
    whoSeq = whoSeq + 1
    whoLastAt = GetTime and GetTime() or 0
end
local whoHookDone
local function hookWho()
    if whoHookDone or not hooksecurefunc then return end
    whoHookDone = true
    if C_FriendList and C_FriendList.SendWho then
        pcall(hooksecurefunc, C_FriendList, "SendWho", onAnyWho)
    elseif SendWho then
        pcall(hooksecurefunc, "SendWho", onAnyWho)
    end
end
hookWho()

-- Send a /who query (C_FriendList on BCC/modern; legacy global fallback)
function Compat.SendWho(filter)
    hookWho()
    local before = whoSeq
    if C_FriendList and C_FriendList.SendWho then
        C_FriendList.SendWho(filter)
    elseif SendWho then
        SendWho(filter)
    end
    if whoSeq == before then onAnyWho() end   -- a client the hook could not reach: counted here
end

-- The /who count now, and when the last /who went (nil: none yet).
function Compat.WhoSeq() return whoSeq, whoLastAt end

-- Seconds until a new /who keeps the server's gap from the last one, any caller's (#476); 0 once it may go.
Compat.WHO_GAP = 6
function Compat.WhoWait(gap)
    if not whoLastAt then return 0 end
    local left = whoLastAt + (gap or Compat.WHO_GAP) - (GetTime and GetTime() or 0)
    return left > 0 and left or 0
end

-- Route /who results to the API (true) or the Social frame (false). The function is
-- C_FriendList.SetWhoToUi, lower-case i, on every client: the old spelling found nothing on
-- either client, so a /who started here never reached WHO_LIST_UPDATE (issue #71). The other
-- two stay as a fallback. Blizzard's own Who list turns the flag on while it is open; giving it
-- back (false) while that list is up would stop the list refreshing, so then it stays on.
-- The game's frames that answer a /who themselves: the Social frame's Who list, and WoW: Forever's LFG window with
-- its own Who list, which opened over the screen at every /who Guild OS sent (the recruitment's checks, the scanner;
-- Discord, thanks Justice). WoW: Forever only. While an addon's /who is out, the ones not already open stop listening
-- for its answer (as LibWho does). One that opens anyway is closed only when it opened in the same frame as our /who's
-- answer (WHO_LIST_UPDATE): a window the player opened meanwhile, by a click or a key, is never closed.
Compat.WHO_FRAMES = { "FriendsFrame", "WhoFrame", "LFGParentFrame", "LFGWhoListFrame", "LFGBrowseFrame", "LFGListingFrame" }
local quietWho        -- { [name] = { unregistered } } while an addon's /who is out
local quietEndedAt    -- GetTime() when the last one ended: its answer may still be dispatched in that frame
local whoAnswerAt     -- GetTime() of the last WHO_LIST_UPDATE heard while ours was out
local shownAt = {}    -- [name] = GetTime() a watched frame opened while ours was out
local whoHooked, watcher = {}, nil

local function whoForever()
    return not (GuildOS.Client and (GuildOS.Client.isAnniversary or GuildOS.Client.isRetail))
end

local function ourWindow(now)
    return quietWho ~= nil or quietEndedAt == now
end

local function closeWhoFrame(name)
    local f = _G[name]
    if type(f) ~= "table" or not (f.IsShown and f:IsShown()) or (InCombatLockdown and InCombatLockdown()) then return end
    if HideUIPanel and (name == "FriendsFrame" or name == "LFGParentFrame") then HideUIPanel(f) else f:Hide() end
end

-- Our /who's answer: whatever opened in this same frame opened from it, and closes.
local function onWhoAnswer()
    local now = GetTime and GetTime() or 0
    if not ourWindow(now) then return end
    whoAnswerAt = now
    for name, at in pairs(shownAt) do
        if at == now then closeWhoFrame(name) end
        shownAt[name] = nil
    end
end
Compat._OnWhoAnswer = onWhoAnswer

local function hookShow(name, f)
    if whoHooked[name] or not f.HookScript then return end
    whoHooked[name] = true
    f:HookScript("OnShow", function()
        local now = GetTime and GetTime() or 0
        if not ourWindow(now) then return end
        if whoAnswerAt == now then closeWhoFrame(name) else shownAt[name] = now end
    end)
end

local function quietWhoBegin()
    if quietWho or not whoForever() then return end
    quietWho = {}
    if not watcher and CreateFrame then
        watcher = CreateFrame("Frame")
        watcher:SetScript("OnEvent", onWhoAnswer)
        watcher:RegisterEvent("WHO_LIST_UPDATE")
    end
    for _, name in ipairs(Compat.WHO_FRAMES) do
        local f = _G[name]
        if type(f) == "table" and f.IsShown then
            local rec = {}
            if not f:IsShown() then
                hookShow(name, f)
                if f.IsEventRegistered and f:IsEventRegistered("WHO_LIST_UPDATE") then
                    f:UnregisterEvent("WHO_LIST_UPDATE")
                    rec.unregistered = true
                end
            end
            quietWho[name] = rec
        end
    end
end

local function quietWhoEnd()
    if not quietWho then return end
    local was = quietWho
    quietWho = nil
    quietEndedAt = GetTime and GetTime() or 0
    for name, rec in pairs(was) do
        local f = _G[name]
        if type(f) == "table" and rec.unregistered and f.RegisterEvent then f:RegisterEvent("WHO_LIST_UPDATE") end
    end
end
Compat._QuietWhoActive = function() return quietWho ~= nil end

function Compat.SetWhoToUI(toApi)
    if toApi then quietWhoBegin() else quietWhoEnd() end
    if not toApi and ((WhoFrame and WhoFrame:IsVisible()) or (LFGWhoListFrame and LFGWhoListFrame:IsVisible())) then
        toApi = true
    end
    if C_FriendList and C_FriendList.SetWhoToUi then
        C_FriendList.SetWhoToUi(toApi and true or false)
    elseif C_FriendList and C_FriendList.SetWhoToUI then
        C_FriendList.SetWhoToUI(toApi and true or false)
    elseif SetWhoToUI then
        SetWhoToUI(toApi and 1 or 0)
    end
end

-- The /who filter for one exact character, built the way each client's own UI builds it
-- (ItemRefHandlers.lua): WHO_TAG_EXACT ("x-") plus the name, and on WoW: Forever the name with
-- its surname separator swapped for the link one, which a name with a surname needs. A client
-- with neither gets the n-"Name" filter (issue #71).
function Compat.WhoExact(name)
    if WHO_TAG_EXACT and C_NameUtil and C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator then
        return WHO_TAG_EXACT .. C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator(name)
    elseif WHO_TAG_EXACT then
        return WHO_TAG_EXACT .. name
    end
    return 'n-"' .. name .. '"'
end

-- How many a /who answered and how many matched (#467): GetNumWhoResults gives both, and the second is more than
-- the first when the server cut the list short (about 50). A client that gives one answers it twice.
function Compat.NumWhoResults()
    local fn = (C_FriendList and C_FriendList.GetNumWhoResults) or _G.GetNumWhoResults
    if type(fn) ~= "function" then return 0, 0 end
    local n, total = fn()
    n = tonumber(n) or 0
    return n, tonumber(total) or n
end

-- The player's faction, "Alliance" or "Horde" (nil before the game knows it).
function Compat.PlayerFaction()
    return UnitFactionGroup and UnitFactionGroup("player") or nil
end

-- The classes a /who slice may ask for on this client and faction (#467): every class on TBC Anniversary and
-- retail; on WoW: Forever, the 1.x rule, no Alliance shaman and no Horde paladin.
function Compat.WhoClasses(faction)
    local c = GuildOS.Client
    faction = faction or Compat.PlayerFaction()
    local out = {}
    for _, cls in ipairs(c.classes or {}) do
        local skip = not (c.isAnniversary or c.isRetail)
            and ((faction == "Alliance" and cls == "SHAMAN") or (faction == "Horde" and cls == "PALADIN"))
        if not skip then out[#out + 1] = cls end
    end
    return out
end

-- The races a faction has on each client (#467), by race id, with the English name for a client that cannot name
-- one. Classic's eight on WoW: Forever; TBC adds the Draenei and the Blood Elves; retail the allied races,
-- the Pandaren, the Dracthyr and the Earthen on both sides.
local WHO_RACES = {
    classic = {
        Alliance = { { 1, "Human" }, { 3, "Dwarf" }, { 4, "Night Elf" }, { 7, "Gnome" } },
        Horde    = { { 2, "Orc" }, { 5, "Undead" }, { 6, "Tauren" }, { 8, "Troll" } },
    },
    tbc = {
        Alliance = { { 1, "Human" }, { 3, "Dwarf" }, { 4, "Night Elf" }, { 7, "Gnome" }, { 11, "Draenei" } },
        Horde    = { { 2, "Orc" }, { 5, "Undead" }, { 6, "Tauren" }, { 8, "Troll" }, { 10, "Blood Elf" } },
    },
    retail = {
        Alliance = { { 1, "Human" }, { 3, "Dwarf" }, { 4, "Night Elf" }, { 7, "Gnome" }, { 11, "Draenei" },
                     { 22, "Worgen" }, { 25, "Pandaren" }, { 29, "Void Elf" }, { 30, "Lightforged Draenei" },
                     { 32, "Kul Tiran" }, { 34, "Dark Iron Dwarf" }, { 37, "Mechagnome" }, { 52, "Dracthyr" },
                     { 85, "Earthen" } },
        Horde    = { { 2, "Orc" }, { 5, "Undead" }, { 6, "Tauren" }, { 8, "Troll" }, { 9, "Goblin" },
                     { 10, "Blood Elf" }, { 26, "Pandaren" }, { 27, "Nightborne" }, { 28, "Highmountain Tauren" },
                     { 31, "Zandalari Troll" }, { 35, "Vulpera" }, { 36, "Mag'har Orc" }, { 70, "Dracthyr" },
                     { 84, "Earthen" } },
    },
}
Compat.WHO_RACES = WHO_RACES

-- The race names a /who slice may ask for, in this client's language, for this faction; both factions' for a faction
-- not known yet. The names come from C_CreatureInfo.GetRaceInfo; without it only an English client gets the table's
-- English names, and another gets none (a /who for an English race name finds nobody there).
function Compat.WhoRaces(faction)
    local c = GuildOS.Client
    local set = WHO_RACES[c.isRetail and "retail" or c.isAnniversary and "tbc" or "classic"]
    faction = faction or Compat.PlayerFaction()
    local lists = set[faction] and { set[faction] } or { set.Alliance, set.Horde }
    local out, seen = {}, {}
    local info = _G.C_CreatureInfo and _G.C_CreatureInfo.GetRaceInfo
    local loc = GetLocale and GetLocale() or "enUS"
    local english = loc == "enUS" or loc == "enGB"
    for _, list in ipairs(lists) do
        for _, r in ipairs(list) do
            local name
            if type(info) == "function" then
                local ok, ri = pcall(info, r[1])
                name = ok and type(ri) == "table" and type(ri.raceName) == "string" and ri.raceName ~= "" and ri.raceName or nil
            end
            if not name and type(info) ~= "function" and english then name = r[2] end
            if name and not seen[name] then seen[name] = true; out[#out + 1] = name end
        end
    end
    return out
end

-- The /who filter for one slice of the recruit scan (#467): "lmin-lmax", then c-"Class" (the client's own class
-- name), r-"Race" and z-"Zone" when the slice has them. A quote in a name would end the filter's, so it goes.
function Compat.WhoFilter(slice)
    slice = slice or {}
    local cap = GuildOS.Client.maxLevel
    local lo = math.max(1, math.floor(tonumber(slice.lmin) or 1))
    local hi = math.min(cap, math.floor(tonumber(slice.lmax) or cap))
    local q = string.format("%d-%d", lo, math.max(lo, hi))
    local function quoted(tag, v)
        v = tostring(v):gsub('"', "")
        if v == "" then return "" end
        return " " .. tag .. '-"' .. v .. '"'
    end
    if slice.class then
        local names = LOCALIZED_CLASS_NAMES_MALE
        q = q .. quoted("c", (type(names) == "table" and names[slice.class]) or slice.class)
    end
    if slice.race then q = q .. quoted("r", slice.race) end
    if slice.zone then q = q .. quoted("z", slice.zone) end
    return q
end

-- Best map ID for a unit (C_Map on BCC/modern). Returns nil when the API is
-- unavailable or the unit has no map (e.g. mid-loading-screen).
-- A secret answer (WoW: Forever's restricted units) reads as no map (issue #449, the guild map).
function Compat.GetBestMapForUnit(unit)
    if Compat.IsSecret(unit) then return nil end
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, map = pcall(C_Map.GetBestMapForUnit, unit)
        if not ok or Compat.IsSecret(map) then return nil end
        return tonumber(map)
    end
    return nil
end

-- Normalized position of a unit on `mapID` as x,y in 0..1. Returns nil inside
-- instances (C_Map returns no position there) or when the API is unavailable.
-- Handles both the Vector2DMixin return (has :GetXY()) and an older plain
-- {x=,y=} table, so a missing API degrades to zone-only rather than erroring.
-- A secret position, or one the client refuses (a restricted unit raises), is no position.
function Compat.GetPlayerMapPosition(mapID, unit)
    if Compat.IsSecret(unit) then return nil end
    if mapID and C_Map and C_Map.GetPlayerMapPosition then
        local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, unit)
        if not ok or not pos or Compat.IsSecret(pos) then return nil end
        local x, y
        if pos.GetXY then x, y = pos:GetXY() elseif pos.x then x, y = pos.x, pos.y end
        if Compat.IsSecret(x, y) then return nil end
        x, y = tonumber(x), tonumber(y)
        -- (0, 0) is the client's "no position here" on some maps.
        if not x or not y or (x == 0 and y == 0) then return nil end
        return x, y
    end
    return nil
end

-- Localized display name for a mapID (C_Map.GetMapInfo). Returns nil when the
-- API or the map is unknown, so callers substitute their own fallback.
function Compat.GetMapName(mapID)
    if mapID and C_Map and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(mapID)
        if info then return info.name end
    end
    return nil
end

----------------------------------------------------------------------
-- The guild map's reads (issue #449, specs/salao/mapa.md): a map's place in the tree, a map point in world
-- yards and back, a map's rectangle on another, the player's facing and the minimap's zoom. Every one answers
-- nil where the client lacks it, refuses it or keeps it secret, and the map degrades instead of erroring.
----------------------------------------------------------------------

-- { name, mapType, parent } of a map (mapType: 0 cosmic, 1 world, 2 continent, 3 zone, 4 dungeon, 5 micro,
-- 6 orphan), or nil.
function Compat.MapInfo(mapID)
    mapID = tonumber(mapID)
    if not mapID or not (C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    if not ok or type(info) ~= "table" or Compat.IsSecret(info.name, info.mapType, info.parentMapID) then return nil end
    return { name = info.name, mapType = tonumber(info.mapType), parent = tonumber(info.parentMapID) }
end

local function vec(x, y)
    if CreateVector2D then return CreateVector2D(x, y) end
    return { x = x, y = y, GetXY = function(v) return v.x, v.y end }
end

-- A point of a map (0..1) in world yards: continent (instance) id, worldX (north) and worldY (west); nil without
-- C_Map.GetWorldPosFromMapPos or where the map has no place in the world.
function Compat.MapToWorld(mapID, x, y)
    if not (mapID and x and y and C_Map and C_Map.GetWorldPosFromMapPos) then return nil end
    local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, vec(x, y))
    if not ok or not cont or not pos or Compat.IsSecret(cont, pos) then return nil end
    local wx, wy
    if pos.GetXY then wx, wy = pos:GetXY() else wx, wy = pos.x, pos.y end
    if Compat.IsSecret(wx, wy) or not tonumber(wx) then return nil end
    return cont, wx, wy
end

-- A world point back onto `mapID` (0..1), or nil.
function Compat.WorldToMap(cont, wx, wy, mapID)
    if not (cont and wx and wy and mapID and C_Map and C_Map.GetMapPosFromWorldPos) then return nil end
    local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, cont, vec(wx, wy), mapID)
    if not ok or not pos or Compat.IsSecret(pos) then return nil end
    local x, y
    if pos.GetXY then x, y = pos:GetXY() else x, y = pos.x, pos.y end
    if Compat.IsSecret(x, y) or not tonumber(x) then return nil end
    return x, y
end

-- The game's own map pin (the one the world map's Ctrl-click sets) at (x, y) of `mapID`, followed on screen: true
-- when it was set, false where the client has no user waypoint or refuses one on that map.
function Compat.SetUserWaypoint(mapID, x, y)
    mapID, x, y = tonumber(mapID), tonumber(x), tonumber(y)
    if not (mapID and x and y and C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then
        return false
    end
    if C_Map.CanSetUserWaypointOnMap then
        local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, mapID)
        if not ok or Compat.IsSecret(can) or not can then return false end
    end
    local ok, point = pcall(UiMapPoint.CreateFromCoordinates, mapID, x, y)
    if not ok or not point or not pcall(C_Map.SetUserWaypoint, point) then return false end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    return true
end

-- Where `child` sits on `parent`: minX, maxX, minY, maxY (0..1 of the parent), or nil.
function Compat.MapRectOnMap(child, parent)
    if not (child and parent and C_Map and C_Map.GetMapRectOnMap) then return nil end
    local ok, a, b, c, d = pcall(C_Map.GetMapRectOnMap, child, parent)
    if not ok or Compat.IsSecret(a, b, c, d) or not tonumber(a) then return nil end
    return a, b, c, d
end

-- The player's facing in radians (0 north, counter-clockwise), or nil (restricted, secret, missing).
function Compat.PlayerFacing()
    if not GetPlayerFacing then return nil end
    local ok, f = pcall(GetPlayerFacing)
    if not ok or Compat.IsSecret(f) then return nil end
    return tonumber(f)
end

-- Whether the player is in an instance (dungeon, raid, battleground, arena, scenario), and its type and name.
-- A secret answer counts as inside: nothing of where the player is leaves then.
function Compat.InstanceState()
    local inside, kind = false, nil
    if IsInInstance then
        local ok, a, b = pcall(IsInInstance)
        if not ok or Compat.IsSecret(a, b) then return true, nil, nil end
        inside, kind = a and true or false, b
    end
    if not inside then return false, nil, nil end
    local name
    if GetInstanceInfo then
        local ok, n = pcall(GetInstanceInfo)
        if ok and type(n) == "string" and not Compat.IsSecret(n) then name = n end
    end
    return true, kind, name
end

-- The minimap's zoom level (0..5), whether the player is indoors (the minimap's other scale) and whether the
-- minimap turns with the player; nil zoom without a minimap.
function Compat.MinimapView()
    local mm = Minimap
    if not (mm and mm.GetZoom) then return nil end
    local ok, zoom = pcall(mm.GetZoom, mm)
    if not ok or Compat.IsSecret(zoom) then return nil end
    local indoors = IsIndoors and IsIndoors() and true or false
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    local rotate = false
    if get then
        local okR, v = pcall(get, "rotateMinimap")
        rotate = okR and tostring(v) == "1"
    end
    return tonumber(zoom) or 0, indoors, rotate
end

-- The world map's zoom: the canvas scale and how far in it is (0..1); 1, 0 where the map does not say.
function Compat.WorldMapZoom()
    local wmf = WorldMapFrame
    local sc = wmf and wmf.ScrollContainer
    local scale, pct = 1, 0
    if sc and sc.GetCanvasScale then
        local ok, v = pcall(sc.GetCanvasScale, sc)
        if ok and tonumber(v) and v > 0 then scale = v end
    end
    local getPct = (wmf and wmf.GetCanvasZoomPercent) and wmf or ((sc and sc.GetCanvasZoomPercent) and sc or nil)
    if getPct then
        local ok, v = pcall(getPct.GetCanvasZoomPercent, getPct)
        if ok and tonumber(v) then pct = math.max(0, math.min(1, v)) end
    end
    return scale, pct
end

-- What the guild map can do on this client: { position, world, rect, canvas } each true or false.
function Compat.MapAbilities()
    local M = C_Map
    return {
        position = (M and M.GetBestMapForUnit and M.GetPlayerMapPosition) ~= nil,
        world = (M and M.GetWorldPosFromMapPos and M.GetMapPosFromWorldPos) ~= nil,
        rect = (M and M.GetMapRectOnMap) ~= nil,
        canvas = Compat.GetWorldMapCanvas() ~= nil or ToggleWorldMap ~= nil,
    }
end

-- The player's group, unit by unit: { { unit = "party1", key = "Bob-Realm", class = "MAGE" }, ... }, the player
-- left out and every unit whose identity is secret skipped. Keys as Compat.GroupRoster builds them.
function Compat.GroupUnits(into)
    -- `into`: a list kept by the caller, filled again with its own entry tables (the guild map reads the group
    -- twice a second; memoria.md). Without it, a new list.
    local out, count = into or {}, 0
    local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    if n <= 1 then
        for i = #out, 1, -1 do out[i] = nil end
        return out
    end
    local raid = IsInRaid and IsInRaid()
    local me = Compat.PlayerName()
    for i = 1, raid and n or (n - 1) do
        local unit = (raid and "raid" or "party") .. i
        local whole, realm, classFile = Compat.UnitWholeName(unit)
        if whole and whole ~= me then
            local key = GuildOS:GetPlayerKey(whole, realm or GetRealmName())
            if key then
                count = count + 1
                local e = out[count]
                if not e then e = {}; out[count] = e end
                e.unit, e.key, e.class, e.name = unit, key, classFile, whole
            end
        end
    end
    for i = #out, count + 1, -1 do out[i] = nil end
    return out
end

----------------------------------------------------------------------
-- World map frame access
--
-- The world map is a MapCanvasMixin frame. We only ever READ its state and
-- parent OUR OWN pins to its canvas; we never overwrite a Blizzard global.
-- All of it is guarded so a missing/renamed API degrades to a no-op instead
-- of erroring (Rule 4).
----------------------------------------------------------------------

-- The global WorldMapFrame, or nil if the world map addon is not loaded yet.
function Compat.GetWorldMapFrame()
    return WorldMapFrame
end

-- The world map canvas (the child the map art + pins live on). nil when the
-- map is not available. Handles the GetCanvas() accessor and the raw
-- ScrollContainer.Child fallback.
function Compat.GetWorldMapCanvas()
    local wmf = WorldMapFrame
    if not wmf then return nil end
    if wmf.GetCanvas then return wmf:GetCanvas() end
    local sc = wmf.ScrollContainer
    if sc and sc.Child then return sc.Child end
    return nil
end

-- The mapID currently displayed by the world map, or nil.
function Compat.GetShownMapID()
    local wmf = WorldMapFrame
    if wmf and wmf.GetMapID then return wmf:GetMapID() end
    return nil
end

-- Navigate the world map to a mapID (insecure, not a protected call).
function Compat.SetShownMapID(mapID)
    local wmf = WorldMapFrame
    if wmf and wmf.SetMapID and mapID then wmf:SetMapID(mapID) end
end

-- Ensure the world map is open. Skipped in combat (opening a UI panel is
-- restricted there). ToggleWorldMap loads the map addon on demand if needed.
-- Returns true when the map is (or was already) shown.
function Compat.OpenWorldMap()
    if InCombatLockdown and InCombatLockdown() then return false end
    local wmf = WorldMapFrame
    if wmf and wmf:IsShown() then return true end
    if ToggleWorldMap then
        ToggleWorldMap()
        return true
    end
    if wmf and ShowUIPanel then
        ShowUIPanel(wmf)
        return true
    end
    return false
end

-- Whether this client may edit guild public notes
-- Clickable chat lines of Guild OS's own (Discord 1575506871723364392: reopen the loot table from the chat).
-- The game's "addon" link type (|Haddon:GuildOS:<action>|h[text]|h): local only, SetItemRef hands it to
-- LinkUtil's AddOn handler, which only fires the "SetItemRef" event and opens no tooltip, so nothing is
-- replaced or tainted. A client without that handler would route it to the item tooltip: there the line
-- carries no link, and says the command instead.
function Compat.AddonLinks()
    return type(LinkUtil) == "table" and type(LinkUtil.RegisterLinkHandler) == "function"
        and type(LinkTypes) == "table" and LinkTypes.AddOn == "addon" and type(hooksecurefunc) == "function"
end

-- The link text for `action`, coloured as the game's links, or nil where the client has no addon links.
function Compat.AddonLink(action, text)
    if not Compat.AddonLinks() then return nil end
    return "|cff71d5ff|Haddon:GuildOS:" .. tostring(action) .. "|h[" .. tostring(text) .. "]|h|r"
end

-- Runs `onClick(action, button)` for a click on one of Guild OS's links; installed once, after the game's own
-- SetItemRef (hooksecurefunc). False where the client has no addon links.
local linkHooked
function Compat.HookAddonLinks(onClick)
    if linkHooked then return true end
    if not Compat.AddonLinks() then return false end
    linkHooked = true
    hooksecurefunc("SetItemRef", function(link, _, button)
        local action = type(link) == "string" and link:match("^addon:GuildOS:(.+)$")
        if action then onClick(action, button) end
    end)
    return true
end

-- Whether Guild OS may write a member's public note. Only TBC Anniversary lets an addon: WoW: Forever
-- 1.60.1.70790 forbids C_GuildInfo.SetNote to addons (ADDON_ACTION_FORBIDDEN on the roster's Add note,
-- 2026-11-05), as it forbids GuildInvite (#256), and retail runs the same API (#259).
function Compat.CanEditPublicNote()
    if not GuildOS.Client.isAnniversary then return false end
    if CanEditPublicNote then return CanEditPublicNote() and true or false end
    return false
end

-- The GUID of what a loot slot's item comes from (a creature, a chest, a bag's item), or nil where the
-- client has no GetLootSourceInfo or the slot has no source (issue #1081 of the site: a boss's drops).
function Compat.LootSourceGUID(slot)
    if not GetLootSourceInfo then return nil end
    local ok, guid = pcall(GetLootSourceInfo, slot)
    if not ok or type(guid) ~= "string" or guid == "" or Compat.IsSecret(guid) then return nil end
    return guid
end

-- Whether this client may read guild officer notes. Without it the roster answers "" for every one.
function Compat.CanViewOfficerNote()
    if C_GuildInfo and C_GuildInfo.CanViewOfficerNote then return C_GuildInfo.CanViewOfficerNote() and true or false end
    if CanViewOfficerNote then return CanViewOfficerNote() and true or false end
    return false
end

----------------------------------------------------------------------
-- Rank changes and removals (issue #420). The rank's own rights are the game's Can* calls, nil-guarded:
-- a client without one answers "no". GuildPromote, GuildDemote and GuildUninvite are protected: an
-- addon's call is ADDON_ACTION_FORBIDDEN, from a click too (ADR-0010). What the game lets through is
-- its own /gpromote, /gdemote and /gremove run by a secure action button the player clicks or a
-- /click macro presses: the game runs the line, the addon only wrote it (ADR-0038).
----------------------------------------------------------------------
function Compat.CanGuildPromote()
    return (CanGuildPromote and CanGuildPromote()) and true or false
end

function Compat.CanGuildDemote()
    return (CanGuildDemote and CanGuildDemote()) and true or false
end

function Compat.CanGuildRemove()
    return (CanGuildRemove and CanGuildRemove()) and true or false
end

-- This character's 0-based guild rank (0 = Guild Master), or nil outside a guild.
function Compat.MyGuildRankIndex()
    if not (IsInGuild and IsInGuild()) or not GetGuildInfo then return nil end
    local _, _, rankIndex = GetGuildInfo("player")
    return tonumber(rankIndex)
end

-- The game's own slash command for a rank change or a removal, in this client's spelling (the
-- SLASH_* strings the chat frame registers), with the English one where a client lacks it.
local RANK_SLASH = {
    promote = { "SLASH_GUILD_PROMOTE1", "/gpromote" },
    demote  = { "SLASH_GUILD_DEMOTE1", "/gdemote" },
    remove  = { "SLASH_GUILD_UNINVITE1", "/gremove" },
}

-- The line that does `action` ("promote", "demote", "remove") to `name`, or nil: an unknown action, or a name
-- with a character that could start or carry a second command (; / \ |) or a line break.
-- Retail names the member with the realm, as a guild there spans connected realms (#184); the other
-- clients' guilds are one realm, and the short name is the one their commands take. Where the game spells
-- a surname with a space (WoW: Forever, "Chehul Druida"), the name goes as the roster spells it, space kept:
-- measured in game on Forever 1.60.1 (2026-12-06), `/gdemote First Last` from a secure button demoted the
-- member; the hyphen spelling is ignored by the server there (other Forever addons say the same). A chat
-- spelling ("Chehul-Druida", "Chehul Druida-Realm") is turned back into the roster's (GuildOS:SenderName).
function Compat.GuildRankCommand(action, name)
    local slash = RANK_SLASH[action]
    if not slash or type(name) ~= "string" or name == "" or name:find("[;/\\|\r\n]") then return nil end
    local surnames = GuildOS.Client.has and GuildOS.Client.has.surnames
    if surnames then
        name = GuildOS:SenderName(strtrim and strtrim(name) or name)
    elseif not GuildOS.Client.isRetail then
        name = name:match("^([^-]+)") or name
    end
    name = strtrim and strtrim(name) or name
    if name == "" then return nil end
    -- One space at most, and only in a surname: anything else would end the name early or carry other words.
    if name:find("%s") and not (surnames and name:match("^%S+ %S+$")) then return nil end
    local cmd = _G[slash[1]]
    if type(cmd) ~= "string" or not cmd:match("^/%S+$") then cmd = slash[2] end
    return cmd .. " " .. name
end

-- The most a secure button's macrotext holds, in bytes (the game cuts it at 255 since 11.0.2; WoW: Forever too).
Compat.MACRO_TEXT_MAX = 255

-- Whether a secure button may run the game's line for `action` ("promote", "demote", "remove", "invite").
-- WoW: Forever registers /gpromote, /gdemote and /gremove as secure slash commands, and a secure button ran
-- them there (measured in game, 1.60.1, 2026-12-06: a /gdemote with a surname's space, the line set in PreClick,
-- and two lines from one key press all demoted). /ginvite is not one: an addon-written /ginvite on a secure
-- button was MACRO_ACTION_BLOCKED (1.60.1.70790, #256), so there the officer types it.
function Compat.SecureGuildMacro(action)
    if action == "invite" then return GuildOS.Client.game ~= "FOREVER" end
    return true
end

-- Whether one press of a secure button may run several members' rank lines (one line each, up to
-- MACRO_TEXT_MAX). Measured on WoW: Forever (2026-12-06: two /gdemote lines, one key press, both demoted);
-- elsewhere one member per press, as ADR-0038 has it, until someone measures it there.
function Compat.SecureGuildBatch()
    return GuildOS.Client.game == "FOREVER"
end

-- The game's "cast on key down" option (ActionButtonUseKeyDown): true or false, or nil on a client without it.
local function keyDownOption()
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    if not get then return nil end
    local ok, v = pcall(get, "ActionButtonUseKeyDown")
    if not ok or v == nil then return nil end
    return tostring(v) == "1"
end

-- Register a secure action button for its clicks. A client with the key-down option (retail, and the newer
-- Classic templates) may act on the press or on the release by it, a /click included: the button listens to
-- both, and SecureClickActs lets exactly one of them arm the line, so a click acts once whichever the template
-- runs. A client without the option acts on the release.
function Compat.SecureClicks(button)
    if keyDownOption() ~= nil then
        button:RegisterForClicks("AnyUp", "AnyDown")
    else
        button:RegisterForClicks("AnyUp")
    end
end

-- Whether the click event with this `down` is the one that arms the line (see SecureClicks).
function Compat.SecureClickActs(down)
    local opt = keyDownOption()
    if opt == nil then return not down end
    return (down and true or false) == opt
end

-- The macro line that presses button `name` the way SecureClickActs acts on: with the key-down option on,
-- /click must say it is a press ("LeftButton 1"), or it arrives as a release and does nothing.
function Compat.ClickMacro(name)
    if keyDownOption() then return "/click " .. name .. " LeftButton 1" end
    return "/click " .. name
end

-- While `owner` holds it, `key` clicks the secure button `buttonName` (an override binding, priority: it wins
-- over the player's own binding of that key until ClearOverrides). Never in combat, where the game refuses a
-- binding change. Returns whether it was set.
function Compat.SetOverrideClick(owner, key, buttonName)
    if Compat.InCombat() or not (owner and SetOverrideBindingClick) or type(key) ~= "string" or key == "" then
        return false
    end
    return (pcall(SetOverrideBindingClick, owner, true, key, buttonName, "LeftButton"))
end

-- Drop every override binding `owner` holds. Never in combat. Returns whether they were dropped.
function Compat.ClearOverrides(owner)
    if Compat.InCombat() or not (owner and ClearOverrideBindings) then return false end
    return (pcall(ClearOverrideBindings, owner))
end

-- Set the line a secure action button runs. Out of combat only: the game refuses SetAttribute on a
-- protected frame in combat. Returns whether it was set.
function Compat.SetSecureMacro(button, text)
    if Compat.InCombat() then return false end
    button:SetAttribute("type", "macro")
    button:SetAttribute("macrotext", text or "")
    return true
end

-- Resolve a guild roster index for `name`, which may be "Name" or "Name-Realm";
-- `realm` (from a chat event, say) overrides any suffix on `name`.
--
-- A connected-realm guild can hold both Bob-RealmA and Bob-RealmB. Matching on
-- the short name alone and taking the FIRST hit writes to whichever Bob sorts
-- earlier, so: an exact Name-Realm match wins outright, a short-name match is
-- accepted only when it is unique, and anything ambiguous returns nil rather
-- than guessing.
--
-- A found member comes from an index of the roster (issue #501: every inbound profession message scanned the whole
-- roster, two string cuts a member, for its sender), made once per roster change (Compat.ForgetRosterIndex, on
-- every roster event, or a different member count) and checked at the index it gives. Whoever the index does not
-- place uniquely (not found, or a namesake) is looked for line by line as before, so a stale index never answers
-- "absent" or "ambiguous" on its own.
-- A name the roster holds once is that line whatever realm is asked (an exact match or the only one, as the scan
-- below answers), so the index keeps only those; namesakes go to the scan.
local rosterIndex = { stale = true, n = -1, short = {}, shortHits = {}, at = {} }
function Compat.ForgetRosterIndex() rosterIndex.stale = true end

local function readRosterIndex()
    local n = GetNumGuildMembers() or 0
    local ix = rosterIndex
    if not ix.stale and ix.n == n then return ix end
    local short, hits, at = ix.short, ix.shortHits, ix.at
    for k in pairs(short) do short[k] = nil end
    for k in pairs(hits) do hits[k] = nil end
    for k in pairs(at) do at[k] = nil end
    for i = 1, n do
        local f = GetGuildRosterInfo(i)
        if type(f) == "string" and not Compat.IsSecret(f) then
            at[i] = f
            local fs = f:match("^([^-]+)") or f
            local h = (hits[fs] or 0) + 1
            hits[fs] = h
            if h == 1 then short[fs] = i end
        end
    end
    ix.n, ix.stale = n, false
    return ix
end

-- The index's answer, only when the roster line it names still holds that member.
local function indexedRosterIndex(short)
    local ix = readRosterIndex()
    if ix.shortHits[short] ~= 1 then return nil end
    local i = ix.short[short]
    if i and GetGuildRosterInfo(i) == ix.at[i] then return i end
    return nil
end
Compat._RosterIndexFor = indexedRosterIndex   -- tests

function Compat.FindGuildRosterIndex(name, realm)
    if not name or name == "" then return nil, "absent" end
    local short = name:match("^([^-]+)") or name
    realm = realm or name:match("^[^-]+%-(.+)$")
    -- Retail's roster spells realms normalized; "Tol Barad" from GetRealmName() is its "TolBarad" (ADR-0026).
    if realm and GuildOS.Client.isRetail then realm = realm:gsub("[%s%-]", "") end
    local found = indexedRosterIndex(short)
    if found then return found end
    local n = GetNumGuildMembers() or 0
    local onlyIdx, hits = nil, 0
    for i = 1, n do
        local full = GetGuildRosterInfo(i)
        if full then
            local fs = full:match("^([^-]+)") or full
            local fr = full:match("^[^-]+%-(.+)$")
            if fs == short then
                if realm and realm ~= "" and fr == realm then
                    return i                    -- exact Name-Realm
                end
                hits = hits + 1
                onlyIdx = i
            end
        end
    end
    if hits == 1 then return onlyIdx end
    return nil, hits == 0 and "absent" or "ambiguous"
end

-- Current public note for a guild member, or nil and why ("absent", "ambiguous").
function Compat.GetGuildPublicNote(name, realm)
    local idx, why = Compat.FindGuildRosterIndex(name, realm)
    if not idx then return nil, why end
    local _, _, _, _, _, _, note = GetGuildRosterInfo(idx)
    return note or ""
end

-- Set a guild member's public note by name. Returns true when written, or false
-- and why: "no-permission", "absent", "ambiguous", "no-guid" or "no-api".
-- 2.5.6 documents C_GuildInfo.SetNote(guid, note, isPublic) and not the old
-- GuildRosterSetPublicNote(index, note), which stays as the fallback (issue #5).
function Compat.SetGuildPublicNote(name, text, realm)
    if not Compat.CanEditPublicNote() then return false, "no-permission" end
    local idx, why = Compat.FindGuildRosterIndex(name, realm)
    if not idx then return false, why end
    -- Member-authored text: strip UI escapes and cap without splitting a
    -- codepoint (shared helper, Core/Utils.lua).
    local note = GuildOS:SanitizeUserText(text, 31)
    local guid = select(17, GetGuildRosterInfo(idx))
    if C_GuildInfo and C_GuildInfo.SetNote and guid then
        C_GuildInfo.SetNote(guid, note, true)
        return true
    end
    if GuildRosterSetPublicNote then
        GuildRosterSetPublicNote(idx, note)
        return true
    end
    return false, (C_GuildInfo and C_GuildInfo.SetNote) and "no-guid" or "no-api"
end

-- Whether Guild OS may write a member's officer note (issue #429): as for the public note, only TBC
-- Anniversary lets an addon; WoW: Forever and retail forbid C_GuildInfo.SetNote to addons.
function Compat.CanEditOfficerNote()
    if not GuildOS.Client.isAnniversary then return false end
    if CanEditOfficerNote then return CanEditOfficerNote() and true or false end
    return false
end

-- Whether this character's rank may edit that note in the game's own roster ("public" or "officer"),
-- whether or not an addon may write it: where the addon may not, the player types it there (#429).
function Compat.RankEditsNote(which)
    if which == "officer" then
        if C_GuildInfo and C_GuildInfo.CanEditOfficerNote then return C_GuildInfo.CanEditOfficerNote() and true or false end
        return (CanEditOfficerNote and CanEditOfficerNote()) and true or false
    end
    if C_GuildInfo and C_GuildInfo.CanEditPublicNote then return C_GuildInfo.CanEditPublicNote() and true or false end
    return (CanEditPublicNote and CanEditPublicNote()) and true or false
end

-- Whether Guild OS may write that note ("public" or "officer") on this client.
function Compat.CanWriteNote(which)
    if which == "officer" then return Compat.CanEditOfficerNote() end
    return Compat.CanEditPublicNote()
end

-- A guild member's officer note, or nil and why ("absent", "ambiguous", "hidden": this rank cannot read them).
function Compat.GetGuildOfficerNote(name, realm)
    if not Compat.CanViewOfficerNote() then return nil, "hidden" end
    local idx, why = Compat.FindGuildRosterIndex(name, realm)
    if not idx then return nil, why end
    local _, _, _, _, _, _, _, onote = GetGuildRosterInfo(idx)
    return onote or ""
end

-- Set a guild member's officer note by name, as SetGuildPublicNote does the public one (issue #429).
function Compat.SetGuildOfficerNote(name, text, realm)
    if not Compat.CanEditOfficerNote() then return false, "no-permission" end
    local idx, why = Compat.FindGuildRosterIndex(name, realm)
    if not idx then return false, why end
    local note = GuildOS:SanitizeUserText(text, 31)
    local guid = select(17, GetGuildRosterInfo(idx))
    if C_GuildInfo and C_GuildInfo.SetNote and guid then
        C_GuildInfo.SetNote(guid, note, false)
        return true
    end
    if GuildRosterSetOfficerNote then
        GuildRosterSetOfficerNote(idx, note)
        return true
    end
    return false, (C_GuildInfo and C_GuildInfo.SetNote) and "no-guid" or "no-api"
end

----------------------------------------------------------------------
-- Events and tooltip hooks a client may not have
----------------------------------------------------------------------

-- Register `event` on `frame`. RegisterEvent raises on an event name the
-- client does not know, and a new client (WoW: Forever) may lack TBC-era
-- ones such as CRAFT_SHOW. The miss is recorded for /guildos errors instead
-- of stopping the module that asked. Returns true when registered.
--
-- `expected` is for an event only some clients ever had: it still registers
-- where it exists, and where it does not it is a fact about the client rather
-- than a problem with the addon, so it stays out of the start-up list. The
-- probe reports it either way.
function Compat.RegisterEvent(frame, event, expected)
    local ok = pcall(frame.RegisterEvent, frame, event)
    if not ok then GuildOS:RecordMissing("event " .. event, expected) end
    return ok
end

-- The Classic-era tooltip scripts and what the retail client calls the same
-- thing. Forever runs the retail tooltip: the frame has no OnTooltipSet*
-- script, and one call per data type covers every tooltip at once.
local TOOLTIP_TYPES = {
    OnTooltipSetItem = "Item",
    OnTooltipSetSpell = "Spell",
    OnTooltipSetUnit = "Unit",
}

-- What has already been handed to TooltipDataProcessor, by script and function,
-- and which tooltips each one is for: a caller asks for GameTooltip,
-- ItemRefTooltip and both shopping tooltips, and registering the same function
-- four times would add its lines four times.
local posted = {}

-- Hook `script` on a tooltip. Where the frame has it (Anniversary), that is a
-- HookScript. Where it does not but the client has the retail tooltip
-- (Forever), the same function is registered once through
-- TooltipDataProcessor, which calls it with the tooltip as its first argument,
-- the way the script did. That registration is for every tooltip of its type at
-- once, so what goes in is a wrapper that answers only for the tooltips this
-- caller asked for — otherwise a hook on GameTooltip alone would start writing
-- into every tooltip in the game, Blizzard's forbidden ones included, where a
-- line raises. A tooltip that is not built (nil) is skipped silently, and a
-- client with neither path is recorded for /guildos errors. Returns true when
-- this tooltip is covered.
function Compat.HookTooltip(tooltip, script, fn)
    if not tooltip then return false end
    if tooltip.HasScript and tooltip:HasScript(script) then
        tooltip:HookScript(script, fn)
        return true
    end
    local kind = TOOLTIP_TYPES[script]
    local dataType = kind and Enum and Enum.TooltipDataType and Enum.TooltipDataType[kind]
    if dataType and TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
        posted[script] = posted[script] or {}
        local wanted = posted[script][fn]
        if not wanted then
            wanted = {}
            posted[script][fn] = wanted
            TooltipDataProcessor.AddTooltipPostCall(dataType, function(tip, data)
                if not tip or not wanted[tip] then return end
                if tip.IsForbidden and tip:IsForbidden() then return end
                return fn(tip, data)
            end)
        end
        wanted[tooltip] = true
        return true
    end
    GuildOS:RecordMissing("tooltip script " .. script)
    return false
end

-- What a tooltip is showing. `tooltip:GetItem()` and its siblings are the
-- Classic-era readers and the retail client answers through TooltipUtil, so
-- each asks the frame first — the same question HookTooltip asks to choose its
-- path, and on a client with both the reading then matches the hook — and falls
-- through when the frame has no answer. First two returns are the same on both:
-- name and link, name and spell id, name and unit. TooltipUtil adds a third
-- (the item id, the unit's guid); nothing reads it yet.
function Compat.TooltipItem(tooltip)
    if tooltip.GetItem then
        local name, link = tooltip:GetItem()
        if link then return name, link end
    end
    if TooltipUtil and TooltipUtil.GetDisplayedItem then return TooltipUtil.GetDisplayedItem(tooltip) end
end

function Compat.TooltipSpell(tooltip)
    if tooltip.GetSpell then
        local name, spellId = tooltip:GetSpell()
        if spellId then return name, spellId end
    end
    if TooltipUtil and TooltipUtil.GetDisplayedSpell then return TooltipUtil.GetDisplayedSpell(tooltip) end
end

function Compat.TooltipUnit(tooltip)
    if tooltip.GetUnit then
        local name, unit = tooltip:GetUnit()
        if unit then return name, unit end
    end
    if TooltipUtil and TooltipUtil.GetDisplayedUnit then return TooltipUtil.GetDisplayedUnit(tooltip) end
end

----------------------------------------------------------------------
-- The guild bank (issue #380)
-- The item and log calls are the same legacy globals on TBC Anniversary, WoW: Forever and retail
-- (Blizzard's own guild bank UI calls them alike on all three); only C_GuildBank, its switch, is
-- namespaced. Each answers nothing on a client without the function, so the feature hides instead
-- of raising. The 98 slots and the 14 per column are file-local in Blizzard's UI, not globals.
----------------------------------------------------------------------
Compat.GUILD_BANK_SLOTS = 98      -- MAX_GUILDBANK_SLOTS_PER_TAB on every client
Compat.GUILD_BANK_PER_COLUMN = 14 -- NUM_SLOTS_PER_GUILDBANK_GROUP: 7 columns of 14 (two sub-columns of 7)
Compat.GUILD_BANKER_INTERACTION = 10  -- Enum.PlayerInteractionType.GuildBanker, where the enum is missing

-- Whether this client has a guild bank at all. WoW: Forever ships the bank's UI with the retail files,
-- but whether its servers open one is the server's call: C_GuildBank.IsGuildBankEnabled answers it on
-- all three clients. A client without the function and with the old globals (an older Classic) has one.
function Compat.HasGuildBank()
    if not (GetNumGuildBankTabs and GetGuildBankItemInfo and QueryGuildBankTab) then return false end
    if C_GuildBank and C_GuildBank.IsGuildBankEnabled then
        local ok, on = pcall(C_GuildBank.IsGuildBankEnabled)
        if ok and on ~= nil then return on and true or false end
    end
    return true
end

-- The most tabs a guild may buy: 6 on TBC Anniversary, 8 on retail and Forever.
function Compat.GuildBankMaxTabs()
    return tonumber(MAX_GUILDBANK_TABS) or (GuildOS.Client.isAnniversary and 6 or 8)
end

-- The game's own buttons down the guild bank's right edge (the tabs, GuildBankTab1..n with their inner
-- GuildBankTabNButton, the "buy a tab" one among them; retail's host.BankTabs too), for a window docked beside
-- the bank that must clear them. Frames only; empty where the bank is not built.
function Compat.GuildBankSideButtons(host)
    local out, seen = {}, {}
    local function add(f)
        if type(f) == "table" and type(f.GetRight) == "function" and not seen[f] then
            seen[f] = true
            out[#out + 1] = f
        end
    end
    for i = 1, math.max(Compat.GuildBankMaxTabs(), 8) do
        add(_G["GuildBankTab" .. i])
        add(_G["GuildBankTab" .. i .. "Button"])
    end
    if type(host) == "table" and type(host.BankTabs) == "table" then
        for _, f in ipairs(host.BankTabs) do add(f) end
    end
    return out
end

function Compat.GuildBankTabCount()
    return GetNumGuildBankTabs and tonumber(GetNumGuildBankTabs()) or 0
end

-- name, icon, isViewable, canDeposit, numWithdrawals, remainingWithdrawals. -1 withdrawals: no limit.
function Compat.GuildBankTabInfo(tab)
    if not GetGuildBankTabInfo then return nil end
    return GetGuildBankTabInfo(tab)
end

-- texture, count, locked, link for one slot; nil texture when the slot is empty.
function Compat.GuildBankSlot(tab, slot)
    if not GetGuildBankItemInfo then return nil end
    local texture, count, locked = GetGuildBankItemInfo(tab, slot)
    if not texture then return nil end
    return texture, tonumber(count) or 1, locked and true or false, GetGuildBankItemLink and GetGuildBankItemLink(tab, slot)
end

function Compat.QueryGuildBankTab(tab)
    if QueryGuildBankTab then QueryGuildBankTab(tab) end
end

-- The log of `tab`, or the money log for tab MAX_GUILDBANK_TABS + 1.
function Compat.QueryGuildBankLog(tab)
    if QueryGuildBankLog then QueryGuildBankLog(tab) end
end

function Compat.GuildBankMoney()
    return GetGuildBankMoney and tonumber(GetGuildBankMoney()) or nil
end

-- The item log of a tab, oldest first (the game's index 1 is the oldest):
-- { type, name, link, count, tab1, tab2, ago } with `ago` in hours.
function Compat.GuildBankItemLog(tab)
    local out = {}
    if not (GetNumGuildBankTransactions and GetGuildBankTransaction) then return out end
    for i = 1, tonumber(GetNumGuildBankTransactions(tab)) or 0 do
        local kind, name, link, count, tab1, tab2, y, mo, d, h = GetGuildBankTransaction(tab, i)
        if kind then
            out[#out + 1] = { type = kind, name = name, link = link, count = tonumber(count) or 1,
                tab1 = tonumber(tab1), tab2 = tonumber(tab2),
                ago = (((tonumber(y) or 0) * 365 + (tonumber(mo) or 0) * 30 + (tonumber(d) or 0)) * 24) + (tonumber(h) or 0) }
        end
    end
    return out
end

----------------------------------------------------------------------
-- The guild's event log (the game's "Guild Log": who invited, removed, promoted, demoted). The globals
-- QueryGuildEventLog(), GetNumGuildEvents() and GetGuildEventInfo(i), the answer coming with
-- GUILD_EVENT_LOG_UPDATE; GetGuildEventInfo(i) is
--   type, player1, player2, rank, years, months, days, hours = GetGuildEventInfo(i)
-- with type "invite" (player1 invited player2), "join" (player1), "promote"/"demote" (player1 moved player2 to
-- the rank named `rank`), "remove" (player1 removed player2), "quit" (player1), and the time as how long AGO.
-- Retail kept the globals (C_GuildInfo has no copy; one is asked for first should a client move them there),
-- the 2.5.x and 1.15.x clients have them, and WoW: Forever 1.60.1 lists the event; any of them missing reads
-- as no log: nil, never an error.
----------------------------------------------------------------------
local function guildEventFn(name)
    local ns = C_GuildInfo and C_GuildInfo[name]
    if type(ns) == "function" then return ns end
    local g = _G[name]
    return type(g) == "function" and g or nil
end

-- Whether this client has a guild event log to ask for and read.
function Compat.HasGuildEventLog()
    return guildEventFn("QueryGuildEventLog") ~= nil and guildEventFn("GetNumGuildEvents") ~= nil
        and guildEventFn("GetGuildEventInfo") ~= nil
end

-- Asks the server for the log (the answer is GUILD_EVENT_LOG_UPDATE). True when asked.
function Compat.QueryGuildEventLog()
    if not Compat.HasGuildEventLog() then return false end
    return pcall(guildEventFn("QueryGuildEventLog")) and true or false
end

-- The log as the client holds it: { type, p1, p2, rank, ago (seconds), tol (seconds: how far `ago` may be
-- off) }, in the client's order. Nil when the client has none; an entry with a secret or missing part is left out.
function Compat.GuildEventLog()
    if not Compat.HasGuildEventLog() then return nil end
    local numFn, infoFn = guildEventFn("GetNumGuildEvents"), guildEventFn("GetGuildEventInfo")
    local okN, n = pcall(numFn)
    if not okN or Compat.IsSecret(n) then return nil end
    local out = {}
    for i = 1, tonumber(n) or 0 do
        local ok, kind, p1, p2, rank, y, mo, d, h = pcall(infoFn, i)
        if ok and type(kind) == "string" and type(p1) == "string" and p1 ~= ""
            and not Compat.IsSecret(kind, p1, p2, rank, y, mo, d, h) then
            y, mo, d, h = tonumber(y) or 0, tonumber(mo) or 0, tonumber(d) or 0, tonumber(h) or 0
            out[#out + 1] = {
                type = kind, p1 = p1, p2 = (type(p2) == "string" and p2 ~= "") and p2 or nil,
                rank = (type(rank) == "string" and rank ~= "") and rank or nil,
                ago = (((y * 365 + mo * 30 + d) * 24) + h) * 3600,
                -- A month read as 30 days: a log that says months ago is days off, one that says hours an hour.
                tol = (y > 0 or mo > 0) and 3 * 86400 or 2 * 3600,
            }
        end
    end
    return out
end

-- A guild roster line's GUID (the 17th return of GetGuildRosterInfo), or nil where the client gives none
-- or keeps it secret. Outlives a rename; a realm transfer changes it.
function Compat.GuildRosterGUID(index)
    if not GetGuildRosterInfo then return nil end
    local guid = select(17, (GuildOS.RosterInfo or GetGuildRosterInfo)(index))   -- in a roster pass, its snapshot
    if type(guid) ~= "string" or guid == "" or Compat.IsSecret(guid) then return nil end
    return guid
end

-- The money log, oldest first: { type, name, amount, ago } with `amount` in copper and `ago` in hours.
function Compat.GuildBankMoneyLog()
    local out = {}
    if not (GetNumGuildBankMoneyTransactions and GetGuildBankMoneyTransaction) then return out end
    for i = 1, tonumber(GetNumGuildBankMoneyTransactions()) or 0 do
        local kind, name, amount, y, mo, d, h = GetGuildBankMoneyTransaction(i)
        if kind then
            out[#out + 1] = { type = kind, name = name, amount = tonumber(amount) or 0,
                ago = (((tonumber(y) or 0) * 365 + (tonumber(mo) or 0) * 30 + (tonumber(d) or 0)) * 24) + (tonumber(h) or 0) }
        end
    end
    return out
end

-- Picking up and splitting need no hardware event (sorters drive them from timers on every client);
-- they act on the tab the bank is showing, so the caller selects it first.
function Compat.GuildBankPickup(tab, slot)
    if PickupGuildBankItem then PickupGuildBankItem(tab, slot) end
end

function Compat.GuildBankSplit(tab, slot, count)
    if SplitGuildBankItem then SplitGuildBankItem(tab, slot, count) end
end

function Compat.GuildBankCurrentTab()
    return GetCurrentGuildBankTab and tonumber(GetCurrentGuildBankTab()) or nil
end

function Compat.SetGuildBankCurrentTab(tab)
    if SetCurrentGuildBankTab then SetCurrentGuildBankTab(tab) end
end

function Compat.IsGuildLeader()
    return IsGuildLeader and IsGuildLeader() and true or false
end

-- Whether the cursor holds anything, and empties it: a move left on the cursor is dropped back.
-- CursorHasItem misses a guild bank item on some clients; GetCursorInfo names it ("guildbankitem").
function Compat.CursorHasItem()
    if CursorHasItem and CursorHasItem() then return true end
    return (GetCursorInfo and GetCursorInfo() ~= nil) and true or false
end

-- What the cursor holds, as GetCursorInfo says it: its type ("item", "guildbankitem", ...) and id.
function Compat.CursorInfo()
    if not GetCursorInfo then return nil end
    local ok, kind, id = pcall(GetCursorInfo)
    if ok then return kind, id end
end

function Compat.ClearCursor()
    if ClearCursor then ClearCursor() end
end

-- Whether an addon may read the combat log here (the raid HUD's cooldown timers, #449). TBC Anniversary only:
-- WoW: Forever runs the mainline client, where COMBAT_LOG_EVENT_UNFILTERED carries HasRestrictions and its
-- payload (the caster, the spell) arrives as Secret Values inside an encounter, exactly when a raid's cooldowns
-- are used, and a secret can be neither matched nor compared (docs/forever/README.md); retail (Midnight) closes the
-- log to addons in instances. Forever has the cooldown list (RaidTools:TrackedCooldowns), not the log to time it.
function Compat.CanReadCombatLog()
    return GuildOS.Client.isAnniversary == true
end

-- The PvP board (#694): the game's honor-kill lines as format strings, those this client has (a client may lack one).
function Compat.HonorGainFormats()
    local out = {}
    for _, g in ipairs({ "COMBATLOG_HONORGAIN", "COMBATLOG_HONORGAIN_NO_RANK", "COMBATLOG_HONORGAIN_EXHAUSTION1" }) do
        local f = rawget(_G, g)
        if type(f) == "string" and f ~= "" then out[#out + 1] = f end
    end
    return out
end

-- A combat log flag test (#694): bit.band where the client has it, the same sum by hand where not.
function Compat.HasFlag(flags, mask)
    if type(flags) ~= "number" or type(mask) ~= "number" then return false end
    local lib = rawget(_G, "bit")
    if lib and lib.band then return lib.band(flags, mask) ~= 0 end
    return math.floor(flags / mask) % 2 == 1
end

function Compat.InCombat()
    return (InCombatLockdown and InCombatLockdown()) and true or false
end

-- Whether this realm plays by the game's Hardcore rules (WoW: Forever 1.60.2, issue #786). False where the client has
-- no such rule.
function Compat.IsHardcore()
    local rules = C_GameRules
    if type(rules) ~= "table" or type(rules.IsHardcoreActive) ~= "function" then return false end
    local ok, on = pcall(rules.IsHardcoreActive)
    return ok and not Compat.IsSecret(on) and on == true
end

-- Whether my character is dead or a ghost; a hunter feigning death is neither. Nil when the client does not say.
function Compat.PlayerDead()
    if not UnitIsDeadOrGhost then return nil end
    local dead, feign = UnitIsDeadOrGhost("player"), UnitIsFeignDeath and UnitIsFeignDeath("player")
    if Compat.IsSecret(dead, feign) then return nil end
    if feign then return false end
    return dead and true or false
end

-- My character's level and GUID, or nil when the client keeps them.
function Compat.PlayerLevel()
    local v = UnitLevel and UnitLevel("player")
    return not Compat.IsSecret(v) and type(v) == "number" and v or nil
end
function Compat.PlayerGUID()
    local v = UnitGUID and UnitGUID("player")
    return not Compat.IsSecret(v) and type(v) == "string" and v or nil
end

-- Whether this character is AFK or DND now (the welcome's election leaves an away officer last). False where the
-- client has neither call, or answers something unreadable.
function Compat.PlayerAway()
    for _, fname in ipairs({ "UnitIsAFK", "UnitIsDND" }) do
        local fn = rawget(_G, fname)
        if type(fn) == "function" then
            local ok, v = pcall(fn, "player")
            if ok and v == true then return true end
        end
    end
    return false
end

-- Whether a PLAYER_INTERACTION_MANAGER_FRAME_SHOW/HIDE is the guild banker's.
function Compat.IsGuildBankerInteraction(kind)
    local want = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker
    return tonumber(kind) == (want or Compat.GUILD_BANKER_INTERACTION)
end

-- The events that say the bank opened and closed. Retail and Forever say it through the interaction
-- manager; TBC Anniversary still sends GUILDBANKFRAME_OPENED/CLOSED as well. Both are registered and
-- the module drops the second of a pair.
function Compat.RegisterGuildBankEvents(frame)
    for _, ev in ipairs({ "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
            "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", "GUILDBANKBAGSLOTS_CHANGED", "GUILDBANKLOG_UPDATE",
            "GUILDBANK_UPDATE_MONEY", "GUILDBANK_UPDATE_TABS", "GUILDBANK_ITEM_LOCK_CHANGED",
            "GET_ITEM_INFO_RECEIVED", "PLAYER_REGEN_DISABLED" }) do
        Compat.RegisterEvent(frame, ev, true)
    end
end

-- The player's own bank (Wanted, #678): opened and closed. Retail and Forever say it through the interaction
-- manager (Banker); the Classic clients send BANKFRAME_OPENED/CLOSED. Both are registered.
Compat.BANKER_INTERACTION = 8
function Compat.RegisterBankEvents(frame)
    for _, ev in ipairs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED" }) do
        Compat.RegisterEvent(frame, ev, true)
    end
end

-- Whether a PLAYER_INTERACTION_MANAGER_FRAME_SHOW/HIDE is the banker's (the player's own bank).
function Compat.IsBankerInteraction(kind)
    local want = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Banker
    return tonumber(kind) == (want or Compat.BANKER_INTERACTION)
end

-- Call fn(sender) each time the player takes an item or the money out of a mail (Wanted, #678): the name the
-- mail came from, as the inbox shows it, or nil when the client does not say.
function Compat.HookMailTake(fn)
    if not hooksecurefunc then return end
    local function senderOf(index)
        if not GetInboxHeaderInfo then return nil end
        local ok, _, _, sender = pcall(GetInboxHeaderInfo, index)
        if not ok or Compat.IsSecret(sender) or type(sender) ~= "string" or sender == "" then return nil end
        return sender
    end
    if TakeInboxItem then hooksecurefunc("TakeInboxItem", function(index) fn(senderOf(index)) end) end
    if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", function(index) fn(senderOf(index)) end) end
end

-- Taking an item out of the guild bank into the bags (it counts as a withdrawal).
function Compat.GuildBankAutoStore(tab, slot)
    if AutoStoreGuildBankItem then AutoStoreGuildBankItem(tab, slot) end
end

-- Putting gold into the guild bank, and the player's own gold.
function Compat.DepositGuildBankMoney(copper)
    if DepositGuildBankMoney and tonumber(copper) and copper > 0 then DepositGuildBankMoney(copper) end
end

function Compat.PlayerMoney()
    return GetMoney and tonumber(GetMoney()) or 0
end

-- What a vendor pays for one, the level it asks for and its own item level, when the client has the
-- item cached.
function Compat.ItemValue(item)
    local name, _, _, itemLevel, reqLevel, _, _, _, _, _, sellPrice = Compat.GetItemInfo(item)
    if not name then return nil end
    return tonumber(sellPrice) or 0, tonumber(reqLevel) or 0, tonumber(itemLevel) or 0
end

-- An item's icon from its id alone (no item cache needed where the client has an instant lookup).
function Compat.ItemIcon(item)
    if not item then return nil end
    if C_Item and C_Item.GetItemIconByID then
        local ok, t = pcall(C_Item.GetItemIconByID, item)
        if ok and t then return t end
    end
    if GetItemIcon then
        local ok, t = pcall(GetItemIcon, item)
        if ok and t then return t end
    end
    local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    if instant then
        local ok, _, _, _, _, icon = pcall(instant, item)
        if ok and icon then return icon end
    end
    return select(10, Compat.GetItemInfo(item))
end

-- What one sells for at the auction house, from an addon that knows (Auctionator, TSM), or nil.
-- Both are optional and called under pcall: their APIs are theirs to change.
function Compat.AuctionPrice(itemID)
    itemID = tonumber(itemID)
    if not itemID then return nil end
    if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemID then
        local ok, price = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, "GuildOS", itemID)
        if ok and tonumber(price) and price > 0 then return price end
    end
    if TSM_API and TSM_API.GetCustomPriceValue then
        local ok, price = pcall(TSM_API.GetCustomPriceValue, "DBMarket", "i:" .. itemID)
        if ok and tonumber(price) and price > 0 then return price end
    end
    return nil
end

-- Whether an auction price addon is loaded at all (Auctionator or TSM): the bank tax's "auction" source (#555)
-- falls back to the vendor price only when none is.
function Compat.HasAuctionPrices()
    return (Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemID
        or (TSM_API and TSM_API.GetCustomPriceValue)) and true or false
end

-- What an item is, from its id or link alone, with no item cache: id, icon, classID, subClassID.
function Compat.ItemInstant(item)
    local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    if not (instant and item) then return nil end
    local id, _, _, _, icon, classID, subClassID = instant(item)
    return tonumber(id), icon, tonumber(classID), tonumber(subClassID)
end

-- The item's name, quality, item level and stack size, when the client has it cached; nil otherwise
-- (asking starts the load, and GET_ITEM_INFO_RECEIVED follows).
function Compat.ItemDetails(item)
    local name, _, quality, level, _, _, _, stack = Compat.GetItemInfo(item)
    if not name then return nil end
    return name, tonumber(quality), tonumber(level), tonumber(stack)
end

----------------------------------------------------------------------
-- Items, spells, auras and bags (issue #10)
-- Each prefers the namespaced API, falls back to the old global, and returns
-- nothing when the client has neither, so a caller degrades instead of raising.
----------------------------------------------------------------------

function Compat.GetItemInfo(item)
    if C_Item and C_Item.GetItemInfo then return C_Item.GetItemInfo(item) end
    if GetItemInfo then return GetItemInfo(item) end
end

-- Whether an item is a weapon, from its id alone (no item cache needed); nil when the client
-- cannot say. A shield or an off-hand frill takes no enchant on retail (issue #177).
function Compat.IsWeapon(item)
    local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    if not (instant and item) then return nil end
    local _, _, _, _, _, classID = instant(item)
    return classID == 2   -- Enum.ItemClass.Weapon
end

-- An item's level as it is worn. On retail (ADR-0026) upgrades, crafting and the track an item
-- dropped from move it away from GetItemInfo's base level, `base`, which every other client keeps.
function Compat.ItemLevel(link, base)
    if GuildOS.Client.isRetail and C_Item and C_Item.GetDetailedItemLevelInfo then
        local level = C_Item.GetDetailedItemLevelInfo(link)
        if tonumber(level) and level > 0 then return level end
    end
    return base
end

-- My equipped average as the game shows it, on retail; nil elsewhere, where the addon averages its
-- own slots as it always has.
function Compat.AverageItemLevel()
    if not (GuildOS.Client.isRetail and GetAverageItemLevel) then return nil end
    local _, equipped = GetAverageItemLevel()
    equipped = tonumber(equipped)
    if not equipped or equipped <= 0 then return nil end
    return math.floor(equipped)
end

-- The slots a transmog can change. Neck, rings and trinkets never show on the character.
local TRANSMOG_SLOTS = { [1] = true, [3] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true,
    [10] = true, [15] = true, [16] = true, [17] = true, [18] = true }

-- What one of my slots shows when it is not the item's own look (issue #201): the applied transmog's
-- source id, an ItemModifiedAppearance id that guildos.me can draw, or true for a slot hidden by
-- transmog. Nil with no transmog, where the game has none (TBC Anniversary), or when the client
-- keeps it secret. The table argument is TransmogLocationMixin:GetData's shape, so Blizzard's
-- load-on-demand transmog UI never has to be loaded; pcall because the call is unread on Forever
-- until its launch.
function Compat.Transmog(slotId)
    if GuildOS.Client.isAnniversary or not TRANSMOG_SLOTS[slotId] then return nil end
    local T, E = C_Transmog, Enum
    if not (T and T.GetSlotVisualInfo and E and E.TransmogType and E.TransmogModification) then return nil end
    local ok, info = pcall(T.GetSlotVisualInfo, {
        slotID = slotId, type = E.TransmogType.Appearance, modification = E.TransmogModification.Main,
    })
    if not ok or type(info) ~= "table" then return nil end
    local hidden, applied, base = info.isHideVisual, info.appliedSourceID, info.baseSourceID
    -- Before any comparison: a secret value raises on `==`, and in an instance the client may keep these secret.
    if Compat.IsSecret(hidden, applied, base) then return nil end
    if hidden == true then return true end
    applied = tonumber(applied)
    -- 0 is Constants.Transmog.NoTransmogID: the item's own look.
    if not applied or applied <= 0 or applied == tonumber(base) then return nil end
    return applied
end

-- An inspected unit's equipped average as the game computes it, on retail (issue #184): the item
-- level of a guildmate who has no Guild OS to send theirs. Needs INSPECT_READY first. Nil
-- elsewhere, before the inspect has the gear, or when the client keeps it secret.
function Compat.InspectItemLevel(unit)
    if not (GuildOS.Client.isRetail and C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel) then return nil end
    local level = C_PaperDollInfo.GetInspectItemLevel(unit)
    if Compat.IsSecret(level) then return nil end
    level = tonumber(level)
    if not level or level <= 0 then return nil end
    return math.floor(level)
end

-- The primary stat my spec plays on, as UnitStat numbers it (1 strength, 2 agility, 4 intellect),
-- on retail (issue #184); nil elsewhere, or before there is a spec.
function Compat.PrimaryStat()
    local S = GuildOS.Client.isRetail and C_SpecializationInfo
    local index = S and S.GetSpecialization and S.GetSpecialization()
    if Compat.IsSecret(index) or not index or index == 0 then return nil end
    local stat = select(6, S.GetSpecializationInfo(index))
    if Compat.IsSecret(stat) then return nil end
    stat = tonumber(stat)
    if stat == 1 or stat == 2 or stat == 4 then return stat end
    return nil
end

local SPELL_SCHOOLS = 7                                -- MAX_SPELL_SCHOOLS; school 1 is physical
local CR_VERSATILITY = CR_VERSATILITY_DAMAGE_DONE or 29 -- the rating PaperDollFrame shows

-- My ratings as the retail character sheet shows them, in percent to two decimals (issue #184):
-- crit the way PaperDollFrame takes it (the best of melee, ranged and the weakest spell school),
-- haste, mastery, and versatility's damage bonus. Nil elsewhere, where the sheet has the classic
-- stats. A rating the client cannot give, or keeps secret, is left out.
function Compat.SecondaryStats()
    if not GuildOS.Client.isRetail then return nil end
    local function read(fn, ...)
        local v = fn and fn(...)
        if Compat.IsSecret(v) then return nil end
        return tonumber(v)
    end
    local function round(v) return v and math.floor(v * 100 + 0.5) / 100 end
    local spell
    for school = 2, SPELL_SCHOOLS do
        local v = read(GetSpellCritChance, school)
        if v and (not spell or v < spell) then spell = v end
    end
    local crit
    for _, v in pairs({ spell, read(GetRangedCritChance), read(GetCritChance) }) do   -- pairs skips the nils
        if not crit or v > crit then crit = v end
    end
    local vers = read(GetCombatRatingBonus, CR_VERSATILITY)
    if vers then vers = vers + (read(GetVersatilityBonus, CR_VERSATILITY) or 0) end
    return { crit = round(crit), haste = round(read(GetHaste)), mastery = round(read(GetMasteryEffect)),
             versatility = round(vers) }
end

-- C_Spell.GetSpellInfo returns a table; every caller reads the old global's order.
function Compat.GetSpellInfo(spell)
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(spell)
        if not info then return nil end
        return info.name, nil, info.iconID, info.castTime, info.minRange, info.maxRange, info.spellID
    end
    if GetSpellInfo then return GetSpellInfo(spell) end
end

function Compat.GetSpellTexture(spell)
    if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(spell) end
    if GetSpellTexture then return GetSpellTexture(spell) end
end

-- In UnitBuff's order: name, icon, count, debuffType, duration, expirationTime,
-- source, isStealable, nameplateShowPersonal, spellId.
function Compat.UnitBuff(unit, index)
    if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
        local a = C_UnitAuras.GetBuffDataByIndex(unit, index)
        if not a then return nil end
        return a.name, a.icon, a.applications, a.dispelName, a.duration, a.expirationTime,
            a.sourceUnit, a.isStealable, a.nameplateShowPersonal, a.spellId
    end
    if UnitBuff then return UnitBuff(unit, index) end
end

----------------------------------------------------------------------
-- Retail: the raid's consumables (issue #187)
----------------------------------------------------------------------
local MAX_AURAS = 40   -- buffs read per unit; retail has no such cap, so one more means the list is partial

local function inCombat() return InCombatLockdown ~= nil and InCombatLockdown() and true or false end

-- The spell ids of a unit's buffs, for the consumable check, and whether the list is all of them.
-- Midnight keeps auras secret in combat and in instances: a buff the client keeps secret, or a unit
-- token, is passed over and the list is partial, and a partial list can show a buff is there but
-- never that one is missing; so is one with a buff past the MAX_AURAS read. Nil, nothing read: in
-- combat (the check runs out of it, at the ready check and before the pull), while the client says
-- auras are secret, without the aura API, or for a unit showing no buff at all, whose auras have not
-- reached this client.
function Compat.UnitBuffIDs(unit)
    if Compat.IsSecret(unit) or inCombat() then return nil end
    local secrets = C_Secrets and C_Secrets.ShouldAurasBeSecret
    if secrets then
        local secret = secrets()
        if Compat.IsSecret(secret) or secret then return nil end
    end
    local get = C_UnitAuras and C_UnitAuras.GetBuffDataByIndex
    if not get then return nil end
    local ids, complete = {}, true
    for i = 1, MAX_AURAS + 1 do
        local a = get(unit, i)
        local present = Compat.IsSecret(a) or type(a) == "table"
        if not present then break end
        if i > MAX_AURAS or Compat.IsSecret(a) then
            complete = false
        else
            local id = a.spellId
            if Compat.IsSecret(id) or not tonumber(id) then complete = false else ids[#ids + 1] = id end
        end
    end
    if #ids == 0 and complete then return nil end
    return ids, complete
end

-- Whether my main hand carries a temporary enchant (an oil, a stone, a shaman's imbue), on retail:
-- true or false; nil elsewhere, in combat, or when the client keeps it secret. Only mine: nobody
-- else's temporary enchant reaches this client (issue #187).
function Compat.MainHandTempEnchant()
    if not (GuildOS.Client.isRetail and GetWeaponEnchantInfo) or inCombat() then return nil end
    local has = GetWeaponEnchantInfo()
    if Compat.IsSecret(has) then return nil end
    return has and true or false
end

----------------------------------------------------------------------
-- Retail: Mythic+ and the Great Vault (issue #187)
----------------------------------------------------------------------

-- Ask the client for this season's Mythic+ data; CHALLENGE_MODE_MAPS_UPDATE says it has arrived.
function Compat.RequestMythicPlus()
    if GuildOS.Client.isRetail and C_MythicPlus and C_MythicPlus.RequestMapInfo then C_MythicPlus.RequestMapInfo() end
end

-- My Mythic+ this season, on retail: { rating, key = { map, level } }, the key left out when I hold
-- none. Nil elsewhere, or when the client cannot say or keeps any of it secret, so a guildmate keeps
-- what I sent before rather than a wrong answer (issue #187).
function Compat.MythicPlus()
    if not GuildOS.Client.isRetail then return nil end
    local CM, MP = C_ChallengeMode, C_MythicPlus
    local rating = CM and CM.GetOverallDungeonScore and CM.GetOverallDungeonScore()
    if Compat.IsSecret(rating) or not tonumber(rating) then return nil end
    local map = MP and MP.GetOwnedKeystoneChallengeMapID and MP.GetOwnedKeystoneChallengeMapID()
    local level = MP and MP.GetOwnedKeystoneLevel and MP.GetOwnedKeystoneLevel()
    if Compat.IsSecret(map, level) then return nil end
    local out = { rating = math.floor(tonumber(rating) + 0.5) }
    map, level = tonumber(map), tonumber(level)
    if map and level and map > 0 and level > 0 then out.key = { map = map, level = level } end
    return out
end

-- A Mythic+ dungeon's name in the reader's language, from its challenge map id; nil when unknown.
function Compat.ChallengeMapName(map)
    local get = C_ChallengeMode and C_ChallengeMode.GetMapUIInfo
    if not (get and tonumber(map)) then return nil end
    local name = get(tonumber(map))
    if Compat.IsSecret(name) or type(name) ~= "string" or name == "" then return nil end
    return name
end

-- The colour the game gives a Mythic+ rating, as r, g, b; nil when the client cannot say.
function Compat.RatingColor(score)
    local get = C_ChallengeMode and C_ChallengeMode.GetDungeonScoreRarityColor
    if not (get and tonumber(score)) then return nil end
    local c = get(tonumber(score))
    if Compat.IsSecret(c) or type(c) ~= "table" or Compat.IsSecret(c.r, c.g, c.b) or not tonumber(c.r) then return nil end
    return c.r, c.g, c.b
end

-- The Great Vault's rows by Enum.WeeklyRewardChestThresholdType, with 12.1.5's numbers for a client
-- that does not name them. The world row is the delves' (a delve tier is its level).
local VAULT_TYPES = { Raid = { "raid", 3 }, Activities = { "dungeon", 1 }, World = { "world", 6 } }

-- My Great Vault this week, on retail: one { row, progress, threshold, level } per slot of the raid,
-- dungeon and world rows. Nil elsewhere, before the client has the activities (WEEKLY_REWARDS_UPDATE),
-- or when it keeps any of them secret (issue #187).
function Compat.WeeklyActivities()
    local get = GuildOS.Client.isRetail and C_WeeklyRewards and C_WeeklyRewards.GetActivities
    if not get then return nil end
    local enum = Enum and Enum.WeeklyRewardChestThresholdType or {}
    local rowOf = {}
    for name, v in pairs(VAULT_TYPES) do rowOf[tonumber(enum[name]) or v[2]] = v[1] end
    local list = get()
    if Compat.IsSecret(list) or type(list) ~= "table" then return nil end
    local out = {}
    for _, a in ipairs(list) do
        if Compat.IsSecret(a) or type(a) ~= "table" then return nil end
        if Compat.IsSecret(a.type, a.progress, a.threshold, a.level) then return nil end
        local row = rowOf[a.type]
        if row then
            out[#out + 1] = { row = row, progress = tonumber(a.progress) or 0, threshold = tonumber(a.threshold) or 0,
                              level = tonumber(a.level) or 0 }
        end
    end
    return #out > 0 and out or nil
end

-- When this week began, by the server's clock: the weekly reset this client's region had last. Nil
-- where the client cannot say (issue #187). The Great Vault's week, which is the game's own, so it is
-- asked of the client; RaidTracker:WeekStart(n) is the lockout week from the region table, which the
-- site shares and the self-test holds against this client (guildos-web#199).
function Compat.WeekStart()
    local get = C_DateAndTime and C_DateAndTime.GetWeeklyResetStartTime
    local at = get and get()
    if Compat.IsSecret(at) then return nil end
    return tonumber(at)
end

function Compat.GetContainerNumSlots(bag)
    if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) or 0 end
    if GetContainerNumSlots then return GetContainerNumSlots(bag) or 0 end
    return 0
end

function Compat.GetContainerItemLink(bag, slot)
    if C_Container and C_Container.GetContainerItemLink then return C_Container.GetContainerItemLink(bag, slot) end
    if GetContainerItemLink then return GetContainerItemLink(bag, slot) end
end

-- The namespaced table ({ itemID, hyperlink, ... }), built from the old global's
-- returns when that is all the client has.
function Compat.GetContainerItemInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then return C_Container.GetContainerItemInfo(bag, slot) end
    if GetContainerItemInfo then
        local icon, count, locked, quality, readable, lootable, link, filtered, noValue, itemID = GetContainerItemInfo(bag, slot)
        if not link then return nil end
        return { iconFileID = icon, stackCount = count, isLocked = locked, quality = quality, isReadable = readable,
                 hasLoot = lootable, hyperlink = link, isFiltered = filtered, hasNoValue = noValue,
                 itemID = itemID or tonumber(link:match("item:(%d+)")) }
    end
end

function Compat.UseContainerItem(bag, slot)
    if C_Container and C_Container.UseContainerItem then return C_Container.UseContainerItem(bag, slot) end
    if UseContainerItem then return UseContainerItem(bag, slot) end
end

----------------------------------------------------------------------
-- The Encounter Journal (retail, issue #185)
----------------------------------------------------------------------

-- A raid's loot as the Encounter Journal lists it: { { itemID, name, link, encounterID, boss } },
-- every class's, plus the raid's name and whether every row had its name yet (the journal fills a list
-- in as its data arrives, EJ_LOOT_DATA_RECIEVED). The journal's selection is the player's too: nothing
-- is read while it is open ("busy"), and its class and slot filters and the instance it last showed are
-- put back after. Nil on a client without the journal (Forever's has none of these).
function Compat.JournalLoot(journalInstanceID)
    local J = C_EncounterJournal
    if not (EJ_SelectInstance and EJ_GetNumLoot and J and J.GetLootInfoByIndex) then return nil end
    local open = EncounterJournal and EncounterJournal.IsShown and EncounterJournal:IsShown()
    if open then return nil, "busy" end
    local prevClass, prevSpec
    if EJ_GetLootFilter then prevClass, prevSpec = EJ_GetLootFilter() end
    local prevSlot = J.GetSlotFilter and J.GetSlotFilter()
    EJ_SelectInstance(journalInstanceID)
    if EJ_SetLootFilter then EJ_SetLootFilter(0, 0) end      -- 0, 0: every class, every spec
    if J.ResetSlotFilter then J.ResetSlotFilter() end
    local raid = EJ_GetInstanceInfo and EJ_GetInstanceInfo(journalInstanceID)
    local items, complete = {}, true
    for i = 1, EJ_GetNumLoot() or 0 do
        local info = J.GetLootInfoByIndex(i)
        if info and tonumber(info.itemID) then
            if not info.name then complete = false end
            items[#items + 1] = {
                itemID = info.itemID, name = info.name, link = info.link, encounterID = info.encounterID,
                boss = info.encounterID and EJ_GetEncounterInfo and EJ_GetEncounterInfo(info.encounterID) or nil,
            }
        end
    end
    if #items == 0 then complete = false end
    if EJ_SetLootFilter and prevClass then EJ_SetLootFilter(prevClass, prevSpec or 0) end
    if prevSlot and J.SetSlotFilter then J.SetSlotFilter(prevSlot) end
    local shown = EncounterJournal and EncounterJournal.instanceID
    if shown then
        EJ_SelectInstance(shown)
        if EncounterJournal.encounterID and EJ_SelectEncounter then EJ_SelectEncounter(EncounterJournal.encounterID) end
    end
    return items, complete, raid
end

----------------------------------------------------------------------
-- Trading a personal item (retail, issue #185)
----------------------------------------------------------------------

-- The tooltip line that says how long an item can still be traded (Enum.TooltipDataLineType, 36 in
-- 12.1.5's documentation).
local TRADE_TIME_LINE = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.TradeTimeRemaining or 36
local TRADE_SLOTS = 6   -- MAX_TRADE_ITEMS is 7: the last slot is "will not be traded"

-- Lua patterns that read a duration format ("%d |4hour:hours;") back: each grammatical form, the
-- longest first, then the format as written. Lower case, as the text is read lower case.
local function durationPatterns(fmt)
    if type(fmt) ~= "string" or fmt == "" then return {} end
    local function pattern(s)
        local escaped = s:lower():gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
        return (escaped:gsub("%%%%d", "(%%d+)"))
    end
    local out = {}
    local pre, forms, post = fmt:match("^(.-)|4([^;]*);(.*)$")
    if pre then
        local list = {}
        for f in forms:gmatch("[^:]+") do list[#list + 1] = f end
        table.sort(list, function(a, b) return #a > #b end)
        for _, f in ipairs(list) do out[#out + 1] = pattern(pre .. f .. post) end
    end
    out[#out + 1] = pattern(fmt)
    return out
end

-- The seconds a trade-time line names, read with the client's own duration strings, so in any language:
-- "... for the next 1 hour 52 min." Nil when no part of it can be read.
local DURATIONS = {
    { 3600, { "INT_SPELL_DURATION_HOURS", "D_HOURS" } },
    { 60,   { "INT_SPELL_DURATION_MIN", "D_MINUTES" } },
    { 1,    { "INT_SPELL_DURATION_SEC", "D_SECONDS" } },
}
function Compat.TradeSeconds(text)
    if type(text) ~= "string" then return nil end
    text = text:lower()
    local total, found = 0, false
    for _, unit in ipairs(DURATIONS) do
        local done = false
        for _, global in ipairs(unit[2]) do
            for _, pat in ipairs(durationPatterns(_G[global])) do
                local n = tonumber(text:match(pat))
                if n then total, found, done = total + n * unit[1], true, true break end
            end
            if done then break end
        end
    end
    return found and total or nil
end

-- How long an item in my bags can still be traded: "timed", with the seconds when the line can be read
-- and the line itself; "free" when the item is not bound at all; "bound" when it can no longer be
-- traded. Nil on a client without the retail tooltip data, or for a slot with nothing in it. A personal
-- item's trade window is only on its tooltip, a line of type TradeTimeRemaining.
function Compat.TradeTimeLeft(bag, slot)
    local info = Compat.GetContainerItemInfo(bag, slot)
    if not info or Compat.IsSecret(info.isBound) then return nil end
    if not info.isBound then return "free" end
    local getter = C_TooltipInfo and C_TooltipInfo.GetBagItem
    local data = getter and getter(bag, slot)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    for _, line in ipairs(data.lines) do
        if not Compat.IsSecret(line.type) and line.type == TRADE_TIME_LINE then
            local text = line.leftText
            if Compat.IsSecret(text) or type(text) ~= "string" then return "timed" end
            return "timed", Compat.TradeSeconds(text), text
        end
    end
    return "bound"
end

-- Open a trade with a nearby player by name; false when the client has no way to (craft orders, #389).
-- InitiateTrade takes a unit: the player targeted, or one in the group (by name). For anyone else
-- it does nothing, so the caller falls back to a whisper.
function Compat.InitiateTrade(name)
    if not (InitiateTrade and type(name) == "string") then return false end
    local short = name:match("^([^-]+)") or name
    local unit
    local target = UnitName and UnitName("target")
    if target and not Compat.IsSecret(target) and (target == name or target == short) then
        unit = "target"
    elseif UnitExists and UnitExists(name) then
        unit = name
    end
    if not unit then return false end
    return pcall(InitiateTrade, unit) and true or false
end

-- Whether a group member is near enough to trade with (the game's distance 2, some 11 yards): true or false, nil
-- when the client does not say. Not asked in combat, where the game refuses the question to addons.
function Compat.InTradeRange(unit)
    if not CheckInteractDistance or (InCombatLockdown and InCombatLockdown()) then return nil end
    local ok, near = pcall(CheckInteractDistance, unit, 2)
    if not ok or Compat.IsSecret(near) then return nil end
    return near and true or false
end

-- Who the open trade window is with: name and realm (nil realm: this one), or nothing when the client
-- does not say or keeps it secret.
function Compat.TradePartner()
    local name, realm = UnitName("NPC")
    if Compat.IsSecret(name, realm) or type(name) ~= "string" or name == "" then return nil end
    return name, realm
end

-- Whether the game's trade window is on screen; nil when this client has none to ask.
function Compat.TradeWindowShown()
    if not (TradeFrame and TradeFrame.IsShown) then return nil end
    return TradeFrame:IsShown() and true or false
end

-- The links of what I have put in the trade window, slot by slot.
function Compat.TradeItemLinks()
    local out = {}
    if not GetTradePlayerItemLink then return out end
    for i = 1, TRADE_SLOTS do
        local link = GetTradePlayerItemLink(i)
        if type(link) == "string" and not Compat.IsSecret(link) then out[#out + 1] = link end
    end
    return out
end

-- The links of what the other player has put in the trade window, slot by slot (craft orders, #389).
function Compat.TradeTargetItemLinks()
    local out = {}
    if not GetTradeTargetItemLink then return out end
    for i = 1, TRADE_SLOTS do
        local link = GetTradeTargetItemLink(i)
        if type(link) == "string" and not Compat.IsSecret(link) then out[#out + 1] = link end
    end
    return out
end

-- The trade slots I have not filled yet, in order.
function Compat.TradeFreeSlots()
    local out = {}
    if not GetTradePlayerItemLink then return out end
    for i = 1, TRADE_SLOTS do
        if not GetTradePlayerItemLink(i) then out[#out + 1] = i end
    end
    return out
end

-- Drop what the cursor holds into my trade slot `i`.
function Compat.ClickTradeButton(i)
    if ClickTradeButton then ClickTradeButton(i) end
end

-- The money I put in the trade window, in copper (no more than I have).
function Compat.SetTradeMoney(copper)
    copper = math.min(tonumber(copper) or 0, Compat.PlayerMoney())
    if SetTradeMoney and copper > 0 then SetTradeMoney(copper) end
end

----------------------------------------------------------------------
-- Bags and mail (craft orders, issue #389)
----------------------------------------------------------------------
-- The bags a player carries: the backpack, the four bags and, on retail, the reagent bag.
function Compat.BagIDs()
    local last = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4)
    local out = {}
    for b = 0, last do out[#out + 1] = b end
    return out
end

function Compat.PickupContainerItem(bag, slot)
    if C_Container and C_Container.PickupContainerItem then return C_Container.PickupContainerItem(bag, slot) end
    if PickupContainerItem then return PickupContainerItem(bag, slot) end
end

function Compat.SplitContainerItem(bag, slot, count)
    if C_Container and C_Container.SplitContainerItem then return C_Container.SplitContainerItem(bag, slot, count) end
    if SplitContainerItem then return SplitContainerItem(bag, slot, count) end
end

-- How many attachments a sent mail takes (12 on every client today).
function Compat.MailAttachMax()
    return tonumber(ATTACHMENTS_MAX_SEND) or 12
end

-- The attachment slots of the mail being written that are still empty, in order.
function Compat.MailFreeSlots()
    local out = {}
    for i = 1, Compat.MailAttachMax() do
        local name = GetSendMailItem and GetSendMailItem(i)
        if not name then out[#out + 1] = i end
    end
    return out
end

-- Drop what the cursor holds into attachment slot `i` of the mail being written.
function Compat.ClickSendMailItemButton(i)
    if ClickSendMailItemButton then ClickSendMailItemButton(i) end
end

-- Whether the mailbox shows the "Send Mail" page.
function Compat.SendMailShown()
    return SendMailFrame and SendMailFrame:IsShown() and true or false
end

-- Turn the mailbox to its "Send Mail" page.
function Compat.ShowSendMail()
    if MailFrameTab_OnClick and MailFrameTab2 then MailFrameTab_OnClick(MailFrameTab2, 2) end
end

-- The recipient and subject of the mail being written, and the money it sends (no more than I have).
function Compat.FillSendMail(to, subject, copper)
    if SendMailNameEditBox and to then SendMailNameEditBox:SetText(to) end
    if SendMailSubjectEditBox and subject then SendMailSubjectEditBox:SetText(subject) end
    copper = math.min(tonumber(copper) or 0, Compat.PlayerMoney())
    if copper > 0 then
        -- "Send Money", never C.O.D.: the send reads the money field and charges it on delivery
        -- when the C.O.D. button is the one checked.
        if SendMailRadioButton_OnClick then pcall(SendMailRadioButton_OnClick, 1) end
        if SendMailMoney and MoneyInputFrame_SetCopper then MoneyInputFrame_SetCopper(SendMailMoney, copper) end
    end
end

-- Call fn(recipient, subject) each time the game sends a mail.
function Compat.HookSendMail(fn)
    if SendMail and hooksecurefunc then hooksecurefunc("SendMail", function(to, subject) fn(to, subject) end) end
end

-- Whether a UI_INFO_MESSAGE says a trade has just gone through ("Trade complete.").
function Compat.IsTradeComplete(messageType, message)
    if Compat.IsSecret(messageType, message) then return false end
    if LE_GAME_ERR_TRADE_COMPLETE ~= nil and messageType == LE_GAME_ERR_TRADE_COMPLETE then return true end
    return ERR_TRADE_COMPLETE ~= nil and message == ERR_TRADE_COMPLETE
end

-- An item's equip location ("INVTYPE_HEAD"), with no item cache needed; nil when it is not worn or the
-- client cannot say.
function Compat.EquipLoc(item)
    local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    if not (instant and item) then return nil end
    local _, _, _, equipLoc = instant(item)
    if type(equipLoc) ~= "string" or equipLoc == "" then return nil end
    return equipLoc
end

-- The server's /roll low-high: the line everybody in the group sees (CHAT_MSG_SYSTEM, RANDOM_ROLL_RESULT).
-- False on a client without it.
function Compat.RandomRoll(low, high)
    if not RandomRoll then return false end
    return (pcall(RandomRoll, low, high))
end

-- Say a line in a chat channel: retail's C_ChatInfo.SendChatMessage, else the global. Nothing while the
-- client holds chat in lockdown (Midnight, during an encounter); returns whether it went.
function Compat.SendChatMessage(text, chatType)
    if Compat.IsSecret(text) or (Compat.InChatLockdown and Compat.InChatLockdown()) then return false end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false end
    return (pcall(send, text, chatType))
end

-- Whisper one line to `target`, as a click of the player sends it (issue #403). Nothing in a chat lockdown;
-- returns whether it went. The target's "No player named" line is the caller's to note (NoteWhisper).
function Compat.SendWhisper(text, target)
    if not target or target == "" or Compat.IsSecret(text) then return false end
    if Compat.InChatLockdown and Compat.InChatLockdown() then return false end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false end
    return (pcall(send, text, "WHISPER", nil, target))
end

-- Lets `fn` hide lines of a chat event from every chat frame: retail moved the filter to ChatFrameUtil, and
-- the global is a deprecation fallback there. False on a client with neither.
function Compat.AddChatFilter(event, fn)
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
    if not add then return false end
    add(event, fn)
    return true
end

-- Takes off a filter Compat.AddChatFilter put on. Whether the client had a way to.
function Compat.RemoveChatFilter(event, fn)
    local remove = (ChatFrameUtil and ChatFrameUtil.RemoveMessageEventFilter) or ChatFrame_RemoveMessageEventFilter
    if not remove then return false end
    remove(event, fn)
    return true
end

-- The game's right-click menu on a player's name: their unit frame (target, party, raid), a name clicked in chat
-- (the FRIEND menu, whispers included) and the guild/community roster. An addon's entry goes in only through
-- Menu.ModifyMenu (retail 11.0 and the Classic clients rebuilt on its menu system), which runs the addon's code
-- when the menu opens and keeps it out of the menu's own secure buttons. The older menus (UnitPopup on
-- UIDropDownMenu) take an entry only by hooking them, and that hook is what tainted the game's own invite and
-- whisper buttons before (Recruitment:HookChatInvite's note): on a client without Menu.ModifyMenu nothing is added,
-- and the same action stays on the addon's own buttons and its slash command.
--
-- `entryFor(name)` is asked each time one of these menus opens, with the player's whole name (WoW: Forever's
-- "First Surname", "Name-Realm" for another realm elsewhere; never this character); it returns nil to add nothing,
-- or { title = text, items = { { text = text, func = fn }, ... } }: one entry `title` with a submenu of `items`.
-- True when the menus took it.
Compat.PLAYER_MENUS = { "MENU_UNIT_PLAYER", "MENU_UNIT_FRIEND", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER",
                        "MENU_UNIT_COMMUNITIES_WOW_MEMBER", "MENU_UNIT_COMMUNITIES_GUILD_MEMBER" }

-- The whole name a menu's context names: its unit's (Compat.UnitWholeName) when it has one, else its name and
-- server; nil when it is secret, missing, or this character.
function Compat.MenuPlayerName(ctx)
    if type(ctx) ~= "table" then return nil end
    local name, realm
    if type(ctx.unit) == "string" and not Compat.IsSecret(ctx.unit) then name, realm = Compat.UnitWholeName(ctx.unit) end
    if not name then name, realm = ctx.name, ctx.server end
    if type(name) ~= "string" or name == "" or Compat.IsSecret(name, realm) then return nil end
    if GuildOS.Client.has.surnames then
        name = GuildOS:SenderName(name) or name
    elseif type(realm) == "string" and realm ~= "" and not name:find("-", 1, true)
           and realm:gsub("[%s%-']", ""):lower() ~= tostring(GuildOS:GetClientRealm()):gsub("[%s%-']", ""):lower() then
        -- Another realm's player: "Name-Realm", as the member key spells it (retail's realm without its spaces).
        name = GuildOS:GetPlayerKey(name, realm) or name
    end
    if GuildOS:IsMySender(name) then return nil end
    return name
end

function Compat.ModifyPlayerMenus(entryFor)
    local M = rawget(_G, "Menu")
    if type(entryFor) ~= "function" or type(M) ~= "table" or type(M.ModifyMenu) ~= "function" then return false end
    local function modify(_, root, ctx)
        local ok, spec = pcall(entryFor, Compat.MenuPlayerName(ctx))
        if not ok or type(spec) ~= "table" or type(spec.items) ~= "table" or #spec.items == 0 then return end
        root:CreateDivider()
        local sub = root:CreateButton(spec.title)
        for _, item in ipairs(spec.items) do
            local func, check = item.func, item.check
            if check and sub.CreateCheckbox then
                sub:CreateCheckbox(item.text, function() return check.get() end,
                    function() GuildOS:SafeCall(check.set, not check.get()) end)
            elseif not check then
                sub:CreateButton(item.text, function() GuildOS:SafeCall(func) end)
            end
        end
    end
    local took = false
    for _, tag in ipairs(Compat.PLAYER_MENUS) do
        if pcall(M.ModifyMenu, tag, modify) then took = true end
    end
    return took
end

-- The addon's own small menus (the roster's right-click, the finder's chips, the raiders' ranks, the family's Send;
-- #538). Where the client has the game's Menu system (MenuUtil: retail 11, WoW: Forever's retail-style UI) the menu
-- is one of its context menus, made for this opening and thrown away; where it has not, the addon's own menu
-- (UI:ShowContextMenu, frames of its own). Never the old shared UIDropDownMenu lists (DropDownList1,
-- UIDROPDOWNMENU_OPEN_MENU, UIDROPDOWNMENU_MENU_LEVEL...): they are global and the game's own unit menus use them
-- too; an addon's Initialize / ToggleDropDownMenu taints them, as an addon's StaticPopup did the popups (#315), and
-- a later secure use of them is blocked, blamed on whoever touched them last.
--
-- `drawMenu(add)` is asked each time the menu is drawn and calls add(entry) for each line, in order:
--   { text, title = true }                      a heading
--   { divider = true }                          a dividing line (never first or last, never two in a row)
--   { text, func }                              a button (no func: a line that only closes, "Cancel")
--   { text, func, checked = bool|fn, radio?, keepOpen? }   a tick (a radio with `radio`): `checked` read at each
--     draw, func on a click; `keepOpen` leaves the menu open (the tick redrawn)
-- `name` names the menu (kept for the callers; the addon's own menu is one shared frame); `anchor` a frame or
-- "cursor" (the addon's own menu only: the game's context menu opens at the cursor). True when a menu opened.
local function checkedOf(e)
    local c = e.checked
    if type(c) == "function" then c = c() end
    return c and true or false
end
--- The entries `drawMenu(add)` gives, in order, with its dividers tidied: none first or last, never two in a row (a
--- section that drew nothing leaves no empty fence). Non-tables are dropped. Pure but for drawMenu.
function Compat.MenuEntries(drawMenu)
    local out = {}
    drawMenu(function(e)
        if type(e) ~= "table" then return end
        if e.divider and (#out == 0 or out[#out].divider) then return end
        out[#out + 1] = e
    end)
    if #out > 0 and out[#out].divider then out[#out] = nil end
    return out
end

function Compat.ShowMenu(_name, anchor, drawMenu, x, y)
    if type(drawMenu) ~= "function" then return false end
    local MU = rawget(_G, "MenuUtil")
    if type(MU) == "table" and type(MU.CreateContextMenu) == "function" then
        local resp = rawget(_G, "MenuResponse")
        local owner = type(anchor) == "table" and anchor or UIParent
        local ok = pcall(MU.CreateContextMenu, owner, function(_, root)
            for _, e in ipairs(Compat.MenuEntries(drawMenu)) do
                if e.divider then
                    if root.CreateDivider then root:CreateDivider() end
                elseif e.title then
                    root:CreateTitle(e.text)
                elseif e.checked ~= nil then
                    local function isOn() return checkedOf(e) end
                    local function click()
                        if e.func then GuildOS:SafeCall(e.func) end
                        if resp then return e.keepOpen and resp.Refresh or resp.Close end
                    end
                    if e.radio and root.CreateRadio then root:CreateRadio(e.text, isOn, click)
                    else root:CreateCheckbox(e.text, isOn, click) end
                else
                    local func = e.func
                    root:CreateButton(e.text, function() if func then GuildOS:SafeCall(func) end end)
                end
            end
        end)
        if ok then return true end
    end
    -- No Menu system: the addon's own menu (UI/Helpers.lua), never the game's UIDropDownMenu (#538).
    local UI = rawget(GuildOS, "UI")
    if type(UI) == "table" and type(UI.ShowContextMenu) == "function" then
        local ok, shown = pcall(UI.ShowContextMenu, UI, anchor, drawMenu, x, y)
        return ok and shown and true or false
    end
    return false
end

-- Does a chat frame show a message group ("GUILD")? Retail moved the check to ChatFrameUtil; a client with
-- neither is read from the frame's own list (issue #344).
function Compat.ChatFrameShows(frame, group)
    if not frame then return false end
    local has = (ChatFrameUtil and ChatFrameUtil.ContainsMessageGroup) or ChatFrame_ContainsMessageGroup
    if has then
        local ok, yes = pcall(has, frame, group)
        return ok and yes and true or false
    end
    for _, g in ipairs(frame.messageTypeList or {}) do
        if g == group then return true end
    end
    return false
end

-- A line in a custom channel by its number. The game takes it only from a key press, so this is only ever
-- called from one (issue #348). Nothing in a chat lockdown.
function Compat.SendChannelMessage(text, index)
    if not index or index == 0 or Compat.IsSecret(text) then return false end
    if Compat.InChatLockdown and Compat.InChatLockdown() then return false end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false end
    return (pcall(send, text, "CHANNEL", nil, index))
end

-- Join a channel with a password without the client saving it for the next login (issue #348).
function Compat.JoinPrivateChannel(name, password)
    local join = JoinTemporaryChannel or JoinChannelByName
    if not join or not name then return false end
    return (pcall(join, name, password))
end

-- The game's own password box (CHAT_CHANNEL_PASSWORD) when it asks for channel `name`, closed. Never another channel's
-- box: a player's own channel keeps it. Only reads the box (which one it is, its channel) and closes it with the game's
-- StaticPopup_Hide; nothing of the shared popup frames is written here (#315). True when one was closed.
function Compat.HideChannelPasswordBox(name)
    if type(name) ~= "string" or name == "" or type(StaticPopup_Visible) ~= "function"
        or type(StaticPopup_Hide) ~= "function" then
        return false
    end
    local ok, frameName, dialog = pcall(StaticPopup_Visible, "CHAT_CHANNEL_PASSWORD")
    if not ok or not frameName then return false end
    if type(dialog) ~= "table" then dialog = type(frameName) == "string" and _G[frameName] or nil end
    local data = type(dialog) == "table" and dialog.data
    if type(data) ~= "string" or Compat.IsSecret(data) or data:lower() ~= name:lower() then return false end
    return (pcall(StaticPopup_Hide, "CHAT_CHANNEL_PASSWORD", data))
end

-- Take a channel out of every chat frame that lists it, so its lines never print there (issue #348).
function Compat.RemoveChannelFromFrames(name)
    local remove = (ChatFrameUtil and ChatFrameUtil.RemoveChannel) or ChatFrame_RemoveChannel
    if not remove or not GetChatWindowChannels or not name then return 0 end
    local n = 0
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local frame = _G["ChatFrame" .. i]
        local list = { GetChatWindowChannels(i) }
        for j = 1, #list, 2 do
            if type(list[j]) == "string" and list[j]:lower() == name:lower() and frame then
                if pcall(remove, frame, list[j]) then n = n + 1 end
            end
        end
    end
    return n
end

-- When the player (a chat box, a macro) or an addon last sent a chat line (Compat.OwnChannelThrottle, #466): the
-- game's "too fast" after one of those is never taken for ours.
local function clockNowTyped() return (GetTime and GetTime()) or 0 end
local chatLinesWatched = false
function Compat.WatchChatLines()
    if chatLinesWatched or not hooksecurefunc then return end
    chatLinesWatched = true
    local function mark() Compat._typedAt = clockNowTyped() end
    if type(SendChatMessage) == "function" then pcall(hooksecurefunc, "SendChatMessage", mark) end
    if type(C_ChatInfo) == "table" and type(C_ChatInfo.SendChatMessage) == "function" then
        pcall(hooksecurefunc, C_ChatInfo, "SendChatMessage", mark)
    end
end

-- `fn(chatType, text)` for every line the player sends from a chat box, called inside the key press that
-- sends it (a post-hook of the box's ParseText), which is what lets `fn` post to a channel. Patch 1.15.9 and
-- retail 11 moved ParseText onto each box; older clients have the global (issue #348).
function Compat.HookChatSend(fn)
    Compat.WatchChatLines()
    local function onParse(box, send)
        -- 1 from the game's own SendText; a client that passes true sends too (issue #431).
        if (send ~= 1 and send ~= true) or not box or not box.GetAttribute then return end
        Compat._typedAt = clockNowTyped()
        local chatType, text = box:GetAttribute("chatType"), box:GetText()
        if Compat.IsSecret(chatType, text) then return end
        if type(text) == "string" and text:match("%S") then fn(chatType, text) end
    end
    if ChatFrame1EditBox and ChatFrame1EditBox.ParseText then
        local hooked = {}
        local function hookBox(box)
            if box and box.ParseText and not hooked[box] then
                hooked[box] = true
                hooksecurefunc(box, "ParseText", onParse)
            end
        end
        local function hookAll()
            for i = 1, (NUM_CHAT_WINDOWS or 10) do
                hookBox(_G["ChatFrame" .. i .. "EditBox"])
            end
            -- The temporary windows (a whisper popped out) have boxes of their own, made later.
            for _, name in ipairs(type(CHAT_FRAMES) == "table" and CHAT_FRAMES or {}) do
                hookBox(_G[tostring(name) .. "EditBox"])
            end
        end
        hookAll()
        if type(FCF_OpenTemporaryWindow) == "function" then
            hooksecurefunc("FCF_OpenTemporaryWindow", hookAll)
        end
        return next(hooked) ~= nil
    end
    if ChatEdit_ParseText then
        hooksecurefunc("ChatEdit_ParseText", onParse)
        return true
    end
    return false
end

-- Hand `frame` a chat event as if the game had sent it, through the frame's own handler, so the line is
-- drawn exactly as the game draws that event (issue #348). False when the frame has no handler or it errored.
function Compat.ReplayChatEvent(frame, event, ...)
    if not frame then return false end
    local handler = ChatFrame_MessageEventHandler
    if type(handler) ~= "function" and frame.GetScript then handler = frame:GetScript("OnEvent") end
    if type(handler) ~= "function" then return false end
    return (pcall(handler, frame, event, ...))
end

-- Whether the player's chat names guild speakers in their class colour (the chat settings' own switch).
function Compat.GuildChatByClass()
    local info = type(ChatTypeInfo) == "table" and ChatTypeInfo.GUILD
    if type(info) ~= "table" then return false end
    if type(Chat_ShouldColorChatByClass) == "function" then
        local ok, yes = pcall(Chat_ShouldColorChatByClass, info)
        if ok then return yes and true or false end
    end
    return info.colorNameByClass and true or false
end

-- The clock the player's chat puts in front of a line ("20:15 "), or "" when their settings show none.
function Compat.ChatTimestamp()
    local get = (type(ChatFrameUtil) == "table" and ChatFrameUtil.GetTimestampFormat) or GetChatTimestampFormat
    local fmt = CHAT_TIMESTAMP_FORMAT
    if type(get) == "function" then
        local ok, f = pcall(get)
        if ok then fmt = f end
    end
    if type(fmt) ~= "string" or fmt == "" or fmt == "none" then return "" end
    local ok, text = pcall(BetterDate or date, fmt, time())
    return ok and type(text) == "string" and text or ""
end

-- The spelling the ignore list is compared in: the roster's whole name ("Ana Lima" on WoW: Forever, out of a chat
-- "Ana-Lima"), without this client's own realm elsewhere, lower-case. Chat and the ignore list do not write a name
-- the same way, so the game's own answer alone missed allied speakers on the list (#705).
local function ignoreForm(name)
    if type(name) ~= "string" then return nil end
    local n = GuildOS.SenderName and GuildOS:SenderName(name) or name
    if not (GuildOS.Client and GuildOS.Client.has and GuildOS.Client.has.surnames) then
        local base, realm = n:match("^([^-]+)%-(.+)$")
        local mine = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName())
        if base and type(mine) == "string" and realm:gsub("%s", ""):lower() == mine:gsub("%s", ""):lower() then n = base end
    end
    return (n:gsub("^%s+", ""):gsub("%s+$", "")):lower()
end
Compat.IgnoreForm = ignoreForm

-- Is `name` on the player's ignore list? C_FriendList where it exists, the old global elsewhere (issue #344). The
-- game is asked for the name as chat gave it and as the roster writes it; then the list itself is read and each
-- entry compared in one spelling (#705). On WoW: Forever an entry of a first name alone matches that first name.
function Compat.IsIgnored(name)
    if type(name) ~= "string" or name == "" or Compat.IsSecret(name) then return false end
    local FL = C_FriendList
    local is = (FL and FL.IsIgnored) or IsIgnored
    if is then
        local ok, yes = pcall(is, name)
        if ok and yes then return true end
        local whole = GuildOS.SenderName and GuildOS:SenderName(name)
        if type(whole) == "string" and whole ~= name then
            ok, yes = pcall(is, whole)
            if ok and yes then return true end
        end
    end
    local count = (FL and FL.GetNumIgnores) or GetNumIgnores
    local nameOf = (FL and FL.GetIgnoreName) or GetIgnoreName
    if not (count and nameOf) then return false end
    local okN, n = pcall(count)
    if not okN or type(n) ~= "number" or Compat.IsSecret(n) then return false end
    local want = ignoreForm(name)
    if not want or want == "" then return false end
    local first = GuildOS.Client and GuildOS.Client.has and GuildOS.Client.has.surnames and want:match("^(%S+) ")
    for i = 1, math.min(n, 100) do
        local okE, entry = pcall(nameOf, i)
        if okE and type(entry) == "string" and entry ~= "" and not Compat.IsSecret(entry) then
            local got = ignoreForm(entry)
            if got == want or (first and got == first) then return true end
        end
    end
    return false
end

----------------------------------------------------------------------
-- Talents and skill lines (issue #10)
-- nil, "no-api" when the client has no such function, so own-character
-- collection leaves the field out instead of raising.
----------------------------------------------------------------------

function Compat.GetNumTalentTabs(isInspect)
    if not GetNumTalentTabs then return nil, "no-api" end
    if isInspect == nil then return GetNumTalentTabs() end
    return GetNumTalentTabs(isInspect)
end

function Compat.GetNumTalents(tab, isInspect)
    if not GetNumTalents then return nil, "no-api" end
    return GetNumTalents(tab, isInspect)
end

function Compat.GetTalentInfo(tab, index, isInspect)
    if not GetTalentInfo then return nil end
    return GetTalentInfo(tab, index, isInspect)
end

-- Invite somebody to the group. The retail client moved it to C_PartyInfo and dropped
-- the globals; WoW: Forever has only C_PartyInfo, and its own /invite uses it (issue #43).
function Compat.InviteUnit(name)
    if C_PartyInfo and C_PartyInfo.InviteUnit then return C_PartyInfo.InviteUnit(name) end
    if InviteUnit then return InviteUnit(name) end
    if InviteByName then return InviteByName(name) end
end

-- An instance's name in the player's own language, by its map id, or nil where the client does not
-- know the instance (issue #341). Never a secret value: it is shown and compared.
function Compat.InstanceName(mapID)
    if not GetRealZoneText or type(mapID) ~= "number" then return nil end
    local ok, name = pcall(GetRealZoneText, mapID)
    if ok and type(name) == "string" and name ~= "" and not Compat.IsSecret(name) then return name end
    return nil
end

-- Whether the client has this texture file. A path it does not have draws a green square, so art
-- that is only a guess at the client's files is drawn when this answers true and never otherwise:
-- with no way to ask, the answer is no (issue #341).
function Compat.TextureExists(path)
    if not GetFileIDFromPath or type(path) ~= "string" then return false end
    local ok, id = pcall(GetFileIDFromPath, path)
    return ok and type(id) == "number" and id > 0
end

-- Who is in my party or raid besides me, as a set of player keys, and how many of us there are (1
-- alone). A member whose name the client will not tell yet is counted and not named. On WoW: Forever
-- nobody has seen whether a unit's name carries the surname, joined or in the realm's slot (issue
-- #48), so each member is also there under "~" and their first name, for Compat.InGroup (issue #341).
function Compat.GroupRoster()
    local members, count = {}, 1
    local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    if n <= 1 then return members, count end
    local raid = IsInRaid and IsInRaid()
    local surnames = GuildOS.Client.has.surnames
    local me = Compat.PlayerName()
    count = n
    for i = 1, raid and n or (n - 1) do
        local whole, realm = Compat.UnitWholeName((raid and "raid" or "party") .. i)
        if whole and whole ~= me then
            local key = GuildOS:GetPlayerKey(whole, realm or GetRealmName())
            if key then members[key] = true end
            if surnames then members["~" .. (whole:match("^%S+") or whole)] = true end
        end
    end
    return members, count
end

-- Turn my party into a raid (issue #378): C_PartyInfo's where the client has it, the old global
-- otherwise. False where neither exists or the game refuses.
function Compat.ConvertToRaid()
    local convert = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or ConvertToRaid
    if not convert then return false end
    return (pcall(convert))
end

-- Move raid member `index` into raid group `group` (1 to 8), or swap two members' groups (issue #400). Both are
-- still globals: retail 12.1.5's probe found SetRaidSubgroup, WoW: Forever's API documentation is retail's, and
-- neither moved into C_PartyInfo the way InviteUnit and ConvertToRaid did. False where the call is missing or raises.
function Compat.SetRaidSubgroup(index, group)
    if not SetRaidSubgroup then return false end
    return (pcall(SetRaidSubgroup, index, group))
end
function Compat.SwapRaidSubgroup(index1, index2)
    if not SwapRaidSubgroup then return false end
    return (pcall(SwapRaidSubgroup, index1, index2))
end
-- Whether this client can swap two raid members at all: without it a full group takes nobody, and the raid's
-- arranging plans no swap it could not make (issue #400).
function Compat.CanSwapRaidSubgroup()
    return SwapRaidSubgroup ~= nil
end

-- One of the player's group flags (UnitIsGroupLeader, UnitIsGroupAssistant), read past the Secret Values: WoW:
-- Forever and retail answer them secret when the unit's identity is restricted (docs/forever), and a secret is
-- never tested, so it counts as no. False where the call is missing or raises.
local function playerFlag(fn)
    if not fn then return false end
    local ok, v = pcall(fn, "player")
    if not ok or Compat.IsSecret(v) then return false end
    return v and true or false
end

-- Whether I lead my group (issue #400). False outside a group, and when the client keeps the answer secret.
function Compat.IsGroupLeader()
    if ((GetNumGroupMembers and GetNumGroupMembers()) or 0) == 0 then return false end
    return playerFlag(UnitIsGroupLeader)
end

-- Whether I may invite and arrange (issue #400): alone, with no group yet, the one to start it; my group's
-- leader; or a raid's assistant. A secret answer counts as no and never raises.
function Compat.IsLeaderOrAssist()
    local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    if n <= 1 then return true end
    return playerFlag(UnitIsGroupLeader) or playerFlag(UnitIsGroupAssistant)
end

-- A ready check (issue #378): the leader's or an assistant's, where the client has it.
function Compat.CanReadyCheck()
    return DoReadyCheck ~= nil
end
function Compat.DoReadyCheck()
    if not DoReadyCheck then return false end
    return (pcall(DoReadyCheck))
end

-- A role check (Raid Tools, #449): InitiateRolePoll where the client has it (it is not on every Classic build).
function Compat.CanRolePoll()
    return InitiateRolePoll ~= nil
end
function Compat.DoRolePoll()
    if not InitiateRolePoll then return false end
    return (pcall(InitiateRolePoll))
end

-- The game's own pull countdown (Raid Tools, #449): C_PartyInfo.DoCountdown where the client has it. False
-- where it is missing or refused; the caller then says the pull in chat.
function Compat.CanCountdown()
    return (C_PartyInfo and C_PartyInfo.DoCountdown) ~= nil
end
function Compat.DoCountdown(seconds)
    local fn = C_PartyInfo and C_PartyInfo.DoCountdown
    if not fn then return false end
    local ok, res = pcall(fn, seconds)
    return ok and res ~= false
end

-- A raid target mark (1 star .. 8 skull, 0 clears) on `unit` (Raid Tools, #449). False where it is missing or raises.
function Compat.SetRaidTarget(unit, index)
    if not SetRaidTarget then return false end
    return (pcall(SetRaidTarget, unit, index))
end

-- Where the player is: the instance's map id (GetInstanceInfo's eighth answer), its type and its size; nil
-- outside an instance or where the answer is secret (Raid Tools, #449).
function Compat.CurrentInstance()
    if not GetInstanceInfo then return nil end
    local ok, name, kind, _, _, maxPlayers, _, _, mapID = pcall(GetInstanceInfo)
    if not ok or Compat.IsSecret(name, kind, maxPlayers, mapID) or kind == "none" then return nil end
    return tonumber(mapID), kind, tonumber(maxPlayers)
end

-- Whether I may invite somebody: alone, the group's leader, or a raid's assistant (issue #341), read past the
-- Secret Values since issue #400.
function Compat.CanInvite()
    return Compat.IsLeaderOrAssist()
end

-- Whether the player of this key is in a roster Compat.GroupRoster gave. On WoW: Forever the first
-- name decides when the whole name does not match: a guildmate who shares it would read as there,
-- and a spot left open by mistake is worse than one closed a moment early.
function Compat.InGroup(members, key)
    if members[key] then return true end
    if not GuildOS.Client.has.surnames then return false end
    return members["~" .. (key:match("^([^%s%-]+)") or key)] == true
end

-- Remove somebody from the group: C_PartyInfo's where the client has it, the old global otherwise
-- (issue #292, as InviteUnit above).
function Compat.UninviteUnit(name)
    if C_PartyInfo and C_PartyInfo.UninviteUnit then return C_PartyInfo.UninviteUnit(name) end
    if UninviteUnit then return UninviteUnit(name) end
end

-- r, g, b, hex for an item quality: C_Item's, or the old global's, or white (issue #43).
function Compat.GetItemQualityColor(quality)
    if C_Item and C_Item.GetItemQualityColor then return C_Item.GetItemQualityColor(quality) end
    if GetItemQualityColor then return GetItemQualityColor(quality) end
    return 1, 1, 1, "ffffffff"
end

-- How many of an item the player carries: C_Item's count, or the old global's (issue #43).
function Compat.GetItemCount(item, includeBank)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(item, includeBank or false) end
    if GetItemCount then return GetItemCount(item, includeBank) end
    return 0
end

-- How many of an item I hold: in the bags, and in all with the bank (retail's reagent and warband banks too).
function Compat.ItemHoldings(itemID)
    local bags = tonumber(Compat.GetItemCount(itemID)) or 0
    local all
    if C_Item and C_Item.GetItemCount then all = C_Item.GetItemCount(itemID, true, false, true, true)
    else all = Compat.GetItemCount(itemID, true) end
    return bags, math.max(bags, tonumber(all) or 0)
end

-- A dialog's edit box. GuildOS's own dialog (GuildOS:ShowDialog, #315) keeps it at `editBox`, as
-- Anniversary's StaticPopup did; WoW: Forever's popup (the
-- retail one) at `EditBox`, behind `GetEditBox()`, with `editBox` nil (issue #49).
function Compat.PopupEditBox(dialog)
    if not dialog then return nil end
    if dialog.GetEditBox then return dialog:GetEditBox() end
    return dialog.editBox or dialog.EditBox
end

-- WoW: Forever has no talent tabs: each class is one trait tree (issue #41). Returns the
-- active tree's nodes as { {x = posX, points = ranks bought}, ... } (or the inspected unit's, by its
-- `configID`: Compat.InspectTraitConfigID, issue #756), or nil and why:
-- "no-api" on a client with no trait trees at all, "no-config" before the talents have
-- loaded or been unlocked. Anniversary never gets here: it has GetNumTalentTabs.
function Compat.TraitTreeNodes(configID)
    if not (C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetConfigInfo
            and C_Traits.GetTreeNodes and C_Traits.GetNodeInfo) then
        return nil, "no-api"
    end
    configID = configID or C_ClassTalents.GetActiveConfigID()
    local config = configID and C_Traits.GetConfigInfo(configID)
    local treeID = config and config.treeIDs and config.treeIDs[1]
    if not treeID then return nil, "no-config" end
    local nodes = {}
    for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
        local info = C_Traits.GetNodeInfo(configID, nodeID)
        if info and info.posX then
            -- The rank the node has, as the talent export reads it (issue #651): currentRank where the
            -- client fills it, else ranksPurchased. A tree read from ranksPurchased alone came out empty.
            local points = math.max(tonumber(info.currentRank) or 0, tonumber(info.ranksPurchased) or 0)
            nodes[#nodes + 1] = { x = info.posX, points = points }
        end
    end
    return nodes
end

-- The talents bought on a trait tree, as { {definitionID, rank}, ... } sorted by definitionID, only
-- the nodes with a rank (issue #399). The definitionID is the talent's own id in the game's tables,
-- which does not move when the tree is redrawn; on a choice node it is the chosen entry's. configID
-- nil reads the player's active tree; an inspect config reads the inspected unit's. Nil and why:
-- "no-api" without the trait API (or without that config), "no-config" before the tree has loaded,
-- "no-points" when nothing is bought, so a caller never publishes an empty tree it did not read.
local function traitTalents(configID)
    if not (C_Traits and C_Traits.GetConfigInfo and C_Traits.GetTreeNodes and C_Traits.GetNodeInfo
            and C_Traits.GetEntryInfo) then
        return nil, "no-api"
    end
    if configID == nil then
        if not (C_ClassTalents and C_ClassTalents.GetActiveConfigID) then return nil, "no-api" end
        configID = C_ClassTalents.GetActiveConfigID()
    end
    local config = configID and C_Traits.GetConfigInfo(configID)
    local treeID = config and config.treeIDs and config.treeIDs[1]
    if not treeID then return nil, "no-config" end
    local out = {}
    for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
        local info = C_Traits.GetNodeInfo(configID, nodeID)
        local rank = info and tonumber(info.currentRank or info.ranksPurchased) or 0
        local entryID = info and type(info.activeEntry) == "table" and info.activeEntry.entryID
        if rank > 0 and entryID then
            local entry = C_Traits.GetEntryInfo(configID, entryID)
            local def = entry and tonumber(entry.definitionID)
            if def and def > 0 then out[#out + 1] = { math.floor(def), math.floor(rank) } end
        end
    end
    if #out == 0 then return nil, "no-points" end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    return out
end

function Compat.TraitTalents(configID)
    local ok, talents, why = pcall(traitTalents, configID)
    if not ok then return nil, "error" end
    return talents, why
end

-- The config id the trait API reads an inspected unit's tree from, after INSPECT_READY. Nil on a
-- client that does not expose one: the inspect then brings no talents.
function Compat.InspectTraitConfigID()
    local consts = Constants and Constants.TraitConsts
    return consts and tonumber(consts.INSPECT_TRAIT_CONFIG_ID) or nil
end

-- A unit's spec on retail (ADR-0026), where a character has one and the client names it: the spec
-- id, its name in the reader's language and its role ("TANK", "HEALER", "DAMAGER"). "player" is
-- read directly; any other unit is read from its inspect, so it needs INSPECT_READY first. Nil
-- before there is a spec, or when the client keeps the unit's identity secret.
function Compat.SpecOf(unit)
    local S = C_SpecializationInfo
    if unit == "player" then
        local index = S and S.GetSpecialization and S.GetSpecialization()
        if Compat.IsSecret(index) or not index or index == 0 then return nil end
        local id, name, _, _, role = S.GetSpecializationInfo(index)
        if Compat.IsSecret(id, name, role) or not id or id == 0 then return nil end
        return id, name, role
    end
    local id = S and S.GetInspectSpecialization and S.GetInspectSpecialization(unit)
    if Compat.IsSecret(id) or not id or id == 0 or not GetSpecializationInfoForSpecID then return nil end
    local _, name, _, _, role = GetSpecializationInfoForSpecID(id)
    if Compat.IsSecret(name, role) then return nil end
    return id, name, role
end

-- A retail spec's name in the reader's language, from its id: a spec synced from a guildmate's
-- client arrives in theirs (issue #177). Nil when the client cannot say.
function Compat.SpecName(id)
    if not (tonumber(id) and GetSpecializationInfoForSpecID) then return nil end
    local _, name = GetSpecializationInfoForSpecID(id)
    if Compat.IsSecret(name) or type(name) ~= "string" or name == "" then return nil end
    return name
end

function Compat.GetNumSkillLines()
    if not GetNumSkillLines then return nil, "no-api" end
    return GetNumSkillLines()
end

function Compat.GetSkillLineInfo(index)
    if not GetSkillLineInfo then return nil end
    return GetSkillLineInfo(index)
end

----------------------------------------------------------------------
-- Professions on the retail tradeskill API (WoW: Forever, issue #31)
----------------------------------------------------------------------

-- The spell-book indices of the player's professions (two primaries, First Aid, Fishing,
-- Cooking, ...), nils included; nothing on a client without the API.
function Compat.GetProfessions()
    if not GetProfessions then return end
    return GetProfessions()
end

-- name, icon, rank, maxRank, numSpells, spellOffset, skillLine, ... for a GetProfessions index.
function Compat.GetProfessionInfo(index)
    if not GetProfessionInfo then return nil end
    return GetProfessionInfo(index)
end

-- Whether the player knows a spell. On Forever this answers for a recipe with the profession
-- window closed (verified 2026-09-27); C_SpellBook.IsSpellInSpellBook does not.
function Compat.IsPlayerSpell(spellID)
    if not IsPlayerSpell then return false end
    return IsPlayerSpell(spellID) and true or false
end

-- The profession window's skill line and learned recipe IDs, when it shows the player's OWN
-- profession and its data has settled. Nothing for a linked or guild view, a window still
-- loading, or a client without the API.
function Compat.TradeSkillLearned()
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo and T.GetBaseProfessionInfo) then return nil end
    if T.IsDataSourceChanging and T.IsDataSourceChanging() then return nil end
    if (T.IsTradeSkillLinked and T.IsTradeSkillLinked())
        or (T.IsTradeSkillGuild and T.IsTradeSkillGuild())
        or (T.IsTradeSkillGuildMember and T.IsTradeSkillGuildMember()) then
        return nil
    end
    local base = T.GetBaseProfessionInfo()
    local line = base and base.professionID
    if not line or line == 0 then return nil end
    local learned = {}
    for _, id in ipairs(T.GetAllRecipeIDs() or {}) do
        local info = T.GetRecipeInfo(id)
        if info and info.learned then learned[#learned + 1] = id end
    end
    return line, learned
end

-- The parent skill line a recipe belongs to (GetTradeSkillLineForRecipe returns the child
-- line, its name, then the parent), for a recipe the catalog does not know yet.
function Compat.RecipeLine(recipeID)
    local T = C_TradeSkillUI
    if not (T and T.GetTradeSkillLineForRecipe) then return nil end
    local _, _, parent = T.GetTradeSkillLineForRecipe(recipeID)
    return parent
end

-- Every guild member's primary professions as the Communities roster reports them, addon or
-- not: { { name = "First Last", lines = { skillLine, ... } }, ... }. The rank it gives is always
-- 1 on Forever and is left out. Secret fields (chat messaging lockdown) skip the member.
function Compat.GuildMemberProfessions()
    if not (C_Club and C_Club.GetGuildClubId and C_Club.GetClubMembers and C_Club.GetMemberInfo) then return nil end
    local clubId = C_Club.GetGuildClubId()
    if not clubId then return nil end
    local ids = C_Club.GetClubMembers(clubId)
    if Compat.IsSecret(ids) or type(ids) ~= "table" then return nil end
    local out = {}
    for _, memberId in ipairs(ids) do
        local m = C_Club.GetMemberInfo(clubId, memberId)
        if m and not Compat.IsSecret(m.name, m.profession1ID, m.profession2ID) and type(m.name) == "string" then
            local lines = {}
            if type(m.profession1ID) == "number" and m.profession1ID > 0 then lines[#lines + 1] = m.profession1ID end
            if type(m.profession2ID) == "number" and m.profession2ID > 0 then lines[#lines + 1] = m.profession2ID end
            out[#out + 1] = { name = m.name, lines = lines }
        end
    end
    return out
end

----------------------------------------------------------------------
-- The guild's chat as the server keeps it (WoW: Forever, issue #126): the streams of the guild's
-- club, which the Communities window reads. They hold what was said while the player was offline,
-- which no chat event delivers. Measured on Forever: a message is { messageId = { epoch, position },
-- author = { name, classID }, content }, the epoch in microseconds, and no timestamp field.
--
-- In a chat lockdown the lists, ranges and messages arrive secret (SecretInChatMessagingLockdown in
-- ClubDocumentation.lua), so none of them is read then. Focusing a stream is not restricted, and
-- the guild's /g stream is remembered from the last read for it.
----------------------------------------------------------------------
local guildStreamOf = {}   -- clubId -> the /g stream's id, from the last list read

local function guildClub()
    if not (C_Club and C_Club.GetGuildClubId and C_Club.GetStreams and C_Club.GetMessageRanges) then return nil end
    local clubId = C_Club.GetGuildClubId()
    if not clubId or Compat.IsSecret(clubId) then return nil end
    return clubId
end

-- The guild's channels as the game lists them to this player, as { id, name, kind }: "guild",
-- then "officer" (listed only to who may read it), then the ones the guild made ("other"), in the
-- server's order. The guild's Discord channel (Blizzard's guild Discord bridge: what is said on the linked
-- Discord server lands there, not in /g) comes right after /g as "discord". General is not the guild's to
-- chat in here. Nil where the client has no guild club; nil, "locked" in a chat lockdown.
function Compat.GuildChatStreams()
    local clubId = guildClub()
    if not clubId then return nil end
    if Compat.InChatLockdown() then return nil, "locked" end
    local T = Enum and Enum.ClubStreamType or {}
    local kinds = { [T.Guild or 1] = "guild", [T.Officer or 2] = "officer", [T.Discord or 3] = "discord",
                    [T.Other or 4] = "other" }
    local rank = { guild = 1, discord = 2, officer = 3, other = 4 }
    local out = {}
    for _, s in ipairs(C_Club.GetStreams(clubId) or {}) do
        local kind = not Compat.IsSecret(s.streamId, s.name, s.streamType) and kinds[s.streamType]
        if kind then
            out[#out + 1] = { id = s.streamId, name = s.name, kind = kind, order = #out }
            if kind == "guild" then guildStreamOf[clubId] = s.streamId end
        end
    end
    table.sort(out, function(a, b)
        if rank[a.kind] ~= rank[b.kind] then return rank[a.kind] < rank[b.kind] end
        return a.order < b.order
    end)
    return out
end

-- The stream to read: the one asked for, or the guild's own.
local function streamOf(streamId)
    local clubId = guildClub()
    if not clubId then return nil end
    if streamId then return clubId, streamId end
    if not guildStreamOf[clubId] and not Compat.InChatLockdown() then Compat.GuildChatStreams() end
    if guildStreamOf[clubId] then return clubId, guildStreamOf[clubId] end
    return nil
end

-- The newest range of messages the client holds, as Blizzard_Communities picks it; nil when there
-- is none, or it is empty (its newest before its oldest).
local function newestRange(clubId, streamId)
    local ranges = C_Club.GetMessageRanges(clubId, streamId) or {}
    local r = ranges[#ranges]
    if not r then return nil end
    local o, n = r.oldestMessageId, r.newestMessageId
    if n.epoch < o.epoch or (n.epoch == o.epoch and n.position < o.position) then return nil end
    return r
end

-- True when a club event is about the guild's club, any of its channels, and not another club.
function Compat.IsGuildClub(clubId)
    if Compat.IsSecret(clubId) then return false end
    local c = guildClub()
    return c ~= nil and c == clubId
end

-- Who said a line that came from Discord (the guild's Discord bridge), as the game names them: the character they
-- last played unless they chose their Discord name, else that name. Such a line's author has no character name
-- (Blizzard_Communities draws it from author.discordInfo), and was dropped for it. Nil, nil for any other line,
-- or one whose names are secret. `info` is a DiscordChatInfo: a club message's author.discordInfo, or the last
-- argument of a CHAT_MSG_GUILD line.
function Compat.DiscordSpeaker(info)
    if type(info) ~= "table" or Compat.IsSecret(info.fromDiscord, info.type, info.lastOnlineName, info.globalName) then
        return nil
    end
    if not info.fromDiscord then return nil end
    local DT = Enum and Enum.DiscordDisplayNameType
    local global = DT and DT.GlobalName
    if (global == nil or info.type ~= global) and type(info.lastOnlineName) == "string" and info.lastOnlineName ~= "" then
        local guid = info.lastOnlineGUID
        return info.lastOnlineName, (not Compat.IsSecret(guid) and type(guid) == "string" and guid ~= "") and guid or nil
    end
    if type(info.globalName) == "string" and info.globalName ~= "" then return info.globalName, nil end
    return "Discord", nil
end

-- A Discord line's text as the game shows it (an attachment, a poll, a forwarded message flagged); the text alone
-- where the client has no such helper.
function Compat.DiscordText(info, text)
    local util = rawget(_G, "ChatFrameUtil")
    if type(util) == "table" and type(util.FormatDiscordMessage) == "function" then
        local ok, out = pcall(util.FormatDiscordMessage, info, text)
        if ok and type(out) == "string" and not Compat.IsSecret(out) then return out end
    end
    return text
end

-- The last `max` lines of a channel (the guild's own when none is named), oldest first, as
-- { t, n, c, m } like the addon's own log (`d` true for a line said on Discord). Nil where the client
-- has no guild club; nil, "locked" in a chat lockdown. A deleted message, or one whose text, speaker or
-- time is secret, is left out.
function Compat.GuildChatHistory(max, streamId)
    if not guildClub() then return nil end
    if Compat.InChatLockdown() then return nil, "locked" end
    local clubId, sid = streamOf(streamId)
    if not clubId or not C_Club.GetMessagesBefore then return {} end
    local r = newestRange(clubId, sid)
    if not r then return {} end
    local out = {}
    for _, msg in ipairs(C_Club.GetMessagesBefore(clubId, sid, r.newestMessageId, max) or {}) do
        local a, id = msg.author, msg.messageId
        if a and id and not Compat.IsSecret(msg.destroyed, id.epoch, msg.content, a.name, a.classID)
            and not msg.destroyed and type(msg.content) == "string" then
            local name, class, content, discord = a.name, nil, msg.content, nil
            local dName, dGuid = Compat.DiscordSpeaker(a.discordInfo)
            if dName then
                -- Said on Discord: named as the game names it, its class from the character they last played.
                name, discord, content = dName, true, Compat.DiscordText(a.discordInfo, content)
                if dGuid and GetPlayerInfoByGUID then
                    local _, c = GetPlayerInfoByGUID(dGuid)
                    if type(c) == "string" and not Compat.IsSecret(c) then class = c end
                end
            elseif a.classID and GetClassInfo then
                class = select(2, GetClassInfo(a.classID))
            end
            if type(name) == "string" and name ~= "" then
                out[#out + 1] = {
                    t = math.floor(id.epoch / 1e6),
                    n = name,
                    c = class,
                    m = (content:gsub("%c", " ")),
                    d = discord,
                }
            end
        end
    end
    return out
end

-- A channel is open (true) or closed: the server is told it is being read, as the Communities
-- window does when it shows one.
function Compat.WatchGuildChat(on, streamId)
    local clubId, sid = streamOf(streamId)
    if not clubId then return end
    if on and C_Club.FocusStream then
        C_Club.FocusStream(clubId, sid)
    elseif not on and C_Club.UnfocusStream then
        C_Club.UnfocusStream(clubId, sid)
    end
end

-- `count` lines older than the oldest held; they arrive with CLUB_MESSAGE_HISTORY_RECEIVED. With
-- nothing held, the recent ones, as Blizzard_Communities asks for them (no message, no count).
function Compat.RequestOlderGuildChat(count, streamId)
    if Compat.InChatLockdown() then return end
    local clubId, sid = streamOf(streamId)
    if not clubId or not C_Club.RequestMoreMessagesBefore then return end
    local r = newestRange(clubId, sid)
    if r then
        C_Club.RequestMoreMessagesBefore(clubId, sid, r.oldestMessageId, count)
    else
        C_Club.RequestMoreMessagesBefore(clubId, sid, nil)
    end
end

-- A line to a channel the guild made: /g and /o have their own chat types, these only the club's
-- own send. False when the channel is no longer listed.
function Compat.SendGuildStream(streamId, text)
    local clubId = guildClub()
    if not clubId or not C_Club.SendMessage then return false end
    for _, s in ipairs(Compat.GuildChatStreams() or {}) do
        if s.id == streamId then
            C_Club.SendMessage(clubId, streamId, text)
            return true
        end
    end
    return false
end

----------------------------------------------------------------------
-- Addon messages, with their result (issue #10)
--
-- Sync goes through ChatThrottleLib, which re-queues AddonMessageThrottle itself
-- and hands every other result to the callback; loot goes out at once, as it
-- always did, because its roll timer starts at send. Either way the result decides:
--   - a chat lockdown holds the message, and everything sent after it so the
--     order stays; the queue is flushed when combat ends, when the zone changes,
--     and by a 2-second poll while anything waits, since a restriction can lift
--     with neither event;
--   - a channel throttle, and an addon-message throttle on a message sent now,
--     is retried after 1, 2, 4 and 8 seconds, except a BULK message on a custom
--     channel (#466): recorded and dropped, the next tick says it again;
--   - anything else, or a message the client would refuse outright, is recorded
--     once per reason for /guildos errors and dropped: never silent, never
--     retried forever.
-- After a loading screen (issue #478) every addon message sent from then on is
-- held for ZONE_SETTLE seconds (what ChatThrottleLib already had queued still
-- drains): WoW: Forever answered GUILD lines sent during and just after the
-- Deeprun Tram -> Ironforge load with GeneralError (9) and the game's "You are
-- doing that too fast". The window opens on a PLAYER_ENTERING_WORLD that is
-- neither the login nor a /reload, and on a ZONE_CHANGED_NEW_AREA heard within
-- SETTLE_PEW seconds of one (alone, it is a border crossing: no window). The
-- login keeps its own stagger (CommSystem's first lines go 5 to 15 s in), and a
-- login or reload closes any window. A window that is extended never runs past
-- SETTLE_MAX seconds after it opened. What waits goes after it: ALERT and
-- sent-now lines (loot) first and all at once, then HELD_BATCH every HELD_PACE
-- seconds; a GeneralError inside the window or SETTLE_GRACE seconds after it is
-- held at the front and tried once more after the window instead of recorded.
----------------------------------------------------------------------
local RESULT = (Enum and Enum.SendAddonMessageResult) or {}
local SUCCESS = RESULT.Success or 0
local CHANNEL_THROTTLE = RESULT.ChannelThrottle or 8
local ADDON_THROTTLE = RESULT.AddonMessageThrottle or 3
local LOCKDOWN = RESULT.AddOnMessageLockdown or RESULT.AddonMessageLockdown or 11
local GENERAL_ERROR = RESULT.GeneralError or 9
local RETRY_DELAYS = { 1, 2, 4, 8 }
local PRIORITIES = { BULK = true, NORMAL = true, ALERT = true }
Compat.HELD_MAX, Compat.HELD_POLL = 200, 2
Compat.ZONE_SETTLE, Compat.SETTLE_GRACE, Compat.SETTLE_MAX, Compat.SETTLE_PEW = 8, 4, 15, 3
Compat.HELD_BATCH, Compat.HELD_PACE = 4, 1
Compat._held, Compat._reported = {}, {}
Compat._settleUntil, Compat._settleFirst, Compat._pewAt, Compat._seenPEW, Compat._pacing = nil, nil, nil, false, false

local function inLockdown()
    return (C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()) and true or false
end
-- WoW: Forever's chat lockdown, false on a client without one (#124).
Compat.InChatLockdown = inLockdown

local function settleClock() return (GetTime and GetTime()) or 0 end

-- Whether a loading screen's settle window holds addon messages at `t`, and the seconds left (#478).
function Compat.Settling(t)
    local u = Compat._settleUntil
    t = t or settleClock()
    if u and t < u then return true, u - t end
    return false
end

-- Inside the window, or SETTLE_GRACE seconds after it: a GeneralError then is the load's, not the message's.
local function settleRecent(t)
    local u = Compat._settleUntil
    return u ~= nil and (t or settleClock()) < u + Compat.SETTLE_GRACE
end

-- A loading screen ended at `t`: hold addon messages for ZONE_SETTLE seconds. A second one extends the window, never
-- past SETTLE_MAX seconds after it opened.
function Compat.StartSettle(t)
    t = t or settleClock()
    if not Compat.Settling(t) then Compat._settleFirst = t end
    local u = math.min(t + Compat.ZONE_SETTLE, Compat._settleFirst + Compat.SETTLE_MAX)
    if not Compat._settleUntil or u > Compat._settleUntil then Compat._settleUntil = u end
end

local function gated() return inLockdown() or Compat.Settling() end

local function record(msg, reason)
    reason = tostring(reason)
    if Compat._reported[reason] then return end
    Compat._reported[reason] = true
    GuildOS:RecordError(string.format("Addon message on %s was not sent (result %s)", tostring(msg.channel), reason))
end

local polling = false
local function poll()
    polling = false
    Compat.FlushHeldMessages()
end

-- One flush waits at a time: at the end of a settle window, else HELD_POLL seconds on (a lockdown can lift unheard).
local function armPoll(delay)
    if polling then return end
    if not delay then
        local settling, left = Compat.Settling()
        delay = settling and (left + 0.05) or Compat.HELD_POLL
    end
    polling = true
    Compat.After(delay, poll)
end

-- What must not wait behind sync (#478): ALERT lines and those sent now (loot, whose timers start at send).
local function urgent(msg) return msg.now or msg.prio == "ALERT" end

-- The held queue: urgent lines first, each kind in the order it came. `retry` puts a line back at the front of its
-- kind (it was sent before everything else held) and never evicts for it.
local function hold(msg, retry)
    local held = Compat._held
    local firstPlain = 1
    while held[firstPlain] and urgent(held[firstPlain]) do firstPlain = firstPlain + 1 end
    local at = #held + 1
    if urgent(msg) then at = retry and 1 or firstPlain elseif retry then at = firstPlain end
    -- ponytail: past the cap the oldest plain message goes (sync re-broadcasts anyway), else the oldest.
    if not retry and #held >= Compat.HELD_MAX then
        local evict = held[firstPlain] and firstPlain or 1
        table.remove(held, evict)
        if evict < at then at = at - 1 end
    end
    table.insert(held, at, msg)
    armPoll()
end

-- A GeneralError, or a send that raised, inside a settle window or just after it: held once more, at the front, for
-- after the window (#478). True when held; a second one is recorded as any other result.
local function settleRetry(msg)
    if msg.settleRetried or not settleRecent() then return false end
    msg.settleRetried = true
    hold(msg, true)
    return true
end

local send

local function onResult(msg, didSend, result)
    if didSend or result == SUCCESS then
        -- What has to follow the message, once it is really out (the loot council's /roll, issue #185).
        if msg.onSent then pcall(msg.onSent) end
        return
    end
    if result == LOCKDOWN then return hold(msg, true) end   -- it went before what is held: back at the front
    if result == GENERAL_ERROR and msg.channel == "GUILD" and settleRetry(msg) then return end
    -- ChatThrottleLib re-queues AddonMessageThrottle on its own path; a message sent now retries it here.
    local throttled = result == CHANNEL_THROTTLE or (msg.now and result == ADDON_THROTTLE)
    -- A BULK message on a custom channel (the alliance map, the family's hello) is never retried: the next tick says
    -- it again, and each retry would be one more line the server counts against the player (#466).
    if throttled and msg.channel == "CHANNEL" and msg.prio == "BULK" then return record(msg, result) end
    if throttled and msg.tries <= #RETRY_DELAYS then
        local delay = RETRY_DELAYS[msg.tries]
        msg.tries = msg.tries + 1
        return Compat.After(delay, function() send(msg) end)
    end
    record(msg, result)
end

-- `flushing`: a held message going out of FlushHeldMessages, ahead of the ones still behind it. While anything is held
-- a new line is held too (an urgent one ahead of the plain ones), and goes with the next flush.
send = function(msg, flushing)
    if gated() or (not flushing and #Compat._held > 0) then return hold(msg) end
    if ChatThrottleLib and not msg.now then
        ChatThrottleLib:SendAddonMessage(msg.prio, msg.prefix, msg.text, msg.channel, msg.target, msg.queue,
            function(_, didSend, result) onResult(msg, didSend, result) end)
    elseif C_ChatInfo and C_ChatInfo.SendAddonMessage then
        local r = C_ChatInfo.SendAddonMessage(msg.prefix, msg.text, msg.channel, msg.target)
        onResult(msg, r == nil or r == true or r == SUCCESS, r)
    else
        record(msg, "no-api")
    end
end

-- What ChatThrottleLib or the client would refuse outright is recorded, never queued.
local function queue(msg)
    -- C_ChatInfo.SendAddonMessage refuses secret arguments outright (SecretArguments = NotAllowed).
    if Compat.IsSecret(msg.prefix, msg.text, msg.channel, msg.target) then
        return record(msg, "secret")
    end
    if type(msg.prefix) ~= "string" or msg.prefix == "" or #msg.prefix > 16 or type(msg.text) ~= "string"
        or #msg.text > 255 or type(msg.channel) ~= "string" or not PRIORITIES[msg.prio] then
        return record(msg, "invalid")
    end
    send(msg)
end

-- Does a chat line, a guild invite or a /who need a click behind it? On WoW: Forever the game
-- drops them when an addon starts them from a timer or an event, without an error: in game
-- (2026-10-02, build 1.60.1.70170) a GUILD line from a C_Timer callback went nowhere, and an
-- auto-invite answering a whisper printed but invited nobody, while the same invite from an
-- Alt-click worked. SendChatMessage and SendWho are HasRestrictions there. Anniversary does
-- them on its own. Anything that has to happen by itself asks for the click on Forever (#61).
function Compat.NeedsClick()
    return not GuildOS.Client.isAnniversary
end

-- A guild invite (#256, #449). WoW: Forever 1.60.1.70790 refused all three ways one has, in game on 2026-11-04:
-- GuildInvite itself, which is only C_GuildInfo.Invite there (ADDON_ACTION_FORBIDDEN, from a click too); a secure
-- button running a /ginvite the addon wrote (MACRO_ACTION_BLOCKED); and that line left in the chat box for the
-- player's Enter (blocked, and the box stayed tainted until a /reload). A fourth, on 2026-11-27: a saved character
-- macro the addon wrote with EditMacro, clicked by the player on an action bar, was blocked too ("A macro script has
-- been blocked from an action only available to the Blizzard UI"). The game's player menu has no guild invite. So on Forever nothing offers an invite,
-- and what still asks for one is shown the /ginvite line to copy (UI/ActionQueue.lua). TBC Anniversary and retail
-- let an addon invite: C_GuildInfo.Invite is restricted #hwevent there (https://warcraft.wiki.gg/wiki/
-- API_C_GuildInfo.Invite), so one key press or click per invite (Compat.NeedsHardware("guildInvite"); the
-- officer action queue, Modules/ActionQueue.lua, asks for it).
function Compat.AddonMayInvite()
    local c = GuildOS.Client
    if not (c.isAnniversary or c.isRetail) then return false end
    return (CanGuildInvite and CanGuildInvite()) == true
end

-- The guild invite itself: C_GuildInfo.Invite where the client has it (the global GuildInvite went in 2.5.5,
-- 1.15.2 and 10.2.6), else the global. True when the call was made (the game's own line says whether it went).
function Compat.GuildInvite(name)
    if type(name) ~= "string" or name == "" then return false end
    local c = GuildOS.Client
    if c.isAnniversary or c.isRetail then
        local invite = (C_GuildInfo and C_GuildInfo.Invite) or GuildInvite
        if invite then invite(name); return true end
    end
    GuildOS:Print(string.format(GuildOS.L["Type /ginvite %s to invite them."], name))
    return false
end

----------------------------------------------------------------------
-- What needs a key press or a click behind it (#449). The officer action queue (Modules/ActionQueue.lua) asks
-- this before each action: true, and the action waits for the next key press of the "next in the queue" binding
-- or a click of its toast; false, and it runs at once, from the event or the timer that asked for it.
--   guildInvite  C_GuildInfo.Invite, #hwevent on every client (wiki); Anniversary invited from a whisper event
--                before (Compat.NeedsClick false), so there it runs at once until the probe says otherwise
--   groupInvite  C_PartyInfo.InviteUnit: needs no key press; from a whisper event it works on Forever (maintainer, #449; a timer is untested there)
--   who          C_FriendList.SendWho: a hardware event since 1.13.2 on every client (wiki)
--   whisper/chat SendChatMessage: dropped from a timer on Forever (#61) and retail (NeedsClick)
-- `/gos probe invite` measures each from a click and from a timer and keeps it in GuildOSDB.probeInvite; a
-- measurement made on this build wins over the assumption.
----------------------------------------------------------------------
Compat.HARDWARE_KINDS = { "guildInvite", "groupInvite", "who", "whisper", "channel" }

local function assumedHardware(kind)
    local c = GuildOS.Client
    if kind == "who" then return true end
    if kind == "guildInvite" then return not c.isAnniversary end
    -- A group invite needs no key press anywhere (C_PartyInfo.InviteUnit has no #hwevent); on WoW: Forever the
    -- maintainer saw it work from a whisper (#449), where the probe's unknown name only gets no answer.
    if kind == "groupInvite" then return false end
    return Compat.NeedsClick()
end

-- What the probe measured for `kind` on this build: { click = true|false|nil, timer = true|false|nil } or nil.
function Compat.ProbedHardware(kind)
    local p = type(GuildOSDB) == "table" and GuildOSDB.probeInvite
    if type(p) ~= "table" or type(p.results) ~= "table" then return nil end
    if p.build ~= nil and tostring(p.build) ~= tostring(GuildOS.Client.build) then return nil end
    local r = p.results[kind]
    return type(r) == "table" and r or nil
end

function Compat.NeedsHardware(kind)
    local r = Compat.ProbedHardware(kind)
    if r and r.timer == true then return false end
    if r and r.timer == false and r.click == true then return true end
    return assumedHardware(kind)
end

-- Whether the probe found `kind` refused even from a click (then nothing the addon does can do it here).
function Compat.ProbedImpossible(kind)
    local r = Compat.ProbedHardware(kind)
    return r ~= nil and r.click == false
end

-- The key bound to a binding command (a "CLICK Button:LeftButton" one too), as the game names it, or nil.
function Compat.BindingKey(command)
    if not GetBindingKey then return nil end
    local ok, key = pcall(GetBindingKey, command)
    if ok and type(key) == "string" and key ~= "" then return key end
    return nil
end

-- The key's name as the player reads it ("CTRL-N" as the client shows it), or the key itself.
function Compat.BindingKeyText(key)
    if type(key) ~= "string" then return nil end
    if GetBindingText then
        local ok, text = pcall(GetBindingText, key)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    return key
end

-- Binds `key` to a click of button `buttonName`, saved with the character's bindings. Never in combat, where the
-- game refuses a binding change. Returns whether it was set.
function Compat.SetBindingClick(key, buttonName)
    if Compat.InCombat() or not SetBindingClick or type(key) ~= "string" or key == "" then return false end
    local ok, done = pcall(SetBindingClick, key, buttonName, "LeftButton")
    if not ok or done == false then return false end
    if SaveBindings then
        local set = GetCurrentBindingSet and GetCurrentBindingSet() or 2
        pcall(SaveBindings, set)
    end
    return true
end

-- Masks texture `tex` with the file at `path` (a round one makes it round). False on a client without masks.
function Compat.SetMask(tex, path)
    if not (tex and tex.SetMask) then return false end
    return (pcall(tex.SetMask, tex, path))
end

-- A mask of the file at `path` on `parent`, `inset` px inside its edges, for textures that do not cover that
-- whole area (SetMask stretches the mask over the masked texture's own rectangle: on half a disc, half an
-- ellipse). Nil on a client without mask textures. Compat.AddMask puts a texture under it.
function Compat.NewMask(parent, path, inset)
    if not (parent and parent.CreateMaskTexture) then return nil end
    local ok, m = pcall(parent.CreateMaskTexture, parent)
    if not ok or type(m) ~= "table" then return nil end
    inset = inset or 0
    pcall(m.SetTexture, m, path, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    m:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -inset)
    m:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -inset, inset)
    return m
end

function Compat.AddMask(tex, mask)
    if not (tex and mask and tex.AddMaskTexture) then return false end
    return (pcall(tex.AddMaskTexture, tex, mask))
end

----------------------------------------------------------------------
-- The guild's tabard on the window's crest (#449). Three ways a client may give it, asked in this order:
--   C_GuildInfo.GetGuildTabardInfo(unit): { backgroundColor, borderColor, emblemColor (colours), emblemFileID }
--   GetGuildLogoInfo(): the three colours as bytes, the emblem's file and its style (Compat.GuildTabard)
--   SetLargeGuildTabardTextures / SetSmallGuildTabardTextures(unit, emblemTex, backgroundTex, borderTex): the
--   game draws its own textures, colours included (the guild frame's way)
-- Each is nil-guarded and pcalled; nothing secret is drawn. The emblem file of the first two is half an emblem,
-- drawn twice and mirrored (UI:DrawTabard has Blizzard's crop and the source links); the third draws from a sheet
-- of whole emblems.
----------------------------------------------------------------------
local function colorOf(c)
    if type(c) ~= "table" then return nil end
    local r, g, b
    if c.GetRGB then
        local ok, rr, gg, bb = pcall(c.GetRGB, c)
        if ok then r, g, b = rr, gg, bb end
    else
        r, g, b = c.r, c.g, c.b
    end
    if Compat.IsSecret(r, g, b) or type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return nil end
    return { r = r, g = g, b = b }
end

-- The crest's data: { background, border, emblem = { r, g, b } in 0..1, emblemFile, source }, or nil.
function Compat.GuildTabardInfo()
    if not (IsInGuild and IsInGuild()) then return nil end
    local get = C_GuildInfo and C_GuildInfo.GetGuildTabardInfo
    if get then
        local ok, t = pcall(get, "player")
        if ok and type(t) == "table" then
            local file = t.emblemFileID
            local bg, border, emblem = colorOf(t.backgroundColor), colorOf(t.borderColor), colorOf(t.emblemColor)
            if bg and emblem and not Compat.IsSecret(file) and (type(file) == "number" or type(file) == "string") then
                return { background = bg, border = border or bg, emblem = emblem, emblemFile = file, source = "info" }
            end
        end
    end
    if GetGuildLogoInfo then
        local ok, br, bgc, bb, rr, rg, rb, er, eg, eb, file = pcall(GetGuildLogoInfo)
        local nums = { br, bgc, bb, rr, rg, rb, er, eg, eb }
        local good = ok and #nums == 9 and not Compat.IsSecret(file) and (type(file) == "number" or type(file) == "string")
        for i = 1, 9 do
            if not good then break end
            if Compat.IsSecret(nums[i]) or type(nums[i]) ~= "number" then good = false end
        end
        if good then
            local function c(r, g, b) return { r = r / 255, g = g / 255, b = b / 255 } end
            return { background = c(br, bgc, bb), border = c(rr, rg, rb), emblem = c(er, eg, eb),
                     emblemFile = file, source = "logo" }
        end
    end
    return nil
end

-- Has the game draw the tabard on the three textures (the guild frame's way). True when the emblem got a file.
function Compat.SetGuildTabardTextures(emblemTex, backgroundTex, borderTex)
    if not (IsInGuild and IsInGuild()) then return false end
    local set = SetLargeGuildTabardTextures or SetSmallGuildTabardTextures
    if not set or not emblemTex then return false end
    -- The game picks the emblem's cell in its sheet by SetTexCoord (GuildUtil.lua's SetGuildTabardTextures, see
    -- UI:DrawTabard); a client whose tabard info lacks the emblem's style leaves the coordinates alone and the whole
    -- sheet would be drawn (or it set the no-design picture, whole). Reset first, then a cell or nothing.
    if emblemTex.SetTexCoord then emblemTex:SetTexCoord(0, 1, 0, 1) end
    local ok = pcall(set, "player", emblemTex, backgroundTex, borderTex)
    if not ok then return false end
    local got = emblemTex.GetTexture and emblemTex:GetTexture()
    if got == nil or got == "" or Compat.IsSecret(got) then return false end
    if emblemTex.GetTexCoord then
        local ok2, ulx, _, _, _, urx = pcall(emblemTex.GetTexCoord, emblemTex)
        if ok2 and type(ulx) == "number" and type(urx) == "number" and not Compat.IsSecret(ulx, urx)
            and math.abs(urx - ulx) > 0.5 then
            return false
        end
    end
    return true
end

-- What the crest would draw the tabard with here, for /gos debug probe: the API used ("SetLargeGuildTabardTextures
-- (masked round)", "C_GuildInfo.GetGuildTabardInfo", "GetGuildLogoInfo", ...) or "none: why". Second: TabardApis().
function Compat.TabardReport()
    local apis = Compat.TabardApis()
    local have = {}
    for _, n in ipairs({ "GetGuildTabardInfo", "GetGuildLogoInfo", "GetGuildTabardFiles", "GetGuildTabardFileNames",
                         "SetLargeGuildTabardTextures", "SetSmallGuildTabardTextures" }) do
        if apis[n] then have[#have + 1] = n end
    end
    if not (IsInGuild and IsInGuild()) then return "none: not in a guild", apis end
    local used
    if UIParent and UIParent.CreateTexture then
        local t = {}
        for i = 1, 3 do
            local ok, tex = pcall(UIParent.CreateTexture, UIParent)
            t[i] = ok and tex or nil
        end
        if t[1] and t[2] and t[3] and Compat.SetGuildTabardTextures(t[1], t[2], t[3]) then
            used = SetLargeGuildTabardTextures and "SetLargeGuildTabardTextures" or "SetSmallGuildTabardTextures"
        end
        for i = 1, 3 do if t[i] and t[i].Hide then pcall(t[i].Hide, t[i]) end end
    end
    if not used then
        local info = Compat.GuildTabardInfo()
        if info then used = info.source == "info" and "C_GuildInfo.GetGuildTabardInfo" or "GetGuildLogoInfo" end
    end
    if used then return used .. (apis.SetMask and " (masked round)" or " (no masks)"), apis end
    if #have == 0 then return "none: no tabard API on this client", apis end
    return "none: the guild's tabard did not answer (has " .. table.concat(have, ", ") .. ")", apis
end

-- Which of the tabard's APIs this client has (the probe keeps it).
function Compat.TabardApis()
    return {
        GetGuildTabardInfo = (C_GuildInfo and C_GuildInfo.GetGuildTabardInfo) ~= nil,
        GetGuildLogoInfo = GetGuildLogoInfo ~= nil,
        GetGuildTabardFiles = GetGuildTabardFiles ~= nil,
        GetGuildTabardFileNames = GetGuildTabardFileNames ~= nil,
        SetLargeGuildTabardTextures = SetLargeGuildTabardTextures ~= nil,
        SetSmallGuildTabardTextures = SetSmallGuildTabardTextures ~= nil,
        SetMask = (UIParent and UIParent.CreateTexture and (function()
            local ok, t = pcall(UIParent.CreateTexture, UIParent)
            return ok and type(t) == "table" and t.SetMask ~= nil
        end)()) or false,
    }
end

-- Does the server show this channel without raid icons? It is the ChatChannels table's
-- DisableRaidIcons flag, which the chat event hands the client as suppressRaidIcons. On WoW:
-- Forever (1.60.1.70170) that is General 1, Trade 2, LocalDefense 22, Services 42 and
-- TradeLocal 46 (LookingForGroup is not); on Anniversary no channel. By zone channel id, so it
-- holds in every language; a custom channel has none (issue #64).
local NO_RAID_ICONS = { [1] = true, [2] = true, [22] = true, [42] = true, [46] = true }
function Compat.ChannelHidesRaidIcons(name, number)
    if GuildOS.Client.isAnniversary then return false end
    local get = C_ChatInfo and C_ChatInfo.GetChannelInfoFromIdentifier
    if not get then return false end
    local info = get(tostring(name or "")) or (number and get(tostring(number)))
    return info ~= nil and NO_RAID_ICONS[info.zoneChannelID] == true
end

-- Whether this character's rank may speak in officer chat, from the rank's flags (the fourth: officer chat,
-- speak): C_GuildInfo.GuildControlGetRankFlags(rankOrder) gives a table, the older GuildControlGetRankFlags
-- (rankOrder) the flags one by one. Nil when the client answers neither: then nobody knows, and the caller
-- goes on as before (#427).
function Compat.CanSpeakOfficerChat()
    if not (IsInGuild and IsInGuild()) then return nil end
    local rankIndex = select(3, GetGuildInfo("player"))
    if type(rankIndex) ~= "number" then return nil end
    local order = rankIndex + 1
    if C_GuildInfo and C_GuildInfo.GuildControlGetRankFlags then
        local ok, flags = pcall(C_GuildInfo.GuildControlGetRankFlags, order)
        if ok and type(flags) == "table" and flags[4] ~= nil then return flags[4] and true or false end
    end
    if GuildControlGetRankFlags then
        local ok, _, _, _, speak = pcall(GuildControlGetRankFlags, order)
        if ok and speak ~= nil then return speak and true or false end
    end
    return nil
end

-- Whether guild rank `rankIndex` (0-based, as the roster's; 0 is the Guild Master) may listen to officer chat
-- (#464). The rank flags, in the game's order: 1 guild chat listen, 2 guild chat speak, 3 officer chat listen,
-- 4 officer chat speak, 5 promote, 6 demote, 7 invite, 8 remove, then the rest, as the table
-- C_GuildInfo.GuildControlGetRankFlags(rankOrder) gives them; rankOrder is 1-based. Nil when the client has no
-- such call, or does not answer for that rank (WoW: Forever may keep another rank's flags to itself): nobody
-- knows then. The older global GuildControlGetRankFlags takes no rank: it reads whichever rank
-- GuildControlSetRank selected last, so asking it rank by rank would give every rank the same flags, and
-- selecting each rank in turn would disturb an open guild control panel. It is never used here.
function Compat.RankCanListenOfficerChat(rankIndex)
    if type(rankIndex) ~= "number" or rankIndex < 0 or rankIndex ~= math.floor(rankIndex) then return nil end
    if not (C_GuildInfo and C_GuildInfo.GuildControlGetRankFlags) then return nil end
    local ok, flags = pcall(C_GuildInfo.GuildControlGetRankFlags, rankIndex + 1)
    if ok and type(flags) == "table" and flags[3] ~= nil then return flags[3] and true or false end
    return nil
end

-- The addon channel only the ranks that may hear officer chat receive (issue #427): what a member's client must
-- never even get the bytes of. The game's SendAddonMessage takes "OFFICER" on retail and on TBC Anniversary.
-- WoW: Forever is not checked in game yet: nil there, and what would go to officers only stays on this client.
-- A rank that may not speak in officer chat would send into nothing, silently: nil and "no-permission" then.
function Compat.OfficerAddonChannel()
    local c = GuildOS.Client
    if not (c and (c.isRetail or c.isAnniversary)) then return nil, "no-channel" end
    if Compat.CanSpeakOfficerChat() == false then return nil, "no-permission" end
    return "OFFICER"
end

-- Send an addon message through ChatThrottleLib; prio is its "BULK" (default), "NORMAL" or "ALERT".
-- `onSent`, optional, runs once the message has really gone out (ChatThrottleLib's callback, or the client's result).
function Compat.SendAddonMessage(prefix, text, channel, target, prio, queueName, onSent)
    queue({ prefix = prefix, text = text, channel = channel, target = target,
            prio = prio or "BULK", queue = queueName, tries = 1, onSent = onSent })
end

----------------------------------------------------------------------
-- Addon messages from a timer on our hidden channels (the alliance's, the family's), issue #466. WoW: Forever
-- refuses addon messages on custom channels, and each refusal is a line in the player's chat ("That operation is
-- not permitted in this channel.", "The number of messages that can be sent to this channel is limited...").
----------------------------------------------------------------------
-- Whether a timer's addon message may go on a custom channel. On WoW: Forever only once /gos debug probe channel,
-- on this very build, heard one come back through the channel: `timer` alone only says the client took it, and the
-- server's refusal comes after that. Elsewhere unless the probe measured one refused.
function Compat.ChannelAddonOK()
    local probe = type(GuildOSDB) == "table" and GuildOSDB.probeChannel
    local c = GuildOS.Client
    if not (c and (c.isAnniversary or c.isRetail)) then
        return type(probe) == "table" and probe.timer == true and type(probe.heard) == "table"
            and probe.heard.timer == true and probe.build ~= nil and tostring(probe.build) == tostring(c and c.build)
    end
    return not (type(probe) == "table" and probe.timer == false)
end

-- Where the hidden channels' background messages stand, from the channel probe (run by itself once a build,
-- Probe:AutoChannel): "on"; "off" and why ("refused": the game did not take the timer's message, "silent": it
-- never came back); or "pending" (WoW: Forever with no measure on this build yet). Only sending waits on it: what
-- others send on our channels is read either way.
function Compat.ChannelAddonState()
    if Compat.ChannelAddonOK() then return "on" end
    local c = GuildOS.Client
    local probe = type(GuildOSDB) == "table" and GuildOSDB.probeChannel
    if c and (c.isAnniversary or c.isRetail) then return "off", "refused" end
    if type(probe) ~= "table" or probe.build == nil or tostring(probe.build) ~= tostring(c and c.build)
       or probe.timer == nil then
        return "pending"
    end
    return "off", probe.timer == false and "refused" or "silent"
end

-- A refusal of one of our channels holds its timer sends: CHANNEL_HOLD_MIN seconds, doubled by each refusal that
-- follows the end of a hold, up to CHANNEL_HOLD_MAX; CHANNEL_HOLD_RESET seconds past a hold with no refusal starts
-- it again at CHANNEL_HOLD_MIN. A refusal heard while held changes nothing (one send, several notices). Keyed by
-- the channel's name, any capitals. The player's own lines are never held.
Compat.CHANNEL_HOLD_MIN, Compat.CHANNEL_HOLD_MAX, Compat.CHANNEL_HOLD_RESET = 60, 900, 900
Compat._channelHolds = {}
local function clockNow() return (GetTime and GetTime()) or 0 end

-- The hold now in force (seconds), after the refusal of `name` at `t`.
function Compat.HoldChannel(name, t)
    if type(name) ~= "string" or name == "" then return nil end
    t = t or clockNow()
    local key = name:lower()
    local h = Compat._channelHolds[key]
    if h and t < h.untilT then return h.step end
    local step = Compat.CHANNEL_HOLD_MIN
    if h and t - h.untilT < Compat.CHANNEL_HOLD_RESET then step = math.min(h.step * 2, Compat.CHANNEL_HOLD_MAX) end
    Compat._channelHolds[key] = { step = step, untilT = t + step }
    return step
end

-- Whether `name`'s timer sends are held at `t`, and the seconds left.
function Compat.ChannelHeld(name, t)
    if type(name) ~= "string" then return false end
    local h = Compat._channelHolds[name:lower()]
    t = t or clockNow()
    if h and t < h.untilT then return true, h.untilT - t end
    return false
end

-- The server's "too fast" line (ERR_CHAT_THROTTLED, a system line) answering one of our timer sends is hidden for
-- OWN_SEND_WINDOW seconds after it, unless the player typed a line in that window (theirs is never hidden).
Compat.OWN_SEND_WINDOW = 3
Compat._ownSend, Compat._typedAt = nil, nil

-- One of our timer sends went on the channel `name` at `t`.
function Compat.NoteChannelSend(name, t)
    Compat._ownSend = { name = name, t = t or clockNow() }
end

-- The channel whose timer send `msg` (a CHAT_MSG_SYSTEM line) answers, or nil: the player's own, or not ERR_CHAT_THROTTLED.
function Compat.OwnChannelThrottle(msg, t)
    local text, own = _G.ERR_CHAT_THROTTLED, Compat._ownSend
    if type(text) ~= "string" or msg ~= text or not own then return nil end
    t = t or clockNow()
    local w = Compat.OWN_SEND_WINDOW
    if t - own.t > w or t < own.t then return nil end
    if Compat._typedAt and t - Compat._typedAt <= w then return nil end
    return own.name
end

-- Send an addon message now, past ChatThrottleLib's queue, with the same results: loot, whose timers start at send.
-- `onSent`, optional, runs once the message has really gone out: not while a lockdown holds it or a
-- throttle retries it, and never for one that is dropped.
function Compat.SendAddonMessageNow(prefix, text, channel, target, onSent)
    queue({ prefix = prefix, text = text, channel = channel, target = target, prio = "ALERT", now = true, tries = 1,
            onSent = onSent })
end

----------------------------------------------------------------------
-- Created channels. A channel is joined by name and addressed by the number the game gives it; both
-- calls are the same on retail and WoW: Forever, and neither is trusted to exist or to answer.
----------------------------------------------------------------------

-- Joins `name`, creating it when nobody has. True when the call went; the number comes from ChannelId.
function Compat.JoinChannel(name)
    if not JoinChannelByName then return false end
    return (pcall(JoinChannelByName, name))
end

-- The number of the channel `name` as this client has it, 0 when it is not joined (or the game keeps it secret).
function Compat.ChannelId(name)
    if not GetChannelName then return 0 end
    local ok, id = pcall(GetChannelName, name)
    id = ok and not Compat.IsSecret(id) and tonumber(id) or 0
    return id
end

-- The channels this character is in, as { { num = 3, name = "LookingForGroup" }, ... } in number order. Read from
-- GetChannelList (number, name[, disabled] per channel: the third value is there on retail and the classic clients,
-- not on older ones, so a number followed by a name starts each entry), else by asking GetChannelName for each
-- number. A zone channel's full name ("Trade - City") is kept as the game gives it. Empty when nothing answers.
local MAX_CHANNELS = 20
function Compat.JoinedChannels()
    local out, seen = {}, {}
    local function add(num, name)
        num = tonumber(num)
        if num and num > 0 and type(name) == "string" and name ~= "" and not seen[num]
            and not Compat.IsSecret(name) then
            seen[num] = true
            out[#out + 1] = { num = num, name = name }
        end
    end
    if GetChannelList then
        local ok, list = pcall(function() return { GetChannelList() } end)
        if ok and type(list) == "table" then
            local i = 1
            while list[i] ~= nil do
                if type(list[i]) == "number" and type(list[i + 1]) == "string" then
                    add(list[i], list[i + 1])
                    i = i + 2
                else
                    i = i + 1
                end
            end
        end
    end
    if #out == 0 and GetChannelName then
        for i = 1, MAX_CHANNELS do
            local ok, id, name = pcall(GetChannelName, i)
            if ok and not Compat.IsSecret(id) then add(id, name) end
        end
    end
    table.sort(out, function(a, b) return a.num < b.num end)
    return out
end

-- Moving a channel to another number (#537). The game's own reorder, the one the chat settings' up and down
-- arrows call: C_ChatInfo.SwapChatChannelsByChannelIndex(a, b) on the retail-style UI (WoW: Forever 1.60.1 included,
-- Gethe/wow-ui-source branch forever), the old global SwapChatChannelByLocalID on a client that kept it. Either number
-- may be empty: the channel then simply takes it. Nothing where neither exists.
local function swapChannelsFn()
    if type(C_ChatInfo) == "table" and type(C_ChatInfo.SwapChatChannelsByChannelIndex) == "function" then
        return C_ChatInfo.SwapChatChannelsByChannelIndex
    end
    if type(SwapChatChannelByLocalID) == "function" then return SwapChatChannelByLocalID end
    return nil
end

function Compat.CanSwapChannels()
    return swapChannelsFn() ~= nil
end

-- Swaps the channels numbered `a` and `b`. True when the call went.
function Compat.SwapChannels(a, b)
    local swap = swapChannelsFn()
    a, b = tonumber(a), tonumber(b)
    if not swap or not a or not b or a < 1 or b < 1 or a == b then return false end
    return (pcall(swap, a, b))
end

-- Leaves `name`. True when the call went, whether or not the channel was joined.
function Compat.LeaveChannel(name)
    if not LeaveChannelByName then return false end
    return (pcall(LeaveChannelByName, name))
end

-- Whether `name`, as JoinedChannels lists it, is one of the game's own channels (General, Trade, LocalDefense and the
-- like), whose numbers ours keep out of (issue #494). Asked of the client first where it says (retail's channel
-- info: a zone channel, or one with a zone channel id); then by name, in any language: "<channel> - <zone>" in most,
-- "<channel>: <zone>" in some, a bare name, or a name the server lists (EnumerateServerChannels) followed by its
-- zone. A created channel's name has no space, so none of ours or a player's is taken for one.
local GAME_CHANNELS = { general = true, trade = true, localdefense = true }
local function serverChannelNames()
    local out = {}
    if not EnumerateServerChannels then return out end
    local ok, list = pcall(function() return { EnumerateServerChannels() } end)
    if not ok or type(list) ~= "table" then return out end
    for _, n in ipairs(list) do
        if type(n) == "string" and n ~= "" and not Compat.IsSecret(n) then out[#out + 1] = n:lower() end
    end
    return out
end
function Compat.IsZoneChannel(name)
    if type(name) ~= "string" or name == "" or Compat.IsSecret(name) then return false end
    local info = C_ChatInfo and C_ChatInfo.GetChannelInfoFromIdentifier
    local kinds = Enum and Enum.PermanentChatChannelType
    if info then
        local ok, ch = pcall(info, name)
        if ok and type(ch) == "table" and not Compat.IsSecret(ch.channelType, ch.zoneChannelID) then
            if (kinds and kinds.Zone ~= nil and ch.channelType == kinds.Zone)
                or (tonumber(ch.zoneChannelID) or 0) > 0 then
                return true
            end
        end
    end
    if name:find(" - ", 1, true) or name:find(": ", 1, true) then return true end
    local low = name:lower()
    if GAME_CHANNELS[low] then return true end
    for _, base in ipairs(serverChannelNames()) do
        if low == base or (low:sub(1, #base) == base and low:sub(#base + 1, #base + 1):find("[%s:%-]")) then
            return true
        end
    end
    return false
end

----------------------------------------------------------------------
-- The game's own calendar (guildos-web specs/075, guildos#263). Measured on WoW: Forever 1.60.1.70790:
-- reading is free; creating and editing need a hardware event (from a timer the game raises
-- ADDON_ACTION_BLOCKED); a guild event with sign-up is the only guild kind there is (no announcements,
-- not even for the GM). The calendar keeps the realm's clock; the site and the rest of the addon keep
-- UTC epochs. TBC Anniversary and retail were not measured, so nothing is offered there.
----------------------------------------------------------------------
local QUARTER_HOUR = 900
local DAY = 86400

-- Days since 1970-01-01 for a civil date, and back (H. Hinnant's algorithm): plain arithmetic, so the
-- PC's own time zone never enters a calendar sum.
local function daysFromCivil(y, m, d)
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

local function civilFromDays(z)
    z = z + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    local y = yoe + era * 400
    if m <= 2 then y = y + 1 end
    return y, m, d
end

local function fieldsAsEpoch(y, m, d, h, mi)
    return daysFromCivil(y, m, d) * DAY + (h or 0) * 3600 + (mi or 0) * 60
end

function Compat.CalendarAvailable()
    local client = GuildOS.Client or {}
    return not client.isAnniversary and not client.isRetail
        and type(C_Calendar) == "table" and type(C_Calendar.AddEvent) == "function"
end

-- How far the realm's clock is from UTC, in seconds, to the quarter hour (the two clocks are read a
-- moment apart).
function Compat.RealmOffset()
    local now = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
    if type(now) ~= "table" then return 0 end
    local diff = fieldsAsEpoch(now.year, now.month, now.monthDay, now.hour, now.minute) - GetServerTime()
    return math.floor(diff / QUARTER_HOUR + 0.5) * QUARTER_HOUR
end

--- The date and the time a UTC instant has on the realm's calendar.
function Compat.RealmClock(epochUtc)
    local realm = epochUtc + Compat.RealmOffset()
    local days = math.floor(realm / DAY)
    local rest = realm - days * DAY
    local y, m, d = civilFromDays(days)
    return { year = y, month = m, day = d, hour = math.floor(rest / 3600), minute = math.floor((rest % 3600) / 60) }
end

--- The UTC instant of a date and time on the realm's calendar.
function Compat.EpochOfRealm(t)
    return fieldsAsEpoch(t.year, t.month, t.day, t.hour, t.minute) - Compat.RealmOffset()
end

local GUILD_KINDS = { GUILD_EVENT = true, GUILD_ANNOUNCEMENT = true }
local CALENDAR_REQUEST_EVERY = 60   -- seconds between two requests for the calendar's events

-- The game hands its calendar over only after OpenCalendar, and answers with CALENDAR_UPDATE_EVENT_LIST.
-- Until that first answer the events are unknown, never none: an empty read would show every raid as
-- missing from the game and invite a second event. Asking is kept apart from reading, so reading inside
-- that event's own handler never asks again (a request loop).
local calendarRead, lastCalendarRequest = false, nil
Compat._calendarListeners = {}
local calendarWatch = CreateFrame("Frame")
Compat.RegisterEvent(calendarWatch, "CALENDAR_UPDATE_EVENT_LIST")
calendarWatch:SetScript("OnEvent", function()
    calendarRead = true
    for _, fn in ipairs(Compat._calendarListeners) do pcall(fn) end
end)

--- Asks the game for its calendar's events, at most once a CALENDAR_REQUEST_EVERY seconds.
function Compat.CalendarRequest()
    if not Compat.CalendarAvailable() then return end
    local now = GetTime()
    if lastCalendarRequest and now - lastCalendarRequest < CALENDAR_REQUEST_EVERY then return end
    lastCalendarRequest = now
    pcall(C_Calendar.OpenCalendar)
end

--- Calls `fn` each time the game's calendar answers with its events.
function Compat.OnCalendarUpdate(fn)
    Compat._calendarListeners[#Compat._calendarListeners + 1] = fn
end

--- `v` unless the client keeps it secret (then nil).
function Compat.PlainValue(v)
    if v ~= nil and not Compat.IsSecret(v) then return v end
    return nil
end

--- The guild's events between two UTC instants, holidays and personal events left out:
--- { offset, day, index, title, calendarType, startsAt }; nil while the game has not read its calendar
--- yet (Compat.CalendarRequest asks). The calendar reads months relative to the one its window shows, so
--- the offsets are worked out from that month, never assumed to start at today's.
function Compat.CalendarGuildEvents(fromEpoch, toEpoch)
    local out = {}
    if not Compat.CalendarAvailable() then return out end
    if not calendarRead then return nil end
    local okShown, shown = pcall(C_Calendar.GetMonthInfo, 0)
    if not okShown or type(shown) ~= "table" then return out end
    local base = shown.year * 12 + shown.month - 1
    local first, last = Compat.RealmClock(fromEpoch), Compat.RealmClock(toEpoch)
    for idx = first.year * 12 + first.month - 1, last.year * 12 + last.month - 1 do
        local offset = idx - base
        local okInfo, info = pcall(C_Calendar.GetMonthInfo, offset)
        for day = 1, (okInfo and type(info) == "table" and info.numDays or 0) do
            local okN, n = pcall(C_Calendar.GetNumDayEvents, offset, day)
            for index = 1, (okN and tonumber(n) or 0) do
                local okE, e = pcall(C_Calendar.GetDayEvent, offset, day, index)
                if okE and type(e) == "table" and GUILD_KINDS[e.calendarType] and type(e.startTime) == "table"
                    and not Compat.IsSecret(e.title) then
                    local s = e.startTime
                    local startsAt = Compat.EpochOfRealm({ year = s.year, month = s.month, day = s.monthDay, hour = s.hour, minute = s.minute })
                    if startsAt >= fromEpoch and startsAt <= toEpoch then
                        -- What else the day's list says (the companion export, CalendarSnapshot): the event's
                        -- own id, its kind of event and who made or invited, when the client tells.
                        local plain = Compat.PlainValue
                        out[#out + 1] = { offset = offset, day = day, index = index, title = tostring(e.title),
                                          calendarType = e.calendarType, startsAt = startsAt,
                                          eventID = plain(e.eventID), eventType = plain(e.eventType),
                                          invitedBy = plain(e.invitedBy) }
                    end
                end
            end
        end
    end
    return out
end

-- The event being edited, onto the calendar's date and time: the raid's clock as it was created when
-- the site gave one (guildos-web #411: the guild reads the game's calendar as its Discord's time, so the
-- numbers typed there go in as they are), else the instant on the realm's clock.
local function setEventWhen(spec)
    local t = type(spec.clock) == "table" and spec.clock or Compat.RealmClock(spec.startsAt)
    C_Calendar.EventSetDate(t.month, t.day, t.year)
    C_Calendar.EventSetTime(t.hour, t.minute)
end

--- A guild event with sign-up: { title, description, startsAt }. Only from a click; true, or false
--- and why. The answer from the server comes later, as CALENDAR_UPDATE_ERROR or a new event.
function Compat.CalendarCreateGuildEvent(spec)
    if not Compat.CalendarAvailable() then return false, "unavailable" end
    local ok, err = pcall(function()
        C_Calendar.CreateGuildSignUpEvent()
        C_Calendar.EventSetTitle(spec.title)
        C_Calendar.EventSetDescription(spec.description or "")
        setEventWhen(spec)
        local raid = Enum and Enum.CalendarEventType and Enum.CalendarEventType.Raid
        if raid and C_Calendar.EventSetType then C_Calendar.EventSetType(raid) end
        C_Calendar.AddEvent()
    end)
    if not ok then return false, tostring(err) end
    return true
end

--- A guild announcement (no sign-up): { title, description, startsAt }, as a birthday is (#428). Only from
--- a click; true, or false and why.
function Compat.CalendarCreateGuildAnnouncement(spec)
    if not Compat.CalendarAvailable() or type(C_Calendar.CreateGuildAnnouncementEvent) ~= "function" then
        return false, "unavailable"
    end
    local ok, err = pcall(function()
        C_Calendar.CreateGuildAnnouncementEvent()
        C_Calendar.EventSetTitle(spec.title)
        C_Calendar.EventSetDescription(spec.description or "")
        setEventWhen(spec)
        C_Calendar.AddEvent()
    end)
    if not ok then return false, tostring(err) end
    return true
end

--- Opens the event at `where` ({ offset, day, index }) for editing; the game answers CALENDAR_OPEN_EVENT.
function Compat.CalendarOpenEvent(where)
    if not Compat.CalendarAvailable() then return false, "unavailable" end
    local ok, res = pcall(C_Calendar.OpenEvent, where.offset, where.day, where.index)
    if not ok then return false, tostring(res) end
    return res ~= false
end

--- The event the game has open for editing, as { title, startsAt }, or nil.
function Compat.CalendarOpenedEvent()
    if not Compat.CalendarAvailable() or not C_Calendar.GetEventInfo then return nil end
    local ok, info = pcall(C_Calendar.GetEventInfo)
    if not ok or type(info) ~= "table" or type(info.title) ~= "string" or Compat.IsSecret(info.title) then return nil end
    local t = info.time
    if type(t) ~= "table" then return nil end
    return { title = info.title, description = Compat.PlainValue(info.description),
             startsAt = Compat.EpochOfRealm({ year = t.year, month = t.month, day = t.monthDay, hour = t.hour, minute = t.minute }) }
end

--- When the open event's invite `i` answered (C_Calendar.EventGetInviteResponseTime, the realm's clock) as UTC
--- epoch seconds, or nil: never answered (the creator, an invite with no reply), a secret value, or a client
--- without the call (guildos-web#959).
function Compat.CalendarInviteAnsweredAt(i)
    if not Compat.CalendarAvailable() or not C_Calendar.EventGetInviteResponseTime then return nil end
    local ok, t = pcall(C_Calendar.EventGetInviteResponseTime, i)
    if not ok or type(t) ~= "table" or Compat.IsSecret(t.year) then return nil end
    local year = tonumber(t.year)
    if not year or year < 2020 then return nil end
    return Compat.EpochOfRealm({ year = year, month = t.month, day = t.monthDay, hour = t.hour, minute = t.minute })
end

-- The answers an invite can carry (Enum.CalendarStatus), by the names the companion export uses.
local INVITE_STATUS = { [0] = "invited", [1] = "accepted", [2] = "declined", [3] = "confirmed", [4] = "out",
                        [5] = "standby", [6] = "signedup", [7] = "notsignedup", [8] = "tentative" }
Compat.CALENDAR_INVITE_STATUS = INVITE_STATUS

--- What the game holds of the event it has open (after CalendarOpenEvent and its CALENDAR_OPEN_EVENT), as
--- { title, description, creator, eventType, calendarType, startsAt, invites = { { name, status, classFile, answeredAt } } },
--- or nil. A value the client keeps secret is left out; an invite with a secret name is not listed.
function Compat.CalendarEventDetails()
    if not Compat.CalendarAvailable() or not C_Calendar.GetEventInfo then return nil end
    local ok, info = pcall(C_Calendar.GetEventInfo)
    if not ok or type(info) ~= "table" then return nil end
    local plain = Compat.PlainValue
    local t = info.time
    local out = {
        title = plain(info.title), description = plain(info.description), creator = plain(info.creator),
        eventType = plain(info.eventType), calendarType = plain(info.calendarType), invites = {},
        startsAt = type(t) == "table" and Compat.EpochOfRealm({ year = t.year, month = t.month, day = t.monthDay,
            hour = t.hour, minute = t.minute }) or nil,
    }
    local okN, n = pcall(C_Calendar.GetNumInvites)
    for i = 1, (okN and tonumber(n) or 0) do
        local okI, inv = pcall(C_Calendar.EventGetInvite, i)
        if okI and type(inv) == "table" then
            local name = plain(inv.name)
            if type(name) == "string" and name ~= "" then
                out.invites[#out.invites + 1] = { name = name, status = INVITE_STATUS[tonumber(plain(inv.inviteStatus)) or -1],
                    classFile = plain(inv.classFilename), role = plain(inv.role), answeredAt = Compat.CalendarInviteAnsweredAt(i) }
            end
        end
    end
    return out
end

--- Whether the game's own calendar window is open (the player is looking at it, or editing an event there).
function Compat.CalendarWindowShown()
    local frame = rawget(_G, "CalendarFrame")
    return type(frame) == "table" and type(frame.IsShown) == "function" and frame:IsShown() and true or false
end

--- Closes the event the game has open, if any.
function Compat.CalendarCloseEvent()
    if Compat.CalendarAvailable() and C_Calendar.CloseEvent then pcall(C_Calendar.CloseEvent) end
end

--- Saves { title, startsAt, description } onto the open event, from a click, and closes it. With no
--- description the one in the game stays as people wrote it.
function Compat.CalendarApplyEdit(spec)
    if not Compat.CalendarAvailable() then return false, "unavailable" end
    local ok, err = pcall(function()
        C_Calendar.EventSetTitle(spec.title)
        if spec.description ~= nil then C_Calendar.EventSetDescription(spec.description) end
        setEventWhen(spec)
        C_Calendar.UpdateEvent()
    end)
    pcall(C_Calendar.CloseEvent)
    if not ok then return false, tostring(err) end
    return true
end

-- Sends what a lockdown or a settle window held, in order, one at a time: a message that raises is recorded and
-- the rest still go. While the lockdown or the window lasts nothing goes, and the flush waits for its end. Around a
-- loading screen (#478), and until that queue is empty, HELD_BATCH plain lines go every HELD_PACE seconds, not all in
-- one frame; urgent ones (ALERT, sent now) are at the front and all go at once.
function Compat.FlushHeldMessages()
    local held = Compat._held
    if #held == 0 then Compat._pacing = false; return end
    if gated() then return armPoll() end
    local paced = Compat._pacing or settleRecent()
    local budget = paced and Compat.HELD_BATCH or #held
    -- Each held line is tried once a flush: one the send holds again (a lockdown result) waits for the next.
    for _ = 1, #held do
        if not held[1] then break end
        if gated() then return armPoll() end
        if not urgent(held[1]) then
            if budget <= 0 then break end
            budget = budget - 1
        end
        local msg = table.remove(held, 1)
        local left = #held
        local ok = pcall(send, msg, true)
        if not ok then
            if not settleRetry(msg) then record(msg, "error")
            else paced = true; break end   -- back at the front: tried again HELD_PACE on, not in this frame
        end
        if #held > left then break end   -- held again (a lockdown result): it and the rest wait for the next flush
    end
    if paced and #held > 0 then
        Compat._pacing = true
        armPoll(Compat.HELD_PACE)
    else
        Compat._pacing = false
    end
end

local flusher = CreateFrame("Frame")
Compat.RegisterEvent(flusher, "PLAYER_REGEN_ENABLED")
Compat.RegisterEvent(flusher, "ZONE_CHANGED_NEW_AREA")
Compat.RegisterEvent(flusher, "PLAYER_ENTERING_WORLD")
flusher:SetScript("OnEvent", function(_, event, isInitialLogin, isReloadingUi)
    local t = settleClock()
    if event == "PLAYER_ENTERING_WORLD" then
        Compat._seenPEW = true
        if isInitialLogin or isReloadingUi then
            Compat._pewAt, Compat._settleUntil, Compat._settleFirst = nil, nil, nil
        else
            Compat._pewAt = t
            Compat.StartSettle(t)
        end
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        -- Only right after a loading screen: alone, a zone change is a border crossing.
        local pew = Compat._pewAt
        if Compat._seenPEW and pew and t >= pew and t - pew <= Compat.SETTLE_PEW then Compat.StartSettle(t) end
    end
    Compat.FlushHeldMessages()
end)

----------------------------------------------------------------------
-- Names the site keeps (review of #347), and the cut that keeps them whole: here, beside the client's
-- own text rules, so CoreManager and CompanionExport (and every stubbed check that loads them) have
-- them without Utils.
----------------------------------------------------------------------
-- `s` cut to `maxBytes` bytes, never through the middle of a character.
function GuildOS:Utf8Cut(s, maxBytes)
    s = tostring(s or "")
    if #s <= maxBytes then return s end
    local cut = maxBytes
    while cut > 0 and (s:byte(cut + 1) or 0) >= 0x80 and s:byte(cut + 1) < 0xC0 do cut = cut - 1 end
    return s:sub(1, cut)
end

-- Whether `s` is well-formed UTF-8: no stray continuation byte, no character cut short, no overlong
-- form, no surrogate (what the site's decoder would turn into U+FFFD, three bytes longer).
function GuildOS:IsUtf8(s)
    local i, n = 1, #s
    while i <= n do
        local c = s:byte(i)
        local need
        local lo, hi = 0x80, 0xBF
        if c < 0x80 then need = 0
        elseif c >= 0xC2 and c <= 0xDF then need = 1
        elseif c == 0xE0 then need, lo = 2, 0xA0
        elseif c == 0xED then need, hi = 2, 0x9F
        elseif c >= 0xE1 and c <= 0xEF then need = 2
        elseif c == 0xF0 then need, lo = 3, 0x90
        elseif c >= 0xF1 and c <= 0xF3 then need = 3
        elseif c == 0xF4 then need, hi = 3, 0x8F
        else return false end
        for j = 1, need do
            local b = s:byte(i + j)
            if not b or b < (j == 1 and lo or 0x80) or b > (j == 1 and hi or 0xBF) then return false end
        end
        i = i + need + 1
    end
    return true
end

-- The words every object already has as a key on the site (guildos-web lib/core-receipt.ts PROTO_KEYS):
-- a core or a guest named so is refused there.
local PROTO_WORDS = { __proto__ = true, constructor = true, prototype = true }

-- Why `s` cannot be a name the site keeps for a core or a guest (guildos-web lib/core-receipt.ts
-- `isName`): "empty", "long" (over `maxBytes`, 48 by default), "char" (a `|`, a control character or
-- broken UTF-8) or "word" (constructor, prototype, __proto__). nil when it can.
function GuildOS:NameProblem(s, maxBytes)
    if type(s) ~= "string" then return "empty" end
    -- Blank as JavaScript's trim() sees it: ASCII spaces, no-break and the other Unicode spaces.
    local bare = s:gsub("[%s]", ""):gsub("\194\160", ""):gsub("\225\154\128", ""):gsub("\226\128[\128-\138\168\169\175]", "")
        :gsub("\226\129\159", ""):gsub("\227\128\128", ""):gsub("\239\187\191", "")
    if bare == "" then return "empty" end
    if #s > (maxBytes or 48) then return "long" end
    if s:find("[%c|]") or not self:IsUtf8(s) then return "char" end
    if PROTO_WORDS[s] then return "word" end
    return nil
end

----------------------------------------------------------------------
-- The game's own windows and Options (GuildOS Lite, issue #480)
-- Lite has no skin: its few windows are the game's frame templates, and its settings live in the game's
-- Options > AddOns. Which template and which options API a client has differs, so both are asked here.
----------------------------------------------------------------------

-- What each template makes, by which a frame can tell it got it: a client that lacks a template makes a bare frame
-- (and only warns), so a pcall cannot tell. Fields first, then the globals a named frame's children take.
local TEMPLATE_MARKS = {
    BasicFrameTemplateWithInset = { fields = { "CloseButton", "Inset", "TitleBg" }, globals = { "CloseButton", "TitleBg" } },
    UIPanelDialogTemplate = { fields = { "Title", "CloseButton" }, globals = { "Close", "TitleBG", "DialogBG" } },
    InterfaceOptionsCheckButtonTemplate = { fields = { "Text", "text" }, globals = { "Text" } },
    UICheckButtonTemplate = { fields = { "Text", "text" }, globals = { "Text" } },
}

local function madeFrom(f, name, tpl)
    local marks = TEMPLATE_MARKS[tpl]
    if not marks then return true end
    for _, k in ipairs(marks.fields) do if rawget(f, k) ~= nil then return true end end
    if name then
        for _, k in ipairs(marks.globals) do if _G[name .. k] ~= nil then return true end end
    end
    return false
end

-- The first frame template of `list` this client knows, made: (frame, template), or nil. A frame that came out
-- without its template's pieces is hidden and the next template tried.
local function firstTemplate(kind, name, parent, list)
    for _, tpl in ipairs(list) do
        local ok, f = pcall(CreateFrame, kind, name, parent, tpl)
        if ok and f then
            if madeFrom(f, name, tpl) then return f, tpl end
            f:Hide()
        end
    end
    return nil
end

--- A plain game window: BasicFrameTemplateWithInset where the client has it, else UIPanelDialogTemplate, else the
--- game's dialog box backdrop. Its title is f.title (a FontString), its close button f.closeBtn. Movable by its
--- title bar, in the DIALOG strata, hidden.
function Compat.StockWindow(name, titleText, width, height)
    local f, tpl = firstTemplate("Frame", name, UIParent, { "BasicFrameTemplateWithInset", "UIPanelDialogTemplate" })
    if not f then
        f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
        if f.SetBackdrop then
            f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
                insets = { left = 11, right = 12, top = 12, bottom = 11 } })
        end
    end
    f:SetSize(width or 360, height or 200)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    -- The template's title and close button, by the names each client gives them.
    local title = f.TitleText or f.Title or (name and _G[name .. "TitleText"]) or (name and _G[name .. "Title"])
    if type(title) ~= "table" or not title.SetText then
        title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOP", 0, tpl and -5 or -16)
    end
    title:SetText(titleText or "")
    f.title = title
    local close = f.CloseButton or (name and _G[name .. "CloseButton"]) or (name and _G[name .. "Close"])
    if type(close) ~= "table" then
        close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
    end
    close:SetScript("OnClick", function() f:Hide() end)
    f.closeBtn = close
    f.contentTop = tpl and -28 or -36   -- below the title bar
    f:Hide()
    return f
end

--- A check box of the game's (the Options' own where the client has it), its label at its right: (button, label).
function Compat.StockCheck(parent, text)
    local b = firstTemplate("CheckButton", nil, parent, { "InterfaceOptionsCheckButtonTemplate", "UICheckButtonTemplate" })
        or CreateFrame("CheckButton", nil, parent)
    local label = b.Text or b.text
    if type(label) ~= "table" or not label.SetText then
        label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", b, "RIGHT", 2, 1)
    end
    label:SetText(text or "")
    return b, label
end

--- `panel` as an AddOns category of the game's Options named `name`: Settings' canvas on retail and the newer Classic
--- clients, InterfaceOptions_AddCategory on the older ones. Returns what OpenAddonOptions opens, or nil.
function Compat.RegisterAddonOptions(panel, name)
    local S = _G.Settings
    if type(S) == "table" and type(S.RegisterCanvasLayoutCategory) == "function" and type(S.RegisterAddOnCategory) == "function" then
        local ok, cat = pcall(S.RegisterCanvasLayoutCategory, panel, name)
        if ok and cat then
            pcall(S.RegisterAddOnCategory, cat)
            return cat
        end
    end
    if type(_G.InterfaceOptions_AddCategory) == "function" then
        panel.name = name
        local ok = pcall(_G.InterfaceOptions_AddCategory, panel)
        if ok then return panel end
    end
    return nil
end

--- Opens the game's Options on `category` (RegisterAddonOptions' answer). False when the client cannot.
function Compat.OpenAddonOptions(category)
    if not category then return false end
    local S = _G.Settings
    if type(S) == "table" and type(S.OpenToCategory) == "function" and type(category) == "table" and category.GetID then
        return (pcall(S.OpenToCategory, category:GetID()))
    end
    local open = _G.InterfaceOptionsFrame_OpenToCategory
    if type(open) == "function" then
        -- The old Options open on the category only from the second call when they were never shown.
        pcall(open, category)
        return (pcall(open, category))
    end
    return false
end
