----------------------------------------------------------------------
-- Guild OS - Data Collector
-- Collects gear, professions, and stats from the local player
-- and stores data received from other guild members
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local C_Timer = GuildOS.Timer or C_Timer   -- timed by /gos debug spikes (Core/Core.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local DataCollector = {}
GuildOS.DataCollector = DataCollector

function DataCollector:Initialize()
    GuildOS:RekeyMembersToThisRealm()   -- Forever: one key per member (issue #95)
    -- and in every table synced from another client (#97); bad stored data must not stop start-up
    GuildOS:SafeCall(GuildOS.LocalizeStoredMemberTables, GuildOS)
    -- Every member row's gear kept compact (db.schema.gear, memoria.md); idempotent, so also what an older
    -- version wrote since the last load.
    GuildOS:SafeCall(GuildOS.Gear.MigrateDB, GuildOS.db)
    -- Register inventory change events
    local frame = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(frame, "PLAYER_EQUIPMENT_CHANGED")
    -- A transmog changes what the character shows without changing what it wears (issue #201).
    -- Midnight's transmog frame saves a slot of the outfit on display with the last one.
    GuildOS.Compat.RegisterEvent(frame, "TRANSMOGRIFY_SUCCESS")
    GuildOS.Compat.RegisterEvent(frame, "TRANSMOG_DISPLAYED_OUTFIT_CHANGED")
    GuildOS.Compat.RegisterEvent(frame, "VIEWED_TRANSMOG_OUTFIT_SLOT_SAVE_SUCCESS")
    GuildOS.Compat.RegisterEvent(frame, "SKILL_LINES_CHANGED")
    GuildOS.Compat.RegisterEvent(frame, "CHAT_MSG_SKILL")
    -- Cache/talent readiness events: on a cold first login the item cache and
    -- talents may not be loaded when we first collect, producing a snapshot with
    -- avgIlvl=0 / no spec. These let us correct and re-broadcast the moment the
    -- data becomes available, instead of leaving peers with a partial snapshot
    -- until the next 5-minute tick. (Compat.RegisterEvent: not every client has them.)
    GuildOS.Compat.RegisterEvent(frame, "GET_ITEM_INFO_RECEIVED")
    GuildOS.Compat.RegisterEvent(frame, "PLAYER_TALENT_UPDATE")
    GuildOS.Compat.RegisterEvent(frame, "CHARACTER_POINTS_CHANGED")
    frame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_EQUIPMENT_CHANGED" or event == "TRANSMOGRIFY_SUCCESS"
            or event == "TRANSMOG_DISPLAYED_OUTFIT_CHANGED" or event == "VIEWED_TRANSMOG_OUTFIT_SLOT_SAVE_SUCCESS" then
            -- A swap fires once per slot: one collection and one broadcast for the burst (audit D10).
            DataCollector:Soon("gear", function()
                DataCollector:CollectMyData()
                -- Broadcast updated gear to guild after a short delay
                C_Timer.After(2, function()
                    if GuildOS.CommSystem then
                        GuildOS.CommSystem:BroadcastMyData()
                    end
                end)
            end)
        elseif event == "SKILL_LINES_CHANGED" or event == "CHAT_MSG_SKILL" then
            DataCollector:Soon("skills", function() DataCollector:CollectProfessions() end)
        elseif event == "GET_ITEM_INFO_RECEIVED" or event == "PLAYER_TALENT_UPDATE"
            or event == "CHARACTER_POINTS_CHANGED" then
            -- Only react while a prior snapshot was known-incomplete (these events,
            -- GET_ITEM_INFO_RECEIVED especially, fire very frequently). Debounce so
            -- a burst of cache-fills collapses into a single refresh, and cap the
            -- attempts so an item that never resolves can't cause endless churn
            -- (the 300s ticker remains a fallback).
            if not DataCollector._snapshotIncomplete then return end
            if DataCollector._refreshPending then return end
            if (DataCollector._refreshAttempts or 0) >= 8 then return end
            DataCollector._refreshPending = true
            DataCollector._refreshAttempts = (DataCollector._refreshAttempts or 0) + 1
            C_Timer.After(1, function()
                DataCollector._refreshPending = false
                DataCollector:CollectMyData()
                -- If the snapshot is now complete, push the corrected data
                -- (force past the throttle so it isn't swallowed).
                if not DataCollector._snapshotIncomplete and GuildOS.CommSystem then
                    GuildOS.CommSystem:BroadcastMyData(true)
                end
            end)
        end
    end)
end

-- Run `fn` once, COALESCE seconds after the last of a burst of calls under `name` (audit D10).
DataCollector.COALESCE = 1   -- seconds a burst of equipment or skill events is gathered into one collection
DataCollector._soon = {}
function DataCollector:Soon(name, fn)
    local pending = self._soon[name]
    self._soon[name] = { fn = fn, at = GetTime() + self.COALESCE }
    if pending then return end
    local function fire()
        local p = self._soon[name]
        if not p then return end
        local wait = p.at - GetTime()
        if wait > 0 then return C_Timer.After(wait, fire) end
        self._soon[name] = nil
        p.fn()
    end
    C_Timer.After(self.COALESCE, fire)
end

-- Whether my data was collected within FRESH seconds: the login's broadcast follows the login's collection
-- instead of collecting again (audit D9).
DataCollector.FRESH = 10
function DataCollector:Fresh()
    return self.collectedAt ~= nil and GetTime() - self.collectedAt < self.FRESH
end

----------------------------------------------------------------------
-- Collect all local player data
----------------------------------------------------------------------
function DataCollector:CollectMyData()
    self.collectedAt = GetTime and GetTime() or nil   -- the harnesses' clients may have no clock
    local name = GuildOS.Compat.PlayerName()
    local realm = GetRealmName()
    local key = GuildOS:GetPlayerKey(name, realm)

    local _, class = UnitClass("player")
    local level = UnitLevel("player")
    local race = UnitRace("player") or ""
    -- The SECOND return, which is the English token: "Orc", "BloodElf". The first one
    -- is localized, so a client in Portuguese has been publishing "Orco" all along --
    -- readable by a person, meaningless to anything that has to draw the character.
    -- `race` is left exactly as it was: it is a field the site already stores, and
    -- changing what an existing field means is how working things break.
    local raceToken = select(2, UnitRace("player")) or ""
    -- 1 unknown, 2 male, 3 female. Never collected before, and a model cannot be
    -- dressed without it.
    local sex = UnitSex("player") or 1

    local data = GuildOS.db.members[key] or {}
    data.name = name
    data.realm = realm
    data.class = class
    data.level = level
    data.race = race
    data.raceToken = raceToken
    data.sex = sex
    data.lastUpdate = time()
    data.addonVersion = GuildOS.VERSION   -- the own row reads it too, as the roster's version column does

    -- Collect gear: kept compact (row.gc, one string per slot; GuildOS:MemberGear reads it, memoria.md)
    local gear, gearIncomplete = self:CollectGear()
    data.gc = GuildOS.Gear.PackSet(gear)
    data.gear = nil
    data.avgIlvl = GuildOS.Compat.AverageItemLevel() or self:CalculateAvgIlvl(gear)

    -- Collect professions
    data.professions = self:CollectProfessions()
    local absent = {}
    if data.professions == nil then absent.professions = true end   -- no skill-line API

    -- Collect basic stats
    data.stats = self:CollectStats()

    -- Retail: my keystone, my Mythic+ rating and my weekly vault (issue #187). What the client cannot
    -- give yet keeps what was read before, never blanked.
    if GuildOS.MythicPlus then
        local mplus, vault = GuildOS.MythicPlus:Collect()
        data.mplus = mplus or data.mplus
        data.vault = vault or data.vault
    end

    -- Collect own spec (requires talents to be loaded)
    local specMissing = false
    if GuildOS.SpecChecker then
        local spec, why = GuildOS.SpecChecker:CollectOwnSpec()
        if spec then
            data.spec = spec
        elseif why == "no-api" then
            data.spec = nil   -- no talent API on this client: absent, and nothing to wait for
            absent.spec = true
        elseif why == "no-points" then
            data.spec = nil      -- read, and no point spent: no tree to keep from before (issue #651)
        elseif why == nil then
            specMissing = true   -- the tabs have not loaded yet: the talent events re-collect
        end
        -- A record kept from before that counted no point (an older reading) names the first tree,
        -- Elemental for a shaman, and is never right (issue #651).
        if GuildOS.SpecChecker.IsEmptyReading(data.spec) then data.spec = nil end
        -- WoW: Forever's reasons (no-config, no-points, no-trees) are waited on by nobody:
        -- the periodic collect reads the tree once there is one, and holding the snapshot
        -- open for them blocked the gear's corrective broadcast below level 10 (issue #41).
    end
    -- WoW: Forever's talents, by talent id (issue #399). What cannot be read yet keeps what was
    -- read before, never blanked; other clients never set it.
    if GuildOS.SpecChecker and GuildOS.SpecChecker.CollectOwnTalents then
        local talents = GuildOS.SpecChecker:CollectOwnTalents()
        if talents then data.talents = talents end
    end
    -- Named in the broadcast, so the other officers drop what they still hold for these fields (issue #10).
    data.absent = next(absent) and absent or nil

    -- Collect resistance gear: the MAX wearable resistance per school from everything
    -- I own (equipped + bags), NOT just what's equipped now — so officers can see who
    -- can field a Nature/Frost/Shadow set (Hydross, Mother Shahraz...) even when it's
    -- sitting in bags. Only my OWN client can see my bags, so each player reports their
    -- own; it rides the normal member-data sync. Not where the game has no resistance gear
    -- (retail: the Resistances module is absent; issue #184).
    data.resistances = GuildOS.Resistances and self:CollectResistances() or nil

    -- Not named on Discord (issue #205): the choice is the guild database's, which every character
    -- of the account in this guild shares, so each one's own row says it — the export reads the row.
    if GuildOS.Journal then data.feedOptOut = GuildOS.Journal:IsOptedOut() end

    -- Self-Found (issue #788): nil, and nothing sent, where the game has no such characters.
    data.selfFound = nil
    if GuildOS.SelfFound then data.selfFound = GuildOS.SelfFound:Mine() end

    GuildOS.db.members[key] = data
    GuildOS.db.myData = data

    -- Flag a partial first-open snapshot (cold item cache / talents not loaded)
    -- so the cache/talent readiness events can re-collect + re-broadcast once
    -- the data resolves, rather than leaving peers with 0-ilvl / spec-less data.
    self._snapshotIncomplete = gearIncomplete or specMissing

    return data
end

----------------------------------------------------------------------
-- Collect resistance gear (max wearable per school, from equipped + bags)
--
-- We report, per school, the best set the player COULD assemble from items they
-- own: for each equip slot take the single highest-resistance item (top two for
-- rings/trinkets) and sum. Each school is computed independently, which is exactly
-- what matters in TBC — resistance is a per-fight, single-school stat (Hydross =
-- Nature/Frost, Mother Shahraz = Shadow), so nobody wears all schools at once.
--
-- Resistances are read by SCANNING THE ITEM TOOLTIP, not GetItemStats: on this
-- (Anniversary) client GetItemStats only returns armor (RESISTANCE0) + primary stats
-- and omits the magic-school resistances entirely (verified — a Fire Resistance item
-- reported only RESISTANCE0_NAME/armor). The tooltip always shows "+N Fire Resistance"
-- lines, and the localized school name comes from the RESISTANCEx_NAME global, so this
-- is locale-independent. Only carried bags (0-4) are scannable off-bank, so a
-- bank-stashed set counts only while the bank is open.
----------------------------------------------------------------------
-- Hidden tooltip used to read item resistance lines.
local resScanTip
local function ResScanTip()
    if not resScanTip then
        resScanTip = CreateFrame("GameTooltip", "GuildOSResScanTip", nil, "GameTooltipTemplate")
        resScanTip:SetOwner(UIParent, "ANCHOR_NONE")
    end
    return resScanTip
end

-- Localized "Fire Resistance"/"Nature Resistance"/... -> our school key (2=Fire,
-- 3=Nature, 4=Frost, 5=Shadow, 6=Arcane in WoW's resistance/school order).
local resNameToSchool
local function ResNameMap()
    if resNameToSchool then
        return resNameToSchool
    end
    resNameToSchool = {}
    local idx = { fire = 2, nature = 3, frost = 4, shadow = 5, arcane = 6 }
    for school, i in pairs(idx) do
        local nm = _G["RESISTANCE" .. i .. "_NAME"]
        if nm and nm ~= "" then
            resNameToSchool[nm] = school
        end
    end
    return resNameToSchool
end

-- Resistance per school for one item, read from its tooltip ("+N Fire Resistance").
-- Returns a { school = value } table, or nil.
local function ItemResistances(link)
    local tip = ResScanTip()
    tip:ClearLines()
    if not pcall(tip.SetHyperlink, tip, link) then
        return nil
    end
    local names = ResNameMap()
    local out
    for i = 2, tip:NumLines() do
        local fs = _G["GuildOSResScanTipTextLeft" .. i]
        local text = fs and fs:GetText()
        if text then
            for nm, school in pairs(names) do
                if text:find(nm, 1, true) then
                    local n = tonumber(text:match("%d+"))
                    if n and n > 0 then
                        out = out or {}
                        out[school] = math.max(out[school] or 0, n)
                    end
                end
            end
        end
    end
    return out
end

-- How many of each equip bucket a character can wear at once.
local RES_BUCKET_CAP = {
    Head = 1, Neck = 1, Shoulder = 1, Back = 1, Chest = 1, Wrist = 1, Hands = 1,
    Waist = 1, Legs = 1, Feet = 1, Finger = 2, Trinket = 2,
    MainHand = 1, OffHand = 1, Ranged = 1,
}
local RES_LOC_TO_BUCKET = {
    INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder",
    INVTYPE_CLOAK = "Back", INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest",
    INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands", INVTYPE_WAIST = "Waist",
    INVTYPE_LEGS = "Legs", INVTYPE_FEET = "Feet", INVTYPE_FINGER = "Finger",
    INVTYPE_TRINKET = "Trinket",
    INVTYPE_WEAPON = "MainHand", INVTYPE_WEAPONMAINHAND = "MainHand", INVTYPE_2HWEAPON = "MainHand",
    INVTYPE_WEAPONOFFHAND = "OffHand", INVTYPE_SHIELD = "OffHand", INVTYPE_HOLDABLE = "OffHand",
    INVTYPE_RANGED = "Ranged", INVTYPE_RANGEDRIGHT = "Ranged", INVTYPE_THROWN = "Ranged",
    INVTYPE_RELIC = "Ranged",
}

function DataCollector:CollectResistances()
    -- Gather every candidate item link: equipped slots + carried bags.
    local links = {}
    for _, slotInfo in ipairs(GuildOS.SlotIDs) do
        local l = GetInventoryItemLink("player", slotInfo.id)
        if l then links[#links + 1] = l end
    end
    for bag = 0, 4 do
        for slot = 1, GuildOS.Compat.GetContainerNumSlots(bag) do
            local l = GuildOS.Compat.GetContainerItemLink(bag, slot)
            if l then links[#links + 1] = l end
        end
    end

    -- pool[bucket][school] = list of resistance values seen for that slot bucket.
    local pool = {}
    for _, link in ipairs(links) do
        local _, _, _, _, _, _, _, _, equipLoc = GuildOS.Compat.GetItemInfo(link)
        local bucket = equipLoc and RES_LOC_TO_BUCKET[equipLoc]
        if bucket then
            local itemRes = ItemResistances(link)
            if itemRes then
                for school, v in pairs(itemRes) do
                    if v > 0 then
                        pool[bucket] = pool[bucket] or {}
                        pool[bucket][school] = pool[bucket][school] or {}
                        local list = pool[bucket][school]
                        list[#list + 1] = v
                    end
                end
            end
        end
    end

    -- Sum the top-N (N = bucket capacity) per bucket, per school.
    local res = { fire = 0, nature = 0, frost = 0, shadow = 0, arcane = 0 }
    for bucket, cap in pairs(RES_BUCKET_CAP) do
        local schools = pool[bucket]
        if schools then
            for school, list in pairs(schools) do
                table.sort(list, function(a, b) return a > b end)
                for i = 1, math.min(cap, #list) do
                    res[school] = res[school] + list[i]
                end
            end
        end
    end
    return res
end

----------------------------------------------------------------------
-- Collect equipped gear
----------------------------------------------------------------------
-- Returns (gear, incomplete). `incomplete` is true when an equipped slot has a
-- link but GetItemInfo has not resolved it yet (cold item cache) — the caller
-- uses this to schedule a corrective re-collect once the cache fills.
function DataCollector:CollectGear()
    local gear = {}
    local incomplete = false

    for _, slotInfo in ipairs(GuildOS.SlotIDs) do
        local slotId = slotInfo.id
        local itemLink = GetInventoryItemLink("player", slotId)

        if itemLink then
            local itemName, _, itemQuality, itemLevel, _, _, _, _, _, _ = GuildOS.Compat.GetItemInfo(itemLink)
            itemLevel = GuildOS.Compat.ItemLevel(itemLink, itemLevel)   -- as worn, on retail
            if not itemName or not itemLevel or itemLevel == 0 then
                incomplete = true  -- item not in cache yet; name/ilvl unresolved
            end
            local itemId = tonumber(itemLink:match("item:(%d+)"))

            -- Parse enchant and gems from the item link
            -- TBC format: item:itemId:enchantId:gem1:gem2:gem3:gem4:suffixId:uniqueId:...
            local enchantId, gems, suffix = self:ParseItemLink(itemLink)

            gear[slotId] = {
                link = itemLink,
                id = itemId,
                name = itemName or "",
                quality = itemQuality or 0,
                ilvl = itemLevel or 0,
                enchantId = enchantId,
                gems = gems,
                suffix = suffix,   -- the random suffix ("of the Eagle"), issue #399; nil without one
                transmog = GuildOS.Compat.Transmog(slotId),   -- source id, or true when hidden (issue #201)
            }
        else
            gear[slotId] = nil
        end
    end

    return gear, incomplete
end

----------------------------------------------------------------------
-- Parse enchant, gem and random suffix IDs from an item link
-- Returns enchantId (nil without one), the gems, and the random suffix id: the field after the four gems,
-- what makes an "of the Eagle" item what it is (issue #399). Nil when the link has none (0 or
-- empty). Kept with its sign: the game writes some suffixes as negative ids.
----------------------------------------------------------------------
function DataCollector:ParseItemLink(link)
    if not link then return nil, {}, nil end

    -- item:itemId:enchantId:gem1:gem2:gem3:gem4:suffixId:uniqueId:...
    local parts = { strsplit(":", link:match("item:([%d:-]+)") or "") }
    local enchantId = tonumber(parts[2]) or 0
    local gems = {}

    -- Four gem fields; a classic link leaves the fourth at 0, a retail one can fill it.
    for i = 3, 6 do
        local gemId = tonumber(parts[i]) or 0
        if gemId > 0 then
            tinsert(gems, { id = gemId })
        end
    end

    local suffix = tonumber(parts[7])
    if suffix and (suffix == 0 or suffix ~= math.floor(suffix)) then suffix = nil end

    return enchantId > 0 and enchantId or nil, gems, suffix
end

----------------------------------------------------------------------
-- Get enchant display name from enchant ID
-- Uses tooltip scanning as the only reliable method in Classic
----------------------------------------------------------------------
local ENCHANT_CACHE = {}

function DataCollector:GetEnchantName(enchantId)
    if not enchantId or enchantId == 0 then return nil end
    if ENCHANT_CACHE[enchantId] then return ENCHANT_CACHE[enchantId] end

    -- Build a fake item link with just the enchant to scan the tooltip
    -- Use a common white-quality item (Linen Cloth = 2589) as base
    local fakeLink = string.format("|cffffffff|Hitem:2589:%d:0:0:0:0:0:0:0|h[Scan]|h|r", enchantId)
    local tip = GuildOS.scanTooltip
    if not tip then
        tip = CreateFrame("GameTooltip", "GuildOSScanTooltip", nil, "GameTooltipTemplate")
        tip:SetOwner(UIParent, "ANCHOR_NONE")
        GuildOS.scanTooltip = tip
    end
    tip:ClearLines()
    tip:SetHyperlink(fakeLink)

    -- The enchant name appears on lines after the item name, look for green text
    for i = 2, tip:NumLines() do
        local line = _G["GuildOSScanTooltipTextLeft" .. i]
        if line then
            local r, g, b = line:GetTextColor()
            -- Green text = enchant lines (r~0, g~1, b~0)
            if g > 0.8 and r < 0.2 and b < 0.2 then
                local text = line:GetText()
                if text and text ~= "" then
                    ENCHANT_CACHE[enchantId] = text
                    return text
                end
            end
        end
    end

    return nil
end

----------------------------------------------------------------------
-- Calculate average item level
----------------------------------------------------------------------
function DataCollector:CalculateAvgIlvl(gear)
    if not gear then return 0 end

    local total = 0
    local count = 0

    for _, slotInfo in ipairs(GuildOS.SlotIDs) do
        local item = gear[slotInfo.id]
        if item and item.ilvl and item.ilvl > 0 then
            total = total + item.ilvl
            count = count + 1
        end
    end

    if count == 0 then return 0 end
    return math.floor(total / count + 0.5)
end

----------------------------------------------------------------------
-- Collect professions
----------------------------------------------------------------------
-- nil when the client has no skill-line API: the field is left out of the record, the
-- broadcast and the export, and the rest of the collection carries on (issue #10).
function DataCollector:CollectProfessions()
    -- WoW: Forever reads them through Professions, by skill line and with no window (issue #31).
    if GuildOS.Professions then return GuildOS.Professions:OwnLegacyList() end
    local numSkills = GuildOS.Compat.GetNumSkillLines()
    if not numSkills then return nil end
    local profs = {}

    for i = 1, numSkills do
        local skillName, isHeader_, _, skillRank, _, _, skillMaxRank = GuildOS.Compat.GetSkillLineInfo(i)

        -- Check if it's a profession (locale-independent)
        if not isHeader_ and self:IsProfession(skillName) then
            table.insert(profs, {
                name = self:GetCanonicalProfName(skillName),
                rank = skillRank,
                maxRank = skillMaxRank,
                isPrimary = self:IsPrimaryProfession(skillName),
            })
        end
    end

    return profs
end

----------------------------------------------------------------------
-- Profession helpers (locale-independent via hardcoded multi-locale map)
----------------------------------------------------------------------

-- Maps ANY localized profession name -> { canonical, isPrimary }
local PROF_LOOKUP = {}

local function RegisterProf(canonical, isPrimary, names, isGathering)
    for _, name in ipairs(names) do
        PROF_LOOKUP[name] = { canonical = canonical, isPrimary = isPrimary, isGathering = isGathering or false }
    end
end

-- English, Portuguese (BR), Spanish, French, German, Russian, Korean, Chinese, and Italian (#186): the
-- itIT client's own SkillLine names (wago.tools DB2, read 23 Oct 2026). Italian has no Poisons skill line.
RegisterProf("Alchemy", true, {
    "Alchemy", "Alquimia", "Alchimie", "Alchemie", "Alchimia",
    "Алхимия", "연금술", "炼金术", "鍊金術",
})
RegisterProf("Blacksmithing", true, {
    "Blacksmithing", "Ferraria", "Herrería", "Forge", "Schmiedekunst", "Forgiatura",
    "Кузнечное дело", "대장기술", "锻造", "鍛造",
})
RegisterProf("Enchanting", true, {
    "Enchanting", "Encantamento", "Encantamiento", "Enchantement", "Verzauberkunst", "Incantamento",
    "Наложение чар", "마법부여", "附魔",
})
RegisterProf("Engineering", true, {
    "Engineering", "Engenharia", "Ingeniería", "Ingénierie", "Ingenieurskunst", "Ingegneria",
    "Инженерное дело", "기계공학", "工程学", "工程學",
})
RegisterProf("Herbalism", true, {
    "Herbalism", "Herborismo", "Herboristería", "Herboristerie", "Kräuterkunde", "Erbalismo",
    "Травничество", "약초채집", "草药学", "草藥學",
}, true)
RegisterProf("Jewelcrafting", true, {
    "Jewelcrafting", "Joalheria", "Joyería", "Joaillerie", "Juwelenschleifen", "Oreficeria",
    "Ювелирное дело", "보석세공", "珠宝加工", "珠寶設計",
})
RegisterProf("Leatherworking", true, {
    "Leatherworking", "Couraria", "Peletería", "Travail du cuir", "Lederverarbeitung", "Conciatura",
    "Кожевничество", "가죽세공", "制皮", "製皮",
})
RegisterProf("Mining", true, {
    "Mining", "Mineração", "Minería", "Minage", "Bergbau", "Estrazione",
    "Горное дело", "채광", "采矿", "採礦",
}, true)
RegisterProf("Skinning", true, {
    "Skinning", "Esfolamento", "Desuello", "Dépeçage", "Kürschnerei", "Scuoiatura",
    "Снятие шкур", "무두질", "剥皮", "剝皮",
}, true)
RegisterProf("Tailoring", true, {
    "Tailoring", "Alfaiataria", "Sastrería", "Couture", "Schneiderei", "Sartoria",
    "Портняжное дело", "재봉술", "裁缝", "裁縫",
})
RegisterProf("Cooking", false, {
    "Cooking", "Culinária", "Cocina", "Cuisine", "Kochkunst", "Cucina",
    "Кулинария", "요리", "烹饪", "烹飪",
})
RegisterProf("First Aid", false, {
    "First Aid", "Primeiros Socorros", "Primeros auxilios", "Secourisme", "Erste Hilfe", "Primo Soccorso",
    "Первая помощь", "응급치료", "急救",
})
RegisterProf("Fishing", false, {
    "Fishing", "Pesca", "Pêche", "Angeln",
    "Рыбная ловля", "낚시", "钓鱼", "釣魚",
}, true)
RegisterProf("Poisons", false, {
    "Poisons", "Venenos", "Venins", "Gifte",
    "Яды", "독", "독 조제", "毒药", "毒藥",
}, true)

-- And whatever the client itself calls each profession's spell, in its own language (#104): a
-- safety net under the lists above for any client whose word differs from them.
do
    local SPELLS = {
        Alchemy = 2259, Blacksmithing = 2018, Enchanting = 7411, Engineering = 4036, Jewelcrafting = 25229,
        Leatherworking = 2108, Tailoring = 3908, Mining = 2575, Skinning = 8613, Cooking = 2550,
        ["First Aid"] = 3273, Fishing = 7620, Poisons = 2842,
    }
    for canonical, spell in pairs(SPELLS) do
        local ok, name = pcall(GuildOS.Compat.GetSpellInfo, spell)
        local known = PROF_LOOKUP[canonical]
        if ok and name ~= nil and not GuildOS.Compat.IsSecret(name) and type(name) == "string"
            and name ~= "" and known and not PROF_LOOKUP[name] then
            PROF_LOOKUP[name] = known
        end
    end
end

function DataCollector:IsProfession(name)
    return PROF_LOOKUP[name] ~= nil
end

function DataCollector:IsPrimaryProfession(name)
    local info = PROF_LOOKUP[name]
    return info and info.isPrimary or false
end

function DataCollector:GetCanonicalProfName(localizedName)
    local info = PROF_LOOKUP[localizedName]
    return info and info.canonical or localizedName
end

function DataCollector:IsKnownProfession(name)
    return PROF_LOOKUP[name] ~= nil
end

function DataCollector:IsGatheringProfession(name)
    local info = PROF_LOOKUP[name]
    return info and info.isGathering or false
end

----------------------------------------------------------------------
-- Collect basic stats
----------------------------------------------------------------------
local PRIMARY_STAT_KEYS = { [1] = "strength", [2] = "agility", [4] = "intellect" }  -- UnitStat's numbering

function DataCollector:CollectStats()
    -- While stats are restricted they are secret: left out, never serialised or compared.
    local function readable(v)
        if GuildOS.Compat.IsSecret(v) then return nil end
        return v
    end
    local function base(i)
        local v = UnitStat("player", i)
        if GuildOS.Compat.IsSecret(v) then return nil end
        return v or 0
    end
    local stats = {}
    stats.health = readable(UnitHealthMax("player"))
    -- Retail's character sheet (issue #184): the spec's primary stat, stamina and the four ratings.
    -- Its UnitStat has no fifth stat (spirit), and mana is one spec's resource among many.
    if GuildOS.Client.isRetail then
        local primary = GuildOS.Compat.PrimaryStat()
        if primary then
            stats.primary = PRIMARY_STAT_KEYS[primary]
            stats[stats.primary] = base(primary)
        end
        stats.stamina = base(3)
        for k, v in pairs(GuildOS.Compat.SecondaryStats() or {}) do stats[k] = v end
        return stats
    end
    stats.mana = readable(UnitPowerMax("player", 0)) -- Mana

    -- Base stats
    stats.strength  = base(1)
    stats.agility   = base(2)
    stats.stamina   = base(3)
    stats.intellect = base(4)
    stats.spirit    = base(5)

    return stats
end

----------------------------------------------------------------------
-- Store data received from another player
----------------------------------------------------------------------
-- Returns true once stored, else false and why ("rejected", "stale"): CommSystem counts both
-- (issue #312).
DataCollector.BROADCAST_REDRAW = 2   -- seconds between two roster redraws for guildmates' data
local function refreshRosterUI() GuildOS:RefreshRosterUI() end
function DataCollector:StoreReceivedData(playerKey, data)
    if not data or type(data) ~= "table" then return false, "rejected" end
    if not data.name or not data.class then return false, "rejected" end

    -- Timestamp check: skip if incoming data is older than what we have
    local existing = GuildOS.db.members[playerKey] or {}
    if existing.lastUpdate and data.lastUpdate and data.lastUpdate < existing.lastUpdate then
        return false, "stale"
    end

    -- Snapshot prior state for milestone detection BEFORE the merge mutates
    -- `existing`. hadPrior is false on the very first sync of a member, so
    -- milestones don't fire for everyone on the initial data exchange.
    local prevLevel = existing.level
    local hadPrior = prevLevel ~= nil
    local prevAttune = 0
    if existing.attunements then
        for _, a in ipairs(existing.attunements) do
            if a.complete and not a.isKey then prevAttune = prevAttune + 1 end   -- as Milestones counts
        end
    end

    -- Merge with existing data (skip recipes and their hashes, handled separately)
    for k, v in pairs(data) do
        if k == "stats" and type(v) == "table" and type(existing.stats) == "table" then
            -- Stats the sender's client could not read this time (secret while WoW: Forever restricts them) keep
            -- the last values heard, instead of wiping them (#449).
            local merged = {}
            for sk, sv in pairs(existing.stats) do merged[sk] = sv end
            for sk, sv in pairs(v) do merged[sk] = sv end
            existing.stats = merged
        elseif k == "gear" then
            -- Kept compact (memoria.md): the old shape any version sends becomes row.gc.
            if type(v) == "table" then
                existing.gc = GuildOS.Gear.PackSet(v)
                existing.gear = nil
            end
        elseif k ~= "recipes" and k ~= "rh" and k ~= "gc" then
            existing[k] = v
        end
    end
    -- A field the sender's client cannot collect at all is dropped, not kept stale (issue #10).
    -- A spec that counted no point, sent now or kept from before, names no tree (issue #651): dropped,
    -- so an older client's empty reading never seats an Enhancement shaman as Elemental.
    if GuildOS.SpecChecker and GuildOS.SpecChecker.IsEmptyReading(existing.spec) then existing.spec = nil end
    if type(data.absent) == "table" then
        if data.absent.spec then existing.spec = nil end
        if data.absent.professions then existing.professions = nil end
    else
        existing.absent = nil
    end
    existing.lastSync = time()

    GuildOS.db.members[playerKey] = existing

    if GuildOS.Milestones then
        GuildOS.Milestones:Check(playerKey, existing, prevLevel, prevAttune, hadPrior)
    end

    -- Store recipes if included in broadcast (a client before audit D3; none with Crafts off, B25)
    -- In the old shape, converted into the compact store (RecipeTracker:Put keeps the spell IDs it had).
    if type(data.recipes) == "table" and GuildOS.RecipeTracker then
        local DC = GuildOS.DataCollector
        local own = GuildOS.RecipeTracker:OwnKeys()[playerKey]
        for profName, recipes in pairs(data.recipes) do
            if type(profName) == "string" and type(recipes) == "table" then
                local canonical = DC and DC.GetCanonicalProfName and DC:GetCanonicalProfName(profName) or profName
                GuildOS.RecipeTracker:Put(playerKey, canonical, recipes, own)
            end
        end
    end

    -- Update trial snapshots if this player is a trial
    if GuildOS.TrialTracker then
        GuildOS.TrialTracker:UpdateSnapshots()
    end

    -- Refresh UI if open. Routed through RefreshRosterUI (not a direct
    -- GuildOS.RosterFrame:RefreshRoster() call) because the Roster tab builds
    -- lazily now — RefreshRoster does not exist until that tab has been
    -- activated at least once, and RefreshRosterUI nil-guards for that and
    -- also covers the floating roster window. At most once every BROADCAST_REDRAW seconds (issue #501): with the
    -- roster window open every member's broadcast, 49 a minute, redrew the whole list.
    if GuildOS.Coalesce and GetTime then
        GuildOS:Coalesce("broadcastRoster", DataCollector.BROADCAST_REDRAW, refreshRosterUI)
    else
        refreshRosterUI()   -- a host without a clock (a test's light stub)
    end
    return true
end

----------------------------------------------------------------------
-- Get serializable data for broadcasting
----------------------------------------------------------------------
function DataCollector:GetBroadcastData()
    local myData = GuildOS.db.myData
    if not myData then
        myData = self:CollectMyData()
    end

    -- Create a clean copy without item links (too long for comms)
    local clean = {
        name = myData.name,
        realm = myData.realm,
        class = myData.class,
        level = myData.level,
        race = myData.race,
        raceToken = myData.raceToken,
        sex = myData.sex,
        -- WoW: Forever, once the player has sat in a barber's chair (issue #37). Absent until
        -- then, and the receiver keeps what it had: StoreReceivedData merges key by key.
        look = myData.look,
        avgIlvl = myData.avgIlvl,
        lastUpdate = myData.lastUpdate,
        professions = myData.professions,
        absent = myData.absent,
        stats = myData.stats,
        addonVersion = GuildOS.VERSION,
        selfFound = myData.selfFound,   -- issue #788; false too, so turning it off clears the mark
    }

    -- Serialize gear with just essential info, in the old shape every version reads (memoria.md)
    local myGear = GuildOS:MemberGear(myData)
    if myGear then
        clean.gear = {}
        for _, slotId in ipairs(GuildOS.Gear.Slots(myGear)) do
            local item = myGear[slotId]
            if type(item) ~= "table" then item = nil end
            local gearEntry = item and {
                id = item.id,
                name = item.name,
                quality = item.quality,
                ilvl = item.ilvl,
                enchantId = item.enchantId,
                suffix = item.suffix,   -- issue #399; absent without one
                transmog = item.transmog,   -- issue #201; absent from an older client
            }
            if item and item.gems and #item.gems > 0 then
                gearEntry.gems = {}
                for _, gem in ipairs(item.gems) do
                    tinsert(gearEntry.gems, { id = gem.id })
                end
            end
            clean.gear[slotId] = gearEntry
        end
    end

    -- Include attunements
    if myData.attunements then
        clean.attunements = myData.attunements
    end

    -- Include talent spec
    if myData.spec then
        clean.spec = myData.spec
    end

    -- WoW: Forever's talents by talent id (issue #399). StoreReceivedData merges them like any
    -- field; absent until my client has read a tree.
    if type(myData.talents) == "table" then
        clean.talents = myData.talents
    end

    -- Include self-declared roles (the player's own preference; the Raider
    -- Roster shows these unless an officer overrides). Merged generically by
    -- StoreReceivedData into db.members[key].prefRoles.
    if GuildOS.db.profile and GuildOS.db.profile.prefRoles then
        clean.prefRoles = GuildOS.db.profile.prefRoles
    end

    -- Not named on Discord (issue #205): always a boolean on WoW: Forever, so turning it off clears
    -- what the receivers kept — StoreReceivedData copies every key, false included.
    if GuildOS.Journal then
        clean.feedOptOut = GuildOS.Journal:IsOptedOut()
    end

    -- Retail's Mythic+ and vault (issue #187): StoreReceivedData merges them like any field. Absent
    -- from a client without the module, or before mine has read them; never null.
    if GuildOS.MythicPlus then
        clean.mplus = myData.mplus
        clean.vault = myData.vault
    end

    -- Include resistance gear (small { fire,nature,frost,shadow,arcane } table).
    -- StoreReceivedData merges every key generically, so the receiver stores it too.
    if myData.resistances and GuildOS.Resistances then
        clean.resistances = myData.resistances
    end

    -- The recipes' hashes, one per profession, never the lists (audit D3): a guildmate whose copy differs
    -- asks for that list (RecipeTracker). On WoW: Forever and retail ProfSync carries them (issue #31).
    if not GuildOS.Professions and GuildOS.RecipeTracker then
        clean.rh = GuildOS.RecipeTracker:OwnHashes()
    end

    return clean
end
