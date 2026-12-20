-- The PvP board (issue #694, specs/pvp-board), run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua
-- and Modules/PvPBoard.lua.
--
-- Honorable kills count only in the open world; the honor line's victim is read from the game's format; a bounty
-- pays each member once and only while open; only an officer posts or cancels one, by the roster; a guildmate speaks
-- only for themselves; deaths need an enemy player's hit in the last seconds (and the combat log); the leaderboard,
-- the nemeses, the tiers and the season.
--
--   luajit -e 'ADDON="."' tools/pvp-board.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

DEFAULT_CHAT_FRAME = { AddMessage = function() end }
UIParent = {}
RAID_CLASS_COLORS = {}
local function widget()
  local w = { scripts = {}, events = {} }
  return setmetatable(w, { __index = function(_, k)
    if k == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
    if k == "RegisterEvent" then return function(self, e) self.events[e] = true end end
    if k == "UnregisterEvent" then return function(self, e) self.events[e] = nil end end
    return function() end
  end })
end
function CreateFrame() return widget() end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetRealmName() return "Realm" end
PLAYER = "Ana"
function UnitName() return PLAYER end
function UnitGUID() return "Player-1-ANA" end
function UnitClass() return "Warrior", "WARRIOR" end
-- 2026-12-20 12:00 UTC
local NOW, CLOCK = 1797768000, 1000
function GetServerTime() return NOW end
function GetTime() return CLOCK end
date, time = os.date, os.time
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
C_Timer = { After = function() end, NewTicker = function() end }
function GetNumGuildMembers() return 0 end
function IsInGuild() return true end
function GetLocale() return "enUS" end
local inside, instType = false, "none"
function IsInInstance() return inside, instType end
COMBATLOG_HONORGAIN = "%s dies, honorable kill Rank: %s (Estimated Honor Points: %d)"

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")

local timers = {}
GuildOS.Compat.After = function(d, fn) timers[#timers + 1] = { at = CLOCK + (d or 0), fn = fn } end
local function runTimers()
  while #timers > 0 do
    table.sort(timers, function(a, b) return a.at < b.at end)
    local t = table.remove(timers, 1)
    if t.at > CLOCK then CLOCK = t.at end
    t.fn()
  end
end
GuildOS.Coalesce = function(_, _, _, fn) timers[#timers + 1] = { at = CLOCK, fn = fn } end
local wire = {}
GuildOS.SyncService = {
  handlers = {},
  On = function(self, d, fn) self.handlers[d] = fn end,
  Publish = function(_, d, act, data) wire[#wire + 1] = { d = d, act = act, data = data } end,
}
local printed = {}
GuildOS.Print = function(_, msg) printed[#printed + 1] = msg end
local officers = { Ana = true, Oto = true }
local amOfficer = true
GuildOS.IsOfficer = function() return amOfficer end
GuildOS.IsOfficerByName = function(_, name) return officers[(name or ""):match("^([^-]+)")] == true end
local canLog = true
GuildOS.Compat.CanReadCombatLog = function() return canLog end

dofile(ADDON .. "/Modules/PvPBoard.lua")
local P = GuildOS.PvPBoard
local ME = P:MyKey()
local function K(n) return GuildOS:GetPlayerKey(n, "Realm") end

local function fresh()
  GuildOS.db = { settings = {}, members = {} }
  wire, printed, timers = {}, {}, {}
  inside, instType = false, "none"
  P.answeredAt, P.answerPending = nil, nil
  P:Initialize()
  timers = {}
end
local function from(sender, act, data)
  GuildOS.SyncService.handlers.pvp({ act = act, data = data }, sender)
end
local function last(act)
  for i = #wire, 1, -1 do if wire[i].act == act then return wire[i] end end
end

-- ── Pure ────────────────────────────────────────────────────────────────
check(P.SeasonOf(NOW) == "2026-12", "the season is the month: " .. P.SeasonOf(NOW))
check(P.SeasonEnd("2026-12") == 1798761600, "December ends at 2027-01-01 00:00 UTC: " .. tostring(P.SeasonEnd("2026-12")))
check(P.DaysLeft("2026-12", NOW) == 12, "12 days left on the 20th at noon: " .. P.DaysLeft("2026-12", NOW))
check(P.TierOf(0) == "Bronze" and P.TierOf(24) == "Bronze" and P.TierOf(25) == "Silver" and P.TierOf(75) == "Gold"
  and P.TierOf(150) == "Champion", "the tiers by points")
do
  local k, gap = P.NextTier(42)
  local k0, g0 = P.NextTier(0)
  check(k == "Gold" and gap == 33 and k0 == "Silver" and g0 == 25 and P.NextTier(150) == nil,
    "the next tier and the points still missing (none past Champion)")
end
check(P.KD(10, 0) == 10 and P.KD(9, 2) == 4.5, "K/D: kills with no death")
check(P.VictimOf("Grimbash dies, honorable kill Rank: Scout (Estimated Honor Points: 12)") == "Grimbash", "the victim of the honor line")
check(P.VictimOf("Zug Zug dies, honorable kill Rank: Grunt (Estimated Honor Points: 5)") == "Zug Zug", "a Forever name with a space")
check(P.VictimOf("You have been awarded 50 honor points.") == nil, "a bonus honor line is no kill")
check(P.NameKey("Grimbash-Faerlina") == "grimbash" and P.NameKey("  Zug Zug") == "zug", "an enemy's key: first word, no realm")

-- ── Kills ───────────────────────────────────────────────────────────────
fresh()
P:OnEvent("CHAT_MSG_COMBAT_HONOR_GAIN", "Grimbash dies, honorable kill Rank: Scout (Estimated Honor Points: 12)")
check(P:Mine().k == 1 and P:Mine().lk == "Grimbash", "a kill in the open world counts")
inside, instType = true, "pvp"
P:OnEvent("CHAT_MSG_COMBAT_HONOR_GAIN", "Thrall dies, honorable kill Rank: Scout (Estimated Honor Points: 12)")
check(P:Mine().k == 1, "a battleground kill does not")
inside, instType = true, "arena"
check(P:OnKill("Thrall") == nil and P:Mine().k == 1, "nor an arena's")
inside, instType = false, "none"
runTimers()
local st = last("stat")
check(st and st.data.k == 1 and st.data.s == "2026-12" and st.data.lk == "Grimbash", "my line goes to the guild")

-- ── Bounties ────────────────────────────────────────────────────────────
local b = P:PostBounty("Gorefang", 10)
check(b and b.pts == 10 and b.til == NOW + 7 * 86400 and last("bounty").data.id == b.id, "an officer posts a bounty")
check(select(2, P:PostBounty("gorefang", 5)) ~= nil, "one bounty per enemy")
check(P:PostBounty("X", 21) == nil and P:PostBounty("", 5) == nil, "1 to 20 points, and a name")
P:OnKill("Gorefang")
check(P:Mine().k == 2 and P:Mine().b == 10, "killing them pays the bonus")
P:OnKill("Gorefang-Faerlina")
check(P:Mine().k == 3 and P:Mine().b == 10, "once per member")
amOfficer = false
check(P:PostBounty("Other", 5) == nil and not P:CancelBounty(b.id), "a member neither posts nor cancels")
amOfficer = true
-- From the guild: only an officer's.
from("Bea", "bounty", { id = "x-1", t = "Rexxar", pts = 5, at = NOW, til = NOW + 86400, by = "Bea" })
check(P:BountyOn("Rexxar") == nil, "a member's bounty is refused")
from("Oto", "bounty", { id = "x-2", t = "Rexxar", pts = 5, at = NOW, til = NOW + 86400, by = "Oto" })
check(P:BountyOn("Rexxar") and P:BountyOn("Rexxar").pts == 5, "an officer's is taken")
from("Oto", "bounty", { id = "x-3", t = "Far", pts = 5, at = NOW, til = NOW + 30 * 86400, by = "Oto" })
check(P:BountyOn("Far") == nil, "one ending past 7 days is refused")
from("Oto", "bounty", { id = "x-2", t = "Rexxar", pts = 5, at = NOW, til = NOW + 86400, by = "Oto", x = true })
check(P:BountyOn("Rexxar") == nil, "and cancelled by an officer")
from("Oto", "bounty", { id = "x-2", t = "Rexxar", pts = 5, at = NOW, til = NOW + 86400, by = "Oto" })
check(P:BountyOn("Rexxar") == nil, "a cancelled bounty never comes back")
NOW = NOW + 8 * 86400
P:OnKill("Gorefang")   -- ended
check(P:Mine().b == 10 and #P:Bounties() == 0, "an ended bounty pays nothing and is not listed")
NOW = NOW - 8 * 86400

-- ── Deaths (the combat log) ─────────────────────────────────────────────
P:OnEvent("PLAYER_ENTERING_WORLD")
check(P._logFrame.events.COMBAT_LOG_EVENT_UNFILTERED, "the log is read in the open world where it may be")
P:OnCombatLog("Gorefang", 0x0548, "Player-1-ANA", CLOCK)   -- hostile player
CLOCK = CLOCK + 5
check(P:OnPlayerDead(CLOCK) and P:Mine().d == 1 and P:Mine().killers.Gorefang == 1, "a death with an enemy's hit counts")
P:OnCombatLog("Gorefang", 0x0548, "Player-1-ANA", CLOCK)
CLOCK = CLOCK + 30
check(not P:OnPlayerDead(CLOCK) and P:Mine().d == 1, "a hit too long ago is not the killer")
check(not P:OnCombatLog("Wolf", 0x0A48, "Player-1-ANA", CLOCK), "an NPC is no killer")
check(not P:OnCombatLog("Bea", 0x0511, "Player-1-ANA", CLOCK), "a friendly player is no killer")
check(not P:OnCombatLog("Gorefang", 0x0548, "Player-1-BEA", CLOCK), "a hit on someone else is not mine")
inside = true
P:OnEvent("ZONE_CHANGED_NEW_AREA")
check(not P._logFrame.events.COMBAT_LOG_EVENT_UNFILTERED, "inside an instance the log is not read")
inside = false
canLog = false
P:OnEvent("ZONE_CHANGED_NEW_AREA")
check(not P._logFrame.events.COMBAT_LOG_EVENT_UNFILTERED and not P.CountsDeaths(), "where the log is closed (Forever) it is never read")
canLog = true

-- ── The guild's lines ───────────────────────────────────────────────────
from("Bea", "stat", { s = "2026-12", k = 40, d = 4, b = 5, lk = "Thrall", lt = NOW - 60, n = { { "Gorefang", 3 }, { "Rexxar", 1 } } })
from("Cid", "stat", { s = "2026-12", k = 3, d = 9, b = 0, n = { { "gorefang", 2 } } })
from("Dan", "stat", { s = "2026-11", k = 99, d = 0, b = 0 })
from("Eve", "stat", { s = "2026-12", k = -5, d = 0, b = 0 })
from("Fay", "stat", { s = "2026-12", k = 1, d = 0, b = 999999999 })
check(GuildOS.db.pvp.board[K("Eve")] == nil and GuildOS.db.pvp.board[K("Fay")] == nil, "a line out of range is refused")
from("Bea", "stat", { s = "2026-11", k = 1, d = 0, b = 0 })
check(GuildOS.db.pvp.board[K("Bea")].k == 40, "an older season never replaces a newer one")
local rows = P:Leaderboard("2026-12")
local order = {}
for _, r in ipairs(rows) do order[#order + 1] = P.NameOf(r.key) .. ":" .. r.pts end
check(table.concat(order, ",") == "Bea:45,Ana:14,Cid:3", "the leaderboard: this season, by points: " .. table.concat(order, ","))
check(rows[2].me and rows[2].pos == 2 and rows[1].tier == "Silver" and rows[1].kd == 10, "my row, the tier and the K/D")
from(PLAYER, "stat", { s = "2026-12", k = 500, d = 0, b = 0 })
check(P:Leaderboard("2026-12")[1].key ~= ME, "a line in my name from the wire is never mine")
local nem = P:Nemeses("2026-12")
check(nem[1].name == "Gorefang" and nem[1].n == 6 and nem[1].members == 3, "the guild's nemesis: kills summed, members counted")
check(P:MyNemesis("2026-12")[1] == "Gorefang", "my nemesis")

-- ── A login's question ──────────────────────────────────────────────────
wire = {}
from("Bea", "ask", {})
runTimers()
check(last("stat") and last("stat").data.k == 4 and last("bounty"), "an ask: my line, and the bounties from an officer")
wire = {}
from("Cid", "ask", {})
runTimers()
check(#wire == 0, "at most one answer every two minutes")

-- ── Old seasons go ──────────────────────────────────────────────────────
NOW = NOW + 40 * 86400
P:Prune()
check(GuildOS.db.pvp.board[K("Bea")] == nil and GuildOS.db.pvp.mine["2026-12"] ~= nil, "guildmates' old lines go; mine stay a while")

-- The screen is wired to the module.
local src = io.open(ADDON .. "/UI/PvPPanel.lua"):read("*a")
check(src:find("P:PostBounty(", 1, true) and src:find("P:Leaderboard(", 1, true) and src:find("P:Nemeses(", 1, true)
  and src:find("P:CancelBounty(", 1, true), "the PvP screen posts, cancels and lists")

print(("pvp-board: %d checks passed"):format(checks))
