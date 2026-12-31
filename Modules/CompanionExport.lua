----------------------------------------------------------------------
-- Guild OS - Companion Export (GOSCOMP1)
--
-- Builds the payload the web companion reads: everything the guild's
-- clients have verified about themselves, in one string a person can
-- copy out of the game and paste into the site.
--
-- Wire format, and it must not drift — the web decoder is written
-- against exactly this:
--
--   "GOSCOMP1:" .. LibDeflate:EncodeForPrint(LibDeflate:CompressDeflate(json))
--
-- EncodeForPrint is used rather than base64 because the string has to
-- survive being selected out of a WoW edit box and pasted into a browser.
--
-- Business logic only — UI calls Build() and shows the result.
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local Companion = {}
GuildOS.Companion = Companion
local L = GuildOS.L

-- The marker on the wire carries a colon; the `fmt` field inside the payload
-- does not. They are two different things and the web checks both.
local WIRE_PREFIX = "GOSCOMP1:"
local FMT = "GOSCOMP1"

-- Payload version. 1 was roster, spec, professions, attunements and
-- attendance. 2 adds the enchant summary, which is what lets the site say
-- "four slots unenchanted" instead of just showing an item level. 3 adds the
-- nights RaidTracker has been recording all along — who was actually there,
-- which is the half of "the signup that doesn't lie" the site never had. 4 adds
-- what the site needs to arrive at the same attendance number the game shows:
-- the consumable count behind the flag, the non-guild-raid mark, and each core's
-- penalty weights. 5 adds the equipment itself -- collected since the first version,
-- synced between clients since the first version, and discarded by this file every
-- time -- plus the two things a character cannot be drawn without: the player's sex
-- and the English race token. 6 says which game the client is: WoW: Forever has no
-- realms and its names carry a hyphen, so the site builds a Forever guild's keys itself
-- and refuses a roster from the other game (the site's specs/036). 7 adds `crafting` on
-- WoW: Forever: each member's profession lines by skill-line ID with the recipes they know
-- (issue #35, the site's specs/037). 8 adds `look` on WoW: Forever: the {option, choice}
-- pairs a member's addon read in the barber's chair (issue #37, the site's specs/038). 9 adds
-- each session's `size`, the raid size the game gave on the way in: on WoW: Forever it is what
-- decides whether a night counts for attendance (issue #90). 10 is retail's: the `region`, the guild's
-- home realm in `guildKey` and `realm` (never the exporter's), and each session's `difficulty`, 14
-- Normal, 15 Heroic, 16 Mythic (issue #182, the site's specs/056). Forever and Anniversary send what
-- they sent at 9. 11 adds `rosterComplete`, true only when `members` is the whole guild
-- (GuildOS:WholeRoster): the one upload the site may read "not listed" from as "left the guild"
-- (issue #203, the site's #229). Absent otherwise. 12 starts what WoW: Forever's guild feed reads (the
-- site's #238, contract #246): `journal`, what happened to each character as that character's own
-- client wrote it down (issue #205), and each member's `feedOptOut`, true for whoever asked not to be
-- named on Discord. The founding, the readiness threshold and the tabard join it in the same version.
-- The character's own pack (BuildSelf) is this same version: `self` is one more absent field, and an
-- export gains nothing by the pack existing. 13 adds `joinRequests`, what the guild's client holds of
-- the people who asked to join (the site's specs/071, issue guildos#245): absent without any. 14 adds
-- each member's `main`, the key of the character an officer linked them to as an alt (`db.altLinks`,
-- issue #251, the site's #392), in the same form as the member's own `key`: absent for a main and for
-- anybody nobody linked, and never in the pack, where nobody says whose alt they are. 15 adds
-- `lootBook`, what the guild's loot runs on beyond the history (issue #295, the site's #460): see
-- lootBook() below. Absent with every loot module off. 16 adds `officerRanks`, the guild's officer
-- threshold as the officers set it ({ max, at }, issue #313, the site's #495): ranks 0..max are
-- officers. Absent until somebody in the guild chose one, so the site keeps its default.
-- Within 16, each loot entry may carry `why`, the record of how the item was awarded (issue #336, the
-- site's #517; see lootWhy() below): one more absent field, which a reader from before never looks at.
-- Also within 16, `coreReceipt`: the cores as this game has them, for the site to show what differs
-- (issue #347, the site's #519; see coreReceipt() below). Absent with the Raids module off.
-- 17 completes the character, so the companion and the site can show all of it (issue #399): each
-- gear slot's `suffix`, the item's random suffix id from its link ("of the Eagle"), absent on an
-- item without one; and each member's `talents` on WoW: Forever, [[definitionID, rank], ...] from
-- the game's trait tree, only the talents with a rank, sorted by id (see talentsFor() below). Both
-- absent when unknown: a reader from before never looks at them. Also within 17, each member's
-- `addonOnAccount`: true when a character of their alt group runs GuildOS, false when none does as far as this
-- client knows (a reader from before treats false as saying nothing; guildos-web PR #690 clears it). Also within 17,
-- `gameCalendar` on WoW: Forever: the guild's events in the game's own calendar as the exporting player sees them,
-- and who answered each (specs/game-calendar-export/spec.md; Modules/CalendarSnapshot.lua). Absent until the game's
-- calendar was read on this client; a reader from before never looks at it. Also within 17, each session encounter's
-- `loot`: the ids of what the boss's loot window held at that kill (Uncommon and up, awarded or not; the site's #1081,
-- WoW: Forever's loot table from GuildOS users' drops). Items only, never who looted; absent when no loot window of
-- that kill was read, so a reader from before never looks at it.
-- 18 adds the transmog to a gear entry: `appearance`, the source id the slot shows instead of the item's own look,
-- or `hidden` (issue #201, the site's #227). Both absent with no transmog, on TBC Anniversary and from a member whose
-- addon predates it.
local PAYLOAD_VERSION = 18

----------------------------------------------------------------------
-- JSON encoding
--
-- The addon ships a JSON *decoder* (SoftRes imports Gargul strings) but
-- has never needed an encoder. This one only has to handle what we build
-- below: strings, finite numbers, booleans, arrays and maps.
----------------------------------------------------------------------
local ESCAPES = {
    ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b",
    ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t",
}

local find = string.find
local function jsonString(s)
    s = tostring(s)
    -- Most strings need no escape: written as they are (the export of a big guild writes a hundred thousand).
    if not find(s, '[%c"\\]') then return '"' .. s .. '"' end
    -- Control characters have to go out as \u00XX or the decoder rejects them.
    -- Player-authored text reaches this function, so it cannot be trusted.
    local out = s:gsub('[%c"\\]', function(c)
        return ESCAPES[c] or string.format("\\u%04x", c:byte())
    end)
    return '"' .. out .. '"'
end

local function jsonNumber(n)
    if n ~= n or n == math.huge or n == -math.huge then return "0" end
    -- Integers must not go out as "5.0": the web side reads counts and ids.
    -- "%.0f", not "%d": "%d" goes through a C long, 32 bits on Windows, where a time past 2038 (the
    -- receipt's, up to 2^32 - 1) would come out negative; every whole double is written exactly.
    if n == math.floor(n) then return string.format("%.0f", n) end
    return string.format("%.4g", n)
end

local encode

-- `t`'s keys in the order of their text. All strings (nearly every map here) sort as they are: the same order
-- as by tostring, without a Lua call per comparison.
local function byText(a, b) return tostring(a) < tostring(b) end
local function sortedKeys(t)
    local keys, plain = {}, true
    for k in pairs(t) do
        keys[#keys + 1] = k
        if plain and type(k) ~= "string" then plain = false end
    end
    if plain then table.sort(keys) else table.sort(keys, byText) end
    return keys
end

-- An empty Lua table is ambiguous — it is both {} and []. Every empty
-- collection we emit is a list, so that is the default; a map is only
-- produced when there is at least one key.
local function isArray(t)
    return t[1] ~= nil or next(t) == nil
end

-- Written into one buffer and joined once (the 2.15.1 reload spike: the logout frame encodes the whole export, and
-- the strings each level of a nested table made and joined again were about half of it).
local concat = table.concat
-- The warm-up's pace (see "The export kept ready" below), set while a warm-up step runs: `spend(n)` yields once the
-- frame's units, or its time (WARM_MS), are spent; `phase` names the part of the export being made (/gos debug spikes).
local spend
local phase = "start"
-- Every ENCODE_TICK values written, a big JSON value lets the warm-up's frame end (2.16.1-perf4: one value written in
-- one go, a whole field of the export, held a frame for seconds on a big guild).
local ENCODE_TICK = 2048
local encodeTicks = 0
local warmBuf = {}      -- the warm-up's, let go when it ends
local keyJson = {}      -- [a map's key] = its JSON with the colon: a few hundred names, written a hundred thousand times
local function encodeInto(buf, n, v)
    local t = type(v)
    if spend then
        encodeTicks = encodeTicks + 1
        if encodeTicks >= ENCODE_TICK then encodeTicks = 0; spend(0) end
    end
    if v == nil then n = n + 1; buf[n] = "null"; return n end
    if t == "boolean" then n = n + 1; buf[n] = v and "true" or "false"; return n end
    if t == "number" then n = n + 1; buf[n] = jsonNumber(v); return n end
    if t == "string" then n = n + 1; buf[n] = jsonString(v); return n end
    if t ~= "table" then n = n + 1; buf[n] = jsonString(tostring(v)); return n end
    if isArray(v) then
        n = n + 1; buf[n] = "["
        for i = 1, #v do
            if i > 1 then n = n + 1; buf[n] = "," end
            n = encodeInto(buf, n, v[i])
        end
        n = n + 1; buf[n] = "]"
        return n
    end
    -- Sorted keys so the same roster always produces the same string, which
    -- makes "did anything actually change?" answerable by comparison.
    local keys = sortedKeys(v)
    n = n + 1; buf[n] = "{"
    for i = 1, #keys do
        local k = keys[i]
        if i > 1 then n = n + 1; buf[n] = "," end
        local kj = keyJson[k]
        if not kj then
            kj = jsonString(k) .. ":"
            if spend then keyJson[k] = kj end
        end
        n = n + 1; buf[n] = kj
        n = encodeInto(buf, n, v[k])
    end
    n = n + 1; buf[n] = "}"
    return n
end

encode = function(v)
    local t = type(v)
    if v == nil then return "null" end
    if t == "boolean" then return v and "true" or "false" end
    if t == "number" then return jsonNumber(v) end
    if t == "string" then return jsonString(v) end
    if t ~= "table" then return jsonString(tostring(v)) end
    -- The warm-up (its own coroutine, one at a time) writes every value into one buffer (#752).
    local buf = spend and warmBuf or {}
    local n = encodeInto(buf, 0, v)
    return concat(buf, "", 1, n)
end

Companion.EncodeJson = encode

-- `work(n)` says n units of work were done, and inside the warm-up's coroutine yields once the frame's units or time
-- are spent. Anywhere else it does nothing. `partAt(name)`: the export's next part starts, a place to end the frame.
local function work(n)
    if spend then spend(n) end
end
local function partAt(name)
    -- Only in the warm-up: a build outside it (the Web panel's count) leaves the warm-up's label alone.
    if spend then phase = name; spend(0) end
end

----------------------------------------------------------------------
-- Per-member pieces
----------------------------------------------------------------------

-- Slots where a missing enchant is a real problem in this game. Same list and
-- the same question the audit panel asks — one source, so the site and the
-- in-game audit can never disagree about who is missing what.
local function enchantSummary(gear)
    if not gear then return nil end
    local audit = GuildOS.GearAudit
    local slots = audit and audit:GetEnchantableSlots()
    if not slots then return nil end

    local missing, checked = {}, 0
    for _, slotId in ipairs(slots) do
        local item = gear[slotId]
        -- Only an equipped slot can be missing an enchant. An empty slot is a
        -- different problem and saying "unenchanted" about it would be wrong. On
        -- retail an off hand that is a shield or a frill takes none (issue #182).
        if audit:NeedsEnchant(slotId, item) then
            checked = checked + 1
            if not (item.enchantId and item.enchantId > 0) then
                missing[#missing + 1] = GuildOS.SlotNames[slotId] or ("Slot " .. slotId)
            end
        end
    end
    if checked == 0 then return nil end
    return { checked = checked, missing = missing }
end

-- Every equipped slot, as a DENSE list rather than a map keyed by slot id.
--
-- The JSON encoder in this file is hand-written, and a Lua table with the keys 1, 2, 3,
-- 5 is a sparse array -- exactly what a simple encoder gets wrong. A list of entries
-- carrying their own slot has no holes in it.
--
-- The name rides along even though the id would be enough for a tooltip link: the
-- character page on the site is public, and a sheet that only becomes readable once
-- somebody else's script has loaded is not readable. Item names repeat across a guild,
-- so deflate charges very little for them.
local function gearFor(data)
    local gear = GuildOS:MemberGear(data)
    if not gear then return nil end

    local out = {}
    for _, slotInfo in ipairs(GuildOS.SlotIDs) do
        local item = gear[slotInfo.id]
        if item and item.id then
            local entry = {
                slot = slotInfo.id,
                id = item.id,
                name = item.name or "",
                quality = tonumber(item.quality) or 0,
                ilvl = tonumber(item.ilvl) or 0,
            }
            -- Absent, not zero: a slot with no enchant and a slot nobody read are
            -- different claims, and the site is built to tell them apart.
            if item.enchantId and item.enchantId > 0 then entry.enchant = item.enchantId end
            -- v17 (issue #399): the random suffix id, with its sign. Absent without one.
            local suffix = tonumber(item.suffix)
            if suffix and suffix ~= 0 and suffix == math.floor(suffix) then entry.suffix = suffix end
            if item.gems and #item.gems > 0 then
                local gems = {}
                for _, gem in ipairs(item.gems) do
                    local id = tonumber(gem.id or gem)
                    if id and id > 0 then gems[#gems + 1] = id end
                end
                if #gems > 0 then entry.gems = gems end
            end
            -- What the slot shows, when it is not the item (issue #201): the site draws this one.
            local transmog = item.transmog
            if transmog == true then
                entry.hidden = true
            elseif tonumber(transmog) and tonumber(transmog) > 0 then
                entry.appearance = tonumber(transmog)
            end
            out[#out + 1] = entry
        end
    end

    -- Nothing equipped at all is a client that has not looked yet, not a naked raider.
    if #out == 0 then return nil end
    return out
end

-- v17 (issue #399): the talents as [[definitionID, rank], ...], from the member's own client or an
-- inspect. Only whole positive pairs go out, at most TALENTS_MAX, sorted by id so the same tree is
-- always the same string; a record that holds anything else sends nothing rather than half a tree.
local TALENTS_MAX = 200
local function talentsFor(data)
    local list = data and data.talents
    if type(list) ~= "table" or #list == 0 or #list > TALENTS_MAX then return nil end
    local out = {}
    for i, pair in ipairs(list) do
        local id = type(pair) == "table" and tonumber(pair[1])
        local rank = type(pair) == "table" and tonumber(pair[2])
        if not (id and rank and id > 0 and rank > 0 and id == math.floor(id) and rank == math.floor(rank)) then
            return nil
        end
        out[i] = { id, rank }
    end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    return out
end

Companion.TalentsFor = talentsFor

local function attunementsFor(key)
    local out = {}
    if not GuildOS.AttunementTracker then return out end
    for _, a in ipairs(GuildOS.AttunementTracker:GetEffectiveAttunements(key)) do
        out[#out + 1] = {
            short = a.short,
            complete = a.complete and true or false,
            -- 0..1. A partial chain is the useful number: "Kara 7/9" is a
            -- different conversation from "Kara 0/9".
            progress = tonumber(a.progress) or (a.complete and 1 or 0),
        }
    end
    return out
end
-- Every attunement the tracker holds for a member, as it goes up: TBC's on Anniversary, Onyxia's on WoW: Forever
-- (`short = "Ony"`, Ricki): the same field and shape, so a reader from before takes it as it is.
Companion.AttunementsFor = attunementsFor

-- v7, WoW: Forever only: every profession line of a member by skill-line ID. For one whose
-- own addon reported it, the rank, max, specialization and every recipe they know (catalog
-- and extra IDs, sorted); for one known from the guild roster only, the line marked native.
-- Nil -- the key absent -- where the client has no profession model or no record of them,
-- and while a list is still on its way with no earlier one to stand in: the site keeps what
-- it had instead of learning that they know nothing.
local function craftingFor(key)
    local P = GuildOS.Professions
    local rec = P and P:Get(key)
    if not rec then return nil end
    local out = {}
    for line, e in pairs(rec.profs) do
        if rec.src == "native" then
            out[#out + 1] = { line = line, native = true }
        elseif not e.recipes and not e.stale then
            return nil
        else
            local recipes, extra = P.Lists(e)
            local ids = {}
            for _, id in ipairs(recipes) do ids[#ids + 1] = id end
            for _, id in ipairs(extra) do ids[#ids + 1] = id end
            table.sort(ids)
            out[#out + 1] = { line = line, rank = e.rank, max = e.max, spec = e.spec, recipes = ids }
        end
    end
    table.sort(out, function(a, b) return a.line < b.line end)
    return out
end

-- v14: the main an officer linked this character to, as `db.altLinks` holds it ([altKey] = mainKey,
-- officer-maintained and synced, keyed the way `key` is). Nil -- the key absent -- for a main, for
-- anybody nobody linked, and for a link to itself or anything that is not a key, which links nobody.
-- The officers' word (#449): AltSync's view without a member's own claims still waiting (AltAutoDetect:Overlay), so
-- the site sees the links every officer's client has, whoever exports. Taken once per payload (BuildPayload).
local exportLinks
local exportTotals   -- [core] = its count of nights, for one payload (RaidTracker:GetAttendance25ManPercent's `totals`)
local function officersLinks()
    if GuildOS.AltSync and GuildOS.AltSync.BaseView then return GuildOS.AltSync:BaseView() end
    return GuildOS.db.altLinks
end

local function mainOf(key)
    local links = exportLinks or GuildOS.db.altLinks
    local main = type(links) == "table" and links[key] or nil
    if type(main) ~= "string" or main == "" or main == key then return nil end
    return main
end

-- The groups with a character running GuildOS, by the export's links (AltRoster:AddonCarriers), read once per
-- payload; nil outside one.
local exportCarriers
local function accountCarrier(key)
    local AR = GuildOS.AltRoster
    if not AR then return nil end
    local links = exportLinks or GuildOS.db.altLinks
    if type(links) ~= "table" then links = {} end
    if not exportCarriers then return AR:AddonCarrier(key, nil, links, GuildOS.db.members or {}) end
    return AR:AddonCarrier(key, exportCarriers, links, GuildOS.db.members or {})
end

local function professionsFor(data)
    local out = {}
    for _, p in ipairs(data.professions or {}) do
        -- A profession known from the guild roster only has no rank: nothing to export (issue #31).
        if p.name and tonumber(p.rank) then out[#out + 1] = { name = p.name, rank = tonumber(p.rank) } end
    end
    return out
end

----------------------------------------------------------------------
-- Nights
--
-- RaidTracker has recorded these since long before the site could receive
-- them: encounters, five-minute snapshots, who was in the group, whether they
-- were online, whether they had consumables. This is the first time any of it
-- leaves the game.
--
-- The roll-up happens here rather than on the site because the addon holds
-- presence per *snapshot*: a four-hour night with 25 people is over a thousand
-- entries, and `{ snapshots, first, last, offline, consumes }` per person says
-- everything those screens ask while being an order of magnitude smaller. The
-- person's count against the session's is the fraction of the night they were
-- there, which is partial attendance without the whole timeline.
----------------------------------------------------------------------
-- The snapshots themselves go once a night has ended (audit R5): RaidTracker:RollUp reads them while a
-- session has them, else the roll-up kept in their place, and either says the same.
local function sessionRollUp(session)
    local RT = GuildOS.RaidTracker
    return RT and RT.RollUp and RT:RollUp(session) or { n = 0, people = {} }
end

local function rollUpPlayers(session, startTime)
    local seen = {}
    for key, r in pairs(sessionRollUp(session).people or {}) do
        -- Both flags are "at least once". Someone who dropped for one
        -- snapshot dropped; someone who had a flask for one had one.
        -- The count as well as the flag (`chits`), because the attendance penalty is a
        -- ratio: `RaidTracker:NightScore` docks the score when
        -- consumables show up in under half the snapshots that saw the person.
        -- "At least once" cannot answer that, so the site could never arrive at
        -- the same number the game shows. A snapshot whose consumables retail could
        -- not read (nil) counts as the addon counts it, for the player (issue #187).
        seen[key] = { key = key, snapshots = r.n or 0, first = r.first or 0, last = r.last or 0,
                      offline = r.offline and true or false, consumes = r.consumes and true or false,
                      chits = r.chits }
    end

    -- Whoever the session knows was there but no snapshot ever caught.
    --
    -- Snapshots do not travel between officers, and the broadcast says so in as many
    -- words: it carries `players`, the encounters and the already-computed attendance,
    -- and leaves the frames behind. So an officer who received a night from a peer
    -- holds everyone who was there and evidence of none of them, and a night the two
    -- clients merged holds one officer's frames and both officers' people.
    --
    -- Emitting only what the frames saw is how the site ended up with three of five
    -- nights empty and a roster split between perfect and terrible, while the game
    -- showed a sane number for the same guild — the addon's own rule reads
    -- `session.players`, which survives the broadcast, and this did not.
    --
    -- `snapshots = 0` is the entire signal, and it needs no field of its own: it says
    -- "in the group, never in a frame". The addon's late and left-early guards check
    -- membership of the first and last frame, so with no frame to check they do not
    -- fire, and the site reads the zero the same way.
    for key in pairs(session.players or {}) do
        if not seen[key] then
            local at = tonumber(startTime) or tonumber(session.startTime) or 0
            seen[key] = { key = key, snapshots = 0, first = at, last = at,
                          offline = false, consumes = false }
        end
    end

    local out = {}
    for _, p in pairs(seen) do out[#out + 1] = p end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

----------------------------------------------------------------------
-- What each core docks from a perfect night.
--
-- Attendance is a score, not a count: a lockout is worth 100 and arriving late,
-- leaving early or raiding dry each take a bite out of it. The weights are per
-- core and an officer can change them, so the site cannot assume 10/10/10 and
-- still promise the same number the game shows.
--
-- Current config, not a stamp on each session: the addon recomputes its whole
-- history with today's weights every time it rebuilds, and freezing them per
-- night would make the two drift the moment somebody edited a core.
----------------------------------------------------------------------
--
-- With them, the officers' stamps (#487): `attendanceRulesAt`, keyed like `attendanceRules`, and in each
-- tag by the same weight names, the stamp (server seconds) of each weight that has one, for the site's
-- merge per weight (guildos-web #899/#900/#904). A weight's stamp is the one of the scope it is read from
-- (CoreManager:GetPenaltyStamps): a core's own weight, and the guild's tag's, as a plain number; one a
-- core inherits from the guild's as `{ at = s, inherited = true }`, which the site never lets beat a
-- core's own. A default, or a weight nobody stamped, has none and goes through the site's unstamped merge,
-- which never lets this client's defaults replace a guild's own.
-- A tag with no stamped weight is left out, and with none at all there is no map.
local STAMP_NAMES = { LATE = "late", LEFT_EARLY = "early", NO_CONSUMES = "dry" }
local function attendanceRules(sessions)
    local CM = GuildOS.CoreManager
    if not CM then return nil end
    local rules, stamps, any, stamped = {}, {}, false, false
    local seen = {}
    for _, s in ipairs(sessions or {}) do
        local tag = s.groupTag or ""
        if not seen[tag] then
            seen[tag] = true
            local p = CM:GetPenalties(tag)
            rules[tag] = { late = p.LATE, early = p.LEFT_EARLY, dry = p.NO_CONSUMES }
            any = true
            local at, inherited
            if CM.GetPenaltyStamps then at, inherited = CM:GetPenaltyStamps(tag) end
            for key, name in pairs(STAMP_NAMES) do
                local t = type(at) == "table" and tonumber(at[key])
                if t and t >= 1 and t < math.huge then
                    t = math.floor(t)
                    stamps[tag] = stamps[tag] or {}
                    -- Read from the guild's: under the guild's stamp, and said so (F1, guildos-web #904).
                    if type(inherited) == "table" and inherited[key] then t = { at = t, inherited = true } end
                    stamps[tag][name] = t
                    stamped = true
                end
            end
        end
    end
    if not any then return nil end
    return rules, stamped and stamps or nil
end

local function guildRaidFlag(session)
    if session.isGuildRaid == false then return false end
    return nil
end

-- What the boss dropped at this kill (RaidTracker:OnLootOpened, the site's #1081): the item ids its loot
-- window showed, sorted, at most DROPS_MAX. Absent when nobody's loot window was read: never an empty list.
local DROPS_MAX = 40
local function dropsOf(e)
    if not e.success or type(e.loot) ~= "table" then return nil end
    local out = {}
    for _, id in ipairs(e.loot) do
        id = tonumber(id)
        if id and id > 0 and id == math.floor(id) and #out < DROPS_MAX then out[#out + 1] = id end
    end
    return #out > 0 and out or nil
end

local function raidSessions()
    local db = GuildOS.db and GuildOS.db.raidTracker
    if not db then return nil, nil end

    local sessions = {}
    for id, s in pairs(db.sessions or {}) do
        work(Companion.SESSION_UNITS)
        local startTime = tonumber(s.startTime) or tonumber(id) or 0
        if startTime > 0 then
            local encounters = {}
            for _, e in ipairs(s.encounters or {}) do
                encounters[#encounters + 1] = {
                    id = tonumber(e.id) or 0,
                    name = e.name or "",
                    start = math.floor(tonumber(e.startTime) or 0),
                    -- Absent, not zero: a night that ended mid-pull has no end
                    -- and no verdict, which is different from a wipe.
                    ["end"] = e.endTime and math.floor(e.endTime) or nil,
                    success = e.success,
                    loot = dropsOf(e),
                }
            end
            sessions[#sessions + 1] = {
                id = math.floor(tonumber(id) or startTime),
                groupTag = s.groupTag or "",
                -- The planned raid this night was stamped with when it started, so the
                -- site does not have to guess from an instance name and a clock. Absent
                -- for a night nobody planned, which is most of them.
                raidId = type(s.raidId) == "string" and s.raidId ~= "" and s.raidId or nil,
                instanceID = tonumber(s.instanceID) or 0,
                -- The raid's size as the game gave it on the way in: on WoW: Forever, 10 and up
                -- is what counts for attendance (issues #90, #321). Absent for a night recorded before.
                size = tonumber(s.size),
                -- Retail's difficulty, 14, 15 or 16: Normal and Heroic the same week are two
                -- lockouts (issue #182). Absent everywhere else, where a session never has one.
                difficulty = tonumber(s.difficulty),
                -- Only when false, mirroring the addon's own `isGuildRaid ~= false`:
                -- every session recorded before the flag existed is a guild raid, and
                -- absent has to keep meaning that on the far side too. Attendance
                -- ignores the ones marked false, so without this the site would count
                -- somebody's pug alt run against the guild's roster.
                --
                -- Spelled out rather than `x and false or nil`, which is the Lua trap
                -- that cannot ever yield false and would have shipped every alt run as
                -- a guild raid.
                guildRaid = guildRaidFlag(s),
                name = s.name or "",
                startTime = math.floor(startTime),
                endTime = s.endTime and math.floor(s.endTime) or nil,
                -- The denominator every player's count is read against.
                snapshots = sessionRollUp(s).n or 0,
                encounters = encounters,
                players = rollUpPlayers(s, startTime),
            }
        end
    end
    table.sort(sessions, function(a, b) return a.startTime < b.startTime end)

    -- Tombstones travel as a list of ids. Without them a night an officer
    -- deleted here comes back from another officer's export, forever.
    local deleted = {}
    for id in pairs(db.deletedSessions or {}) do
        local n = tonumber(id)
        if n then deleted[#deleted + 1] = math.floor(n) end
    end
    table.sort(deleted)

    return sessions, deleted
end
Companion._RaidSessions = raidSessions   -- the nights as they go up (tests)

----------------------------------------------------------------------
-- The switch
--
-- Everything of the guild's that crosses between the game and the site goes
-- through here — this export today, roster import tomorrow. Guarding the module
-- rather than each caller means a new entry point cannot forget to ask.
--
-- Off by default. The payload carries the whole guild's gear, attunements and
-- attendance, and a guild that does not use the site should not have that one
-- mistyped command away. The one thing that does not ask is BuildSelf, which
-- carries none of that; it says why.
----------------------------------------------------------------------
function Companion:IsEnabled()
    return GuildOS:GetSetting("companion") == true
end

function Companion:SetEnabled(on)
    local was = self:IsEnabled()
    GuildOS:SetSetting("companion", on and true or false)
    GuildOS:SetSetting("companionAsked", true)   -- somebody chose: the login question is answered (CompanionAsk)
    if (on and true or false) ~= was then self:_Switched(on and true or false) end
end

-- Why this client publishes nothing, or nil when it may. A retail guild's world on the site is its
-- region, and a region the site has none for (China, a test client) is refused here rather than at
-- the site's door, where nobody in game would read why (issue #182). Build returns it as its error;
-- the Web panel shows it.
function Companion:Refused()
    if not GuildOS.Client.isRetail or GuildOS.Compat.Region() then return nil end
    return L["guildos.me takes no guild from this client's region: nothing is published."]
end

-- Why no export will come however long the player waits: no guild, or refused. nil when one can.
function Companion:Blocked()
    if not GetGuildInfo("player") then return L["You are not in a guild."] end
    return self:Refused()
end

----------------------------------------------------------------------
-- Payload
----------------------------------------------------------------------
-- A field newer than the client that tested it: if it fails it is left out, and goes to
-- /guildos errors. The roster, the raids and the loot still go up (issue #232).
local function optional(what, fn, ...)
    local ok, value = pcall(fn, ...)
    if ok then return value end
    GuildOS:RecordError("export " .. what .. ": " .. tostring(value))
    return nil
end

-- One person's line. The one place it is built, so the export and the character's own pack
-- can never tell the site two different things about somebody.
--
-- Everybody on the guild roster, including whoever has never published.
--
-- This used to send only clients that had synced, and the reason was
-- sound: a row built from the guild roster alone carries a level and a
-- class and nothing the site cannot already guess, and it would look
-- confirmed while being nothing of the sort.
--
-- What that cost only became visible against real data. One guild
-- published 34 members and 48 different people were recorded raiding,
-- overlapping by five — and the site had no way to tell "our member who
-- has not installed it" from "somebody who is not in the guild". Those
-- are different conversations, and both were invisible.
--
-- `lastUpdate = 0` carries it, the same trick as `snapshots = 0`: a value
-- that already exists saying one more thing, with no field of its own.
-- The site marks those rows, and that mark is the condition for sending
-- them at all — without it this recreates exactly what the filter avoided.
local function memberLine(key, short, classFile, level, rankName, rankIndex)
    -- Nothing published means no record at all, so everything below reads
    -- through an empty table rather than guarding each field.
    local data = GuildOS.db.members[key] or {}
    -- Each core's count of nights, kept across the payload's lines (counting walks every session: a guild of a
    -- thousand asked it a thousand times, a quarter of the /reload's logout frame).
    local att = GuildOS.RaidTracker
        and GuildOS.RaidTracker:GetAttendance25ManPercent(key, nil, exportTotals) or 0
    -- Absent, not [], for a client that published without a skill-line API (issue #10).
    -- A row that never published, and every Anniversary record, keeps its list.
    local professions = professionsFor(data)
    if (tonumber(data.lastUpdate) or 0) > 0 and data.professions == nil then professions = nil end

    return {
        key = key,
        -- Name, class, level and rank come from the guild roster, so they are
        -- known for everybody. Everything after them comes from the person's
        -- own client and is absent until it has spoken.
        name = short,
        class = classFile or "",
        race = data.race or "",
        level = level or 0,
        rank = rankName or "",
        rankIndex = rankIndex or 0,
        avgIlvl = math.floor(tonumber(data.avgIlvl) or 0),
        lastUpdate = math.floor(tonumber(data.lastUpdate) or 0),
        spec = not (GuildOS.SpecChecker and GuildOS.SpecChecker.IsEmptyReading(data.spec)) and data.spec or nil,   -- #651
        prefRoles = data.prefRoles or {},
        professions = professions,
        attunements = attunementsFor(key),
        att25 = tonumber(att) or 0,
        enchants = enchantSummary(GuildOS:MemberGear(data)),
        -- v5. Absent for anybody whose client has never published, which is
        -- most of a guild's roster and is the honest answer for them.
        gear = gearFor(data),
        -- v17 (issue #399), WoW: Forever. Absent until the member's client, or an inspect, read a tree.
        talents = talentsFor(data),
        sex = data.sex,
        raceToken = data.raceToken,
        crafting = craftingFor(key),
        -- v8. Absent until the member has sat in a barber's chair with the addon.
        look = type(data.look) == "table" and data.look or nil,
        -- v12. Only ever true: absent is "name me" (issue #205).
        feedOptOut = data.feedOptOut == true or nil,
        -- v12, WoW: Forever: when they say they joined, their own claim only (issue #208).
        joinedAt = GuildOS.Founding and GuildOS:IsFeatureEnabled("founding") and GuildOS.Founding:JoinedAtOf(key) or nil,
        -- v14 (issue #251): whose alt this is, the main's key; absent for everybody else.
        main = mainOf(key),
        -- Within 17: true when a character of this member's alt group runs GuildOS, this one or another
        -- (`lastUpdate` above stays this character's own): the site counts the account as having the addon.
        -- False when no character of the group runs it as far as this client knows, so the site can clear a member
        -- who uninstalled it everywhere (guildos-web #690; a reader from before treats false as saying nothing).
        addonOnAccount = accountCarrier(key) and true or false,
    }
end

-- What every string says about itself: which guild, which game, who wrote it and when. The site
-- picks the guild and refuses the wrong game from these, whichever string it was handed.
local function envelope(guildName, count, members)
    local retail = GuildOS.Client.isRetail
    -- The guild's realm: on retail its home realm, never the exporter's, so officers on two connected
    -- realms publish one guild (issue #182). Elsewhere this client's, as it always was.
    local guildRealm = retail and GuildOS:GuildRealm() or GuildOS:GetClientRealm()
    return {
        fmt = FMT,
        v = PAYLOAD_VERSION,
        guildKey = GuildOS:GetPlayerKey(guildName, guildRealm), -- same rule: "Guild-Realm", or the name alone
        guildName = guildName,
        realm = guildRealm,
        -- The client, not a guess about it: TBC Anniversary and retail are recognised positively
        -- and everything else is Forever (ADR-0026).
        game = GuildOS.Client.isAnniversary and "ANNIVERSARY" or retail and "RETAIL" or "FOREVER",
        -- Retail only: the same realm name is two realms in two regions (issue #182).
        region = retail and GuildOS.Compat.Region() or nil,
        exportedAt = math.floor(time()),
        exportedBy = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName()),
        addonVersion = GuildOS.VERSION or "0",
        count = count,
        members = members,
    }
end

----------------------------------------------------------------------
-- The loot book (v15, issue #295, the site's #460): what the guild's loot runs on, beyond the history.
--
--   lootBook = {
--     points    = { complete = true,  pools = { { core, tag?, mode, at, standings = { {key,name,class,current,earned,spent} } } } },
--     wishlists = { complete = false, lists = { { key, name, class, items = { {itemId, order, offspec?} } } } },
--                   (this account's own characters' lists even when emptied, so a clear reaches the site)
--     prios     = { complete = true,  items = { { itemId, order = { name, ... } } } },
--     reserves  = { complete = true,  source, listId, at, items = { {itemId, name, class?, note?, plusOnes, hard?} } },
--     tmb       = { complete = true,  pools = { { core, tag?, entries = { {player, item, priority} } } } },
--   }
--
-- Each set is its own optional(): one that fails is left out and the rest goes up (#232). A set whose
-- module is off is absent, never empty: absent tells the site nothing, empty tells it the set was
-- cleared. `complete` says whether what is missing from the set may be read as gone: this client holds
-- every pool, the officers' whole priority list and the whole reserve import, but only the wishlists it
-- has heard. `core` is "" for the guild's own pool, `tag` the site's core when the game core is one.
-- `at` is the record's own time where the game keeps one (the newest points entry, the reserve
-- import); the site takes the export's time for the rest.
----------------------------------------------------------------------
local BOOK_MAX = { standings = 1000, lists = 300, items = 60, prios = 600, reserves = 1500, tmb = 1500 }

local function keyOf(name)
    if GuildOS.Points then return GuildOS.Points:KeyOf(name) end
    return GuildOS:GetPlayerKey(name, GetRealmName())
end

local function clip(s, n) return tostring(s or ""):sub(1, n) end

local function pointsPool(core, tag, pool)
    local at, standings = 0, {}
    for _, e in ipairs(pool.log or {}) do
        local ts = tonumber(e.ts) or 0
        if ts > at then at = ts end
    end
    local P = GuildOS.Points
    for key, s in pairs(pool.standings or {}) do
        if #standings >= BOOK_MAX.standings then break end
        -- A key no player has (a "*" typed as everyone, 2.16.14) never reaches the site.
        if not (P and P.IsName) or P.IsName(key) then standings[#standings + 1] = {
            key = key, name = s.name or key, class = s.class or "",
            current = tonumber(s.current) or 0, earned = tonumber(s.earned) or 0, spent = tonumber(s.spent) or 0,
        } end
    end
    table.sort(standings, function(a, b) return a.key < b.key end)
    -- The mode in force over the pool (#672): EPGP while the rule in force orders by EP / GP, even with the pool
    -- saved in DKP (Points:GetMode, #661); the saved one where that cannot be read.
    local mode = pool.mode or "dkp"
    if P and P.GetMode then
        local ok, m = pcall(P.GetMode, P, core)
        if ok and (m == "dkp" or m == "epgp") and mode ~= "council" then mode = m end
    end
    return { core = core, tag = tag, mode = mode, at = math.floor(at), standings = standings }
end

local function corePools(each)
    local names = {}
    for name in pairs(GuildOS.db.cores or {}) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local core = GuildOS.db.cores[name]
        if type(core) == "table" then each(name, core.discordTag, core) end
    end
end

function Companion:BookPoints()
    local pools = {}
    if GuildOS.db.points then pools[1] = pointsPool("", nil, GuildOS.db.points) end
    corePools(function(name, tag, core)
        if type(core.points) == "table" then pools[#pools + 1] = pointsPool(name, tag, core.points) end
    end)
    return { complete = true, pools = pools }
end

local function wishItems(list)
    local items = {}
    for _, e in ipairs(list or {}) do
        local id = tonumber(e.itemId)
        if id and id > 0 and #items < BOOK_MAX.items then
            items[#items + 1] = { itemId = id, order = tonumber(e.order) or (#items + 1), offspec = e.isOffspec and true or nil }
        end
    end
    table.sort(items, function(a, b) return a.order < b.order end)
    return items
end

function Companion:BookWishlists()
    local byKey = {}
    -- What this client heard from the guild, then this account's own characters over it.
    for _, entry in pairs(GuildOS.db.guildWishlists or {}) do
        if type(entry) == "table" and type(entry.name) == "string" and entry.name ~= "" then
            local key = keyOf(entry.name)
            if key then byKey[key] = { key = key, name = entry.name, class = entry.class or "", items = wishItems(entry.wishlist) } end
        end
    end
    -- My own go up even emptied: that is how the site hears a list was cleared. Heard ones only with items.
    for key, list in pairs(GuildOS.db.wishlists or {}) do
        local member = GuildOS.db.members and GuildOS.db.members[key]
        byKey[key] = {
            key = key, name = member and member.name or key,
            class = member and member.class or "", items = wishItems(list), own = true,
        }
    end
    local lists = {}
    for _, l in pairs(byKey) do
        if #l.items > 0 or l.own then
            l.own = nil
            lists[#lists + 1] = l
        end
    end
    table.sort(lists, function(a, b) return a.key < b.key end)
    while #lists > BOOK_MAX.lists do lists[#lists] = nil end
    return { complete = false, lists = lists }
end

function Companion:BookPrios()
    local items = {}
    for itemId, list in pairs(GuildOS.db.lootPrios or {}) do
        local id = tonumber(itemId)
        if id and id > 0 and type(list) == "table" then
            local ranked = {}
            for _, e in ipairs(list) do
                if type(e) == "table" and type(e.name) == "string" and e.name ~= "" then ranked[#ranked + 1] = e end
            end
            table.sort(ranked, function(a, b) return (tonumber(a.order) or 99) < (tonumber(b.order) or 99) end)
            local order = {}
            for i, e in ipairs(ranked) do order[i] = clip(e.name, 64) end
            if #order > 0 then items[#items + 1] = { itemId = id, order = order } end
        end
    end
    table.sort(items, function(a, b) return a.itemId < b.itemId end)
    while #items > BOOK_MAX.prios do items[#items] = nil end
    return { complete = true, items = items }
end

function Companion:BookReserves()
    local sr = GuildOS.db.softRes or {}
    local meta = sr.meta or {}
    local items = {}
    local ids = {}
    for itemId in pairs(sr.items or {}) do
        if tonumber(itemId) then ids[#ids + 1] = tonumber(itemId) end
    end
    table.sort(ids)
    for _, id in ipairs(ids) do
        for _, e in ipairs(sr.items[id] or sr.items[tostring(id)] or {}) do
            if #items < BOOK_MAX.reserves and type(e.name) == "string" and e.name ~= "" then
                items[#items + 1] = {
                    itemId = id, name = clip(e.name, 64), class = e.class ~= "" and e.class or nil,
                    note = e.note ~= "" and e.note and clip(e.note, 200) or nil,
                    plusOnes = tonumber(e.plusOnes) or 0, hard = e.hard and true or nil,
                }
            end
        end
    end
    return {
        complete = true, source = meta.source or "", listId = clip(meta.listId, 100),
        at = math.floor(tonumber(meta.importedAt) or 0), items = items,
    }
end

function Companion:BookTMB()
    local pools, total = {}, 0
    corePools(function(name, tag, core)
        local list = core.lootMaster and core.lootMaster.tmbList
        if type(list) ~= "table" then return end
        local entries = {}
        for _, e in ipairs(list) do
            if total < BOOK_MAX.tmb and type(e) == "table" and e.player and e.item then
                total = total + 1
                entries[#entries + 1] = { player = clip(e.player, 64), item = clip(e.item, 120), priority = tonumber(e.priority) or 1 }
            end
        end
        pools[#pools + 1] = { core = name, tag = tag, entries = entries }
    end)
    return { complete = true, pools = pools }
end

-- v16 (issue #313): which ranks are officers, as the guild chose it. Only with its stamp: a client that
-- never heard the guild's choice holds its own default, and saying it would overwrite a real choice on
-- the site with a guess. The stamp is the officers' own, so the site keeps the newest whichever
-- officer's upload lands last, as the clients do between themselves (Core's OnOfficerMaxRankSync).
local function officerRanks()
    local s = GuildOS.db and GuildOS.db.settings
    local max, at = s and s.officerMaxRank, s and tonumber(s.officerMaxRankAt)
    if type(max) ~= "number" or max ~= math.floor(max) or max < 0 or max > 9 then return nil end
    if not (at and at > 0 and at < math.huge) then return nil end
    return { max = max, at = math.floor(at) }
end

-- The loot book, each set behind its module's switch; nil when this client has none of them on.
-- GuildOS Lite (issue #480) never sends a guild-wide set empty: an empty set marked `complete` wipes or prunes the
-- record the site holds, and a fresh Lite (no migration, nothing heard yet) has nothing to say about it. Lite sends
-- only the pools that hold something, and leaves the set out while none does; the full addon is unchanged.
-- [field] = (list field, the field of each element that must not be empty), or the list alone.
local LITE_NEVER_EMPTY = {
    prios = { "items" }, reserves = { "items" },
    points = { "pools", "standings" }, tmb = { "pools", "entries" },
}

local function liteKeeps(field, v)
    local rule = LITE_NEVER_EMPTY[field]
    if not (GuildOS.IS_LITE and rule) then return v end
    local list = type(v) == "table" and v[rule[1]]
    if type(list) ~= "table" then return nil end
    if rule[2] then
        local kept = {}
        for _, e in ipairs(list) do
            if type(e) == "table" and type(e[rule[2]]) == "table" and #e[rule[2]] > 0 then kept[#kept + 1] = e end
        end
        v[rule[1]], list = kept, kept
    end
    return #list > 0 and v or nil
end

local function lootBook()
    local book, any = {}, false
    local function enabled(id) return GuildOS.IsFeatureEnabled ~= nil and GuildOS:IsFeatureEnabled(id) end
    local function put(field, on, fn)
        if not on then return end
        local v = optional("lootBook." .. field, fn, Companion)
        if v then v = liteKeeps(field, v) end
        if v then book[field] = v; any = true end
    end
    put("points", GuildOS.Points and enabled("dkp"), Companion.BookPoints)
    put("wishlists", GuildOS.Wishlist and enabled("wishlist"), Companion.BookWishlists)
    put("prios", GuildOS.Wishlist and enabled("wishlist"), Companion.BookPrios)
    put("reserves", GuildOS.SoftRes and enabled("loot"), Companion.BookReserves)
    put("tmb", GuildOS.CoreManager and enabled("loot"), Companion.BookTMB)
    return any and book or nil
end

-- The record of why an item was awarded (issue #336, the site's #517), as it goes up: `why` on a loot
-- entry. Written field by field from what the history keeps, so nothing but the shape below ever
-- leaves, whatever a saved file holds:
--   { v, rule, ruleAt, decidedBy, exception?, candidates = [ { name, answer, roll, bid, values? } ],
--     votes? = { anon, quorum, cast? = [ { by, for } ], tally? = { [name] = n } } }
-- An empty map is left out (this encoder writes an empty table as a list).
local WHY_MAX = 200             -- loot entries of one upload that carry a record
local WHY_CANDIDATES = 10
local WHY_VOTES = 40
local WHY_TEXT = 48             -- bytes of a name or a key in it: the site reads none longer (guildos-web#517)
local WHY_VALUES = 12           -- figures per candidate, the site's limit too

-- Cut to `max` bytes, never through the middle of a character.
local function cutText(v, max)
    local s = tostring(v or "")
    if #s <= max then return s end
    local cut = max
    while cut > 0 and s:byte(cut + 1) and s:byte(cut + 1) >= 128 and s:byte(cut + 1) < 192 do cut = cut - 1 end
    return s:sub(1, cut)
end

-- Cut to WHY_TEXT bytes, never through the middle of a character.
local function whyText(v)
    return cutText(v, WHY_TEXT)
end

local function whyNumber(v)
    local n = GuildOS.Finite(v)
    return n or 0
end

-- The keys of whoever held a moved award before (issue #681), at most MOVED_MAX of them; nil when none.
local MOVED_MAX = 5
local function movedFromOf(list)
    if type(list) ~= "table" then return nil end
    local out = {}
    for _, k in ipairs(list) do
        if type(k) == "string" and k ~= "" and #k <= 64 and #out < MOVED_MAX then out[#out + 1] = k end
    end
    return #out > 0 and out or nil
end

local function lootWhy(why)
    if type(why) ~= "table" then return nil end
    local out = {
        v = whyNumber(why.v), rule = whyText(why.rule), ruleAt = math.floor(whyNumber(why.ruleAt)),
        decidedBy = whyText(why.decidedBy), candidates = {},
    }
    if type(why.exception) == "string" and why.exception ~= "" then out.exception = whyText(why.exception) end
    for _, c in ipairs(type(why.candidates) == "table" and why.candidates or {}) do
        if type(c) == "table" and #out.candidates < WHY_CANDIDATES then
            local cand = { name = whyText(c.name), answer = whyText(c.answer), roll = whyNumber(c.roll), bid = whyNumber(c.bid) }
            -- What the candidate clicked, when a filter read it as another answer: only then.
            if type(c.asked) == "string" and c.asked ~= "" and c.asked ~= c.answer then cand.asked = whyText(c.asked) end
            local values, kept = nil, 0
            for k, v in pairs(type(c.values) == "table" and c.values or {}) do
                if type(k) == "string" and GuildOS.Finite(v) and kept < WHY_VALUES then
                    values = values or {}
                    values[whyText(k)] = whyNumber(v)
                    kept = kept + 1
                end
            end
            cand.values = values
            out.candidates[#out.candidates + 1] = cand
        end
    end
    local votes = why.votes
    if type(votes) == "table" then
        local v = { anon = votes.anon == true, quorum = math.floor(whyNumber(votes.quorum)) }
        if not v.anon then
            v.cast = {}
            for _, vote in ipairs(type(votes.cast) == "table" and votes.cast or {}) do
                if type(vote) == "table" and #v.cast < WHY_VOTES then
                    v.cast[#v.cast + 1] = { by = whyText(vote.by), ["for"] = whyText(vote["for"]) }
                end
            end
        end
        local tally
        for name, n in pairs(type(votes.tally) == "table" and votes.tally or {}) do
            if type(name) == "string" and GuildOS.Finite(n) then
                tally = tally or {}
                tally[whyText(name)] = math.floor(whyNumber(n))
            end
        end
        v.tally = tally
        out.votes = v
    end
    return out
end
Companion.LootWhy = lootWhy

-- The receipt of the cores (issue #347, the site's #519): what this client has of each core, so the site
-- can say "in the game: 19 of 20, 2 h ago" and show the difference both ways, changing nothing itself.
--   coreReceipt = { at, linkedAt, cores = [ { tag, name, size, members, fromDiscord, guests = [name], guestInfo?, importedAt } ] }
-- `guestInfo` (the guests' details for the site's core page, absent with no guest) is read by guildos-web's
-- `cleanReceipt` from the site's core-guests change on; a site from before refuses the receipt whole.
-- `linkedAt` is when this client last imported a GOSCORE1 for the guild (0: never); `tag` is "" and
-- `importedAt` 0 for a core only in the game. Every figure a whole number, held to RECEIPT_INT: the site's
-- decoder and this addon's read plain integers, never an exponent.
local RECEIPT_CORES = 50
local RECEIPT_GUESTS = 40
local RECEIPT_TEXT = 48          -- bytes of a core's name or a guest's
local RECEIPT_TAG = 40           -- bytes of a core's tag
local RECEIPT_SIZE = 40          -- the largest raid size the site reads
local RECEIPT_MEMBERS = 1000     -- the most members one core is said to hold
-- The largest figure written: 2^32 - 1, a time until 2106. The site reads up to it (guildos-web
-- lib/core-receipt.ts CLOCK_MAX, site #519) and keeps the time as a timestamp, so nothing ends in 2038.
local RECEIPT_INT = 4294967295

local function receiptInt(v, max)
    local n = GuildOS.Finite(v) or 0
    return math.max(0, math.min(max or RECEIPT_INT, math.floor(n)))
end

-- A tag the site reads: its slug, lowercase words of letters and digits joined by "-".
local function receiptTag(tag)
    if tag == "" then return true end
    return #tag <= RECEIPT_TAG and tag:find("^[a-z0-9%-]+$") ~= nil and not tag:find("^%-") and not tag:find("%-$")
        and not tag:find("%-%-") and tag ~= "constructor" and tag ~= "prototype"
end

-- The night's guests of one core by the name the site shows (a list of names, no two alike): the name
-- each was added under, or, when two keys share it (a pug of another realm, retail's connected-realm
-- namesakes), the key with its realm for both. A name the site would refuse is left out and counted.
-- One guest as the site's core page shows them (`guestInfo`, the same order and names as `guests`): the
-- class and role, whether they stay past the night, when and by whom they were added, and, when an officer
-- asked the site to make them a member (CoreManager:PromoteGuest), when and by whom. A name the site would
-- refuse (`by`, `promoteBy`) is left out, never the guest.
local RECEIPT_ROLES = { tank = true, healer = true, mdps = true, rdps = true }
local function receiptWho(v)
    if type(v) ~= "string" then return nil end
    local who = cutText(v, RECEIPT_TEXT)
    if who == "" or GuildOS:NameProblem(who, RECEIPT_TEXT) then return nil end
    return who
end

local function guestInfoOf(rec, name)
    rec = type(rec) == "table" and rec or {}
    local cls = type(rec.class) == "string" and rec.class:find("^[A-Z_]+$") and #rec.class <= 20 and rec.class or "WARRIOR"
    local promoteAt = GuildOS.Finite(rec.promoteAt) and receiptInt(rec.promoteAt) or nil
    return {
        name = name, class = cls, role = RECEIPT_ROLES[rec.role] and rec.role or "rdps", stay = rec.stay == true,
        at = receiptInt(rec.at), by = receiptWho(rec.by),
        promoteAt = promoteAt, promoteBy = promoteAt and receiptWho(rec.promoteBy) or nil,
    }
end

local function receiptGuests(guestsOf)
    local shown, byName = {}, {}
    for key, rec in pairs(guestsOf) do
        if type(key) == "string" then
            local name = cutText(type(rec) == "table" and type(rec.name) == "string" and rec.name or "", RECEIPT_TEXT)
            if GuildOS:NameProblem(name, RECEIPT_TEXT) then name = key:match("^([^-]+)") or key end
            shown[key] = name
            byName[name] = (byName[name] or 0) + 1
        end
    end
    local keys = {}
    for key in pairs(shown) do keys[#keys + 1] = key end
    table.sort(keys)
    local out, seen, left, info = {}, {}, 0, {}
    for _, key in ipairs(keys) do
        local name = shown[key]
        if byName[name] > 1 then name = key end
        name = cutText(name, RECEIPT_TEXT)
        if GuildOS:NameProblem(name, RECEIPT_TEXT) or seen[name] then
            left = left + 1
        else
            seen[name] = true
            out[#out + 1] = name
            info[name] = guestInfoOf(guestsOf[key], name)
        end
    end
    table.sort(out)
    while #out > RECEIPT_GUESTS do table.remove(out) end
    local details = {}
    for i, name in ipairs(out) do details[i] = info[name] end
    return out, left, details
end

-- Never anything the site's door refuses (guildos-web lib/core-receipt.ts `cleanReceipt`, which reads the
-- receipt whole or drops it): a core whose name the site would refuse, or whose name cut to the site's
-- length is one already sent, and a guest the same, are left out, and /gos errors says how many.
local function coreReceipt()
    local cores = GuildOS.db.cores or {}
    local names = {}
    for name, core in pairs(cores) do
        if type(name) == "string" and type(core) == "table" then names[#names + 1] = name end
    end
    table.sort(names)
    local CM = GuildOS.CoreManager
    local out, sentNames, sentTags = {}, {}, {}
    local leftCores, leftGuests = 0, 0
    for _, name in ipairs(names) do
        if #out >= RECEIPT_CORES then break end
        local core = cores[name]
        local shown = cutText(name, RECEIPT_TEXT)
        local tag = type(core.discordTag) == "string" and core.discordTag or ""
        if GuildOS:NameProblem(shown, RECEIPT_TEXT) or sentNames[shown] or not receiptTag(tag) or (tag ~= "" and sentTags[tag]) then
            leftCores = leftCores + 1
        else
            sentNames[shown] = true
            if tag ~= "" then sentTags[tag] = true end
            local members, fromDiscord = 0, 0
            for _, rec in pairs(type(core.members) == "table" and core.members or {}) do
                members = members + 1
                if type(rec) == "table" and rec.src == "discord" then fromDiscord = fromDiscord + 1 end
            end
            local guests, left, guestInfo = receiptGuests(type(core.guests) == "table" and core.guests or {})
            leftGuests = leftGuests + left
            local size = CM and CM.GetRaidSize and CM:GetRaidSize(name) or core.raidSize
            members = receiptInt(members, RECEIPT_MEMBERS)
            out[#out + 1] = {
                tag = tag, name = shown, size = math.max(1, receiptInt(size, RECEIPT_SIZE)),
                members = members, fromDiscord = math.min(members, receiptInt(fromDiscord)), guests = guests,
                guestInfo = #guestInfo > 0 and guestInfo or nil,
                importedAt = tag ~= "" and receiptInt(core.importedAt) or 0,
            }
        end
    end
    if leftCores + leftGuests > 0 then
        GuildOS:RecordError(string.format("export coreReceipt: %d core(s) and %d guest(s) left out, named as the site refuses",
            leftCores, leftGuests))
    end
    local link = GuildOS.db.coreLink
    return {
        at = math.max(1, receiptInt(GetServerTime())),
        linkedAt = receiptInt(type(link) == "table" and link.importedAt),
        cores = out,
    }
end
Companion.CoreReceipt = coreReceipt

function Companion:BuildPayload()
    local guildName = GetGuildInfo("player")
    if not guildName then return nil, "not in a guild" end
    local refused = self:Refused()
    if refused then return nil, refused end
    local realm = GuildOS:GetClientRealm()
    local retail = GuildOS.Client.isRetail

    local members, count = {}, 0
    -- Who the roster shows online (guildos-web#1409, the bot's `/online`): positions in `members`, counted from 0.
    -- A list of its own, not a field on each line: who is online changes all evening, and a line that changes is a
    -- piece compressed again by the next warm-up; this list is one small piece.
    local onlineAt = {}
    exportLinks = officersLinks()
    exportCarriers = GuildOS.AltRoster and GuildOS.AltRoster:AddonCarriers(
        type(exportLinks) == "table" and exportLinks or {}, GuildOS.db.members or {}) or nil
    exportTotals = {}
    local links, carriers, totals = exportLinks, exportCarriers, exportTotals
    if spend then phase = "members" end
    local n = GetNumGuildMembers() or 0
    for i = 1, n do
        local fullName, rankName, rankIndex, level, _, _, _, _, online, _, classFile =
            GetGuildRosterInfo(i)
        if fullName then
            local short = fullName:match("^([^-]+)") or fullName
            local memberRealm = fullName:match("-(.+)$") or realm
            local key = GuildOS:GetPlayerKey(short, memberRealm)
            count = count + 1
            members[count] = memberLine(key, short, classFile, level, rankName, rankIndex)
            if online then onlineAt[#onlineAt + 1] = count - 1 end
            if spend then
                -- The warm-up's pause between two lines: another build in between left these unset.
                work(Companion.MEMBER_UNITS)
                exportLinks, exportCarriers, exportTotals = links, carriers, totals
            end
        end
    end
    exportLinks, exportCarriers, exportTotals = nil, nil, nil

    partAt("loot")
    local loot, whys = {}, 0
    if GuildOS.LootTracker then
        for _, e in ipairs(GuildOS.LootTracker:GetHistory(500) or {}) do
            -- The history stores an item link, not an id; the site wants the id
            -- so it can build its own tooltip link.
            local itemId = tonumber(e.itemId or (e.itemLink and e.itemLink:match("item:(%d+)"))) or 0
            -- Why it was awarded (issue #336, the site's #517): additive, absent on an entry that has
            -- none, and on every entry past the newest that may carry it. A record that cannot be
            -- written costs only itself.
            local why
            if e.why ~= nil and whys < WHY_MAX then
                why = optional("loot.why", lootWhy, e.why)
                if why then whys = whys + 1 end
            end
            loot[#loot + 1] = {
                why = why,
                playerKey = e.playerKey or "",
                player = e.player or "",
                itemId = itemId,
                itemName = e.itemName or "",
                quality = tonumber(e.quality) or 0,
                timestamp = math.floor(tonumber(e.timestamp) or 0),
                raid = e.raid or "",
                -- Who held it before an officer changed who got it (issue #681), oldest first: the site moves
                -- its row. Absent on an award never moved.
                movedFrom = movedFromOf(e.movedFrom),
            }
        end
    end

    partAt("raid nights")
    local sessions, deletedSessions = raidSessions()

    local payload = envelope(guildName, count, members)
    -- GuildOS Lite (issue #480): not from a guild database made this session, whose roster nobody has read whole
    -- before: the site marks as departed everyone a "complete" roster lacks.
    local liteFresh = GuildOS.IS_LITE and GuildOS.liteFreshDB
    payload.rosterComplete = not liteFresh and GuildOS:WholeRoster() and true or nil
    -- Absent when the roster showed nobody online (a roster not loaded yet): the site then keeps what it had.
    payload.online = #onlineAt > 0 and onlineAt or nil
    payload.loot = loot
    payload.sessions = sessions
    payload.deletedSessions = deletedSessions
    payload.attendanceRules, payload.attendanceRulesAt = attendanceRules(sessions)
    -- GuildOS Lite (issue #480): the penalties only with an officer's stamp. Unstamped they are the defaults (or a
    -- choice nobody stamped), and the site writes them over the guild's custom ones.
    if GuildOS.IS_LITE and not payload.attendanceRulesAt then payload.attendanceRules = nil end
    -- v12, WoW: Forever only: absent where the module does not exist (issue #205).
    partAt("journal")
    payload.journal = GuildOS.Journal and GuildOS:IsFeatureEnabled("journal")
        and optional("journal", GuildOS.Journal.ForExport, GuildOS.Journal) or nil
    -- v12: the guild's tabard as the game draws it, absent without one (issue #213). Not on TBC
    -- Anniversary, whose guilds the site's tabard contest is not for.
    payload.tabard = not GuildOS.Client.isAnniversary and optional("tabard", GuildOS.Compat.GuildTabard) or nil
    -- v12, WoW: Forever only: absent until the GM records it (issue #208).
    partAt("founding")
    payload.founding = GuildOS.Founding and GuildOS:IsFeatureEnabled("founding")
        and optional("founding", GuildOS.Founding.ForExport, GuildOS.Founding) or nil
    -- v12, WoW: Forever only (issue #206): only from a client that has heard the guild's choice,
    -- since an empty one tells the site the minimum was cleared — and with its stamp, so the site
    -- keeps the newest, whichever officer's upload lands last.
    payload.guildConfig = not GuildOS.Client.isAnniversary and not retail and GuildOS.Readiness
        and GuildOS.Readiness:MinIlvlKnown()
        and { readyMinIlvl = GuildOS.Readiness:GetMinIlvl(), readyMinIlvlAt = GuildOS.db.settings.readyMinIlvlAt } or nil
    -- v13 (specs/071, guildos#245): who asked to join and what was decided. Optional: a bug in it must
    -- never keep the roster, the raids and the loot from going up.
    partAt("join requests")
    payload.joinRequests = GuildOS.JoinRequests
        and optional("joinRequests", GuildOS.JoinRequests.ForExport, GuildOS.JoinRequests) or nil
    -- v15 (#295): points, wishlists, priorities, reserves and TMB lists. Never in the pack.
    partAt("loot book")
    payload.lootBook = lootBook()
    payload.officerRanks = officerRanks()
    -- Within 16 (#347): the cores as the game has them. Never in the pack.
    partAt("core receipt")
    payload.coreReceipt = GuildOS.IsFeatureEnabled ~= nil and GuildOS:IsFeatureEnabled("raids")
        and optional("coreReceipt", Companion.CoreReceipt) or nil
    -- Within 17 (#402, the site's specs/116): the disciplinary record, from an officer's client only.
    -- Additive: a reader from before never looks at it. Never in the pack.
    partAt("discipline")
    payload.discipline = GuildOS.Discipline and optional("discipline", GuildOS.Discipline.ForExport, GuildOS.Discipline) or nil
    -- Within 17 (#437, the site's specs/119): Winter Veil's joins, leaves, wrapped globes (scene and note) and the
    -- request to open, while the site sends this year's event. Never a rarity: the site draws it. Additive: an older
    -- site ignores it.
    -- The declared absences (guildos-web#1400, the site's specs/154): what this client wrote and heard, the newest 500.
    -- Additive and unversioned: an older site never reads it. Absent with none.
    partAt("absences")
    payload.absences = GuildOS.Absences and optional("absences", GuildOS.Absences.ForExport, GuildOS.Absences) or nil
    -- Who died on a Hardcore realm (#786, the site's specs/208). Additive and unversioned; absent anywhere else.
    payload.fallen = GuildOS.Fallen and optional("fallen", GuildOS.Fallen.ForExport, GuildOS.Fallen) or nil
    -- Ask the officers (#700, guildos-web#1646): the tickets written on this client, waiting. The site takes each id
    -- once and only for the uploader's own characters. Additive and unversioned; absent with none.
    partAt("tickets")
    payload.tickets = GuildOS.Tickets and optional("tickets", GuildOS.Tickets.ForExport, GuildOS.Tickets) or nil
    partAt("veil")
    payload.veil = GuildOS.WinterVeil and optional("veil", GuildOS.WinterVeil.ForExport, GuildOS.WinterVeil) or nil
    -- Within 17 (#407): the guild's rules, from any client that holds them, with their stamp so the site
    -- keeps the newest whoever uploads last. Absent while the guild never wrote any. Never in the pack.
    partAt("rules")
    payload.rules = GuildOS.GuildRules and optional("rules", GuildOS.GuildRules.ForExport, GuildOS.GuildRules) or nil
    -- Within 17 (#408, the site's guildos-web#616): the bans this guild shared with its alliance, from an
    -- officer's client only, newest first, withdrawn ones with `withdrawnAt`. Absent when the guild never
    -- shared any. Never in the pack.
    partAt("ban shares")
    payload.banShares = GuildOS.BanList and GuildOS.BanList.ForExport
        and optional("banShares", GuildOS.BanList.ForExport, GuildOS.BanList) or nil
    -- Within 17 (specs/game-calendar-export): the game's calendar's guild events and their answers, WoW: Forever
    -- only, from what CalendarSnapshot read while the game could be asked. Never in the pack.
    partAt("game calendar")
    payload.gameCalendar = GuildOS.CalendarSnapshot
        and optional("gameCalendar", GuildOS.CalendarSnapshot.ForExport, GuildOS.CalendarSnapshot) or nil
    -- Within 17 (#617, the site's specs/156 §6): the guild master's requests to manage the open alliance, at most 10,
    -- each { id, at, op, ... }. Only from the guild master's own client (the site takes nothing else); absent with
    -- none. Additive: an older site never reads it. Never in the pack.
    partAt("alliance ops")
    payload.allianceOps = GuildOS.AllianceDesk
        and optional("allianceOps", GuildOS.AllianceDesk.ForExport, GuildOS.AllianceDesk) or nil
    return payload
end

-- The wire format at the top of this file, in one place, for the export and the pack.
local function onTheWire(payload, prefix)
    local LibDeflate = LibStub and LibStub("GuildOS-LibDeflate", true)
    if not LibDeflate then return nil, "LibDeflate not available" end

    local json = encode(payload)
    local compressed = LibDeflate:CompressDeflate(json, { level = 9 })
    if not compressed then return nil, "compression failed" end

    return (prefix or WIRE_PREFIX) .. LibDeflate:EncodeForPrint(compressed)
end

-- Any other string the site reads with the same wire (GOSOUTB1: the join requests of a character with no
-- guild): `prefix` with the marker and its colon. Nil and why when it cannot be made.
function Companion:Pack(prefix, payload)
    return onTheWire(payload, prefix)
end

----------------------------------------------------------------------
-- The string a person copies
----------------------------------------------------------------------
function Companion:Build()
    if not self:IsEnabled() then return nil, "the web companion is off" end

    local payload, err = self:BuildPayload()
    if not payload then return nil, err end
    if payload.count == 0 then
        return nil, "nobody in the guild has shared anything yet"
    end

    local text, why = Companion.Wire(payload)
    if not text then return nil, why end
    return text, payload.count, payload
end

----------------------------------------------------------------------
-- The export kept ready (the 2.9.17 reload spike)
--
-- A guild of a thousand exports about 1.1 MB of JSON. Compressed at level 9 in one go that took 2.3 s of Lua, and it
-- ran in the logout frame of every /reload and logout (the Addon Profiler's one frame over a second). Now:
--   * the JSON is cut into pieces (Companion.CutJson): after each top-level field, and between the elements of the
--     long lists (members, journal, founders) once a piece passes PIECE_MIN bytes, where an element's own text says
--     so (content-defined: a change moves only the cuts next to it) or PIECE_MAX is reached;
--   * each piece is compressed as open deflate blocks (LibDeflate:CompressDeflateOpen) with the end of the piece
--     before it as its dictionary (what an inflater has just written), padded to a multiple of three bytes and
--     encoded for print: the string is the pieces joined, closed by an empty last block. The same wire ("GOSCOMP1:"
--     .. EncodeForPrint(deflate)), the same JSON out of any inflater, within a few percent of the size;
--   * a piece is kept by its fingerprint (length and two 32-bit hashes of its text) and the one before it, and the
--     fingerprints of the last export written go with it in the SavedVariables (__companionPieces), its pieces being
--     substrings of __companion: the next session starts with them;
--   * a warm-up makes the export over frames (WARM_UNITS units a frame, a unit about a KiB compressed at level 9:
--     LibDeflate._pace's call), never in a fight nor in the WARM_REST seconds after one: WARM_DELAY after login, then
--     again whenever the data changed (a raid night, loot, the roster: WARM_SOON; members' own data: WARM_EVERY after
--     the last), compressing only the pieces that are not kept;
--   * the logout builds nothing (2.15.2: on a real client, with every addon's heap behind it, building there still
--     took 2.6 s in a guild of ~960): it writes the last export a warm-up finished ("reused"), or leaves the string
--     the last session wrote ("kept"). What changed after that warm-up goes with the next one.
-- A kept piece is only ever used for a text with its fingerprint after the same piece: a warm-up that saw other data
-- costs time, never correctness.
----------------------------------------------------------------------
Companion.PIECE_MIN = 16 * 1024
Companion.PIECE_MAX = 96 * 1024
Companion.CUT_ONE_IN = 8           -- of the elements past PIECE_MIN, about one in this many ends a piece
Companion.DICT_MAX = 32768         -- bytes of the piece before, a piece's dictionary
Companion.WARM_UNITS = 1           -- units a frame (about 1 to 2 ms of the client's Lua; 2 took 3 to 8, #720)
Companion.WARM_REST = 5            -- seconds after a fight before a warm-up starts or goes on
Companion.WARM_DELAY = 30          -- seconds after login
Companion.WARM_EVERY = 900         -- seconds between two warm-ups for members' own data (the most frequent change)
Companion.WARM_SOON = 60           -- for a raid night, a loot record, the roster, the journal, a core, an event
Companion.MEMBER_UNITS = 1 / 8     -- a member's line (its gear, professions and attendance: about 0.4 ms of Lua 5.1)
Companion.SESSION_UNITS = 1 / 32   -- a raid night's line (its roll-up and its people)
-- A warm-up frame also ends once it ran this long (2.16.1-perf4): units are an estimate, and a part of the export they
-- did not count (a big guild's own data the tests have none of) held one frame for 2.6 s.
Companion.WARM_MS = 2
Companion.ENCODE_BYTES = 16 * 1024 -- JSON written, a unit
Companion.HASH_BYTES = 64 * 1024   -- JSON fingerprinted, a unit
Companion.PRINT_BYTES = 4 * 1024   -- compressed bytes encoded for print, a unit
-- compressedBytes: JSON bytes compressed outside the warm-up, all along; logoutBytes: of them, the last logout's;
-- warmMaxUnits: the most units of warm-up work in one frame; warmRuns: warm-ups finished; pieces: the last export's.
Companion.stats = { compressedBytes = 0, logoutBytes = 0, warmMaxUnits = 0, warmRuns = 0, pieces = 0, warmBytes = 0,
    warmMaxMs = 0, warmMaxAt = nil }

-- [fingerprint] = { prev = the fingerprint before it ("" for the first), piece = encoded for print }: the last
-- export's pieces; `building`, those of the export a warm-up is making (a logout before it ends uses them).
local pieces, building = {}, nil
local textFps = {}      -- [a piece's JSON] = its fingerprint, the last export's pieces (Companion.Wire)
local seeded = false   -- the SavedVariables' pieces read in (once a session)
local lastWire         -- the last export made: { text, fps, lens }, what the logout writes down
local PIECES_V = "1"   -- __companionPieces' format; a change to how pieces are cut or compressed changes it

-- A cut after this element? Its length and three of its bytes: what it says, wherever it sits.
local byte = string.byte
local function cutsAfter(e, size)
    if size >= Companion.PIECE_MAX then return true end
    if size < Companion.PIECE_MIN then return false end
    local n = #e
    local sig = n * 7 + (byte(e, math.floor(n / 2)) or 0) * 3 + (byte(e, math.floor(n / 3)) or 0)
        + (byte(e, math.floor(n * 2 / 3)) or 0) * 5
    return sig % Companion.CUT_ONE_IN == 0
end

-- Two values the same as JSON would write them (tables compared by content, every key of each in the other).
local function sameValue(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    local n = 0
    for k, x in pairs(a) do
        if not sameValue(x, b[k]) then return false end
        n = n + 1
    end
    for _ in pairs(b) do
        n = n - 1
        if n < 0 then return false end
    end
    return n == 0
end
Companion.SameValue = sameValue
local function copyValue(v)
    if type(v) ~= "table" then return v end
    local o = {}
    for k, x in pairs(v) do o[k] = copyValue(x) end
    return o
end

-- [list's path] = { [element's key] = { v = the element, json = its JSON } }: the last export's keyed list elements.
local jsonMemo = {}

-- `payload`'s JSON as encode writes it, in pieces: table.concat of the result is encode(payload).
function Companion.CutJson(payload)
    local out, buf, nb, size = {}, {}, 0, 0
    local function put(str)
        nb = nb + 1
        buf[nb] = str
        size = size + #str
    end
    local function cut()
        if nb == 0 then return end
        out[#out + 1] = table.concat(buf, "", 1, nb)
        for i = nb, 1, -1 do buf[i] = nil end
        nb, size = 0, 0
    end
    local function atom(v)
        local e = encode(v)
        work(#e / Companion.ENCODE_BYTES)
        return e
    end
    -- An element of a list with a `key` (a member's line) that is the same as in the last export: its JSON again,
    -- compared rather than written (the /reload's logout frame encoded the whole guild each time).
    local memoNext = {}
    local function element(path, x)
        local k = type(x) == "table" and x.key
        if type(k) ~= "string" then return atom(x) end
        local last = jsonMemo[path]
        local m = last and last[k]
        if m and sameValue(m.v, x) then
            work(#m.json / Companion.ENCODE_BYTES / 4)
        else
            -- A copy of its own: a line can hold the saved tables themselves, changed in place later.
            m = { v = copyValue(x), json = atom(x) }
        end
        local into = memoNext[path]
        if not into then into = {}; memoNext[path] = into end
        into[k] = m
        return m.json
    end
    local walk
    walk = function(v, depth, path)
        if type(v) ~= "table" then return put(atom(v)) end
        if isArray(v) then
            if depth > 2 then return put(atom(v)) end
            put("[")
            for i = 1, #v do
                local e = element(path, v[i])
                if i > 1 then put(",") end
                put(e)
                if type(v[i]) == "table" and cutsAfter(e, size) then cut() end
            end
            return put("]")
        end
        if depth > 1 then return put(atom(v)) end
        local keys = sortedKeys(v)
        put("{")
        for i, k in ipairs(keys) do
            if i > 1 then put(",") end
            put(jsonString(k) .. ":")
            walk(v[k], depth + 1, (path and (path .. ".") or "") .. tostring(k))
            if depth == 0 then cut() end
        end
        put("}")
    end
    walk(payload, 0, nil)
    cut()
    jsonMemo = memoNext
    return out
end

-- A text's fingerprint: its length and two polynomial hashes of it, eight bytes a step (exact in a double: every
-- product stays under 2^53).
local P1, P2 = 4294967291, 4294967279
function Companion.Fingerprint(s)
    local h1, h2, n, i = 0, 0, #s, 1
    while i + 7 <= n do
        local a, b, c, d, e, f, g, k = byte(s, i, i + 7)
        local w1, w2 = a * 16777216 + b * 65536 + c * 256 + d, e * 16777216 + f * 65536 + g * 256 + k
        h1 = ((h1 * 1048573 + w1) % P1 * 1048573 + w2) % P1
        h2 = ((h2 * 1048571 + w2) % P2 * 1048571 + w1) % P2
        i = i + 8
        -- A long text lets the warm-up's frame end as it goes (2.16.1-perf4), a unit each HASH_BYTES.
        if spend and (i - 1) % Companion.HASH_BYTES == 0 then work(1) end
    end
    while i <= n do
        local a = byte(s, i)
        h1, h2 = (h1 * 257 + a) % P1, (h2 * 263 + a) % P2
        i = i + 1
    end
    work((n % Companion.HASH_BYTES) / Companion.HASH_BYTES)
    return string.format("%x.%x.%x", n, h1, h2)
end

-- The pieces of the export the last session wrote, read once a session from __companion and __companionPieces
-- ("1|<the string's fingerprint>|fp,len;fp,len;..."): nothing at all when anything about them does not add up (the
-- string another version wrote over, without the list, among them).
local function seed(LibDeflate)
    if seeded then return end
    seeded = true
    local db = type(GuildOSDB) == "table" and GuildOSDB
    local text, list = db and db.__companion, db and db.__companionPieces
    if type(text) ~= "string" or type(list) ~= "string" or db.__companionSelf then return end
    local v, whole, body = list:match("^([^|]*)|([^|]*)|(.*)$")
    if v ~= PIECES_V or text:sub(1, #WIRE_PREFIX) ~= WIRE_PREFIX or Companion.Fingerprint(text) ~= whole then return end
    local found, off, prev = {}, #WIRE_PREFIX + 1, ""
    for fp, len in body:gmatch("([^,;]+),(%d+)") do
        len = tonumber(len)
        found[fp] = { prev = prev, piece = text:sub(off, off + len - 1) }
        off, prev = off + len, fp
    end
    if text:sub(off) ~= LibDeflate:EncodeForPrint(LibDeflate.DEFLATE_END) then return end
    for fp, e in pairs(found) do if not pieces[fp] then pieces[fp] = e end end
end

-- `c` encoded for print, PRINT_CHUNK bytes at a time with the warm-up's pace between (2.16.1-perf4: one piece of a few
-- megabytes was encoded in one go). Three bytes make four characters, so chunks of a multiple of three join into the
-- same string as one call.
Companion.PRINT_CHUNK = 6 * 1024
local function printOf(LibDeflate, c)
    local size = Companion.PRINT_CHUNK
    if #c <= size then
        work(#c / Companion.PRINT_BYTES)
        if spend then return LibDeflate:EncodeForPrintFlat(c) end
        return LibDeflate:EncodeForPrint(c)
    end
    local parts = {}
    for i = 1, #c, size do
        local part = c:sub(i, i + size - 1)
        work(#part / Companion.PRINT_BYTES)
        parts[#parts + 1] = spend and LibDeflate:EncodeForPrintFlat(part) or LibDeflate:EncodeForPrint(part)
    end
    return table.concat(parts)
end

-- A piece of JSON after the one before it (`prevText`, nil for the first), compressed, padded and encoded for print:
-- the kept one when a text of this fingerprint was compressed after the same piece before.
local function pieceOf(LibDeflate, text, fp, prevText, prevFp, keep)
    local kept = pieces[fp]
    if not (kept and kept.prev == prevFp) then kept = building and building[fp] end
    if not (kept and kept.prev == prevFp) then
        if not spend then Companion.stats.compressedBytes = Companion.stats.compressedBytes + #text
        else Companion.stats.warmBytes = Companion.stats.warmBytes + #text end
        local c
        if spend then
            -- At about level 5, some 3 times faster than 9 for up to 15% more bytes, and with almost no garbage (#752).
            phase = "deflate " .. #text
            c = LibDeflate:CompressDeflateFlat(text, prevText)
        else
            local dict
            if prevText then
                local tail = #prevText > Companion.DICT_MAX and prevText:sub(-Companion.DICT_MAX) or prevText
                dict = LibDeflate:CreateDictionary(tail, #tail, LibDeflate:Adler32(tail))
            end
            c = LibDeflate:CompressDeflateOpen(text, { level = 9 }, dict)
        end
        if spend then phase = "print" end
        c = c .. string.rep(LibDeflate.DEFLATE_EMPTY, #c % 3)
        kept = { prev = prevFp, piece = printOf(LibDeflate, c) }
    end
    keep[fp] = kept
    return kept.piece
end

-- The export's string: the wire at the top of this file, made of kept pieces where the JSON did not change.
function Companion.Wire(payload)
    local LibDeflate = LibStub and LibStub("GuildOS-LibDeflate", true)
    if not (LibDeflate and LibDeflate.CompressDeflateOpen) then return onTheWire(payload) end
    seed(LibDeflate)
    if spend then phase = "JSON" end
    local texts = Companion.CutJson(payload)
    if spend then phase = "compression" end
    local keep, out, fps, lens = {}, {}, {}, {}
    if spend then building = keep end
    local known = {}
    for i, text in ipairs(texts) do
        -- A piece of JSON this session already made has its fingerprint kept by its text (one string in Lua: the
        -- lookup costs nothing); hashing the whole export again was a third of the /reload's logout frame.
        if spend then phase = "fingerprint" end
        fps[i] = textFps[text] or Companion.Fingerprint(text)
        known[text] = fps[i]
        out[i] = pieceOf(LibDeflate, text, fps[i], texts[i - 1], fps[i - 1] or "", keep)
        lens[i] = #out[i]
    end
    pieces, building, textFps = keep, nil, known
    Companion.stats.pieces = #texts
    local text = WIRE_PREFIX .. table.concat(out) .. LibDeflate:EncodeForPrint(LibDeflate.DEFLATE_END)
    lastWire = { text = text, fps = fps, lens = lens }
    return text
end

-- What __companionPieces says of `text`, when it is the last export made here; nil otherwise.
local function piecesOf(text)
    local w = lastWire
    if not (w and w.text == text) then return nil end
    local parts = {}
    for i, fp in ipairs(w.fps) do parts[i] = fp .. "," .. w.lens[i] end
    return PIECES_V .. "|" .. Companion.Fingerprint(text) .. "|" .. table.concat(parts, ";")
end

-- The warm-up: Build in a coroutine, WARM_UNITS units a frame.
local warm = { co = nil, left = 0, at = nil }
local clock = debugprofilestop
local function spendWarm(n)
    warm.left = warm.left - n
    if warm.left <= 0 or (warm.t0 and clock() - warm.t0 > Companion.WARM_MS) then coroutine.yield() end
end
-- LibDeflate's pace while the warm-up runs: in the warm-up's own coroutine only.
local function paceWarm()
    if spend and coroutine.running() == warm.co then spendWarm(1) end
end
-- Whether a member's data came in since the last warm-up began (the export's most frequent change), or the roster
-- or the journal grew or shrank: no table made, a walk over the members' rows.
-- What else the export carries that changes in a session, in a few numbers: the raid nights (how many, the newest
-- end), the loot history (how many, the newest), the cores, the calendar's events. A walk over the members' rows and
-- the sessions; no table made.
local function dataSig()
    local db = GuildOS.db
    local rt = db.raidTracker and db.raidTracker.sessions
    local n, last = 0, 0
    for _, s in pairs(rt or {}) do
        n = n + 1
        local e = type(s) == "table" and (tonumber(s.endTime) or tonumber(s.startTime)) or 0
        if e > last then last = e end
    end
    local loot = db.lootHistory or {}
    local first = loot[1]
    local cores, events = 0, 0
    for _ in pairs(db.cores or {}) do cores = cores + 1 end
    for _ in pairs(db.calendar and db.calendar.events or {}) do events = events + 1 end
    return string.format("%d:%d:%d:%s:%d:%d", n, last, #loot, tostring(type(first) == "table" and first.timestamp),
        cores, events)
end
-- Whether a warm-up is due: at once after WARM_SOON for what the site most wants soon (the roster, the journal, the
-- signature above), and after WARM_EVERY for members' own data, which comes in all session long (each warm-up makes
-- its share of garbage).
local function changedSince()
    local db = GuildOS.db
    if not (warm.at and db) then return true end
    if (GetNumGuildMembers() or 0) ~= warm.roster then return true end
    if #((db.journal and db.journal.entries) or {}) ~= warm.journal then return true end
    if dataSig() ~= warm.sig then return true end
    if time() - warm.at < Companion.WARM_EVERY then return false end
    for _, row in pairs(db.members or {}) do
        if type(row) == "table" and (tonumber(row.lastUpdate) or 0) > warm.at then return true end
    end
    return false
end
-- Data changed since the last warm-up began (Companion:MarkChanged, from whatever the signature above misses):
-- the next look starts one.
function Companion:MarkChanged() warm.dirty = true end
local warmStep, startWarm
-- The next look at whether a warm-up is due, `delay` seconds from now. One is pending at a time: a sooner one asked for
-- (the switch turned on) takes the pending one's place.
local function lookIn(delay)
    local token = {}
    warm.token = token
    GuildOS.Compat.After(delay, function() if warm.token == token then startWarm() end end)
end
startWarm = function()
    if warm.co then return end
    if not (Companion:IsEnabled() and GuildOS.db) or not (warm.dirty or changedSince()) then
        return lookIn(Companion.WARM_SOON)
    end
    warm.at, warm.roster, warm.dirty = time(), GetNumGuildMembers() or 0, nil
    warm.journal = #((GuildOS.db.journal and GuildOS.db.journal.entries) or {})
    warm.sig = dataSig()
    phase = "start"
    warm.co = coroutine.create(function()
        local text, _, payload = Companion:Build()
        if type(text) ~= "string" then return end
        -- What the logout writes as it is: the string, its pieces list (hashing it is paced here) and the guild.
        local list = piecesOf(text)
        warm.done = { text = text, pieces = list, at = time(),
            guild = type(payload) == "table" and { guildKey = payload.guildKey, guildName = payload.guildName } or nil }
    end)
    GuildOS.Compat.After(0, warmStep)
end
warmStep = function()
    local co = warm.co
    if not co then return end
    if GuildOS:InCombat() then return GuildOS.Compat.After(1, warmStep) end
    -- The seconds after a fight are the player's: looting, and the next pull (#720).
    if warm.fightEnd and GetTime() - warm.fightEnd < Companion.WARM_REST then return GuildOS.Compat.After(1, warmStep) end
    local LibDeflate = LibStub and LibStub("GuildOS-LibDeflate", true)
    warm.left = Companion.WARM_UNITS
    warm.t0 = clock and clock() or nil
    local from = phase
    spend = spendWarm
    if LibDeflate then LibDeflate._pace = paceWarm end
    local ok, err = coroutine.resume(co)
    if LibDeflate then LibDeflate._pace = nil end
    spend = nil
    -- The step's own row in /gos debug spikes, by the parts of the export it made.
    local S = GuildOS.Spikes
    if warm.t0 and S and S.active then
        S:Note("export warm-up step: " .. from .. (phase ~= from and (" > " .. phase) or ""), clock() - warm.t0)
    end
    if warm.t0 then
        local ms = clock() - warm.t0
        if ms > Companion.stats.warmMaxMs then Companion.stats.warmMaxMs, Companion.stats.warmMaxAt = ms, from .. " > " .. phase end
    end
    local used = Companion.WARM_UNITS - warm.left
    if used > Companion.stats.warmMaxUnits then Companion.stats.warmMaxUnits = used end
    if not ok then GuildOS:RecordError("export warm-up: " .. tostring(err)) end
    if ok and coroutine.status(co) ~= "dead" then return GuildOS.Compat.After(0, warmStep) end
    warm.co = nil
    warmBuf, keyJson = {}, {}
    if LibDeflate then LibDeflate.FlatRelease() end
    if ok then Companion.stats.warmRuns = Companion.stats.warmRuns + 1 end
    if warm.tell then
        if warm.done then Companion:SayState() else warm.dirty = true end   -- nothing to send yet: looked at again
    end
    lookIn(Companion.WARM_SOON)
end
-- Whether the next logout or /reload writes the guild's export: one a warm-up finished this session, or the last
-- session's still in the file (writeExport). A /reload before that sends nothing, in silence (guildos-web#1761).
function Companion:IsReady()
    if not self:IsEnabled() then return false end
    if warm.done then return true end
    local map, guild = type(GuildOSDB) == "table" and GuildOSDB.__companionByGuild, GetGuildInfo("player")
    if type(map) ~= "table" or type(guild) ~= "string" or GuildOSDB.__companionSelf then return false end
    for _, e in pairs(map) do
        if type(e) == "table" and not e.self and type(e.guildName) == "string" and e.guildName:lower() == guild:lower() then
            return true
        end
    end
    return false
end
-- One chat line: the export is ready for a /reload, or it is being prepared; then a second one comes when it is.
function Companion:SayState()
    local blocked = self:Blocked()
    if blocked then
        warm.tell = nil
        GuildOS:Print(blocked)
    elseif self:IsReady() then
        warm.tell = nil
        GuildOS:Print(L["The roster is ready. Type /reload and the companion sends it to guildos.me."])
    else
        warm.tell = true
        GuildOS:Print(L["Preparing the roster for guildos.me. Stay in the game, out of combat: a line here says when to type /reload."])
    end
end
-- The switch changed. On: the export is started now, not at the next look, and the player is told when to /reload. A
-- second later, so the line comes after the one of whoever turned it on.
function Companion:_Switched(on)
    if not on then warm.tell = nil return end
    GuildOS.Compat.After(1, function()
        if not Companion:IsEnabled() then return end
        Companion:SayState()
        if warm.tell and not warm.co then warm.dirty = true; startWarm() end
    end)
end
Companion._StartWarm = startWarm
-- Whether a warm-up is under way (tests).
function Companion._Warming() return warm.co ~= nil end
-- A warm-up run to its end at once (tests): what the next logout writes.
function Companion._WarmNow()
    warm.dirty, warm.co, warm.fightEnd = true, nil, nil
    startWarm()
    while warm.co and not GuildOS:InCombat() do warmStep() end
end
-- The tests: a new session (nothing in memory, the SavedVariables read again at the next export).
function Companion._ForgetPieces()
    pieces, building, seeded, lastWire, textFps, jsonMemo = {}, nil, false, nil, {}, {}
    warm.done, warm.co, warm.at, warm.fightEnd, warm.tell = nil, nil, nil, nil, nil
end

----------------------------------------------------------------------
-- The character's own pack (the site's specs/070)
--
-- Deliberately outside Companion:IsEnabled(). The switch exists for the guild's
-- data: it is off by default because the export carries everybody's gear,
-- attunements and attendance. This carries one line, the player's own, into a
-- file on the player's own PC, and it only ever leaves that PC when somebody is
-- logged into the companion. Behind the switch, a member who installs the app
-- and signs in would send nothing at all.
--
-- The wire format and the decoder are the export's. `self = true` says what it
-- is, and it has none of what only an officer's upload may say: no loot, nights,
-- founding, guild settings or `rosterComplete`, without which nobody is read as
-- having left. The site takes from it only what specs/070 lets a member write.
----------------------------------------------------------------------

-- My own line as a GOSCOMP1: string, or nil and why. Asks the switch nothing.
function Companion:BuildSelf()
    local guildName, rankName, rankIndex = GetGuildInfo("player")
    -- The guild's db and not merely a guild: a db that never resolved reads the switch as off
    -- whatever the guild chose, and writing here would replace that officer's export with this.
    if not guildName or not GuildOS:IsOnGuildDB() then return nil, "not in a guild" end
    local refused = self:Refused()
    if refused then return nil, refused end

    -- Compat.PlayerName, never UnitName: on WoW: Forever that is the first name alone, and the
    -- site has no such line (issue #26). No guild roster either: this client knows all of it
    -- about itself, and a quick relog has no roster loaded.
    local name = GuildOS.Compat.PlayerName()
    local key = GuildOS:GetPlayerKey(name)
    local mine = key and GuildOS.db.members[key]
    -- Nothing read yet is nothing to say, and the site's guard would refuse the stamp anyway.
    if not mine or (tonumber(mine.lastUpdate) or 0) <= 0 then return nil, "this character has not been read yet" end

    local _, classFile = UnitClass("player")
    local line = memberLine(key, name, classFile, UnitLevel("player"), rankName, rankIndex)
    -- A roster's line has a value in every column; one client speaking for itself says what it
    -- knows. A rank nobody gave would read 0, the Guild Master, and a cold item cache's average
    -- of 0 would overwrite a real one on the site. Absent, both of them keep what is there.
    line.rank, line.rankIndex = rankName, rankIndex
    if line.avgIlvl == 0 then line.avgIlvl = nil end
    -- Whose alt somebody is, is the officers' to say (altLinks), never a character's about itself.
    line.main = nil

    local payload = envelope(guildName, 1, { line })
    payload.self = true
    -- WoW: Forever: my own dungeon clears and nothing else of the journal (guildos.me #938): each client writes down
    -- only its own, and the site's "First group run" needs three members' clears of one run. The site keeps only the
    -- lines about this person's linked characters. Absent when there are none, and an error in it costs only itself.
    payload.journal = GuildOS.Journal and GuildOS.Journal.OwnClears and GuildOS:IsFeatureEnabled("journal")
        and optional("journal", GuildOS.Journal.OwnClears, GuildOS.Journal) or nil
    -- The one empty field here, and it cannot be absent: the decoder (packages/goscomp's
    -- assertPayload) refuses a payload with no list. Empty carries no loot, and costs no change there.
    payload.loot = {}
    -- My own declared absences (guildos-web#1400): the site takes from a member only their own characters'.
    payload.absences = GuildOS.Absences and optional("absences", GuildOS.Absences.ForExport, GuildOS.Absences, true) or nil
    -- My own characters' deaths on a Hardcore realm (#786).
    payload.fallen = GuildOS.Fallen and optional("fallen", GuildOS.Fallen.ForExport, GuildOS.Fallen, true) or nil
    -- My tickets to the officers (#700): the same list as the officer export, the site takes each once.
    payload.tickets = GuildOS.Tickets and optional("tickets", GuildOS.Tickets.ForExport, GuildOS.Tickets) or nil

    local text, why = onTheWire(payload)
    if not text then return nil, why end
    return text, payload.count, payload
end

----------------------------------------------------------------------
-- What the desktop companion reads
--
-- WoW flushes SavedVariables on logout and on /reload, and at no other
-- moment, so this is the only place a file on disk can come from. The
-- desktop companion watches that file and uploads what it finds, which is
-- the whole point: nobody has to remember to copy a string on raid night.
--
-- One GOSCOMP1: string per file, and that is why the pack shares the export's
-- field: the app lifts the first match it finds, so with the two side by side
-- an officer's upload could pick the pack. Switch on, the export and no pack;
-- switch off, the pack and no export.
--
-- The builds are wrapped. A payload that fails on the way out must never be
-- the reason someone's client hangs on logout.
----------------------------------------------------------------------
-- One string per guild beside the field above (the site's specs/126 §4.1): an account with characters in two guilds
-- kept only the guild of whoever logged out last, and the companion sent that guild's data under the other's code.
-- The new companion picks the entry of its code's guild; an old one reads only the field above, since an entry holds
-- its payload WITHOUT the GOSCOMP1: prefix (the old companion lifts the first prefixed string in the file, and a
-- table's keys are written in no fixed order). Keyed by the export's guildKey, with the guild's name beside it (on
-- WoW: Forever the realm in the key is not stable, and the companion matches by name there). Each entry is kept
-- BY_GUILD_DAYS from its own `at`.
Companion.BY_GUILD_DAYS = 14
local function prefixLess(text)
    local p = WIRE_PREFIX
    if type(text) ~= "string" or text:sub(1, #p) ~= p then return nil end
    return text:sub(#p + 1)
end
function Companion.StoreByGuild(db, text, payload, isSelf, now)
    if type(db) ~= "table" then return false end
    now = now or time()
    local map = type(db.__companionByGuild) == "table" and db.__companionByGuild or {}
    db.__companionByGuild = map
    local limit = Companion.BY_GUILD_DAYS * 86400
    for k, e in pairs(map) do
        if type(e) ~= "table" or now - (tonumber(e.at) or 0) > limit then map[k] = nil end
    end
    local body = prefixLess(text)
    local key = type(payload) == "table" and payload.guildKey
    if not body or type(key) ~= "string" or key == "" then return false end
    -- One entry a guild: the same guild under another key (WoW: Forever's realm in the key is not stable) goes.
    local gname = type(payload.guildName) == "string" and payload.guildName:lower() or nil
    if gname then
        for k, e in pairs(map) do
            if k ~= key and type(e.guildName) == "string" and e.guildName:lower() == gname then map[k] = nil end
        end
    end
    map[key] = { body = body, at = now, self = isSelf and true or false, guildName = payload.guildName }
    return true
end

-- The logout's export (2.15.2): never built here. The last finished warm-up's string as it is ("reused"); with none
-- this session, the string the last session wrote stays ("kept"), unless that is a pack from before the switch went
-- on, which is no good payload ("none"). Says which.
local function writeExport()
    Companion.stats.logoutBytes = 0
    local done = warm.done
    if done and type(done.text) == "string" then
        GuildOSDB.__companion = done.text
        -- When the addon WROTE it. Not when it was delivered: the companion
        -- does that and never reports back, so the Web panel can only ever
        -- say "last written".
        GuildOSDB.__companionAt = done.at or time()
        GuildOSDB.__companionSelf = nil
        -- Its pieces, for the next session's export (see "The export kept ready").
        GuildOSDB.__companionPieces = done.pieces
        if done.guild then pcall(Companion.StoreByGuild, GuildOSDB, done.text, done.guild, false, done.at) end
        return "reused"
    elseif GuildOSDB.__companionSelf then
        -- The previous string is a pack from before the switch went on: what an officer's upload must never pick.
        GuildOSDB.__companion, GuildOSDB.__companionSelf, GuildOSDB.__companionPieces = nil, nil, nil
        -- And this guild's pack in the map, for the same reason.
        local map, guild = GuildOSDB.__companionByGuild, GetGuildInfo and GetGuildInfo("player")
        if type(map) == "table" and type(guild) == "string" then
            for k, e in pairs(map) do
                if type(e) == "table" and e.self and type(e.guildName) == "string"
                   and e.guildName:lower() == guild:lower() then map[k] = nil end
            end
        end
        return "none"
    end
    return "kept"
end

local function writePack()
    local ok, text, _, payload = pcall(Companion.BuildSelf, Companion)
    if ok and type(text) == "string" then
        GuildOSDB.__companion, GuildOSDB.__companionPieces = text, nil
        pcall(Companion.StoreByGuild, GuildOSDB, text, payload, true)
        -- No __companionAt: the Web panel's "last written" and Activation's publish
        -- step read it as the guild publishing, and a pack is not that.
        GuildOSDB.__companionSelf = true
    end
end

local writer = CreateFrame("Frame")
writer:RegisterEvent("PLAYER_LOGOUT")
writer:RegisterEvent("PLAYER_LOGIN")
writer:RegisterEvent("PLAYER_REGEN_ENABLED")
writer:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then warm.fightEnd = GetTime(); return end
    if event == "PLAYER_LOGIN" then
        if GuildOS.Compat and GuildOS.Compat.After then lookIn(Companion.WARM_DELAY) end
        return
    end
    if not GuildOSDB then return end
    -- The queue of a character with no guild: its own string, for the companion to take to the site.
    -- Its own pcall, and first: nothing about it may keep the export from being written.
    if GuildOS.JoinRequests and GuildOS.JoinRequests.WriteWire then pcall(GuildOS.JoinRequests.WriteWire, GuildOS.JoinRequests) end
    local logoutClock = debugprofilestop
    local t0 = logoutClock and logoutClock()
    local path
    if Companion:IsEnabled() then path = writeExport() else writePack(); path = "pack" end
    -- How long this frame took and what it wrote, for /gos debug spikes after the /reload (no addon runs after the
    -- logout to time it).
    GuildOSDB.__lastLogoutPath = path
    if t0 then GuildOSDB.__lastLogoutMs = math.floor((logoutClock() - t0) * 10 + 0.5) / 10 end
end)
