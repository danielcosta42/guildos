----------------------------------------------------------------------
-- Guild OS - Points (DKP / EPGP / Loot Council)
--
-- A guild loot-points economy. Mutations are event-sourced: every award
-- or charge is a log entry with a unique opId, applied locally and then
-- published as a SyncService "delta". Receivers apply each opId once
-- (idempotent), so concurrent officers and re-deliveries never
-- double-count. Officers can also push an authoritative "snapshot"
-- (revision-checked) to reconcile newcomers.
--
-- Modes:
--   dkp      - flat points, spent on items
--   epgp     - effort/gear (earned vs spent shown as a ratio)
--   council  - points are informational only (no enforced spend)
--
-- The accounts of the loot rule (issues #309, #319), every one off until the guild sets it:
--   * a cap (earnings above it do not add, and the history says so);
--   * reasons to earn beyond the boss: on time or late, stayed or left early, the whole raid, and the
--     guild's own named reasons (a donation, consumables handed in), each with its weekly cap;
--   * decay rounded up, down or to the nearest;
--   * a price to enter a roll, part of it given back to whoever loses;
--   * EPGP: EP is what was earned, GP what was spent, priority is EP / (GP + base GP), an item's GP
--     comes from its slot and item level or from the guild's own table, and decay takes both.
--
-- Counter accounts (issue #334): a second kind of account beside the points, a small whole number per
-- character that an award adds to and that goes back to nothing each raid night, each lockout or
-- never (the "+1" of MS > OS +1). They live in the pool, travel in the same op log under their own
-- action ("cdelta": a client from before reads no counter as points) and in the snapshot.
--
-- Since issue #337 the rare accounts too:
--   * a bonus account is a counter whose figure is added to a roll, and may have a cap (karma, SR+);
--   * a queue account is an ordered list of players (Suicide Kings). Its whole order travels in the same
--     op log under its own action ("qset") with a sequence number, so the newest order wins on every
--     client in whatever order the entries reach it, and in the snapshot;
--   * what was charged for an item can be shared among the raid (zero-sum DKP), each share an entry.
--
-- On retail too since issue #185: boss-kill EP, awards, decay and standings as anywhere else. With no
-- Master Loot there, an item is charged when an award by trade is recorded (TradeCouncil).
----------------------------------------------------------------------

if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local Points = {}
GuildOS.Points = Points
local L = GuildOS.L

local LOG_MAX = 1000                -- history lines a pool keeps: as many as its op list, to tell again
local OPS_MAX = 2000               -- applied op ids a pool remembers, to apply a resent op once
local OPS_KEEP = 1500              -- how many of the newest stay when OPS_MAX is passed (audit R15)
local KNOWN_MAX = 1000             -- standings op ids a pool lists, newest last, for its snapshots
local KNOWN_SEND = 200             -- of those, the newest a snapshot carries whole; the rest as digests
local SIDES_SINCE = "1.23.0"       -- the first version that reads an EPGP entry's side (issue #319)
local WEEK = 604800               -- seconds: a reason's weekly cap counts within one of these
local MAX_REASONS = 12            -- named reasons a pool keeps
local EARN_KINDS = { award = true, raid = true, reason = true }   -- what the caps hold back

-- An item's GP by where it is worn, against the price of a chest piece (the EPGP addons' own table).
local SLOT_GP = {
    INVTYPE_HEAD = 1, INVTYPE_CHEST = 1, INVTYPE_ROBE = 1, INVTYPE_LEGS = 1, INVTYPE_2HWEAPON = 2,
    INVTYPE_SHOULDER = 0.75, INVTYPE_HAND = 0.75, INVTYPE_WAIST = 0.75, INVTYPE_FEET = 0.75,
    INVTYPE_TRINKET = 0.75,
    INVTYPE_WRIST = 0.5, INVTYPE_NECK = 0.5, INVTYPE_CLOAK = 0.5, INVTYPE_FINGER = 0.5,
    INVTYPE_HOLDABLE = 0.5, INVTYPE_SHIELD = 0.5, INVTYPE_RANGED = 0.5, INVTYPE_RANGEDRIGHT = 0.5,
    INVTYPE_THROWN = 0.5, INVTYPE_RELIC = 0.5,
    INVTYPE_WEAPON = 1.5, INVTYPE_WEAPONMAINHAND = 1.5, INVTYPE_WEAPONOFFHAND = 0.5,
}
Points.DEFAULT_CHEST_GP = 100      -- EPGP's chest price while the guild sets none (#672): ring 50, 2H 200
local GP_ILVL_STEP = 26           -- item levels in which an item's GP doubles
local NIGHT = 43200               -- seconds: two counter entries closer than this are the same raid night
local COUNTER_MAX = 100           -- the most one entry moves a counter by
local COUNTER_RESETS = { never = true, night = true, lockout = true, decay = true }
local DAY = 86400
local COUNTER_LOG_MAX = 100       -- lines of a counter's own history (the Plus One's adjustments and awards)

-- How a counter's entries name the way it resets (ADR-0057): the rule's `reset`, and "d<N>" for every N
-- days. A client from before knows no "d7" nor "decay" and applies none of them, as it should not.
local function resetOk(rs)
    if COUNTER_RESETS[rs] then return true end
    local n = type(rs) == "string" and tonumber(rs:match("^d(%d%d?)$"))
    return n ~= nil and n >= 1 and n <= 60
end
local function resetOf(a)
    if type(a) ~= "table" then return "never" end
    if a.reset == "days" then return "d" .. math.max(1, math.min(60, math.floor(tonumber(a.every) or 7))) end
    return COUNTER_RESETS[a.reset] and a.reset or "never"
end
Points.ResetOf = resetOf
local QUEUE_MAX = 200             -- players one queue holds
local QUEUE_KEY_MAX = 64          -- bytes of a player's key in a queue

