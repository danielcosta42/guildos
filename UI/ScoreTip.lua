----------------------------------------------------------------------
-- Guild OS - The GuildOS Score on a player's tooltip (issue #756, specs/gear-score)
-- A guildmate who runs GuildOS: from what their own client sent, the same as the member list. Anybody
-- else at the level cap: from an inspect, asked only while the mouse stays on them, out of combat and
-- with nobody else's inspect running, at most one every INSPECT_EVERY seconds. What an inspect said is
-- kept for the session in memory (KEEP seconds) and never saved or sent.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local GS = GuildOS.GearScore
if not GS then return end   -- WoW: Forever only

local ScoreTip = {}
GuildOS.ScoreTip = ScoreTip
local L = GuildOS.L
local C = GuildOS.Colors
local Compat = GuildOS.Compat

ScoreTip.HOVER = 0.3          -- seconds the mouse has to stay before anybody is inspected
ScoreTip.INSPECT_EVERY = 1.5  -- seconds between two inspects: the server drops faster ones
ScoreTip.KEEP = 600           -- seconds an inspect's answer is good for
ScoreTip.MOST = 200           -- answers kept at once

local seen, seenCount = {}, 0   -- [guid] = { at, said (a score, or false) }
local asked, askedUnit, askedAt = nil, nil, -1000

-- A stat of the score, as the game names it.
ScoreTip.STATS = {
    str = L["Strength"], agi = L["Agility"], sta = L["Stamina"], int = L["Intellect"], spirit = L["Spirit"],
    ap = L["Attack Power"], rangedAp = L["Ranged Attack Power"], hit = L["Hit"], crit = L["Critical Strike"],
    haste = L["Haste"], expertise = L["Expertise"], armorPen = L["Armor Penetration"],
    spellDamage = L["Spell Damage"], healing = L["Healing"], shadowDamage = L["Shadow Damage"],
    fireDamage = L["Fire Damage"], frostDamage = L["Frost Damage"], arcaneDamage = L["Arcane Damage"],
    natureDamage = L["Nature Damage"], holyDamage = L["Holy Damage"], spellPen = L["Spell Penetration"],
    mp5 = L["Mana per 5 sec"], defense = L["Defense"], dodge = L["Dodge"], parry = L["Parry"], block = L["Block rating"],
    blockValue = L["Block Value"], armor = L["Armor"], mainHandDps = L["Weapon DPS"], offHandDps = L["Off-hand DPS"],
    rangedDps = L["Ranged DPS"],
}

function ScoreTip:On() return GuildOS:GetSetting("scoreTooltip") ~= false end

-- "GuildOS Score   742" and "88% of the right stats for Fury".
function ScoreTip.Lines(tip, said)
    tip:AddDoubleLine(L["GuildOS Score"], tostring(said.score), C.gold.r, C.gold.g, C.gold.b, 1, 1, 1)
    tip:AddLine(string.format(L["%d%% of the right stats for %s"], said.fit, said.spec), C.silver.r, C.silver.g, C.silver.b)
end

-- "+24", "-12", "0" and its colour; nil for no number.
function ScoreTip.GainShort(g)
    if not (g and g.gain) then return nil end
    return g.gain > 0 and "+" .. g.gain or tostring(g.gain), g.gain > 0 and C.ok or g.gain < 0 and C.danger or C.labelDim
end

-- What an item does to a score, in words: the line, its colour, and what the number leaves out (or nil).
-- Nil when there is nothing to say: not for their class, worn already, or not known.
local WHY = {
    hands = L["depends on what goes in your other hand"],
    random = L["its random stats cannot be measured"],
}
-- `all`: say those three as well, where the item is asked about (the roll window).
local ASKED = { class = L["not for your class"], worn = L["you already wear it"], unknown = L["this item is not measured yet"] }
function ScoreTip.GainLine(g, all)
    if not g then return nil end
    if not g.gain then return WHY[g.why] or (all and ASKED[g.why]) or nil, C.labelDim end
    local short, ink = ScoreTip.GainShort(g)
    local text = g.gain == 0 and L["no change"] or string.format("%s (%s)", short, string.format(L["%d to %d"], g.from, g.to))
    return text, ink, g.effect and L["An effect is not counted, only the stats."] or nil
end

-- On an item's tooltip: what it would do to my score.
function ScoreTip:OnItem(tip)
    if GuildOS:GetSetting("scoreItemTooltip") == false then return end
    local _, link = Compat.TooltipItem(tip)
    if not link or Compat.IsSecret(link) then return end
    local text, ink, note = ScoreTip.GainLine(GS:MyGain(link))
    if not text then return end
    tip:AddDoubleLine(L["GuildOS Score"], text, C.gold.r, C.gold.g, C.gold.b, ink.r, ink.g, ink.b)
    if note then tip:AddLine(note, C.silver.r, C.silver.g, C.silver.b) end
    tip:Show()
