-- A core's "Invite all" (Raids › Cores, Modules/CoreInvite.lua): the night's raid from a core's members and guests,
-- a step a click, run against the real Utils, Compat, RaidTools and CoreInvite under a stubbed WoW: Forever client
-- ("Chehul Costa", names with surnames), with a stubbed core, group, guild roster, combat and system lines.
--
-- Checked: the invite order (starters by role, guests, reserves), never me, nobody offline, nobody in the group,
-- the first four alone, a party converted once the night outgrows it, everyone else in one click once it is a raid,
-- nobody asked twice in a minute, who declined or is in another group shown and left alone for five minutes, the
-- groups the raid leader set in Raid Tools (else the site's) applied with moves and swaps and again as people join,
-- the join order kept with none, nobody ever removed, combat and rank blocking, and the fall back to one invite a
-- click when the game takes only the first of a click's invites.
--
--   luajit -e 'ADDON="."' tools/core-invite.lua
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

-- ── The client: WoW: Forever ────────────────────────────────────────────
local NOW, CLOCK = 1791000000, 1000
local ME = "Chehul Costa"
function GetServerTime() return NOW end
function time() return NOW end
function GetTime() return CLOCK end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
function hooksecurefunc() end
function debugstack() return "" end
function IsInGuild() return true end
function GetBuildInfo() return "1.60.1", "70790", "", 16001 end
WOW_PROJECT_ID, WOW_PROJECT_MAINLINE, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 99, 1, 5
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function UnitFullName() return "Chehul", "Costa" end
function GetRealmName() return "" end
local TIMERS = {}
C_Timer = { After = function(_, fn) TIMERS[#TIMERS + 1] = fn end,
            NewTicker = function() return { Cancel = function() end } end,
            NewTimer = function() return { Cancel = function() end } end }
local function runTimers()
  local list = TIMERS
  TIMERS = {}
  for _, fn in ipairs(list) do fn() end
end
ERR_INVITE_PLAYER_S = "You have invited %s to join your group."
ERR_DECLINE_GROUP_S = "%s declines your group invitation."
ERR_ALREADY_IN_GROUP_S = "%s is already in a group."
ERR_BAD_PLAYER_NAME_S = "Cannot find player '%s'."

-- The group: { whole name, raid group }; GROUP[1] is me.
local GROUP, RAID = {}, false
local LEADER, ASSIST, COMBAT = true, false, false
function GetNumGroupMembers() return #GROUP end
function IsInRaid() return RAID end
function IsInGroup() return #GROUP > 0 end
local function unitOf(unit)
  local kind, i = tostring(unit):match("^(%a+)(%d+)$")
  i = tonumber(i)
  return (kind == "raid" and RAID and GROUP[i]) or (kind == "party" and not RAID and i and GROUP[i + 1]) or nil
end
function UnitExists(unit) return unitOf(unit) ~= nil end
function UnitName(unit)
  if unit == "player" then return "Chehul" end
  local g = unitOf(unit)
  if g then return g[1] end
end
function UnitClass() return "Warrior", "WARRIOR" end
function GetRaidRosterInfo(i)
  local g = RAID and GROUP[i]
  if g then return g[1], 0, g[2], 60, "Warrior", "WARRIOR" end
end
function UnitIsGroupLeader(unit) if unit == "player" and #GROUP > 0 then return LEADER end return false end
function UnitIsGroupAssistant(unit) if unit == "player" and #GROUP > 0 then return ASSIST end return false end
function InCombatLockdown() return COMBAT end
function UnitIsUnit(a, b) return a == b end

local INVITED, CONVERTED, MOVES, REMOVED = {}, 0, {}, {}
C_PartyInfo = {
  InviteUnit = function(name) INVITED[#INVITED + 1] = name end,
  ConvertToRaid = function() CONVERTED = CONVERTED + 1 end,
  UninviteUnit = function(unit) REMOVED[#REMOVED + 1] = unit end,
}
function SetRaidSubgroup(i, group)
  local n = 0
  for _, g in ipairs(GROUP) do if g[2] == group then n = n + 1 end end
  if n >= 5 then error("group full") end
  MOVES[#MOVES + 1] = "set:" .. GROUP[i][1] .. "->" .. group
  GROUP[i][2] = group
end
function SwapRaidSubgroup(a, b)
  MOVES[#MOVES + 1] = "swap:" .. GROUP[a][1] .. "<>" .. GROUP[b][1]
  GROUP[a][2], GROUP[b][2] = GROUP[b][2], GROUP[a][2]
end

-- The guild: { name, online }.
local GUILD = {}
function GetNumGuildMembers() return #GUILD end
function GetGuildRosterInfo(i)
  local r = GUILD[i]
  if r then return r[1], "Raider", 3, 60, "Warrior", "", "", "", r[2], 0, "WARRIOR" end
end

GuildOS = {
  VERSION = "0.0.0",
  L = setmetatable({}, { __index = function(_, k) return k end }),
  db = { settings = {}, members = {} },
}
function GuildOS:GetSetting(k) return self.db.settings[k] end
function GuildOS:SetSetting(k, v) self.db.settings[k] = v end
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Core/Compat.lua")
local PRINTED = {}
function GuildOS:Print(s) PRINTED[#PRINTED + 1] = s end
GuildOS.SafeCall = function(_, fn, ...) return fn(...) end
dofile(ADDON .. "/Modules/RaidTools.lua")
dofile(ADDON .. "/Modules/CoreInvite.lua")
local CI, RT, Compat = GuildOS.CoreInvite, GuildOS.RaidTools, GuildOS.Compat
check(GuildOS.Client.game == "FOREVER" and GuildOS.Client.has.surnames, "the stub is a WoW: Forever client")
check(type(CI) == "table" and type(CI.Next) == "function" and type(CI.Click) == "function", "CoreInvite exists")
RT.SiteRoster = function() return nil end   -- no site raid unless a check gives one

-- ── The core: me, two tanks, two healers, four dps, a reserve; a guest of the night ──────────────
local function key(name) return GuildOS:KeyOfRosterName(name) end
local MEMBERS, GUESTS = {}, {}
local function member(name, role, bench) MEMBERS[key(name)] = { name = name, class = "WARRIOR", role = role, status = bench and "bench" or nil } end
member(ME, "rdps")
member("Tank Um", "tank"); member("Tank Dois", "tank")
member("Cura Um", "healer"); member("Cura Dois", "healer")
member("Mel Um", "mdps"); member("Mel Dois", "mdps")
member("Rang Um", "rdps"); member("Rang Dois", "rdps")
member("Reserva Tres", "rdps", true)
GUESTS[key("Pug Visita")] = { name = "Pug Visita", class = "MAGE", role = "rdps" }
GuildOS.CoreManager = {
  GetMembers = function(_, core) return core == "Core A" and MEMBERS or {} end,
  GetGuests = function(_, core) return core == "Core A" and GUESTS or {} end,
}
-- Everyone a guildmate but the guest; Mel Dois is offline.
GUILD = { { ME, true }, { "Tank Um", true }, { "Tank Dois", true }, { "Cura Um", true }, { "Cura Dois", true },
          { "Mel Um", true }, { "Mel Dois", false }, { "Rang Um", true }, { "Rang Dois", true }, { "Reserva Tres", true } }

local function join(list) return table.concat(list or {}, ",") end
local function has(list, x) for _, v in ipairs(list) do if v == x then return true end end return false end
local function reset()
  INVITED, CONVERTED, MOVES, REMOVED = {}, 0, {}, {}
  LEADER, ASSIST, COMBAT = true, false, false
  CLOCK = CLOCK + 400
  CI._asked, CI._answer, CI._perClick, CI._session = {}, {}, nil, nil
  RT:RememberGroups(nil)
  TIMERS = {}
end

-- ── 1. The order: starters by role, then guests, then reserves ──────────────────────────────────
local people = CI:People("Core A")
local order = {}
for _, p in ipairs(people) do order[#order + 1] = p.name end
check(join(order) == "Tank Dois,Tank Um,Cura Dois,Cura Um,Mel Dois,Mel Um," .. ME .. ",Rang Dois,Rang Um,Pug Visita,Reserva Tres",
  "starters by role then name, the guest, then the reserve: " .. join(order))
check(#CI:People("No Core") == 0, "a core that is not there has nobody")
local blocked = CI:Next("No Core")
check(blocked.kind == "blocked" and blocked.reason == "This core has nobody to invite.", "an empty core is blocked with a reason")

-- ── 2. Alone: the first four, never me, never the offline one ───────────────────────────────────
reset()
GROUP, RAID = {}, false
local step = CI:Next("Core A")
check(step.kind == "invite" and step.count == 4, "alone: four (" .. step.kind .. " " .. tostring(step.count) .. ")")
check(CI.Label(step) == "Invite all (%d now)" or CI.Label(step):find("4"), "the label says the click's count")
local res = CI:Click("Core A")
check(res.kind == "invite" and res.count == 4, "the click invites four")
check(join(INVITED) == "Tank Dois,Tank Um,Cura Dois,Cura Um", "the tanks and healers first, by the guild roster's whole name: " .. join(INVITED))
check(not has(INVITED, ME) and not has(INVITED, "Mel Dois"), "never me, never the offline member")
check(#step.survey.offline == 1 and step.survey.offline[1].name == "Mel Dois", "the offline member is listed")
check(CONVERTED == 0 and #MOVES == 0 and #REMOVED == 0, "inviting converts, moves and removes nothing")
check(#TIMERS == 1, "a click of several invites looks a few seconds on whether the game took them")

-- A second click inside the minute: nobody asked again, the four hold the seats.
INVITED = {}
step = CI:Next("Core A")
check(step.kind == "wait", "the four are waited on (" .. step.kind .. ")")
CI:Click("Core A")
check(#INVITED == 0, "a waiting click invites nobody")

-- The game answered: Tank Dois was invited, Tank Um declines, Cura Dois is in another group, and Cura Um's name
-- was not found. Those are listed, and not invited on the next clicks.
CI:OnSystem("You have invited Tank Dois to join your group.")
check(CI:OnSystem("Tank Um declines your group invitation.") == "declined", "a refusal is kept")
check(CI:OnSystem("Cura Dois is already in a group.") == "elsewhere", "another group is kept")
check(CI:OnSystem("Cannot find player 'Cura Um'.") == "notfound", "a name the game cannot find is kept")
check(CI:OnSystem("Somebody Else declines your group invitation.") == nil, "a line about somebody outside the night is ignored")
runTimers()   -- every one of the four answered: no fall back
check(CI._perClick == nil, "answers for every invite keep the batch")

-- Tank Dois accepts: a party of two; seven left, more than a party: convert, inviting nobody.
GROUP, RAID = { { ME, 1 }, { "Tank Dois", 1 } }, false
local s = CI:Survey("Core A")
check(#s.declined == 1 and #s.elsewhere == 1 and #s.notfound == 1 and #s.here == 1, "declined, elsewhere, not found and here are listed")
step = CI:Next("Core A")
check(step.kind == "convert", "a party the night outgrows converts (" .. step.kind .. ")")
res = CI:Click("Core A")
check(CONVERTED == 1 and #INVITED == 0, "the convert click converts only")

-- ── 3. A raid: everyone left in one click, and the groups put right ─────────────────────────────
GROUP, RAID = { { ME, 1 }, { "Tank Dois", 1 } }, true
-- The raid leader set the groups on Raid Tools' Groups part: tanks in 1, melee in 2, me and the ranged in 3.
local function p(name) return { key = key(name), name = name } end
RT:RememberGroups({ { p("Tank Dois"), p("Tank Um"), p("Cura Um") }, { p("Mel Um"), p("Mel Dois"), p("Cura Dois") },
                    { p(ME), p("Rang Um"), p("Rang Dois"), p("Pug Visita") } })
local want, from = CI:WantedGroups()
check(from == "tools" and want[key("Rang Um")] == 3, "the groups come from Raid Tools")
step = CI:Next("Core A")
check(step.kind == "invite" and step.count == 5, "in a raid, everyone left at once: Mel Um, Rang x2, the guest, the reserve (" .. tostring(step.count) .. ")")
res = CI:Click("Core A")
check(join(INVITED) == "Mel Um,Rang Dois,Rang Um,Pug Visita,Reserva Tres",
  "the declined, the other group's and the not found are not asked again: " .. join(INVITED))
check(#MOVES == 1 and MOVES[1] == "set:" .. ME .. "->3", "whoever is in already is put in their group in the same click: " .. join(MOVES))
-- They join, in the wrong groups (the game puts each where there is room).
GROUP = { { ME, 3 }, { "Tank Dois", 1 }, { "Mel Um", 1 }, { "Rang Dois", 1 }, { "Rang Um", 1 }, { "Pug Visita", 2 },
          { "Reserva Tres", 2 } }
MOVES = {}
-- As they join the roster event puts them right, out of combat, a second on.
CI:OnRoster()
runTimers()
check(has(MOVES, "set:Mel Um->2") and has(MOVES, "set:Rang Dois->3") and has(MOVES, "set:Rang Um->3")
  and has(MOVES, "set:Pug Visita->3"), "the roster event moves each into their group: " .. join(MOVES))
check(not has(MOVES, "set:Reserva Tres->1") and not has(MOVES, "set:Reserva Tres->2"), "somebody with no group set is not moved")
check(#REMOVED == 0, "nobody is ever removed")
step = CI:Next("Core A")
check(step.kind == "done", "everyone placed, the declined left alone: done (" .. step.kind .. ")")
-- In combat the roster event moves nobody.
GROUP[3][2] = 1
MOVES = {}
COMBAT = true
CI:OnRoster()
runTimers()
check(#MOVES == 0, "in combat nobody is moved")
step = CI:Next("Core A")
check(step.kind == "blocked" and step.reason == "Not during combat.", "and the button is blocked")
COMBAT = false
step = CI:Next("Core A")
check(step.kind == "arrange" and step.count == 1, "out of combat the button arranges the one out of place")
CI:Click("Core A")
check(join(MOVES) == "set:Mel Um->2", "the arrange click moves Mel Um back")

-- Five minutes on, the declined and the others are asked again.
CLOCK = CLOCK + 301
step = CI:Next("Core A")
check(step.kind == "invite" and step.count == 3, "after five minutes the declined, elsewhere and not found are invitable again (" .. tostring(step.count) .. ")")

-- ── 4. A full group: a swap, never a move into it ───────────────────────────────────────────────
reset()
GROUP, RAID = { { ME, 1 }, { "Tank Dois", 1 }, { "Tank Um", 1 }, { "Cura Um", 1 }, { "Mel Um", 1 }, { "Rang Um", 2 } }, true
RT:RememberGroups({ { p("Tank Dois"), p("Tank Um"), p("Cura Um"), p("Rang Um") }, { p("Mel Um") }, { p(ME) } })
MOVES = {}
local moved = CI:Arrange()
check(moved >= 2 and #REMOVED == 0, "the full group is reached by moves and swaps: " .. join(MOVES))
local where = {}
for _, g in ipairs(GROUP) do where[g[1]] = g[2] end
check(where["Rang Um"] == 1 and where["Mel Um"] == 2 and where[ME] == 3, "everyone lands where the raid leader set them")

-- ── 5. No groups set anywhere: the join order stays ──────────────────────────────────────────────
reset()
GROUP, RAID = { { ME, 1 }, { "Tank Dois", 2 }, { "Tank Um", 1 } }, true
check(CI:WantedGroups() == nil, "nothing set: no groups")
MOVES = {}
check(CI:Arrange() == 0 and #MOVES == 0, "and nobody is moved")

-- The site's planned groups when Raid Tools has none.
RT.SiteRoster = function()
  return { members = { { name = "Tank Um", group = 2 }, { name = "Tank Dois", group = 2 } }, signups = {} }
end
want, from = CI:WantedGroups()
check(from == "site" and want[key("Tank Um")] == 2, "the site's planned groups are the fallback")
CI:Arrange()
check(has(MOVES, "set:Tank Um->2") and #MOVES == 1, "and they are applied: " .. join(MOVES))
RT.SiteRoster = function() return nil end

-- ── 6. Rank: a raid member who neither leads nor assists cannot invite ───────────────────────────
reset()
GROUP, RAID = { { ME, 1 }, { "Tank Dois", 1 } }, true
LEADER, ASSIST = false, false
step = CI:Next("Core A")
check(step.kind == "blocked" and step.reason == "Only the group's leader or an assistant can invite.", "not leader nor assistant: blocked")
CI:Click("Core A")
check(#INVITED == 0 and #MOVES == 0, "a blocked click does nothing")
ASSIST = true
check(CI:Next("Core A").kind == "invite", "an assistant invites")

-- ── 7. The game takes only the first invite of a click: one a click from then on ────────────────
reset()
GROUP, RAID = {}, false
CI:Click("Core A")
check(#INVITED == 4, "four sent")
CI:OnSystem("You have invited Tank Dois to join your group.")   -- the only one the game answered
runTimers()
check(CI._perClick == 1, "the fall back to one invite a click")
check(PRINTED[#PRINTED]:find("one invite a click", 1, true), "and it says so")
INVITED = {}
step = CI:Next("Core A")
check(step.kind == "invite" and step.count == 1, "the next click invites one (" .. tostring(step.count) .. ")")
CI:Click("Core A")
check(join(INVITED) == "Tank Um", "the one the game dropped is asked again first: " .. join(INVITED))

-- ── 8. A raid's room: never past forty ───────────────────────────────────────────────────────────
check(CI._Room({ inRaid = true, n = 38, waiting = { 1 } }) == 1, "a raid of 38 with one waiting has room for one")
check(CI._Room({ inRaid = false, n = 0, waiting = {} }) == 4, "alone: four")
check(CI._Room({ inRaid = false, n = 3, waiting = { 1 } }) == 1, "a party of three with one waiting: one")

print(string.format("core-invite: %d checks passed", checks))
