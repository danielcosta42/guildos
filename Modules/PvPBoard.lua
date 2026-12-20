----------------------------------------------------------------------
-- Guild OS - PvP board: the guild's world PvP leaderboard, bounties and nemeses (issue #694, specs/pvp-board)
--
-- A season is a calendar month (the server's). Every member's client counts its own:
--   * kills: each honorable kill in the open world, read from the game's honor line (CHAT_MSG_COMBAT_HONOR_GAIN,
--     "X dies, honorable kill..."). Inside an instance (battleground, arena, dungeon) nothing counts;
--   * deaths and who killed: a death in the open world with an enemy player's hit in the last KILLER_WINDOW
--     seconds. Read from the combat log, so only where the addon may read it (Compat.CanReadCombatLog: TBC
--     Anniversary). WoW: Forever's log arrives as Secret Values: there deaths are not counted, and the screen says so;
--   * bounty points: an officer's bounty on an enemy (name, bonus, BOUNTY_DAYS days). Killing them gives the bonus,
--     once per member and bounty.
-- Points = kills + bounty points. Each client speaks only for itself: what a stat line says about anyone else is
-- never taken. Bounties come only from an officer (by the roster's rank), and only an officer cancels one.
--
--   domain "pvp" (GUILD only)
--   stat   { s, k, d, b, lk, lt, n = { { name, count } } }     ask {}
--   bounty { id, t, pts, at, til, by, x }   (x: cancelled)
--
--   db.pvp = { mine = { [season] = { k, d, b, lk, lt, killers = { [name] = n }, claimed = { [id] = true } } },
--              board = { [key] = { s, k, d, b, lk, lt, n, at } }, bounties = { [id] = bounty } }
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local PvP = {}
GuildOS.PvPBoard = PvP

local L = GuildOS.L
local Compat = GuildOS.Compat
local DOMAIN = "pvp"

PvP.KILLER_WINDOW = 15        -- seconds an enemy player's hit names who killed me
PvP.BOUNTY_DAYS   = 7         -- a bounty lasts this long
PvP.BOUNTY_MAX    = 20        -- most points a bounty gives
PvP.BOUNTY_OPEN   = 30        -- open bounties at most
PvP.NEMESIS_SENT  = 5         -- killers a stat line carries
PvP.NAME_MAX      = 48        -- bytes of an enemy's name
PvP.SEND_GAP      = 20        -- seconds a stat line waits for more kills before it goes
PvP.ANSWER_EVERY  = 120       -- at most one answer to logins every two minutes
PvP.FUTURE        = 300       -- seconds a peer's clock may run ahead
-- The tiers, by points: the first whose floor the points reach.
PvP.TIERS = { { at = 150, key = "Champion" }, { at = 75, key = "Gold" }, { at = 25, key = "Silver" }, { at = 0, key = "Bronze" } }

local function now() return (GetServerTime and GetServerTime()) or time() end

local function store()
    local db = GuildOS.db
    db.pvp = db.pvp or {}
    local s = db.pvp
    if type(s.mine) ~= "table" then s.mine = {} end
    if type(s.board) ~= "table" then s.board = {} end
    if type(s.bounties) ~= "table" then s.bounties = {} end
    return s
end
PvP.Store = store

----------------------------------------------------------------------
-- Pure helpers
----------------------------------------------------------------------
--- The season of a time: "2026-12" (the server's month, read in UTC as the server time is).
function PvP.SeasonOf(t)
    return date("!%Y-%m", t or now())
end

--- When a season ends: the first second of the next month.
function PvP.SeasonEnd(season)
    local y, m = tostring(season or ""):match("^(%d+)%-(%d+)$")
    y, m = tonumber(y), tonumber(m)
    if not y then return nil end
    if m == 12 then y, m = y + 1, 1 else m = m + 1 end
    -- time() reads local time: shift by the client's offset so the answer is UTC midnight.
    local loc = time({ year = y, month = m, day = 1, hour = 0 })
    local utc = time(date("!*t", loc))
    return loc + (loc - utc)
end

--- Days left in the season (at least 0), rounded up.
function PvP.DaysLeft(season, t)
    local e = PvP.SeasonEnd(season)
    if not e then return 0 end
    return math.max(0, math.ceil((e - (t or now())) / 86400))
end

--- The tier for `points`: its key ("Bronze"...), never nil.
--- The next tier up from `points` and the points still missing, or nil at Champion.
function PvP.NextTier(points)
    local nextT
    for _, tier in ipairs(PvP.TIERS) do
        if (points or 0) < tier.at then nextT = tier else break end
    end
    if not nextT then return nil end
    return nextT.key, nextT.at - (points or 0)
end

function PvP.TierOf(points)
    for _, tier in ipairs(PvP.TIERS) do
        if (points or 0) >= tier.at then return tier.key end
    end
    return "Bronze"
end

--- Kills per death: the kills themselves with no death.
function PvP.KD(k, d)
    k, d = k or 0, d or 0
    if d <= 0 then return k end
    return k / d
end

--- An enemy's name as a key: its first word (no realm, no title), lowercased.
function PvP.NameKey(name)
    if type(name) ~= "string" then return nil end
    local n = name:match("^%s*([^%s%-]+)")
    return n and n:lower() or nil
end

local function cleanName(v)
    if type(v) ~= "string" or Compat.IsSecret(v) then return nil end
    v = v:gsub("[%c|]", ""):match("^%s*(.-)%s*$")
    if v == "" then return nil end
    if GuildOS.CutBytes then v = GuildOS:CutBytes(v, PvP.NAME_MAX) else v = v:sub(1, PvP.NAME_MAX) end
    return v
end
PvP.CleanName = cleanName

local function int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= v then return nil end
    v = math.floor(v)
    if v < lo or v > hi then return nil end
    return v
end

-- A Lua pattern from a game format string: %s and %d become captures, the rest is literal.
local function patternOf(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%%(%d)%$s", "(.-)"):gsub("%%%%(%d)%$d", "(%%d+)")
    p = p:gsub("%%%%s", "(.-)"):gsub("%%%%d", "(%%d+)")
    return "^" .. p .. "$"
end
PvP.PatternOf = patternOf

--- The victim of an honor line, or nil: "Ana dies, honorable kill Rank: Scout (Estimated Honor Points: 12)" -> "Ana".
function PvP.VictimOf(msg)
    if type(msg) ~= "string" or Compat.IsSecret(msg) then return nil end
    for _, fmt in ipairs(Compat.HonorGainFormats()) do
        local p = patternOf(fmt)
        local who = p and msg:match(p)
        if who and who ~= "" then return cleanName(who) end
    end
    -- No global (or another wording): the name before " dies".
    return cleanName(msg:match("^(.-) dies"))
end

--- Whether this character is in the open world now: no instance of any kind.
function PvP.InWorld()
    if not IsInInstance then return true end
    local inside = IsInInstance()
    return not inside
end

----------------------------------------------------------------------
-- My season
----------------------------------------------------------------------
--- A member's name to show: the realm only when it is not mine.
function PvP.NameOf(key)
    if type(key) ~= "string" then return "?" end
    local name, realm = key:match("^([^-]+)-(.+)$")
    if not name then return key end
    local mine = GuildOS.RealmName and GuildOS:RealmName()
    if mine and (realm == mine or realm == mine:gsub("[%s%-]", "")) then return name end
    return key
end

function PvP:MyKey()
    return GuildOS:GetPlayerKey(Compat.PlayerName(), GetRealmName and GetRealmName())
end

function PvP:Mine(season)
    season = season or PvP.SeasonOf()
    local s = store()
    local m = s.mine[season]
    if type(m) ~= "table" then
        m = { k = 0, d = 0, b = 0, killers = {}, claimed = {} }
        s.mine[season] = m
    end
    return m
end

--- The open bounty on an enemy by name, or nil.
function PvP:BountyOn(name, t)
    local nk = PvP.NameKey(name)
    if not nk then return nil end
    t = t or now()
    for _, b in pairs(store().bounties) do
        if not b.x and (b.til or 0) > t and PvP.NameKey(b.t) == nk then return b end
    end
    return nil
end

--- An honorable kill of `victim`, now. Counted only in the open world. Returns the bounty bonus it earned (0 or more),
--- or nil when it did not count.
function PvP:OnKill(victim, t)
    victim = cleanName(victim)
    if not victim or not PvP.InWorld() then return nil end
    t = t or now()
    local m = self:Mine(PvP.SeasonOf(t))
    m.k = (m.k or 0) + 1
    m.lk, m.lt = victim, t
    local bonus = 0
    local b = self:BountyOn(victim, t)
    if b and not m.claimed[b.id] then
        m.claimed[b.id] = true
        bonus = b.pts or 0
        m.b = (m.b or 0) + bonus
        GuildOS:Print(string.format(L["Bounty on %s claimed: +%d points."], b.t, bonus))
    end
    self:Changed()
    return bonus
end

--- My death to `killer` (an enemy player), now. Counted only in the open world.
function PvP:OnDeath(killer, t)
    killer = cleanName(killer)
    if not killer or not PvP.InWorld() then return false end
    t = t or now()
    local m = self:Mine(PvP.SeasonOf(t))
    m.d = (m.d or 0) + 1
    m.killers[killer] = (m.killers[killer] or 0) + 1
    self:Changed()
    return true
end

-- The killers of a season, most first: { { name, n } }.
local function topKillers(killers, cap)
    local list = {}
    for name, n in pairs(killers or {}) do list[#list + 1] = { name, n } end
    table.sort(list, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    for i = #list, (cap or #list) + 1, -1 do list[i] = nil end
    return list
end
PvP.TopKillers = topKillers

--- My stat line for the season, as it goes on the wire.
function PvP:MyLine(season)
    season = season or PvP.SeasonOf()
    local m = self:Mine(season)
    return { s = season, k = m.k or 0, d = m.d or 0, b = m.b or 0, lk = m.lk, lt = m.lt,
             n = topKillers(m.killers, PvP.NEMESIS_SENT) }
end

local function publish(act, data)
    if GuildOS.SyncService then GuildOS.SyncService:Publish(DOMAIN, act, data) end
end

--- Something of mine changed: the screen now, the guild after SEND_GAP (one line for a burst of kills).
function PvP:Changed()
    self:Refresh()
    GuildOS:Coalesce("pvp.send", self.SEND_GAP, function() publish("stat", PvP:MyLine()) end)
end

----------------------------------------------------------------------
-- What the guild says
----------------------------------------------------------------------
-- A stat line from `by`, checked field by field; nil when it is not one.
local function cleanLine(d, t)
    if type(d) ~= "table" or type(d.s) ~= "string" or not d.s:match("^%d%d%d%d%-%d%d$") then return nil end
    local k, dd, b = int(d.k, 0, 1e6), int(d.d, 0, 1e6), int(d.b, 0, 1e6)
    if not (k and dd and b) then return nil end
    local line = { s = d.s, k = k, d = dd, b = b, at = t, n = {} }
    line.lk = cleanName(d.lk)
    line.lt = int(d.lt, 0, t + PvP.FUTURE)
    if type(d.n) == "table" then
        for i = 1, math.min(#d.n, PvP.NEMESIS_SENT) do
            local e = d.n[i]
            local name = type(e) == "table" and cleanName(e[1])
            local n = type(e) == "table" and int(e[2], 1, 1e6)
            if name and n then line.n[#line.n + 1] = { name, n } end
        end
    end
    return line
end

--- A guildmate's stat line: kept for its season, the newer season winning.
function PvP:ApplyStat(data, by, t)
    if not by or by == self:MyKey() then return false end
    t = t or now()
    local line = cleanLine(data, t)
    if not line then return false end
    local board = store().board
    local had = board[by]
    if had and had.s and had.s > line.s then return false end
    board[by] = line
    return true
end

local function cleanBounty(d, t)
    if type(d) ~= "table" or type(d.id) ~= "string" or #d.id > 32 then return nil end
    local target = cleanName(d.t)
    local pts = int(d.pts, 1, PvP.BOUNTY_MAX)
    local at = int(d.at, 0, t + PvP.FUTURE)
    local til = int(d.til, 0, t + PvP.BOUNTY_DAYS * 86400 + PvP.FUTURE)
    if not (target and pts and at and til) or til <= at then return nil end
    return { id = d.id, t = target, pts = pts, at = at, til = til, by = cleanName(d.by), x = d.x and true or nil }
end

--- An officer's bounty (new or cancelled). Only from an officer by the roster; a cancel only goes one way.
function PvP:ApplyBounty(data, from, t)
    t = t or now()
    if not (from and GuildOS:IsOfficerByName(from)) then return false end
    local b = cleanBounty(data, t)
    if not b then return false end
    local list = store().bounties
    local had = list[b.id]
    if had and (had.x or not b.x) then return false end
    if not had then
        local open = 0
        for _, x in pairs(list) do if not x.x and (x.til or 0) > t then open = open + 1 end end
        if open >= self.BOUNTY_OPEN and not b.x then return false end
    end
    list[b.id] = b
    return true
end

function PvP:OnEnvelope(env, from)
    local by = GuildOS:SenderKey(from)
    local data = env and env.data
    if not by or by == self:MyKey() or type(data) ~= "table" then return end
    local changed = false
    if env.act == "ask" then
        self:OnAsk()
    elseif env.act == "stat" then
        changed = self:ApplyStat(data, by)
    elseif env.act == "bounty" then
        changed = self:ApplyBounty(data, from)
    end
    if changed then self:Refresh() end
end

--- A guildmate logged in and asked: my line, and the open bounties when I am an officer.
function PvP:OnAsk()
    if self.answerPending or now() - (self.answeredAt or 0) < self.ANSWER_EVERY then return end
    self.answerPending = true
    Compat.After(math.random(2, 10), function()
        PvP.answerPending = false
        PvP.answeredAt = now()
        local line = PvP:MyLine()
        if line.k > 0 or line.d > 0 then publish("stat", line) end
        if GuildOS:IsOfficer() then
            for _, b in ipairs(PvP:Bounties()) do publish("bounty", b) end
        end
    end)
end

----------------------------------------------------------------------
-- Bounties (officers)
----------------------------------------------------------------------
--- Post a bounty on an enemy. Returns the bounty, or nil and why.
function PvP:PostBounty(target, pts)
    if not GuildOS:IsOfficer() then return nil, L["Only officers can do that."] end
    target = cleanName(target)
    if not target then return nil, L["Write the enemy's name."] end
    pts = int(pts or 5, 1, self.BOUNTY_MAX)
    if not pts then return nil, string.format(L["A bounty is worth 1 to %d points."], self.BOUNTY_MAX) end
    local t = now()
    if self:BountyOn(target, t) then return nil, string.format(L["%s already has a bounty."], target) end
    local open = #self:Bounties(t)
    if open >= self.BOUNTY_OPEN then return nil, L["Too many open bounties."] end
    local b = { id = string.format("%s-%d-%d", PvP.NameKey(target), t, math.random(1000, 9999)), t = target, pts = pts,
                at = t, til = t + self.BOUNTY_DAYS * 86400, by = Compat.PlayerName() }
    store().bounties[b.id] = b
    publish("bounty", b)
    self:Refresh()
    return b
end

function PvP:CancelBounty(id)
    if not GuildOS:IsOfficer() then return false end
    local b = store().bounties[id]
    if not b or b.x then return false end
    b.x = true
    publish("bounty", b)
    self:Refresh()
    return true
end

--- The open bounties, ending soonest first.
function PvP:Bounties(t)
    t = t or now()
    local list = {}
    for _, b in pairs(store().bounties) do
        if not b.x and (b.til or 0) > t then list[#list + 1] = b end
    end
    table.sort(list, function(a, b) return a.til < b.til end)
    return list
end

----------------------------------------------------------------------
-- The screens' data
----------------------------------------------------------------------
--- The season's leaderboard: every member with a line this season and me, by points then kills.
function PvP:Leaderboard(season)
    season = season or PvP.SeasonOf()
    local rows, me = {}, self:MyKey()
    local mine = self:MyLine(season)
    if mine.k > 0 or mine.d > 0 then
        rows[#rows + 1] = { key = me, me = true, k = mine.k, d = mine.d, b = mine.b, lk = mine.lk, lt = mine.lt }
    end
    for key, line in pairs(store().board) do
        if line.s == season and key ~= me then
            rows[#rows + 1] = { key = key, k = line.k, d = line.d, b = line.b, lk = line.lk, lt = line.lt }
        end
    end
    for _, r in ipairs(rows) do
        r.pts = r.k + r.b
        r.kd = PvP.KD(r.k, r.d)
        r.tier = PvP.TierOf(r.pts)
    end
    table.sort(rows, function(a, b)
        if a.pts ~= b.pts then return a.pts > b.pts end
        if a.k ~= b.k then return a.k > b.k end
        return a.key < b.key
    end)
    for i, r in ipairs(rows) do r.pos = i end
    return rows
end

--- The guild's nemeses this season: enemies by kills on the guild, with how many members they killed.
function PvP:Nemeses(season)
    season = season or PvP.SeasonOf()
    local by = {}
    local function add(name, n, who)
        local nk = PvP.NameKey(name)
        if not nk then return end
        local e = by[nk]
        if not e then e = { name = name, n = 0, who = {} }; by[nk] = e end
        e.n = e.n + n
        e.who[who] = true
    end
    local me = self:MyKey()
    for name, n in pairs(self:Mine(season).killers) do add(name, n, me) end
    for key, line in pairs(store().board) do
        if line.s == season and key ~= me then
            for _, e in ipairs(line.n or {}) do add(e[1], e[2], key) end
        end
    end
    local list = {}
    for _, e in pairs(by) do
        local c = 0
        for _ in pairs(e.who) do c = c + 1 end
        list[#list + 1] = { name = e.name, n = e.n, members = c }
    end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
    return list
end

--- My nemesis this season: { name, n } or nil.
function PvP:MyNemesis(season)
    return topKillers(self:Mine(season).killers, 1)[1]
end

--- Whether deaths and nemeses are counted on this client (the combat log).
function PvP.CountsDeaths()
    return Compat.CanReadCombatLog and Compat.CanReadCombatLog() or false
end

function PvP:Refresh()
    if self.uiRefresh then GuildOS:SafeCall(self.uiRefresh) end
end

--- Old seasons go: mine after 3, guildmates' lines from another season, bounties ended a week ago.
function PvP:Prune(t)
    t = t or now()
    local s = store()
    local season = PvP.SeasonOf(t)
    local keep = {}
    for i = 0, 2 do keep[PvP.SeasonOf(t - i * 31 * 86400)] = true end
    for k in pairs(s.mine) do if not keep[k] then s.mine[k] = nil end end
    for k, line in pairs(s.board) do if line.s ~= season then s.board[k] = nil end end
    for id, b in pairs(s.bounties) do if (b.til or 0) < t - 7 * 86400 then s.bounties[id] = nil end end
end

----------------------------------------------------------------------
-- The game
----------------------------------------------------------------------
local playerGUID
local lastHit   -- { name, t }: the last enemy player who hit me

local HOSTILE = 0x00000040            -- COMBATLOG_OBJECT_REACTION_HOSTILE
local PLAYER_TYPE = 0x00000400        -- COMBATLOG_OBJECT_TYPE_PLAYER

--- One combat log line (TBC Anniversary): an enemy player's hit on me is remembered.
function PvP:OnCombatLog(srcName, srcFlags, destGUID, t)
    if not playerGUID or destGUID ~= playerGUID or type(srcName) ~= "string" or type(srcFlags) ~= "number" then return false end
    if not Compat.HasFlag(srcFlags, PLAYER_TYPE) or not Compat.HasFlag(srcFlags, HOSTILE) then return false end
    lastHit = { name = srcName, t = t or GetTime() }
    return true
end

--- I died: an enemy's hit within KILLER_WINDOW names who killed me.
function PvP:OnPlayerDead(t)
    t = t or GetTime()
    local hit = lastHit
    lastHit = nil
    if not hit or t - hit.t > self.KILLER_WINDOW then return false end
    return self:OnDeath(hit.name)
end

local logFrame = CreateFrame("Frame")
PvP._logFrame = logFrame
-- The combat log only in the open world and only where it may be read.
function PvP:ListenToLog()
    local on = PvP.CountsDeaths() and PvP.InWorld()
    if on == (self._listening or false) then return end
    if on then
        Compat.RegisterEvent(logFrame, "COMBAT_LOG_EVENT_UNFILTERED")
    elseif logFrame.UnregisterEvent then
        logFrame:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    end
    self._listening = on
end
logFrame:SetScript("OnEvent", function()
    local _, _, _, _, srcName, srcFlags, _, destGUID = CombatLogGetCurrentEventInfo()
    PvP:OnCombatLog(srcName, srcFlags, destGUID)
end)

function PvP:OnEvent(event, msg)
    if event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        local victim = PvP.VictimOf(msg)
        if victim then self:OnKill(victim) end
    elseif event == "PLAYER_DEAD" then
        if PvP.CountsDeaths() then self:OnPlayerDead() end
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        playerGUID = UnitGUID and UnitGUID("player") or playerGUID
        self:ListenToLog()
    end
end

function PvP:Initialize()
    store()
    self:Prune()
    if GuildOS.SyncService then
        GuildOS.SyncService:On(DOMAIN, function(env, from) PvP:OnEnvelope(env, from) end)
    end
    local f = CreateFrame("Frame")
    self.frame = f
    Compat.RegisterEvent(f, "CHAT_MSG_COMBAT_HONOR_GAIN", true)
    Compat.RegisterEvent(f, "PLAYER_DEAD", true)
    Compat.RegisterEvent(f, "PLAYER_ENTERING_WORLD", true)
    Compat.RegisterEvent(f, "ZONE_CHANGED_NEW_AREA", true)
    f:SetScript("OnEvent", function(_, event, a) GuildOS:SafeCall(PvP.OnEvent, PvP, event, a) end)
    Compat.After(math.random(10, 25), function() publish("ask", {}) end)
end