end

local function guidOf(unit)
    local guid = UnitGUID and UnitGUID(unit)
    if Compat.IsSecret(guid) then return nil end
    return guid
end

-- A guildmate's score from their own row, and whether they are one of ours with equipment to read.
local function fromGuild(unit, class, level)
    local name, realm = Compat.UnitWholeName(unit)
    local key = name and GuildOS:GetPlayerKey(name, realm)
    local row = key and GuildOS.db and GuildOS.db.members and GuildOS.db.members[key]
    if not row or not GuildOS:MemberGear(row) or not GuildOS:IsGuildmate(key) then return nil, false end
    local said = GS:Of(row, class, level)
    return said, said ~= nil
end

local function canAsk(unit)
    if InCombatLockdown() or not (CanInspect and NotifyInspect) then return false end
    if InspectFrame and InspectFrame:IsShown() then return false end   -- the player's own inspect window
    if GuildOS.SpecChecker and GuildOS.SpecChecker:Inspecting() then return false end
    local can = CanInspect(unit)
    return not Compat.IsSecret(can) and can and true or false
end

-- Inspect who is under the mouse, once it has stayed on them.
function ScoreTip:Ask(guid)
    if self.waiting == guid then return end
    self.waiting = guid
    Compat.After(ScoreTip.HOVER, function()
        if self.waiting ~= guid then return end
        self.waiting = nil
        if guidOf("mouseover") ~= guid or GetTime() - askedAt < ScoreTip.INSPECT_EVERY or not canAsk("mouseover") then return end
        asked, askedUnit, askedAt = guid, "mouseover", GetTime()
        NotifyInspect("mouseover")
    end)
end

-- The score of a unit in sight, and whether it is known yet: by their guild row, or by an inspect not older
-- than KEEP seconds. Known with no score: there is none to give.
function ScoreTip:OfUnit(unit)
    local player, level = UnitIsPlayer(unit), UnitLevel(unit)
    if Compat.IsSecret(player, level) or not player then return nil, false end
    if level ~= GuildOS.Client.maxLevel then return nil, true end
    local _, _, class = Compat.UnitWholeName(unit)
    if not class then return nil, false end
    local said, ours = fromGuild(unit, class, level)
    if ours then return said, true end
    local guid = guidOf(unit)
    local e = guid and seen[guid]
    if e and GetTime() - e.at < ScoreTip.KEEP then return e.said or nil, true end
    return nil, false
end

-- Inspect the group one at a time, INSPECT_EVERY seconds apart, while `open()` says somebody is looking:
-- `units` gives who is there now, `changed` runs after each answer. Whoever is out of range or whose client
-- says nothing is tried ROUNDS times and left. A new call takes the place of the one running.
ScoreTip.ROUNDS = 3
local survey
-- Whether the round still means to ask about `unit`: "not known yet", where false is "nobody will say".
function ScoreTip:Waiting(unit)
    local guid = survey and guidOf(unit)
    return guid ~= nil and guid and (survey.tries[guid] or 0) < ScoreTip.ROUNDS and not select(2, self:OfUnit(unit)) or false
end
function ScoreTip:Survey(units, open, changed)
    local job = { tries = {}, changed = changed }
    survey = job
    local function step()
        if survey ~= job then return end
        if not open() then survey = nil; return end
        local waiting
        for _, unit in ipairs(units()) do
            local guid = guidOf(unit)
            local n = guid and job.tries[guid] or 0
            if guid and n < ScoreTip.ROUNDS and not select(2, self:OfUnit(unit)) then
                waiting = true
                if not InCombatLockdown() and GetTime() - askedAt >= ScoreTip.INSPECT_EVERY then
                    if canAsk(unit) then
                        job.tries[guid] = n + 1
                        asked, askedUnit, askedAt = guid, unit, GetTime()
                        NotifyInspect(unit)
                        break
                    elseif not (GuildOS.SpecChecker and GuildOS.SpecChecker:Inspecting()) then
                        job.tries[guid] = n + 0.1   -- out of range: asked for later, not for ever
                    end
                end
            end
        end
        if not waiting then survey = nil; changed(); return end
        Compat.After(ScoreTip.INSPECT_EVERY + 0.1, step)
    end
    step()
end

