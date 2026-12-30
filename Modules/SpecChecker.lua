----------------------------------------------------------------------
-- Guild OS - Spec Checker
-- Collects talent spec data for the local player and, for group
-- members, via the Inspect API (NotifyInspect + INSPECT_READY).
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local C_Timer = GuildOS.Timer or C_Timer   -- timed by /gos debug spikes (Core/Core.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local SpecChecker = {}  -- luacheck: ignore 111
GuildOS.SpecChecker = SpecChecker
local L = GuildOS.L

-- Time between inspect requests to avoid server throttle
local INSPECT_DELAY = 1.5
-- Seconds after PLAYER_SPECIALIZATION_CHANGED before my spec is read: the client settles the
-- talents and the loadout's gear a moment after the event (issue #184).
local SPEC_SETTLE = 1
-- Seconds an inspect may go unanswered before the scan moves on (audit R12): the server drops an
-- inspect now and then, and the queue otherwise waits for INSPECT_READY for good.
local INSPECT_TIMEOUT = 3

-- Internal state
local inspectQueue   = {}
local inspectPending = nil
local specChangePending = false

----------------------------------------------------------------------
-- TBC spec names per class, ordered by talent tab index (1-3).
-- GetTalentTabInfo returns a numeric ID as return 1 in the Anniversary
-- client, so we look up names from the class token instead.
----------------------------------------------------------------------
local CLASS_SPEC_NAMES = {
    WARRIOR = { "Arms",         "Fury",          "Protection"    },
    PALADIN = { "Holy",         "Protection",    "Retribution"   },
    HUNTER  = { "Beast Mastery","Marksmanship",  "Survival"      },
    ROGUE   = { "Assassination","Combat",        "Subtlety"      },
    PRIEST  = { "Discipline",   "Holy",          "Shadow"        },
    SHAMAN  = { "Elemental",    "Enhancement",   "Restoration"   },
    MAGE    = { "Arcane",       "Fire",          "Frost"         },
    WARLOCK = { "Affliction",   "Demonology",    "Destruction"   },
    DRUID   = { "Balance",      "Feral Combat",  "Restoration"   },
}

----------------------------------------------------------------------
-- Count points spent per talent tab by summing individual talent ranks.
-- Works for both self (isInspect=false) and inspect (isInspect=true).
----------------------------------------------------------------------
local function CountTabPoints(tabIndex, isInspect)
    local total = 0
    local numTalents = GuildOS.Compat.GetNumTalents(tabIndex, isInspect)
    if not numTalents then return 0 end
    for t = 1, numTalents do
        local _, _, _, _, currentRank = GuildOS.Compat.GetTalentInfo(tabIndex, t, isInspect)
        total = total + (tonumber(currentRank) or 0)
    end
    return total
end

----------------------------------------------------------------------
-- Collect full talent data for one talent tab.
-- Returns an array of {name, icon, tier, column, currentRank, maxRank}.
----------------------------------------------------------------------
local function CollectTabTalents(tabIndex, isInspect)
    local talents    = {}
    local numTalents = GuildOS.Compat.GetNumTalents(tabIndex, isInspect)
    if not numTalents then return talents end
    for t = 1, numTalents do
        local tName, tIcon, tier, col, curRank, maxRank =
            GuildOS.Compat.GetTalentInfo(tabIndex, t, isInspect)
        talents[t] = {
            name        = tName   or "",
            icon        = tIcon   or "",
            tier        = tonumber(tier)    or 0,
            column      = tonumber(col)     or 0,
            currentRank = tonumber(curRank) or 0,
            maxRank     = tonumber(maxRank) or 0,
        }
    end
    return talents
end

-- A classic reading with no point spent (issue #651): a points table that sums to 0. It names no
-- tree — BuildSpecRecord would call it the first one, Elemental for a shaman — so it is never kept,
-- sent or seated by. False for a retail record (it has a specID) and for one with no points table.
function SpecChecker.IsEmptyReading(spec)
    if type(spec) ~= "table" or spec.specID or type(spec.points) ~= "table" then return false end
    for _, pts in pairs(spec.points) do
        if (tonumber(pts) or 0) > 0 then return false end
    end
    return true
end

-- Keep the local player's spec on their own member row.
local function KeepOwnSpec(spec)
    local key = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName(), GetRealmName())
    if GuildOS.db and GuildOS.db.members then
        if not GuildOS.db.members[key] then
            GuildOS.db.members[key] = {}
        end
        GuildOS.db.members[key].spec = spec
    end
    return spec
end

----------------------------------------------------------------------
-- WoW: Forever lays a class's three classic trees side by side in one trait tree, left
-- to right in the classic tab order (issue #41). Read from the 1.60.1.70009 tables: the
-- columns inside one tree are 600 apart and the trees are more than 2200 apart, so a gap
-- over 1200 starts a new tree. The three biggest groups are the trees; a stray node —
-- the Hunter tree carries a stale Lightning Reflexes far off to the right — counts for
-- the nearest one. Takes { {x =, points =}, ... } and returns the points per tree, or nil
-- when the layout is not three trees.
----------------------------------------------------------------------
local TREE_GAP = 1200

function SpecChecker.ColumnPoints(nodes)
    local sorted = {}
    for i, n in ipairs(nodes) do sorted[i] = n end
    table.sort(sorted, function(a, b) return a.x < b.x end)

    local groups = {}
    for _, n in ipairs(sorted) do
        local g = groups[#groups]
        if not g or n.x - g.hi > TREE_GAP then
            g = { lo = n.x, hi = n.x, count = 0, points = 0 }
            groups[#groups + 1] = g
        end
        g.hi, g.count, g.points = n.x, g.count + 1, g.points + n.points
    end
    if #groups < 3 then return nil end

    local bySize = {}
    for i, g in ipairs(groups) do bySize[i] = g end
    table.sort(bySize, function(a, b) return a.count > b.count end)
    for i = 1, 3 do bySize[i].tree = true end

    local trees = {}
    for _, g in ipairs(groups) do
        if g.tree then trees[#trees + 1] = g end
    end
    for _, g in ipairs(groups) do
        if not g.tree then
            local nearest, best
            for _, t in ipairs(trees) do
                local d = math.max(t.lo - g.hi, g.lo - t.hi)
                if not best or d < best then nearest, best = t, d end
            end
            nearest.points = nearest.points + g.points
        end
    end
    return { trees[1].points, trees[2].points, trees[3].points }
end

-- The local player's spec on WoW: Forever, from the trait tree. Nil and why while there
-- is nothing to read yet — the talents not loaded, or no point spent — rather than a tree
-- nobody picked; the periodic collect reads it once there is one.
function SpecChecker:CollectOwnTraitSpec()
    local nodes, why = GuildOS.Compat.TraitTreeNodes()
    if not nodes then return nil, why end
    local points = SpecChecker.ColumnPoints(nodes)
    if not points then return nil, "no-trees" end
    if points[1] + points[2] + points[3] == 0 then return nil, "no-points" end

    local _, classToken = UnitClass("player")
    local specNames = CLASS_SPEC_NAMES[classToken] or {}
    local names = {}
    for i = 1, 3 do names[i] = specNames[i] or ("Tree " .. i) end
    return KeepOwnSpec(self:BuildSpecRecord(points, names))
end

local function isForever()
    return not (GuildOS.Client.isRetail or GuildOS.Client.isAnniversary)
end

-- The points per tree of a unit just inspected on WoW: Forever, or nil when the client does not say
-- (issue #756). Read on INSPECT_READY; stores nothing.
function SpecChecker:InspectedTreePoints()
    local configID = isForever() and GuildOS.Compat.InspectTraitConfigID()
    if not configID then return nil end
    local ok, nodes = pcall(GuildOS.Compat.TraitTreeNodes, configID)
    local points = ok and nodes and SpecChecker.ColumnPoints(nodes)
    if not points or points[1] + points[2] + points[3] == 0 then return nil end
    return points
end

-- Whether the group scan is waiting on an inspect: nothing else should ask for one meanwhile.
function SpecChecker:Inspecting() return inspectPending ~= nil or #inspectQueue > 0 end

-- A spec on retail (ADR-0026): one per character, named by the client with its role. No tree
-- points: there are no classic trees to draw. Nil and why while there is none to read yet.
function SpecChecker:RetailSpec(unit)
    local id, name, role = GuildOS.Compat.SpecOf(unit)
    if not id then return nil, "no-spec" end
    return { tree = name or L["Unknown"], specID = id, role = role, scannedAt = GetServerTime() }
end

-- The talents of a WoW: Forever character, as { {definitionID, rank}, ... } (issue #399), so the
-- companion and the site can show the whole character. Only Forever: its tree is the trait tree,
-- read by talent id. Nil and why everywhere else ("no-api") and while there is nothing to read.
function SpecChecker:CollectOwnTalents()
    if not isForever() then return nil, "no-api" end
    return GuildOS.Compat.TraitTalents()
end

-- Talents read by an inspect, kept on the member's record unless their own Guild OS sent its
-- reading at least as new (the same rule as the item level below). Forever only, and only when the
-- client lets the trait API read the inspected tree.
function SpecChecker:InspectedTalents()
    if not isForever() then return nil end
    local configID = GuildOS.Compat.InspectTraitConfigID()
    if not configID then return nil end
    return (GuildOS.Compat.TraitTalents(configID))
end

function SpecChecker:KeepInspectedTalents(rec, talents)
    if (tonumber(rec.lastUpdate) or 0) >= time() then return end
    rec.talents = talents
end

----------------------------------------------------------------------
-- Collect the local player's own spec from their talent tabs.
-- Stores result in Guild OS.db.members[key].spec and returns it.
----------------------------------------------------------------------
function SpecChecker:CollectOwnSpec()
    if GuildOS.Client.isRetail then
        local spec, why = self:RetailSpec("player")
        if not spec then return nil, why end
        return KeepOwnSpec(spec)
    end
    local numTabs, why = GuildOS.Compat.GetNumTalentTabs()
    if why == "no-api" then return self:CollectOwnTraitSpec() end
    if why then return nil, why end
    if not numTabs or numTabs == 0 then return nil end

    local _, classToken = UnitClass("player")
    local specNames = CLASS_SPEC_NAMES[classToken] or {}

    local points = {}
    local names  = {}
    for i = 1, numTabs do
        points[i] = CountTabPoints(i, false)
        names[i]  = specNames[i] or ("Tree " .. i)
    end

    local spec = self:BuildSpecRecord(points, names)
    if SpecChecker.IsEmptyReading(spec) then
        -- Empty tabs (issue #651): where the client also has a trait tree, the talents are there;
        -- elsewhere no point is spent yet, which is no spec rather than the first tree.
        local traitSpec, why2 = self:CollectOwnTraitSpec()
        if traitSpec or why2 ~= "no-api" then return traitSpec, why2 end
        return nil, "no-points"
    end
    local talentsPerTab = {}
    for i = 1, numTabs do
        talentsPerTab[i] = CollectTabTalents(i, false)
    end
    spec.talents = talentsPerTab
    return KeepOwnSpec(spec)
end

----------------------------------------------------------------------
-- Build a normalised spec record from parallel arrays.
--   points = { 41, 5, 15 }
--   names  = { "Holy", "Protection", "Retribution" }
----------------------------------------------------------------------
function SpecChecker:BuildSpecRecord(points, names)
    local maxPts  = -1
    local specIdx = 1
    for i, pts in ipairs(points) do
        if pts > maxPts then
            maxPts  = pts
            specIdx = i
        end
    end

    return {
        tree      = names[specIdx] or "Unknown",
        treeIndex = specIdx,
        points    = points,
        names     = names,
        scannedAt = GetServerTime(),
    }
end

-- A spec record's name as the reader says it: on retail by its id, in this client's language, since
-- the stored name is the sender's (issue #177); the stored tree name everywhere else.
function SpecChecker:SpecName(spec)
    if type(spec) ~= "table" or SpecChecker.IsEmptyReading(spec) then return nil end   -- no point: no tree (#651)
    return spec.specID and GuildOS.Compat.SpecName(spec.specID) or spec.tree
end

----------------------------------------------------------------------
-- Returns a display string such as "41/5/15  (Protection)"
-- Returns nil if no spec data is available for that key.
----------------------------------------------------------------------
function SpecChecker:GetSpecLabel(memberKey)
    if not GuildOS.db or not GuildOS.db.members then return nil end
    local data = GuildOS.db.members[memberKey]
    if not data or not data.spec then return nil end

    local s   = data.spec
    if SpecChecker.IsEmptyReading(s) then return nil end   -- no point spent names no tree (issue #651)
    if s.specID then return self:SpecName(s) end   -- retail: the spec's name, no trees to count
    local pts = s.points or {}
    local dist = table.concat(pts, "/")
    return dist .. "  (" .. (s.tree or "?") .. ")"
end

----------------------------------------------------------------------
-- Queue a spec scan for all reachable members of the current group.
-- Works for both party (5-man) and raid groups.
----------------------------------------------------------------------
function SpecChecker:ScanGroup()
    if not IsInGroup() and not IsInRaid() then
        GuildOS:Print(L["|cffFF4444You must be in a group or raid to scan specs.|r"])
        return
    end

    inspectQueue   = {}
    inspectPending = nil

    local numMembers = GetNumGroupMembers()
    local isRaid = IsInRaid()
    for i = 1, numMembers do
        local unit = isRaid and ("raid" .. i) or ("party" .. i)
        if UnitExists(unit) and UnitIsConnected(unit) then
            local name, realm = GuildOS.Compat.UnitWholeName(unit)
            if name then
                realm = (realm and realm ~= "") and realm or GetRealmName()
                local key = GuildOS:GetPlayerKey(name, realm)
                table.insert(inspectQueue, { unit = unit, key = key, name = name })
            end
        end
    end

    if #inspectQueue == 0 then
        GuildOS:Print(L["No group members available to inspect."])
        return
    end
    GuildOS:Print(string.format(L["Scanning specs for %d player(s)…"], #inspectQueue))
    self:ProcessNextInspect()
end

----------------------------------------------------------------------
-- Internal: pop next entry from queue and fire NotifyInspect.
----------------------------------------------------------------------
function SpecChecker:ProcessNextInspect()
    if #inspectQueue == 0 then
        inspectPending = nil
        GuildOS:Print(L["|cff00FF00Spec scan complete.|r"])
        return
    end

    local entry = table.remove(inspectQueue, 1)
    if UnitExists(entry.unit) and CanInspect(entry.unit) then
        inspectPending = entry
        NotifyInspect(entry.unit)
        C_Timer.After(INSPECT_TIMEOUT, function() SpecChecker:OnInspectTimeout(entry) end)
    else
        -- Unit out of range or offline — skip and continue
        C_Timer.After(0.1, function() SpecChecker:ProcessNextInspect() end)
    end
end

-- An inspect that never answered (audit R12): give up on it and go on with the queue. A late answer
-- finds another inspect pending, or none, and is not stored as this one's.
function SpecChecker:OnInspectTimeout(entry)
    if inspectPending ~= entry then return end
    inspectPending = nil
    self:ProcessNextInspect()
end

-- The saved record an inspect may write to: a guild member's only (audit R2). Inspecting a pug in
-- the group must not file them as a member, or a pug raid could count for attendance.
function SpecChecker:InspectedMemberRecord(entry)
    local members = GuildOS.db.members
    if not (entry and entry.key and GuildOS:IsGuildmate(entry.key)) then return nil end
    members[entry.key] = members[entry.key] or { name = entry.name }
    return members[entry.key]
end

-- An inspected average item level kept on the member's record (retail, issue #184), unless their
-- own Guild OS sent one at least as new: a broadcast is stamped `lastUpdate` when collected, and
-- this reading is now. `lastUpdate` is left alone, so their next broadcast still lands.
function SpecChecker:KeepInspectedItemLevel(rec, ilvl)
    if (tonumber(rec.lastUpdate) or 0) >= time() then return end
    rec.avgIlvl = ilvl
end

----------------------------------------------------------------------
-- Called when INSPECT_READY fires. Reads talent tabs for the
-- currently pending inspect and stores the result.
----------------------------------------------------------------------
function SpecChecker:OnInspectReady(guid)
    if not inspectPending then return end
    -- INSPECT_READY also fires for an inspect somebody else asked for (the inspect window, another
    -- addon). Its data is not the pending member's: store nothing and move on, so the queue never stalls.
    local pendingGuid = guid and inspectPending.unit and UnitGUID and UnitGUID(inspectPending.unit)
    if pendingGuid and guid ~= pendingGuid then
        inspectPending = nil
        C_Timer.After(INSPECT_DELAY, function() SpecChecker:ProcessNextInspect() end)
        return
    end

    if GuildOS.Client.isRetail then
        local spec = self:RetailSpec(inspectPending.unit)
        local ilvl = GuildOS.Compat.InspectItemLevel(inspectPending.unit)
        local rec = (spec or ilvl) and self:InspectedMemberRecord(inspectPending)
        if rec then
            if spec then rec.spec = spec end
            if ilvl then self:KeepInspectedItemLevel(rec, ilvl) end
        end
        inspectPending = nil
        C_Timer.After(INSPECT_DELAY, function() SpecChecker:ProcessNextInspect() end)
        return
    end

    local member = self:InspectedMemberRecord(inspectPending)
    local talents = member and self:InspectedTalents()
    if talents then
        self:KeepInspectedTalents(member, talents)
    end

    local numTabs = member and GuildOS.Compat.GetNumTalentTabs(true)   -- true = isInspect
    if not numTabs or numTabs == 0 then
        inspectPending = nil
        C_Timer.After(INSPECT_DELAY, function() SpecChecker:ProcessNextInspect() end)
        return
    end

    local _, classToken = UnitClass(inspectPending.unit)
    local specNames = CLASS_SPEC_NAMES[classToken or ""] or {}

    local points = {}
    local names  = {}
    for i = 1, numTabs do
        points[i] = CountTabPoints(i, true)
        names[i]  = specNames[i] or ("Tree " .. i)
    end

    local spec = self:BuildSpecRecord(points, names)
    -- An inspect that read no point (issue #651) says nothing: the member keeps what they had.
    if not SpecChecker.IsEmptyReading(spec) then
        local talentsPerTab = {}
        for i = 1, numTabs do
            talentsPerTab[i] = CollectTabTalents(i, true)
        end
        spec.talents = talentsPerTab
        member.spec = spec
    end

    inspectPending = nil

    -- Wait before next inspect to respect server throttle
    C_Timer.After(INSPECT_DELAY, function() SpecChecker:ProcessNextInspect() end)
end

----------------------------------------------------------------------
-- Module initialisation: register for INSPECT_READY and collect
-- the local player's own spec after talents have loaded.
----------------------------------------------------------------------
-- My spec changed (retail, issue #184): the guild hears it now, not on the next five-minute tick.
-- A burst of swaps sends once. The event also fires for party members; only mine counts.
function SpecChecker:OnSpecChanged(unit)
    if unit ~= "player" or specChangePending then return end
    specChangePending = true
    GuildOS.Compat.After(SPEC_SETTLE, function()
        specChangePending = false
        if GuildOS.CommSystem then GuildOS.CommSystem:BroadcastMyData(true) end   -- collects first
    end)
end

function SpecChecker:Initialize()
    local frame = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(frame, "INSPECT_READY")
    if GuildOS.Client.isRetail then GuildOS.Compat.RegisterEvent(frame, "PLAYER_SPECIALIZATION_CHANGED") end
    frame:SetScript("OnEvent", function(_, event, unit)
        if event == "INSPECT_READY" then
            SpecChecker:OnInspectReady(unit)   -- INSPECT_READY's argument is the inspected GUID
        elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
            SpecChecker:OnSpecChanged(unit)
        end
    end)

    -- Talents aren't always available immediately on login
    C_Timer.After(3, function()
        SpecChecker:CollectOwnSpec()
    end)
end
