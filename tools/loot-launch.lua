-- The loot master's launch blockers 2, 4, 5 and 6, run against the real Core/Core.lua, Core/Compat.lua,
-- Core/Utils.lua, Modules/CoreManager.lua, Modules/Points.lua, Modules/LootRule.lua, Modules/LootMaster.lua and
-- Modules/LootTracker.lua on WoW: Forever, with the master looter's client and two officers' clients in one
-- state (each officer with its own loot history and points), and a client from before:
--   * 2: every officer records an award at the master looter's own second (AWARDAT, before its AWARD), in
--     whichever order the two arrive; an AWARD from a master looter from before keeps the receiver's clock,
--     and an AWARD as a client from before reads it is unchanged;
--   * 4: an item still on the corpse after 5 s is waited for, and recorded when its slot clears, until the
--     loot window closes;
--   * 5: a master looter who is no officer is warned at the announce; it charges nothing itself and tells
--     the raid WONPAY, again until an officer confirms it; each officer charges it under one op named after
--     the award (heard announced or not), so the winner pays once; its AWARD is recorded; its undo has the
--     officers give the charge back (UNPAY), once;
--   * 6: the award's raid lines said from the game's event go by SafeSendChatAuto (Forever drops them
--     otherwise); from a click they are said in the raid as before.
--
--   luajit -e 'ADDON="."' tools/loot-launch.lua
--
--   * WoW: Forever's surnames (guildos#517): a winner who shares a first name with another raider is given,
--     recorded, timed and charged under the whole "First Surname", on the master looter's and the officers'
--     clients; who is in the raid is read by the whole name, and by a first name only one raider has.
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
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
strlower = string.lower
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
local me = "Ml"
function UnitFullName() return me, "Er" end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function GetInstanceInfo() return "Karazhan", "raid", 3, "", 10, 0, false, 532 end
function GetRealmName() return "Realm" end
local NOW = 1791000000
function GetServerTime() return NOW end
function GetTime() return NOW end
time = os.time
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function IsInRaid() return true end
local said = {}
function SendChatMessage(msg, chan) said[#said + 1] = chan .. ":" .. msg end
function GetLootMethod() return "master", 0 end
function GetNumGroupMembers() return 0 end
function UnitClass() return "Mage", "MAGE" end
function UnitName() return me end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end,
  NewTimer = function() return { Cancel = function() end } end }
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}
local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/CoreManager.lua")
dofile(ADDON .. "/Modules/Points.lua")
dofile(ADDON .. "/Modules/LootRule.lua")
dofile(ADDON .. "/Modules/LootMaster.lua")
dofile(ADDON .. "/Modules/LootHandover.lua")
dofile(ADDON .. "/Modules/LootTracker.lua")
GuildOS.db = { settings = { lootSystem = "dkp" }, members = {}, altLinks = {}, cores = {}, lootHistory = {},
  lootMaster = { awardHistory = {} }, points = { config = { bossAward = 10, itemCost = 20 } },
  raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
local LM, P = GuildOS.LootMaster, GuildOS.Points
P:Initialize()
check(GuildOS.Compat.NeedsClick(), "this is WoW: Forever, where a line from an event needs a click")

local officers = { Ml = false, Oda = true, Ola = true }
GuildOS.IsOfficer = function() return officers[me] end
GuildOS.IsOfficerByName = function(_, name) return officers[(name or ""):match("^([^-]+)")] or false end
local printed = {}
GuildOS.Print = function(_, m) printed[#printed + 1] = m end
local function printedHas(text)
  for _, m in ipairs(printed) do if m:find(text, 1, true) then return true end end
  return false
end
local sent = {}
LM.SafeSendAddon = function(_, _, payload) sent[#sent + 1] = payload end
LM.StopListeningForRolls = function() end
LM.StopRollTimer = function() end
LM.QueueForTrade = function() end
LM.IsFromMasterLooter = function(_, sender) return sender == "Ml-Realm" end
LM.IsMasterLooter = function() return me == "Ml" end
local realRollerName = LM.RaidRollerName
LM.RaidRollerName = function(_, n) return n end

-- Each client its own saved loot history and points; the master looter's state is the module's.
local clients = {}
local function client(name)
  clients[name] = { lootHistory = {}, points = { config = { bossAward = 10, itemCost = 20, startingPoints = 0 }, standings = {}, log = {},
    appliedOps = {}, appliedCount = 0, mode = "dkp" }, heard = nil, heardAward = nil, awardAt = nil }
end
client("Ml"); client("Oda"); client("Ola")
local function as(name, fn)
  local was = me
  local c = clients[name]
  me = name
  GuildOS.db.lootHistory, GuildOS.db.points = c.lootHistory, c.points
  LM.heard, LM.heardAward, LM.awardAt = c.heard, c.heardAward, c.awardAt
  local r = fn()
  c.heard, c.heardAward, c.awardAt = LM.heard, LM.heardAward, LM.awardAt
  me = was
  local w = clients[was]
  GuildOS.db.lootHistory, GuildOS.db.points = w.lootHistory, w.points
  LM.heard, LM.heardAward, LM.awardAt = w.heard, w.heardAward, w.awardAt
  return r
end
local function hear(name, payload, sender)
  as(name, function() LM:OnAddonMessage(LM.PREFIX, payload, "RAID", sender or "Ml-Realm") end)
end

local LINK = "|cffa335ee|Hitem:28770::::::::70:::::|h[Nathrezim Mindblade]|h|r"
local function announce(sid)
  LM.activeLoot = { link = LINK, itemId = 28770, sid = sid, rule = GuildOS.LootRule:Active(), system = "dkp" }
  LM.rolls = { [GuildOS:GetPlayerKey("Ana")] = { name = "Ana", rollType = "MS", roll = 90 } }
  -- Each officer heard the master looter announce it, with its buttons (OnAddonMessage's ROLL).
  for _, o in ipairs({ "Oda", "Ola" }) do clients[o].heard = { sender = "Ml-Realm", sid = sid, link = LINK } end
end

-- ── 5. A master looter who is no officer ─────────────────────────────
as("Ml", function()
  printed = {}
  LM:WarnNotOfficer(GuildOS.LootRule:Active(), "dkp")
  check(printedHas("You are not an officer"), "the master looter who is no officer is warned at the announce")
  printed = {}
  LM:WarnNotOfficer(GuildOS.LootRule:Active(), "dkp")
  check(#printed == 0, "once a session")
end)
as("Oda", function()
  LM.warnedNotOfficer = nil
  printed = {}
  LM:WarnNotOfficer(GuildOS.LootRule:Active(), "dkp")
  check(#printed == 0, "an officer is never warned")
end)

sent, said = {}, {}
announce("1A2")
local anaKey = GuildOS:GetPlayerKey("Ana")
local awardedAt = NOW
as("Ml", function() LM:RecordAward("Ana", false, false, true) end)
check(as("Ml", function() return P:Get(anaKey) end) == 0, "the master looter who is no officer charges nothing itself")
local at, award, pay
for i, m in ipairs(sent) do
  if m:match("^AWARDAT|") then at = at or i end
  if m:match("^AWARD|") then award = award or i end
  if m:match("^WONPAY|") then pay = m end
end
check(at and award and at < award, "AWARDAT goes before its AWARD")
local awardMsg = sent[award]
check(sent[at] == ("AWARDAT|Ana|28770|" .. awardedAt), "with the master looter's second: " .. tostring(sent[at]))
check(clients.Ml.lootHistory[1].timestamp == awardedAt, "the master looter's own row is at that second")
check(pay == ("WONPAY|1A2|28770|Ana|20|" .. awardedAt), "and it tells the raid what the item costs: " .. tostring(pay))
check(not pay:match("^WON|"), "under its own command: an officer from before, which reads WON only, never misreads it")

-- ── 2. Every officer's row is at the master looter's second ──────────
NOW = NOW + 2   -- the officers hear it two seconds on
hear("Oda", sent[at]); hear("Oda", sent[award])
check(#clients.Oda.lootHistory == 1 and clients.Oda.lootHistory[1].timestamp == awardedAt,
  "an officer records the AWARD of a master looter who is no officer, at the master looter's second")
-- The other officer gets the AWARD first: its row is set right when the AWARDAT comes.
hear("Ola", sent[award]); hear("Ola", sent[at])
check(#clients.Ola.lootHistory == 1 and clients.Ola.lootHistory[1].timestamp == awardedAt,
  "in the other order too: one second for the site's one row")

-- ── 5. Both officers charge the WONPAY, the winner pays once ─────────
local deltas = {}
GuildOS.SyncService = { Publish = function(_, _, act, data) if act == "delta" then deltas[#deltas + 1] = data end end,
  NextRevision = function() return 1 end }
hear("Oda", pay); hear("Ola", pay)
check(as("Oda", function() return P:Get(anaKey) end) == -20 and as("Ola", function() return P:Get(anaKey) end) == -20,
  "each officer charges the item's price")
check(#deltas == 2 and deltas[1].entries[1].op == deltas[2].entries[1].op, "under the same op, named after the award")
check(P.OpTime(deltas[1].entries[1].op) == awardedAt, "whose second is the award's (a snapshot can tell what it holds)")
as("Oda", function() P:OnSync({ act = "delta", data = deltas[2] }) end)
as("Ola", function() P:OnSync({ act = "delta", data = deltas[1] }) end)
check(as("Oda", function() return P:Get(anaKey) end) == -20 and as("Ola", function() return P:Get(anaKey) end) == -20,
  "each officer's entry reaching the other charges nothing more")
hear("Oda", pay)
check(as("Oda", function() return P:Get(anaKey) end) == -20, "the same WONPAY again charges nothing")
hear("Ola", "WONPAY|1A4|28770|Ana|20|" .. awardedAt, "Pug-Realm")
check(as("Ola", function() return P:Get(anaKey) end) == -20, "nor one from anybody but the master looter")
local function sentHas(m) for _, x in ipairs(sent) do if x == m then return true end end return false end
check(sentHas("PAYACK|" .. pay), "each officer confirms the WONPAY to the master looter")
-- Keyed by the award, not by the announce heard (re-review of #518): an award given after the next item was
-- announced, or never announced, is still charged, once.
clients.Ola.heard = { sender = "Ml-Realm", sid = "FFF", link = LINK }
hear("Ola", "WONPAY|1A3|28770|Ana|20|" .. awardedAt)
check(as("Ola", function() return P:Get(anaKey) end) == -40, "a WONPAY for an award this officer never heard announced is charged")
hear("Ola", "WONPAY|1A3|28770|Ana|20|" .. awardedAt)
check(as("Ola", function() return P:Get(anaKey) end) == -40, "once")

-- ── 5. A WONPAY nobody confirms is sent again; once confirmed, no more ──
local timers = {}
local keptAfter = GuildOS.Compat.After
GuildOS.Compat.After = function(_, fn) timers[#timers + 1] = fn end
local function runTimers() local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end
local function count(m) local n = 0; for _, x in ipairs(sent) do if x == m then n = n + 1 end end return n end
as("Ml", function()
  sent, printed = {}, {}
  LM:SendPay("WONPAY", "9A|28770|Bo|20|" .. NOW, "nobody confirmed Bo")
  for _ = 1, 10 do runTimers() end
  check(count("WONPAY|9A|28770|Bo|20|" .. NOW) == 6 and printedHas("nobody confirmed Bo") and LM.pendingPays["WONPAY|9A|28770|Bo|20|" .. NOW] == nil,
    "sent again until it was sent six times, then the master looter is told nobody confirmed it")
  sent = {}
  LM:SendPay("WONPAY", "9B|28770|Bo|20|" .. NOW, "nobody confirmed Bo again")
  LM:OnAddonMessage(LM.PREFIX, "PAYACK|WONPAY|9B|28770|Bo|20|" .. NOW, "RAID", "Pug-Realm")
  runTimers()
  check(count("WONPAY|9B|28770|Bo|20|" .. NOW) == 2, "a confirmation from somebody who is no officer stops nothing")
  LM:OnAddonMessage(LM.PREFIX, "PAYACK|WONPAY|9B|28770|Bo|20|" .. NOW, "RAID", "Oda-Realm")
  for _ = 1, 10 do runTimers() end
  check(count("WONPAY|9B|28770|Bo|20|" .. NOW) == 2 and LM.pendingPays["WONPAY|9B|28770|Bo|20|" .. NOW] == nil,
    "an officer's confirmation stops it")
end)

-- ── 5. Undo: the officers give back what the WONPAY charged, once ────
deltas = {}
sent = {}
local undone = as("Ml", function() return LM:UndoLastAward() end)
GuildOS.Compat.After = keptAfter
local unpay
for _, m in ipairs(sent) do if m:match("^UNPAY|") then unpay = m end end
check(undone and undone.pay and unpay == ("UNPAY|1A2|28770|Ana|20|" .. awardedAt),
  "the master looter who is no officer undoes its award: it asks the officers to give back what they charged")
hear("Oda", unpay); hear("Ola", unpay)
check(as("Oda", function() return P:Get(anaKey) end) == 0 and as("Ola", function() return P:Get(anaKey) end) == -20,
  "each officer gives back that award's charge, never another's")
check(#deltas == 2 and deltas[1].entries[1].op == deltas[2].entries[1].op, "under one op between them")
as("Oda", function() P:OnSync({ act = "delta", data = deltas[2] }) end)
hear("Oda", unpay)
check(as("Oda", function() return P:Get(anaKey) end) == 0, "and only once")
sent = {}
hear("Oda", "UNPAY|1A3|28770|Ana|20|" .. awardedAt)
check(as("Oda", function() return P:Get(anaKey) end) == 0, "an officer who missed the WONPAY gives nothing back for it")
check(#sent == 0, "and stays silent, so the master looter keeps asking until one that charged it answers")
hear("Ola", unpay)
check(sentHas("PAYACK|" .. unpay) and as("Ola", function() return P:Get(anaKey) end) == -20,
  "one that charged it, asked again, confirms again, giving nothing more")
GuildOS.SyncService = nil

-- ── 2. A master looter from before: no AWARDAT ───────────────────────
clients.Oda.lootHistory = {}
NOW = NOW + 30
hear("Oda", "AWARD|Bo|28770|4|Karazhan|" .. LINK)
check(clients.Oda.lootHistory[1].timestamp == NOW, "an AWARD with no AWARDAT is at the receiver's second, as before")
NOW = NOW + 30
hear("Oda", "AWARDAT|Cy|28770|" .. (NOW - 600))
NOW = NOW + 30
hear("Oda", "AWARD|Cy|28770|4|Karazhan|" .. LINK)
check(clients.Oda.lootHistory[1].timestamp == NOW, "an AWARDAT too old for the AWARD is not its second")
hear("Oda", "AWARDAT|Dee|28770|" .. NOW)
hear("Oda", "AWARD|Eve|28770|4|Karazhan|" .. LINK)
check(clients.Oda.lootHistory[1].timestamp == NOW and clients.Oda.lootHistory[1].player == "Eve",
  "nor is one for another winner")
-- A client from before reads the AWARD as it always did: its own pattern, the link whole.
local who, q, raid, link = awardMsg:match("^AWARD|([^|]+)|%d+|(%d+)|([^|]*)|(.+)$")
check(who == "Ana" and q and raid == "" and link == LINK, "a client from before reads the AWARD whole: " .. tostring(link))

-- ── 4. A late delivery is waited for until the loot window closes ────
officers.Ml = true
local afters = {}
local realAfter = GuildOS.Compat.After
GuildOS.Compat.After = function(_, fn) afters[#afters + 1] = fn end
local corpse = { LINK }
function GetLootSlotLink(slot) return corpse[slot] end
function GetNumLootItems() return #corpse end
function GetMasterLootCandidate(_, i) if i == 1 then return "Ana" end end
function GiveMasterLoot() end
as("Ml", function()
  GuildOS.db.lootHistory = {}
  clients.Ml.lootHistory = GuildOS.db.lootHistory
  announce("2B1")
  LM.activeLoot.slot, LM.lootWindowOpen = 1, true
  said, printed = {}, {}
  LM:AwardLoot("Ana")
  check(LM.pendingGive and #GuildOS.db.lootHistory == 0, "given, waiting for the slot to clear")
  for _, fn in ipairs(afters) do fn() end
  check(LM.pendingGive and LM.pendingGive.late and printedHas("has not left the corpse yet"),
    "after 5 s the master looter is told, and the wait goes on")
  NOW = NOW + 20
  corpse = {}
  LM:OnLootSlotCleared(1)
  check(#GuildOS.db.lootHistory == 1 and GuildOS.db.lootHistory[1].player == "Ana" and LM.pendingGive == nil,
    "the late delivery is recorded when its slot clears")
  -- ── 6. Said from the event: printed on Forever, never dropped ──────
  check(#said == 0 and printedHas("[Loot] " .. LINK .. " delivered to Ana") and printedHas("[DKP] Ana charged 20 points"),
    "the delivery and the charge said from the game's event are printed for the master looter on Forever")
  -- Never left, window closed: nothing recorded.
  corpse = { LINK }
  announce("2B2")
  LM.activeLoot.slot, LM.lootWindowOpen = 1, true
  afters = {}
  LM:AwardLoot("Ana")
  for _, fn in ipairs(afters) do fn() end
  LM:OnLootClosed()
  check(LM.pendingGive == nil and #GuildOS.db.lootHistory == 1, "an item that never left before the window closed is not recorded")
  -- From a click (the trade path) the lines are said in the raid, as before.
  said = {}
  announce("2B3")
  LM.lootWindowOpen = false
  LM:AwardLoot("Ana")
  check(said[1] and said[1]:find("[Loot] " .. LINK .. " delivered to Ana", 1, true) and said[2] and said[2]:find("[DKP] Ana charged 20", 1, true),
    "from a click they go to the raid: " .. tostring(said[1]))
end)
GuildOS.Compat.After = realAfter

-- ── WoW: Forever: a winner with a surname ────────────────────────────
-- The raid units answer the surname apart, as UnitName("player") does there; two raiders share "Ana".
check(GuildOS.Client.has.surnames, "this client's names carry a surname")
local units = { raid1 = { "Ana", "Lima", "MAGE" }, raid2 = { "Ana", "Costa", "PRIEST" }, raid3 = { "Bo", "Reis", "ROGUE" } }
function UnitName(unit) local u = units[unit]; if u then return u[1], u[2] end return me end
function UnitClass(unit) local u = units[unit]; if u then return u[3], u[3] end return "Mage", "MAGE" end
function GetNumGroupMembers() return 3 end
LM.RaidRollerName = realRollerName
LM.IsFromMasterLooter = function(_, sender) return sender == "Ml-Realm" or sender == "Ml" end
local here = GuildOS:GroupNameMap("raid", 3)
check(here["ana lima"] == "MAGE" and here["ana costa"] == "PRIEST" and here["bo reis"] == "ROGUE",
  "who is in the raid, by the whole name")
check(here["bo"] == "ROGUE" and here["ana"] == nil, "and by a first name only one raider has, never one two share")
-- Third review of #518: a first name another guildmate of the roster has too is nobody's, and a match records
-- the raider's whole name, never the first name the list kept.
local realPrios = LM.PrioListFor
LM.PrioListFor = function() return { { name = "Bo", order = 1 }, { name = "Ana", order = 2 } } end
local prios = LM:ResolvePrioList(28770)
check(prios and #prios == 1 and prios[1].name == "Bo Reis", "a prio list kept by first name finds Bo, recorded as Bo Reis: "
  .. tostring(prios and prios[1] and prios[1].name))
GuildOS.db.members[GuildOS:GetPlayerKey("Bo Silva")] = { name = "Bo Silva", class = "WARRIOR" }
local _, wholes2 = GuildOS:GroupNameMap("raid", 3)
here = GuildOS:GroupNameMap("raid", 3)
check(here["bo"] == nil and wholes2["bo"] == nil and here["bo reis"] == "ROGUE",
  "with Bo Silva in the guild's roster, \"Bo\" alone is nobody's, Bo Reis still is by his whole name")
check(LM:ResolvePrioList(28770) == nil, "and the prio list's \"Bo\" finds nobody")
as("Ml", function()
  LM.activeLoot = { link = LINK, itemId = 28770, sid = "3B0", rule = GuildOS.LootRule:Active(), system = "dkp" }
  LM.rolls = {}
  local row, why = LM:EnterAnswer("Bo", "MS")
  check(row == nil and why == "raid", "an answer typed for \"Bo\" is refused while another guildmate is a Bo")
  GuildOS.db.members[GuildOS:GetPlayerKey("Bo Silva")] = nil
  row = LM:EnterAnswer("Bo", "MS")
  check(row and row.name == "Bo Reis", "with no other Bo, it is Bo Reis's, under his whole name: " .. tostring(row and row.name))
  LM.activeLoot, LM.rolls = nil, {}
end)
LM.PrioListFor = realPrios
check(LM:RaidRollerName("Ana-Lima") == "Ana Lima" and LM:RaidRollerName("Ana-Costa") == "Ana Costa",
  "a roll line's sender is its raider's whole name")
check(LM:RaidRollerName("Ana") == nil, "a first name two raiders share is neither's")
local limaKey = GuildOS:GetPlayerKey("Ana Lima")
check(limaKey ~= GuildOS:GetPlayerKey("Ana Costa"), "the two raiders are two keys")
corpse = { LINK }
function GetMasterLootCandidate(_, i) return ({ "Ana-Costa", "Ana-Lima", "Bo-Reis" })[i] end
local gaveTo
function GiveMasterLoot(_, i) gaveTo = i; corpse = {} end
officers.Ml = false
sent, said = {}, {}
as("Ml", function()
  GuildOS.db.lootHistory = {}
  clients.Ml.lootHistory = GuildOS.db.lootHistory
  LM.activeLoot = { link = LINK, itemId = 28770, sid = "3C1", rule = GuildOS.LootRule:Active(), system = "dkp", slot = 1 }
  LM.rolls = { [limaKey] = { name = "Ana Lima", rollType = "MS", roll = 77 } }
  LM.lootWindowOpen = true
  LM:AwardLoot("Ana Lima")
end)
check(gaveTo == 2, "the item goes to the candidate who is Ana Lima, not the first Ana")
check(clients.Ml.lootHistory[1] and clients.Ml.lootHistory[1].player == "Ana Lima" and clients.Ml.lootHistory[1].playerKey == limaKey,
  "the master looter records it under her whole name")
local wpay, wat, waward
for _, m in ipairs(sent) do
  if m:match("^WONPAY|") then wpay = m elseif m:match("^AWARDAT|") then wat = m elseif m:match("^AWARD|") then waward = m end
end
check(wat == ("AWARDAT|Ana Lima|28770|" .. NOW) and wpay == ("WONPAY|3C1|28770|Ana Lima|20|" .. NOW),
  "the award's second and price name her whole: " .. tostring(wpay))
for _, o in ipairs({ "Oda", "Ola" }) do
  clients[o].heard = { sender = "Ml", sid = "3C1", link = LINK }
  clients[o].lootHistory = {}
  hear(o, wat, "Ml"); hear(o, waward, "Ml"); hear(o, wpay, "Ml")
end
for _, o in ipairs({ "Oda", "Ola" }) do
  local row = clients[o].lootHistory[1]
  check(row and row.player == "Ana Lima" and row.playerKey == limaKey and row.timestamp == NOW,
    o .. " records her whole name at the master looter's second")
  check(as(o, function() return P:Get(limaKey) end) == -20 and as(o, function() return P:Get(GuildOS:GetPlayerKey("Ana Costa")) end) == 0,
    o .. " charges Ana Lima, never Ana Costa")
end

print(("loot-launch: %d checks passed"):format(checks))