-- What an inspected unit wears and plays, as a member's row, for the rule. Nil when the client did not
-- give the talents or any equipment.
function ScoreTip.InspectedRow(unit)
    local SC, DC = GuildOS.SpecChecker, GuildOS.DataCollector
    local points = SC and SC:InspectedTreePoints()
    if not points then return nil end
    local gear, any = {}, false
    for _, slot in ipairs(GuildOS.SlotIDs) do
        local link = GetInventoryItemLink(unit, slot.id)
        if link and not Compat.IsSecret(link) then
            local id = tonumber(link:match("item:(%d+)"))
            if id then
                gear[slot.id] = { id = id, enchantId = (DC:ParseItemLink(link)) }   -- its level is the item base's
                any = true
            end
        end
    end
    if not any then return nil end
    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
    if Compat.IsSecret(role) then role = nil end
    return { gear = gear, spec = { points = points }, prefRoles = role == "TANK" and { "TANK" } or nil }
end

function ScoreTip:OnInspectReady(guid)
    if not asked or Compat.IsSecret(guid) or guid ~= asked then return end
    local unit = askedUnit
    asked, askedUnit = nil, nil
    if guidOf(unit) ~= guid then return end   -- they left: asked again the next time
    local _, _, class = Compat.UnitWholeName(unit)
    local row = class and ScoreTip.InspectedRow(unit)
    if not row then return end
    local said = GS:Of(row, class, GuildOS.Client.maxLevel)   -- nobody below it is asked (OnUnit)
    if seenCount >= ScoreTip.MOST then seen, seenCount = {}, 0 end
    if not seen[guid] then seenCount = seenCount + 1 end
    seen[guid] = { at = GetTime(), said = said or false }
    if survey then survey.changed() end
    -- Their tooltip is still up: the lines go at its end.
    if said and self:On() and GameTooltip:IsShown() then
        local _, over = Compat.TooltipUnit(GameTooltip)
        if over and not Compat.IsSecret(over) and guidOf(over) == guid then
            ScoreTip.Lines(GameTooltip, said)
            GameTooltip:Show()
        end
    end
end

function ScoreTip:OnUnit(tip)
    if not self:On() then return end
    local _, unit = Compat.TooltipUnit(tip)
    if not unit or Compat.IsSecret(unit) then return end
    local player, level = UnitIsPlayer(unit), UnitLevel(unit)
    if Compat.IsSecret(player, level) or not player or level ~= GuildOS.Client.maxLevel then return end
    local _, _, class = Compat.UnitWholeName(unit)
    if not class then return end
    local said, known = self:OfUnit(unit)
    if not known then
        local guid = guidOf(unit)
        if guid then self:Ask(guid) end
    end
    if said then
        ScoreTip.Lines(tip, said)
        tip:Show()
    end
end

-- /gos score [name]: the number and the three stats that would add the most, in chat. `name`: any case.
function ScoreTip:Tell(name)
    local key, class, level = GS:MyKey(), nil, nil
    if name and name ~= "" then
        key = nil
        for k in pairs(GuildOS.db and GuildOS.db.members or {}) do
            if strlower(k) == strlower(name) or strlower(GuildOS:ShortName(k) or k) == strlower(name) then key = k; break end
        end
        if not key then return GuildOS:Print(string.format(L["Nobody called %s has sent their gear."], name)) end
    else
        level = UnitLevel("player")
    end
    local who = GuildOS:ShortName(key) or key
    local said = GS:OfKey(key, class, level)
    if not said then
        return GuildOS:Print(who .. ": " .. L["No score: the gear or the talents were not read yet, too few pieces can be measured, or the character is not at the level cap."])
    end
    GuildOS:Print(string.format("%s: %s %d. ", who, L["GuildOS Score"], said.score) .. string.format(L["%d%% of the right stats for %s"], said.fit, said.spec))
    local gaps = {}
    for _, l in ipairs(said.lines) do
        if l.perfect > l.have then gaps[#gaps + 1] = { l = l, by = l.weight * (1 - l.have / l.perfect), at = #gaps } end
    end
    table.sort(gaps, function(a, b) if a.by ~= b.by then return a.by > b.by end return a.at < b.at end)
    local parts = {}
    for i = 1, math.min(3, #gaps) do
        local l = gaps[i].l
        parts[i] = string.format("%s %d/%d", ScoreTip.STATS[l.stat] or l.stat, l.have, l.perfect)
    end
    if #parts > 0 then GuildOS:Print(string.format(L["What would add the most: %s"], table.concat(parts, ", "))) end
end

function ScoreTip:Initialize()
    Compat.HookTooltip(GameTooltip, "OnTooltipSetUnit", function(tip) ScoreTip:OnUnit(tip) end)
    local onItem = function(tip) ScoreTip:OnItem(tip) end
    Compat.HookTooltip(GameTooltip, "OnTooltipSetItem", onItem)
    Compat.HookTooltip(ItemRefTooltip, "OnTooltipSetItem", onItem)
    local frame = CreateFrame("Frame")
    Compat.RegisterEvent(frame, "INSPECT_READY")
    frame:SetScript("OnEvent", function(_, _, guid) ScoreTip:OnInspectReady(guid) end)
end
