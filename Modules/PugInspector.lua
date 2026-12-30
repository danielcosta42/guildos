----------------------------------------------------------------------
-- Guild OS - Pug Inspector ("Do I know this pug?")
-- Classifies the members of the player's current party/raid against data
-- GuildOS already holds (ban list, guild roster, alt links, notes, roster
-- log). PURE classifier + a live group Scan. NO new sync: everything is
-- read-only against existing state.
--
-- TAINT SAFETY: reads the group roster (GetRaidRosterInfo / party units) and
-- our own db only. Makes no protected call and overwrites no Blizzard global.
--
-- Rule 10 (no business logic in UI): the classification lives here; UI just
-- renders Scan() and flips the auto-open pref through our getters/setters.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local PugInspector = {}
GuildOS.PugInspector = PugInspector
local L = GuildOS.L

function PugInspector:Initialize()
    self:_SetupEvents()
    self:_RegisterTests()
end

----------------------------------------------------------------------
-- Pure decision (deterministic; unit-tested via /gos selftest).
-- Takes explicit facts so tests pin each branch with no live state.
--   facts = {
--     banned, reason,            -- BanList
--     inGuild,                   -- this char is itself on the guild roster
--     isAlt, mainShort, mainInGuild,  -- altLinks resolution
--     exMember,                  -- best-effort, from the member history (#425) or the roster log
--     exDetail,                  -- when they left and their days in the guild (the member history)
--     note,                      -- officer/public note (already resolved)
--   }
-- Returns { tag, detail, severity }. severity in high|warn|guild|unknown.
--
-- Order (most useful first): Banned -> Guildmate/Alt -> Alt of a guild main
-- -> Ex-member -> Unknown. A note is appended as `detail` for any non-banned
-- tag; on a banned player the ban reason is the more important detail and the
-- note is intentionally dropped.
----------------------------------------------------------------------
function PugInspector:_Decide(facts)
    local f = facts or {}
    local tag, detail, severity

    if f.banned then
        tag      = L["BANNED"]
        detail   = f.reason
        severity = "high"
    elseif f.inGuild then
        if f.isAlt and f.mainShort and f.mainShort ~= "" then
            tag = string.format(L["Alt of %s"], f.mainShort)
        else
            tag = L["Guildmate"]
        end
        severity = "guild"
    elseif f.isAlt and f.mainInGuild and f.mainShort and f.mainShort ~= "" then
        tag      = string.format(L["Alt of %s (guild)"], f.mainShort)
        severity = "guild"
    elseif f.exMember then
        tag      = L["Ex-member"]
        detail   = f.exDetail
        severity = "warn"
    elseif f.alliedGuild and f.alliedGuild ~= "" then
        -- Ranked below ex-member on purpose: "this person left us" is the more
        -- urgent fact than "this person is a friend of the guild". No new sync
        -- pays for this; the allied roster is already cached locally.
        tag      = string.format(L["Ally (%s)"], f.alliedGuild)
        severity = "guild"
    else
        tag      = L["Unknown (not in guild)"]
        severity = "unknown"
    end

    if not f.banned and f.note and f.note ~= "" then
        local noted = string.format(L["Note: %s"], f.note)
        detail = detail and (detail .. " · " .. noted) or noted
    end

    return { tag = tag, detail = detail, severity = severity }
end

----------------------------------------------------------------------
-- Pure: best-effort ex-member detection. Given a roster-log list (any order),
-- returns the action of the MOST RECENT event whose target short-name matches
-- `short` (case-insensitive), or nil. A later "join" therefore overrides an
-- earlier "leave"/"kick", so a rejoined player is not mislabelled. Callers
-- only treat "leave"/"kick" as ex-member, and only for players NOT currently
-- on the roster, so a stale record can never mislabel a present guildmate.
----------------------------------------------------------------------
-- Who a name is, for matching: the short name elsewhere; on retail the whole key, since a namesake
-- on another connected realm is somebody else (a name without a realm is on this one; issue #184).
local function whoIs(name)
    if GuildOS.Client.isRetail then return (GuildOS:KeyOfRosterName(name) or name):lower() end
    return (name:match("^([^-]+)") or name):lower()
end

function PugInspector:_LastRosterAction(name, log)
    if not name or name == "" or type(log) ~= "table" then return nil end
    local want = whoIs(name)
    local bestTs, bestAction = -1, nil
    for _, e in ipairs(log) do
        local t = e.target and whoIs(e.target)
        if t and t == want then
            local ts = e.timestamp or 0
            if ts >= bestTs then
                bestTs, bestAction = ts, e.action
            end
        end
    end
    return bestAction
end

----------------------------------------------------------------------
-- Live data sources (built once per Scan). Injectable: pass a table with the
-- same shape to Classify to test it without live guild/ban/alt state.
----------------------------------------------------------------------
function PugInspector:_LiveSources()
    local db = GuildOS.db or {}

    -- Guild roster short-name set (lowercased) for O(1) membership checks; on retail the whole
    -- keys, so a namesake on another connected realm is not taken for a guildmate (issue #184).
    local guildShort, guildKeys = {}, GuildOS.Client.isRetail and {} or nil
    local n = GetNumGuildMembers() or 0
    for i = 1, n do
        local full = GetGuildRosterInfo(i)
        if full then
            local s = full:match("^([^-]+)") or full
            guildShort[s:lower()] = true
            if guildKeys then guildKeys[GuildOS:KeyOfRosterName(full):lower()] = true end
        end
    end

    local log = (GuildOS.RosterLog and GuildOS.RosterLog.GetLog and GuildOS.RosterLog:GetLog()) or nil
    local officerNotes = db.officerNotes or {}

    return {
        guildShort = guildShort,
        guildKeys  = guildKeys,
        altLinks   = db.altLinks or {},
        log        = log,
        -- The member history (issue #425): when a former member left and their days in the guild.
        history    = GuildOS.MemberHistory and function(key)
            local MH = GuildOS.MemberHistory
            local last = MH:LastLeft(key)
            if not last then return nil end
            local days = MH:TenureDays(key)
            return string.format(L["Left %s, %s days in the guild"], GuildOS:DateText(last.leftAt, "/%Y"),
                days and tostring(days) or "?")
        end or nil,
        realm      = GuildOS:GetClientRealm() or "",
        -- The member's key on retail, where BanList keeps the realm; the short name elsewhere.
        banEntry   = function(name)
            if GuildOS.BanList and GuildOS.BanList:IsBanned(name) then
                return GuildOS.BanList:Get(name)
            end
            return nil
        end,
        -- Officer note (most recent) first, else the guild public note. The
        -- public note only exists for a roster member, so it is only fetched
        -- when inGuild (also bounds the O(roster) FindGuildRosterIndex scan).
        -- Both are member-authored, so they go through the shared sanitizer
        -- before reaching a FontString (a bare "|" would inject an escape).
        noteFor    = function(short, realm, key, inGuild)
            local on = officerNotes[key]
            local text = on and on.notes and on.notes[1] and on.notes[1].text
            if text and text ~= "" then
                return GuildOS:SanitizeUserText(text, 80)
            end
            if inGuild and GuildOS.Compat and GuildOS.Compat.GetGuildPublicNote then
                local pub = GuildOS.Compat.GetGuildPublicNote(short, realm)
                if pub and pub ~= "" then
                    return GuildOS:SanitizeUserText(pub, 80)
                end
            end
            return nil
        end,
    }
end

----------------------------------------------------------------------
-- Classify one player by name. `name` may be "Name" or "Name-Realm".
-- KEY-FORM: db.altLinks / db.officerNotes keys are "Name-Realm", or the
-- name alone without a realm (GetPlayerKey), while the group/guild APIs hand back bare "Name". We
-- normalize BOTH sides here: short + realm -> "Name-Realm" for the table
-- lookups, short (lowercased) for the roster / ban short-name checks.
----------------------------------------------------------------------
function PugInspector:Classify(name, srcs)
    srcs = srcs or self:_LiveSources()
    local short = (name and (name:match("^([^-]+)") or name)) or ""
    local realm = (name and name:match("%-(.+)$")) or srcs.realm or ""
    -- The member key rule, so a guildmate in the group keys as their roster line does: on WoW:
    -- Forever the group names a realm the roster never gives (issue #95).
    local key   = realm ~= "" and GuildOS:GetPlayerKey(short, realm) or short
    local shortLower = short:lower()

    local f = {}

    -- On retail by the whole key: a bare group name is a member of this realm, not a namesake's (#184).
    local ban = srcs.banEntry and srcs.banEntry(GuildOS.Client.isRetail and key or short)
    if ban then
        f.banned = true
        f.reason = ban.reason or L["(no reason)"]
    end

    -- On retail by the whole key: a guildmate's namesake on another connected realm is not one (#184).
    local function inGuild(k, s)
        if srcs.guildKeys and GuildOS.Client.isRetail then return srcs.guildKeys[k:lower()] and true or false end
        return (srcs.guildShort and srcs.guildShort[s:lower()]) and true or false
    end
    f.inGuild = inGuild(key, short)

    local mainKey = srcs.altLinks and srcs.altLinks[key]
    if mainKey then
        f.isAlt = true
        f.mainShort = mainKey:match("^([^-]+)") or mainKey
        f.mainInGuild = inGuild(mainKey, f.mainShort or "")
    end

    -- Never for somebody on the roster: a stale record must not mislabel a present guildmate.
    local past = not f.inGuild and srcs.history and srcs.history(key)
    if past then
        f.exMember, f.exDetail = true, past
    elseif srcs.log then
        local last = self:_LastRosterAction(name or shortLower, srcs.log)
        f.exMember = (last == "leave" or last == "kick")
    end

    if srcs.noteFor then
        f.note = srcs.noteFor(short, realm, key, f.inGuild)
    end

    -- Allied guild, straight from the cached alliance roster. Read-only, no
    -- new sync, and nil for everyone when this guild is in no alliance.
    if GuildOS.Alliance and GuildOS.Alliance.GuildOfMember then
        f.alliedGuild = GuildOS.Alliance:GuildOfMember(short)
    end

    return self:_Decide(f)
end

----------------------------------------------------------------------
-- Current group membership (self excluded). Returns { {name, full, class, unit} }.
-- `name` is the short display name; `full` keeps any realm suffix so Classify
-- can resolve the "Name-Realm" table keys; `class` is the class file token.
----------------------------------------------------------------------
function PugInspector:_GroupMembers()
    local out = {}

    if IsInRaid and IsInRaid() then
        local n = GetNumGroupMembers() or 0
        for i = 1, n do
            local name, _, _, _, _, classFile = GetRaidRosterInfo(i)
            -- A name the client keeps secret cannot be matched; that member is skipped (issue #184).
            if name and not GuildOS.Compat.IsSecret(name, classFile) then
                -- On WoW: Forever the hyphen is the surname's ("Ana-Lima" is "Ana Lima"), never a realm's.
                local short = GuildOS:ShortName(name) or name
                if not GuildOS.Compat.IsPlayer("raid" .. i) then
                    local full = (GuildOS.Client.has and GuildOS.Client.has.surnames) and short or name
                    out[#out + 1] = { name = short, full = full, class = classFile or "", unit = "raid" .. i }
                end
            end
        end
    elseif IsInGroup and IsInGroup() then
        for i = 1, (GetNumGroupMembers() or 1) - 1 do
            local unit = "party" .. i
            if UnitExists(unit) then
                local nm, realm, cf = GuildOS.Compat.UnitWholeName(unit)
                if nm then
                    -- Retail: a connected realm's member keeps their realm (issue #184).
                    local full = (GuildOS.Client.isRetail and realm and realm ~= "") and GuildOS:GetPlayerKey(nm, realm) or nm
                    out[#out + 1] = { name = GuildOS:ShortName(nm) or nm, full = full, class = cf or "", unit = unit }
                end
            end
        end
    end

    return out
end

-- Classify every member of the current group. Returns a list of
-- { name, class, unit, tag, detail, severity }. Empty when solo / not grouped.
function PugInspector:Scan()
    local srcs = self:_LiveSources()
    local out = {}
    for _, m in ipairs(self:_GroupMembers()) do
        local c = self:Classify(m.full, srcs)
        out[#out + 1] = {
            name = m.name, class = m.class, unit = m.unit,
            tag = c.tag, detail = c.detail, severity = c.severity,
        }
    end
    return out
end

----------------------------------------------------------------------
-- Auto-open preference (persisted; default OFF). UI reads/writes ONLY
-- through these; it never touches db directly (Rule 8).
----------------------------------------------------------------------
function PugInspector:IsAutoOpen()
    return GuildOS:GetSetting("pugAutoOpen") == true
end

function PugInspector:SetAutoOpen(on)
    GuildOS:SetSetting("pugAutoOpen", on and true or false)
end

----------------------------------------------------------------------
-- Events + auto-open. GROUP_ROSTER_UPDATE fires in bursts as a group forms,
-- so we debounce, then: refresh the window if it's open, and (if the pref is
-- on) show it ONCE per distinct group when it contains a high-severity
-- member. _autoShown is reset only when the group's member signature changes,
-- so it will not reopen every roster tick for the same group.
----------------------------------------------------------------------
local function groupSig(scan)
    local names = {}
    for _, e in ipairs(scan) do names[#names + 1] = (e.name or ""):lower() end
    table.sort(names)
    return table.concat(names, ",")
end

-- Who is in the group, as one string, from the group API alone (no classification): the scan's trigger.
local sigNames = {}
function PugInspector:_MemberSig()
    local n = 0
    for _, m in ipairs(self:_GroupMembers()) do
        n = n + 1
        sigNames[n] = m.full or m.name or ""
    end
    for i = #sigNames, n + 1, -1 do sigNames[i] = nil end
    table.sort(sigNames)
    return table.concat(sigNames, ",")
end

function PugInspector:_SetupEvents()
    if self._eventFrame then return end
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "GROUP_ROSTER_UPDATE")
    f:SetScript("OnEvent", function() PugInspector:_OnGroupUpdate() end)
    self._eventFrame = f
end

function PugInspector:_OnGroupUpdate()
    if self._debounce then return end
    self._debounce = true
    GuildOS.Compat.After(0.5, function()
        PugInspector._debounce = false
        GuildOS:SafeCall(function() PugInspector:_Evaluate() end)
    end)
end

function PugInspector:_Evaluate()
    if not (IsInGroup and IsInGroup()) then
        self._groupSig, self._memberSig = nil, nil
        self._autoShown = false
        if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
        return
    end

    -- The open window classifies the group itself (its Refresh). Without the auto-open nothing else reads a
    -- scan, and a raid's GROUP_ROSTER_UPDATE comes many times a minute: no scan then (memory audit, memoria.md).
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
    if not self:IsAutoOpen() then
        self._groupSig, self._memberSig = nil, nil
        return
    end
    -- The same members as the last scan: their verdicts were already looked at.
    local cheap = self:_MemberSig()
    if cheap == self._memberSig and self._autoShown ~= nil then return end
    self._memberSig = cheap

    local scan = self:Scan()
    local sig = groupSig(scan)
    if sig ~= self._groupSig then
        self._groupSig = sig
        self._autoShown = false
    end

    if not self._autoShown then
        for _, e in ipairs(scan) do
            if e.severity == "high" then
                self._autoShown = true
                if self.uiOpen then GuildOS:SafeCall(self.uiOpen) end
                break
            end
        end
    end
end

----------------------------------------------------------------------
-- Self-tests (pure logic only; injected facts/sources, never live state).
----------------------------------------------------------------------
function PugInspector:_RegisterTests()
    if not GuildOS.SelfTest then return end
    local S = GuildOS.SelfTest

    S:Register("pug.decide_banned", function()
        local r = PugInspector:_Decide({ banned = true, reason = "ninja" })
        if r.severity ~= "high" then return false, "severity " .. tostring(r.severity) end
        if r.detail ~= "ninja" then return false, "detail " .. tostring(r.detail) end
        if r.tag ~= L["BANNED"] then return false, "tag " .. tostring(r.tag) end
        return true
    end)

    S:Register("pug.decide_banned_keeps_reason_over_note", function()
        local r = PugInspector:_Decide({ banned = true, reason = "ninja", note = "nice" })
        if r.detail ~= "ninja" then return false, "note must not override reason" end
        return true
    end)

    S:Register("pug.decide_guildmate", function()
        local r = PugInspector:_Decide({ inGuild = true })
        if r.tag ~= L["Guildmate"] or r.severity ~= "guild" then return false, tostring(r.tag) end
        if r.detail ~= nil then return false, "no detail expected" end
        return true
    end)

    S:Register("pug.decide_alt_in_guild", function()
        local r = PugInspector:_Decide({ inGuild = true, isAlt = true, mainShort = "Thordak" })
        if r.tag ~= string.format(L["Alt of %s"], "Thordak") then return false, tostring(r.tag) end
        if r.severity ~= "guild" then return false, "severity" end
        return true
    end)

    S:Register("pug.decide_alt_of_guild_main", function()
        local r = PugInspector:_Decide({ isAlt = true, mainInGuild = true, mainShort = "Thordak" })
        if r.tag ~= string.format(L["Alt of %s (guild)"], "Thordak") then return false, tostring(r.tag) end
        if r.severity ~= "guild" then return false, "severity" end
        return true
    end)

    S:Register("pug.decide_alt_of_nonguild_is_unknown", function()
        -- An alt whose main is NOT in the guild, and who is not on the roster,
        -- must not claim a guild relationship: it falls through to Unknown.
        local r = PugInspector:_Decide({ isAlt = true, mainInGuild = false, mainShort = "Ghost" })
        if r.tag ~= L["Unknown (not in guild)"] or r.severity ~= "unknown" then return false, tostring(r.tag) end
        return true
    end)

    S:Register("pug.decide_exmember", function()
        local r = PugInspector:_Decide({ exMember = true })
        if r.tag ~= L["Ex-member"] or r.severity ~= "warn" then return false, tostring(r.tag) end
        return true
    end)

    S:Register("pug.decide_exmember_history", function()
        local r = PugInspector:_Decide({ exMember = true, exDetail = "Left 01/02/2025", note = "x" })
        if r.tag ~= L["Ex-member"] then return false, "tag" end
        if r.detail ~= "Left 01/02/2025 · " .. string.format(L["Note: %s"], "x") then return false, tostring(r.detail) end
        return true
    end)

    S:Register("pug.decide_allied", function()
        local r = PugInspector:_Decide({ alliedGuild = "Guild B" })
        if r.tag ~= string.format(L["Ally (%s)"], "Guild B") then return false, tostring(r.tag) end
        if r.severity ~= "guild" then return false, "severity " .. tostring(r.severity) end
        -- Ranked below the warnings: an ex-member or a ban still wins.
        local ex = PugInspector:_Decide({ alliedGuild = "Guild B", exMember = true })
        if ex.tag ~= L["Ex-member"] then return false, "ex-member must outrank ally" end
        local ban = PugInspector:_Decide({ alliedGuild = "Guild B", banned = true, reason = "x" })
        if ban.tag ~= L["BANNED"] then return false, "ban must outrank ally" end
        -- Empty string must not produce an "Ally ()" tag.
        if PugInspector:_Decide({ alliedGuild = "" }).tag ~= L["Unknown (not in guild)"] then
            return false, "empty allied guild must fall through"
        end
        return true
    end)

    S:Register("pug.decide_unknown", function()
        local r = PugInspector:_Decide({})
        if r.tag ~= L["Unknown (not in guild)"] or r.severity ~= "unknown" then return false, tostring(r.tag) end
        return true
    end)

    S:Register("pug.decide_note_appended", function()
        local r = PugInspector:_Decide({ inGuild = true, note = "solid healer" })
        if r.tag ~= L["Guildmate"] then return false, "tag" end
        if r.detail ~= string.format(L["Note: %s"], "solid healer") then return false, "detail " .. tostring(r.detail) end
        return true
    end)

    S:Register("pug.lastaction_leave", function()
        local log = {
            { action = "join",  target = "Zed", timestamp = 10 },
            { action = "leave", target = "Zed", timestamp = 20 },
        }
        if PugInspector:_LastRosterAction("zed", log) ~= "leave" then return false, "should be leave" end
        return true
    end)

    S:Register("pug.lastaction_rejoin_wins", function()
        local log = {
            { action = "leave", target = "Zed", timestamp = 20 },
            { action = "join",  target = "Zed", timestamp = 30 },
        }
        if PugInspector:_LastRosterAction("Zed", log) ~= "join" then return false, "rejoin must win" end
        if PugInspector:_LastRosterAction("Nobody", log) ~= nil then return false, "unknown name" end
        return true
    end)

    S:Register("pug.classify_keyform", function()
        -- KEY-FORM: altLinks key is "Bornax-TestRealm"; the group API hands us
        -- bare "Bornax". Classify must rebuild the key and resolve the alt.
        local srcs = {
            realm = "TestRealm",
            guildShort = { ["thordak"] = true, ["kaelra"] = true },
            -- Through the key rule: on WoW: Forever a realm never splits a key (issue #95).
            altLinks = { [GuildOS:GetPlayerKey("Bornax", "TestRealm")] = GuildOS:GetPlayerKey("Thordak", "TestRealm") },
            -- Asked by the short name, or on retail by the key (#184).
            banEntry = function(s) if (s:match("^([^-]+)") or s) == "Zezinho" then return { reason = "ninja" } end end,
            noteFor = function() return nil end,
        }
        local a = PugInspector:Classify("Bornax", srcs)
        if a.tag ~= string.format(L["Alt of %s (guild)"], "Thordak") then return false, "alt " .. tostring(a.tag) end
        local g = PugInspector:Classify("Kaelra", srcs)
        if g.tag ~= L["Guildmate"] then return false, "guildmate " .. tostring(g.tag) end
        local b = PugInspector:Classify("Zezinho", srcs)
        if b.severity ~= "high" or b.detail ~= "ninja" then return false, "banned " .. tostring(b.tag) end
        local u = PugInspector:Classify("Strangr", srcs)
        if u.severity ~= "unknown" then return false, "unknown " .. tostring(u.tag) end
        return true
    end)
end
