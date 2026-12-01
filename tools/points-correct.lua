-- EPGP corrections and the undo of the last manual points entry (issue #511), run against the real
-- Core/Core.lua, Modules/CoreManager.lua and Modules/Points.lua:
--   * an officer takes back EP or GP given or charged by mistake, from the award row and from
--     /gos points correct; EP stops at 0 and GP at the base GP;
--   * outside EPGP nothing changes: a charge is a charge and a correction is refused;
--   * the correction travels as an entry, applies once on another officer's client, and a snapshot
--     follows it;
--   * an addon from before (2.9.13, and one from before EPGP's two sides) applies the same entry the
--     same way: its accounting reads the side and the sign, never the kind;
--   * /gos points undo takes back the officer's last manual entry, only theirs, only manual ones, once.
--
--   luajit -e 'ADDON="."' tools/points-correct.lua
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
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
local player = "Lead"
function UnitFullName() return player, "Er" end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function GetRealmName() return "Realm" end
local NOW = 1791000000
function GetServerTime() return NOW end
function GetTime() return 1 end
time = os.time
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function IsInRaid() return false end
function GetNumGroupMembers() return 0 end
function UnitClass() return "Mage", "MAGE" end
function UnitName() return player end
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
GuildOS.db = { settings = { lootSystem = "epgp" }, members = {}, altLinks = {}, cores = {}, lootHistory = {},
  points = {}, raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
local P = GuildOS.Points
GuildOS.IsOfficer = function() return true end
GuildOS.IsOfficerByName = function() return true end
P:Initialize()
local function K(name) return GuildOS:GetPlayerKey(name) end

-- What the client tells the other officers.
local deltas, snaps = {}, 0
GuildOS.SyncService = { NextRevision = function() return 1 end, ShouldApply = function() return true end,
  SetRevision = function() end,
  Publish = function(_, _, act, data)
    if act == "delta" then for _, e in ipairs(data.entries) do deltas[#deltas + 1] = e end end
    if act == "snapshot" then snaps = snaps + 1 end
  end }
local function lastDelta() return deltas[#deltas] end

local home = GuildOS.db.points
home.mode = "epgp"
local cfg = home.config
cfg.baseGP = 50

-- ── EP taken back ───────────────────────────────────────────────────
P:AwardRow({ name = "Ana", amount = 100, note = "boss" })
check(P:EP(K("Ana")) == 100 and P:GP(K("Ana")) == 50, "an award gives EP")
local before = snaps
local e = P:AwardRow({ name = "Ana", amount = 30, note = "typo", charge = true, take = "ep" })
check(e and e.kind == "correct" and e.acct == "ep" and e.delta == -30, "a charge taking back EP is a correction off the EP")
check(P:EP(K("Ana")) == 70 and P:GP(K("Ana")) == 50, "EP 100 becomes 70, and GP stays")
check(e.reason == "typo (EP taken back)", "and the history says what was taken back: " .. tostring(e.reason))
check(lastDelta() == e, "the correction is told to the other officers as an entry")
check(snaps == before + 1, "and a snapshot follows it, for the clients from before EPGP's two sides")

-- ── GP taken back ───────────────────────────────────────────────────
P:AwardRow({ name = "Ana", amount = 80, note = "wrong item", charge = true })
check(P:GP(K("Ana")) == 130 and P:EP(K("Ana")) == 70, "a plain charge still adds GP")
e = P:AwardRow({ name = "Ana", amount = 60, note = "wrong item", charge = true, take = "gp" })
check(e and e.acct == "gp" and e.delta == 60, "taking back GP is a correction off the GP")
check(P:GP(K("Ana")) == 70 and P:EP(K("Ana")) == 70, "GP 130 becomes 70, and EP stays")

-- ── The floors ──────────────────────────────────────────────────────
e = P:Correct(K("Ana"), "gp", 500, "too much")
check(e and e.delta == 20 and P:GP(K("Ana")) == 50, "GP stops at the base GP: only the 20 spent are taken")
local none, why = P:Correct(K("Ana"), "gp", 5)
check(not none and why == "floor" and P:GP(K("Ana")) == 50, "at the base GP there is nothing more to take")
e = P:Correct(K("Ana"), "ep", 999)
check(e and e.delta == -70 and P:EP(K("Ana")) == 0, "EP stops at 0: only the 70 held are taken")
none, why = P:Correct(K("Ana"), "ep", 1)
check(not none and why == "floor", "at 0 EP there is nothing more to take")
none, why = P:Correct(K("Nobody"), "ep", 10)
check(not none and why == "floor" and home.standings[K("Nobody")] == nil, "a player with no standing gets none made")
none, why = P:Correct(K("Ana"), "pr", 10)
check(not none and why == "acct", "only EP or GP can be taken back")
check(P:Get(K("Ana")) == home.standings[K("Ana")].earned - home.standings[K("Ana")].spent,
  "the balance follows EP and GP, since what was taken was capped first")

-- A named reason taken back takes its points, `times` over.
check(P:SetReason("Flask", "Flask", 5, 0), "an officer adds a reason")
P:AwardRow({ name = "Bo", reason = "flask", times = 4 })
e = P:AwardRow({ name = "Bo", reason = "flask", times = 2, charge = true, take = "ep" })
check(e and e.delta == -10 and P:EP(K("Bo")) == 10 and e.reason == "Flask (EP taken back)", "a named reason taken back twice: 20 EP become 10")

-- ── The slash command ───────────────────────────────────────────────
local said = P:Command("correct ep Bo 4 double flask")
check(P:EP(K("Bo")) == 6 and said and said:find("-4 EP", 1, true), "/gos points correct ep takes EP back: " .. tostring(said))
check(home.log[1].m, "and is a manual entry")
said = P:Command("correct xp Bo 4")
check(said and said:find("Usage", 1, true) and P:EP(K("Bo")) == 6, "a side that is neither EP nor GP is refused with the usage")
said = P:Command("correct gp Bo 4")
check(said and said:find("lowest", 1, true), "nothing to take back is said so")

-- ── Sync: another officer's client, and a resend ────────────────────
local other = { mode = "epgp", config = cfg, standings = {}, log = {}, appliedOps = {}, appliedCount = 0 }
GuildOS.db.points = other
P:OnSync({ act = "delta", data = { entries = deltas } })
check(other.standings[K("Ana")].earned == home.standings[K("Ana")].earned
  and other.standings[K("Ana")].spent == home.standings[K("Ana")].spent
  and other.standings[K("Bo")].earned == home.standings[K("Bo")].earned,
  "replayed on another officer's client, the entries end on the same EP and GP")
local epBo = other.standings[K("Bo")].earned
P:OnSync({ act = "delta", data = { entries = deltas } })
check(other.standings[K("Bo")].earned == epBo, "and a resend applies each correction once")
GuildOS.db.points = home

-- ── An addon from before ────────────────────────────────────────────
-- 2.9.13's ApplyEntry, its accounting verbatim (Modules/Points.lua before #511): the side and the sign,
-- never the kind. And the one from before EPGP's two sides (#319): the sign alone.
local function apply2913(s, e)
  s.current = (s.current or 0) + e.delta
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
local takeEP = P:Correct(K("Bo"), "ep", 2)
local takeGP
P:Charge(K("Bo"), 30, "item")
takeGP = P:Correct(K("Bo"), "gp", 10)
check(takeEP.kind == "correct" and takeEP.acct == "ep" and takeEP.delta < 0, "EP taken back has the shape of a decay's EP line")
check(takeGP.kind == "correct" and takeGP.acct == "gp" and takeGP.delta > 0, "GP taken back has the shape of an undo's")
local old = { earned = 6, spent = 0, current = 6 }
apply2913(old, takeEP)
check(old.earned == 4 and old.spent == 0, "2.9.13 takes the EP off, from the side the entry names")
old = { earned = 4, spent = 30, current = -26 }
apply2913(old, takeGP)
check(old.spent == 20 and old.earned == 4, "and the GP off")
-- The same entry under a kind 2.9.13 has always sent lands the same: the kind is not read.
local a, b = { earned = 9, spent = 9, current = 0 }, { earned = 9, spent = 9, current = 0 }
apply2913(a, takeEP)
apply2913(b, { delta = takeEP.delta, acct = takeEP.acct, kind = "decay" })
check(a.earned == b.earned and a.spent == b.spent and a.current == b.current, "a correction applies as a decay's EP line would")
-- The real ApplyEntry with an unknown kind: nothing is read from it but the history.
local pool = { standings = {}, log = {}, appliedOps = {}, appliedCount = 0, config = cfg }
P:ApplyEntry({ op = "x1", key = K("Cy"), name = "Cy", delta = 10, acct = "ep", kind = "award" }, pool)
P:ApplyEntry({ op = "x2", key = K("Cy"), name = "Cy", delta = -4, acct = "ep", kind = "some-future-kind" }, pool)
check(pool.standings[K("Cy")].earned == 6 and pool.log[1].kind == "some-future-kind", "an unknown kind applies by its side and sign")
-- A client from before #319 reads the sign: EP taken back as GP spent. The snapshot after it sets that
-- right (counted above); here, that it would be wrong without one.
local pre319 = { earned = 6, spent = 0 }
if takeEP.delta < 0 then pre319.spent = pre319.spent - takeEP.delta end
check(pre319.earned == 6 and pre319.spent == 2, "a client from before #319 misreads it, which is why the snapshot follows")

-- ── Outside EPGP ────────────────────────────────────────────────────
home.mode = "dkp"
local dkpBefore = P:Get(K("Bo"))
e = P:AwardRow({ name = "Bo", amount = 5, note = "x", charge = true, take = "ep" })
check(e and e.kind == "spend" and e.acct == nil and P:Get(K("Bo")) == dkpBefore - 5, "in DKP a charge is a charge, whatever the choice says")
none, why = P:Correct(K("Bo"), "ep", 1)
check(not none and why == "mode", "and a correction is refused")
said = P:Command("correct ep Bo 1")
check(said and said:find("EPGP", 1, true), "/gos points correct says it is for EPGP")
P:UndoLastManual()
check(P:Get(K("Bo")) == dkpBefore, "an undo in DKP gives the charge back")
home.mode = "epgp"

-- ── Undo of the last manual entry ───────────────────────────────────
P:AwardRow({ name = "Dee", amount = 40, note = "first" })
P:AwardRow({ name = "Dee", amount = 7, note = "second" })
P:Charge(K("Dee"), 25, "loot")                       -- the loot's own: never a manual entry
check(P:EP(K("Dee")) == 47 and P:GP(K("Dee")) == 75, "Dee holds 47 EP and 25 GP spent")
local u = P:UndoLastManual()
check(u and u.uop and u.acct == "ep" and u.delta == -7 and P:EP(K("Dee")) == 40 and P:GP(K("Dee")) == 75,
  "undo takes back the last manual entry, not the loot charge after it")
check(u.reason == "Undo: second", "and says what it undoes: " .. tostring(u.reason))
u = P:UndoLastManual()
check(u and u.delta == -40 and P:EP(K("Dee")) == 0, "a second undo takes the one before")
-- A GP correction undone gives the GP back.
P:AwardRow({ name = "Dee", amount = 25, charge = true, take = "gp" })
check(P:GP(K("Dee")) == 50, "the loot's GP taken back")
u = P:UndoLastManual()
check(u and u.acct == "gp" and u.delta == -25 and P:GP(K("Dee")) == 75, "and its undo charges it again")
-- Another officer's manual entries are theirs to undo.
player = "Other"
local theirs = P:AwardRow({ name = "Eve", amount = 9 })
player = "Lead"
u = P:UndoLastManual()
check(u and u.key ~= K("Eve"), "an officer's undo skips another officer's entry")
-- The undo travels: another client marks the line it undoes.
local mark = { mode = "epgp", config = cfg, standings = {}, log = {}, appliedOps = {}, appliedCount = 0 }
GuildOS.db.points = mark
P:OnSync({ act = "delta", data = { entries = deltas } })
local undone = 0
for _, row in ipairs(mark.log) do if row.undone then undone = undone + 1 end end
check(undone >= 4, "every line undone here reads undone on another officer's client too: " .. undone)
check(mark.standings[K("Dee")].earned == home.standings[K("Dee")].earned
  and mark.standings[K("Dee")].spent == home.standings[K("Dee")].spent, "and ends on the same EP and GP")
GuildOS.db.points = home
local theirRow
for _, row in ipairs(home.log) do if theirs and row.op == theirs.op then theirRow = row end end
check(theirRow and not theirRow.undone and P:EP(K("Eve")) == 9, "the other officer's entry is left alone")
said = P:Command("undo")
check(said and said:find("Undone", 1, true), "/gos points undo says what it undid: " .. tostring(said))
-- Nothing left of this officer's: said so.
for _ = 1, 20 do if not P:UndoLastManual() then break end end
local nothing, msg = P:UndoLastManual()
check(not nothing and msg == "No manual entry to undo.", "with nothing left to undo, it says so")

print(("points-correct: %d checks passed"):format(checks))
