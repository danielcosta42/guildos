----------------------------------------------------------------------
-- Guild OS - Utilities
-- Pure helper functions. No business logic, no persistent state writes.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local L = GuildOS.L

----------------------------------------------------------------------
-- A localized message read back into its arguments (issue #160).
-- The client's global strings are format strings, and a language may number its arguments and
-- say them in another order: "%s has been kicked out of the guild by %s." in English,
-- "%1$s wurde von %2$s aus der Gilde geworfen." in German. Reading "%1$s" as text made "%1" a
-- back-reference in the Lua pattern: "invalid capture index" on every system message.
-- The client also fills in a language's grammar, so a message never shows these escapes (#106):
-- Russian declines a name, |3-3(%s), and it reads declined here: a line in the log, where nothing was
-- logged before. French picks "de " or "d'" for |2. Korean picks a particle for what comes before it,
-- |1이;가;, which ends up glued to that argument.
----------------------------------------------------------------------
local MARK = "\001"          -- stands in for a placeholder while the rest is escaped
local formatCache = {}

local function formatPattern(fmt)
    local hit = formatCache[fmt]
    if hit then return hit[1], hit[2], hit[3] end
    local order, tails, n = {}, {}, 0
    local plain = fmt:gsub("|3%-%d+%((.-)%)", "%1")
    local marked = plain:gsub("%%(%d*)%$?([sd])()", function(index, kind, after)
        n = n + 1
        order[n] = tonumber(index) or n
        tails[n] = { plain:match("^|1([^;]*);([^;]*);", after) }
        return MARK .. kind
    end)
    marked = marked:gsub("|1[^;]*;[^;]*;", MARK .. "g"):gsub("|2 ?", MARK .. "f")
    local pat = marked:gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    pat = pat:gsub(MARK .. "s", "(.+)"):gsub(MARK .. "d", "(%%d+)"):gsub(MARK .. "g", ".-")
    pat = pat:gsub(MARK .. "f", "d[e'] ?")
    pat = "^" .. pat .. "$"
    formatCache[fmt] = { pat, order, tails }
    return pat, order, tails
end

-- Pure. The arguments of `msg` as `fmt` numbers them (args[1] is the format's first argument,
-- wherever the language says it), as strings; nil when `msg` is not that message.
function GuildOS:MatchFormat(msg, fmt)
    if type(msg) ~= "string" or type(fmt) ~= "string" or fmt == "" then return nil end
    local pat, order, tails = formatPattern(fmt)
    local caps = { msg:match(pat) }
    if caps[1] == nil then return nil end
    local args = {}
    for i, index in ipairs(order) do
        local arg = caps[i]
        for _, tail in ipairs(tails[i]) do
            if tail ~= "" and #arg > #tail and arg:sub(-#tail) == tail then
                arg = arg:sub(1, -#tail - 1)
                break
            end
        end
        args[index] = arg
    end
    return args
end

----------------------------------------------------------------------
-- Alt / Main linking (account-wide attunement propagation)
----------------------------------------------------------------------
-- The officers' links are AltSync's entries, synced per alt (issue #424); `db.altLinks` is the view
-- rebuilt from them. Each officer edit plans the new view and AltSync:Commit writes what changed, and
-- confirms the alts in `confirm` whose link was only unconfirmed (from before #424).
local function commitLinks(self, links, confirm)
    if self.AltSync then return self.AltSync:Commit(links, confirm) end
    self.db.altLinks = links
    return 0
end

-- Pure: `links` with altKey linked to mainKey, a new table, or nil when mainKey is itself an alt (no
-- loop). An alt that was altKey's own follows it to mainKey, so no alt ever points at an alt.
function GuildOS:_PlanLink(links, altKey, mainKey)
    if links[mainKey] then return nil end
    local out = {}
    for k, v in pairs(links) do out[k] = (v == altKey) and mainKey or v end
    out[altKey] = mainKey
    return out
end

function GuildOS:LinkAlt(altKey, mainKey)
    if not self:IsOfficer() then return false end
    if not altKey or not mainKey or altKey == mainKey then return false end
    local planned = self:_PlanLink(self.db.altLinks or {}, altKey, mainKey)
    -- Prevent circular links: mainKey must not itself be an alt
    if not planned then
        self:Print(L["Error: "] .. mainKey .. L[" is already an alt. Unlink it first."])
        return false
    end
    commitLinks(self, planned, { [altKey] = true })
    return true
end

function GuildOS:UnlinkAlt(altKey)
    if not self:IsOfficer() then return false end
    local links = {}
    for k, v in pairs(self.db.altLinks or {}) do links[k] = v end
    links[altKey] = nil
    commitLinks(self, links)
    return true
end

-- Unlink every alt of `mainKey` at once (issue #426: the main left and the officer said the group is over). Officers
-- only. Returns how many alts were unlinked.
function GuildOS:UnlinkGroup(mainKey)
    if not self:IsOfficer() or not mainKey then return 0 end
    local links, n = {}, 0
    for k, v in pairs(self.db.altLinks or {}) do
        if v == mainKey then n = n + 1 else links[k] = v end
    end
    if n > 0 then commitLinks(self, links) end
    return n
end

-- Returns all keys in the same account group as playerKey (includes playerKey itself)
function GuildOS:GetLinkedChars(playerKey)
    local altLinks = (self.db and self.db.altLinks) or {}
    -- Resolve canonical main
    local mainKey = altLinks[playerKey] or playerKey
    local result = { mainKey }
    local seen = { [mainKey] = true }
    for altK, mK in pairs(altLinks) do
        if mK == mainKey and not seen[altK] then
            seen[altK] = true
            table.insert(result, altK)
        end
    end
    return result
end

-- Pure re-point: given an altLinks table and a `group` (canonical main + all
-- its alts, as GetLinkedChars returns), return a NEW altLinks table in which
-- newMain is THE main (no entry) and every OTHER group member (including the
-- old main) points at newMain. The input table is never mutated, and links
-- for chars outside the group are copied through untouched. A group with
-- fewer than 2 members is returned as an unchanged copy. Idempotent: if
-- newMain is already the group's main the output equals the input.
function GuildOS:_RepointGroup(altLinks, group, newMain)
    local out = {}
    for k, v in pairs(altLinks or {}) do out[k] = v end
    if not group or #group < 2 or not newMain then return out end
    for _, k in ipairs(group) do
        if k == newMain then
            out[k] = nil            -- the new main points at nobody
        else
            out[k] = newMain        -- old main + siblings point at newMain
        end
    end
    return out
end

-- Officer-side "set which character is the main" of an existing alt group.
-- Resolves the group via GetLinkedChars, no-ops (returns false) for a group
-- of fewer than 2 or when newMainKey is already the main, then re-points the
-- whole group onto newMainKey and broadcasts once. No circular link can
-- result because newMainKey's own entry is cleared.
function GuildOS:SetMain(newMainKey)
    if not self:IsOfficer() then return false end
    if not newMainKey then return false end
    self.db.altLinks = self.db.altLinks or {}
    local group = self:GetLinkedChars(newMainKey)
    if #group < 2 then return false end                 -- nothing to re-main
    if self.db.altLinks[newMainKey] == nil then return false end  -- already main
    commitLinks(self, self:_RepointGroup(self.db.altLinks, group, newMainKey))
    return true
end

----------------------------------------------------------------------
-- General helpers
----------------------------------------------------------------------
function GuildOS:DeepCopy(orig)
    local copy = {}
    for k, v in pairs(orig) do
        if type(v) == "table" then
            copy[k] = self:DeepCopy(v)
        else
            copy[k] = v
        end
    end
    return copy
end

function GuildOS:GetClassColor(class)
    local c = self.ClassColors[class]
    if c then
        return c.r, c.g, c.b
    end
    return 1, 1, 1
end

function GuildOS:GetClassColorHex(class)
    local r, g, b = self:GetClassColor(class)
    return string.format("%02x%02x%02x", r * 255, g * 255, b * 255)
end

function GuildOS:ColorText(text, r, g, b)
    return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, text)
end

function GuildOS:FormatItemLevel(ilvl)
    if not ilvl or ilvl == 0 then return "|cff888888--|r" end
    -- Retail's item levels move every season: a fixed band would be wrong by the next one (ADR-0026).
    if GuildOS.Client and GuildOS.Client.isRetail then
        local c = self.QualityColors[1]
        return self:ColorText(tostring(ilvl), c.r, c.g, c.b)
    end
    local color
    if ilvl >= 141 then      -- T6+
        color = self.QualityColors[5]
    elseif ilvl >= 128 then   -- T5
        color = self.QualityColors[4]
    elseif ilvl >= 110 then   -- T4/Heroic
        color = self.QualityColors[3]
    elseif ilvl >= 85 then    -- Normal dungeons
        color = self.QualityColors[2]
    else
        color = self.QualityColors[1]
    end
    return self:ColorText(tostring(ilvl), color.r, color.g, color.b)
end

-- Whether a realm is part of who somebody is: on TBC Anniversary, and on retail, where a guild
-- spans connected realms and "Ana-Azralon" and "Ana-Gallywix" are two people. Not on WoW: Forever,
-- which has no realms that set players apart (issue #95). A client table with no isRetail is
-- Forever, as every Forever harness stubs it.
function GuildOS:RealmBound()
    local c = GuildOS.Client
    if not c then return true end
    return (c.isAnniversary or c.isRetail) and true or false
end

local function isRetail() return GuildOS.Client and GuildOS.Client.isRetail end

-- A realm as retail spells it in its roster and every addon-message sender: no spaces, no
-- hyphens ("Tol Barad" -> "TolBarad", "Azjol-Nerub" -> "AzjolNerub"). A hyphen left in would
-- also cut the key in two wherever a site splits name from realm.
local function normalizedRealm(realm)
    return (realm:gsub("[%s%-]", ""))
end

-- The realm this character had, from the account's record of its characters (AltAutoDetect's
-- accountChars): its own latest entry with a realm, else the account's when every character with
-- one agrees; nil with neither. Read once per accountChars table: the one the SavedVariables load is
-- a new table, and while the client answers no realm nothing adds one with a realm to it.
local savedRealm, scanned
local function rememberedRealm()
    local chars = type(GuildOSDB) == "table" and GuildOSDB.accountChars
    if type(chars) ~= "table" then return nil end
    if chars == scanned then return savedRealm end
    scanned = chars
    local me = GuildOS.Compat and GuildOS.Compat.PlayerName()
    local mine, mineTs, account
    for _, c in pairs(chars) do
        local realm = type(c) == "table" and c.realm
        if type(realm) == "string" and realm ~= "" then
            local ts = tonumber(c.ts) or 0
            if c.name == me and (not mine or ts > mineTs) then mine, mineTs = realm, ts end
            if account == nil then account = realm elseif account ~= realm then account = false end
        end
    end
    savedRealm = mine or account or nil
    return savedRealm
end

-- The client's realm name, GetRealmName(). WoW: Forever's client has answered it with "" since its
-- patch of 2026-11-21 (issue #394), and every key saved before carries the realm it answered then:
-- the guild's db, each member and the guild the site knows. With it empty they all changed, and the
-- addon opened an empty db over the intact one. On Forever (not RealmBound) an empty answer is the
-- realm this character had; with none saved, "" as the client gave it.
-- ponytail: a character first seen after that patch has no realm to remember, so if the client
-- ever answers one again its keys change once; a realm stored per character would cover it.
function GuildOS:RealmName()
    local realm = GetRealmName()
    if (realm and realm ~= "") or self:RealmBound() then return realm end
    return rememberedRealm() or realm
end

-- The client's realm for member keys: RealmName(), else GetNormalizedRealmName() (a
-- client with no realm name may still suffix roster names with a normalized one), else
-- nil; "" counts as nothing. Anniversary always answers the first, so its keys keep their bytes.
-- Retail asks for the normalized one first: that is how its roster writes everybody (#165).
function GuildOS:GetClientRealm()
    local realm
    if isRetail() and GetNormalizedRealmName then realm = GetNormalizedRealmName() end
    if not realm or realm == "" then realm = GuildOS:RealmName() end
    if not realm or realm == "" then realm = GetNormalizedRealmName and GetNormalizedRealmName() end
    if realm == "" then return nil end
    if realm and isRetail() then realm = normalizedRealm(realm) end
    return realm
end

-- The realm a guild is from. On retail a guild spans connected realms, so it is its home realm
-- (GetGuildInfo's fourth answer, nil when it is this character's own), normalized: one guild,
-- whichever of its realms a character is on. Elsewhere the client's (RealmName). The guild's database
-- key and the companion payload's guildKey both use it (ADR-0026, issues #182, #394).
function GuildOS:GuildRealm()
    if isRetail() then
        local home = IsInGuild() and select(4, GetGuildInfo("player"))
        if not home or home == "" then home = GetRealmName() end
        return home and normalizedRealm(home)
    end
    return self:RealmName()
end

-- The roster pass's readers (Core/Core.lua: GuildOS:InRosterPass and the snapshot). A harness that loads this file
-- without Core.lua reads the client directly, as everywhere outside a pass.
if not GuildOS.InRosterPass then
    function GuildOS:InRosterPass(fn, ...) return fn(...) end
    function GuildOS.RosterCount() return GetNumGuildMembers() end
    function GuildOS.RosterInfo(i) return GetGuildRosterInfo(i) end
    function GuildOS.RosterLastOnline(i) if GetGuildRosterLastOnline then return GetGuildRosterLastOnline(i) end end
    function GuildOS:RosterChanged() end
    function GuildOS:RosterOnline()
        local n = 0
        for i = 1, GetNumGuildMembers() or 0 do
            local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
            if name and online then n = n + 1 end
        end
        return n
    end
end

-- A member's key is "Name-Realm", byte for byte as it has always been. WoW: Forever has
-- no realms: when neither the caller nor the client gives one, the key is the name alone.
-- "First Last" and "Anne-Marie" then split on the first hyphen and rejoin to themselves,
-- so every split-and-rejoin site keeps a stable key.
--
-- On WoW: Forever the realm is always this client's (issue #95). Forever has no realms that set
-- players apart (a name is unique in its region) and its guild roster gives none, yet
-- GetRealmName() answers a name, and not the same one across a guild: on the beta,
-- "Classic Beta PvE" for one member and "Classic Beta PvE 2" for another. A realm taken from a
-- broadcast or a sender keyed a guildmate apart from their own roster line.
function GuildOS:GetPlayerKey(name, realm)
    if not name or name == "" then return nil end
    -- Inside a roster pass the same name and realm were keyed already (GuildOS._PassKeyMemo, Core/Core.lua).
    local memo = GuildOS._PassKeyMemo and GuildOS._PassKeyMemo()
    if memo then
        local byRealm = memo[realm or false]
        if not byRealm then byRealm = {}; memo[realm or false] = byRealm end
        local key = byRealm[name]
        if key == nil then
            key = GuildOS:_PlayerKey(name, realm) or false
            byRealm[name] = key
            GuildOS._PassKeyStored()
        end
        return key or nil
    end
    return GuildOS:_PlayerKey(name, realm)
end

function GuildOS:_PlayerKey(name, realm)
    if not self:RealmBound() then realm = nil end
    if not realm or realm == "" then realm = GuildOS:GetClientRealm() end
    if not realm then return name end
    -- Retail: a realm from GetRealmName() or a unit ("Tol Barad") meets the roster's "TolBarad" (#165).
    if isRetail() then realm = normalizedRealm(realm) end
    return name .. "-" .. realm
end

-- The key of a guild roster line's name: "Bob-Gallywix" with its own realm, "Bob" on this client's.
-- On retail that is what tells two connected-realm namesakes apart (ADR-0026).
function GuildOS:KeyOfRosterName(full)
    return self:GetPlayerKey(full:match("^([^-]+)") or full, full:match("^[^-]+%-(.+)$"))
end

-- Whether names here carry a surname (WoW: Forever), as WhisperTarget asks it.
local function hasSurnames()
    local c = GuildOS.Client
    return (c and c.has and c.has.surnames) and true or false
end

-- A chat or addon-message sender as the guild roster spells it (audit M1, N1, N2). WoW: Forever's names carry a
-- surname: the roster says "Chehul Costa", chat and addon senders "Chehul-Costa", and a whisper may come back as
-- "Chehul Costa-Realm". There the hyphen is the surname's space and the realm goes (Forever has no realms that set
-- players apart): a cut at the first hyphen read every "First-Surname" as the first name alone. A hyphen after a
-- name with a space, or before this client's own realm, is a realm's. Elsewhere the sender is returned as given.
function GuildOS:SenderName(sender)
    if type(sender) ~= "string" or not hasSurnames() then return sender end
    if sender:find(" ", 1, true) then return sender:match("^([^-]+)") or sender end
    local first, rest = sender:match("^([^-]+)%-(.+)$")
    if not first then return sender end
    local surname = rest:match("^([^-]+)") or rest
    local realm = self:GetClientRealm()
    if realm and surname:gsub("%s", ""):lower() == realm:gsub("%s", ""):lower() then return first end
    return first .. " " .. surname
end

-- Whether a guildmate of the roster other than `whole` has the first name `first` (both lower-case): on WoW:
-- Forever "Ana" alone may then be either of them, and is neither's.
function GuildOS:FirstNameTaken(first, whole)
    for key, m in pairs(self.db and self.db.members or {}) do
        local name = type(m) == "table" and type(m.name) == "string" and m.name or (type(key) == "string" and key:match("^([^-]+)"))
        if name then
            local low = name:lower()
            if low ~= whole and low:match("^%S+") == first and low:find(" ", 1, true) then return true end
        end
    end
    return false
end

-- Who is in the group, by lower-case name: { [name] = classFile }, and { [name] = whole name } beside it, for
-- the units `prefix`1 to `prefix``n`. On WoW: Forever each one under the whole "First Surname"
-- (Compat.UnitWholeName), and under the first name alone too when no other member has it and no other
-- guildmate of the roster either (FirstNameTaken), so a list kept by first name (an old wishlist line, a
-- sheet typed in game) still finds them. What is recorded is the whole name the second table gives, never the
-- first name the list held.
function GuildOS:GroupNameMap(prefix, n)
    local map, wholes, firsts = {}, {}, {}
    for i = 1, n or 0 do
        local name, _, classFile = GuildOS.Compat.UnitWholeName(prefix .. i)
        if name then
            local low = name:lower()
            map[low], wholes[low] = classFile or "UNKNOWN", name
            local first = hasSurnames() and low:find(" ", 1, true) and low:match("^%S+")
            if first then firsts[first] = (firsts[first] == nil) and { classFile or "UNKNOWN", name } or false end
        end
    end
    for first, one in pairs(firsts) do
        if one and map[first] == nil and not self:FirstNameTaken(first, one[2]:lower()) then
            map[first], wholes[first] = one[1], one[2]
        end
    end
    return map, wholes
end

-- A name without its realm, the short form a ban, a roster event and the officer check compare: the roster's
-- whole "First Surname" on WoW: Forever (SenderName), what comes before the first hyphen elsewhere.
function GuildOS:ShortName(name)
    if type(name) ~= "string" then return name end
    if hasSurnames() then return self:SenderName(name) end
    return name:match("^([^-]+)") or name
end

-- The member key of a chat or addon-message sender: the key the roster line of that member has.
function GuildOS:SenderKey(sender)
    if type(sender) ~= "string" or sender == "" then return nil end
    return self:KeyOfRosterName(self:SenderName(sender))
end

-- The realm a sender names, as GetMemberRecord and the roster lookup take it: what follows the first hyphen, or nil.
-- On WoW: Forever that hyphen is the surname's space (SenderName) and no realm sets players apart, so it is nil.
function GuildOS:SenderRealm(sender)
    if type(sender) ~= "string" or hasSurnames() then return nil end
    return sender:match("^[^-]+%-(.+)$")
end

-- A realm's bytes as a sender and a key may each spell it: Anniversary's "Living Flame" and "Nek'Rosh" come in an addon
-- sender as "LivingFlame" and "NekRosh", while GetRealmName() and the member key keep the space and the apostrophe.
local function bareRealm(realm) return (realm:gsub("[%s%-']", "")):lower() end

-- Whether an addon sender (or a member key) is this character: the name as PlayerName() gives it ("Ana Costa" on
-- WoW: Forever, the sender's "Ana-Costa"), and a realm, when the sender names one, that is this client's however it
-- is spelled. A key comparison read "Me-LivingFlame" as somebody else than "Me-Living Flame" (#482).
function GuildOS:IsMySender(sender)
    if type(sender) ~= "string" or sender == "" then return false end
    if self:ShortName(sender) ~= self.Compat.PlayerName() then return false end
    local realm = self:SenderRealm(sender)
    if not realm or realm == "" then return true end
    local mine = self:GetClientRealm() or GetRealmName()
    return type(mine) == "string" and bareRealm(realm) == bareRealm(mine)
end

-- A number off the network, or nil. tonumber takes "nan" and "inf" as text and reads "1e999" as inf. NaN answers
-- false to every comparison, so it passes any check written as a refusal, and inf passes any "> 0"; and neither may
-- ever reach a saved table, where a NaN is an unknown risk to the whole GuildOSDB file.
function GuildOS.Finite(v)
    local n = tonumber(v)
    if n and n == n and n ~= math.huge and n ~= -math.huge then return n end
    return nil
end

-- The name as /w takes it: the hyphen where the game spells a surname with a space, or "/w Ana Lima " opens a
-- whisper to Ana with the message "Lima ".
function GuildOS:WhisperTarget(name)
    if self.Client.has.surnames then return (name:gsub(" ", "-")) end
    return name
end

-- The one guildmate whose whole name starts with the first name `first` (lower-case), from the roster and the
-- members' records, or nil when none or several have it.
local function onlyWholeNameOf(first)
    local found
    local function consider(name)
        if type(name) ~= "string" then return true end
        name = name:match("^([^-]+)") or name
        local low = name:lower()
        if not low:find(" ", 1, true) or low:match("^%S+") ~= first then return true end
        if found and found:lower() ~= low then return false end
        found = name
        return true
    end
    for i = 1, (GetNumGuildMembers and GetGuildRosterInfo and GetNumGuildMembers()) or 0 do
        if not consider((GetGuildRosterInfo(i))) then return nil end
    end
    for key, m in pairs(GuildOS.db and GuildOS.db.members or {}) do
        local name = type(m) == "table" and type(m.name) == "string" and m.name or key
        if not consider(name) then return nil end
    end
    return found
end

-- The name to whisper somebody by, before WhisperTarget: WoW: Forever's whole "First Surname", never the first
-- name alone, which /w reads as a first name and takes the message's first word for the surname ("No player named
-- 'Ana Can'"). `key`, when given, is a guildmate's member key: their record's name, else the key's, and a first
-- name alone (a record filed before 2.9.6 under it) is the roster's one member of that first name. Nil when only a
-- first name is known and the roster does not single them out: a surname is never guessed. Elsewhere the name as
-- given, else the key.
function GuildOS:WhisperName(name, key)
    if type(name) ~= "string" or name == "" then name = nil end
    if type(key) ~= "string" or key == "" then key = nil end
    if not hasSurnames() then return name or key end
    local m = key and self.db and self.db.members and self.db.members[key]
    local candidates = { type(m) == "table" and m.name or nil, name, key and key:match("^([^-]+)") }
    local first
    for i = 1, 3 do
        local c = candidates[i]
        if type(c) == "string" and c ~= "" then
            c = self:SenderName(c)
            if c:find(" ", 1, true) then return c end
            first = first or c
        end
    end
    if not (first and key) then return nil end
    return onlyWholeNameOf(first:lower())
end

-- Two versions as major.minor.patch, numbers compared: -1 if a < b, 0 if equal, 1 if a > b. A missing part is 0.
local function versionParts(v)
    local maj, min, pat = strsplit(".", v or "0")
    return tonumber(maj) or 0, tonumber(min) or 0, tonumber(pat) or 0
end
function GuildOS.CompareVersions(a, b)
    local a1, a2, a3 = versionParts(a)
    local b1, b2, b3 = versionParts(b)
    if a1 ~= b1 then return a1 < b1 and -1 or 1 end
    if a2 ~= b2 then return a2 < b2 and -1 or 1 end
    if a3 ~= b3 then return a3 < b3 and -1 or 1 end
    return 0
end

----------------------------------------------------------------------
-- The "No player named" line of our own addon whispers (issue #326).
-- An addon whisper to somebody who has just logged off makes the client print ERR_CHAT_PLAYER_NOT_FOUND_S in every
-- chat frame: a yellow line about a message the player never sent. Every addon whisper of GuildOS notes its target
-- first (GuildOS:NoteWhisper), and the line for a name noted within WHISPER_TRIED_SECONDS is hidden. Each line hidden
-- renews the name's window: a long message leaves in many parts, and each part to somebody gone prints its own line
-- for as long as the parts take to go. Anybody else's line passes.
-- Session state, in GuildOS.State.whispers; made on first use, after Core.lua made GuildOS.State.
----------------------------------------------------------------------
local WHISPER_TRIED_SECONDS = 30 -- seconds the line of a name we whispered stays hidden, renewed by each line hidden

local function whispers()
    local s = GuildOS.State.whispers
    if not s then
        s = { tried = {}, gone = {}, failed = {} } -- [key] = GetTime() it is ours until; fn(name) listeners; errors
        GuildOS.State.whispers = s
    end
    return s
end

-- A name as a whisper target and a "No player named" line can both spell it: no case, hyphens as spaces.
local function whisperKey(name)
    return (name:lower():gsub("[%s%-]+", " "))
end

-- The keys a name answers to: whole, and without what follows its last hyphen. WoW: Forever echoes "First Surname"
-- to a whisper to "First-Surname" or "First Surname-Realm"; elsewhere a realm may come back on a name or not.
local function whisperKeys(name)
    local short = name:match("^(.+)%-[^%-]+$")
    return whisperKey(name), short and whisperKey(short) or nil
end

local function renew(tried, key, now)
    local till = key and tried[key]
    if not till or now > till then return false end
    tried[key] = now + WHISPER_TRIED_SECONDS
    return true
end

local function whisperFail(err)
    local s, msg = whispers(), "Whispers: " .. tostring(err)
    if s.failed[msg] then return end
    s.failed[msg] = true
    GuildOS:RecordError(msg)
end

-- The line for a name we whispered a moment ago. Chat in lockdown is secret: left alone, unread. Every chat frame
-- runs the filter, so what it does more than once for one line must not matter.
local function ourNotFound(msg)
    local s = whispers()
    if GuildOS.Compat.IsSecret(msg) or type(msg) ~= "string" or not next(s.tried) then return false end
    local args = GuildOS:MatchFormat(msg, ERR_CHAT_PLAYER_NOT_FOUND_S)
    local name = args and args[1]
    if not name then return false end
    local now, whole, short = GetTime(), whisperKeys(name)
    local hit = renew(s.tried, whole, now)
    hit = renew(s.tried, short, now) or hit
    if not hit then return false end
    for _, fn in ipairs(s.gone) do
        local ok, err = pcall(fn, name)
        if not ok then whisperFail(err) end
    end
    return true
end

-- A chat frame is no place to raise: a filter that breaks lets the line through and is recorded once.
local function hideNotFound(_, _, msg)
    local ok, hide = pcall(ourNotFound, msg)
    if ok then return hide end
    whisperFail(hide)
    return false
end

-- Puts in the filter that hides those lines, once. True when the client has a chat filter, false when not.
function GuildOS:HideWhisperErrors()
    local s = whispers()
    if s.filtered == nil then
        local ok, added = pcall(GuildOS.Compat.AddChatFilter, "CHAT_MSG_SYSTEM", hideNotFound)
        if not ok then whisperFail(added) end
        s.filtered = (ok and added) and true or false
    end
    return s.filtered
end

-- Notes an addon whisper about to go to `name`: its "No player named" line is hidden for WHISPER_TRIED_SECONDS.
-- Every addon whisper of ours calls it right before it sends. Returns whether a filter is there to hide the line.
function GuildOS:NoteWhisper(name)
    if self.Compat.IsSecret(name) or type(name) ~= "string" or name == "" then return false end
    local s, now = whispers(), GetTime()
    for key, till in pairs(s.tried) do
        if now > till then s.tried[key] = nil end
    end
    local whole, short = whisperKeys(name)
    s.tried[whole] = now + WHISPER_TRIED_SECONDS
    if short then s.tried[short] = now + WHISPER_TRIED_SECONDS end
    return self:HideWhisperErrors()
end

-- `fn(name)` runs for each of those lines hidden, `name` as the line spells it, maybe more than once for one line.
function GuildOS:OnWhisperNotFound(fn)
    local gone = whispers().gone
    gone[#gone + 1] = fn
end

-- How a guildmate's key reads on screen: the name alone when they are on this character's realm, the
-- whole "Name-Realm" when they are not, so connected-realm namesakes never read as one person (#185).
function GuildOS:DisplayKey(key)
    if type(key) ~= "string" or key == "" then return "?" end
    local name, realm = key:match("^([^-]+)%-(.+)$")
    if name and realm == self:GetClientRealm() then return name end
    return key
end

-- Whether somebody is on this guild's roster, by their whole key: a guildmate on a connected realm is,
-- a namesake from a realm the guild is not on is not (issues #183, #185).
function GuildOS:IsGuildmate(playerKey)
    if type(playerKey) ~= "string" or playerKey == "" then return false end
    local name, realm = playerKey:match("^([^-]+)%-(.+)$")
    local idx = GuildOS.Compat.FindGuildRosterIndex(name or playerKey, realm)
    local full = idx and GetGuildRosterInfo(idx)
    return full ~= nil and self:KeyOfRosterName(full) == playerKey
end

-- A member key another client built, as this client keys that member (issue #97). On WoW: Forever
-- a key carries its builder's realm and a guild's clients answer different ones, so a key that
-- arrives inside a payload is rebuilt from its name. Forever names never hold a hyphen (the roster,
-- the senders and UnitName all give "First Surname"), so the name is what comes before the first
-- one. Anniversary keys pass through: there a realm is part of who somebody is.
function GuildOS:LocalMemberKey(key)
    if type(key) ~= "string" or key == "" then return key end
    if self:RealmBound() then return key end
    if key:find("^ally:") then return key end   -- an allied guild's member, realm-free already
    return self:GetPlayerKey(key:match("^([^-]+)") or key)
end

-- A table keyed by member keys, rekeyed with LocalMemberKey. `merge(held, incoming)` settles two
-- records that turn out to be the same member, and only ever sees two tables: a record always
-- beats a value that is not one, whichever came first. Without a merge the first record stays.
function GuildOS:LocalizeMemberTable(t, merge)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do
        local lk = self:LocalMemberKey(k)
        local held = out[lk]
        if held == nil or (type(held) ~= "table" and type(v) == "table") then
            out[lk] = v
        elseif merge and type(held) == "table" and type(v) == "table" then
            out[lk] = merge(held, v)
        end
    end
    return out
end

-- The member-keyed tables a version before issue #97 stored with another client's keys, rekeyed
-- this client's way, each with its own merge for two keys that turn out to be one member. Forever
-- only, at start-up next to RekeyMembersToThisRealm, and once per database: every receive path
-- localizes since, so another pass would only rebuild the same tables (each session's snapshots
-- among them) on every login. Each table is its own step: bad data in one leaves the rest moved,
-- and the database is marked done only when every step was, so a failed one is retried.
function GuildOS:LocalizeStoredMemberTables()
    if self:RealmBound() then return end
    local db = self.db
    if type(db) ~= "table" then return end
    local realm = self:GetClientRealm()
    if realm and db.storedKeysLocalized == realm then return end
    local rt = type(db.raidTracker) == "table" and db.raidTracker or {}
    local function points(pool)
        if type(pool) ~= "table" or type(pool.standings) ~= "table" then return end
        local start = tonumber(type(pool.config) == "table" and pool.config.startingPoints) or 0
        pool.standings = self:LocalizeMemberTable(pool.standings, function(a, b)
            a.current = (a.current or 0) + (b.current or 0) - start
            a.earned  = (a.earned or 0) + (b.earned or 0)
            a.spent   = (a.spent or 0) + (b.spent or 0)
            return a
        end)
    end
    local steps = {
        function()
            for group, recs in pairs(type(rt.attendance) == "table" and rt.attendance or {}) do
                -- The pre-group flat format is RaidTracker:MigrateAttendanceIfNeeded's to spot and rebuild.
                if type(recs) == "table" and recs.raids == nil and recs.lastRaid == nil and recs.raids25 == nil then
                    rt.attendance[group] = self:LocalizeMemberTable(recs, function(a, b)
                        local ra, rb = tonumber(a.raids) or 0, tonumber(b.raids) or 0
                        if rb ~= ra then return rb > ra and b or a end
                        return (tonumber(b.lastRaid) or 0) > (tonumber(a.lastRaid) or 0) and b or a
                    end)
                end
            end
        end,
        -- A session names each player twice, in its player list and in every snapshot: both move,
        -- or attendance rebuilt from them counts the same player late and gone early.
        function()
            for _, session in pairs(type(rt.sessions) == "table" and rt.sessions or {}) do
                if type(session) == "table" then
                    session.players = self:LocalizeMemberTable(session.players)
                    for _, snap in ipairs(type(session.snapshots) == "table" and session.snapshots or {}) do
                        if type(snap) == "table" then snap.members = self:LocalizeMemberTable(snap.members) end
                    end
                    -- And what is kept of them once the night ended (RaidTracker:CompactSession, audit R5).
                    local roll = session.roll
                    if type(roll) == "table" then
                        roll.first, roll.last = self:LocalizeMemberTable(roll.first), self:LocalizeMemberTable(roll.last)
                        roll.people = self:LocalizeMemberTable(roll.people)
                    end
                end
            end
        end,
        function()
            db.officerNotes = self:LocalizeMemberTable(db.officerNotes, function(a, b)
                return GuildOS.OfficerNotes:MergeSheet(a, b)
            end)
        end,
        function()
            db.trials = self:LocalizeMemberTable(db.trials, function(a, b) return GuildOS.TrialTracker:Merge(a, b) end)
        end,
        function()
            db.raiders = self:LocalizeMemberTable(db.raiders, function(a, b)
                return (tonumber(b.updatedAt) or 0) > (tonumber(a.updatedAt) or 0) and b or a
            end)
        end,
        function()
            if type(db.altLinks) ~= "table" then return end
            local links = {}
            for alt, main in pairs(db.altLinks) do
                local la, lm = self:LocalMemberKey(alt), self:LocalMemberKey(main)
                if la ~= lm then links[la] = lm end
            end
            db.altLinks = links
        end,
        function() points(db.points) end,
        -- The disciplinary record (#402): each warning names its member by key.
        function()
            local d = type(db.discipline) == "table" and db.discipline.warnings
            for _, w in pairs(type(d) == "table" and d or {}) do
                if type(w) == "table" and type(w.subject) == "string" then w.subject = self:LocalMemberKey(w.subject) end
            end
        end,
        function()
            for _, core in pairs(type(db.cores) == "table" and db.cores or {}) do
                if type(core) == "table" then
                    local ok = self:SafeCall(points, core.points)
                    core.members = self:LocalizeMemberTable(core.members)
                    core.signups = self:LocalizeMemberTable(core.signups)
                    if not ok then error("a core's points did not move") end   -- not done: retried
                end
            end
        end,
    }
    local done = true
    for _, step in ipairs(steps) do done = self:SafeCall(step) and done end
    if done then db.storedKeysLocalized = realm end
end

-- Members a version before issue #95 stored under the sender's realm move to this client's key,
-- the newer record winning, so nobody is shown without their data or counted twice. Forever
-- only: on Anniversary another realm is another player.
function GuildOS:RekeyMembersToThisRealm()
    if self:RealmBound() then return end
    local members = self.db and self.db.members
    if type(members) ~= "table" then return end
    local moves = {}
    for key, rec in pairs(members) do
        local right = type(rec) == "table" and type(rec.name) == "string" and rec.name ~= ""
            and not (GuildOS.Compat.IsSecret and GuildOS.Compat.IsSecret(rec.name)) and self:GetPlayerKey(rec.name)
        if right and right ~= key then moves[#moves + 1] = { from = key, to = right, rec = rec } end
    end
    for _, mv in ipairs(moves) do
        if members[mv.from] == mv.rec then
            local held = members[mv.to]
            local winner, loser = mv.rec, held
            if held and (tonumber(held.lastUpdate) or 0) >= (tonumber(mv.rec.lastUpdate) or 0) then
                winner, loser = held, mv.rec
            end
            -- What only the older record knew (a look, a spec) is kept, never what it got wrong.
            if loser then
                for k, v in pairs(loser) do
                    if winner[k] == nil then winner[k] = v end
                end
            end
            members[mv.to] = winner
            members[mv.from] = nil
        end
    end
end

-- The roster's own key for somebody on it, built the way the roster frame builds it (the
-- roster name, on the realm its line gives or the player's), so a note typed for them lands
-- where their sheet reads it; then the shown name and the roster's whole name. Nil when
-- nobody on the roster has that name.
function GuildOS:RosterKey(name)
    local idx = self.Compat.FindGuildRosterIndex(name)
    local full = idx and GetGuildRosterInfo(idx)
    if not full then return nil end
    local shown = full:match("^([^-]+)") or full
    return self:GetPlayerKey(shown, full:match("-(.+)$") or GetRealmName()), shown, full
end

-- Exactly somebody's roster name, with or without the realm. The roster lookup cuts at the
-- hyphen, so "Bob-Spineshatter great" would otherwise pass for Bob.
local function isRosterName(self, text)
    local _, shown, full = self:RosterKey(text)
    return shown ~= nil and (text == shown or text == full)
end

-- "<name> <text>" from a slash command. On WoW: Forever a name is two words ("Lethaniel
-- Blightwood"), so the first two are the name when they are somebody on the roster;
-- otherwise the first word, as it always was (issue #49).
function GuildOS:SplitNameAndText(rest)
    rest = strtrim(rest)
    -- A whole name and nothing after it is a name with no note, not "Blightwood" as one.
    if isRosterName(self, rest) then return nil end
    local first, second, after = rest:match("^(%S+)%s+(%S+)%s+(.+)$")
    if first and isRosterName(self, first .. " " .. second) then
        return first .. " " .. second, after
    end
    return rest:match("^(%S+)%s+(.+)$")
end

----------------------------------------------------------------------
-- Member-authored free text
----------------------------------------------------------------------
-- Text a player types (a public note, an LFG note) ends up in FontStrings and
-- in the chat frame on every OTHER player's client, so it cannot be trusted
-- raw: a bare "|" injects a texture (|T...|t), an unterminated colour (|cff...)
-- that bleeds into the rest of the line, or a fake hyperlink (|H...|h). Strip
-- the escape character entirely (escaping to "||" renders literally in frames
-- that do not process escapes, so it is not equivalent) and flatten control
-- characters and runs of whitespace.
--
-- maxBytes, when given, caps the result WITHOUT splitting a UTF-8 codepoint.
-- string.sub counts bytes while SetMaxLetters counts characters, so an
-- accented note from a ptBR/deDE/frFR/esES player is longer in bytes than it
-- looks and a naive sub leaves a half codepoint that renders as a box.
local function utf8Backoff(s)
    local i = #s
    while i > 0 do
        local b = s:byte(i)
        if b < 0x80 or b >= 0xC0 then break end   -- ASCII, or the lead byte
        i = i - 1                                 -- 10xxxxxx continuation
    end
    if i == 0 then return s end
    local lead, need = s:byte(i), 1
    if lead >= 0xF0 then need = 4
    elseif lead >= 0xE0 then need = 3
    elseif lead >= 0xC0 then need = 2 end
    if (#s - i + 1) < need then return s:sub(1, i - 1) end
    return s
end

----------------------------------------------------------------------
-- The record UI/MemberDetail.lua expects.
--
-- MemberDetail does NOT take a raw db.members entry: it needs the same merged
-- view the roster builds (UI/RosterFrame.lua), because `rank` and
-- `classDisplay` come from the LIVE guild roster and are never stored in the
-- synced member data. Passing the raw entry crashes on a nil format argument.
--
-- Returns nil when the character is not on this guild's roster.
----------------------------------------------------------------------
function GuildOS:GetMemberRecord(name, realm)
    if not name or name == "" then return nil end
    local short = name:match("^([^-]+)") or name
    realm = realm or GetRealmName()

    local idx = self.Compat and self.Compat.FindGuildRosterIndex
        and self.Compat.FindGuildRosterIndex(short, realm)
    if not idx then return nil end

    local full, rankName, rankIndex, level, classLoc, zone, note, officerNote,
          isOnline, status, classFile = GetGuildRosterInfo(idx)
    local key = self:GetPlayerKey(short, realm)
    local data = (self.db and self.db.members and self.db.members[key]) or {}

    return {
        key          = key,
        name         = short,
        fullName     = full,
        realm        = realm,
        rank         = rankName or "",
        rankIndex    = rankIndex,
        level        = level or data.level or 0,
        class        = classFile or data.class or "",
        classDisplay = classLoc or "",
        zone         = zone or "",
        note         = note or "",
        officerNote  = officerNote or "",
        isOnline     = isOnline,
        status       = status or "",
        avgIlvl      = data.avgIlvl or 0,
        gear         = self:MemberGear(data),   -- decoded on read (memoria.md)
        -- WoW: Forever: the guild roster's professions for a member whose client sent none (issue #31).
        professions  = data.professions or (self.Professions and self.Professions:LegacyList(key)),
        attunements  = data.attunements,
        stats        = data.stats,
        spec         = data.spec,
        mplus        = data.mplus,   -- retail, from the member's own client (issue #187)
        vault        = data.vault,
        race         = data.race or "",
        lastUpdate   = data.lastUpdate or 0,
        lastSync     = data.lastSync or 0,
        addonVersion = data.addonVersion,
    }
end

-- A removable chip's label (issue #59): the text cut to `maxBytes` (14) on a character
-- boundary, ".." when something was cut, then the remove mark. UI:SetChipText shortens it
-- further until it fits the chip in whatever font is drawing it.
function GuildOS:ChipLabel(text, maxBytes)
    local s = tostring(text or "")
    local short = self:SanitizeUserText(s, maxBytes or 14)
    if #short < #self:SanitizeUserText(s) then short = short .. ".." end
    return short .. "  x"
end

-- The first `n` characters of `s`, never half of one. A byte cut splits the Cyrillic, Hangul and
-- Han letters of four of the game's ten languages, and the names their players carry (#104).
function GuildOS:Utf8Head(s, n)
    s = tostring(s or "")
    local i, count = 1, 0
    while i <= #s and count < n do
        local c = s:byte(i)
        i = i + ((c >= 240 and 4) or (c >= 224 and 3) or (c >= 192 and 2) or 1)
        count = count + 1
    end
    return s:sub(1, i - 1)
end

-- How many characters `s` has, for the same cuts.
function GuildOS:Utf8Len(s)
    local _, n = tostring(s or ""):gsub("[^\128-\191]", "")
    return n
end

-- `s` cut to `maxBytes` without splitting a UTF-8 codepoint, and nothing else touched: a line of chat keeps
-- its links (issue #348).
function GuildOS:CutBytes(s, maxBytes)
    s = tostring(s or "")
    if #s <= maxBytes then return s end
    return utf8Backoff(s:sub(1, maxBytes))
end

-- `s` in lower case past ASCII (issue #400): the site holds a guild's name to the game's with JavaScript's
-- toLowerCase, which lowers every letter, and string.lower lowers A-Z alone, so "ÉBANO" or "ОРДЕН" would never be the
-- site's "ébano" or "орден" here. Latin-1's capitals (À to Þ, not the ×) and Cyrillic's (Ѐ to Я) are lowered too, in
-- UTF-8: the cased letters of the game's languages but Latin Extended's few (Œ, Ł) and Greek.
local LATIN1_TIMES = 151   -- the second byte of "×" (U+00D7), among Latin-1's capitals and not a letter
function GuildOS.FoldCase(s)
    s = tostring(s or ""):lower()
    s = s:gsub("\195([\128-\158])", function(c)
        local b = c:byte()
        if b ~= LATIN1_TIMES then return "\195" .. string.char(b + 32) end
    end)
    return (s:gsub("\208([\128-\175])", function(c)
        local b = c:byte()
        if b >= 144 and b <= 159 then return "\208" .. string.char(b + 32) end   -- А-П -> а-п
        if b >= 160 then return "\209" .. string.char(b - 32) end                 -- Р-Я -> р-я
        return "\209" .. string.char(b + 16)                                       -- Ѐ-Џ -> ѐ-џ
    end))
end

--- A guild's name as the game shows it, made the way the site makes it (guildos-web's bareGuildName): trimmed, and
--- a pair of angle brackets around the whole name taken off ("<Sons of Lothar>"), unless nothing would be left.
function GuildOS.BareGuildName(name)
    local t = strtrim(tostring(name or ""))
    local inner = t:match("^<%s*(.-)%s*>$")
    return (inner and inner ~= "") and inner or t
end

--- Whether two names are one guild's, as the site takes them (guildos-web's sameGuildName): the brackets aside, and
--- capitals aside past ASCII (FoldCase). An accent is another letter.
-- Each name's folded form is kept (#449): the inbox's raids and blocks ask on every addon message and roster update
-- with the same few names, and folding made new strings and closures each time. Bounded: emptied past GUILD_FOLD_MAX.
local GUILD_FOLD_MAX = 256
local guildFold, guildFoldN = {}, 0
local function foldedGuild(s)
    local f = guildFold[s]
    if f then return f end
    f = GuildOS.FoldCase(GuildOS.BareGuildName(s))
    if guildFoldN >= GUILD_FOLD_MAX then guildFold, guildFoldN = {}, 0 end
    guildFold[s], guildFoldN = f, guildFoldN + 1
    return f
end
function GuildOS.SameGuildName(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    return foldedGuild(a) == foldedGuild(b)
end

function GuildOS:SanitizeUserText(text, maxBytes)
    local s = (tostring(text or ""):gsub("|", ""):gsub("%c", " "):gsub("%s+", " "))
    s = strtrim(s)
    if maxBytes and #s > maxBytes then
        s = utf8Backoff(s:sub(1, maxBytes))
    end
    return s
end

-- A line the player typed for the guild's chat (#449 review): SanitizeUserText's cleaning, but an item link pasted
-- whole (|cffxxxxxx|Hitem:…|h[Name]|h|r) goes through as the game made it, so /g shows it as a link. Any other
-- "|" goes. Cut to `maxBytes` on a whole character; a link that does not fit whole is left as its [Name].
local ITEM_LINK = "|c(%x%x%x%x%x%x%x%x)|H(item:[%-%d:]+)|h%[([^|%[%]]+)%]|h|r"
function GuildOS:SanitizeChatLine(text, maxBytes)
    local raw = tostring(text or "")
    local segs, pos = {}, 1
    while true do
        local a, b, color, href, name = raw:find(ITEM_LINK, pos)
        if not a then break end
        if a > pos then segs[#segs + 1] = { text = raw:sub(pos, a - 1) } end
        segs[#segs + 1] = { link = "|c" .. color .. "|H" .. href .. "|h[" .. name .. "]|h|r", name = "[" .. name .. "]" }
        pos = b + 1
    end
    if pos <= #raw then segs[#segs + 1] = { text = raw:sub(pos) } end
    -- The plain parts as SanitizeUserText cleans them; spaces gathered and trimmed over the whole line.
    for i, sg in ipairs(segs) do
        if sg.text then
            local t = sg.text:gsub("|", ""):gsub("%c", " "):gsub("%s+", " ")
            if i == 1 then t = t:gsub("^%s+", "") end
            if i == #segs then t = t:gsub("%s+$", "") end
            sg.text = t
        end
    end
    local out, used = {}, 0
    for _, sg in ipairs(segs) do
        local piece = sg.text or sg.link
        if maxBytes and used + #piece > maxBytes then
            local room = maxBytes - used
            if sg.link then piece = (#sg.name <= room) and sg.name or utf8Backoff(sg.name:sub(1, room))
            else piece = utf8Backoff(piece:sub(1, room)) end
            out[#out + 1] = piece
            break
        end
        out[#out + 1] = piece
        used = used + #piece
    end
    return strtrim(table.concat(out))
end

----------------------------------------------------------------------
-- Minimal recursive-descent JSON decoder
-- Handles objects, arrays, strings, numbers, booleans, null.
-- What it reads comes from outside the game (the site's packages, a pasted soft-reserve export): text
-- that is not JSON stops the read (`malformed`), and the caller gets nil. It used to stand still on a
-- character it did not expect inside a list or an object, a number written with an exponent among
-- them (`1e-7`), and the game froze with it.
----------------------------------------------------------------------
local function malformed() error("json", 0) end

local JSON_PACE_EVERY = 512   -- values between two calls of a paced read's `pace`

local function decodeJson(s, pace)
    local pos = 1
    local count = 0

    local function skip()
        local np = s:match("^%s*()", pos)
        if np then pos = np end
    end

    local parseValue  -- forward declaration (used by parseArray/parseObject)

    -- To the next quote or backslash in one find, not a character at a time (#449: a megabyte of the alliance's
    -- directory took a quarter of a second here). What it reads is what the loop it replaced read: an escape keeps
    -- the character after it (n, r and t as their control characters), and a string left open ends the text with
    -- only the pieces before its last escape.
    local function parseString()
        pos = pos + 1  -- consume opening "
        local parts, start = nil, pos
        while true do
            local q = s:find('["\\]', pos)
            if not q then
                if pos <= #s then pos = #s + 1 end
                return parts and table.concat(parts) or ""
            end
            if s:byte(q) == 34 then   -- "
                pos = q + 1
                if not parts then return s:sub(start, q - 1) end
                parts[#parts+1] = s:sub(start, q - 1)
                return table.concat(parts)
            end
            parts = parts or {}
            parts[#parts+1] = s:sub(start, q - 1)
            pos = q + 1
            local e = s:sub(pos, pos)
            parts[#parts+1] = (e == 'n' and '\n') or (e == 'r' and '\r')
                          or  (e == 't' and '\t') or e
            pos   = pos + 1
            start = pos
        end
    end

    local function parseNumber()
        local n, np = s:match("^(-?%d+%.?%d*)()", pos)
        if not n then malformed() end
        -- An exponent, as any JSON writer may give a very small or a very large number.
        local e, ep = s:match("^([eE][-+]?%d+)()", np)
        if e then n, np = n .. e, ep end
        pos = np
        local value = tonumber(n)
        if not value then malformed() end
        return value
    end

    local function parseArray()
        pos = pos + 1  -- consume [
        local arr = {}
        skip()
        if s:sub(pos, pos) == ']' then pos = pos + 1; return arr end
        while true do
            arr[#arr+1] = parseValue()
            skip()
            local c = s:sub(pos, pos)
            if c == ']' then pos = pos + 1; break end
            if c ~= ',' then malformed() end
            pos = pos + 1
        end
        return arr
    end

    local function parseObject()
        pos = pos + 1  -- consume {
        local obj = {}
        skip()
        if s:sub(pos, pos) == '}' then pos = pos + 1; return obj end
        while true do
            skip()
            if s:sub(pos, pos) ~= '"' then malformed() end
            local k = parseString()
            skip()
            if k == nil or s:sub(pos, pos) ~= ':' then malformed() end
            pos = pos + 1  -- consume :
            obj[k] = parseValue()
            skip()
            local c = s:sub(pos, pos)
            if c == '}' then pos = pos + 1; break end
            if c ~= ',' then malformed() end
            pos = pos + 1
        end
        return obj
    end

    parseValue = function()
        if pace then
            count = count + 1
            if count >= JSON_PACE_EVERY then count = 0; pace() end
        end
        skip()
        local c = s:sub(pos, pos)
        if     c == '"' then return parseString()
        elseif c == '{' then return parseObject()
        elseif c == '[' then return parseArray()
        elseif c == 't' then pos = pos + 4; return true
        elseif c == 'f' then pos = pos + 5; return false
        elseif c == 'n' then pos = pos + 4; return nil
        else                  return parseNumber()
        end
    end

    return parseValue()
end

-- nil for text that is not JSON, whatever stopped the read (a character out of place, nesting too
-- deep for the client): the caller never sees an error, as it never did.
local function JsonDecode(s)
    if type(s) ~= "string" then return nil end
    local ok, value = pcall(decodeJson, s)
    if ok then return value end
    return nil
end

-- Shared: SoftRes reads Gargul's JSON with it and the companion import the site's. It lives here,
-- loaded on every client, because SoftRes is absent on retail and the import is not (issue #182).
GuildOS.JsonDecode = JsonDecode

-- The same read with `pace` called every JSON_PACE_EVERY values (#449), for a coroutine that spreads a big block over
-- frames by yielding there. No pcall around it (Lua 5.1 cannot yield across one): text that is not JSON raises, and
-- the coroutine's resume is what catches it. Nil for what is not a string.
function GuildOS.JsonDecodePaced(s, pace)
    if type(s) ~= "string" then return nil end
    return decodeJson(s, pace)
end

function GuildOS:RegisterUtilTests()
    if not self.SelfTest then return end
    self.SelfTest:Register("utils.sanitize_escapes", function()
        if self:SanitizeUserText("|cffFF0000red|r") ~= "cffFF0000redr" then
            return false, "pipe not stripped"
        end
        if self:SanitizeUserText("|TInterface\\Icons\\X:64|t") ~= "TInterface\\Icons\\X:64t" then
            return false, "texture escape survived"
        end
        if self:SanitizeUserText("a\nb\tc") ~= "a b c" then return false, "control chars" end
        if self:SanitizeUserText("  spaced   out  ") ~= "spaced out" then return false, "trim/collapse" end
        if self:SanitizeUserText(nil) ~= "" then return false, "nil" end
        if self:SanitizeUserText({}) == nil then return false, "table must not error" end
        return true
    end)
    self.SelfTest:Register("utils.sanitize_utf8_cap", function()
        if self:SanitizeUserText("abcdef", 3) ~= "abc" then return false, "ascii cap" end
        if self:SanitizeUserText("abc", 10) ~= "abc" then return false, "under cap untouched" end
        -- "ação" is a,\xC3\xA7,a,o = 5 bytes. Capping at 2 must drop the split
        -- two-byte sequence, not leave half of it behind.
        local acao = "a\195\167ao"
        if self:SanitizeUserText(acao, 2) ~= "a" then return false, "split codepoint kept" end
        if self:SanitizeUserText(acao, 3) ~= "a\195\167" then return false, "whole codepoint dropped" end
        if self:SanitizeUserText(acao, 5) ~= acao then return false, "exact fit" end
        return true
    end)
    -- _RepointGroup is pure: no db, no comm. Pin the three re-main outcomes.
    self.SelfTest:Register("altlink.repoint_promote", function()
        local links = { ["Alt-R"] = "Main-R", ["Alt2-R"] = "Main-R" }
        local out = self:_RepointGroup(links, { "Main-R", "Alt-R", "Alt2-R" }, "Alt-R")
        if out["Alt-R"] ~= nil then return false, "new main must have no entry" end
        if out["Main-R"] ~= "Alt-R" then return false, "old main not re-pointed" end
        if out["Alt2-R"] ~= "Alt-R" then return false, "sibling not re-pointed" end
        if links["Alt-R"] ~= "Main-R" then return false, "input mutated" end
        return true
    end)
    self.SelfTest:Register("altlink.repoint_single", function()
        local out = self:_RepointGroup({}, { "Solo-R" }, "Solo-R")
        if next(out) ~= nil then return false, "1-member group must add nothing" end
        return true
    end)
    self.SelfTest:Register("altlink.repoint_noop_main", function()
        local out = self:_RepointGroup({ ["Alt-R"] = "Main-R" }, { "Main-R", "Alt-R" }, "Main-R")
        if out["Main-R"] ~= nil then return false, "main must stay the main" end
        if out["Alt-R"] ~= "Main-R" then return false, "alt must be unchanged" end
        return true
    end)
end

-- A date with day and month in the order the client's language writes them, then `rest`
-- (" %H:%M", "/%Y"): the addon read month first in every language (issue #170).
-- Settings › Interface lets the player choose (Discord, thanks S4ro): GuildOSDB.dateOrder "dmy" (dd/mm/yyyy) or
-- "mdy", the account's; unset, the language's order.
local MONTH_FIRST = { enUS = true, koKR = true, zhCN = true, zhTW = true }
function GuildOS:DayFirst()
    local o = type(GuildOSDB) == "table" and GuildOSDB.dateOrder
    if o == "dmy" then return true end
    if o == "mdy" then return false end
    return not MONTH_FIRST[(GetLocale and GetLocale()) or "enUS"]
end

function GuildOS:SetDayFirst(on)
    if type(GuildOSDB) ~= "table" then return end
    GuildOSDB.dateOrder = on and "dmy" or "mdy"
end

function GuildOS:DateText(timestamp, rest)
    return date((self:DayFirst() and "%d/%m" or "%m/%d") .. (rest or ""), timestamp)
end

function GuildOS:TimeAgo(timestamp)
    if not timestamp or timestamp == 0 then return L["Never"] end
    local diff = time() - timestamp
    if diff < 60 then return L["Just now"]
    elseif diff < 3600 then return math.floor(diff / 60) .. L["m ago"]
    elseif diff < 86400 then return math.floor(diff / 3600) .. L["h ago"]
    else return math.floor(diff / 86400) .. L["d ago"]
    end
end

----------------------------------------------------------------------
-- Guild OS's own chat links (Compat.AddonLink): GuildOS:ChatLink(action, text) is the link to put in a line
-- (nil on a client without them), GuildOS:OnChatLink(action, fn) what a click on it does.
----------------------------------------------------------------------
local chatLinks = {}
function GuildOS:OnChatLink(action, fn)
    chatLinks[action] = fn
    GuildOS.Compat.HookAddonLinks(function(a, button)
        local run = chatLinks[a]
        if run then GuildOS:SafeCall(run, button) end
    end)
end

function GuildOS:ChatLink(action, text)
    if not chatLinks[action] then return nil end
    return GuildOS.Compat.AddonLink(action, text)
end

----------------------------------------------------------------------
-- Chat Player Link: Guild Invite
-- Alt+Click a player name in chat to send a guild invite
----------------------------------------------------------------------
function GuildOS:HookChatInvite()
    hooksecurefunc("SetItemRef", function(link, _, button)
        if not GuildOS.Compat.AddonMayInvite() then return end   -- Anniversary and retail; never Forever (#256, #449)
        if button ~= "LeftButton" or not IsAltKeyDown() then return end
        if not link then return end

        local name = link:match("^player:([^:]+)")
        if not name or name == "" then return end
        local function send()
            if GuildOS.Compat.GuildInvite(name) then
                GuildOS:Print(L["Guild invite sent to "] .. name .. L[". (Alt+Click)"])
            end
        end
        -- The alliance has banned them: the officer reads why first (#408).
        local BL = GuildOS.BanList
        if not (BL and BL.HoldInvite and BL:HoldInvite(name, send)) then send() end
    end)
end

----------------------------------------------------------------------
-- Profession Freshness Check & Reminder
----------------------------------------------------------------------
local STALE_THRESHOLD = 86400 -- 24 hours

function GuildOS:GetStaleProfessions()
    local myData = self.db and self.db.myData
    if not myData or not myData.professions then return {} end

    local scanTimes = (self.db and self.db.recipeScanTimes) or {}
    local stale = {}
    local now = time()

    local DC = self.DataCollector
    for _, prof in ipairs(myData.professions) do
        local isGathering = DC and DC.IsGatheringProfession and DC:IsGatheringProfession(prof.name)
        if prof.isPrimary and prof.name and not isGathering then
            local lastScan = scanTimes[prof.name]
            if not lastScan or (now - lastScan) > STALE_THRESHOLD then
                table.insert(stale, prof.name)
            end
        end
    end

    return stale
end

function GuildOS:CheckProfessionFreshness()
    if self.Professions then return end   -- WoW: Forever reads recipes without a window (issue #31)
    local stale = self:GetStaleProfessions()
    if #stale == 0 then return end

    -- Never in combat, one popup at a time (audit B21).
    self:ShowWhenClear("profreminder", function() return self:ShowProfessionReminder(stale) end)
    self:Print(string.format(L["|cffFFAA00You have %d profession(s) with outdated recipe data.|r Open them to sync!"], #stale))
end

function GuildOS:ShowProfessionReminder(staleProfessions)
    if self.profReminderFrame then
        self.profReminderFrame:Hide()
        self.profReminderFrame = nil
    end

    local C = self.Colors

    local frame = CreateFrame("Frame", "GuildOSProfReminder", UIParent, "BackdropTemplate")
    frame:SetSize(420, 70)
    frame:SetPoint("TOP", UIParent, "TOP", 0, -80)
    frame:SetFrameStrata("HIGH")
    frame:SetFrameLevel(100)
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GuildOS.UI:Edge(frame),
    })
    frame:SetBackdropColor(0.066, 0.066, 0.084, 0.95)
    frame:SetBackdropBorderColor(C.accent.r, C.accent.g, C.accent.b, 0.8)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    -- Accent stripe on top
    local stripe = frame:CreateTexture(nil, "ARTWORK")
    stripe:SetTexture("Interface\\Buttons\\WHITE8x8")
    stripe:SetVertexColor(C.accent.r, C.accent.g, C.accent.b, 0.9)
    stripe:SetHeight(2)
    stripe:SetPoint("TOPLEFT", 1, -1)
    stripe:SetPoint("TOPRIGHT", -1, -1)

    -- Icon (trade skill icon)
    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("LEFT", 12, 0)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Wrench_01")

    -- Title
    local titleFS = frame:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(titleFS, 11)
    titleFS:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -2)
    titleFS:SetTextColor(C.gold.r, C.gold.g, C.gold.b)
    titleFS:SetText(L["GuildOS — Profession Sync Required"])

    -- Description
    -- Kept in English as keys; shown in the reader's language (issue #114).
    local shown = {}
    for i, name in ipairs(staleProfessions) do shown[i] = L[name] end
    local profNames = table.concat(shown, ", ")
    local descFS = frame:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(descFS, 10)
    descFS:SetPoint("TOPLEFT", titleFS, "BOTTOMLEFT", 0, -4)
    descFS:SetWidth(320)
    descFS:SetJustifyH("LEFT")
    descFS:SetWordWrap(true)
    descFS:SetTextColor(C.silver.r, C.silver.g, C.silver.b)
    descFS:SetText(L["Open your profession windows to update recipe data:\n|cffFFFFFF"] .. profNames .. "|r")

    -- Close button
    local closeBtn = CreateFrame("Button", nil, frame)
    closeBtn:SetSize(16, 16)
    closeBtn:SetPoint("TOPRIGHT", -4, -4)
    closeBtn:SetNormalFontObject(GameFontNormalSmall)

    local closeFS = closeBtn:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(closeFS, 12)
    closeFS:SetPoint("CENTER", 0, 0)
    closeFS:SetText("x")
    closeFS:SetTextColor(C.silver.r, C.silver.g, C.silver.b)

    closeBtn:SetScript("OnEnter", function()
        closeFS:SetTextColor(C.red.r, C.red.g, C.red.b)
    end)
    closeBtn:SetScript("OnLeave", function()
        closeFS:SetTextColor(C.silver.r, C.silver.g, C.silver.b)
    end)
    closeBtn:SetScript("OnClick", function()
        frame:Hide()
        GuildOS.profReminderFrame = nil
    end)

    -- Fade in
    frame:SetAlpha(0)
    frame:Show()
    local elapsed = 0
    frame:SetScript("OnUpdate", function(self, dt)
        elapsed = elapsed + dt
        if elapsed < 0.3 then
            self:SetAlpha(elapsed / 0.3)
        else
            self:SetAlpha(1)
            self:SetScript("OnUpdate", nil)
        end
    end)

    self.profReminderFrame = frame
    self.profReminderStale = {}
    for _, name in ipairs(staleProfessions) do
        self.profReminderStale[name] = true
    end
    return frame
end

function GuildOS:CheckAndDismissProfessionReminder()
    if not self.profReminderFrame or not self.profReminderStale then return end

    local scanTimes = (self.db and self.db.recipeScanTimes) or {}
    local now = time()

    for profName, _ in pairs(self.profReminderStale) do
        local lastScan = scanTimes[profName]
        if lastScan and (now - lastScan) <= STALE_THRESHOLD then
            self.profReminderStale[profName] = nil
        end
    end

    -- Check if any are still stale
    if not next(self.profReminderStale) then
        local frame = self.profReminderFrame
        -- Fade out
        local elapsed = 0
        frame:SetScript("OnUpdate", function(self, dt)
            elapsed = elapsed + dt
            if elapsed < 0.5 then
                self:SetAlpha(1 - (elapsed / 0.5))
            else
                self:Hide()
                self:SetScript("OnUpdate", nil)
                GuildOS.profReminderFrame = nil
                GuildOS.profReminderStale = nil
            end
        end)
        GuildOS:Print(L["|cff00ff00All professions synced!|r Recipe data is up to date."])
    end
end

function GuildOS:DismissProfessionReminder()
    if self.profReminderFrame then
        self.profReminderFrame:Hide()
        self.profReminderFrame = nil
        self.profReminderStale = nil
    end
end

----------------------------------------------------------------------
-- Data exports (tab-separated, paste straight into Sheets/Excel).
-- Headers stay in English on purpose so exports are a stable interchange
-- format regardless of the client locale.
----------------------------------------------------------------------
-- The roster as tab-separated text; the Attunements column only where the game has them (TBC,
-- ADR-0014; issue #184), as Exporter:RosterData.
function GuildOS:ExportRoster()
    local AT = self.AttunementTracker
    local lines = { AT and "Name\tClass\tLevel\tRank\tiLvl\tAttendance%\tAttunements\tLastSeen"
        or "Name\tClass\tLevel\tRank\tiLvl\tAttendance%\tLastSeen" }
    local GS = self.GearScore   -- WoW: Forever only (issue #756)
    if GS then lines[1] = lines[1] .. "\tGuildOSScore" end
    local n = GetNumGuildMembers() or 0
    for i = 1, n do
        local name, rankName, _, level, _, _, _, _, _, _, classFile = GetGuildRosterInfo(i)
        if name then
            local short = name:match("^([^-]+)") or name
            local realm = name:match("-(.+)$") or GetRealmName()
            local key = self:GetPlayerKey(short, realm)
            local d = self.db.members[key] or {}
            local att = self.RaidTracker and self.RaidTracker:GetAttendance25ManPercent(key) or 0
            local lastSeen = (d.lastUpdate and d.lastUpdate > 0) and date("%Y-%m-%d", d.lastUpdate) or ""
            local row = { short, classFile or "", level or 0, rankName or "", d.avgIlvl or 0, att }
            if AT then
                local attDone, attTotal = 0, #AT:GetGuildColumns()
                for _, a in ipairs(AT:GetEffectiveAttunements(key)) do
                    if a.complete and a.questsTotal and a.questsTotal > 0 then attDone = attDone + 1 end
                end
                row[#row + 1] = attDone .. "/" .. attTotal
            end
            row[#row + 1] = lastSeen
            if GS then
                local said = GS:Of(d, classFile, level)
                row[#row + 1] = said and said.score or ""
            end
            lines[#lines + 1] = table.concat(row, "\t")
        end
    end
    return table.concat(lines, "\n")
end

function GuildOS:ExportLoot()
    local lines = { "Date\tItem\tPlayer\tRaid" }
    for _, e in ipairs(self.db.lootHistory or {}) do
        local itemName = (e.itemLink and GuildOS.Compat.GetItemInfo(e.itemLink)) or e.itemName or "?"
        local dateStr = e.timestamp and date("%Y-%m-%d %H:%M", e.timestamp) or ""
        lines[#lines + 1] = table.concat({ dateStr, itemName, e.player or "?", e.raid or "" }, "\t")
    end
    return table.concat(lines, "\n")
end

----------------------------------------------------------------------
-- First-seen tracking. WoW exposes no guild join date, so GuildOS
-- records when it first observed each member in the roster. This is a
-- "known to GuildOS since" date, not the true join date.
----------------------------------------------------------------------
-- True once it read the roster.
function GuildOS:RecordFirstSeen()
    if not self.db then return false end
    if not self.db.firstSeen then self.db.firstSeen = {} end
    -- The first look at a guild sees everybody at once, and nobody there just joined: the digest
    -- counts from it (issue #170). It waits for the whole roster, or the rest would read as new.
    if not next(self.db.firstSeen) then
        if not self:WholeRoster() then return false end
        self.db.firstSeenSince = GetServerTime()
    end
    local now = GetServerTime()
    local n = GuildOS.RosterCount() or 0
    for i = 1, n do
        local name = GuildOS.RosterInfo(i)
        if name then
            local short = name:match("^([^-]+)") or name
            local realm = name:match("-(.+)$") or GetRealmName()
            local key = self:GetPlayerKey(short, realm)
            if not self.db.firstSeen[key] then
                self.db.firstSeen[key] = now
            end
        end
    end
    return true
end

function GuildOS:GetFirstSeen(playerKey)
    return self.db and self.db.firstSeen and self.db.firstSeen[playerKey]
end

----------------------------------------------------------------------
-- The guild roster's names, or nil while it is not the whole guild: not loaded yet (it reads as
-- empty), or with a row the client did not answer, when that member would read as gone. Whatever
-- acts on "not on the roster" asks here first (issue #203). "Show Offline Members" is not asked:
-- GetNumGuildMembers counts the whole guild either way, and with it off retail 12.1.5 still
-- answered all 943 rows of a guild with 10 online; a client that hid them would leave rows empty.
----------------------------------------------------------------------
-- `into`, optional: a list to fill instead of a new one (a pass that keeps nothing of it, DropDeparted).
function GuildOS:WholeRoster(into)
    local n = GuildOS.RosterCount() or 0
    if n == 0 then return nil end
    local names = into or {}
    for i = 1, n do
        local full = GuildOS.RosterInfo(i)
        if not full then return nil end
        names[i] = full
    end
    for i = #names, n + 1, -1 do names[i] = nil end
    return names
end

----------------------------------------------------------------------
-- Whoever leaves the guild goes with it (issue #203): on every roster update, in every client,
-- with no button to press. What describes them as a member goes: the member row, first-seen,
-- professions, recipes and wishlist. What happened and what officers wrote stays: attendance,
-- loot, notes, trials, the ban list, loot priorities, alts. Nothing happens while the roster is
-- not whole (WholeRoster), nor while the loaded db is another guild's (it is resolved at login
-- only: a guild changed mid-session would be read against the wrong roster). The player's own
-- records always stay: were the own key ever to differ from the roster's (a surname the client
-- did not give), dropping them would wipe what this client publishes.
-- A full pass, at most once a minute (GuildOS.DEPARTED_GAP, audit D2).
----------------------------------------------------------------------
-- The pass's tables are the last pass's, emptied (memory audit: three tables of the whole guild a minute).
-- Founding and Birthdays read `present` during the call and keep nothing of it.
local wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end return t end   -- the game's; a stub may lack it
local departedScratch = { roster = {}, present = {}, names = {} }
function GuildOS:DropDeparted()
    local roster = self.db and self:IsOnGuildDB() and self:WholeRoster(departedScratch.roster)
    if not roster then return end
    local me = self:GetPlayerKey(self.Compat.PlayerName())
    local present = wipe(departedScratch.present)
    present[me] = true
    -- guildWishlists is keyed by the name lowercased, with its realm on retail only.
    local names = wipe(departedScratch.names)
    names[me:lower()], names[(self.Compat.PlayerName() or ""):lower()] = true, true
    for _, full in ipairs(roster) do
        local key = self:KeyOfRosterName(full)
        present[key] = true
        names[key:lower()], names[(full:match("^([^-]+)") or full):lower()] = true, true
    end
    -- A members row their own client never published is an inspect (SpecChecker): a pug, or on
    -- retail a cross-guild core member whose scanned spec picks their role. Not a guildmate's sheet.
    for key, rec in pairs(self.db.members or {}) do
        if not present[key] and (tonumber(rec.lastUpdate) or 0) > 0 then self.db.members[key] = nil end
    end
    -- A founder who left loses the badge before their date goes (WoW: Forever, issue #209).
    if self.Founding then self.Founding:Departed(present) end
    -- A birthday is personal data: it goes with its member (issue #428).
    if self.Birthdays then self.Birthdays:Departed(present) end
    for _, store in ipairs({ "firstSeen", "recipes", "recipeIds" }) do
        for key in pairs(self.db[store] or {}) do
            if not present[key] then self.db[store][key] = nil end
        end
    end
    if self.RecipeTracker and self.RecipeTracker.Changed then self.RecipeTracker:Changed() end
    for key in pairs(self.db.professions or {}) do
        if not present[key] then
            self.db.professions[key] = nil
            if self.Professions then self.Professions:Changed(key) end
        end
    end
    for key in pairs(self.db.guildWishlists or {}) do
        if not names[key] then self.db.guildWishlists[key] = nil end
    end
end

----------------------------------------------------------------------
-- One popup at a time, never in combat (audit B21, and the maintainer's "nothing drawn over the screen opens
-- in combat"). Every window an event or the login opens goes through GuildOS:ShowWhenClear: it shows now when
-- the player is out of combat and nothing else from the queue is on screen, else it waits. In combat the queue
-- waits for PLAYER_REGEN_ENABLED; inside a dungeon, raid or battleground it holds them (but the raid start
-- prompt) until the player is out (#612, a switch per character). The next one shows when the previous closes
-- (fn returned its frame), or after POPUP_GAP seconds when fn returned none, and at most POPUP_HOLD seconds after
-- it opened, so a window left open never holds the rest for good. Login popups carry an `order` and go in it (the
-- raid prompt, which cannot wait, then onboarding, the founding letter, the digest); the others queue behind them
-- in the order they came.
-- Session only, nothing stored.
----------------------------------------------------------------------
local POPUP_GAP = 2        -- seconds between two popups when the first gave no frame to watch
local POPUP_HOLD = 30      -- seconds a popup left open holds the queue at most
local POPUP_LATE = 100     -- the order of a popup that is not a login one
GuildOS.POPUP_ORDER = { raidprompt = 1, onboarding = 2, founding = 3, digest = 4 }

local popupQueue = { items = {}, seq = 0 }
GuildOS._popupQueue = popupQueue

-- Whether the player is in combat: no window opens over the raid frames then.
function GuildOS:InCombat()
    if InCombatLockdown and InCombatLockdown() then return true end
    local unitInCombat = _G.UnitAffectingCombat
    if unitInCombat and unitInCombat("player") then return true end
    return false
end

local function popupRelease(token)
    if popupQueue.current ~= token then return end
    popupQueue.current, popupQueue.currentKey = nil, nil
    GuildOS:_PumpPopups()
end

local function popupWaitCombat()
    if popupQueue.combatFrame then return end
    local f = CreateFrame("Frame")
    popupQueue.combatFrame = f
    f:RegisterEvent("PLAYER_REGEN_ENABLED")
    f:SetScript("OnEvent", function() GuildOS:SafeCall(GuildOS._PumpPopups, GuildOS) end)
end

-- Inside a dungeon, raid or battleground (#612) the queue holds every popup but these, and shows them in order once
-- the player is out: the raid start prompt is the raid leader's, asked for the raid they are in.
GuildOS.POPUP_IN_INSTANCE = { raidprompt = true }
-- The instance kinds that hold the queue: dungeon, raid, battleground, arena, scenario.
local HOLD_KINDS = { party = true, raid = true, pvp = true, arena = true, scenario = true }

-- Leaving an instance is a loading screen (PLAYER_ENTERING_WORLD) or a zone change: the queue looks again then.
local function popupWaitInstance()
    if popupQueue.instanceFrame then return end
    local f = CreateFrame("Frame")
    popupQueue.instanceFrame = f
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    f:SetScript("OnEvent", function() GuildOS:SafeCall(GuildOS._PumpPopups, GuildOS) end)
end

--- Whether the queue holds popups now: the switch is on and the player is in a dungeon, raid, battleground, arena or
--- scenario (a secret answer counts as inside, Compat.InstanceState).
function GuildOS:PopupsHeldNow()
    if not self:InstanceQuietOn() then return false end
    local inside, kind = false, nil
    if self.Compat and self.Compat.InstanceState then inside, kind = self.Compat.InstanceState() end
    if not inside then return false end
    return kind == nil or HOLD_KINDS[kind] == true
end

-- Shows the next queued popup when nothing else is up and the player is out of combat. Inside an instance the
-- next one that may open there goes first; the rest keep their places.
function GuildOS:_PumpPopups()
    if popupQueue.current or #popupQueue.items == 0 then return end
    if self:InCombat() then return popupWaitCombat() end
    local at = 1
    if self:PopupsHeldNow() then
        at = nil
        for i, it in ipairs(popupQueue.items) do
            if self.POPUP_IN_INSTANCE[it.key] then at = i; break end
        end
        if not at then return popupWaitInstance() end
    end
    local item = table.remove(popupQueue.items, at)
    local token = {}
    popupQueue.current, popupQueue.currentKey = token, item.key
    local ok, frame = pcall(item.fn)
    if not ok then
        if self.Logger and self.Logger.Debug then self.Logger.Debug("popup " .. tostring(item.key) .. ": " .. tostring(frame)) end
        frame = nil
    end
    local watched = type(frame) == "table" and frame.IsShown and frame.HookScript and frame:IsShown()
    if watched then
        frame._gosPopupToken = token
        if not frame._gosPopupHooked then
            frame._gosPopupHooked = true
            frame:HookScript("OnHide", function(f) popupRelease(f._gosPopupToken) end)
        end
        self.Compat.After(POPUP_HOLD, function() popupRelease(token) end)
    else
        self.Compat.After(POPUP_GAP, function() popupRelease(token) end)
    end
end

-- Queues `fn` (it opens a window and may return it) under `key`: a key already waiting is replaced, so one
-- event that fires twice shows once. `order`: a login popup's place (POPUP_ORDER), the rest after them.
function GuildOS:ShowWhenClear(key, fn, order)
    if type(fn) ~= "function" then return end
    -- The window on screen now is this key's: it is redrawn in place (a newer call to arms, a grown alert).
    if popupQueue.current and popupQueue.currentKey == key and not self:InCombat() then
        local ok, err = pcall(fn)
        if not ok and self.Logger and self.Logger.Debug then self.Logger.Debug("popup " .. tostring(key) .. ": " .. tostring(err)) end
        return
    end
    order = tonumber(order) or self.POPUP_ORDER[key] or POPUP_LATE
    for i, item in ipairs(popupQueue.items) do
        if item.key == key then table.remove(popupQueue.items, i); break end
    end
    popupQueue.seq = popupQueue.seq + 1
    local item = { key = key, fn = fn, order = order, seq = popupQueue.seq }
    local at = #popupQueue.items + 1
    for i, other in ipairs(popupQueue.items) do
        if order < other.order then at = i; break end
    end
    table.insert(popupQueue.items, at, item)
    self:_PumpPopups()
end

-- Drops a queued popup that no longer applies (its moment passed). Whether one was waiting.
function GuildOS:CancelWhenClear(key)
    for i, item in ipairs(popupQueue.items) do
        if item.key == key then table.remove(popupQueue.items, i); return true end
    end
    return false
end

----------------------------------------------------------------------
-- The popups a player may turn off (#539: players on WoW: Forever disabled the addon over them). Three kinds, one
-- switch each per character (db.settings.popups[playerKey][kind], false = off), on by default:
--   join  - the welcome waiting for a click (WoW: Forever) and the officers' "welcome back" notice;
--   leave - the departure popup (Modules/Departure.lua) and the alt questions after a departure (AltDeparture);
--   alt   - the login question about this account's own characters (AltAutoDetect).
-- Off means no window and no chat line: the officers' panels (Former members, the member sheet) still do it all,
-- and what is asked for by hand (/gos myalts) still opens. A welcome turned off here never joins the election
-- (no intent, no claim), so the other officers' clients send it as if this one were not there (#536).
-- The departure popup's older switch (departurePopup) is the "leave" answer of a character that never chose.
----------------------------------------------------------------------
GuildOS.POPUP_KINDS = { "join", "leave", "alt" }
-- The queue keys each kind owns: a name ending in ":" is a prefix ("welcomeback:<key>").
GuildOS.POPUP_KEYS = {
    join = { "welcome", "welcomeback:" },
    leave = { "departure", "altremoved", "mainleft:" },
    alt = { "altdetect" },
}

local function popupPrefs(create)
    local all = GuildOS:GetSetting("popups")
    if type(all) ~= "table" then
        if not create then return nil end
        all = {}
        GuildOS:SetSetting("popups", all)
        if GuildOS:GetSetting("popups") ~= all then return nil end   -- no db yet
    end
    local me = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName())
    if not me then return nil end
    if type(all[me]) ~= "table" then
        if not create then return nil end
        all[me] = {}
    end
    return all[me]
end

--- Whether this character gets the popups of `kind` ("join", "leave", "alt"). On unless turned off.
function GuildOS:PopupOn(kind)
    local mine = popupPrefs(false)
    if mine and mine[kind] ~= nil then return mine[kind] ~= false end
    if kind == "leave" and self:GetSetting("departurePopup") == false then return false end
    return true
end

--- Turns this character's popups of `kind` on or off. Off: what of that kind waits in the queue goes too. Whether
--- `kind` is one and the switch was kept.
function GuildOS:SetPopupOn(kind, on)
    if not self.POPUP_KEYS[kind] then return false end
    local mine = popupPrefs(true)
    if not mine then return false end
    mine[kind] = on and true or false
    if on then return true end
    for _, key in ipairs(self.POPUP_KEYS[kind]) do
        if key:sub(-1) == ":" then
            for i = #popupQueue.items, 1, -1 do
                if popupQueue.items[i].key:sub(1, #key) == key then table.remove(popupQueue.items, i) end
            end
        else
            self:CancelWhenClear(key)
        end
    end
    -- The departures already waiting go with the window's own list.
    if kind == "leave" and self.Departure and self.Departure.Forget then self.Departure:Forget() end
    return true
end

--- Whether this character keeps the recruitment popup quiet inside an instance (dungeon, raid, battleground, arena,
--- scenario). One switch per character, kept with the popup switches (db.settings.popups[playerKey].recruitQuiet), on
--- unless turned off.
function GuildOS:RecruitQuietInInstances()
    local mine = popupPrefs(false)
    if mine and mine.recruitQuiet ~= nil then return mine.recruitQuiet ~= false end
    return true
end

--- Turns it on or off for this character. Whether the switch was kept.
function GuildOS:SetRecruitQuietInInstances(on)
    local mine = popupPrefs(true)
    if not mine then return false end
    mine.recruitQuiet = on and true or false
    return true
end

--- Whether the recruitment popup holds back now: the switch is on and the player is inside an instance (a secret
--- answer counts as inside, Compat.InstanceState).
function GuildOS:RecruitPopupQuietNow()
    -- Every popup held inside (#612): the recruitment one is quiet there too, whatever its own switch says.
    if self.PopupsHeldNow and self:PopupsHeldNow() then return true end
    if not self:RecruitQuietInInstances() then return false end
    local inside = self.Compat.InstanceState and self.Compat.InstanceState()
    return inside == true
end

--- Whether this character's popups wait while it is inside a dungeon, raid or battleground (#612). One switch per
--- character, kept with the popup switches (db.settings.popups[playerKey].instanceQuiet), on unless turned off.
function GuildOS:InstanceQuietOn()
    local mine = popupPrefs(false)
    if mine and mine.instanceQuiet ~= nil then return mine.instanceQuiet ~= false end
    return true
end

--- Turns it on or off for this character; off, what waited opens now. Whether the switch was kept.
function GuildOS:SetInstanceQuietOn(on)
    local mine = popupPrefs(true)
    if not mine then return false end
    mine.instanceQuiet = on and true or false
    if not on then self:_PumpPopups() end
    return true
end

--- The kind's name, for the command and the settings.
function GuildOS.PopupKindLabel(kind)
    if kind == "join" then return L["Someone joins"] end
    if kind == "leave" then return L["Someone leaves or is removed"] end
    return L["My alts at login"]
end

--- /gos popups [join | leave | alt | all] [on | off]: lists this character's switches, or sets them (a kind alone
--- flips it). Whether the words were understood.
function GuildOS:PopupsCommand(args)
    local kind, value = strtrim(args or ""):lower():match("^(%S*)%s*(%S*)")
    local okKind = kind == "" or kind == "all" or self.POPUP_KEYS[kind] ~= nil
    local okValue = value == "" or value == "on" or value == "off"
    if not okKind or not okValue or (kind == "all" and value == "") then
        self:Print(L["Usage: /gos popups [join/leave/alt/all] [on/off]"])
        return false
    end
    if kind == "all" then
        for _, k in ipairs(self.POPUP_KINDS) do self:SetPopupOn(k, value == "on") end
    elseif kind ~= "" then
        local on
        if value == "" then on = not self:PopupOn(kind) else on = value == "on" end
        self:SetPopupOn(kind, on)
    end
    self:Print(L["Popups on this character:"])
    for _, k in ipairs(self.POPUP_KINDS) do
        local state = self:PopupOn(k) and ("|cff4CFF4C" .. L["on"] .. "|r") or ("|cffFF6666" .. L["off"] .. "|r")
        self:Print(string.format("  %s (%s): %s", GuildOS.PopupKindLabel(k), k, state))
    end
    if kind == "" then self:Print(L["Usage: /gos popups [join/leave/alt/all] [on/off]"]) end
    return true
end

-- Where officers' notes, sheets and marks are edited (audit B11): on a client with no OFFICER addon channel (WoW:
-- Forever, or a rank that may not speak there) what is written is not shared. The line that says so, or nil.
function GuildOS:LocalOnlyText()
    if self.Compat.OfficerAddonChannel and self.Compat.OfficerAddonChannel() then return nil end
    return self.L["Kept on this client only: this game has no officer channel to share it with the other officers."]
end

----------------------------------------------------------------------
-- Gear, compact (specs/salao/memoria.md). A member row keeps its equipment as one string per slot,
--   row.gc[slotId] = "id:enchant:gem1.gem2.gem3.gem4:suffix:ilvl:quality\tname[\tlink]"
-- (the link only on rows this account's own client collected), instead of a table per item with a
-- gems table inside. The same item, enchant and gems is one string for the whole guild (Lua interns
-- them). Readers never see the string: GuildOS:MemberGear(row) gives the slots in the old shape
-- ({ link, id, name, quality, ilvl, enchantId, gems = { { id } }, suffix }), decoded on first read of a
-- slot and not kept. A row an older version wrote (row.gear, a table per item) is read as it is and
-- converted on the next write or load (Gear.Normalize); the wire keeps the old shape.
----------------------------------------------------------------------
local Gear = {}
GuildOS.Gear = Gear
Gear.SCHEMA = 1   -- db.schema.gear: 1 = row.gc

local function gnum(v)
    v = tonumber(v)
    if v and v ~= 0 then return tostring(v) end
    return ""
end
local function gtext(v)
    if type(v) ~= "string" then return "" end
    return (v:gsub("[\t]", " "))
end

-- One item (the old shape) as its string; a string is already one. nil for anything else.
function Gear.Pack(item)
    if type(item) == "string" then return item end
    if type(item) ~= "table" then return nil end
    local gems = {}
    for _, g in ipairs(type(item.gems) == "table" and item.gems or {}) do
        local id = tonumber(type(g) == "table" and g.id or g)
        if id and id > 0 and id == math.floor(id) then gems[#gems + 1] = tostring(id) end
    end
    local s = table.concat({ gnum(item.id), gnum(item.enchantId), table.concat(gems, "."), gnum(item.suffix),
        gnum(item.ilvl), gnum(item.quality) }, ":") .. "\t" .. gtext(item.name)
    if type(item.link) == "string" and item.link ~= "" then s = s .. "\t" .. gtext(item.link) end
    return s
end

-- The item a string holds, in the old shape (a fresh table: the caller may keep it); nil when malformed.
-- `quality` and `ilvl` read 0 when absent, and `name` "", as DataCollector always wrote them; `enchantId`
-- and `suffix` nil without one, `gems` an empty list without any.
function Gear.Unpack(s)
    if type(s) ~= "string" then return nil end
    local id, ench, gems, suffix, ilvl, q, rest = s:match("^([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):([^\t]*)\t?(.*)$")
    if not id then return nil end
    local name, link = rest:match("^([^\t]*)\t(.*)$")
    name = name or rest
    local item = { id = tonumber(id), enchantId = tonumber(ench), suffix = tonumber(suffix),
                   ilvl = tonumber(ilvl) or 0, quality = tonumber(q) or 0, name = name, gems = {} }
    if link and link ~= "" then item.link = link end
    for g in gems:gmatch("%d+") do item.gems[#item.gems + 1] = { id = tonumber(g) } end
    return item
end

-- A whole gear table (slot -> item, the old shape) as slot -> string.
function Gear.PackSet(gear)
    if type(gear) ~= "table" then return nil end
    local out = {}
    for slot, item in pairs(gear) do
        local s = (type(slot) == "number") and Gear.Pack(item) or nil
        if s then out[slot] = s end
    end
    return out
end

-- A row's slots, decoded on read. Indexing works as on the old table (view[slotId]); pairs() does not: walk
-- GuildOS.SlotIDs, or Gear.Slots for the slot numbers held.
local viewMeta = {
    __index = function(view, slot)
        local s = rawget(view, "__gc")[slot]
        if s == nil then return nil end
        local item = Gear.Unpack(s)
        rawset(view, slot, item)
        return item
    end,
}
local viewOf = setmetatable({}, { __mode = "kv" })   -- [row.gc] = its view, while somebody holds the view

-- The slot numbers a gear table (a view or the old shape) holds, sorted.
function Gear.Slots(gear)
    local src = type(gear) == "table" and (rawget(gear, "__gc") or gear) or {}
    local out = {}
    for slot in pairs(src) do
        if type(slot) == "number" then out[#out + 1] = slot end
    end
    table.sort(out)
    return out
end

-- A row's equipment in the old shape, or nil when the row has none. A row an older version wrote keeps its
-- table, which is read as it is.
function GuildOS:MemberGear(row)
    if type(row) ~= "table" then return nil end
    if type(row.gear) == "table" then return row.gear end
    local gc = row.gc
    if type(gc) ~= "table" then return nil end
    local view = viewOf[gc]
    if not view then
        view = setmetatable({ __gc = gc }, viewMeta)
        viewOf[gc] = view
    end
    return view
end

-- The row's old-shape gear, if any, moved into row.gc. True when the row changed.
function Gear.Normalize(row)
    if type(row) ~= "table" or type(row.gear) ~= "table" then return false end
    row.gc = Gear.PackSet(row.gear)
    row.gear = nil
    return true
end

-- Every row of `members` in the compact shape (db.schema.gear). Idempotent: a row already compact is left
-- alone, so it runs at every load and also takes what an older version wrote since. How many rows changed.
function Gear.MigrateDB(db)
    if type(db) ~= "table" then return 0 end
    db.schema = type(db.schema) == "table" and db.schema or {}
    local n = 0
    for _, row in pairs(type(db.members) == "table" and db.members or {}) do
        if Gear.Normalize(row) then n = n + 1 end
    end
    db.schema.gear = Gear.SCHEMA
    return n
end

----------------------------------------------------------------------
-- The account's other guild databases (memoria.md): GuildOSDB keeps one per guild key a character of the
-- account ever opened, every one loaded at every login. Settings › Data and support lists them (name, size,
-- last opened) and deletes one on request, never the one in use; the digest says once when one has not been
-- opened in GUILD_DB_STALE_DAYS. Nothing is ever deleted on its own.
----------------------------------------------------------------------
GuildOS.GUILD_DB_STALE_DAYS = 90
GuildOS.GUILD_DB_SIZE_TTL = 60   -- seconds the size of the database in use is kept before it is measured again

-- A guild's database is keyed "Guild-Realm" (a character with no guild, "_noguild-Realm"); the account's own
-- tables (accountChars, minimap...) have no dash.
function GuildOS.IsGuildDBKey(k, v)
    return type(k) == "string" and type(v) == "table" and k:find("-", 1, true) ~= nil
end

-- About how many bytes `t` takes in the SavedVariables file (keys, values and their punctuation), walked
-- without recursion; a table deeper than 64 levels is not followed.
function GuildOS.EstimateBytes(root)
    if type(root) ~= "table" then return 0 end
    local total, stack, depths = 0, { root }, { 0 }
    while #stack > 0 do
        local n = #stack
        local t, d = stack[n], depths[n]
        stack[n], depths[n] = nil, nil
        total = total + 4
        for k, v in pairs(t) do
            total = total + ((type(k) == "string") and (#k + 7) or 10)
            local tv = type(v)
            if tv == "string" then total = total + #v + 4
            elseif tv == "number" then total = total + 10
            elseif tv == "boolean" then total = total + 6
            elseif tv == "table" and d < 64 then
                stack[#stack + 1], depths[#depths + 1] = v, d + 1
            end
        end
    end
    return total
end

local sizeOf = {}   -- [key] = { t = the table measured, bytes, at }: another guild's does not change this session
local function measured(key, db, current)
    local c = sizeOf[key]
    local now = GetTime and GetTime() or 0
    if not c or c.t ~= db or (current and now - c.at > GuildOS.GUILD_DB_SIZE_TTL) then
        c = { t = db, bytes = GuildOS.EstimateBytes(db), at = now }
        sizeOf[key] = c
    end
    return c.bytes
end

-- When a guild's database was last opened: db._opened, stamped at each login (ResolveGuildDB). One this
-- version never opened gets the time it was first seen here, marked as such (`_openedEst`): opened then or
-- before. Called once per login, over every database of the account.
function GuildOS:StampGuildDBs(now)
    now = now or time()
    for k, v in pairs(GuildOSDB or {}) do
        if GuildOS.IsGuildDBKey(k, v) and k ~= self.guildKey and tonumber(v._opened) == nil then
            v._opened, v._openedEst = now, true
        end
    end
    if self.db then
        self.db._opened, self.db._openedEst = now, nil
        -- Opened as the one in use again, it may gather data of its own: no longer "merged, safe to delete".
        self.db._mergedInto, self.db._mergedAt = nil, nil
    end
end

-- The guild's name and realm in a database key ("Guild-Azjol-Nerub": "Guild", "Azjol-Nerub"; "Guild-": the realm
-- empty, as WoW: Forever's client gave it for a day, #394).
local function splitDBKey(k)
    return k:match("^(.-)%-(.*)$")
end

-- Whether `key` must never be offered for deletion (release safety S1): the database in use; any other database of
-- the guild this character is in, whatever realm its key carries (WoW: Forever's empty realm of 2026-11-21 made a
-- "Guild-" one, and the 1.34.1 recovery went back to "Guild-<the realm remembered>": either may hold that guild's
-- data); the guildless one of this realm under another spelling of it; and everything while the database in use
-- is not settled yet (the guild's name not arrived), when nothing can tell which is whose.
function GuildOS:IsProtectedGuildDB(key)
    if type(key) ~= "string" then return true end
    if not (self.guildKey and self.db) then return true end
    if key == self.guildKey then return true end
    local name, realm = splitDBKey(key)
    if not name then return true end
    local curName, curRealm = splitDBKey(self.guildKey)
    -- An older copy already merged into the one in use (MergeGuildDB) holds nothing the one in use lacks: it may go.
    local v = type(GuildOSDB) == "table" and GuildOSDB[key] or nil
    if type(v) == "table" and v._mergedInto == self.guildKey and self:IsMergeableCopy(key) then return false end
    if name ~= "_noguild" and name == curName then return true end
    local guild = IsInGuild and IsInGuild() and GetGuildInfo and GetGuildInfo("player") or nil
    if guild and guild == name then return true end
    if name == curName then
        -- The guildless one: this realm by any of the names it was saved under.
        local aliases = { [curRealm or ""] = true, [""] = true, Unknown = true }
        local raw = GetRealmName and GetRealmName()
        if raw then aliases[raw] = true end
        local remembered = self.RealmName and self:RealmName()
        if remembered then aliases[remembered] = true end
        if aliases[realm or ""] then return true end
    end
    return false
end

-- The account's guild databases: { { key, name (nil for the guildless one), realm, noGuild, opened, est,
-- current, protected (this guild's under another key: never deleted), bytes } }, the one in use first, then the
-- most recently opened.
function GuildOS:GuildDatabases()
    local out = {}
    for k, v in pairs(GuildOSDB or {}) do
        if GuildOS.IsGuildDBKey(k, v) then
            local name, realm = splitDBKey(k)
            local current = k == self.guildKey
            local protected = (not current and self:IsProtectedGuildDB(k)) or nil
            out[#out + 1] = { key = k, name = (name ~= "_noguild") and name or nil, realm = realm,
                noGuild = name == "_noguild", opened = tonumber(v._opened), est = v._openedEst and true or nil,
                current = current, protected = protected,
                -- This guild's data under another key (#394): an older copy, merged into the one in use on request.
                copy = (protected and self:IsMergeableCopy(k)) or nil,
                merged = (not current and v._mergedInto == self.guildKey and self.guildKey ~= nil
                    and self:IsMergeableCopy(k)) or nil,
                bytes = measured(k, v, current) }
        end
    end
    table.sort(out, function(a, b)
        if a.current ~= b.current then return a.current end
        if (a.opened or 0) ~= (b.opened or 0) then return (a.opened or 0) > (b.opened or 0) end
        return a.key < b.key
    end)
    return out
end

-- The other databases not opened in `days` (GUILD_DB_STALE_DAYS) at `now`.
function GuildOS:StaleGuildDBs(now, days)
    now = now or time()
    local limit = (days or self.GUILD_DB_STALE_DAYS) * 86400
    local out = {}
    for k, v in pairs(GuildOSDB or {}) do
        if GuildOS.IsGuildDBKey(k, v) and not self:IsProtectedGuildDB(k) then
            local at = tonumber(v._opened)
            if at and now - at >= limit then out[#out + 1] = k end
        end
    end
    table.sort(out)
    return out
end

-- How a database is named on screen: "Guild (Realm)", or "No guild (Realm)".
function GuildOS:GuildDBLabel(e)
    local realm = (e.realm and e.realm ~= "") and e.realm or "?"
    if e.noGuild then return string.format(L["No guild (%s)"], realm) end
    return string.format("%s (%s)", e.name or "?", realm)
end

-- Deletes another guild's database from this account. Never the one in use. True when one went.
function GuildOS:DeleteGuildDB(key)
    if type(GuildOSDB) ~= "table" or self:IsProtectedGuildDB(key) or not GuildOS.IsGuildDBKey(key, GuildOSDB[key]) then
        return false
    end
    GuildOSDB[key] = nil
    sizeOf[key] = nil
    if type(GuildOSDB._staleDbTold) == "table" then GuildOSDB._staleDbTold[key] = nil end
    if type(GuildOSDB._copyTold) == "table" then GuildOSDB._copyTold[key] = nil end
    return true
end

-- Settings' Delete beside one of them: asked first, since it cannot be undone. `after` runs once it went.
function GuildOS:AskDeleteGuildDB(key, after)
    if self:IsProtectedGuildDB(key) or not GuildOS.IsGuildDBKey(key, GuildOSDB and GuildOSDB[key]) then return false end
    GuildOS.Dialogs["GUILDOS_DELETE_GUILD_DB"] = GuildOS.Dialogs["GUILDOS_DELETE_GUILD_DB"] or {
        text = L["Delete every GuildOS record of %s on this account? This cannot be undone."],
        button1 = L["Delete"], button2 = L["Cancel"], danger = true,
        OnAccept = function(dialog)
            local d = dialog and dialog.data
            if d and GuildOS:DeleteGuildDB(d.key) then
                GuildOS:Print(string.format(L["Deleted the GuildOS data of %s."], d.label))
                if d.after then d.after() end
            end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    local name, realm = splitDBKey(key)
    local label = self:GuildDBLabel({ key = key, name = name, realm = realm, noGuild = name == "_noguild" })
    GuildOS:ShowDialog("GUILDOS_DELETE_GUILD_DB", label, nil, { key = key, label = label, after = after })
    return true
end

----------------------------------------------------------------------
-- Merging an older copy of this guild into the one in use (#460). WoW: Forever's client gave no realm for a day
-- (#394), and the guild's data then went to "Guild-": two databases of the same guild, the copy listed as "this
-- guild" and the live one as "in use", with "Erase guild data" right below. Merge takes from the copy what the
-- live one lacks, never the other way round, and only then may the copy be deleted.
----------------------------------------------------------------------
-- WoW: Forever only: there one guild's data could end up under two keys. On TBC and retail a key of the same name on
-- another realm is another guild, never a copy. A copy is a key of this guild's name whose realm part is "", "Unknown"
-- or another spelling of this realm (the #394 shapes).
function GuildOS:IsMergeableCopy(key)
    if type(key) ~= "string" or not (self.guildKey and self.db) or key == self.guildKey then return false end
    if self.Client and (self.Client.isAnniversary or self.Client.isRetail) then return false end
    local v = type(GuildOSDB) == "table" and GuildOSDB[key] or nil
    if not GuildOS.IsGuildDBKey(key, v) then return false end
    local name, realm = splitDBKey(key)
    local curName, curRealm = splitDBKey(self.guildKey)
    if not name or name ~= curName then return false end
    local aliases = { [""] = true, Unknown = true, [curRealm or ""] = true }
    local raw = GetRealmName and GetRealmName()
    if raw then aliases[raw] = true end
    local remembered = self.RealmName and self:RealmName()
    if remembered then aliases[remembered] = true end
    return aliases[realm or ""] == true
end

-- A rescue, not a sync: only the stores where a key live lacks cannot be one live deleted or renamed, or where a
-- ghost cleans itself up, come over, and only their keys live lacks; every other store stays exactly as live has it
-- (cores, the LFG board, alt links, the guild's wishlists, the officers' notes, the bans, the points, the logs, the
-- settings: in each a missing key may be a deletion or a rename). Never schema, never an old shape, never what a
-- client keeps for itself.
--   members, firstSeen, recipeIds: keyed by member, and a member no longer on the roster is dropped from them at the
--     next roster pass (GuildOS:DropDeparted);
--   trials: keyed by member, those live tombstoned (trialTombs) left out;
--   raidTracker.sessions: the nights live lacks, those it deleted (deletedSessions) or folded (mergedSessions) left out;
--   memberHistory: the members live lacks; one still "in the guild" in the copy and not on the roster live last saw
--     has that passage closed where the copy last saw it, so nobody reads as a member who is not.
GuildOS.MERGE_KEYED = { members = true, firstSeen = true, recipeIds = true, trials = true }
-- A field of an old shape inside a record: never copied (row.gear became row.gc).
local MERGE_OLD_FIELD = { gear = true }

-- A copy of a value coming over: the old shapes' fields left behind.
local function bring(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do
        if not MERGE_OLD_FIELD[k] then out[k] = bring(x) end
    end
    return out
end

-- When the copy was last in use: its stamp, else the roster it last saw.
local function copySeenAt(src)
    local t = tonumber(src._opened)
    local base = type(src.memberHistoryBase) == "table" and tonumber(src.memberHistoryBase.at) or nil
    if base and (not t or base > t) then t = base end
    return t or (time and time()) or 0
end

-- A store of the copy keyed by member, rekeyed as this client keys them (LocalMemberKey): the copy was written the
-- day the realm was empty, so its "Ana" is live's "Ana-Realm". Two of the copy's keys that are one member: the first
-- kept. Every lacks and tombstone test runs on these keys, so a member live has is never added again.
local function localKeys(t)
    local out = {}
    if type(t) ~= "table" then return out end
    for k, v in pairs(t) do
        local lk = k
        if type(k) == "string" and k ~= "" then
            local name = k:match("^([^-]+)%-?$")
            -- A bare name (or "Name-", the empty realm) is a member of this realm; anything else as this client keys it.
            lk = name and (GuildOS:GetPlayerKey(name) or k) or GuildOS:LocalMemberKey(k)
        end
        if out[lk] == nil then out[lk] = v end
    end
    return out
end

-- What merging database `src` into `dst` gives, built apart (pure; tools/memory-compact.lua): a table of the
-- top-level keys that change, each a new table, and the counts. `dst` and `src` are not touched; the caller swaps the
-- changes in. Only adds: nothing live has is removed or rewritten.
function GuildOS.MergeGuildDBPlan(dst, src)
    local stats = { keys = 0, entries = 0 }
    local changes = {}
    if type(dst) ~= "table" or type(src) ~= "table" or dst == src then return changes, stats end
    local function store(k)
        if changes[k] then return changes[k] end
        changes[k] = type(dst[k]) == "table" and GuildOS:DeepCopy(dst[k]) or {}
        return changes[k]
    end
    local tombs = type(dst.trialTombs) == "table" and dst.trialTombs or {}
    for k in pairs(GuildOS.MERGE_KEYED) do
        local from = type(src[k]) == "table" and localKeys(src[k]) or nil
        if from then
            local have = type(dst[k]) == "table" and dst[k] or {}
            for key, v in pairs(from) do
                if have[key] == nil and type(v) == (k == "firstSeen" and "number" or "table")
                    and not (k == "trials" and tombs[key] ~= nil) then
                    store(k)[key] = bring(v)
                    stats.keys = stats.keys + 1
                end
            end
        end
    end
    -- The raid nights.
    local rtFrom = type(src.raidTracker) == "table" and type(src.raidTracker.sessions) == "table" and src.raidTracker.sessions
    if rtFrom then
        local rt = type(dst.raidTracker) == "table" and dst.raidTracker or {}
        local have = type(rt.sessions) == "table" and rt.sessions or {}
        local dead = type(rt.deletedSessions) == "table" and rt.deletedSessions or {}
        local folded = type(rt.mergedSessions) == "table" and rt.mergedSessions or {}
        for id, sess in pairs(rtFrom) do
            if have[id] == nil and dead[id] == nil and folded[id] == nil and type(sess) == "table" then
                local into = store("raidTracker")
                into.sessions = type(into.sessions) == "table" and into.sessions or {}
                into.sessions[id] = bring(sess)
                stats.entries = stats.entries + 1
            end
        end
    end
    -- The member history: the members live lacks, none left "in the guild" who is not on live's roster.
    local hFrom = type(src.memberHistory) == "table" and localKeys(src.memberHistory)
    if hFrom then
        local have = type(dst.memberHistory) == "table" and dst.memberHistory or {}
        local onRoster = type(dst.memberHistoryBase) == "table" and type(dst.memberHistoryBase.m) == "table"
            and dst.memberHistoryBase.m or {}
        local at = copySeenAt(src)
        for key, rec in pairs(hFrom) do
            if have[key] == nil and type(rec) == "table" then
                local r = bring(rec)
                local stints = type(r.stints) == "table" and r.stints or nil
                local last = stints and stints[#stints]
                if type(last) == "table" and last.leftAt == nil and onRoster[key] == nil then
                    last.leftAt, last.leftEst, last.how = math.max(at, tonumber(last.joinAt) or 0), true, "gone"
                end
                store("memberHistory")[key] = r
                stats.keys = stats.keys + 1
            end
        end
    end
    return changes, stats
end

-- The same, applied to `dst` at once (the changes swapped in only once all of them are built). Returns the counts.
function GuildOS.MergeGuildDBTables(dst, src)
    local changes, stats = GuildOS.MergeGuildDBPlan(dst, src)
    for k, v in pairs(changes) do dst[k] = v end
    return stats
end

-- The older copy of this guild at `key` into the one in use, the copy stamped as merged (and so deletable). Under
-- SafeCall: an error changes nothing and is said. Nil when it is not such a copy, or when it failed.
function GuildOS:MergeGuildDB(key, now)
    if type(GuildOSDB) ~= "table" or not self:IsMergeableCopy(key) then return nil end
    local src = GuildOSDB[key]
    local ok, changes, stats = pcall(GuildOS.MergeGuildDBPlan, self.db, src)
    if not ok then
        if self.Print then self:Print(L["The merge failed: nothing was changed."]) end
        if self.RecordError then pcall(self.RecordError, self, "MergeGuildDB: " .. tostring(changes)) end
        return nil
    end
    for k, v in pairs(changes) do self.db[k] = v end
    -- The history's ceiling, as at its own load.
    local MH = self.MemberHistory
    if MH and MH.Cap and type(self.db.memberHistory) == "table" then pcall(MH.Cap, self.db.memberHistory, MH.MAX_KEYS) end
    src._mergedInto, src._mergedAt = self.guildKey, now or time()
    sizeOf[self.guildKey], sizeOf[key] = nil, nil
    return stats
end

local function sizeLabel(bytes)
    if bytes >= 1024 * 1024 then return string.format(L["%.1f MB"], bytes / (1024 * 1024)) end
    return string.format(L["%d KB"], math.max(1, math.floor(bytes / 1024 + 0.5)))
end
GuildOS.GuildDBSizeText = sizeLabel

-- Settings' Merge beside an older copy: asked first, then merged and the interface reloaded (every module reads
-- the merged data afresh, and the conversions run over it).
function GuildOS:AskMergeGuildDB(key)
    local src = type(GuildOSDB) == "table" and GuildOSDB[key] or nil
    if not (src and self:IsMergeableCopy(key)) then return false end
    GuildOS.Dialogs["GUILDOS_MERGE_GUILD_DB"] = GuildOS.Dialogs["GUILDOS_MERGE_GUILD_DB"] or {
        text = L["Merge the older copy %s into the data in use (%s)? Only the members, their history, first sightings, recipes, trials and raid nights that this copy has and the data in use lacks are added. Nothing is removed, and nothing the data in use already has is changed. The interface reloads."],
        button1 = L["Merge"], button2 = L["Cancel"],
        OnAccept = function(dialog)
            local d = dialog and dialog.data
            if d and GuildOS:MergeGuildDB(d.key) then
                GuildOS:Print(string.format(L["Merged %s into the data in use. It can now be deleted in Settings › Data and support."], d.label))
                ReloadUI()
            end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    local name, realm = splitDBKey(key)
    local label = self:GuildDBLabel({ key = key, name = name, realm = realm, noGuild = name == "_noguild" })
    local cname, crealm = splitDBKey(self.guildKey)
    local current = self:GuildDBLabel({ name = cname, realm = crealm, noGuild = cname == "_noguild" })
    GuildOS:ShowDialog("GUILDOS_MERGE_GUILD_DB", label, current, { key = key, label = label })
    return true
end

-- The older copies of this guild not merged yet (#460), sorted: listed in Settings › Data and support only, where nobody
-- looked (issue #484: "Filhos da Horda (?)", there since the realm key changed).
function GuildOS:UnmergedCopies()
    local out = {}
    if type(GuildOSDB) ~= "table" or not (self.guildKey and self.db) then return out end
    for k, v in pairs(GuildOSDB) do
        if GuildOS.IsGuildDBKey(k, v) and k ~= self.guildKey and v._mergedInto ~= self.guildKey and self:IsMergeableCopy(k) then
            out[#out + 1] = k
        end
    end
    table.sort(out)
    return out
end

-- One chat line a copy, once on this account (GuildOSDB._copyTold[key]; a copy deleted is forgotten there): where to
-- merge it. How many were told now.
function GuildOS:TellUnmergedCopies()
    if type(GuildOSDB) ~= "table" then return 0 end
    local told = type(GuildOSDB._copyTold) == "table" and GuildOSDB._copyTold or nil
    local n = 0
    for _, k in ipairs(self:UnmergedCopies()) do
        if not (told and told[k]) then
            local name, realm = splitDBKey(k)
            self:Print(string.format(L["An older copy of this guild's data is on this account: %s. Merge it in Settings › Data and support."],
                self:GuildDBLabel({ key = k, name = name, realm = realm, noGuild = name == "_noguild" })))
            told = told or {}
            GuildOSDB._copyTold = told
            told[k] = true
            n = n + 1
        end
    end
    return n
end

-- The digest's line, once per database (GuildOSDB._staleDbTold): how many of the account's other guild
-- databases were not opened in 90 days, and where to delete them. nil when there is none not told yet.
function GuildOS:StaleGuildDBLine(now)
    local told = type(GuildOSDB) == "table" and type(GuildOSDB._staleDbTold) == "table" and GuildOSDB._staleDbTold or {}
    local stale, fresh = self:StaleGuildDBs(now), false
    for _, k in ipairs(stale) do
        if not told[k] then fresh = true end
    end
    if not fresh then return nil, stale end
    return string.format(L["%d guild database(s) on this account not opened in %d days: Settings › Data and support"],
        #stale, self.GUILD_DB_STALE_DAYS), stale
end

function GuildOS:MarkStaleGuildDBsTold(keys)
    if type(GuildOSDB) ~= "table" then return end
    GuildOSDB._staleDbTold = type(GuildOSDB._staleDbTold) == "table" and GuildOSDB._staleDbTold or {}
    for _, k in ipairs(keys or {}) do GuildOSDB._staleDbTold[k] = true end
end
