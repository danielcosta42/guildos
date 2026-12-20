----------------------------------------------------------------------
-- Guild OS - JoinRequests (specs/071-o-recrutamento in guildos-web, "O pedido")
-- A character with no guild asks a guild to take it, and an officer of that guild invites or declines.
-- Both sides live here, and both go through the companion and the site: nothing is sent in the game.
--
-- The guildless side keeps its queue in GuildOSDB.recruitOutbox[character] (account-wide: a guildless
-- character has no guild db worth the name) and writes the open ones to GuildOSDB.recruitOutboxWire on
-- logout, a GOSOUTB1 for the companion to take to the site. The guild's side keeps db.joinRequests[id],
-- fifty at most, read from the site's block (GOSGILD1.joinRequests), and tells the site what was decided
-- through the export's optional `joinRequests`.
--
-- Nothing from the site is believed blindly: names and notes are inert, one line and cut by character;
-- class, level and role are closed sets.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local C_Timer = GuildOS.Timer or C_Timer   -- timed by /gos debug spikes (Core/Core.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local JR = {}
GuildOS.JoinRequests = JR

local Compat = GuildOS.Compat
local L = GuildOS.L

JR.MAX_OPEN       = 3          -- open requests one character may have
JR.EXPIRE_SECONDS = 14 * 86400 -- as on the site
JR.MAX_STORED     = 50         -- rows a guild's client keeps

local NOTE_MAX, NAME_MAX = 120, 48
local KEEP_SECONDS = 30 * 86400    -- a closed entry of the player's own queue is forgotten after this
local ID_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
local ROLES = { TANK = true, HEALER = true, DPS = true }
local SPEC_ROLE = { TANK = "TANK", HEALER = "HEALER", DAMAGER = "DPS" }

local function now() return GetServerTime() end

local function text(v, max)
    local GF = GuildOS.GuildFinder
    return GF and GF.Text(v, max) or nil
end

JR.INVITE_WAIT = 10   -- seconds the game has to say an invite went before the click is forgotten

local function classSet()
    if not JR._classes then
        JR._classes = {}
        for _, c in ipairs(GuildOS.Client.classes or {}) do JR._classes[c] = true end
    end
    return JR._classes
end

-- The three facts about a person that are a closed set or a number; anything else is absent.
local function facts(class, level, role)
    class = classSet()[class] and class or nil
    level = GuildOS.Finite(level)
    if not (level and level == math.floor(level) and level >= 1 and level <= 100) then level = nil end
    role = ROLES[role] and role or nil
    return class, level, role
end

-- Two spellings of one character: the game writes "Chehul Costa", people type the hyphen, and on
-- retail a sender may come with its realm.
local function sameName(a, b)
    a, b = a:lower():gsub("[%s%-]+", " "), b:lower():gsub("[%s%-]+", " ")
    return a == b or a:sub(1, #b + 1) == b .. " " or b:sub(1, #a + 1) == a .. " "
end

-- The confirmation of an invite names the person whole: "Ana" is not "Ana Lima" and "Ana" on this realm is
-- not "Ana-Gallywix". Space and hyphen are one thing, case is none. On retail the realm is compared when
-- both sides have one: the game leaves out this character's own.
local function sameInvited(a, b)
    a, b = a:lower():gsub("[%s%-]+", " "), b:lower():gsub("[%s%-]+", " ")
    if a == b then return true end
    if not GuildOS.Client.isRetail then return false end
    local nameA, realmA = a:match("^(%S+) (.+)$")
    local nameB, realmB = b:match("^(%S+) (.+)$")
    if realmA and realmB then return false end   -- both with a realm, and they are not the same
    return (nameA or a) == (nameB or b)
end

-- In a guild, and on that guild's db: a character that joined or changed guild this session has not
-- resolved to the new one yet (#150), and what it wrote would land in the wrong place.
local function inGuild() return IsInGuild() and GuildOS:IsOnGuildDB() end

local function tell(fn, ...)
    if fn then pcall(fn, ...) end
end

-- The screens that show requests ask to hear when one changes. A screen that errors costs the others nothing.
local listeners = {}
function JR:Listen(fn) listeners[#listeners + 1] = fn end
local function changed()
    for _, fn in ipairs(listeners) do pcall(fn) end
end

----------------------------------------------------------------------
-- The queue of a character with no guild
----------------------------------------------------------------------
local function outbox()
    GuildOSDB.recruitOutbox = GuildOSDB.recruitOutbox or {}
    local me = Compat.PlayerName()
    GuildOSDB.recruitOutbox[me] = GuildOSDB.recruitOutbox[me] or {}
    return GuildOSDB.recruitOutbox[me]
end

-- Expires what is past fourteen days, forgets what closed long ago.
local function pruneOutbox()
    local box, n = outbox(), now()
    for id, e in pairs(box) do
        if e.status == "open" and e.at + JR.EXPIRE_SECONDS <= n then e.status = "expired" end
        if e.status ~= "open" and e.at + KEEP_SECONDS <= n then box[id] = nil end
    end
end

-- This character's requests, the latest first.
function JR:Outbox()
    pruneOutbox()
    local list = {}
    for _, e in pairs(outbox()) do list[#list + 1] = e end
    table.sort(list, function(a, b) if a.at ~= b.at then return a.at > b.at end return a.id < b.id end)
    return list
end

-- The latest request this character made of the guild whose ad is `ad`, or nil.
function JR:Latest(ad)
    for _, e in ipairs(self:Outbox()) do
        if e.key == (ad.u or ad.n) then return e end
    end
end

-- Where a request stands: "stored" (kept here for the companion to take to the site) or "expired". Nil for
-- a request that is not this character's.
function JR:Status(id)
    pruneOutbox()
    local e = outbox()[id]
    if not e then return nil end
    if e.status ~= "open" then return e.status end
    return "stored"
end

-- A character in a guild asks nobody: whatever is left of the queue goes.
local function clearOutbox()
    GuildOSDB.recruitOutbox = GuildOSDB.recruitOutbox or {}
    GuildOSDB.recruitOutbox[Compat.PlayerName()] = nil
end

-- Who is asking: this character's name, class token, level and the role it prefers; what the game
-- will not say is absent.
function JR:Me()
    local _, classFile = UnitClass("player")
    local role
    local prefers = GuildOS:GetMyRoles()
    for _, r in ipairs({ "TANK", "HEALER", "DPS" }) do
        if prefers[r] then role = r; break end
    end
    -- Nobody sets a preferred role before joining a guild: the spec the character is playing says it.
    if not role then
        local _, _, specRole = Compat.SpecOf("player")
        role = SPEC_ROLE[specRole]
    end
    local class, level
    class, level, role = facts(classFile, UnitLevel("player"), role)
    -- On retail the realm travels with the name: a namesake on a connected realm is somebody else.
    local name = Compat.PlayerName()
    if GuildOS.Client.isRetail and name and name ~= "" then name = GuildOS:KeyOfRosterName(name) or name end
    return { character = name, class = class, level = level, role = role }
end

-- Asks `ad`'s guild to take this character. Returns the request, or nil and why: "in-guild", "no-ad"
-- (no ad, or one with no slug: the site could not tell whose guild it is), "too-many" (three are open),
-- "already" (this guild has one open). It waits here until logout, when the companion takes it to the site.
function JR:Send(ad, note)
    if IsInGuild() then return nil, "in-guild" end
    if type(ad) ~= "table" or not ad.n or not ad.u then return nil, "no-ad" end
    local key = ad.u
    pruneOutbox()
    local box, open = outbox(), 0
    for _, e in pairs(box) do
        if e.status == "open" then
            open = open + 1
            if e.key == key then return nil, "already" end
        end
    end
    if open >= self.MAX_OPEN then return nil, "too-many" end

    local id
    repeat
        id = ""
        for _ = 1, 10 do
            local at = math.random(1, #ID_ALPHABET)
            id = id .. ID_ALPHABET:sub(at, at)
        end
    until not box[id]

    local who = self:Me()
    local contacts = {}
    for _, name in ipairs(ad.ct or {}) do
        if #contacts < 3 and text(name, NAME_MAX) then contacts[#contacts + 1] = text(name, NAME_MAX) end
    end
    local e = {
        id = id, character = who.character, class = who.class, level = who.level, role = who.role,
        note = text(note, NOTE_MAX), at = now(), guild = ad.n, slug = ad.u, key = key, ct = contacts, status = "open",
    }
    box[id] = e
    changed()
    return e
end

-- The queue as the companion takes it, on logout: only what is still open. Nothing when there is none.
function JR:WriteWire()
    local requests, n = {}, now()
    for _, entries in pairs(GuildOSDB.recruitOutbox or {}) do
        for _, e in pairs(entries) do
            if e.status == "open" and e.slug and e.at + self.EXPIRE_SECONDS > n then
                requests[#requests + 1] = { id = e.id, slug = e.slug, character = e.character, class = e.class,
                    level = e.level, role = e.role, note = e.note, at = e.at }
            end
        end
    end
    if #requests == 0 then GuildOSDB.recruitOutboxWire = nil; return end
    table.sort(requests, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.id < b.id end)
    local wire = GuildOS.Companion:Pack("GOSOUTB1:", { fmt = "GOSOUTB1", v = 1, requests = requests })
    if wire then GuildOSDB.recruitOutboxWire = wire end
end

----------------------------------------------------------------------
-- The guild's rows
----------------------------------------------------------------------
local function store()
    -- Off the guild's own db a write would land in the db of another guild, or of none: it lands nowhere.
    if not GuildOS:IsOnGuildDB() then return {} end
    GuildOS.db.joinRequests = GuildOS.db.joinRequests or {}
    return GuildOS.db.joinRequests
end

-- Drops what is not a row (a damaged save must not break a screen) and expires what is past its days.
local function expireRows()
    local n, rows = now(), store()
    for id, r in pairs(rows) do
        if type(r) ~= "table" or type(r.id) ~= "string" or type(r.character) ~= "string" or type(r.at) ~= "number" then
            rows[id] = nil
        elseif r.status == "open" and r.at + JR.EXPIRE_SECONDS <= n then
            r.status = "expired"
        end
    end
end

-- Room for one more row: drops the oldest closed one past the cap. False when all fifty are open.
local function makeRoom()
    local rows, count, oldest = store(), 0, nil
    for _, r in pairs(rows) do
        count = count + 1
        if r.status ~= "open" and (not oldest or r.at < oldest.at) then oldest = r end
    end
    if count < JR.MAX_STORED then return true end
    if not oldest then return false end
    rows[oldest.id] = nil
    return true
end

local function openFor(character)
    for _, r in pairs(store()) do
        if r.status == "open" and sameName(r.character, character) then return r end
    end
end

-- The rows, open ones first, each group the latest first.
function JR:List()
    expireRows()
    local list = {}
    for _, r in pairs(store()) do list[#list + 1] = r end
    table.sort(list, function(a, b)
        if (a.status == "open") ~= (b.status == "open") then return a.status == "open" end
        if a.at ~= b.at then return a.at > b.at end
        return a.id < b.id
    end)
    return list
end

function JR:OpenCount()
    expireRows()
    local n = 0
    for _, r in pairs(store()) do if r.status == "open" then n = n + 1 end end
    return n
end

function JR:Prune()
    expireRows()
    pruneOutbox()
end

local function me() return Compat.PlayerName() end

-- Whether this character may close a request. The game's right to invite can reach below the guild's
-- officers: that person invites, and closes nothing.
function JR:CanDecide()
    return inGuild() and GuildOS:IsOfficer()
end

-- An officer's decision, once: the first one stands. It reaches the site with the next export. A refusal
-- says why: from the click on Decline or from the game's line after an invite, it would otherwise be
-- nothing happening.
function JR:Decide(id, status)
    if status ~= "invited" and status ~= "declined" then return false end
    if not self:CanDecide() then
        GuildOS:Print(L["Only an officer can close a request: this one stays open."])
        return false
    end
    expireRows()
    local r = store()[id]
    if not r or r.status ~= "open" then
        GuildOS:Print(L["This request is already closed."])
        return false
    end
    r.status, r.decidedBy, r.decidedAt = status, me(), now()
    changed()
    return true
end

-- Whether Invite would act: the request is open and this player may invite. Nobody here can know whether the
-- person is online: the game says so when the invite goes (see onSystem), and a refused name leaves the row open.
function JR:CanInvite(id)
    local r = inGuild() and store()[id] or nil
    return r ~= nil and r.status == "open" and CanGuildInvite() and true or false
end

local pending = {}   -- [id] = when the invite was sent: waiting for the game to say it went

-- The game's guild invite, with the name as the game gave it (retail: cut to the plain one on this
-- character's realm). Only ever called from a button's OnClick, and there is no path here that invites by
-- itself (a button's click is the hardware event C_GuildInfo.Invite wants, #449). On WoW: Forever the game
-- lets no addon invite: the /ginvite line is said for the player to type (Compat.GuildInvite, #256). The row
-- is not closed here: the game's own line does that (see onSystem), so a person who is offline, or a
-- name the game refused, leaves it open for another try.
function JR:Invite(id, confirmed)
    if not self:CanInvite(id) then return false end
    local Import = GuildOS.CompanionImport
    local name = store()[id].character
    -- The alliance has banned them (#408): the officer reads why first, and "Invite anyway" comes back here.
    local BL = GuildOS.BanList
    if not confirmed and BL and BL.HoldInvite and BL:HoldInvite(name, function() JR:Invite(id, true) end) then
        return false
    end
    pending[id] = now()
    GuildOS.Compat.GuildInvite(Import and Import.PlainName(name) or name)
    return true
end

-- "You have invited X to join your guild.": the only word the game gives that an invite went. A line the
-- client keeps secret, one for another name or one that comes late closes nothing: the error is always
-- toward not claiming what did not happen (the ingest closes the row as joined when the roster has them).
local function onSystem(_, _, msg)
    if next(pending) == nil or type(msg) ~= "string" or Compat.IsSecret(msg) or not ERR_GUILD_INVITE_S then return end
    local args = GuildOS:MatchFormat(msg, ERR_GUILD_INVITE_S)
    local name = args and args[1]
    if not name then return end
    local n = now()
    for id, at in pairs(pending) do
        local r = store()[id]
        if n - at > JR.INVITE_WAIT or not r or r.status ~= "open" then
            pending[id] = nil
        elseif sameInvited(r.character, name) then
            pending[id] = nil
            JR:Decide(id, "invited")
        end
    end
end

----------------------------------------------------------------------
-- What the site knows (GOSGILD1.joinRequests) and what it is told (the export's joinRequests)
----------------------------------------------------------------------
local FROM_SITE = { invited = "invited", joined = "invited", declined = "declined", expired = "expired" }

-- Reads the block's requests into the rows: a new open one becomes a row, a decision made on Discord
-- closes the row it names, a closed one this client never had is not worth keeping. It runs at the start,
-- when the rank is not known yet, and again from the officers' start, when it is: so a new row waits as
-- `unheard` until an officer's client reads it, and the officer hears of it once, as of one from the game.
function JR:Refresh()
    local Import = GuildOS.CompanionImport
    local list = inGuild() and Import and Import.SiteJoinRequests and Import:SiteJoinRequests() or nil
    if not list then return end
    local rows = store()
    for _, s in ipairs(list) do
        local r = rows[s.id]
        if r then
            if r.status == "open" and FROM_SITE[s.status] then
                r.status = FROM_SITE[s.status]
                if r.status ~= "expired" then r.decidedBy = L["Discord"] end
            end
        elseif s.status == "open" and not openFor(s.character) and makeRoom() then
            local class, level, role = facts(s.class, s.level, s.role)
            rows[s.id] = { id = s.id, character = s.character, class = class, level = level, role = role, note = s.note,
                           at = s.at, status = "open", source = s.source, unheard = true }
        end
    end
    expireRows()
    if GuildOS:IsOfficer() then
        for _, r in pairs(rows) do
            if r.unheard then
                r.unheard = nil
                if r.status == "open" then tell(GuildOS.JoinRequestsHeard, GuildOS, r) end
            end
        end
    end
    changed()
end

-- The rows as the site's GoscompJoinRequest, nil with none. Expired ones are not told: the site has its
-- own clock for them.
function JR:ForExport()
    if GuildOS.Client.isAnniversary or not inGuild() then return nil end
    expireRows()
    local out = {}
    for _, r in pairs(store()) do
        if r.status == "open" or r.status == "invited" or r.status == "declined" then
            out[#out + 1] = { id = r.id, character = r.character, class = r.class, level = r.level, role = r.role,
                note = r.note, at = r.at, status = r.status, decidedBy = r.status ~= "open" and r.decidedBy or nil }
        end
    end
    if #out == 0 then return nil end
    table.sort(out, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.id < b.id end)
    return out
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------
function JR:Initialize()
    if GuildOS.Client.isAnniversary or self._started then return end
    self._started = true

    -- Entering a guild ends the asking: the queue is cleared.
    local frame = CreateFrame("Frame")
    Compat.RegisterEvent(frame, "PLAYER_GUILD_UPDATE")
    frame:SetScript("OnEvent", function()
        GuildOS:SafeCall(function()
            if IsInGuild() then clearOutbox(); changed() end
        end)
    end)
    local chat = CreateFrame("Frame")
    Compat.RegisterEvent(chat, "CHAT_MSG_SYSTEM")
    chat:SetScript("OnEvent", function(...) GuildOS:SafeCall(onSystem, ...) end)

    if IsInGuild() then clearOutbox() end
    -- The site's requests, a second after login (issue #484): decoding the guild's block was some 25 ms of the login's
    -- one frame in a big guild. The officers' start reads them again once the rank is known (Core's OFFICER_START).
    if C_Timer and C_Timer.After then
        Compat.After(1, function() GuildOS:SafeCall(JR.Refresh, JR) end)
    else
        GuildOS:SafeCall(JR.Refresh, JR)
    end
    pruneOutbox()
end
