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

-- A deep copy. A table met again on its own path (a cycle) is left out; one met twice elsewhere is copied twice, as
-- the SavedVariables writer does.
local function copy(v, path)
    if type(v) ~= "table" then return v end
    path = path or {}
    if path[v] then return nil end
    path[v] = true
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x, path) end
    path[v] = nil
    return t
end

-- A guild's database: "<guild>-<realm>" (GuildOS.IsGuildDBKey, Core/Utils.lua).
local function isGuildDB(k, v)
    return type(k) == "string" and type(v) == "table" and k:find("-", 1, true) ~= nil
end

-- The full addon's own export and pack (CompanionExport): never Lite's.
local NOT_COPIED = { __companion = true, __companionAt = true, __companionByGuild = true, __companionSelf = true }

local REFRESH = 24 * 60 * 60   -- seconds a copy is kept before the next logout makes another

--- The full addon's SavedVariables (`src`, GuildOSDB) as Lite's next database: every account-level key and every
--- guild's database, a guild's DROPPED keys and the full addon's export left out. Built into a new table, which the
--- caller puts in place only when it is whole. Nil (nothing to do) once Lite has run alone (`dst.__liteRan`), or while
--- the copy in `dst` is under REFRESH old.
local function Migrate(src, dst, now)
    if type(src) ~= "table" then return nil end
    now = now or (time and time()) or 0
    if type(dst) == "table" then
        if dst.__liteRan then return nil end
        local m = dst.__migrated
        if type(m) == "table" and tonumber(m.at) and now - m.at < REFRESH and now >= m.at then return nil end
    end
    local out, guilds = {}, 0
    for k, v in pairs(src) do
        if isGuildDB(k, v) then
            local g = {}
            for gk, gv in pairs(v) do
                if not DROPPED[gk] then g[gk] = copy(gv) end
            end
            out[k] = g
            guilds = guilds + 1
        elseif not NOT_COPIED[k] then
            out[k] = copy(v)
        end
    end
    out.__migrated = { from = "GuildOS", at = now, guilds = guilds }
    return out
end
GuildOSLite_Migrate = Migrate   -- tools/lite-boot.lua

-- /gos lite (issue #480): what Lite is doing, line by line. `alone`: Lite runs (else it rests beside the full addon).
local function statusLines(alone)
    local G = GuildOS
    local L = G and G.L or setmetatable({}, { __index = function(_, k) return k end })
    local function when(at)
        at = tonumber(at)
        if not at or at <= 0 then return L["never"] end
        return (G and G.DateText) and G:DateText(at, " %H:%M") or date("%Y-%m-%d %H:%M", at)
    end
    local out = {}
    out[#out + 1] = string.format(alone and L["GuildOS Lite %s: running."]
        or L["GuildOS Lite %s: resting, the full GuildOS is loaded and does everything."], tostring(G and G.VERSION or "?"))
    local db = GuildOSLiteDB
    local m = type(db) == "table" and db.__migrated
    if type(m) == "table" then
        out[#out + 1] = string.format(L["Copied from the full GuildOS: %s, %d guild database(s)."], when(m.at), tonumber(m.guilds) or 0)
    else
        out[#out + 1] = L["Nothing copied from the full GuildOS."]
    end
    if type(db) == "table" and db.__liteRan then out[#out + 1] = L["Lite has run on its own: its database is its own now."] end
    if not alone or not G then return out end
    local Co, I = G.Companion, G.CompanionImport
    out[#out + 1] = string.format(L["Publishing to guildos.me: %s. Export written: %s."],
        (Co and Co:IsEnabled()) and L["on"] or L["off"], when(type(GuildOSDB) == "table" and GuildOSDB.__companionAt))
    local ack = I and I:Ack()
    out[#out + 1] = string.format(L["The companion's inbox (Interface/AddOns/GuildOSLite/Inbox.lua): %s, written %s."],
        (I and I:InboxHasBlocks()) and L["has data"] or L["empty"], when(ack))
    local F = G.Family
    local fam = F and G.db and F:Get()
    out[#out + 1] = fam and string.format(L["Family: %s, %d guilds; its channel: %s."], fam.main or "?", #(fam.guilds or {}),
        F:ChannelIndex() and L["joined"] or L["not joined (/gos family join)"])
        or L["Family: none heard yet. guildos.me sends it through the companion, or an officer's GuildOS relays it."]
    return out
end

if gate then
    GuildOSInbox, GuildOSInboxAck = gate.inbox, gate.ack
    -- /gos lite from the full addon (Core/Commands.lua): Lite says it rests.
    GuildOSLite_Status = function() return statusLines(false) end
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
            local ok, copied = pcall(Migrate, GuildOSDB, GuildOSLiteDB)
            if ok and copied then GuildOSLiteDB = copied end   -- whole, or not at all
        end
    end)
    return
end

-- Alone.
function GuildOS:LiteStatus()
    for _, line in ipairs(statusLines(true)) do self:Print(line) end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    if type(GuildOSLiteDB) == "table" then GuildOSLiteDB.__liteRan = true end
end)
GuildOS._loadEnd = debugprofilestop and debugprofilestop() or nil
