----------------------------------------------------------------------
-- GuildOS Lite - Done (issue #480)
-- The Lite TOC's last file.
--
-- Yielding (Lite/Gate.lua found the full GuildOS loaded): every shared file returned at its first line, so this puts
-- back the companion's drop box the full addon read (Lite's own Inbox.lua assigned the same globals), says once at
-- login that both are enabled, and at logout copies the full addon's database into Lite's (Migrate), until Lite has
-- run on its own once. Nothing else of Lite runs: the full addon does everything.
--
-- Alone: marks the end of the files' load (/gos debug perf's "boot files"), and that Lite has run on its own, which
-- ends the copying: from then on Lite's database is its own and is never overwritten.
----------------------------------------------------------------------
local ADDON = ...
local gate = GuildOSLite_Gate

-- What the copy leaves out: what only the full addon's in-game extras keep (guild bank, groups, the alliance room,
-- moderation, recruitment scanner, notes, polls, birthdays...). Lite never reads them.
local DROPPED = {
    activation = true, allianceChatLog = true, allianceHidden = true, alliancePrefs = true, birthdaySaid = true,
    birthdayTold = true, birthdays = true, bulletin = true, chatTweaks = true, craftReagents = true, craftYield = true,
    cta = true, digest = true, guildBank = true, guildRecruitment = true, lfgBoard = true, lfgGroups = true,
    lfgPrefs = true, mentions = true, modAlerts = true, modPresets = true, modPresetsB8 = true,
    modPresetsRankTime = true, modSeen = true, myRecruitStats = true, noteCommand = true, officerNotes = true,
    polls = true, raidHUDPos = true, raidTools = true, raiderRanksOff = true, raiders = true, recruitParticipate = true,
    recruitScanner = true, recruitStats = true, reminders = true,
}

local function copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x) end
    return t
end

-- A guild's database: "<guild>-<realm>" (GuildOS.IsGuildDBKey, Core/Utils.lua).
local function isGuildDB(k, v)
    return type(k) == "string" and type(v) == "table" and k:find("-", 1, true) ~= nil
end

--- The full addon's SavedVariables (`src`, GuildOSDB) into Lite's (`dst`, GuildOSLiteDB): every account-level key and
--- every guild's database, a guild's DROPPED keys left out. A no-op once Lite has run alone (dst.__liteRan). Returns
--- the number of guild databases copied, or nil when it did nothing.
local function Migrate(src, dst)
    if type(src) ~= "table" or type(dst) ~= "table" or dst.__liteRan then return nil end
    for k in pairs(dst) do dst[k] = nil end
    local guilds = 0
    for k, v in pairs(src) do
        if isGuildDB(k, v) then
            local g = {}
            for gk, gv in pairs(v) do
                if not DROPPED[gk] then g[gk] = copy(gv) end
            end
            dst[k] = g
            guilds = guilds + 1
        elseif k ~= "__companion" and k ~= "__companionAt" then   -- the full addon's export is its own
            dst[k] = copy(v)
        end
    end
    dst.__migrated = { from = "GuildOS", at = time and time() or 0, guilds = guilds }
    return guilds
end
GuildOSLite_Migrate = Migrate   -- tools/lite-boot.lua

if gate then
    GuildOSInbox, GuildOSInboxAck = gate.inbox, gate.ack
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:RegisterEvent("PLAYER_LOGOUT")
    f:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LOGIN" then
            local G = GuildOS
            local say = (G and G.Print) and function(s) G:Print(s) end or print
            local L = G and G.L or setmetatable({}, { __index = function(_, k) return k end })
            say(L["GuildOS Lite is resting: the full GuildOS is enabled and does everything Lite does. Disable one of the two in the AddOns list."])
        elseif event == "PLAYER_LOGOUT" then
            local dst = GuildOSLiteDB
            if type(dst) ~= "table" then dst = {}; GuildOSLiteDB = dst end
            pcall(Migrate, GuildOSDB, dst)
        end
    end)
    return
end

-- Alone.
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    if type(GuildOSLiteDB) == "table" then GuildOSLiteDB.__liteRan = true end
end)
GuildOS._loadEnd = debugprofilestop and debugprofilestop() or nil
