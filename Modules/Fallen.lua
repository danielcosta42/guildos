----------------------------------------------------------------------
-- Guild OS - The fallen of a Hardcore realm (issue #786, the site's specs/208)
--
-- On a Hardcore realm of WoW: Forever a death is for good: the character stays in the guild as a ghost, and the guild
-- roster API says nothing of it. This module keeps who died, so the roster, the cores and the raid invites leave them
-- out. It does nothing on any other realm (Compat.IsHardcore).
--
-- How a death is learnt (`how`):
--   self     my own client: PLAYER_DEAD, or a ghost at login;
--   heard    the game's own announcement (HARDCORE_DEATHS), for a name on the guild roster;
--   officer  an officer's mark, or undoing one;
--   armory   the site, from Blizzard's profile;
--   reborn   an officer's client saw a new character under the name (undoes).
--
-- One record per character: db.fallen[key] = { key, at, changedAt, by, how, level?, undone?, guid? }, clocks in seconds,
-- `guid` this client's only. Two copies meet by `Beats` (the site's fallen-wire.ts): the newer change wins, on a tie the
-- undone one; an undone record is the word that the character lives, and only an officer's mark or a death after it
-- takes it back. An officer's mark gives way only to an officer's word (or a new character under the name): the rule
-- reads whose word a copy is (`how`), not who passes it on, and a member's copy is always `self`.
--
-- Over the guild (domain "fallen", GUILD only) a member writes only their own characters, an officer anybody. What a
-- member's client hears of somebody else stays on it.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local Fallen = {}
GuildOS.Fallen = Fallen
local L = GuildOS.L

Fallen.DOMAIN = "fallen"
Fallen.EXPORT_MAX = 1000         -- the site's FALLEN_MAX
Fallen.BATCH = 40                -- records per sync envelope
Fallen.KEEP_UNDONE = 180 * 86400 -- an undone record goes on this long, so whoever still holds the death learns it
Fallen.TELL = 30 * 86400         -- at login, a change this recent is told to the guild
Fallen.REBORN_AFTER = 3600       -- a lower level says a new character only this long after the death: a roster can lag
Fallen.KEEP_GONE = 90 * 86400    -- the fallen no longer on the roster
local KEY_MAX, NAME_MAX, MAX_ITEMS = 80, 48, 1000
local SKEW, CLOCK_MAX = 600, 4294967295
local HOWS = { self = true, heard = true, officer = true, armory = true, reborn = true }

----------------------------------------------------------------------
-- Pure (tools/fallen.lua)
----------------------------------------------------------------------
local function isInt(v, lo, hi)
    return type(v) == "number" and v == v and v == math.floor(v) and v >= lo and v <= hi
end
local function isLine(v, max)
    return type(v) == "string" and v:match("%S") ~= nil and #v <= max and not v:find("%c") and not v:find("|", 1, true)
        and v ~= "__proto__" and v ~= "constructor" and v ~= "prototype"
end

--- One record off the network, checked as the site's door checks it (cleanFall), or nil and the field it failed on.
function Fallen.Clean(raw, now)
    if type(raw) ~= "table" then return nil, "object" end
    if not isLine(raw.key, KEY_MAX) then return nil, "key" end
    local ceiling = math.min(CLOCK_MAX, (now or 0) + SKEW)
    if not isInt(raw.at, 1, ceiling) then return nil, "at" end
    if not isInt(raw.changedAt, raw.at, ceiling) then return nil, "changedAt" end
    if not isLine(raw.by, NAME_MAX) then return nil, "by" end
    if type(raw.how) ~= "string" or not HOWS[raw.how] then return nil, "how" end
    if raw.level ~= nil and not isInt(raw.level, 1, 100) then return nil, "level" end
    if raw.undone ~= nil and raw.undone ~= true then return nil, "undone" end
    return { key = raw.key, at = raw.at, changedAt = raw.changedAt, by = raw.by, how = raw.how, level = raw.level, undone = raw.undone }
end

