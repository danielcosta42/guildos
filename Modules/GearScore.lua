----------------------------------------------------------------------
-- Guild OS - GuildOS Score
-- How much gear a character wears and how well its stats are distributed for the spec, in one number
-- that means the same for every spec (issue #756, specs/gear-score). guildos.me works the same number
-- out in apps/web/lib/gear-score/rules.ts: the same gear is the same score in both, and
-- tools/gear-score.lua checks this file against characters the site scored. A change to the rule
-- starts there, never here.
--
--   fit   = value of the stats worn / value of the perfect distribution on pieces of the same item levels
--   score = fit x (the perfect distribution on those pieces / on a full set of item level 70) x 1000
--
-- WoW: Forever only: no other game has weights (Data/GearScoreForever.lua), and there the module is
-- absent. A character below the level cap, with no talents read or with fewer than 8 pieces that can
-- be measured has no score: nil, never a zero.
-- Business logic only, no frames.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local DATA = GuildOS.GearScoreData
if not DATA then return end

local GearScore = {}
GuildOS.GearScore = GearScore

local floor, min, max, huge = math.floor, math.min, math.max, math.huge

GearScore.REF_ILVL = 70        -- a full set at this item level, perfectly distributed, is 1,000
GearScore.PERFECT = 1000
GearScore.MIN_MEASURED = 8     -- fewer measured pieces say nothing about the character

-- An item level's stat budget, up to a factor.
local function budget(ilvl) return max(0, ilvl - 2) end
local function round(v) return floor(v + 0.5) end

----------------------------------------------------------------------
-- The data, decoded when it is asked for
----------------------------------------------------------------------
-- The stats' letters; a weapon's damage per second is the letter of the hand that holds it.
local LETTER = {}
for letter, stat in pairs(DATA.stats) do LETTER[stat] = letter end
local DPS_LETTER = { ranged = LETTER.rangedDps, offHand = LETTER.offHandDps }

local function unpackStats(s)
    local out = {}
    for letter, v in s:gmatch("(%a)([%d%.]+)") do out[letter] = tonumber(v) end
    return out
end

local caps = { physical = unpackStats(DATA.caps.physical), spell = unpackStats(DATA.caps.spell) }
local SPELL_CASTERS = { MAGE = true, WARLOCK = true, PRIEST = true }

-- A spec of the data by its key ("warrior/fury"): { class, spec, weights = { { letter, weight }, ... },
-- caps, perfect = { [place] = stats per point of budget }, enchants = { [spot] = stats } }.
local specs = {}
local function specOf(key)
    if not key then return nil end
    local s = specs[key]
    if s then return s end
    local raw = DATA.specs[key]
    if not raw then return nil end
    s = { key = key, class = raw.class, spec = raw.spec, weights = {}, perfect = {}, enchants = {}, wholes = {} }
    local attack = false
    for letter, v in raw.weights:gmatch("(%a)([%d%.]+)") do
        s.weights[#s.weights + 1] = { letter, tonumber(v) }
        if letter == LETTER.ap or letter == LETTER.rangedAp then attack = true end
    end
    -- A spec that wants spell power and no attack power hits with spells.
    s.caps = (SPELL_CASTERS[raw.class] or not attack) and caps.spell or caps.physical
    for place, text in pairs(raw.perfect) do s.perfect[place] = unpackStats(text) end
    for spot, text in pairs(raw.enchants) do s.enchants[spot] = unpackStats(text) end
    specs[key] = s
    return s
end

local kinds = {}
local function kindOf(n)
    local k = kinds[n]
    if k then return k end
    local slot, armor, weapon, hand, ranged, marks, classes = DATA.kinds[n]:match("^(.-)|(.-)|(.-)|(.-)|(.-)|(.-)|(.*)$")
    k = { slot = slot, armor = armor, weapon = weapon, hand = hand, ranged = ranged,
          effect = marks:find("e", 1, true) ~= nil, suffix = marks:find("r", 1, true) ~= nil }
    if classes ~= "" then
        k.classes = {}
        for c in classes:gmatch("%u+") do k.classes[c] = true end
    end
    kinds[n] = k
    return k
end

-- An item of the site's base by its id: { id, ilvl, kind, stats, dps }, or nil when the base does not
-- have it. Kept only while something uses it.
local items = setmetatable({}, { __mode = "v" })
function GearScore.Item(id)
    if type(id) ~= "number" then return nil end
    local it = items[id]
    if it then return it end
    local first, lo, hi = DATA.first, 1, #DATA.first
    if hi == 0 or id < first[1] then return nil end
    while lo < hi do
        local mid = floor((lo + hi + 1) / 2)
        if first[mid] <= id then lo = mid else hi = mid - 1 end
    end
    local text = DATA.items[lo]
    local _, at = text:find(";" .. id .. ",", 1, true)
    if not at then return nil end
    local ilvl, kind, stats = text:match("^(%d+),(%d+),([^;]*)", at + 1)
    it = { id = id, ilvl = tonumber(ilvl), kind = kindOf(tonumber(kind)), stats = unpackStats(stats),
           dps = tonumber(stats:match("%*([%d%.]+)")) }
    items[id] = it
    return it
end

local enchants = {}
-- An enchant's stats; false for one that does something no stat says, or that the site does not know.
local function enchantOf(id)
    local e = enchants[id]
    if e == nil then
        local text = DATA.enchants[id]
        e = text and text ~= "?" and unpackStats(text) or false
        enchants[id] = e
    end
    return e
end

----------------------------------------------------------------------
-- The rule
----------------------------------------------------------------------
GearScore.SEATS = { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet",
    "finger1", "finger2", "trinket1", "trinket2", "mainHand", "offHand", "ranged" }
-- The game's inventory slots. A shirt, a tabard and ammunition are none.
local SLOT_SEAT = { [1] = "head", [2] = "neck", [3] = "shoulder", [15] = "back", [5] = "chest", [9] = "wrist",
    [10] = "hands", [6] = "waist", [7] = "legs", [8] = "feet", [11] = "finger1", [12] = "finger2",
    [13] = "trinket1", [14] = "trinket2", [16] = "mainHand", [17] = "offHand", [18] = "ranged" }
GearScore.SEAT_SLOT = {}
for slot, seat in pairs(SLOT_SEAT) do GearScore.SEAT_SLOT[seat] = slot end

local SEAT_PLACE = { finger1 = "finger", finger2 = "finger", trinket1 = "trinket", trinket2 = "trinket" }
local function placeOf(seat, twoHand)
    if seat == "mainHand" and twoHand then return "twoHand" end
    return SEAT_PLACE[seat] or seat
end

-- What of the item can be enchanted: a scope goes on a bow, a crossbow or a gun, never on a wand or a relic.
local GUNS = { bow = true, crossbow = true, gun = true }
local function spotOfItem(it, place)
    if place == "ranged" then return GUNS[it.kind.ranged] and "gun" or nil end
    if place == "offHand" then
        return it.kind.weapon == "shield" and "shield" or it.kind.weapon == "offhand" and "held" or "offHand"
    end
    return place
end

local function add(into, from, by)
    if from then
        for k, v in pairs(from) do into[k] = (into[k] or 0) + v * (by or 1) end
    end
    return into
end

-- Each stat times its weight; a capped stat counts only up to its cap.
local function valueOf(stats, spec, capped)
    local v = 0
    for _, w in ipairs(spec.weights) do
        v = v + w[2] * min(stats[w[1]] or 0, capped and spec.caps[w[1]] or huge)
    end
    return v
end

-- The score of `pieces` ({ [seat] = { ilvl, twoHand, spot, stats, effect, enchant } }), or nil when too
-- little of the gear is known. `stats` nil: nobody knows what the item gives. `enchant` false: it does
-- something no stat says; nil: there is none.
function GearScore.Score(spec, pieces)
    local twoHand = pieces.mainHand and pieces.mainHand.twoHand or false
    -- The seats this character is judged by, with the hands as they are held.
    local seats = {}
    for _, seat in ipairs(GearScore.SEATS) do
        if not (seat == "offHand" and twoHand) and spec.perfect[placeOf(seat, twoHand)] then seats[#seats + 1] = seat end
    end
    local function spotOf(seat)
        if seat == "offHand" or seat == "ranged" then return pieces[seat] and pieces[seat].spot or nil end
        return placeOf(seat, twoHand)
    end
    local function enchantFor(seat)
        local spot = spotOf(seat)
        return spot and spec.enchants[spot] or nil
    end

    -- The perfect distribution on this gear's own item levels, and what can be measured of it.
    local own, known = {}, {}
    for _, seat in ipairs(seats) do
        local p = pieces[seat]
        if p then
            local best, enchant = spec.perfect[placeOf(seat, twoHand)], enchantFor(seat)
            add(add(own, best, budget(p.ilvl)), enchant)
            if p.stats then known[#known + 1] = { seat = seat, p = p, best = best, enchant = enchant, at = #known + 1 } end
        end
    end

    local function fitOf(list, without)
        local have, perfect = {}, {}
        for _, k in ipairs(list) do
            if k ~= without then
                -- An enchant no stat describes (Crusader) is taken as the place's best.
                add(have, k.p.stats)
                if k.p.enchant == false then add(have, k.enchant) else add(have, k.p.enchant) end
                add(add(perfect, k.best, budget(k.p.ilvl)), k.enchant)
            end
        end
        local against = valueOf(perfect, spec, true)
        return against > 0 and valueOf(have, spec, true) / against or 0, have, perfect
    end

    -- What an item does beyond its stats cannot be weighed. Such a piece is left out of the fit when its
    -- stats alone would lower it, so it neither helps nor hurts: from the lowest up.
    local effects = {}
    for _, k in ipairs(known) do
        if k.p.effect then
            k.own = valueOf(k.p.stats, spec) / max(1e-9, valueOf(k.best, spec) * budget(k.p.ilvl))
            effects[#effects + 1] = k
        end
    end
    table.sort(effects, function(a, b)
        if a.own ~= b.own then return a.own < b.own end
        return a.at < b.at
    end)
    local used = known
    for _, k in ipairs(effects) do
        if #used > 1 and k.own < (fitOf(used, k)) then
            local rest = {}
            for _, x in ipairs(used) do if x ~= k then rest[#rest + 1] = x end end
            used = rest
        end
    end
    if #used < GearScore.MIN_MEASURED then return nil end

    local fit, have, perfect = fitOf(used)
    -- The perfect distribution on a full set at REF_ILVL: the same for everybody of the spec, by what they hold.
    local held = tostring(twoHand) .. (spotOf("offHand") or "") .. "/" .. (spotOf("ranged") or "")
    local whole = spec.wholes[held]
    if not whole then
        local full = {}
        for _, seat in ipairs(seats) do
            add(add(full, spec.perfect[placeOf(seat, twoHand)], budget(GearScore.REF_ILVL)), enchantFor(seat))
        end
        whole = valueOf(full, spec, true)
        spec.wholes[held] = whole
    end

    local measured = {}
    for _, k in ipairs(used) do measured[k.seat] = true end
    local total = valueOf(perfect, spec, true)
    if total == 0 then total = 1 end
    local lines = {}
    for i, w in ipairs(spec.weights) do
        local best = min(perfect[w[1]] or 0, spec.caps[w[1]] or huge)
        local line = { stat = DATA.stats[w[1]], have = round(have[w[1]] or 0), perfect = round(best), weight = w[2] * best / total, at = i }
        if line.have > 0 or line.perfect > 0 then lines[#lines + 1] = line end
    end
    table.sort(lines, function(a, b)
        if a.weight ~= b.weight then return a.weight > b.weight end
        return a.at < b.at
    end)
    local unmeasured, empty = {}, {}
    for _, seat in ipairs(seats) do
        if not pieces[seat] then empty[#empty + 1] = seat
        elseif not measured[seat] then unmeasured[#unmeasured + 1] = seat end
    end
    return { score = round(fit * (whole > 0 and valueOf(own, spec, true) / whole or 0) * GearScore.PERFECT),
             fit = min(100, round(fit * 100)), lines = lines, unmeasured = unmeasured, empty = empty,
             spec = spec.spec, specKey = spec.key }
end

----------------------------------------------------------------------
-- From what the addon knows of a character to the rule
----------------------------------------------------------------------
-- Each class's trees in the classic tab order, the order of a reading's `points`.
local TREES = {
    WARRIOR = { "arms", "fury", "protection" },
    PALADIN = { "holy", "protection", "retribution" },
    HUNTER  = { "beast-mastery", "marksmanship", "survival" },
    ROGUE   = { "assassination", "combat", "subtlety" },
    PRIEST  = { "discipline", "holy", "shadow" },
    SHAMAN  = { "elemental", "enhancement", "restoration" },
    MAGE    = { "arcane", "fire", "frost" },
    WARLOCK = { "affliction", "demonology", "destruction" },
    DRUID   = { "balance", "feral", "restoration" },
}
-- Classes whose damage tree may hold a tank's points: the role they say they play decides the weights.
local TANKS = { WARRIOR = "warrior/protection", PALADIN = "paladin/protection" }

-- Which spec's weights score somebody, from their class, their talents as the addon read them
-- ({ points, treeIndex, tree }) and the roles they declared (the first one counts, as on the site).
-- Nil when nobody has read their talents.
function GearScore.SpecKey(class, spec, prefRoles)
    local trees = class and TREES[class]
    if not trees or type(spec) ~= "table" then return nil end
    local tree
    local p = type(spec.points) == "table" and spec.points or nil
    if p and #p > 0 then
        local best, spent = 0, 0
        for i = 1, #p do
            local v = tonumber(p[i]) or 0
            spent = spent + v
            if #p == 3 and v > best then best, tree = v, trees[i] end
        end
        if spent == 0 then return nil end
    end
    tree = tree or trees[tonumber(spec.treeIndex) or 0]
    if not tree and type(spec.tree) == "string" then
        local said = spec.tree:lower():gsub("^feral combat$", "feral"):gsub("%s+", "-")
        for _, t in ipairs(trees) do if t == said then tree = t end end
    end
    if not tree then return nil end
    local role = type(prefRoles) == "table" and type(prefRoles[1]) == "string" and prefRoles[1]:upper()
    if role == "TANK" then
        if TANKS[class] then return TANKS[class] end
        if class == "DRUID" and tree == "feral" then return "druid/feral-tank" end
    end
    return class:lower() .. "/" .. tree
end

local function pieceOf(seat, id, ilvl, enchantId, offHand)
    local it = GearScore.Item(id)
    -- An unknown weapon with nothing beside it is taken as two-handed: no empty off hand is held against them.
    local twoHand = false
    if seat == "mainHand" then
        if it then twoHand = it.kind.hand == "two-hand" else twoHand = not offHand end
    end
    local place = placeOf(seat, twoHand)
    local piece = { id = id, ilvl = (ilvl and ilvl > 0 and ilvl) or (it and it.ilvl > 0 and it.ilvl) or nil, twoHand = twoHand }
    if it then
        piece.spot, piece.effect = spotOfItem(it, place), it.kind.effect
        if not it.kind.suffix then
            piece.stats = it.stats
            if it.dps then piece.stats = add(add({}, it.stats), { [DPS_LETTER[place] or LETTER.mainHandDps] = it.dps }) end
        end
    end
    if enchantId and enchantId > 0 then piece.enchant = enchantOf(enchantId) end
    return piece
end

-- A character's equipment ([slot] = { id, ilvl, enchantId }, GuildOS:MemberGear's shape) as pieces.
function GearScore.Pieces(gear)
    local pieces, sum, n = {}, 0, 0
    local offHand = gear[17] ~= nil and gear[17].id ~= nil
    for slot, seat in pairs(SLOT_SEAT) do
        local item = gear[slot]
        if item and item.id then
            local p = pieceOf(seat, item.id, tonumber(item.ilvl), tonumber(item.enchantId), offHand)
            pieces[seat] = p
            if p.ilvl then sum, n = sum + p.ilvl, n + 1 end
        end
    end
    -- Worn, and nobody knows its level: taken as the rest of the set's, never as an empty slot.
    local usual = n > 0 and round(sum / n) or 0
    for seat, p in pairs(pieces) do
        p.ilvl = p.ilvl or usual
        if p.ilvl <= 0 then pieces[seat] = nil end
    end
    return pieces
end

-- What a member's row scored, by its equipment's table: a new collection or a sync writes a new table, so
-- nothing here is ever stale, and a row that leaves takes its entry with it.
local kept = setmetatable({}, { __mode = "k" })

local function rowGear(row) return type(row) == "table" and (type(row.gc) == "table" and row.gc or type(row.gear) == "table" and row.gear) or nil end

-- The kept entry of a row, or nil when it has no equipment or cannot have a score. `level` and `class`
-- are the roster's when the caller has them: a row from a sync may not carry them.
local function entryOf(row, class, level)
    local gear = rowGear(row)
    if not gear then return nil end
    level = tonumber(level) or tonumber(row.level)
    if level and level < GuildOS.Client.maxLevel then return nil end
    local key = GearScore.SpecKey(class or row.class, row.spec, row.prefRoles)
    if not key then return nil end
    local e = kept[gear]
    if not e or e.key ~= key then
        e = { key = key }
        kept[gear] = e
    end
    return e
end

-- A member's score: { score, fit, spec, specKey, lines, unmeasured, empty }, or nil.
function GearScore:Of(row, class, level)
    local e = entryOf(row, class, level)
    if not e then return nil end
    if e.said == nil then
        e.said = GearScore.Score(specOf(e.key), GearScore.Pieces(GuildOS:MemberGear(row))) or false
    end
    return e.said or nil
end

-- The same for a list: only what is already worked out, and whether it is (false: ask Of, or Warm).
function GearScore:Kept(row, class, level)
    local e = entryOf(row, class, level)
    if not e then return nil, true end
    return e.said or nil, e.said ~= nil
end

function GearScore:OfKey(key, class, level)
    local members = GuildOS.db and GuildOS.db.members
    return self:Of(members and members[key], class, level)
end

function GearScore:MyKey() return GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName(), GetRealmName()) end
function GearScore:Mine() return self:OfKey(self:MyKey(), nil, UnitLevel("player")) end

----------------------------------------------------------------------
-- What an item would do to a score (issue #756, part 2)
----------------------------------------------------------------------
-- What each class may wear on WoW: Forever, the site's table (apps/web/lib/gear-score/items.ts).
local ARMOR = { cloth = 1, leather = 2, mail = 3, plate = 4 }
local function set(s) local t = {}; for w in s:gmatch("%S+") do t[w] = true end; return t end
local USES = {
    WARRIOR = { armor = 4, dual = true, one = set("axe dagger fist mace shield sword"), two = set("axe mace polearm staff sword"), ranged = set("bow crossbow gun thrown") },
    PALADIN = { armor = 4, one = set("axe mace shield sword"), two = set("axe mace polearm sword"), ranged = set("libram") },
    HUNTER  = { armor = 3, dual = true, one = set("axe dagger fist sword"), two = set("axe polearm staff sword"), ranged = set("bow crossbow gun thrown") },
    SHAMAN  = { armor = 3, one = set("axe dagger fist mace shield"), two = set("axe mace staff"), ranged = set("totem") },
    ROGUE   = { armor = 2, dual = true, one = set("dagger fist mace sword"), two = {}, ranged = set("bow crossbow gun thrown") },
    DRUID   = { armor = 2, one = set("dagger fist mace"), two = set("mace polearm staff"), ranged = set("idol") },
    PRIEST  = { armor = 1, one = set("dagger mace"), two = set("staff"), ranged = set("wand") },
    MAGE    = { armor = 1, one = set("dagger sword"), two = set("staff"), ranged = set("wand") },
    WARLOCK = { armor = 1, one = set("dagger sword"), two = set("staff"), ranged = set("wand") },
}
local PAIRS = { finger = { "finger1", "finger2" }, trinket = { "trinket1", "trinket2" } }

-- The seats `class` may wear this item in, and whether it takes both hands. No seats: not for them.
function GearScore.Seats(it, class)
    local uses, k = USES[class or ""], it.kind
    if not uses or (k.classes and not k.classes[class]) then return {} end
    if k.slot == "ranged" then return uses.ranged[k.ranged] and { "ranged" } or {} end
    if k.slot == "weapon" then
        if k.weapon == "offhand" then return { "offHand" } end
        if k.hand == "two-hand" then return uses.two[k.weapon] and { "mainHand" } or {}, true end
        if not uses.one[k.weapon] then return {} end
        if k.weapon == "shield" then return { "offHand" } end
        if k.hand == "main-hand" then return { "mainHand" } end
        if k.hand == "off-hand" then return uses.dual and { "offHand" } or {} end
        return uses.dual and { "mainHand", "offHand" } or { "mainHand" }
    end
    if k.armor ~= "" and k.slot ~= "back" and (ARMOR[k.armor] or 0) > uses.armor then return {} end
    return PAIRS[k.slot] or { k.slot }
end

local function gainOf(e, row, class, id, ilvl)
    local it = GearScore.Item(id)
    if not it then return { why = "unknown" } end
    local seats, twoHand = GearScore.Seats(it, class)
    if #seats == 0 then return { why = "class" } end
    if it.kind.suffix then return { why = "random" } end
    local now = GearScore.Pieces(GuildOS:MemberGear(row))
    for _, p in pairs(now) do if p.id == id then return { why = "worn" } end end
    local best
    for _, seat in ipairs(seats) do
        local old = now[seat]
        -- A two-hander in hand and an item for one hand: what goes in the other hand decides, and nobody knows it.
        local holds = now.mainHand and now.mainHand.twoHand
        if (seat == "mainHand" or seat == "offHand") and holds and not twoHand then return { why = "hands" } end
        local piece = pieceOf(seat, id, ilvl, nil, true)
        -- The enchant they already had there goes on the new one; for another kind of weapon, the place's best.
        if old and old.enchant ~= nil then
            local was = old.spot or (seat ~= "offHand" and seat ~= "ranged" and placeOf(seat, old.twoHand)) or nil
            if was == piece.spot then piece.enchant = old.enchant else piece.enchant = false end
        end
        local with = {}
        for s, p in pairs(now) do with[s] = p end
        with[seat] = piece
        if twoHand then with.offHand = nil end
        local said = GearScore.Score(specOf(e.key), with)
        if said and (not best or said.score > best.to) then
            best = { to = said.score, gain = said.score - e.said.score, from = e.said.score, seat = seat,
                     effect = (it.kind.effect or (old and old.effect)) and true or nil }
        end
    end
    return best or { why = "unknown" }
end

-- What wearing `id` would do to somebody's score, in the best of the places it goes:
--   { gain, from, to, seat, effect = the item or the one it replaces does something no stat says }, or
--   { why = "class" (not for them) | "worn" | "hands" | "random" (random stats) | "unknown" (not in the base) },
-- or nil when they have no score.
function GearScore:Gain(row, class, level, id, ilvl)
    local said = self:Of(row, class, level)
    if not said or not id then return nil end
    local e = entryOf(row, class, level)
    e.gains = e.gains or {}
    local key = id .. ":" .. (ilvl or 0)
    local g = e.gains[key]
    if not g then
        g = gainOf(e, row, class or row.class, id, ilvl)
        e.gains[key] = g
    end
    return g
end

-- From an item's link or id: its id and the level this client says it has (nil: the base's).
local function read(item)
    local id = type(item) == "number" and item or tonumber(tostring(item or ""):match("item:(%d+)") or nil)
    local _, _, _, ilvl = GuildOS.Compat.GetItemInfo(item)
    ilvl = tonumber(ilvl)
    return id, ilvl and ilvl > 0 and ilvl or nil
end

function GearScore:MyGain(item)
    local id, ilvl = read(item)
    if not id then return nil end
    local members = GuildOS.db and GuildOS.db.members
    local _, class = UnitClass("player")
    return self:Gain(members and members[self:MyKey()], class, UnitLevel("player"), id, ilvl)
end

-- The same for somebody of the raid by name.
function GearScore:GainFor(name, class, item)
    local id, ilvl = read(item)
    if not (id and name) then return nil end
    local members = GuildOS.db and GuildOS.db.members
    return self:Gain(members and members[GuildOS:GetPlayerKey(name, GetRealmName())], class, nil, id, ilvl)
end

-- Works the scores of `list` ({ { row, class, level }, ... }) out a few at a time, so opening a list of a
-- thousand never holds a frame, then calls `done` once. A new call takes the place of the one running.
GearScore.SLICE_MS = 2
local warming
function GearScore:Warm(list, done)
    local job = {}
    warming = job
    local i = 0
    local function step()
        if warming ~= job then return end
        local from = debugprofilestop and debugprofilestop() or 0
        local n = 0
        while i < #list do
            i, n = i + 1, n + 1
            self:Of(list[i][1], list[i][2], list[i][3])
            if debugprofilestop then
                if debugprofilestop() - from >= GearScore.SLICE_MS then break end
            elseif n >= 5 then break end
        end
        if i < #list then return GuildOS.Compat.After(0, step) end
        warming = nil
        if done then done() end
    end
    GuildOS.Compat.After(0, step)
end

----------------------------------------------------------------------
-- Self-test
----------------------------------------------------------------------
if GuildOS.SelfTest then
    GuildOS.SelfTest:Register("gearscore.no_talents_no_score", function()
        if GearScore.SpecKey("SHAMAN", { points = { 0, 0, 0 }, treeIndex = 1 }) then return false, "an empty reading named a tree" end
        if GearScore.SpecKey("DRUID", { points = { 0, 51, 0 } }, { "TANK" }) ~= "druid/feral-tank" then return false, "a bear" end
        return true
    end)
end