----------------------------------------------------------------------
-- Active pool resolver
-- Returns the points DB for the currently active core, or the global
-- db.points when no named core is active (ungrouped raids).
----------------------------------------------------------------------
-- A group whose points go to its elenco's pool (issue #352, CoreManager:PoolOwner) reads and writes the
-- elenco's: its own name never names a pool then, here or in what is told to the other officers.
-- A core's Discord tag goes with its name on every entry and snapshot this client sends (`coreTag`,
-- web #928): the name alone is the sender's, and after two cores swapped names on Discord the old "Alfa"
-- is the other core here. A receiver goes by the tag first, the core holding it here whatever it is
-- called; by the name only when there is no tag (a client from before, a core of the officers'). A
-- client from before ignores the field.
local function tagOf(name)
    local CM = GuildOS.CoreManager
    return CM and CM.TagOf and CM:TagOf(name) or nil
end
local function heldBy(tag)
    local CM = GuildOS.CoreManager
    return type(tag) == "string" and tag ~= "" and CM and CM.TagHolder and CM:TagHolder(tag) or nil
end
local function stamp(e)
    if type(e) == "table" and type(e.core) == "string" and e.core ~= "" then e.coreTag = tagOf(e.core) end
    return e
end
local function publish(act, data, opts)
    if type(data) == "table" and type(data.entries) == "table" then
        for _, e in ipairs(data.entries) do stamp(e) end
    elseif type(data) == "table" then
        stamp(data)
    end
    GuildOS.SyncService:Publish("points", act, data, opts)
end
Points.Publish = publish   -- tools/core-rename-follow.lua

local function ownerOf(name)
    local CM = GuildOS.CoreManager
    if CM and CM.PoolOwner and type(name) == "string" and name ~= "" then return CM:PoolOwner(name) end
    return name
end

-- nil while `InCore` names a core this client does not have (CoreManager:GetPointsDB): no pool, and
-- every caller that charges or gives checks it (LootMaster's `pointsReady`).
function Points:GetDB()
    local CM = GuildOS.CoreManager
    if CM then
        local scope = self.scope
        if scope == nil and CM.PoolOwner then
            local active = CM:GetActiveName()
            local owner = ownerOf(active)
            if owner ~= active then scope = owner end
        end
        return CM:GetPointsDB(scope)
    end
    return GuildOS.db.points
end

-- An empty pool that is no one's, for this module's own reads and writes while there is none: what is
-- written there goes nowhere, and nothing of it is told to the other officers (canTell).
local function nowhere()
    return { nowhere = true, mode = "dkp", config = {}, standings = {}, log = {}, appliedOps = {}, appliedCount = 0 }
end
function Points:Pool()
    return self:GetDB() or nowhere()
end

-- The core whose pool is being read and written: the raid's active one, or the one `InCore` names.
-- A raid tag no core has here (a linked guild makes none, #339) is a raid outside a core: "", the
-- guild's pool, which is the one GetDB reads for it, as 1.24.0 did: points, counters, queues and
-- charges made here all go there, tagged "", and the officer is told so (TellMissingCore).
function Points:ActiveCore()
    if self.scope ~= nil then return self.scope end
    local CM = GuildOS.CoreManager
    local name = CM and CM:GetActiveName() or ""
    if name ~= "" and not CM:GetCore(name) then
        self:TellMissingCore(name)
        return ""
    end
    return ownerOf(name)
end

-- Says to an officer, once a raid night (the raid tracker's session; once a login outside one), that
-- the raid's core `name` is not on this client yet, so what it gives tonight goes to the guild's pool.
local missingTold = {}
function Points:TellMissingCore(name)
    if not (GuildOS.IsOfficer and GuildOS:IsOfficer()) then return end
    local RT = GuildOS.RaidTracker
    local night = RT and type(RT.currentRaid) == "table" and RT.currentRaid.startTime or 0
    local key = tostring(name) .. "\0" .. tostring(night)
    if missingTold[key] then return end
    missingTold[key] = true
    GuildOS:Print(string.format(L["This client does not have the core %s yet: tonight's points go to the guild's pool."], tostring(name)))
end

-- Runs `fn(...)` with the pool of the core `coreName` ("" is the guild's own) as the one every read,
-- charge, counter and queue of this module works on, whatever core is the raid's by then; entries are
-- tagged with it, so the other officers' clients route them to the same pool. An item is announced
-- under one core and is given, paid for and undone in that core's accounts (LootMaster, issue #338).
-- nil runs `fn` on the active core, as everything outside a roll does.
local function inScope(self, scope, fn, ...)
    local was = self.scope
    self.scope = scope
    local ok, a, b, c = pcall(fn, ...)
    self.scope = was
    if not ok then error(a, 0) end
    return a, b, c
end
function Points:InCore(coreName, fn, ...)
    if coreName == nil then return fn(...) end
    return inScope(self, ownerOf(coreName), fn, ...)
end

-- The pool the core `coreName`'s points are in now (a group with the elenco's pool: the elenco's, #352),
-- to be kept with what was given in it; and `fn(...)` run on a pool kept so (`poolName`, never resolved
-- again), so an undo gives back where the award took from, whatever the group's pool setting is by then.
function Points:PoolOf(coreName) return ownerOf(coreName) end
function Points:InPool(poolName, fn, ...)
    if poolName == nil then return fn(...) end
    return inScope(self, poolName, fn, ...)
end

-- Returns the points DB for a specific core (used during sync routing).
-- nil for a core this client does not have: the sync skips those entries, unapplied, until it arrives.
function Points:GetDBForCore(coreName)
    if GuildOS.CoreManager then
        return GuildOS.CoreManager:GetPointsDB(ownerOf(coreName))
    end
    return GuildOS.db.points
end

----------------------------------------------------------------------
-- Lifecycle
----------------------------------------------------------------------
function Points:Initialize()
    -- Ensure the global/ungrouped pool is well-formed
    local p = GuildOS.db.points or {}
    GuildOS.db.points = p
    p.mode = (p.mode == "council" and "dkp") or p.mode or "dkp"   -- audit R9, B16
    p.config = p.config or {}
    local c = p.config
    if c.bossAward      == nil then c.bossAward      = 10    end
    if c.onTimeAward    == nil then c.onTimeAward     = 0     end
    if c.startingPoints == nil then c.startingPoints  = 0     end
    if c.decayPct       == nil then c.decayPct        = 0     end
    if c.autoAward      == nil then c.autoAward       = false end
    if c.itemCost       == nil then c.itemCost         = 0     end
    p.standings    = p.standings    or {}
    p.log          = p.log          or {}
    p.appliedOps   = p.appliedOps   or {}
    p.appliedCount = p.appliedCount or 0

    if GuildOS.SyncService then
        GuildOS.SyncService:On("points", function(env, sender) Points:OnSync(env, sender) end)
    end
    -- What was kept for a core that this client has by now (CoreManager initializes first).
    self:ReplayAllWaiting()
    -- Back from an absence: what this client missed, asked for once the login settles (launch blocker 1).
    if GuildOS.Compat and GuildOS.Compat.After then
        GuildOS.Compat.After(15 + math.random(0, 15), function()
            if IsInGuild() then
                self:Probe("")
                local core = self:ActiveCore()
                if core ~= "" then self:Probe(core) end
            end
        end)
    end
end

-- Internal helpers — always use the active pool via GetDB()
local function cfg()       return Points:Pool().config    end
local function standings()  return Points:Pool().standings end

----------------------------------------------------------------------
-- What the loot rule in force says of the points themselves (#672). A rule from guildos.me that declares
-- the points account ("dkp" or "ep", a balance) says what it earns: so much per boss killed, per raid, on
-- time... (`earn`, by its `auto`); one that declares "gp" says the GP everyone starts with (`start`, the
-- base GP). While such a rule is in force its figures are the pool's: the boss award, the raid's end and
-- the base GP read them, whatever the pool's own settings and switches say, and the Accounts tab shows
-- them read-only. A figure the rule leaves out (an `auto` it names no earn for) is 0, as the site means.
-- The ready-made rules the game builds (FromLegacy) declare no such account: the pool's settings stay.
----------------------------------------------------------------------
local RULE_EARNS = { bossAward = "boss", raidAward = "raid", onTimeAward = "ontime", lateAward = "late",
    stayedAward = "stayed", leftEarlyAward = "leftearly" }
Points.RULE_EARNS = RULE_EARNS

function Points:RuleFigures(rule)
    if type(rule) ~= "table" or type(rule.accounts) ~= "table" then return nil end
    local out
    for _, a in ipairs(rule.accounts) do
        if type(a) == "table" and a.type == "balance" then
            if a.key == "dkp" or a.key == "ep" then
                out = out or {}
                for key in pairs(RULE_EARNS) do out[key] = out[key] or 0 end
                for _, e in ipairs(type(a.earn) == "table" and a.earn or {}) do
                    local v = type(e) == "table" and tonumber(e.value)
                    for key, auto in pairs(RULE_EARNS) do
                        if v and v > 0 and e.auto == auto then out[key] = out[key] + math.floor(v) end
                    end
                end
            elseif a.key == "gp" and tonumber(a.start) then
                out = out or {}
                out.baseGP = math.max(0, math.floor(a.start))
            end
        end
    end
    return out
end

-- The rule's figures over the pool of `coreName` (nil: the pool in scope, else the active core's): the rule in
-- force when that pool is the raid's, else the core's own rule (LootRule:For).
function Points:RuleFiguresFor(coreName)
    local LR = GuildOS.LootRule
    if not (LR and LR.Active and LR.For) then return nil end
    local CM = GuildOS.CoreManager
    local active = CM and CM.GetActiveName and CM:GetActiveName() or ""
    local core = coreName
    if core == nil then core = self.scope end
    if core == nil or core == active or core == ownerOf(active) then return self:RuleFigures(LR:Active()) end
    return self:RuleFigures(LR:For(core))
end

-- One of the points' settings as it applies now: the rule's figure while the rule sets it (and true), else the
-- pool's own.
function Points:Setting(key, coreName)
    local f = self:RuleFiguresFor(coreName)
    if f and f[key] ~= nil then return f[key], true end
    local pool = coreName == nil and self:Pool() or self:GetDBForCore(coreName)
    return pool and pool.config and pool.config[key]
end

-- The base GP everyone's GP starts from.
function Points:BaseGP(coreName) return tonumber((self:Setting("baseGP", coreName))) or 0 end

-- An entry's own name: the second, sixteen random bits, then who made it (a short hash of the
-- author's name) and a count that only grows while this client runs. The first two alone, as every
-- entry was named before, met too often: a share to each of forty raiders is forty entries in one
-- second, one batch in ninety carried two with one name, and every other officer's client dropped the
-- second as already applied. Old names are still names: nothing reads inside one.
local opSeq = 0
local function authorId()
    local name = GuildOS.Compat.PlayerName() or ""
    local h = 0
    for i = 1, #name do h = (h * 31 + name:byte(i)) % 0x10000 end
    return h
end
local function newOp()
    opSeq = opSeq + 1
    return string.format("%X-%04X.%04X.%X", GetServerTime(), math.random(0, 0xFFFF), authorId(), opSeq)
end

----------------------------------------------------------------------
-- Accessors
----------------------------------------------------------------------
-- The pool `coreName` names: nil is the active core's, "" the guild's own.
local function poolOf(coreName)
    if coreName == nil then return Points:Pool() end
    return Points:GetDBForCore(coreName) or nowhere()
end

-- Whether what this module just wrote may be told to the other officers: never an entry for a core
-- this client has no pool for (written nowhere here, it would be applied elsewhere alone).
local function canTell()
    return GuildOS.SyncService ~= nil and Points:GetDB() ~= nil
end

-- `coreName` (issue #338): another core's pool than the active one's, when a core picks its own loot
-- system.
-- The "Loot Council" mode did nothing apart from DKP (audit R9, B16): a pool saved with it, or a snapshot
-- from a client before, reads as DKP.
local function modeOf(mode)
    if mode == "council" then return "dkp" end
    return mode
end

-- EPGP whenever the loot system in force for the pool is EPGP (#661): a guild whose EPGP comes from the
-- site's rule (#613), the night's rule or a core's rule never went through SetLootSystem, and its pool
-- kept the DKP mode it was saved with, so the Accounts tab said DKP and new entries took no EP/GP side.
-- The standings are the same rows in either mode; nothing is written here.
local function systemOfPool(coreName)
    if not (GuildOS.GetLootSystem and GuildOS.db) then return nil end
    local core = coreName
    if core == nil then core = Points:ActiveCore() end
    local CM = GuildOS.CoreManager
    local active = CM and CM.GetActiveName and CM:GetActiveName() or ""
    -- The raid's own core (or the guild, with none) also follows the night's rule.
    if core == active or (core == "" and not (CM and CM.GetCore and CM:GetCore(active))) then
        return GuildOS:GetLootSystem()
    end
    return GuildOS:GetLootSystem(core)
end

-- The mode saved on the pool, the loot system aside: what SetLootSystem moves.
function Points:SavedMode(coreName) return modeOf(poolOf(coreName).mode) end

function Points:GetMode(coreName)
    local mode = self:SavedMode(coreName)
    if mode ~= "epgp" then
        if systemOfPool(coreName) == "epgp" then return "epgp" end
    end
    return mode
end

function Points:SetMode(mode, coreName)
    if not GuildOS:IsOfficer() then return end
    if mode ~= "dkp" and mode ~= "epgp" then return end
    poolOf(coreName).mode = mode
    self:StampKey(poolOf(coreName), "mode")
    self:BroadcastSettings(coreName)
    self:Refresh()
end

-- The key a name typed in the points window means. On retail a guildmate on a connected realm is typed
-- with their realm ("Ana-Gallywix"), and a name without one is this realm's (issue #185); elsewhere the
-- name on this client's realm, as always.
function Points:KeyOf(name)
    if GuildOS.Client.isRetail then return GuildOS:KeyOfRosterName(name) end
    return GuildOS:GetPlayerKey(name, GetRealmName())
end

-- Whether `key` can be a player's: its name (before the realm) holds a letter and none of the signs no
-- WoW name has. A "*" typed as everyone in the Accounts tab became a player named "*" (2.16.14): such a
-- key is refused when given, never made a standing by an entry or a snapshot, and dropped where it was
-- kept (Tidy). To give the whole raid, Award Raid.
local NOT_IN_NAMES = "[%*%?%%,;:!@#%$&%+=<>/\\|\"%(%)%[%]{}~%^`]"
function Points.IsName(key)
    if type(key) ~= "string" then return false end
    local short = (key:match("^([^-]*)") or ""):match("^%s*(.-)%s*$")
    if short == "" or not short:find("[%a\128-\255]") then return false end
    return not short:find(NOT_IN_NAMES)
end

-- Drops from a pool's standings every key no player can have (IsName). Returns how many went.
function Points:Tidy(pool)
    pool = pool or self:Pool()
    local stnd, n = type(pool) == "table" and pool.standings, 0
    if type(stnd) ~= "table" then return 0 end
    for key in pairs(stnd) do
        if not Points.IsName(key) then stnd[key] = nil; n = n + 1 end
    end
    return n
end

function Points:Get(key)
    local s = standings()[key]
    return s and s.current or cfg().startingPoints
end

-- Sorted standings list: { { key, name, class, current, earned, spent }, ... }
function Points:GetStandings()
    local list = {}
    self:Tidy()
    for key, s in pairs(standings()) do
        list[#list + 1] = {
            key = key, name = s.name or (key:match("^([^-]+)") or key),
            class = s.class or "", current = s.current or 0,
            earned = s.earned or 0, spent = s.spent or 0,
        }
    end
    -- EPGP reads the list by priority (issue #319).
    local epgp = self:GetMode() == "epgp"
    if epgp then
        for _, row in ipairs(list) do row.pr = self:PR(row.key) end
    end
    table.sort(list, function(a, b)
        if epgp and a.pr ~= b.pr then return a.pr > b.pr end
        if a.current ~= b.current then return a.current > b.current end
        return a.name:lower() < b.name:lower()
    end)
    return list
end

function Points:GetLog(limit)
    local log = self:Pool().log
    if not limit or limit >= #log then return log end
    local out = {}
    for i = 1, limit do out[i] = log[i] end
    return out
end

----------------------------------------------------------------------
-- Event entries
----------------------------------------------------------------------
function Points:MakeEntry(key, delta, reason, kind)
    -- Retail names a guildmate with their realm, as its loot history does: two namesakes on connected
    -- realms are two standings (ADR-0026). Elsewhere the name alone, as always.
    local short = GuildOS.Client.isRetail and key or (key:match("^([^-]+)") or key)
    local class = (GuildOS.db.members[key] and GuildOS.db.members[key].class) or ""
    -- Tag with the active core so receivers can route to the right pool
    local coreName = self:ActiveCore()
    return {
        op = newOp(), key = key, name = short, class = class,
        delta = delta, reason = reason or "", kind = kind or "adjust",
        author = GuildOS.Compat.PlayerName(), ts = GetServerTime(),
        core = coreName,
    }
end

-- What an entry moves on its player's standing, and nothing else: no history line, no weekly figure.
-- ApplyEntry's first step, and what a snapshot's receiver plays again of its own entries (OnSync).
local function moveStanding(pool, e)
    if not Points.IsName(e.key) then return end   -- no player's: its line stays in the history, no standing
    local stnd = pool.standings
    local s = stnd[e.key]
    if not s then
        s = {
            current = (pool.config and pool.config.startingPoints or 0),
            earned = 0, spent = 0, name = e.name, class = e.class,
        }
        stnd[e.key] = s
    end
    if e.name then s.name = e.name end
    if e.class and e.class ~= "" then s.class = e.class end
    s.current = (s.current or 0) + e.delta
    -- EPGP names the side an entry moves (issue #319): decay takes from what was earned (EP) and from
    -- what was spent (GP), which no sign alone can say.
    if e.acct == "ep" then
        s.earned = math.max(0, (s.earned or 0) + e.delta)
    elseif e.acct == "gp" then
        s.spent = math.max(0, (s.spent or 0) - e.delta)
    elseif e.delta >= 0 then
        s.earned = (s.earned or 0) + e.delta
    else
        s.spent = (s.spent or 0) + (-e.delta)
    end
end

-- The standings op ids a pool lists (launch blocker 1): every entry it applied, in the order applied,
-- newest last, and `floor`, the latest second of an op it no longer lists or never could (an op from
-- before this list, from before the pool had one). Every op above the floor that its standings hold is
-- listed: what its snapshot says it holds, so a receiver can tell which of its own entries it lacks.
-- Beside it, `buckets`: for every ten minutes of op time (an op's name starts with its second), how many
-- ops the pool holds from then and the sum of their digests, never let go before BUCKET_KEEP. Two pools
-- hold the same ops of a bucket when both figures match; the list tells ops apart inside the newest ones,
-- the buckets beyond them. `bucketsFrom`: the second from which the buckets count every op (0: always).
local BUCKET = 600                 -- seconds of op time one bucket counts
local BUCKET_KEEP = 30 * 86400     -- seconds of op time the buckets go back
local DIGEST_MOD = 4294967291      -- the largest prime below 2^32
local SUM_MOD = 4294967296
local function opTime(op)
    local hex = type(op) == "string" and op:match("^(%x+)%-")
    return hex and tonumber(hex, 16) or 0
end
Points.OpTime = opTime

-- An op's digest: 32 bits, as eight hex digits here and four bytes on the wire. An op this pool holds only by
-- a snapshot's digest is listed as its bucket's second and the digest ("6AC07D00-#1a2b3c4d"), so its bucket is
-- known like any op's. Two ops meet one digest about once in four billion pairs.
local function digest(op)
    if type(op) ~= "string" then return nil end
    local only = op:match("^%x+%-#(%x+)$") or (op:byte(1) == 35 and op:sub(2))
    if only then return only end
    local h = #op
    for i = 1, #op do h = (h * 31 + op:byte(i)) % DIGEST_MOD end
    return string.format("%08x", h)
end
Points.Digest = digest
local function digestOnly(op) return op:find("-#", 1, true) ~= nil or op:byte(1) == 35 end
-- Whether `op` can only be told apart one by one: known by its digest alone, or named with no second (a raid's
-- end award, "S<night>-<tag>-<key>", kept so for the clients from before; any name from before), whose bucket
-- no figure counts. Covered, Ahead and Behind check such an op against the sender's list, wherever it falls.
local function oneByOne(op) return digestOnly(op) or opTime(op) == 0 end
-- Whether `pool` holds the op with no second `op` (its time-less list, kept 30 days): applied already, though
-- its mark in appliedOps may be trimmed by then (OPS_KEEP). Set up by knownOf.
local heldTimeless
local function digestBytes(hex)
    local n = tonumber(hex, 16) or 0
    return string.char(math.floor(n / 16777216) % 256, math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
end
local function bytesDigest(b)
    local b1, b2, b3, b4 = b:byte(1, 4)
    return string.format("%08x", ((b1 * 256 + b2) * 256 + b3) * 256 + b4)
end
local function bucketOf(op) return math.floor(opTime(op) / BUCKET) end

local function knownOf(pool)
    local k = pool.knownOps
    if type(k) ~= "table" or type(k.list) ~= "table" then
        -- A pool with a past has ops this list never saw: none of them is vouched for.
        local past = next(pool.standings or {}) ~= nil or #(pool.log or {}) > 0
        k = { list = {}, floor = past and GetServerTime() or 0 }
        pool.knownOps = k
    end
    if type(k.buckets) ~= "table" then
        -- Buckets from now on; a pool with ops before them counts none of those.
        k.buckets = {}
        k.bucketsFrom = (#k.list > 0 or (tonumber(k.floor) or 0) > 0) and GetServerTime() or 0
    end
    return k
end
heldTimeless = function(pool, op)
    if type(op) ~= "string" or opTime(op) ~= 0 then return false end
    local t = knownOf(pool).timeless
    return type(t) == "table" and t[digest(op)] ~= nil
end

-- A bucket: { count, sum of digests, the digests (hex) }. The digests are what a snapshot's receiver checks
-- its own against when the two buckets differ (Covered); a bucket whose digests are not all known has none.
local function bucketAdd(k, op)
    local t = opTime(op)
    if t < GetServerTime() - BUCKET_KEEP then return end
    local b = math.floor(t / BUCKET)
    local cell = k.buckets[b]
    if type(cell) ~= "table" then cell = { 0, 0, {} }; k.buckets[b] = cell end
    local hx = digest(op)
    cell[1] = cell[1] + 1
    cell[2] = (cell[2] + tonumber(hx, 16)) % SUM_MOD
    if type(cell[3]) == "table" then cell[3][#cell[3] + 1] = hx end
end
-- The four-byte digests of bucket `b` of `pool`, as a set, or nil when they are not all known.
local function bucketSet(pool, b)
    local cell = knownOf(pool).buckets[b]
    if type(cell) ~= "table" then return {} end
    if type(cell[3]) ~= "table" or #cell[3] ~= cell[1] then return nil end
    local set = {}
    for _, hx in ipairs(cell[3]) do set[digestBytes(hx)] = true end
    return set
end

-- Each pool's list read as digests, kept beside it for the session (never saved): `hex` and `bin` (four
-- bytes) of each op in the list's order, `has` the set of its four-byte digests and `binOf` each op's. Kept as
-- the list grows (know) and rebuilt only when the list was changed some other way (a /reload, a load).
local caches = setmetatable({}, { __mode = "k" })
local function cacheOf(pool)
    local k = knownOf(pool)
    local c = caches[pool]
    if c and c.list == k.list and c.n == #k.list and c.last == k.list[#k.list] then return c end
    c = { list = k.list, hex = {}, bin = {}, bk = {}, has = {}, binOf = {}, n = #k.list, last = k.list[#k.list] }
    for i, op in ipairs(k.list) do
        local hx = digest(op)
        local b = digestBytes(hx)
        c.hex[i], c.bin[i], c.bk[i], c.has[b], c.binOf[op] = hx, b, bucketOf(op), true, b
    end
    caches[pool] = c
    return c
end
-- The four-byte digest of `op`, from `c` (cacheOf) when the pool lists it.
local function binOf(c, op)
    return (c and c.binOf[op]) or digestBytes(digest(op))
end

-- `inBucket`: false for an op whose bucket comes from a snapshot's (TakeSnapshot) and is counted there.
local function know(pool, op, inBucket)
    if type(op) ~= "string" then return end
    local k = knownOf(pool)
    local c = caches[pool]
    if c and not (c.list == k.list and c.n == #k.list and c.last == k.list[#k.list]) then c = nil end
    k.list[#k.list + 1] = op
    if inBucket ~= false then bucketAdd(k, op) end
    if c then
        local hx = digest(op)
        local b = digestBytes(hx)
        c.n = c.n + 1
        c.hex[c.n], c.bin[c.n], c.bk[c.n], c.has[b], c.binOf[op], c.last = hx, b, bucketOf(op), true, b, op
    end
    while #k.list > KNOWN_MAX do
        local gone = table.remove(k.list, 1)
        k.floor = math.max(tonumber(k.floor) or 0, opTime(gone))
        if c then
            local b = table.remove(c.bin, 1)
            table.remove(c.hex, 1)
            table.remove(c.bk, 1)
            c.has[b], c.binOf[gone] = nil, nil
            c.n = c.n - 1
        end
    end
end

-- What a pool holds, as a snapshot or a probe says it: the newest KNOWN_SEND ops whole (a receiver marks them
-- applied), every other op it lists as a digest, grouped by bucket (`opsByBucket`), the second its list vouches
-- from (`opsSince`: every op it holds from then is listed; nil, every op it ever held), the second from which
-- the list stands for whole buckets (`opsCut`), the buckets' figures, and, for the buckets `full` names, every
-- digest of theirs (`opsDigests`).
local scratchBuckets = {}   -- [bucket] = its digests for one send, reused (#519)
function Points:SnapshotOps(pool, full)
    local k = knownOf(pool)
    local c = cacheOf(pool)
    local n = #k.list
    local first = math.max(1, n - KNOWN_SEND + 1)
    local ops, byBucket = {}, scratchBuckets
    for _, cell in pairs(byBucket) do cell.n = 0 end
    for i = 1, n do
        local op = k.list[i]
        if i >= first and not digestOnly(op) then
            ops[#ops + 1] = op
        else
            local b = c.bk[i]
            local cell = byBucket[b]
            if not cell then cell = { n = 0 }; byBucket[b] = cell end
            cell.n = cell.n + 1
            cell[cell.n] = c.bin[i]
        end
    end
    local grouped = {}
    for b, bins in pairs(byBucket) do
        if bins.n > 0 then grouped[#grouped + 1] = { b, table.concat(bins, "", 1, bins.n) } else byBucket[b] = nil end
    end
    local floor = tonumber(k.floor) or 0
    local horizon = math.floor((GetServerTime() - BUCKET_KEEP) / BUCKET)
    local buckets = {}
    for b, cell in pairs(k.buckets) do
        if b < horizon then k.buckets[b] = nil else buckets[#buckets + 1] = { b, cell[1], cell[2] } end
    end
    local digests
    for _, b in ipairs(full or {}) do
        local cell = k.buckets[b]
        if type(cell) == "table" and type(cell[3]) == "table" and #cell[3] == cell[1] then
            local bins = {}
            for i, hx in ipairs(cell[3]) do bins[i] = digestBytes(hx) end
            digests = digests or {}
            digests[#digests + 1] = { b, table.concat(bins) }
        end
    end
    -- The ops with no second, by day of their entry, whole for BUCKET_KEEP.
    local byDay, timeless = {}, {}
    local oldest = GetServerTime() - BUCKET_KEEP
    for hx, ts in pairs(type(k.timeless) == "table" and k.timeless or {}) do
        if (tonumber(ts) or 0) < oldest then
            k.timeless[hx] = nil
        else
            local day = math.floor(ts / 86400)
            byDay[day] = byDay[day] or {}
            byDay[day][#byDay[day] + 1] = digestBytes(hx)
        end
    end
    for day, bins in pairs(byDay) do timeless[#timeless + 1] = { day, table.concat(bins) } end
    return {
        opsTimeless = timeless,
        ops = ops, opsSince = floor > 0 and floor + 1 or nil, opsByBucket = grouped,
        opsCut = floor > 0 and (math.floor(floor / BUCKET) + 1) * BUCKET or 0,
        opsBuckets = buckets, opsFrom = tonumber(k.bucketsFrom) or 0, opsDigests = digests,
    }
end

-- What a snapshot or a probe says its sender holds, read for `pool`: `held(op)` and its figures. nil
-- without ops (a client from before). Its tables are reused by the next read: what must outlive it is copied.
local scratch = { have = {}, theirs = {}, hashed = {}, buckets = {}, digests = {}, wholeBins = {}, timeless = {} }
local function clear(t) for key in pairs(t) do t[key] = nil end end
local function readBins(list, into, cap)
    local n = 0
    for _, cell in ipairs(type(list) == "table" and list or {}) do
        local b, blob = type(cell) == "table" and tonumber(cell[1]), type(cell) == "table" and cell[2]
        if b and type(blob) == "string" then
            for i = 1, #blob - 3, 4 do
                n = n + 1
                if n > cap then return end
                into(b, blob:sub(i, i + 3))
            end
        end
    end
end
function Points:ReadHeld(d, pool)
    if type(d.ops) ~= "table" then return nil end
    local have, theirs, hashed, buckets, digests = scratch.have, scratch.theirs, scratch.hashed, scratch.buckets, scratch.digests
    clear(have); clear(hashed); clear(buckets); clear(digests)
    for i = #theirs, 1, -1 do theirs[i] = nil end
    for i, op in ipairs(d.ops) do
        if i > KNOWN_SEND * 2 then break end
        if type(op) == "string" and #op <= 64 and not have[op] then
            have[op] = true
            theirs[#theirs + 1] = op
        end
    end
    -- Keyed by the four bytes as they came: no digest is formatted for an op this pool does not ask about.
    readBins(d.opsByBucket, function(b, bin) hashed[bin] = b end, KNOWN_MAX)
    clear(scratch.timeless)
    readBins(d.opsTimeless, function(day, bin) scratch.timeless[bin] = day end, 20000)
    readBins(d.opsDigests, function(b, bin)
        local set = digests[b]
        if not set then set = {}; digests[b] = set end
        set[bin] = true
    end, KNOWN_MAX * 4)
    for i, cell in ipairs(type(d.opsBuckets) == "table" and d.opsBuckets or {}) do
        if i > 20000 then break end
        if type(cell) == "table" and tonumber(cell[1]) and tonumber(cell[2]) and tonumber(cell[3]) then
            buckets[tonumber(cell[1])] = { tonumber(cell[2]), tonumber(cell[3]) }
        end
    end
    local c = pool and cacheOf(pool)
    local h = scratch.h or {}
    scratch.h = h
    h.have, h.theirs, h.hashed, h.buckets, h.digests = have, theirs, hashed, buckets, digests
    h.timeless, h.toldTimeless = scratch.timeless, type(d.opsTimeless) == "table"
    h.since, h.cut, h.from = tonumber(d.opsSince), tonumber(d.opsCut) or 0, tonumber(d.opsFrom) or 0
    h.bucketed = type(d.opsBuckets) == "table"
    h.want = type(d.want) == "table" and d.want or nil
    -- Each op of the full list counts by its digest too (an op this pool lists by digest only).
    clear(scratch.wholeBins)
    h.wholeBins = scratch.wholeBins
    for _, op in ipairs(theirs) do h.wholeBins[binOf(c, op)] = true end
    h.held = h.held or function(op)
        local bin = binOf(h.cache, op)
        return h.have[op] or h.hashed[bin] or h.wholeBins[bin] or h.timeless[bin] or false
    end
    h.cache = c
    return h
end

-- The entries of `pool`'s history that a snapshot's sender did not hold (`held` says no), oldest first.
function Points:Missing(pool, held)
    local missing, log = {}, pool.log or {}
    for i = #log, 1, -1 do
        local l = log[i]
        if type(l) == "table" and type(l.op) == "string" and not held(l.op) and type(l.key) == "string"
            and tonumber(l.delta) then
            missing[#missing + 1] = l
        end
    end
    return missing
end

-- Whether `pool` is a fresh one, a new install's: no op applied, no history, no standings. It takes the
-- first standings it hears.
function Points:Fresh(pool)
    return next(pool.standings or {}) == nil and #(pool.log or {}) == 0 and (tonumber(pool.appliedCount) or 0) == 0
        and #knownOf(pool).list == 0
end

-- The buckets before the sender's cut (`h`) that this pool and the sender both count whole, and that
-- differ: `fn(b, mine, theirs)` for each.
local function eachDiffering(pool, h, fn)
    local k = knownOf(pool)
    local from = math.ceil(math.max(h.from, tonumber(k.bucketsFrom) or 0) / BUCKET)
    local horizon = math.floor((GetServerTime() - BUCKET_KEEP) / BUCKET)
    local cutB = math.floor(h.cut / BUCKET)
    local seen = {}
    local function one(b)
        if seen[b] or b >= cutB or b < from or b < horizon then return end
        seen[b] = true
        local mine, theirs = k.buckets[b] or { 0, 0 }, h.buckets[b] or { 0, 0 }
        if mine[1] ~= theirs[1] or mine[2] ~= theirs[2] then return fn(b, mine, theirs) end
    end
    for b in pairs(k.buckets) do if one(b) == false then return false end end
    for b in pairs(h.buckets) do if one(b) == false then return false end end
    return true
end

-- Whether every op `pool` holds is held by the sender `h` describes (ReadHeld): the only snapshot whose
-- standings may replace this pool's (adoption). Where the sender lists its ops (from its cut on, and every op
-- this pool lists by digest only), op by op. Before it, bucket by bucket: a bucket that differs is covered
-- only when this pool holds nothing there, or when the sender sent that bucket's digests and holds every one
-- of this pool's. Returns false and the differing buckets whose digests it lacked, to ask for (Probe).
function Points:Covered(pool, h)
    local k = knownOf(pool)
    local function check(op)
        if type(op) ~= "string" then return true end
        if oneByOne(op) or opTime(op) >= h.cut then return h.held(op) end
        return true   -- before the sender's cut: the buckets say
    end
    for _, l in ipairs(pool.log or {}) do
        if type(l) == "table" and not check(l.op) then return false end
    end
    for _, op in ipairs(k.list) do
        if not check(op) then return false end
    end
    -- Every op with no second this pool holds, past its list too, for as long as both keep them (a day's margin).
    local recent = GetServerTime() - BUCKET_KEEP + 86400
    for hx, ts in pairs(type(k.timeless) == "table" and k.timeless or {}) do
        if (tonumber(ts) or 0) >= recent then
            local bin = digestBytes(hx)
            if not (h.timeless[bin] or h.hashed[bin] or h.wholeBins[bin]) then return false end
        end
    end
    if h.cut <= 0 then return true end
    if not h.bucketed then return false end
    local want, ok = {}, true
    eachDiffering(pool, h, function(b, mine)
        if mine[1] == 0 then return end
        local theirs = h.digests[b]
        local set = theirs and bucketSet(pool, b)
        if not set then ok = false; want[#want + 1] = b; return end
        for bin in pairs(set) do
            if not theirs[bin] then ok = false; return end
        end
    end)
    return ok, want
end

-- Whether the sender `h` describes lacks something this pool holds: an op it can tell apart, or a bucket
-- where it does not hold the same (a probe's answerer re-sends and answers then).
function Points:Ahead(pool, h)
    local k = knownOf(pool)
    for _, op in ipairs(k.list) do
        if (oneByOne(op) or opTime(op) >= h.cut) and not h.held(op) then return true end
    end
    local recent = GetServerTime() - BUCKET_KEEP + 86400
    for hx, ts in pairs(type(k.timeless) == "table" and k.timeless or {}) do
        local bin = digestBytes(hx)
        if (tonumber(ts) or 0) >= recent and not (h.timeless[bin] or h.hashed[bin] or h.wholeBins[bin]) then return true end
    end
    local ahead = false
    eachDiffering(pool, h, function(_, mine) if mine[1] > 0 then ahead = true end end)
    return ahead
end

-- Clients from before EPGP's two sides (SIDES_SINCE) read an EP taken back, a decay's GP or an undo's
-- refund by its sign alone: a snapshot after those sets them right, but only while one is around (heard
-- within LEGACY_WINDOW, by its addon version in the guild's broadcasts or on a points message). Every
-- snapshot can carry another officer's stale view, so none goes out for nothing.
function Points:NoteVersion(ver)
    local a, b, c = (type(ver) == "string" and ver or ""):match("^(%d+)%.(%d+)%.(%d+)$")
    if not a then return end
    local x, y, z = SIDES_SINCE:match("^(%d+)%.(%d+)%.(%d+)$")
    a, b, c, x, y, z = tonumber(a), tonumber(b), tonumber(c), tonumber(x), tonumber(y), tonumber(z)
    if a < x or (a == x and (b < y or (b == y and c < z))) then self.oldSidesAt = GetTime() end
end
function Points:OldSidesHeard()
    local window = GuildOS.CommSystem and GuildOS.CommSystem.LEGACY_WINDOW or 1800
    return self.oldSidesAt ~= nil and GetTime() - self.oldSidesAt < window
end

-- Apply an entry to a specific pool (nil → active pool).
function Points:ApplyEntry(e, pool)
    if not e or not e.key or not e.delta then return end
    pool = pool or self:Pool()
    local k = knownOf(pool)   -- before the standings move: a pool's first entry is no past (knownOf)
    moveStanding(pool, e)
    if e.op then
        know(pool, e.op)
        -- An op named with no second (a raid's end award): kept by its digest and its entry's second for
        -- BUCKET_KEEP, past the list, and told whole in every snapshot (opsTimeless), so no snapshot that
        -- lacks it is ever taken (Covered).
        if type(e.op) == "string" and opTime(e.op) == 0 and not digestOnly(e.op) then
            k.timeless = type(k.timeless) == "table" and k.timeless or {}
            k.timeless[digest(e.op)] = tonumber(e.ts) or GetServerTime()
        end
    end
    -- What a reason has given this week, for its weekly cap (issue #309).
    if e.rk and e.delta > 0 then
        local week, now = self:Week(e.ts), self:Week()
        pool.weekly = pool.weekly or {}
        -- This week's and last week's are kept, counted from today and not from the entry: an entry
        -- dated weeks ago, arriving late from another officer, used to wipe this week's count and the
        -- cap paid again. Anything else (a week counted another way before among it) goes.
        for w in pairs(pool.weekly) do
            if w ~= now and w ~= now - 1 then pool.weekly[w] = nil end
        end
        if week == now or week == now - 1 then
            local t = pool.weekly[week] or {}
            pool.weekly[week] = t
            local wk = e.key .. "|" .. e.rk
            t[wk] = (t[wk] or 0) + e.delta
        end
    end
    -- A bank donation's EP (Snuchyboochy): its ledger line, granted once, on every officer's client.
    if type(e.lid) == "string" then self:NoteBankDone(pool, e.lid, e.bt, e.bs) end
    local log = pool.log
    table.insert(log, 1, {
        ts = e.ts, key = e.key, name = e.name, delta = e.delta,
        reason = e.reason, author = e.author, kind = e.kind, rk = e.rk, lid = e.lid,
        -- Its name and side: a snapshot from an officer who lacks it is played again on top (OnSync).
        op = e.op, acct = e.acct,
    })
    while #log > LOG_MAX do table.remove(log) end
end

-- Mark an op as applied in a specific pool (nil → active pool). Each op holds its place in the order
-- applied (an op from before holds `true`, the oldest of all): past OPS_MAX the oldest go and the
-- newest OPS_KEEP stay (audit R15). Wiping the whole set let an op resent just after apply twice.
function Points:MarkApplied(op, pool)
    if not op then return end
    pool = pool or self:Pool()
    if not pool.appliedOps[op] then
        local seq = (tonumber(pool.appliedSeq) or 0) + 1
        pool.appliedSeq = seq
        pool.appliedOps[op] = seq
        pool.appliedCount = (pool.appliedCount or 0) + 1
        if pool.appliedCount > OPS_MAX then
            local count = 0
            for k, at in pairs(pool.appliedOps) do
                if type(at) ~= "number" or at <= seq - OPS_KEEP then
                    pool.appliedOps[k] = nil
                else
                    count = count + 1
                end
            end
            pool.appliedCount = count
        end
    end
end

local function publishDelta(entries)
    if canTell() then
        publish("delta", { entries = entries })
    end
end

----------------------------------------------------------------------
-- Officer mutations
----------------------------------------------------------------------
----------------------------------------------------------------------
-- The caps (issue #309): how much of an earning still fits.
----------------------------------------------------------------------
-- The guild's named reasons to earn: { { key, name, value, weekly }, ... } (weekly 0 or nil: no cap).
function Points:GetReasons(pool)
    local c = (pool or self:Pool()).config
    return (c and type(c.reasons) == "table") and c.reasons or {}
end

function Points:GetReason(rk, pool)
    for _, r in ipairs(self:GetReasons(pool)) do
        if r.key == rk then return r end
    end
    return nil
end

-- Add, change (same key) or, with no value, remove a named reason. Officer only.
function Points:SetReason(rk, name, value, weekly)
    if not GuildOS:IsOfficer() then return false end
    rk = tostring(rk or ""):lower():gsub("[^a-z0-9]", ""):sub(1, 8)
    if rk == "" then return false end
    local c = self:Pool().config
    local list = {}
    for _, r in ipairs(self:GetReasons()) do
        if r.key ~= rk then list[#list + 1] = r end
    end
    value = tonumber(value)
    if value and value > 0 then
        if #list >= MAX_REASONS then return false end
        list[#list + 1] = {
            key = rk, name = strtrim(tostring(name or rk)):sub(1, 40), value = math.floor(value),
            weekly = math.max(0, math.floor(tonumber(weekly) or 0)),
        }
    end
    c.reasons = list
    self:StampKey(self:Pool(), "reasons:" .. rk)
    self:BroadcastSettings()
    self:Refresh()
    return true
end

-- The week a reason's cap counts in: the game's own, from one weekly reset of the region to the next
-- (RaidTracker:GetWeekNum, the lockout week). It used to be a week of the calendar from Thursday 00:00
-- UTC, in the middle of the raid week: the cap paid on Wednesday night and again on Thursday morning.
function Points:Week(ts)
    ts = tonumber(ts) or GetServerTime()
    local RT = GuildOS.RaidTracker
    if RT and RT.GetWeekNum then return RT:GetWeekNum(ts) end
    return math.floor(ts / WEEK)
end

-- What `rk` has given `key` in the week of `ts`.
function Points:WeeklyEarned(key, rk, ts, pool)
    pool = pool or self:Pool()
    local t = pool.weekly and pool.weekly[self:Week(ts)]
    return (t and t[key .. "|" .. rk]) or 0
end

-- This week's figures of a snapshot into this client's: the higher of each. An officer who missed the
-- entries of a named reason, and only got the snapshot, used to pay its weekly cap again.
function Points:MergeWeekly(pool, weekly)
    if type(weekly) ~= "table" or type(weekly.v) ~= "table" then return end
    local week = self:Week()
    if weekly.w ~= week then return end
    pool.weekly = pool.weekly or {}
    local t = pool.weekly[week] or {}
    pool.weekly[week] = t
    for wk, n in pairs(weekly.v) do
        if type(wk) == "string" and #wk <= 160 and type(n) == "number" and n > 0 and n < math.huge then
            local key, rk = wk:match("^(.+)|([a-z0-9]+)$")
            if key then
                wk = GuildOS:LocalMemberKey(key) .. "|" .. rk
                t[wk] = math.max(t[wk] or 0, math.floor(n))
            end
        end
    end
end

-- How much of `amount` `key` may still earn, and what held the rest back ("weekly", "cap" or nil).
-- EPGP has no cap: EP only matters against GP.
function Points:Room(key, amount, rk, pool)
    pool = pool or self:Pool()
    local c, why = pool.config or {}, nil
    local reason = rk and self:GetReason(rk, pool)
    if reason and (reason.weekly or 0) > 0 then
        local left = math.max(0, reason.weekly - self:WeeklyEarned(key, rk, nil, pool))
        if left < amount then amount, why = left, "weekly" end
    end
    local cap = tonumber(c.cap) or 0
    if cap > 0 and pool.mode ~= "epgp" and not (pool == self:Pool() and self:GetMode() == "epgp") then
        local s = pool.standings[key]
        local left = math.max(0, cap - (s and s.current or c.startingPoints or 0))
        if left < amount then amount, why = left, "cap" end
    end
    return amount, why
end

-- An earning as an entry, held to the caps. What did not fit is said in the entry's reason, and an
-- earning that fits nowhere still leaves its line in the history, with nothing added.
function Points:EarnEntry(key, amount, reason, kind, rk)
    local fits, why = self:Room(key, amount, rk)
    reason = reason or ""
    if why == "cap" then
        reason = string.format(L["%s (cap reached: %d of %d)"], reason, fits, amount)
    elseif why == "weekly" then
        reason = string.format(L["%s (weekly cap reached: %d of %d)"], reason, fits, amount)
    end
    local e = self:MakeEntry(key, fits, reason, kind)
    e.rk = rk
    if self:GetMode() == "epgp" then e.acct = "ep" end
    return e
end

-- Award (positive) or charge (negative) a single player. reason is free text. An award is held to the
-- caps; a refund or an undo (any other kind) is not.
-- `op`: the entry's name when several officers make the same one (a master looter's WONPAY, launch
-- blocker 5): whoever makes it second makes nothing.
function Points:Adjust(key, amount, reason, kind, rk, op)
    if not GuildOS:IsOfficer() then
        GuildOS:Print(L["|cffFF4444Points are officer-managed.|r"])
        return nil
    end
    if not key or not amount or amount == 0 or not Points.IsName(key) then return nil end
    if op and self:Pool().appliedOps[op] then return nil end
    local e
    if amount > 0 and EARN_KINDS[kind or ""] then
        e = self:EarnEntry(key, amount, reason, kind, rk)
    else
        e = self:MakeEntry(key, amount, reason, kind)
        if self:GetMode() == "epgp" then e.acct = amount < 0 and "gp" or (kind == "undo" and "gp" or "ep") end
    end
    if op then e.op = op end
    self:ApplyEntry(e)
    self:MarkApplied(e.op)
    publishDelta({ e })
    self:Refresh()
    return e
end

function Points:Award(key, amount, reason) return self:Adjust(key, math.abs(amount), reason, "award") end
function Points:Charge(key, amount, reason, op) return self:Adjust(key, -math.abs(amount), reason, "spend", nil, op) end
-- Give back what a charge took: never held to a cap, and in EPGP it comes off the GP.
function Points:Refund(key, amount, reason, op) return self:Adjust(key, math.abs(amount), reason, "undo", nil, op) end

-- One of the guild's named reasons, `times` over (a stack donated, a dungeon run), up to its weekly cap.
function Points:AwardReason(key, rk, times)
    local r = self:GetReason(rk)
    if not r then return nil end
    times = math.max(1, math.floor(tonumber(times) or 1))
    return self:Adjust(key, r.value * times, r.name, "reason", rk)
end

-- The award row of the Loot window's Accounts tab (issue #346): who, a named reason or a typed one,
-- how many times or how many points, and whether it is an award or a charge. A named reason given is
-- its points `times` over, held to its weekly cap; charged, it takes its points `times` over. A typed
-- reason moves `amount` points. Returns the entry, or nil and why ("name", "badname", "amount", "reason").
-- In EPGP a charge may instead take back (`spec.take`, "ep" or "gp") what was given or charged by
-- mistake (#511, Points:Correct); in DKP `take` is ignored and a charge is a charge, as before.
function Points:AwardRow(spec)
    spec = spec or {}
    local name = strtrim(tostring(spec.name or ""))
    if name == "" then return nil, "name" end
    if not Points.IsName(name) then return nil, "badname" end
    local key = self:KeyOf(name)
    if not Points.IsName(key) then return nil, "badname" end
    local times = math.max(1, math.floor(tonumber(spec.times) or 1))
    local take = spec.charge and (spec.take == "ep" or spec.take == "gp") and self:GetMode() == "epgp" and spec.take
    if spec.reason then
        local r = self:GetReason(spec.reason)
        if not r then return nil, "reason" end
        if take then return self:Correct(key, take, r.value * times, r.name) end
        if spec.charge then return self:Charge(key, r.value * times, r.name) end
        return self:AwardReason(key, r.key, times)
    end
    local amount = math.abs(math.floor(tonumber(spec.amount) or 0))
    if amount == 0 then return nil, "amount" end
    local note = strtrim(tostring(spec.note or ""))
    if take then return self:Correct(key, take, amount, note) end
    return self:Adjust(key, spec.charge and -amount or amount, note, spec.charge and "spend" or "award")
end

-- The entry that takes back `amount` of a player's EP or GP (Points:Correct, AdjustMany), not applied yet.
local function correction(self, key, acct, amount, reason)
    reason = strtrim(tostring(reason or ""))
    if reason == "" then reason = L["Correction"] end
    local e = self:MakeEntry(key, acct == "ep" and -amount or amount,
        string.format(acct == "ep" and L["%s (EP taken back)"] or L["%s (GP taken back)"], reason), "correct")
    e.acct = acct
    return e
end

-- An EPGP correction (#511): takes back `amount` of a player's EP ("ep") or GP ("gp"), what an officer
-- gave or charged by mistake. Never below nothing: EP stops at 0 and GP at the base GP (what was spent
-- stops at 0, as ApplyEntry holds it), and the entry says what was taken. Returns the entry, or nil and
-- why ("officer", "mode", "acct", "amount", "floor").
--
-- Its own kind, "correct", with its side named (`acct`). Every client since EPGP's two sides (#319)
-- applies an entry by its side and sign alone, keeps its kind only for the history, and already
-- applies these very shapes: EP taken is a decay's EP line (acct "ep", delta < 0), GP taken an undo's
-- (acct "gp", delta > 0). A client from before #319 reads the side from the sign, as it does a decay or
-- an undo, so a snapshot follows while one is around (OldSidesHeard), as it does after those.
function Points:Correct(key, acct, amount, reason)
    if not GuildOS:IsOfficer() then
        GuildOS:Print(L["|cffFF4444Points are officer-managed.|r"])
        return nil, "officer"
    end
    if self:GetMode() ~= "epgp" then return nil, "mode" end
    if acct ~= "ep" and acct ~= "gp" then return nil, "acct" end
    amount = math.abs(math.floor(tonumber(amount) or 0))
    if not key or amount == 0 then return nil, "amount" end
    local s = standings()[key]
    local held = math.max(0, tonumber(s and (acct == "ep" and s.earned or s.spent)) or 0)
    amount = math.min(amount, held)
    if amount == 0 then return nil, "floor" end
    local e = correction(self, key, acct, amount, reason)
    self:ApplyEntry(e)
    self:MarkApplied(e.op)
    publishDelta({ e })
    if self:OldSidesHeard() then self:BroadcastSnapshot(nil, "sides") end
    self:Refresh()
    return e
end

----------------------------------------------------------------------
-- The same points for several players at once (issue #738): the raid's list in Loot › Accounts.
----------------------------------------------------------------------
-- Everybody in the raid now, and whoever was in it at its first check and is not any more (`left`):
-- { { key, name, class, start = <was there at the start>, left }, ... } by name. The second answer says
-- whether this client saw the raid start.
function Points:RaidPlayers()
    local out, seen = {}, {}
    local RT = GuildOS.RaidTracker
    local session = RT and RT.currentRaid
    local first = type(session) == "table" and type(session.snapshots) == "table" and session.snapshots[1]
    first = type(first) == "table" and type(first.members) == "table" and first.members or nil
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local unit = "raid" .. i
            local nm, realm, class
            if UnitExists(unit) then nm, realm, class = GuildOS.Compat.UnitWholeName(unit) end
            if nm and not GuildOS.Compat.IsSecret(nm) then
                local key = GuildOS:GetPlayerKey(nm, (realm and realm ~= "") and realm or GetRealmName())
                if not seen[key] then
                    seen[key] = true
                    out[#out + 1] = { key = key, name = GuildOS.Client.isRetail and key or nm, class = class,
                        start = (first and first[key]) and true or nil }
                end
            end
        end
    end
    for key, m in pairs(first or {}) do
        if not seen[key] and type(m) == "table" then
            out[#out + 1] = { key = key, name = GuildOS.Client.isRetail and key or m.name or key:match("^([^-]+)") or key,
                class = m.class, start = true, left = true }
        end
    end
    table.sort(out, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    return out, first ~= nil
end

-- What moving `amount` for each player of `who` would do, with nothing moved. `spec`:
--   who    = { { key, class }, ... }
--   acct   = "ep" | "gp" in EPGP; ignored in DKP, which has one balance
--   take   = true to take back (EPGP) or charge (DKP), else to add
--   amount = points each, whole and over 0
--   reason = the key of one of the guild's named reasons (an earning is held to its weekly cap), or nil
--   note   = the reason typed, when none is named
-- Returns { { key, class, before, after, moved, why }, ... }, `moved` what really moves (0: nothing) and `why`
-- what held it ("cap", "weekly", "floor"); or nil and what is missing ("officer", "who", "amount", "note").
-- The reason is asked for: a line of the history that says nothing is one nobody can check later.
function Points:PlanMany(spec)
    spec = spec or {}
    if not GuildOS:IsOfficer() then return nil, "officer" end
    if type(spec.who) ~= "table" or #spec.who == 0 then return nil, "who" end
    local amount = math.floor(tonumber(spec.amount) or 0)
    if amount <= 0 then return nil, "amount" end
    if not spec.reason and strtrim(tostring(spec.note or "")) == "" then return nil, "note" end
    if spec.reason and not self:GetReason(spec.reason) then return nil, "note" end
    local epgp = self:GetMode() == "epgp"
    local side = epgp and (spec.acct == "gp" and "gp" or "ep") or nil
    local plan = {}
    for _, p in ipairs(spec.who) do
        if Points.IsName(p.key) then
            local before = (side == "ep" and self:EP(p.key)) or (side == "gp" and self:GP(p.key)) or self:Get(p.key) or 0
            local moved, why = amount, nil
            if not spec.take and side ~= "gp" then
                moved, why = self:Room(p.key, amount, spec.reason)
            elseif spec.take and side then
                local s = standings()[p.key]
                local held = math.max(0, tonumber(s and (side == "ep" and s.earned or s.spent)) or 0)
                if held < amount then moved, why = held, "floor" end
            end
            plan[#plan + 1] = { key = p.key, class = p.class, before = before, moved = moved, why = why,
                after = before + (spec.take and -moved or moved) }
        end
    end
    if #plan == 0 then return nil, "who" end
    return plan, nil, side
end

-- Does what PlanMany says, in one message to the officers. Whoever nothing would move for gets no entry.
-- Returns how many players' points moved, or nil and why.
function Points:AdjustMany(spec)
    local plan, why, side = self:PlanMany(spec)
    if not plan then return nil, why end
    local named = spec.reason and self:GetReason(spec.reason)
    local label = named and named.name or strtrim(tostring(spec.note or ""))
    local amount = math.floor(tonumber(spec.amount))
    local entries = {}
    for _, p in ipairs(plan) do
        if p.moved > 0 then
            local e
            if spec.take and side then
                e = correction(self, p.key, side, p.moved, label)
            elseif spec.take or side == "gp" then
                e = self:MakeEntry(p.key, -p.moved, label, "spend")
                e.acct = side
            else
                e = self:EarnEntry(p.key, amount, label, named and "reason" or "award", named and named.key or nil)
            end
            if (not e.class or e.class == "") and p.class and p.class ~= "UNKNOWN" then e.class = p.class end
            entries[#entries + 1] = e
        end
    end
    for _, e in ipairs(entries) do self:ApplyEntry(e); self:MarkApplied(e.op) end
    if #entries > 0 then publishDelta(entries) end
    -- What is taken back in EPGP reads as plain points on a client from before its two sides, as after Correct.
    if side and spec.take and #entries > 0 and self:OldSidesHeard() then self:BroadcastSnapshot(nil, "sides") end
    self:Refresh()
    return #entries
end

-- The key a name typed in a slash command means (#511): the roster's spelling first, then any player
-- whose name matches whatever its case ("ana" is Ana), else the name as typed.
function Points:TypedKey(name)
    name = strtrim(tostring(name or ""))
    local _, shown, full = GuildOS:RosterKey(name)
    if shown then return self:KeyOf(GuildOS.Client.isRetail and full or shown) end
    local low, hit, many = name:lower(), nil, false
    local function try(key, n)
        if type(key) ~= "string" then return end
        local short = type(n) == "string" and n or (key:match("^([^-]+)") or key)
        if short:lower() == low or key:lower() == low then
            if hit and hit ~= key then many = true end
            hit = hit or key
        end
    end
    for key, s in pairs(standings()) do try(key, type(s) == "table" and s.name or nil) end
    if not hit and not GuildOS.Client.isRetail then
        for key, m in pairs(GuildOS.db.members or {}) do try(key, type(m) == "table" and m.name or nil) end
    end
    if hit and not many then return hit end
    return self:KeyOf(name)
end

-- /gos points correct <ep|gp> <name> <amount> [reason] (#511). Returns what to say. The name runs up
-- to the amount, so a two-word name (WoW: Forever) is one name.
function Points:Command(rest)
    rest = strtrim(tostring(rest or ""))
    local verb, tail = rest:match("^(%S+)%s*(.-)$")
    if not verb or verb:lower() ~= "correct" then return nil end
    local usage = L["Usage: /gos points correct <ep|gp> <name> <amount> [reason]"]
    local acct, name, amount, note = tail:match("^(%a+)%s+(.-)%s+(%d+)%s*(.-)$")
    acct = acct and acct:lower()
    if acct ~= "ep" and acct ~= "gp" or not name or name == "" then return usage end
    local key = self:TypedKey(name)
    if self:GetMode() == "epgp" and not standings()[key] then return string.format(L["No points found for %s."], name) end
    local e, why = self:Correct(key, acct, amount, note)
    if e then return string.format(L["%s: -%d %s (%s)"], e.name or "?", math.abs(e.delta or 0), acct:upper(), e.reason or "") end
    if why == "mode" then return L["Corrections are for EPGP: the points are not in EPGP."] end
    if why == "floor" then return L["Nothing to take back: that is already at its lowest."] end
    return why ~= "officer" and usage or nil
end

-- One of the points' settings of a core's pool ("" the guild's), from the Accounts tab (issue #346):
-- the figures are whole and not below zero (the percentages not above a hundred), the switches yes or
-- no, the decay's rounding one of three. The pool's officers hear it. Returns the value kept, or nil.
local CONFIG_NUMBERS = {
    bossAward = true, raidAward = true, onTimeAward = true, lateAward = true, stayedAward = true,
    leftEarlyAward = true, startingPoints = true, cap = true, itemCost = true, entryCost = true,
    gpRefIlvl = true, baseGP = true, minEP = true,
}
local CONFIG_PERCENTS = { decayPct = true, refundPct = true }
local CONFIG_SWITCHES = { autoAward = true, raidEndAwards = true }
local DECAY_ROUNDS = { near = true, up = true, down = true }
function Points:SetConfigKey(key, value, coreName)
    if not GuildOS:IsOfficer() then return nil end
    if CONFIG_NUMBERS[key] or CONFIG_PERCENTS[key] then
        value = math.floor(tonumber(value) or 0)
        if value < 0 then value = 0 end
        if CONFIG_PERCENTS[key] and value > 100 then value = 100 end
    elseif CONFIG_SWITCHES[key] then
        value = value and true or false
    elseif key == "decayRound" then
        if not DECAY_ROUNDS[value] then return nil end
    else
        return nil
    end
    local pool = poolOf(coreName)
    pool.config = pool.config or {}
    pool.config[key] = value
    self:StampKey(pool, key)
    self:BroadcastSettings(coreName)
    self:Refresh()
    return value
end

-- `/gos points info` (#724): every pool this client keeps, for support to tell a setting shown from
-- another pool (Accounts opens on the raid's core, else the guild's) from one really gone, before anyone
-- resets anything. It writes no setting and makes no pool: a core with no pool yet says so. In English, like the other
-- diagnostics, so support reads the same words from every client. A key with `*` was set by an officer
-- (here or heard by sync, StampKey); one without came from the defaults or the guild's settings.
function Points:InfoLines()
    local CM = GuildOS.CoreManager
    local cores = (GuildOS.db and GuildOS.db.cores) or {}
    local active = CM and CM.GetActiveName and CM:GetActiveName() or ""
    local opens = GuildOS.DefaultLootScope and GuildOS:DefaultLootScope() or ""
    local lines = { string.format("GuildOS %s points info: raid's core %s, Accounts opens on %s",
        tostring(GuildOS.VERSION or "?"), active ~= "" and active or "none", opens ~= "" and opens or "the guild") }
    local function settings(pool)
        local conf, at, keys = pool.config or {}, type(pool.configAt) == "table" and pool.configAt or {}, {}
        for k, v in pairs(conf) do
            if (CONFIG_NUMBERS[k] or CONFIG_PERCENTS[k] or CONFIG_SWITCHES[k] or k == "decayRound") and type(v) ~= "table" then
                keys[#keys + 1] = k .. "=" .. tostring(v) .. (at[k] and "*" or "")
            end
        end
        table.sort(keys)
        local prices = 0
        for _ in pairs(type(conf.itemPrices) == "table" and conf.itemPrices or {}) do prices = prices + 1 end
        return table.concat(keys, " "), prices
    end
    local function line(label, name, pool)
        local n = 0
        for _ in pairs(type(pool.standings) == "table" and pool.standings or {}) do n = n + 1 end
        local okMode, inForce = pcall(self.GetMode, self, name)
        local said, prices = settings(pool)
        lines[#lines + 1] = string.format("%s: saved %s%s, in force %s, %d accounts, %d item prices", label,
            modeOf(pool.mode), type(pool.configAt) == "table" and pool.configAt.mode and "*" or "",
            okMode and tostring(inForce) or "?", n, prices)
        lines[#lines + 1] = "  " .. (said ~= "" and said or "no settings")
        local okFig, fig = pcall(self.RuleFiguresFor, self, name)
        if okFig and type(fig) == "table" and next(fig) then
            local f = {}
            for k, v in pairs(fig) do f[#f + 1] = k .. "=" .. tostring(v) end
            table.sort(f)
            lines[#lines + 1] = "  site rule sets " .. table.concat(f, " ")
        end
    end
    line("The guild", "", GuildOS.db.points or {})
    for _, name in ipairs(CM and CM.GetSortedNames and CM:GetSortedNames() or {}) do
        local core = cores[name]
        if type(core) == "table" then
            local owner = CM.PoolOwner and CM:PoolOwner(name) or name
            local label = string.format("Core %s (%s)", name, core.discordTag and ("site " .. core.discordTag) or "game")
            if owner ~= name then
                lines[#lines + 1] = label .. ": points in " .. tostring(owner) .. "'s pool"
            elseif type(core.points) ~= "table" then
                lines[#lines + 1] = label .. ": no pool yet"
            else
                line(label, name, core.points)
            end
        end
    end
    return lines
end

----------------------------------------------------------------------
-- EP for what members give the guild bank (Snuchyboochy): an officer's switch, off by default, in the
-- guild's own pool (""). Each deposit in the bank's ledger (Modules/GuildBank.lua) after the switch went on
-- earns `bankEpRate` EP for each gold it is worth (gold as it is; an item at its auction or vendor price
-- times the count, GuildBank:LineValue), rounded down, under one of the guild's named reasons
-- (`bankEpReason`), so that reason's weekly cap holds it. A line is granted once, by its ledger id
-- (GuildBank's `lid`), which every officer's client learns from the grant itself (`pool.bankDone`, kept in
-- the snapshot too); a grant under an id this ledger does not hold, for the same deposit within the hour two
-- reads may differ by, counts as this line's. Only one officer's client grants: the one whose name sorts first
-- among the officers online who run Guild OS (BankEpApplier), as the welcome's election orders them.
----------------------------------------------------------------------
local BANK_KEEP = 60 * 86400         -- seconds a granted line's id is remembered
local BANK_DONE_MAX = 3000           -- ids remembered at most
local BANK_SAME = 3600 + 120         -- two reads of one deposit: under an hour apart (GuildBank's SAME_EVENT)
local BANK_RATE_MAX = 1000           -- EP for one gold, at most

local function bankSig(e)
    return table.concat({ tostring(e.n or ""), tostring(e.k or 0), tostring(e.id or 0), tostring(e.c or 0),
        tostring(e.g or 0) }, "|")
end

function Points:NoteBankDone(pool, lid, t, sig)
    pool.bankDone = type(pool.bankDone) == "table" and pool.bankDone or {}
    if pool.bankDone[lid] then return end
    pool.bankDone[lid] = { t = tonumber(t) or GetServerTime(), s = type(sig) == "string" and sig:sub(1, 160) or nil }
    pool.bankCount = (pool.bankCount or 0) + 1
    if pool.bankCount > BANK_DONE_MAX then
        local cut, n = GetServerTime() - BANK_KEEP, 0
        for k, v in pairs(pool.bankDone) do
            if type(v) ~= "table" or (v.t or 0) < cut then pool.bankDone[k] = nil else n = n + 1 end
        end
        pool.bankCount = n
    end
end

-- The guild pool's switch, as { on, rate, reason, since }.
function Points:BankEpConfig()
    local p = GuildOS.db.points
    local c = p and p.config or {}
    return { on = c.bankEp == true, rate = tonumber(c.bankEpRate) or 0, reason = c.bankEpReason, since = tonumber(c.bankEpSince) }
end

-- An officer turns it on or off, with its rate and its named reason. Returns whether it was taken, and why not
-- ("officer", "rate", "reason").
function Points:SetBankEp(on, rate, reasonKey)
    if not GuildOS:IsOfficer() then return false, "officer" end
    local p = GuildOS.db.points
    if not p then return false, "officer" end
    local c = p.config
    if on then
        rate = tonumber(rate)
        if not rate or rate <= 0 or rate > BANK_RATE_MAX then return false, "rate" end
        if not self:GetReason(reasonKey, p) then return false, "reason" end
        if not c.bankEp then c.bankEpSince = GetServerTime() end
        c.bankEp, c.bankEpRate, c.bankEpReason = true, rate, reasonKey
    else
        c.bankEp, c.bankEpSince = false, nil
    end
    for _, k in ipairs({ "bankEp", "bankEpSince", "bankEpRate", "bankEpReason" }) do self:StampKey(p, k) end
    self:InPool("", self.BroadcastSettings, self)
    self:Refresh()
    if on then self:ApplyBankDonations() end
    return true
end

-- Whether this client is the one that grants: an officer, and first by name among the officers online with Guild
-- OS (a record in db.members). `roster`: { { name, rankIndex, online } } for a test; else the guild roster.
function Points.BankEpApplier(me, roster, maxRank, runsAddon)
    local function stable(n)
        local short = (GuildOS.ShortName and GuildOS:ShortName(n)) or n
        return tostring(short or ""):lower()
    end
    local mine = stable(me)
    for _, r in ipairs(roster) do
        local n = stable(r.name)
        if n ~= "" and n ~= mine and r.online and r.rankIndex and r.rankIndex <= maxRank and runsAddon(r.name) and n < mine then
            return false
        end
    end
    return true
end

function Points:IsBankEpApplier()
    if not GuildOS:IsOfficer() then return false end
    local roster = {}
    for i = 1, GetNumGuildMembers() or 0 do
        local name, _, rankIndex, _, _, _, _, _, online = GetGuildRosterInfo(i)
        if name then roster[#roster + 1] = { name = name, rankIndex = rankIndex, online = online } end
    end
    local maxRank = (GuildOS.db.settings and GuildOS.db.settings.officerMaxRank) or 1
    local members = GuildOS.db.members or {}
    return Points.BankEpApplier(GuildOS.Compat.PlayerName(), roster, maxRank, function(name)
        local short = name:match("^([^-]+)") or name
        local d = members[GuildOS:GetPlayerKey(short, name:match("-(.+)$"))]
        return d ~= nil and (tonumber(d.lastUpdate) or 0) > 0
    end)
end

-- What a ledger line is worth, in copper, for its EP: gold as it is, an item by GuildBank:LineValue.
local function depositValue(B, e)
    if e.k == 0 then return tonumber(e.g) or 0 end
    return B:LineValue(e) or nil
end

-- Grant what the ledger's deposits since the switch earn and was not granted yet. Returns the entries made.
function Points:ApplyBankDonations()
    local B = GuildOS.GuildBank
    local bank = self:BankEpConfig()
    if not (B and bank.on and bank.since and bank.rate > 0) then return {} end
    local pool = GuildOS.db.points
    if not (pool and self:GetReason(bank.reason, pool) and self:IsBankEpApplier()) then return {} end
    local done = type(pool.bankDone) == "table" and pool.bankDone or {}
    local ledger = B:Store().ledger
    -- Grants under ids this ledger does not hold: maybe one of its lines under another client's name.
    local held, foreign = {}, {}
    for _, e in ipairs(ledger) do if e.lid then held[e.lid] = true end end
    for lid, v in pairs(done) do
        if not held[lid] and type(v) == "table" and v.s then
            foreign[v.s] = foreign[v.s] or {}
            table.insert(foreign[v.s], v)
        end
    end
    local made = {}
    self:InPool("", function()
        for _, e in ipairs(ledger) do
            local named = type(e.n) == "string" and e.n ~= "" and e.n ~= "?"
            if e.ty == "d" and named and e.lid and not done[e.lid] and (e.t or 0) >= bank.since then
                local sig = bankSig(e)
                local twin, twinD
                for _, v in ipairs(foreign[sig] or {}) do
                    local d = math.abs((v.t or 0) - (e.t or 0))
                    if not v.used and d < BANK_SAME and (not twinD or d < twinD) then twin, twinD = v, d end
                end
                local value = not twin and depositValue(B, e) or nil
                if twin then
                    twin.used = true
                    self:NoteBankDone(pool, e.lid, e.t, sig)
                elseif value then
                    local ep = math.floor(value / 10000 * bank.rate)
                    if ep > 0 then
                        local what = e.k == 0 and B.Coins(value) or string.format("%dx item:%d", e.c or 0, e.id or 0)
                        local entry = self:EarnEntry(self:KeyOf(e.n), ep,
                            string.format(L["Bank donation: %s (line %s)"], what, e.lid), "reason", bank.reason)
                        entry.lid, entry.bt, entry.bs = e.lid, e.t, sig
                        self:ApplyEntry(entry)
                        self:MarkApplied(entry.op)
                        made[#made + 1] = entry
                    else
                        self:NoteBankDone(pool, e.lid, e.t, sig)   -- worth under one EP: nothing to give, ever
                    end
                end
            end
        end
    end)
    if #made > 0 then
        publishDelta(made)
        self:Refresh()
    end
    return made
end

-- Award the same amount to every player currently in the raid.
function Points:AwardRaidGroup(amount, reason)
    if not GuildOS:IsOfficer() then return 0 end
    if not IsInRaid() then
        GuildOS:Print(L["You are not in a raid."])
        return 0
    end
    local entries = {}
    local n = GetNumGroupMembers()
    for i = 1, n do
        local unit = "raid" .. i
        local nm, realm, cls
        if UnitExists(unit) then nm, realm, cls = GuildOS.Compat.UnitWholeName(unit) end
        if nm then
            realm = (realm and realm ~= "") and realm or GetRealmName()
            local key = GuildOS:GetPlayerKey(nm, realm)
            local e = self:EarnEntry(key, math.abs(amount), reason, "raid")
            if cls and cls ~= "" then e.class = cls end
            entries[#entries + 1] = e
        end
    end
    for _, e in ipairs(entries) do self:ApplyEntry(e); self:MarkApplied(e.op) end
    if #entries > 0 then publishDelta(entries) end
    self:Refresh()
    return #entries
end

-- Weekly decay: subtract pct% of every player's current points.
function Points:ApplyDecay(pct)
    if not GuildOS:IsOfficer() then return 0 end
    pct = pct or cfg().decayPct or 0
    if pct <= 0 then return 0 end
    -- Rounded the way the guild says (issue #309): to the nearest as always, up or down.
    local how = cfg().decayRound
    local function part(n)
        local x = math.max(0, n or 0) * pct / 100
        if how == "up" then return math.ceil(x) end
        if how == "down" then return math.floor(x) end
        return math.floor(x + 0.5)
    end
    local entries, epgp = {}, self:GetMode() == "epgp"
    local label = string.format(L["Decay %d%%"], pct)
    for key, s in pairs(standings()) do
        if epgp then
            -- Both sides decay (issue #319): EP down, and GP down, which gives priority back.
            local ep, gp = part(s.earned), part(s.spent)
            if ep > 0 then
                local e = self:MakeEntry(key, -ep, label .. " (EP)", "decay"); e.acct = "ep"
                entries[#entries + 1] = e
            end
            if gp > 0 then
                local e = self:MakeEntry(key, gp, label .. " (GP)", "decay"); e.acct = "gp"
                entries[#entries + 1] = e
            end
        else
            local dec = part(s.current)
            if dec > 0 then entries[#entries + 1] = self:MakeEntry(key, -dec, label, "decay") end
        end
    end
    for _, e in ipairs(entries) do self:ApplyEntry(e); self:MarkApplied(e.op) end
    if #entries > 0 then publishDelta(entries) end
    -- A client from before EPGP's two sides reads a decay as plain points: the snapshot sets it right,
    -- sent only while one is around (OldSidesHeard).
    if epgp and #entries > 0 and self:OldSidesHeard() then self:BroadcastSnapshot(nil, "sides") end
    self:Refresh()
    return #entries
end

-- Called by RaidTracker on a successful boss kill (raid-leader gated so
-- exactly one client awards). No-op unless auto-award is enabled.
function Points:OnBossKill(encounterName)
    -- The counters the loot rule feeds per boss, whatever the points' own switch says.
    if UnitIsGroupLeader and UnitIsGroupLeader("player") and IsInRaid() then
        local keys = {}
        for i = 1, GetNumGroupMembers() do
            local unit = "raid" .. i
            local nm, realm
            if UnitExists(unit) then nm, realm = GuildOS.Compat.UnitWholeName(unit) end
            if nm then keys[#keys + 1] = GuildOS:GetPlayerKey(nm, (realm and realm ~= "") and realm or GetRealmName()) end
        end
        self:EarnCounters("boss", keys)
    end
    -- A pool not set up yet (the module switched off in Settings, so never initialized) awards nothing.
    -- A rule from the site that says what a boss is worth gives it whatever the pool's switch says (#672).
    local pool = self:Pool()
    local amount, byRule = self:Setting("bossAward")
    if not (pool and pool.config and (byRule or pool.config.autoAward)) then return end
    if not GuildOS:IsOfficer() then return end
    if not (UnitIsGroupLeader and UnitIsGroupLeader("player")) then return end
    amount = tonumber(amount) or 0
    if amount <= 0 then return end
    self:AwardRaidGroup(amount, encounterName or L["Boss kill"])
end

-- The raid night a session belongs to, the same on every client that was in the raid: the instance (on
-- retail its difficulty too), the lockout week and the day of the week the raid began, counted from the
-- region's reset hour, which is no raid's hour. A session's own start is each client's zone-in time: two
-- officers who walked in half a minute apart held two "sessions", and each paid the raid's end.
function Points:RaidNight(session)
    local RT = GuildOS.RaidTracker
    local start = tonumber(session.startTime) or 0
    local origin = (RT and RT.ResetOrigin and RT:ResetOrigin()) or 0
    local day = math.floor((start - origin) / 86400)
    local week = (RT and RT.GetWeekNum) and RT:GetWeekNum(start) or math.floor(day / 7)
    local night = string.format("%d.%d.%d", tonumber(session.instanceID) or 0, week, day - week * 7)
    local difficulty = tonumber(session.difficulty)
    return difficulty and (night .. "d" .. difficulty) or night
end

-- The one client that pays a raid's end, by the key of its player: the raid's leader as the session
-- last saw one (RaidTracker keeps it; by the time a session closes the raid is often disbanded), as a
-- boss kill is paid by the leader's client. When the leader is no officer, or the session never saw one,
-- the officer the session saw whose key sorts first: every client works out the same one. An officer
-- chosen this way who does not run GuildOS pays nothing, and the awards are then an officer's to give
-- by hand; paying from two clients is the worse mistake.
function Points:RaidEndPayer(session, everyone)
    local leader = session.leader
    if type(leader) == "string" and GuildOS:IsOfficerByName(leader) then return leader end
    local first
    for _, key in ipairs(everyone) do
        if (not first or key < first) and GuildOS:IsOfficerByName(key) then first = key end
    end
    return first
end

-- Called by RaidTracker when a guild raid's session is saved (issue #309): on time or late, stayed or
-- left early, and the raid itself, for everyone the session saw. One client pays (RaidEndPayer), and
-- each award's op is the raid night's own (RaidNight), so a second client that ends the same raid, or
-- the same client ending it again after a /reload, gives nothing twice.
-- Everyone a session's snapshots saw, by key: as a set and as a list.
local function sessionKeys(session)
    local seen, everyone = {}, {}
    for _, snap in ipairs(type(session) == "table" and session.snapshots or {}) do
        for key in pairs(type(snap) == "table" and snap.members or {}) do
            if not seen[key] then seen[key] = true; everyone[#everyone + 1] = key end
        end
    end
    return seen, everyone
end

function Points:OnRaidEnd(session)
    local pool = self:Pool()
    if not GuildOS:IsOfficer() or type(session) ~= "table" then return 0 end
    local snaps = session.snapshots or {}
    local first, last = snaps[1], snaps[#snaps]
    if not (first and first.members) then return 0 end
    local seen, everyone = sessionKeys(session)
    if self:RaidEndPayer(session, everyone) ~= GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName()) then return 0 end
    local night = self:RaidNight(session)
    -- The counters the loot rule feeds per raid attended, whatever the points' own switch says; the
    -- raid night names each entry.
    self:EarnCounters("raid", everyone, night)
    -- And a bonus kept per item (SR+ by item, issue #433), by what each of them reserved tonight.
    self:EarnItemBonuses(session, everyone, night)
    -- Only once an officer has switched them on (`raidEndAwards`, off until then). `onTimeAward` sat in
    -- the settings for years with nothing reading it: a guild that typed a figure there long ago, and
    -- has the boss auto-award on, would have started paying it at every raid's end without being asked.
    -- A rule from the site that says what the raid earns pays it whatever the switch says (#672).
    local figures = self:RuleFiguresFor()
    if figures and figures.bossAward == nil then figures = nil end   -- the rule sets only the base GP
    if not (pool and pool.config and (figures or pool.config.raidEndAwards == true)) then return 0 end
    local c = figures or pool.config
    local entries = {}
    -- `tag` is what the award is of: arriving (on time or late) and leaving (to the end or early) are
    -- one award each, whichever of the two a client saw.
    local function give(key, amount, label, tag)
        amount = tonumber(amount) or 0
        if amount <= 0 then return end
        local op = string.format("S%s-%s-%s", night, tag, key)
        -- Taken already, by its entry or with a snapshot that held it (by its digest, Adopt).
        if pool.appliedOps[op] or pool.appliedOps["#" .. digest(op)] or heldTimeless(pool, op) then return end
        local e = self:EarnEntry(key, amount, label, "raid")
        e.op, e.ts = op, session.endTime or e.ts
        self:ApplyEntry(e); self:MarkApplied(e.op)
        entries[#entries + 1] = e
    end
    for key in pairs(seen) do
        if first.members[key] then give(key, c.onTimeAward, L["On time"], "in")
        else give(key, c.lateAward, L["Late"], "in") end
        if last.members[key] then give(key, c.stayedAward, L["Stayed until the end"], "out")
        else give(key, c.leftEarlyAward, L["Left early"], "out") end
        give(key, c.raidAward, L["Raid attended"], "rd")
    end
    if #entries > 0 then publishDelta(entries) end
    self:Refresh()
    return #entries
end

----------------------------------------------------------------------
-- EPGP (issue #319)
----------------------------------------------------------------------
function Points:EP(key)
    local s = standings()[key]
    return s and s.earned or 0
end

function Points:GP(key)
    local s = standings()[key]
    return (s and s.spent or 0) + self:BaseGP()
end

-- How far PR() moves whoever is under the minimum EP: an offset to sort by, never a figure to show.
Points.NO_PRIORITY = 1e6

-- Priority: EP / GP, with GP never under 1 so a new raider divides by something. Below the EP the
-- guild asks for there is no priority: after everyone who has it.
function Points:PR(key)
    local ep = self:EP(key)
    local pr = ep / math.max(1, self:GP(key))
    if ep < (tonumber(cfg().minEP) or 0) then return pr - Points.NO_PRIORITY end
    return pr
end

-- A priority as a person reads it: two decimals, never under 0 as the standings show it; and an
-- em dash for no priority at all (under the minimum EP), where PR() keeps its sorting offset.
function Points.PRText(pr)
    if type(pr) ~= "number" or pr ~= pr or pr <= -Points.NO_PRIORITY / 2 then return "\226\128\148" end
    return string.format("%.2f", math.max(0, pr))
end

-- What an item costs the winner: the guild's own price for that item, else in EPGP its GP by slot and
-- item level against the price of a chest piece, else the one price per item.
-- `system` is the loot system the item is given under (nil: the one in force). The price is worked out
-- by slot and item level only under the EPGP loot system, or once the guild has set a reference item
-- level: a guild on another loot system whose points were in the EPGP mode of before paid the one price
-- per item, and still does (a ring is not suddenly half price).
function Points:PriceOf(itemLink, system)
    local c = cfg()
    local base = tonumber(c.itemCost) or 0
    local itemId = itemLink and tonumber(tostring(itemLink):match("item:(%d+)"))
    local own = itemId and type(c.itemPrices) == "table" and tonumber(c.itemPrices[itemId])
    if own then return own end
    local ref = tonumber(c.gpRefIlvl) or 0
    system = system or (GuildOS.GetLootSystem and GuildOS:GetLootSystem())
    -- EPGP with no price set (Daniel's choice, #672): a chest piece costs DEFAULT_CHEST_GP, the other slots their
    -- share of it, as the site's EPGP rule means by "the item's price table". A guild's own price comes first.
    if base <= 0 and system == "epgp" then base = Points.DEFAULT_CHEST_GP end
    if not (system == "epgp" or ref > 0) or base <= 0 or not itemLink then return base end
    local _, _, _, ilvl, _, _, _, _, equipLoc = GuildOS.Compat.GetItemInfo(itemLink)
    local gp = base * (SLOT_GP[equipLoc or ""] or 1)
    if ref > 0 and tonumber(ilvl) then gp = gp * 2 ^ ((ilvl - ref) / GP_ILVL_STEP) end
    return math.max(1, math.floor(gp + 0.5))
end

-- The guild's own price for one item (nil or 0 goes back to the rule). Officer only.
function Points:SetItemPrice(itemId, price)
    if not GuildOS:IsOfficer() or not tonumber(itemId) then return false end
    local c = self:Pool().config
    c.itemPrices = type(c.itemPrices) == "table" and c.itemPrices or {}
    price = tonumber(price)
    c.itemPrices[tonumber(itemId)] = (price and price > 0) and math.floor(price) or nil
    self:StampKey(self:Pool(), "itemPrices:" .. tonumber(itemId))
    self:BroadcastSettings()
    return true
end

-- The price to enter a roll (issue #309): everyone who asked pays it, and whoever lost gets part of it
-- back. `asked` is the list of keys; returns what each paid in the end, { { key, amount }, ... }, for
-- an undo to give back.
-- `entry` and `refundPct` are the loot rule's own when it names them (its "entry" effect); without
-- them, the pool's settings as before.
function Points:ChargeEntry(asked, winnerKey, itemName, entry, refundPct)
    local c = cfg()
    entry = tonumber(entry) or tonumber(c.entryCost) or 0
    if entry <= 0 or not GuildOS:IsOfficer() then return {} end
    refundPct = tonumber(refundPct) or tonumber(c.refundPct) or 0
    -- To the nearest: 29% of 100 is 29, which a floor (and 0.29 * 100 being a hair under 29) made 28.
    local back = math.floor(entry * math.min(100, math.max(0, refundPct)) / 100 + 0.5)
    local paid, entries = {}, {}
    for _, key in ipairs(asked) do
        local e
        if key == winnerKey then
            e = self:MakeEntry(key, -entry, string.format(L["Rolled for %s"], itemName), "spend")
        elseif entry - back > 0 then
            e = self:MakeEntry(key, -(entry - back),
                string.format(L["Lost the roll for %s (%d paid, %d back)"], itemName, entry, back), "spend")
        end
        if e then
            if self:GetMode() == "epgp" then e.acct = "gp" end
            self:ApplyEntry(e); self:MarkApplied(e.op)
            entries[#entries + 1] = e
            paid[#paid + 1] = { key = key, amount = -e.delta }
        end
    end
    if #entries > 0 then publishDelta(entries) end
    self:Refresh()
    return paid
end

----------------------------------------------------------------------
-- Counter accounts (issue #334)
-- pool.accounts[acct] = { rs = "night"|"lockout"|"never", per = <period>, v = { [key] = n },
--                         t = { [key] = <when the key's figure last moved> } }
-- Every entry names the period it was made in. An entry of a newer period empties the account before
-- it adds; one of an older period is late and adds nothing, so every client ends on the same figures
-- in whatever order the entries reach it.
-- A snapshot never replaces an account (MergeAccounts): one of an older period changes nothing, one of
-- a newer period is taken whole, and within the same period each key keeps the figure that moved last
-- (`t`), or the higher one where either side cannot say when. An officer's snapshot from before
-- tonight's raid used to wipe tonight's +1, and the next item went to the wrong raider.
----------------------------------------------------------------------
-- The period `now` falls in: the raid session's start for a night (or the moment itself with no
-- session on), the lockout week, and one period for ever.
-- "decay" counts in lockout weeks, as "lockout" does; "d<N>" in spans of N days from the region's reset.
local function weekOf(now)
    local RT = GuildOS.RaidTracker
    return (RT and RT.GetWeekNum) and RT:GetWeekNum(now) or math.floor(now / WEEK)
end
function Points:CounterPeriod(reset, now)
    now = now or GetServerTime()
    local days = type(reset) == "string" and tonumber(reset:match("^d(%d+)$"))
    if reset == "lockout" or reset == "decay" then
        return weekOf(now)
    elseif days then
        local RT = GuildOS.RaidTracker
        local origin = (RT and RT.ResetOrigin) and RT:ResetOrigin() or 0
        return math.max(0, math.floor((now - origin) / (days * DAY)))
    elseif reset == "night" then
        local raid = GuildOS.RaidTracker and GuildOS.RaidTracker.currentRaid
        return (raid and tonumber(raid.startTime)) or now
    end
    return 0
end

local function samePeriod(reset, a, b)
    if reset == "night" then return math.abs(a - b) < NIGHT end
    -- A decaying counter never starts over: each key loses one a week from the week it last moved (`w`).
    if reset == "decay" then return true end
    return a == b
end

-- A decaying figure `n`, last moved in the week `from`, as it stands in the week `week`: one less a
-- week, never below nothing.
local function decayed(n, from, week)
    return math.max(0, (n or 0) - math.max(0, (week or 0) - (from or week or 0)))
end

-- What `key` holds on the counter `acct`: nothing once its period is over.
function Points:Counter(acct, key, pool)
    pool = pool or self:Pool()
    local a = pool.accounts and pool.accounts[acct]
    if not a then return 0 end
    local now = self:CounterPeriod(a.rs)
    if a.rs == "decay" then return decayed(a.v[key], a.w and a.w[key], now) end
    if now > a.per and not samePeriod(a.rs, now, a.per) then return 0 end
    return a.v[key] or 0
end

-- Whether `e` is a counter entry this client can apply: a peer's are read as carefully as its own.
local function counterEntry(e)
    return type(e) == "table" and type(e.key) == "string" and e.key ~= ""
        and type(e.acct) == "string" and #e.acct <= 8 and e.acct:find("^[a-z0-9]+$") ~= nil
        and resetOk(e.rs)
        and type(e.per) == "number" and e.per >= 0 and e.per < math.huge
        and type(e.delta) == "number" and e.delta == math.floor(e.delta)
        and e.delta ~= 0 and math.abs(e.delta) <= COUNTER_MAX
end

function Points:ApplyCounterEntry(e, pool)
    if not counterEntry(e) then return false end
    pool = pool or self:Pool()
    pool.accounts = pool.accounts or {}
    local a = pool.accounts[e.acct]
    if not a or a.rs ~= e.rs then
        -- A new account, or one whose rule now resets another way: it starts over.
        a = { rs = e.rs, per = e.per, v = {} }
        pool.accounts[e.acct] = a
    elseif not samePeriod(a.rs, e.per, a.per) then
        if e.per < a.per then return false end
        a.per, a.v, a.t = e.per, {}, {}
    end
    local n
    if a.rs == "decay" then
        -- The figure decayed to the entry's week, then moved; an entry older than the key's last move
        -- (late from another officer, an undo) moves it where it stands, never below nothing.
        a.w = a.w or {}
        local from = a.w[e.key]
        if from == nil or e.per >= from then
            n = decayed(a.v[e.key], from, e.per) + e.delta
            a.w[e.key] = e.per
        else
            n = (a.v[e.key] or 0) + e.delta
        end
        if n <= 0 then a.w[e.key] = nil end
        a.per = math.max(a.per or 0, e.per)
    else
        n = (a.v[e.key] or 0) + e.delta
    end
    a.v[e.key] = n > 0 and n or nil
    -- Its history (the Plus One's adjustments and awards, ADR-0057): newest first, bounded, kept beside the
    -- accounts (pool.clog) so a snapshot never carries it and a reset never wipes it.
    if type(e.reason) == "string" and e.reason ~= "" then
        pool.clog = type(pool.clog) == "table" and pool.clog or {}
        local log = type(pool.clog[e.acct]) == "table" and pool.clog[e.acct] or {}
        pool.clog[e.acct] = log
        table.insert(log, 1, { ts = tonumber(e.ts) or 0, key = e.key, delta = e.delta,
            reason = e.reason:sub(1, 80), author = type(e.author) == "string" and e.author:sub(1, 48) or nil })
        while #log > COUNTER_LOG_MAX do table.remove(log) end
    end
    -- When this key's figure last moved, for a snapshot to be merged by (MergeAccounts).
    local ts = tonumber(e.ts)
    if ts and ts > 0 and ts < math.huge then
        a.t = a.t or {}
        a.t[e.key] = math.max(a.t[e.key] or 0, ts)
    end
    return true
end

-- Add `delta` (negative to give back) to `key` on the counter `acct`, which resets the way `reset`
-- says. `per` is the period of the entry being undone; nil is now. Kept here whoever awards, and told
-- to the guild when an officer does. Returns the entry, for an undo.
-- `op` names the entry after what caused it (an award, LootMaster), so every client that makes it for
-- the same cause makes it once: nil when it was already made here.
function Points:AddCounter(acct, key, delta, reset, per, op, reason)
    local e = self:MakeEntry(key, delta, reason or "", "counter")
    e.acct, e.rs = acct, resetOk(reset) and reset or "never"
    e.per = per or self:CounterPeriod(e.rs)
    if op then
        if self:Pool().appliedOps[op] then return nil end
        e.op = op
    end
    if not self:ApplyCounterEntry(e) then return nil end
    self:MarkApplied(e.op)
    if GuildOS:IsOfficer() and canTell() then
        publish("cdelta", { entries = { e } })
    end
    self:Refresh()
    return e
end

-- What the loot rule in force gives a counter by itself (its accounts' `earn`, with `auto` "raid" or
-- "boss"): `auto` happened for everyone in `keys`. `tag` makes each entry's name the event's own, so
-- every officer's client that saw the event gives it once; without one the caller is the only client
-- that gives it (the raid leader's, on a boss kill). Returns how many entries were made.
function Points:EarnCounters(auto, keys, tag)
    local LR = GuildOS.LootRule
    if not (LR and LR.Active and GuildOS:IsOfficer()) then return 0 end
    local pool = self:Pool()
    if not (pool and pool.appliedOps) then return 0 end
    local entries = {}
    for _, a in ipairs(LR:Counters()) do
        -- A bonus kept per item is fed by what was reserved (EarnItemBonuses), never by the key alone.
        for _, earn in ipairs(a.scope ~= "item" and a.earn or {}) do
            if earn.auto == auto then
                for _, key in ipairs(keys) do
                    -- An account with a cap (a bonus, issue #337) never grows past it.
                    local value = earn.value
                    if a.cap then value = math.min(value, math.max(0, a.cap - self:Counter(a.key, key, pool))) end
                    local e = self:MakeEntry(key, value, "", "counter")
                    e.acct, e.rs = a.key, resetOf(a)
                    e.per = self:CounterPeriod(e.rs)
                    if tag then e.op = string.format("C%s-%s-%s-%s", tag, a.key, earn.key, key) end
                    if not pool.appliedOps[e.op] and self:ApplyCounterEntry(e, pool) then
                        self:MarkApplied(e.op, pool)
                        entries[#entries + 1] = e
                    end
                end
            end
        end
    end
    if #entries > 0 then
        if canTell() then publish("cdelta", { entries = entries }) end
        self:Refresh()
    end
    return #entries
end

-- Tonight's sheet for the raid `session`: the site's while its night lasts, else the imported one only
-- when it was imported for this raid (in the night before it began, up to its end). An import is never
-- cleared by itself: last week's, or another raid's, would grow last week's reserves again or wipe
-- everybody's (issue #433).
-- When a raid's night begins for its sheet: NIGHT before it started, or when an earlier raid that evening ended.
local function nightFrom(session)
    local start = tonumber(session.startTime) or 0
    local from = start - NIGHT
    -- Two raids in one evening: a sheet imported before the earlier one ended was that raid's.
    local saved = GuildOS.db and GuildOS.db.raidTracker and GuildOS.db.raidTracker.sessions
    for _, other in pairs(type(saved) == "table" and saved or {}) do
        local ended = type(other) == "table" and other ~= session and tonumber(other.endTime)
        if ended and ended <= start and ended > from then from = ended end
    end
    return from
end

local baseSheetOf
-- With the reserves taken in the game that night on top (#544): a window opened in the night's own stretch, for the
-- same raid when the session knows which.
local function sheetOf(session)
    local base = baseSheetOf(session)
    local G = GuildOS.SoftResGame
    local book = G and G.Book and G:Book()
    local RT = GuildOS.RaidTracker
    local key = RT and RT.RaidKeyOf and session.instanceID and RT:RaidKeyOf(session.instanceID)
    local game = book and (not key or key == book.raid) and G:ItemsOpenedIn(nightFrom(session),
        tonumber(session.endTime) or GetServerTime())
    if not game then return base end
    local out = {}
    for id, list in pairs(type(base) == "table" and base or {}) do out[id] = list end
    for id, list in pairs(game) do
        local merged = {}
        for _, e in ipairs(out[id] or {}) do merged[#merged + 1] = e end
        for _, e in ipairs(list) do merged[#merged + 1] = e end
        out[id] = merged
    end
    return out
end

baseSheetOf = function(session)
    local site = GuildOS.SiteLoot and GuildOS.SiteLoot.Reserves and GuildOS.SiteLoot:Reserves()
    if site then return site.items end
    local db = GuildOS.SoftRes and GuildOS.SoftRes.GetDB and GuildOS.SoftRes:GetDB()
    local meta = db and db.meta or {}
    local at = tonumber(meta.importedAt) or 0
    local from = nightFrom(session)
    local to = tonumber(session.endTime) or GetServerTime()
    if db and at >= from and at <= to then return db.items end
    return nil
end

-- The items each of `keys` reserved on tonight's sheet: { [key] = { [itemId] = true } }, or nil when no
-- sheet is in force (none imported for this raid, none from the site, or retail, which has none).
-- Matched by the character's name, as the reserves name them.
local function reservedBy(session, keys)
    local items = GuildOS.SoftRes and sheetOf(session)
    if type(items) ~= "table" or next(items) == nil then return nil end
    local byName = {}
    for itemId, list in pairs(items) do
        for _, e in ipairs(type(list) == "table" and list or {}) do
            local name = type(e) == "table" and type(e.name) == "string" and string.lower(e.name) or nil
            if name and tonumber(itemId) then
                byName[name] = byName[name] or {}
                byName[name][tonumber(itemId)] = true
            end
        end
    end
    local out = {}
    for _, key in ipairs(keys) do
        out[key] = byName[string.lower(key:match("^([^-]+)") or key)] or {}
    end
    return out
end

-- What each of `keys` was given on the raid night of `session`: { [key] = { [itemId] = true } }, from
-- the loot history up to the raid's end, back to a night before its start: a raid broken in two
-- sessions is one night, and its entries are named after the night.
local function wonIn(session, keys)
    local out, want = {}, {}
    for _, key in ipairs(keys) do want[key] = true; out[key] = {} end
    local from = (tonumber(session.startTime) or 0) - NIGHT
    local to = tonumber(session.endTime) or GetServerTime()
    for _, e in ipairs(GuildOS.db and GuildOS.db.lootHistory or {}) do
        local ts = tonumber(e.timestamp) or 0
        -- A master looter's award names the item by its link only.
        local itemId = tonumber(e.itemId) or (type(e.itemLink) == "string" and tonumber(e.itemLink:match("item:(%d+)")))
        if ts >= from and ts <= to and want[e.playerKey] and itemId and not e.undone then
            out[e.playerKey][itemId] = true
        end
    end
    return out
end

-- A bonus kept per item (SR+ by item, issue #433), at a raid's end: for everyone who was there, each
-- item they reserved tonight and were not given grows by the account's "raid" earn, never past its cap;
-- each item they hold a figure on and did not reserve tonight goes back to nothing, since only reserves
-- in a row add up. Whoever missed the raid keeps what they hold. With no sheet in force nothing moves:
-- a night nobody imported reserves for wipes nobody's. Each entry is named after the raid night, so the
-- same raid ended twice counts once. Returns how many entries were made.
function Points:EarnItemBonuses(session, keys, night)
    local LR = GuildOS.LootRule
    if not (LR and LR.Active and GuildOS:IsOfficer()) then return 0 end
    local pool = self:Pool()
    if not (pool and pool.appliedOps) then return 0 end
    local accounts = {}
    for _, a in ipairs(LR:Counters()) do
        if a.scope == "item" then accounts[#accounts + 1] = a end
    end
    if #accounts == 0 then return 0 end
    local reserved = reservedBy(session, keys)
    if not reserved then return 0 end
    local won = wonIn(session, keys)
    local entries = {}
    -- One entry moves a counter by a hundred at most: a larger move takes several, each named apart.
    local function give(a, key, delta, op)
        local step = 0
        while delta ~= 0 do
            local d = math.max(-COUNTER_MAX, math.min(COUNTER_MAX, delta))
            step = step + 1
            local e = self:MakeEntry(key, d, "", "counter")
            e.acct, e.rs = a.key, resetOf(a)
            e.per = self:CounterPeriod(e.rs)
            e.op = string.format("%s%s-%s-%s.%d", op, night or "", a.key, key, step)
            if pool.appliedOps[e.op] or not self:ApplyCounterEntry(e, pool) then return end
            self:MarkApplied(e.op, pool)
            entries[#entries + 1] = e
            delta = delta - d
        end
    end
    for _, a in ipairs(accounts) do
        local value = 0
        for _, earn in ipairs(a.earn or {}) do
            if earn.auto == "raid" then value = value + earn.value end
        end
        local held = pool.accounts and pool.accounts[a.key]
        for _, key in ipairs(keys) do
            -- What this player holds a figure on and did not reserve tonight starts over.
            local prefix, stale = key .. "#", {}
            for k in pairs(held and held.v or {}) do
                local itemId = k:sub(1, #prefix) == prefix and tonumber(k:sub(#prefix + 1)) or nil
                if itemId and not reserved[key][itemId] then stale[#stale + 1] = k end
            end
            for _, k in ipairs(stale) do give(a, k, -self:Counter(a.key, k, pool), "Z") end
            -- What they reserved and were not given grows.
            for itemId in pairs(value > 0 and reserved[key] or {}) do
                if not won[key][itemId] then
                    local k = LR:CounterKey(a, key, itemId)
                    local grow = value
                    if a.cap then grow = math.min(grow, math.max(0, a.cap - self:Counter(a.key, k, pool))) end
                    give(a, k, grow, "I")
                end
            end
        end
    end
    if #entries > 0 then
        if canTell() then publish("cdelta", { entries = entries }) end
        self:Refresh()
    end
    return #entries
end

----------------------------------------------------------------------
-- The Plus One (ADR-0057): a counter's scope, an officer's adjustment with its reason, and its history.
----------------------------------------------------------------------
-- The core whose pool the rule's counter `a` is kept in: nil (the pool in scope, the loot core's) unless
-- the rule shares it (`shared`) and the core in scope is a group with an elenco: then the elenco's.
function Points:CounterCore(a)
    if not (type(a) == "table" and a.shared) then return nil end
    local CM = GuildOS.CoreManager
    local core = self:ActiveCore()
    local parent = CM and CM.ParentOf and type(core) == "string" and core ~= "" and CM:ParentOf(core)
    return parent or nil
end

-- What `key` holds on the rule's counter `a` (the account's table), in its scope.
function Points:RuleCounter(a, key)
    if type(a) ~= "table" then return 0 end
    return self:InCore(self:CounterCore(a), self.Counter, self, a.key, key)
end

-- An officer moves `key`'s figure on the rule's counter `a` by `delta` (a whole number, never past a
-- hundred, never below nothing), for `reason`, in its scope; the officers hear it as any counter entry and
-- every client's history keeps the line. Returns the entry, or nil and why ("officer", "amount").
function Points:AdjustCounter(a, key, delta, reason)
    if not GuildOS:IsOfficer() then return nil, "officer" end
    delta = math.floor(tonumber(delta) or 0)
    if type(a) ~= "table" or type(key) ~= "string" or key == "" or delta == 0 then return nil, "amount" end
    delta = math.max(-COUNTER_MAX, math.min(COUNTER_MAX, delta))
    local held = self:RuleCounter(a, key)
    if delta < 0 then delta = math.max(delta, -held) end
    if delta == 0 then return nil, "amount" end
    reason = strtrim(tostring(reason or ""))
    if reason == "" then reason = L["Correction"] end
    local e = self:InCore(self:CounterCore(a), self.AddCounter, self, a.key, key, delta, resetOf(a), nil, nil, reason)
    if not e then return nil, "amount" end
    return e
end

-- The history of the rule's counter `a`, newest first: { { ts, key, delta, reason, author }, ... }.
function Points:CounterLog(a, limit)
    if type(a) ~= "table" then return {} end
    local pool = self:InCore(self:CounterCore(a), self.Pool, self)
    local log = pool and type(pool.clog) == "table" and pool.clog[a.key] or {}
    if not limit or limit >= #log then return log end
    local out = {}
    for i = 1, limit do out[i] = log[i] end
    return out
end

-- Everyone on a counter or a bonus account with something on it: { { key, name, class, value }, ... },
-- the most first. For the points window.
function Points:CounterStandings(acct, pool)
    pool = pool or self:Pool()
    local a = pool.accounts and pool.accounts[acct]
    local list = {}
    for key in pairs(a and a.v or {}) do
        local value = self:Counter(acct, key, pool)
        if value > 0 then
            -- A bonus kept per item (issue #433) is held at "Name-Realm#itemId": one row per item.
            local who, item = key:match("^(.-)#(%d+)$")
            who = who or key
            local m = GuildOS.db.members and GuildOS.db.members[who]
            list[#list + 1] = { key = key, name = who:match("^([^-]+)") or who, class = (m and m.class) or "",
                value = value, itemId = tonumber(item) }
        end
    end
    table.sort(list, function(x, y)
        if x.value ~= y.value then return x.value > y.value end
        if x.name:lower() ~= y.name:lower() then return x.name:lower() < y.name:lower() end
        return (x.itemId or 0) < (y.itemId or 0)
    end)
    return list
end

----------------------------------------------------------------------
-- Who is in the raid now, by key: who a zero-sum share goes to, and who moves up a queue.
----------------------------------------------------------------------
function Points:RaidKeys()
    local keys, seen = {}, {}
    if not IsInRaid() then return keys end
    for i = 1, GetNumGroupMembers() do
        local unit = "raid" .. i
        local nm, realm
        if UnitExists(unit) then nm, realm = GuildOS.Compat.UnitWholeName(unit) end
        local key = nm and GuildOS:GetPlayerKey(nm, (realm and realm ~= "") and realm or GetRealmName())
        if key and not seen[key] then
            seen[key] = true
            keys[#keys + 1] = key
        end
    end
    return keys
end

----------------------------------------------------------------------
-- Zero-sum (issue #337): what the winner was charged for an item, shared equally among `keys` (whoever
-- is in the raid, the winner too), the remainder dropped. Each share is an entry of the log, never held
-- to a cap. Returns what each got, { { key, amount }, ... }, for an undo to take back.
----------------------------------------------------------------------
function Points:Split(keys, total, reason)
    local shares = {}
    total = math.floor(tonumber(total) or 0)
    if not GuildOS:IsOfficer() or #keys == 0 or total <= 0 then return shares end
    local share = math.floor(total / #keys)
    if share <= 0 then return shares end
    local entries = {}
    local epgp = self:GetMode() == "epgp"
    for _, key in ipairs(keys) do
        local e = self:MakeEntry(key, share, reason, "split")
        if epgp then e.acct = "ep" end
        self:ApplyEntry(e); self:MarkApplied(e.op)
        entries[#entries + 1] = e
        shares[#shares + 1] = { key = key, amount = share }
    end
    publishDelta(entries)
    self:Refresh()
    return shares
end

-- The shares of a split taken back, as they were given.
function Points:UndoSplit(shares, reason)
    if not GuildOS:IsOfficer() then return 0 end
    local entries = {}
    local epgp = self:GetMode() == "epgp"
    for _, s in ipairs(shares or {}) do
        local e = self:MakeEntry(s.key, -s.amount, reason, "undo")
        if epgp then e.acct = "ep" end
        self:ApplyEntry(e); self:MarkApplied(e.op)
        entries[#entries + 1] = e
    end
    if #entries > 0 then publishDelta(entries) end
    self:Refresh()
    return #entries
end

----------------------------------------------------------------------
-- Queue accounts (issue #337)
-- pool.queues[acct] = { seq = n, op = <the entry that set it>, list = { key, ... } }, the first of the
-- list first in line. Every change is an entry that carries the whole order and the queue's next
-- sequence number: an entry with a higher number replaces the order, one with a lower number is late and
-- changes nothing, and two with the same number settle by their op, so every client ends on the same
-- order in whatever order the entries reach it.
----------------------------------------------------------------------
-- The order of the queue `acct`, first in line first. Not a copy: never changed by a caller.
function Points:Queue(acct, pool)
    pool = pool or self:Pool()
    local q = pool.queues and pool.queues[acct]
    return q and q.list or {}
end

-- The place of `key` in the queue, or nil.
function Points:QueuePos(acct, key, pool)
    for i, k in ipairs(self:Queue(acct, pool)) do
        if k == key then return i end
    end
    return nil
end

-- Whether `e` is a queue entry this client can apply: a peer's are read as carefully as its own.
local function queueEntry(e)
    if not (type(e) == "table" and type(e.op) == "string" and type(e.acct) == "string" and #e.acct <= 8
        and e.acct:find("^[a-z0-9]+$") and type(e.seq) == "number" and e.seq == math.floor(e.seq)
        and e.seq >= 1 and e.seq < 2 ^ 31 and type(e.list) == "table") then
        return false
    end
    local n, seen = 0, {}
    for _ in pairs(e.list) do n = n + 1 end
    if n ~= #e.list or n > QUEUE_MAX then return false end
    for _, key in ipairs(e.list) do
        if type(key) ~= "string" or key == "" or #key > QUEUE_KEY_MAX or key:find("%c") or seen[key] then return false end
        seen[key] = true
    end
    return true
end

function Points:ApplyQueueEntry(e, pool)
    if not queueEntry(e) then return false end
    pool = pool or self:Pool()
    pool.queues = pool.queues or {}
    local q = pool.queues[e.acct]
    if q and (e.seq < q.seq or (e.seq == q.seq and e.op <= q.op)) then return false end
    local list = {}
    for i, key in ipairs(e.list) do list[i] = key end
    pool.queues[e.acct] = { seq = e.seq, op = e.op, list = list }
    return true
end

-- The queue's order becomes `list`. Kept here whoever awards, and told to the guild when an officer
-- does, as a counter's entry is. Returns the entry, or nil.
function Points:SetQueue(acct, list)
    local pool = self:Pool()
    local q = pool.queues and pool.queues[acct]
    local e = {
        op = newOp(), acct = acct, seq = (q and q.seq or 0) + 1, list = list,
        author = GuildOS.Compat.PlayerName(), ts = GetServerTime(),
        core = self:ActiveCore(),
    }
    if not self:ApplyQueueEntry(e, pool) then return nil end
    self:MarkApplied(e.op, pool)
    if GuildOS:IsOfficer() and canTell() then
        publish("qset", { entries = { e } })
    end
    self:Refresh()
    return e
end

-- Whoever of `keys` the queue does not hold joins it: at the end, in the order of their names (so two
-- clients that add the same raid end on the same order), or each at a random place when `newcomer` is
-- "random". Returns how many joined.
function Points:QueueJoin(acct, keys, newcomer)
    local list, held, fresh = {}, {}, {}
    for i, key in ipairs(self:Queue(acct)) do list[i], held[key] = key, true end
    for _, key in ipairs(keys) do
        if not held[key] and #list + #fresh < QUEUE_MAX then
            held[key] = true
            fresh[#fresh + 1] = key
        end
    end
    if #fresh == 0 then return 0 end
    table.sort(fresh, function(a, b) return a:lower() < b:lower() end)
    for _, key in ipairs(fresh) do
        if newcomer == "random" then
            table.insert(list, math.random(1, #list + 1), key)
        else
            list[#list + 1] = key
        end
    end
    return self:SetQueue(acct, list) and #fresh or 0
end

-- The winner goes to the end of the queue. `frozen` is the classic Suicide Kings rule: only whoever
-- is in the raid (`present`, a list of keys) moves up, and whoever is absent keeps their slot, so the
-- winner lands in the slot of the last raider below them. Without it everyone below moves up and the
-- winner is last of all. Returns the move, { acct, key, slots }, for an undo; nil when nothing moved.
function Points:QueueBottom(acct, key, present, frozen)
    local old = self:Queue(acct)
    local from = self:QueuePos(acct, key)
    if not from then return nil end
    local here = {}
    for _, k in ipairs(present or {}) do here[k] = true end
    -- The slots that take part: the winner's, and every one below it (held by a raider, when frozen).
    local slots = { from }
    for i = from + 1, #old do
        if not frozen or here[old[i]] then slots[#slots + 1] = i end
    end
    if #slots < 2 then return nil end
    local list = {}
    for i, k in ipairs(old) do list[i] = k end
    for n = 1, #slots - 1 do list[slots[n]] = old[slots[n + 1]] end
    list[slots[#slots]] = key
    if not self:SetQueue(acct, list) then return nil end
    -- Slots in a row (nobody absent between them) are kept as their first and last alone.
    if slots[#slots] - slots[1] == #slots - 1 then return { acct = acct, key = key, from = slots[1], to = slots[#slots] } end
    return { acct = acct, key = key, slots = slots }
end

-- A move of `QueueBottom` taken back: everyone it moved goes back to the slot they had. When the
-- queue changed in between so that the winner is no longer where the move left them, the winner alone
-- goes back to their slot.
function Points:QueueUndo(move)
    if type(move) ~= "table" or not move.acct then return false end
    local old = self:Queue(move.acct)
    local slots = move.slots
    if not slots then
        slots = {}
        for i = move.from, move.to do slots[#slots + 1] = i end
    end
    local list = {}
    for i, k in ipairs(old) do list[i] = k end
    if old[slots[#slots]] == move.key then
        for n = #slots, 2, -1 do list[slots[n]] = old[slots[n - 1]] end
        list[slots[1]] = move.key
    else
        local at = self:QueuePos(move.acct, move.key)
        if not at then return false end
        table.remove(list, at)
        table.insert(list, math.min(slots[1], #list + 1), move.key)
    end
    return self:SetQueue(move.acct, list) ~= nil
end

-- The queue for the points window: { { key, name, class, value = <place> }, ... }, first in line first.
function Points:QueueStandings(acct, pool)
    local list = {}
    for i, key in ipairs(self:Queue(acct, pool)) do
        local m = GuildOS.db.members and GuildOS.db.members[key]
        list[i] = { key = key, name = key:match("^([^-]+)") or key, class = (m and m.class) or "", value = i }
    end
    return list
end

-- The queues of a snapshot, as this client keeps them: each read as an entry is.
local function localQueues(queues)
    local out = {}
    for acct, q in pairs(queues) do
        if type(q) == "table" and type(q.list) == "table" then
            local list, seen = {}, {}
            for _, key in ipairs(q.list) do
                if type(key) == "string" then
                    key = GuildOS:LocalMemberKey(key)
                    if not seen[key] then seen[key] = true; list[#list + 1] = key end
                end
            end
            local e = { op = q.op, acct = acct, seq = q.seq, list = list }
            if queueEntry(e) then out[acct] = e end
        end
    end
    return out
end

-- A counter key another client built, as this client keys it: the member's part rebuilt (issue #97),
-- and a bonus kept per item (issue #433) keeping its "#itemId", which LocalMemberKey alone would cut off
-- on WoW: Forever along with the realm.
local function localCounterKey(key)
    local who, item = key:match("^(.-)(#%d+)$")
    if who and who ~= "" then return GuildOS:LocalMemberKey(who) .. item end
    return GuildOS:LocalMemberKey(key)
end

-- The accounts of a snapshot, as this client keeps them: every figure checked, every key its own.
local function localAccounts(accounts)
    local out = {}
    for acct, a in pairs(accounts) do
        if type(acct) == "string" and acct:find("^[a-z0-9]+$") and #acct <= 8 and type(a) == "table"
            and resetOk(a.rs) and type(a.per) == "number" and type(a.v) == "table" then
            local v = {}
            for key, n in pairs(a.v) do
                if type(key) == "string" and type(n) == "number" and n > 0 and n < math.huge then
                    key = localCounterKey(key)
                    v[key] = (v[key] or 0) + math.floor(n)
                end
            end
            local t = {}
            for key, at in pairs(type(a.t) == "table" and a.t or {}) do
                if type(key) == "string" and type(at) == "number" and at > 0 and at < math.huge then
                    key = localCounterKey(key)
                    t[key] = math.max(t[key] or 0, at)
                end
            end
            -- A decaying counter's weeks (ADR-0057): the week each key last moved.
            local w
            if a.rs == "decay" then
                w = {}
                for key, at in pairs(type(a.w) == "table" and a.w or {}) do
                    if type(key) == "string" and type(at) == "number" and at >= 0 and at < math.huge then
                        w[localCounterKey(key)] = math.floor(at)
                    end
                end
            end
            out[acct] = { rs = a.rs, per = a.per, v = v, t = t, w = w }
        end
    end
    return out
end

-- A snapshot's accounts into this client's, account by account (see "Counter accounts" above).
function Points:MergeAccounts(pool, accounts)
    pool.accounts = pool.accounts or {}
    for acct, theirs in pairs(localAccounts(accounts)) do
        local mine = pool.accounts[acct]
        if not mine then
            pool.accounts[acct] = theirs
        elseif mine.rs ~= theirs.rs then
            -- Reset another way than here: two periods that cannot be compared. What is here stays,
            -- unless it is empty; the entry that changes how an account resets says so by itself.
            if next(mine.v) == nil then pool.accounts[acct] = theirs end
        elseif samePeriod(mine.rs, theirs.per, mine.per) then
            mine.t = mine.t or {}
            local keys = {}
            for key in pairs(mine.v) do keys[key] = true end
            for key in pairs(theirs.v) do keys[key] = true end
            for key in pairs(mine.t) do keys[key] = true end
            for key in pairs(theirs.t) do keys[key] = true end
            for key in pairs(keys) do
                local mineAt, theirsAt = mine.t[key] or 0, theirs.t[key] or 0
                local has, got = mine.v[key] or 0, theirs.v[key] or 0
                local takeTheirs
                if mineAt > 0 and theirsAt > 0 and mineAt ~= theirsAt then
                    takeTheirs = theirsAt > mineAt
                else
                    takeTheirs = got > has
                end
                if takeTheirs then has = got end
                mine.v[key] = has > 0 and has or nil
                -- A decaying figure goes with the week it was moved in.
                if mine.rs == "decay" and takeTheirs then
                    mine.w = mine.w or {}
                    mine.w[key] = theirs.w and theirs.w[key] or nil
                end
                if math.max(mineAt, theirsAt) > 0 then mine.t[key] = math.max(mineAt, theirsAt) end
            end
        elseif theirs.per > mine.per then
            pool.accounts[acct] = theirs
        end
    end
end

----------------------------------------------------------------------
-- Sync (domain "points")
-- Delta entries carry a `core` field so receivers route them to the
-- right pool. Snapshots carry `core` in the payload.
-- Old clients without the `core` field fall back to global db.points.
----------------------------------------------------------------------
----------------------------------------------------------------------
-- Entries for a core this client does not have (yet), kept until it arrives (review of #339)
-- An entry is published once, with no ack, and SyncService drops an envelope it has seen: skipped
-- unkept, nothing would ever bring it back. db.pointsWaiting[core] holds them, in the order heard, as
-- { act, e, at }; the core created, imported or renamed into existence here plays them
-- (ReplayWaiting), each applied once (appliedOps). Bounded as SavedVariables must be: WAIT_MAX entries
-- a core (the oldest go first), WAIT_CORES cores (the one heard of longest ago goes), WAIT_AGE seconds.
----------------------------------------------------------------------
local WAIT_MAX, WAIT_CORES, WAIT_AGE = 200, 8, 30 * 86400

local function waiting()
    local w = GuildOS.db.pointsWaiting
    if type(w) ~= "table" then w = {}; GuildOS.db.pointsWaiting = w end
    return w
end

-- The name an entry gives a core is the sender's: what was kept here before a rename, and an officer
-- whose client has not seen it yet, still say the old one. db.pointsAliases[old] = { to, at } is each
-- rename here (CoreManager's moveCore, NoteRename), at most ALIAS_MAX, let go after WAIT_AGE as what
-- is kept is.
local ALIAS_MAX = 16

function Points:NoteRename(oldName, newName)
    if type(oldName) ~= "string" or type(newName) ~= "string" or oldName == newName or #oldName > 96 then return end
    local a = GuildOS.db.pointsAliases
    if type(a) ~= "table" then a = {}; GuildOS.db.pointsAliases = a end
    local now = GetServerTime()
    a[newName] = nil                       -- a core's own name now, no one's alias
    a[oldName] = { to = newName, at = now }
    local n, oldest, oldestAt = 0, nil, math.huge
    for name, to in pairs(a) do
        local at = type(to) == "table" and tonumber(to.at) or 0
        if at < now - WAIT_AGE then a[name] = nil else
            n = n + 1
            if at < oldestAt then oldest, oldestAt = name, at end
        end
    end
    if n > ALIAS_MAX and oldest then a[oldest] = nil end
    if next(a) == nil then GuildOS.db.pointsAliases = nil end
end

-- The core this client has for the name `name` an entry gives, or nil. Its own name; else where a
-- rename here took it (pointsAliases); else the Discord core known here under another name (named by
-- its tag, coreFor): the one whose Discord name it is, or whose tag it reduces to (the name it had on
-- Discord when it was made, before a rename this client never saw).
function Points:CoreNamed(name)
    local cores = GuildOS.db and GuildOS.db.cores
    if type(name) ~= "string" or name == "" or type(cores) ~= "table" then return nil end
    local a, since = GuildOS.db.pointsAliases, GetServerTime() - WAIT_AGE
    for _ = 1, ALIAS_MAX + 1 do
        if type(cores[name]) == "table" then return name end
        local to = type(a) == "table" and a[name]
        if not (type(to) == "table" and type(to.to) == "string" and (tonumber(to.at) or 0) >= since) then break end
        name = to.to
    end
    -- A Discord core known here under another name: by the Discord name it carries, or by the tag the
    -- name reduces to. Only when exactly one core answers: a name the Discord reused can point at two
    -- (one core remembers it as its Discord name, another holds its tag), and an entry applied to the
    -- wrong core is worse than an entry kept until it is clear.
    local CM = GuildOS.CoreManager
    local slug = CM and CM.Slug and CM.Slug(name)
    local found, many = nil, false
    for here, core in pairs(cores) do
        if type(core) == "table" and type(core.discordTag) == "string"
            and (core.discordName == name or core.discordTag == slug) then
            if found and found ~= here then many = true end
            found = here
        end
    end
    return (not many) and found or nil
end

-- The core an entry names: the one holding its tag here when it carries one (web #928), else by its
-- name (CoreNamed).
function Points:CoreOf(core, tag)
    return heldBy(tag) or self:CoreNamed(core)
end

-- The pool an entry naming `core` goes to: the guild's for none, the core's this client has for it
-- (CoreOf: by its tag, else its name), nil while it has none.
local function poolFor(core, tag)
    if core == nil or core == "" then return Points:GetDBForCore(core) end
    local here = Points:CoreOf(core, tag)
    return here and Points:GetDBForCore(here) or nil
end

-- Keeps `e` (an entry of `act`) for the core it names, when that is a core this client lacks.
local function keepForLater(act, e)
    local core = e.core
    if type(core) ~= "string" or core == "" or #core > 96 or type(e.op) ~= "string" then return end
    local w, now = waiting(), GetServerTime()
    local list = w[core]
    if type(list) ~= "table" then
        local n, oldest, oldestAt = 0, nil, math.huge
        for name, l in pairs(w) do
            n = n + 1
            local last = type(l) == "table" and l[#l] and tonumber(l[#l].at) or 0
            if last < oldestAt then oldest, oldestAt = name, last end
        end
        if n >= WAIT_CORES and oldest then w[oldest] = nil end
        list = {}
        w[core] = list
    end
    for _, kept in ipairs(list) do
        if type(kept) == "table" and type(kept.e) == "table" and kept.e.op == e.op then return end
    end
    list[#list + 1] = { act = act, e = e, at = now }
    while #list > WAIT_MAX do table.remove(list, 1) end
end
Points.KeepForLater = keepForLater

-- Plays what was kept for `coreName`, now that this client has it, under that name or one that is it
-- (CoreNamed: renamed here, or the Discord's); what is too old is let go. Returns how many entries were
-- played.
function Points:ReplayWaiting(coreName)
    local w = GuildOS.db and GuildOS.db.pointsWaiting
    if type(w) ~= "table" or type(coreName) ~= "string" then return 0 end
    if not self:GetDBForCore(coreName) then return 0 end
    local names = {}
    for name, list in pairs(w) do
        local first = type(list) == "table" and type(list[1]) == "table" and type(list[1].e) == "table" and list[1].e
        local here = first and heldBy(first.coreTag) or (type(list) == "table" and self:CoreNamed(name))
        if here == coreName then names[#names + 1] = name end
    end
    table.sort(names)
    local since, n = GetServerTime() - WAIT_AGE, 0
    for _, name in ipairs(names) do
        local list = w[name]
        w[name] = nil
        for _, kept in ipairs(list) do
            if type(kept) == "table" and type(kept.e) == "table" and (tonumber(kept.at) or 0) >= since
                and (kept.act == "delta" or kept.act == "cdelta" or kept.act == "qset") then
                kept.e.core = coreName
                self:OnSync({ act = kept.act, data = { entries = { kept.e } } })
                n = n + 1
            end
        end
    end
    if next(w) == nil then GuildOS.db.pointsWaiting = nil end
    return n
end

-- Every core kept for that this client has by now (at login: the inbox's import ran first), and what
-- is too old let go.
function Points:ReplayAllWaiting()
    local w = GuildOS.db and GuildOS.db.pointsWaiting
    if type(w) ~= "table" then return end
    local since, names = GetServerTime() - WAIT_AGE, {}
    for name, list in pairs(w) do
        local last = type(list) == "table" and list[#list] and tonumber(list[#list].at) or 0
        if type(name) ~= "string" or last < since then w[name] = nil else names[#names + 1] = name end
    end
    for _, name in ipairs(names) do
        local list = w[name]
        local first = type(list) == "table" and type(list[1]) == "table" and type(list[1].e) == "table" and list[1].e
        local here = (first and heldBy(first.coreTag)) or self:CoreNamed(name)
        if here then self:ReplayWaiting(here) end
    end
    if GuildOS.db.pointsWaiting and next(GuildOS.db.pointsWaiting) == nil then GuildOS.db.pointsWaiting = nil end
end

function Points:OnSync(env, sender)
    self:NoteVersion(env.av)
    local d = env.data
    if env.act == "delta" and d and d.entries then
        local applied = false
        for _, e in ipairs(d.entries) do
            e.key = GuildOS:LocalMemberKey(e.key)   -- the sending officer's key, as this client's (#97)
            -- A core this client does not have (yet): kept, never marked, so it lands once it arrives.
            local pool = poolFor(e.core, e.coreTag)
            if not pool then keepForLater("delta", e) end
            -- An op held by a snapshot's digest only (OnSync) is applied already too.
            if pool and e.op and not pool.appliedOps[e.op] and not pool.appliedOps["#" .. digest(e.op)]
                and not heldTimeless(pool, e.op) then
                self:ApplyEntry(e, pool)
                self:MarkApplied(e.op, pool)
                applied = true
            elseif pool and type(e.op) == "string" then
                -- Held already: told again by another officer a moment ago, so this one need not (Resend).
                self.told = self.told or {}
                self.told[e.op] = GetTime()
            end
        end
        if applied then self:RefreshSoon() end
    elseif env.act == "cdelta" and type(d) == "table" and type(d.entries) == "table" then
        -- The counters' own entries (issue #334), each applied once like the points'.
        local applied = false
        for _, e in ipairs(d.entries) do
            if type(e) == "table" and type(e.key) == "string" and type(e.op) == "string" then
                e.key = localCounterKey(e.key)
                local pool = poolFor(e.core, e.coreTag)
                if not pool then keepForLater("cdelta", e) end
                if pool and not pool.appliedOps[e.op] then
                    applied = self:ApplyCounterEntry(e, pool) or applied
                    self:MarkApplied(e.op, pool)
                end
            end
        end
        if applied then self:RefreshSoon() end
    elseif env.act == "qset" and type(d) == "table" and type(d.entries) == "table" then
        -- The queues' own entries (issue #337), each applied once; the newest order wins.
        local applied = false
        for _, e in ipairs(d.entries) do
            if type(e) == "table" and type(e.op) == "string" and type(e.list) == "table" then
                local pool = poolFor(e.core, e.coreTag)
                if not pool then keepForLater("qset", e) end
                -- A group's own queue, from a client that does not know it uses its elenco's (#352): as
                -- with its snapshot, the elenco's queue here is not the group's and is left alone.
                local here = pool and type(e.core) == "string" and e.core ~= "" and self:CoreOf(e.core, e.coreTag)
                if here and ownerOf(here) ~= here then
                    self:MarkApplied(e.op, pool)
                elseif pool and not pool.appliedOps[e.op] then
                    local list, seen = {}, {}
                    for _, key in ipairs(e.list) do
                        if type(key) == "string" then
                            key = GuildOS:LocalMemberKey(key)
                            if not seen[key] then seen[key] = true; list[#list + 1] = key end
                        end
                    end
                    applied = self:ApplyQueueEntry({ op = e.op, acct = e.acct, seq = e.seq, list = list }, pool) or applied
                    self:MarkApplied(e.op, pool)
                end
            end
        end
        if applied then self:RefreshSoon() end
    elseif (env.act == "snapshot" or env.act == "probe") and d then
        -- By the tag first (web #928): the core holding it here, whatever the sender calls it.
        local held = type(d.core) == "string" and d.core ~= "" and heldBy(d.coreTag)
        if held then d.core = held end
        -- A group's own pool, from a client that does not know it uses its elenco's (#352): the elenco's
        -- standings here are not the group's, and are left alone.
        if ownerOf(d.core) ~= d.core then return end
        local pool = self:GetDBForCore(d.core)
        -- A core this client does not have: no pool to write, and its revision left unread, so the
        -- officer's next snapshot for it lands once the core does.
        if not pool then return end
        -- Use a composite revision key so per-core snapshots don't
        -- overwrite each other's revision counter.
        local domain = d.core and ("points:" .. d.core) or "points"
        if env.act == "probe" then return self:OnProbe(pool, d, domain, sender) end
        -- A snapshot of this version is safe in any order (settings by their stamps, standings only when it
        -- holds all this pool holds): its revision orders nothing. One from before keeps its revision check.
        local modern = type(d.configAt) == "table" or type(d.ops) == "table"
        if modern or GuildOS.SyncService:ShouldApply(domain, "standings", env.rev) then
            self:TakeSnapshot(pool, d, domain, env.rev)
        end
    end
end

-- A snapshot that passed its revision (launch blocker 1). It never destroys points held here:
--   * its settings merge key by key, the newest edit of each winning (MergeConfig);
--   * its standings are taken (adoption) by a fresh pool, or from an officer's "Send to guild" or an answer
--     (`kind` "send" or "answer") whose sender holds every op this pool holds (Covered): what it holds
--     beyond, this pool lacked, and gets;
--   * otherwise this pool keeps its standings, tells the guild again the entries the sender lacks (a delta:
--     whoever has them applies none twice), answers a "Send to guild" or a client from before with its own
--     snapshot (never an answer: no ping-pong; nor a "sides" one, for the clients from before EPGP's two
--     sides), and, when the sender holds ops this pool lacks, asks for them with a probe.
function Points:TakeSnapshot(pool, d, domain, rev)
    local h = self:ReadHeld(d, pool)
    local covered, want = false, nil
    if d.standings ~= nil and h ~= nil and (d.kind == "send" or d.kind == "answer") then covered, want = self:Covered(pool, h) end
    local take = d.standings ~= nil and (self:Fresh(pool) or covered)
    local keepOurs = d.standings ~= nil and not take
    if type(d.config) == "table" or d.mode then self:MergeConfig(pool, d.config or {}, d.configAt, d.mode) end
    if take then
        -- Keyed this client's way; one member under two of the sender's keys adds up (#97).
        pool.standings = GuildOS:LocalizeMemberTable(d.standings, function(a, b)
            -- Each record began at the starting points: counted once (#97).
            a.current = (a.current or 0) + (b.current or 0) - ((pool.config and pool.config.startingPoints) or 0)
            a.earned  = (a.earned or 0) + (b.earned or 0)
            a.spent   = (a.spent or 0) + (b.spent or 0)
            return a
        end)
        self:Tidy(pool)
        if h then self:Adopt(pool, h) end
    end
    -- The counters, when the officer's client keeps them (issue #334); one from before says
    -- nothing of them, and they stay as they are here.
    -- Merged, never replaced: a snapshot older than tonight leaves tonight's figures alone.
    if type(d.accounts) == "table" then self:MergeAccounts(pool, d.accounts) end
    -- What each named reason has given this week, for its cap: the higher figure of each.
    self:MergeWeekly(pool, d.weekly)
    -- The bank lines granted already: merged, so no officer grants one again.
    if type(d.bankDone) == "table" then
        for lid, v in pairs(d.bankDone) do
            if type(lid) == "string" and #lid <= 80 and type(v) == "table" then self:NoteBankDone(pool, lid, v.t, v.s) end
        end
    end
    -- The queues (issue #337): each one's newest order wins, as with its entries.
    if type(d.queues) == "table" then
        for _, e in pairs(localQueues(d.queues)) do self:ApplyQueueEntry(e, pool) end
    end
    GuildOS.SyncService:SetRevision(domain, "standings", rev)
    if keepOurs and h then
        local lines = self:Missing(pool, h.held)
        local behind, wanted = self:Behind(pool, h)
        for _, b in ipairs(want or {}) do wanted[#wanted + 1] = b end
        local differing = self:Differing(pool, h)
        if d.kind == "send" then
            local SS = GuildOS.SyncService
            self:Reconcile(d.core, domain, SS.GetRevision and SS:GetRevision(domain, "standings") or rev, differing)
        end
        self:Resend(lines, d.core)
        -- The sender holds ops this pool lacks: asked for, with the buckets to check digest by digest.
        if d.kind ~= "sides" and (behind or #wanted > 0) then self:ProbeSoon(d.core, wanted) end
    elseif keepOurs then
        local SS = GuildOS.SyncService
        self:Reconcile(d.core, domain, SS.GetRevision and SS:GetRevision(domain, "standings") or rev)
    end
    self:RefreshSoon()
end

-- A snapshot's standings taken (TakeSnapshot): what its sender holds, this pool holds now. Its ops are listed
-- and marked applied (an entry arriving later applies nothing), those it named by digest only listed by
-- their bucket and digest, and the buckets that differed take the sender's figures and digests. A bucket the
-- sender holds and this pool held nothing of, with no digests sent, is taken without them (it is then never
-- one this pool can vouch for digest by digest).
function Points:Adopt(pool, h)
    local known = knownOf(pool)
    local differed = {}
    eachDiffering(pool, h, function(b) differed[#differed + 1] = b end)
    local c = cacheOf(pool)
    for _, op in ipairs(h.theirs) do
        if not c.has[binOf(c, op)] then know(pool, op, opTime(op) >= h.cut) end
        self:MarkApplied(op, pool)
    end
    local adopt = {}
    for bin, b in pairs(h.hashed) do if not cacheOf(pool).has[bin] then adopt[#adopt + 1] = { bin, b } end end
    for _, a in ipairs(adopt) do
        local dg = bytesDigest(a[1])
        know(pool, string.format("%X-#%s", a[2] * BUCKET, dg), a[2] * BUCKET >= h.cut)
        self:MarkApplied("#" .. dg, pool)
    end
    for _, b in ipairs(differed) do
        local theirs, set = h.buckets[b], h.digests[b]
        if not theirs then
            known.buckets[b] = nil
        else
            local hexes
            if set then
                hexes = {}
                for bin in pairs(set) do hexes[#hexes + 1] = bytesDigest(bin) end
            end
            known.buckets[b] = { theirs[1], theirs[2], hexes }
        end
    end
    -- The sender's ops with no second: kept, and marked applied by their digest (OnRaidEnd and the deltas
    -- check it), so tonight's awards are never paid here a second time.
    known.timeless = type(known.timeless) == "table" and known.timeless or {}
    for bin, day in pairs(h.timeless) do
        local hx = bytesDigest(bin)
        if not known.timeless[hx] then
            known.timeless[hx] = day * 86400
            self:MarkApplied("#" .. hx, pool)
        end
    end
    if h.since then known.floor = math.max(tonumber(known.floor) or 0, h.since - 1) end
end

-- The buckets an answer to the sender `h` describes carries the digests of: those this pool holds ops in and
-- counts differently from it, before this pool's own cut (where the receiver checks buckets, Covered).
function Points:Differing(pool, h)
    local k = knownOf(pool)
    local floor = tonumber(k.floor) or 0
    local cutB = floor > 0 and math.floor(floor / BUCKET) + 1 or 0
    local list = {}
    for b, mine in pairs(k.buckets) do
        local theirs = h.buckets[b] or { 0, 0 }
        if b < cutB and mine[1] > 0 and (mine[1] ~= theirs[1] or mine[2] ~= theirs[2]) and #list < 40 then
            list[#list + 1] = b
        end
    end
    table.sort(list)
    return list
end

-- Whether the sender `h` describes holds ops this pool lacks: one of its listed ops not here, or a bucket
-- before its cut that differs where it holds some. Returns that, and those buckets.
function Points:Behind(pool, h)
    local c = cacheOf(pool)
    local behind = false
    for _, op in ipairs(h.theirs) do
        if not c.has[binOf(c, op)] and not pool.appliedOps[op] then behind = true end
    end
    for bin in pairs(h.hashed) do
        if not behind and not c.has[bin] and not pool.appliedOps["#" .. bytesDigest(bin)] then behind = true end
    end
    local mineTimeless = type(knownOf(pool).timeless) == "table" and knownOf(pool).timeless or {}
    for bin in pairs(h.timeless) do
        if not behind and not mineTimeless[bytesDigest(bin)] and not c.has[bin] then behind = true end
    end
    local wanted = {}
    eachDiffering(pool, h, function(b, _, theirs)
        if theirs[1] > 0 then behind = true; if #wanted < 40 then wanted[#wanted + 1] = b end end
    end)
    return behind, wanted
end

-- The entries a snapshot's sender or a prober lacked, told to the guild again from this client's history:
-- whoever holds them already applies none twice (by its op), the sender applies them at last. An officer's
-- only. Each entry is told by its own author first; any other officer tells it only RESEND_LATE seconds later,
-- if nobody did meanwhile (`told`, from the deltas heard that changed nothing): a re-send of a thousand entries
-- takes long enough to arrive that every officer starting at once would each send it whole.
Points.RESEND_LATE = 45
function Points:Resend(lines, core)
    if not (GuildOS:IsOfficer() and GuildOS.SyncService) or #lines == 0 then return end
    local me = GuildOS.Compat.PlayerName()
    local mine, others = {}, {}
    for _, l in ipairs(lines) do
        if l.author == me then mine[#mine + 1] = l else others[#others + 1] = l end
    end
    local function tell(list)
        local entries, told, now = {}, self.told or {}, GetTime()
        for _, l in ipairs(list) do
            if not (told[l.op] and now - told[l.op] < self.RESEND_LATE * 2) then
                told[l.op] = now
                entries[#entries + 1] = {
                    op = l.op, key = l.key, name = l.name, delta = l.delta, reason = l.reason, kind = l.kind,
                    author = l.author, ts = l.ts, rk = l.rk, acct = l.acct, lid = l.lid,
                    core = (type(core) == "string" and core ~= "") and core or nil,
                }
            end
        end
        self.told = told
        if #entries > 0 then publish("delta", { entries = entries }) end
    end
    if #mine > 0 then tell(mine) end
    if #others > 0 then
        if GuildOS.Compat and GuildOS.Compat.After and self.RESEND_LATE > 0 then
            GuildOS.Compat.After(self.RESEND_LATE + math.random(0, 15), function() tell(others) end)
        else
            tell(others)
        end
    end
end
Points.RECONCILE_WAIT = 3   -- seconds (and up to three more) before an answer goes: the first officer to answer
                            -- spares the others theirs
Points.PROBE_WAIT = 8       -- seconds (and up to four more) before a probe goes, once re-sent entries landed
Points.PROBE_GAP = 120      -- seconds between two probes of one pool

-- A snapshot kept back (TakeSnapshot) or a probe that asks (OnProbe): this officer's own goes out a moment
-- later, as an answer, with the digests of the buckets `digests` names, unless a newer one came meanwhile
-- (another officer answered first).
function Points:Reconcile(core, domain, rev, digests)
    if not GuildOS:IsOfficer() then return end
    local function answer()
        local SS = GuildOS.SyncService
        if not SS.GetRevision or SS:GetRevision(domain, "standings") == rev then
            self:BroadcastSnapshot(core or "", "answer", digests)
        end
    end
    if self.RECONCILE_WAIT > 0 and GuildOS.Compat and GuildOS.Compat.After then
        GuildOS.Compat.After(self.RECONCILE_WAIT + math.random(0, 3), answer)
    else
        answer()
    end
end

-- A probe (catching up, launch blocker 1): no standings, only what the pool holds (SnapshotOps), and the buckets
-- it wants checked digest by digest (`want`), with its own digests of them. Sent at login and when a snapshot
-- showed this pool behind. Whoever holds more tells it again what it can, and an officer holding all of it and
-- more answers with its snapshot and those buckets' digests, which this pool then takes (Covered).
function Points:Probe(coreName, want)
    if not GuildOS.SyncService then return end
    if coreName == nil then coreName = self:ActiveCore() else coreName = ownerOf(coreName) end
    local pool = poolOf(coreName)
    if pool.nowhere then return end
    -- A probe that wants buckets checked is held apart from one that does not: it follows an answer that
    -- lacked their digests, often seconds after the login's probe.
    self.probedAt = self.probedAt or {}
    local now, slot = GetTime(), coreName .. ((want and #want > 0) and "|want" or "")
    if self.probedAt[slot] and now - self.probedAt[slot] < self.PROBE_GAP then return end
    self.probedAt[slot] = now
    local data = self:SnapshotOps(pool, want)
    data.core, data.want = coreName, (want and #want > 0) and want or nil
    publish("probe", data)
end
function Points:ProbeSoon(core, want)
    local function go() self:Probe(core or "", want) end
    if self.PROBE_WAIT > 0 and GuildOS.Compat and GuildOS.Compat.After then
        GuildOS.Compat.After(self.PROBE_WAIT + math.random(0, 4), go)
    else
        go()
    end
end

-- A probe heard, by an officer (the role first: a member's client reads nothing of it) holding something the
-- prober lacks (Ahead). Holding all it holds too, it answers with its snapshot and the digests of every bucket
-- the two count differently (Reconcile), which the prober takes whole only once it has checked its own digests
-- against them (Covered); else it tells again the entries the prober lacks that its history keeps (Resend).
-- At most once per prober every PROBE_GAP seconds; the first answer heard cancels the others'.
function Points:OnProbe(pool, d, domain, sender)
    if not GuildOS:IsOfficer() then return end
    local h = self:ReadHeld(d, pool)
    if not h or not self:Ahead(pool, h) then return end
    self.answered = self.answered or {}
    local who, now = tostring(sender or "?") .. "|" .. domain .. (h.want and "|want" or ""), GetTime()
    if self.answered[who] and now - self.answered[who] < self.PROBE_GAP then return end
    self.answered[who] = now
    local superset = true
    local c = cacheOf(pool)
    local sets = {}
    local function holds(bin, b)
        if c.has[bin] then return true end
        if sets[b] == nil then sets[b] = bucketSet(pool, b) or false end
        return sets[b] and sets[b][bin] or false
    end
    for _, op in ipairs(h.theirs) do
        if not c.has[binOf(c, op)] and not pool.appliedOps[op] then superset = false end
    end
    for bin, b in pairs(h.hashed) do
        if superset and not holds(bin, b) and not pool.appliedOps["#" .. bytesDigest(bin)] then superset = false end
    end
    local mineTimeless = type(knownOf(pool).timeless) == "table" and knownOf(pool).timeless or {}
    for bin in pairs(h.timeless) do
        if superset and not mineTimeless[bytesDigest(bin)] and not c.has[bin] then superset = false end
    end
    -- Beyond the prober's list, bucket by bucket: where the two differ, the prober's digests must all be here
    -- (when it sent them), else it must hold fewer there (the prober then checks this pool's digests).
    eachDiffering(pool, h, function(b, mine, theirs)
        if theirs[1] == 0 then return end
        local given = h.digests[b]
        if given then
            for bin in pairs(given) do if not holds(bin, b) then superset = false end end
        elseif theirs[1] >= mine[1] or not bucketSet(pool, b) then
            superset = false
        end
    end)
    if superset then
        return self:Reconcile(d.core, domain, GuildOS.SyncService:GetRevision(domain, "standings"), self:Differing(pool, h))
    end
    self:Resend(self:Missing(pool, h.held), d.core)   -- now: `h` is the next read's once this returns
end

-- The settings of a snapshot merged key by key (launch blocker 1): the newest edit of each key wins, by
-- the stamp its officer gave it (`configAt`, StampKey): each top-level setting, each item's price
-- ("itemPrices:<id>"), each named reason ("reasons:<key>"), and the mode. A stale officer's settings never
-- revert another's edit. A client from before stamps nothing: its value of a key is taken only where no
-- edit of that key was ever stamped here.
function Points:MergeConfig(pool, given, at, mode)
    pool.config = pool.config or {}
    pool.configAt = type(pool.configAt) == "table" and pool.configAt or {}
    local mine, mineAt = pool.config, pool.configAt
    local legacy = type(at) ~= "table"
    at = legacy and {} or at
    local function newer(k)
        local ours = tonumber(mineAt[k])
        if legacy then return ours == nil end
        local theirs = tonumber(at[k])
        return theirs ~= nil and (ours == nil or theirs > ours)
    end
    local function take(k) if not legacy then mineAt[k] = tonumber(at[k]) end end
    for k, v in pairs(given) do
        if type(k) == "string" and k ~= "reasons" and k ~= "itemPrices" and newer(k) then mine[k] = v; take(k) end
    end
    local prices = type(given.itemPrices) == "table" and given.itemPrices or {}
    local reasons = {}
    for _, r in ipairs(type(given.reasons) == "table" and given.reasons or {}) do
        if type(r) == "table" and type(r.key) == "string" then reasons[r.key] = r end
    end
    local ids, rks = {}, {}
    for id in pairs(prices) do ids[tonumber(id) or id] = true end
    for rk in pairs(reasons) do rks[rk] = true end
    for k in pairs(at) do
        if type(k) == "string" then
            local id = k:match("^itemPrices:(%d+)$")
            local rk = k:match("^reasons:(.+)$")
            if id then ids[tonumber(id)] = true
            elseif rk then rks[rk] = true
            elseif not k:find(":", 1, true) and k ~= "mode" and given[k] == nil and newer(k) then
                mine[k] = nil; take(k)   -- a setting taken off by a newer edit
            end
        end
    end
    for id in pairs(ids) do
        local k = "itemPrices:" .. tostring(id)
        if newer(k) then
            mine.itemPrices = type(mine.itemPrices) == "table" and mine.itemPrices or {}
            mine.itemPrices[id] = tonumber(prices[id] or prices[tostring(id)])
            take(k)
        end
    end
    local list, at2 = {}, {}
    for _, r in ipairs(type(mine.reasons) == "table" and mine.reasons or {}) do
        if type(r) == "table" and type(r.key) == "string" then list[#list + 1] = r; at2[r.key] = #list end
    end
    local changed = false
    for rk in pairs(rks) do
        local k = "reasons:" .. rk
        if newer(k) then
            changed = true
            local theirs = reasons[rk]
            if at2[rk] then list[at2[rk]] = theirs or false
            elseif theirs then list[#list + 1] = theirs; at2[rk] = #list end
            take(k)
        end
    end
    if changed then
        local out = {}
        for _, r in ipairs(list) do if r and #out < MAX_REASONS then out[#out + 1] = r end end
        mine.reasons = out
    end
    if mode and newer("mode") then pool.mode = modeOf(mode); take("mode") end
end

-- The stamp of an officer's edit of one settings key (MergeConfig): the server's second, and a count that
-- tells apart two edits of one second.
-- Two officers' edits in one second never tie: the editor's name breaks it (a short hash of it, in the last
-- digits), the same way on every client.
local editSeq = 0
function Points:StampKey(pool, key)
    editSeq = (editSeq + 1) % 100
    local name, h = GuildOS.Compat.PlayerName() or "", 0
    for i = 1, #name do h = (h * 31 + name:byte(i)) % 997 end
    pool.configAt = type(pool.configAt) == "table" and pool.configAt or {}
    pool.configAt[key] = GetServerTime() + editSeq / 100 + h / 1e5
end

-- Officer authoritative snapshot (mode + config + full standings).
-- Broadcasts for the currently active core, or for the one `coreName` names (issue #338).
-- `kind`: "send" (an officer's explicit Send to guild, the only one another client's standings may take),
-- "answer" (Reconcile) or "sides" (for the clients from before EPGP's two sides); a client from before reads
-- none of it.
function Points:BroadcastSnapshot(coreName, kind, digests)
    if not GuildOS:IsOfficer() then return end
    if not GuildOS.SyncService then return end
    -- A group with the elenco's pool tells the elenco's (#352); ActiveCore says it already, or the pool
    -- InPool keeps as it is.
    if coreName == nil then coreName = self:ActiveCore() else coreName = ownerOf(coreName) end
    local pool  = poolOf(coreName)
    if pool.nowhere then return end   -- a core this client does not have: nothing of its own to tell
    local SS = GuildOS.SyncService
    local domain = (coreName ~= "") and ("points:" .. coreName) or "points"
    local rev = SS:NextRevision(domain, "standings")
    -- The guild's own pool counts what it sends under "points", and what it takes under "points:" (OnSync):
    -- a snapshot goes out above the newest one taken, or every receiver that took it drops this one.
    if coreName == "" and SS.GetRevision then
        local taken = SS:GetRevision("points:", "standings")
        if rev <= taken then
            rev = taken + 1
            SS:SetRevision(domain, "standings", rev)
        end
    end
    -- What these standings hold (launch blocker 1): ops, digests and buckets (SnapshotOps), and the stamp of
    -- each settings key (MergeConfig). A client from before reads none of it.
    local data = self:SnapshotOps(pool, digests)
    data.core, data.mode, data.config, data.configAt = coreName, pool.mode, pool.config, pool.configAt
    data.standings, data.accounts, data.queues, data.kind = pool.standings, pool.accounts, pool.queues, kind
    -- This week's figures of the named reasons' caps; a client from before reads none of it.
    data.weekly = { w = self:Week(), v = (pool.weekly and pool.weekly[self:Week()]) or {} }
    -- The bank lines whose EP was granted (Snuchyboochy), the guild's pool only.
    data.bankDone = coreName == "" and pool.bankDone or nil
    publish("snapshot", data, { rev = rev })
end

-- A settings change (launch blocker 1): the pool's mode and settings, with no standings, so no receiver's
-- points can be touched by it. A client from before reads it as a snapshot and takes the settings only (it
-- replaces standings only when a snapshot carries them).
function Points:BroadcastSettings(coreName)
    if not GuildOS:IsOfficer() or not GuildOS.SyncService then return end
    if coreName == nil then coreName = self:ActiveCore() else coreName = ownerOf(coreName) end
    local pool = poolOf(coreName)
    if pool.nowhere then return end
    local SS = GuildOS.SyncService
    local domain = (coreName ~= "") and ("points:" .. coreName) or "points"
    local rev = SS:NextRevision(domain, "standings")
    if coreName == "" and SS.GetRevision then
        local taken = SS:GetRevision("points:", "standings")
        if rev <= taken then
            rev = taken + 1
            SS:SetRevision(domain, "standings", rev)
        end
    end
    publish("snapshot", { core = coreName, mode = pool.mode, config = pool.config, configAt = pool.configAt }, { rev = rev })
end

----------------------------------------------------------------------
-- UI refresh hook (set by the Points window when built).
----------------------------------------------------------------------
function Points:Refresh()
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
end

-- What the officers' sync changed (OnSync, TakeSnapshot): at most one redraw every half second (#519), so a
-- burst of envelopes (a batch of entries, a probe's answer and the entries told again with it) redraws the
-- window once, with the last state. What this client's own officer does redraws at once (Refresh).
function Points:RefreshSoon()
    if not self.uiRefresh then return end
    if GuildOS.Coalesce and GuildOS.State and GuildOS.State.coalesce then
        GuildOS:Coalesce("points", 0.5, function() self:Refresh() end)
    else
        self:Refresh()
    end
end