--- Whether copy `a` replaces copy `b` (the site's `beats`).
function Fallen.Beats(a, b)
    if not b then return true end
    if a.changedAt < b.changedAt then return false end
    if b.how == "officer" and not b.undone and a.how ~= "officer" and not (a.how == "reborn" and a.undone) then return false end
    if a.changedAt == b.changedAt then return a.undone == true and not b.undone end
    return not b.undone or a.undone == true or a.how == "officer" or a.at > b.changedAt
end

--- Folds `f` into `s` (records by key). Whether it changed anything.
function Fallen.Merge(s, f)
    local held = s[f.key]
    if not held and f.undone then return false end   -- nothing to undo
    if held then
        if not Fallen.Beats(f, held) then return false end
        f.level = f.level or held.level
        if not f.undone then f.guid = f.guid or held.guid end
    end
    s[f.key] = f
    return true
end

--- The name in the game's announcement: its player link, or the whole text when it is a bare name. Nil otherwise.
function Fallen.NameIn(text)
    if type(text) ~= "string" then return nil end
    local name = text:match("|Hplayer:([^|:]+)")
    if name then return name end
    if text ~= "" and #text <= NAME_MAX and not text:find("[|%d%.!%[%]]") then return text end
    return nil
end

--- Whether the roster line (`level`, `guid`) is a new character under the record's name: another GUID or, where one of
--- the two is not known, a level below the one the character died at, an hour or more after the death.
function Fallen.IsReborn(f, level, guid, now)
    if f.undone then return false end
    if f.guid and guid then return f.guid ~= guid end
    return now - f.at >= Fallen.REBORN_AFTER and type(level) == "number" and level >= 1 and f.level ~= nil and level < f.level
end

----------------------------------------------------------------------
-- The store
----------------------------------------------------------------------
local function now() return GetServerTime() end
local function myName() return GuildOS.Compat.PlayerName() end
local function myKey() return GuildOS:GetPlayerKey(myName()) end
local function localKey(k) return GuildOS.LocalMemberKey and GuildOS:LocalMemberKey(k) or k end
local function onGuild() return not GuildOS.IsOnGuildDB or GuildOS:IsOnGuildDB() end
local function sameGroup(a, b)
    if a == b then return true end
    for _, k in ipairs(GuildOS.GetLinkedChars and GuildOS:GetLinkedChars(a) or {}) do if k == b then return true end end
    return false
end
local function store()
    GuildOS.db.fallen = GuildOS.db.fallen or {}
    return GuildOS.db.fallen
end

--- Whether this realm is a Hardcore one. Everything here asks it first.
function Fallen:Active()
    if not self._active then self._active = GuildOS.Compat.IsHardcore() end   -- a realm never changes in a session
    return self._active == true and GuildOS.db ~= nil
end

--- The record of a character that is dead now, or nil.
function Fallen:Of(key)
    if type(key) ~= "string" or not self:Active() then return nil end
    local f = GuildOS.db.fallen and GuildOS.db.fallen[key]
    return f and not f.undone and f or nil
end
function Fallen:IsFallen(key) return self:Of(key) ~= nil end

--- "Fallen on <date>" for a character, or nil. The local day the client shows elsewhere.
function Fallen:Chip(key)
    local f = self:Of(key)
    return f and string.format(L["Fallen on %s"], GuildOS:DateText(f.at)) or nil
end

local function changed()
    if GuildOS.RefreshRosterUI then GuildOS:SafeCall(GuildOS.RefreshRosterUI, GuildOS) end
end

-- A character's line on the guild roster: its level and GUID, or nil.
local function rosterLine(key)
    for i = 1, GetNumGuildMembers() or 0 do
        local full, _, _, level = GetGuildRosterInfo(i)
        if full and not GuildOS.Compat.IsSecret(full, level) and GuildOS:KeyOfRosterName(full) == key then
            return level, GuildOS.Compat.GuildRosterGUID(i)
        end
    end
end

----------------------------------------------------------------------
-- Writing
----------------------------------------------------------------------
local function wire(f)
    return { key = f.key, at = f.at, changedAt = f.changedAt, by = f.by, how = f.how, level = f.level, undone = f.undone }
end

function Fallen:_Publish(list)
    if not GuildOS.SyncService or #list == 0 then return end
    for i = 1, #list, self.BATCH do
        local batch = {}
        for j = i, math.min(i + self.BATCH - 1, #list) do batch[#batch + 1] = wire(list[j]) end
        GuildOS.SyncService:Publish(self.DOMAIN, "set", { list = batch }, { priority = "BULK" })
    end
end

-- A death or its undoing written by this client, past the copy held here even when that one's clock ran ahead. Told to
-- the guild when this client may speak for the character. Whether it did.
local function write(self, key, how, undone, level, guid)
    if not (self:Active() and onGuild()) or type(key) ~= "string" then return false end
    local s = store()
    local held = s[key]
    if undone and (not held or held.undone) then return false end
    if not undone and held and not held.undone then return false end
    local officer = GuildOS:IsOfficer() and true or false
    local t = math.max(now(), held and held.changedAt + 1 or 0)
    local f = { key = key, at = undone and held.at or t, changedAt = t, by = myName(), how = how, undone = undone or nil,
                level = isInt(level, 1, 100) and level or nil, guid = not undone and guid or nil }
    if not Fallen.Merge(s, f) then return false end
    if officer or sameGroup(key, myKey()) then self:_Publish({ f }) end
    changed()
    return true
end

--- An officer marks a member of the roster as fallen. Whether it did.
function Fallen:Mark(key)
    if not GuildOS:IsOfficer() then return false end
    return write(self, key, "officer", nil, rosterLine(key))
end

--- An officer undoes a death: the detection was wrong, or the mark was. Whether it did.
function Fallen:Undo(key)
    if not GuildOS:IsOfficer() then return false end
    return write(self, key, "officer", true)
end

--- What this client knows of its own character: a death marks it, being alive undoes a mark that is not an officer's.
--- `died`: the game has just said so. A ghost at login does not take back what an officer undid.
function Fallen:CheckSelf(died)
    if not (self:Active() and onGuild()) then return false end
    local dead = GuildOS.Compat.PlayerDead()
    if dead == nil then return false end
    local key = myKey()
    if not key then return false end
    local held = GuildOS.db.fallen and GuildOS.db.fallen[key]
    if dead then
        if not died and held and held.undone and held.how == "officer" then return false end
        return write(self, key, "self", nil, GuildOS.Compat.PlayerLevel(), GuildOS.Compat.PlayerGUID())
    end
    if held and not held.undone and held.how ~= "officer" then return write(self, key, "self", true) end
    return false
end

--- The game announced a death. Only somebody on the guild roster is kept.
function Fallen:OnAnnounced(text)
    if not self:Active() or GuildOS.Compat.IsSecret(text) then return false end
    local name = Fallen.NameIn(text)
    local key = name and GuildOS:RosterKey(GuildOS:SenderName(name))
    if not key then return false end
    if key == myKey() then return self:CheckSelf(true) end
    return write(self, key, "heard", nil, rosterLine(key))
end

--- An officer's client: a new character under a fallen one's name undoes the mark. The number undone.
function Fallen:CheckReborn()
    if not (self:Active() and onGuild() and GuildOS:IsOfficer()) then return 0 end
    local n = 0
    if next(store()) == nil then return n end
    for i = 1, GetNumGuildMembers() or 0 do
        local full, _, _, level = GetGuildRosterInfo(i)
        if full and not GuildOS.Compat.IsSecret(full, level) then
            local key = GuildOS:KeyOfRosterName(full)
            local f = self:Of(key)
            if f and Fallen.IsReborn(f, level, GuildOS.Compat.GuildRosterGUID(i), now()) and write(self, key, "reborn", true) then n = n + 1 end
        end
    end
    return n
end

----------------------------------------------------------------------
-- The guild's copies and the site's
----------------------------------------------------------------------
-- Folds records in; `speaks(f)` says whether the writer may.
local function take(self, list, speaks)
    local s, t, any, mine = store(), now(), false, myKey()
    local aboutMe = false
    for i = 1, math.min(#list, MAX_ITEMS) do
        local f = Fallen.Clean(list[i], t)
        if f then
            f.key = localKey(f.key)
            if f.key and speaks(f) and Fallen.Merge(s, f) then
                any = true
                if f.key == mine then aboutMe = true end
            end
        end
    end
    if any then changed() end
    -- Somebody says I died and I am playing: my own client knows better.
    if aboutMe then self:CheckSelf() end
    return any
end

function Fallen:OnSync(env, sender)
    local d = type(env) == "table" and type(env.data) == "table" and env.data or nil
    if not d or env.act ~= "set" or type(d.list) ~= "table" or type(sender) ~= "string" or sender == "" then return end
    if not (self:Active() and onGuild()) then return end
    local from = GuildOS.SenderKey and GuildOS:SenderKey(sender) or sender
    local officer = GuildOS:IsOfficerByName(sender) and true or false
    take(self, d.list, function(f)
        if officer then return true end
        f.how = "self"   -- a member speaks as nobody else
        return sameGroup(f.key, from)
    end)
end

--- The site's copies (GOSGILD1.fallen): it checked who wrote each. Whether anything changed.
function Fallen:TakeSite(list)
    if not self:Active() then return false end
    local Import = GuildOS.CompanionImport
    list = list or (Import and Import.Fallen and Import:Fallen()) or nil
    if type(list) ~= "table" then return false end
    return take(self, list, function() return true end)
end

--- What this client may say to the guild: an officer every record still worth telling, a member their own.
function Fallen:PublishMine()
    if not (self:Active() and onGuild()) then return end
    local officer, me, t, list = GuildOS:IsOfficer(), myKey(), now(), {}
    for key, f in pairs(store()) do
        if (officer or sameGroup(key, me)) and t - f.changedAt < self.TELL then list[#list + 1] = f end
    end
    self:_Publish(list)
end

--- Every record, for an officer's answer to a sync request.
function Fallen:Backfill()
    if not (self:Active() and GuildOS:IsOfficer()) then return end
    local list = {}
    for _, f in pairs(store()) do list[#list + 1] = f end
    self:_Publish(list)
end

--- Up to the site (GOSCOMP1.fallen), the newest change first. `own`: my own characters' only. Nil with none.
function Fallen:ForExport(own)
    if not self:Active() then return nil end
    local me, out = myKey(), {}
    for key, f in pairs(GuildOS.db.fallen or {}) do
        if not own or sameGroup(key, me) then out[#out + 1] = wire(f) end
    end
    table.sort(out, function(a, b)
        if a.changedAt ~= b.changedAt then return a.changedAt > b.changedAt end
        return a.key < b.key
    end)
    for i = #out, self.EXPORT_MAX + 1, -1 do out[i] = nil end
    return #out > 0 and out or nil
end

--- Drops the undone past their time and the fallen long gone from the roster. The number dropped.
function Fallen:Prune()
    if not self:Active() then return 0 end
    local s, t, n = store(), now(), 0
    local here, known = {}, (GetNumGuildMembers() or 0) > 0
    for i = 1, known and GetNumGuildMembers() or 0 do
        local full = GetGuildRosterInfo(i)
        if full and not GuildOS.Compat.IsSecret(full) then here[GuildOS:KeyOfRosterName(full)] = true end
    end
    for key, f in pairs(s) do
        local age = t - f.changedAt
        if (f.undone and age > self.KEEP_UNDONE) or (known and not here[key] and age > self.KEEP_GONE) then
            s[key] = nil
            n = n + 1
        end
    end
    return n
end

----------------------------------------------------------------------
-- The game's events
----------------------------------------------------------------------
local REBORN_EVERY = 60   -- seconds between two looks at the roster for new characters
function Fallen:_Start()
    if self._frame or not self:Active() then return end
    local Compat = GuildOS.Compat
    local f = CreateFrame("Frame")
    self._frame = f
    Compat.RegisterEvent(f, "PLAYER_DEAD")
    Compat.RegisterEvent(f, "PLAYER_ALIVE")
    Compat.RegisterEvent(f, "PLAYER_UNGHOST")
    Compat.RegisterEvent(f, "HARDCORE_DEATHS")
    Compat.RegisterEvent(f, "GUILD_ROSTER_UPDATE")
    f:SetScript("OnEvent", function(_, event, text)
        if event == "HARDCORE_DEATHS" then
            GuildOS:SafeCall(Fallen.OnAnnounced, Fallen, text)
        elseif event == "GUILD_ROSTER_UPDATE" then
            if not Fallen._rebornSoon then
                Fallen._rebornSoon = true
                Compat.After(REBORN_EVERY, function()
                    Fallen._rebornSoon = nil
                    GuildOS:SafeCall(Fallen.CheckReborn, Fallen)
                end)
            end
        else
            GuildOS:SafeCall(Fallen.CheckSelf, Fallen, event == "PLAYER_DEAD")
        end
    end)
end

function Fallen:Initialize()
    if GuildOS.SyncService then
        GuildOS.SyncService:On(self.DOMAIN, function(env, sender) Fallen:OnSync(env, sender) end)
    end
    self:_Start()
    -- After the login, when the game's rules, the roster and my own state have arrived.
    GuildOS.Compat.After(12, function()
        self:_Start()
        GuildOS:SafeCall(Fallen.TakeSite, Fallen)
        GuildOS:SafeCall(Fallen.CheckSelf, Fallen)
    end)
    GuildOS.Compat.After(28, function()
        GuildOS:SafeCall(Fallen.Prune, Fallen)
        GuildOS:SafeCall(Fallen.PublishMine, Fallen)
    end)
end
