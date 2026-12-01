-- The undo of the last manual points entry (issue #511), run against the real Core/Core.lua,
-- Modules/CoreManager.lua and Modules/Points.lua, on several officers' clients at once:
--   * it takes back only this officer's own manual entries, since the pool's last decay, after a popup
--     that names the entry and its amount, and that entry alone (a second click asks about the next);
--   * it is refused once a decay is logged after the entry: the repro of the review, an undo after a
--     50% decay with another officer's award arriving in either order, which ended on EP 40 on one
--     client and 0 on another;
--   * what it takes is capped to what is still there, and the clients end on the same EP and GP in
--     whatever order the entries reach them;
--   * it gives back the room a named reason took in its weekly cap;
--   * a `uop` from anyone but the entry's author marks nothing undone and gives no room back.
--
--   luajit -e 'ADDON="."' tools/points-undo.lua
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
local cfg = GuildOS.db.points.config
cfg.baseGP = 50

-- What each client tells the others, and the popups it shows.
local sent
GuildOS.SyncService = { NextRevision = function() return 1 end, ShouldApply = function() return true end,
  SetRevision = function() end,
  Publish = function(_, _, act, data)
    if act == "delta" and sent then for _, e in ipairs(data.entries) do sent[#sent + 1] = e end end
  end }
local dialog
GuildOS.Dialogs = {}
GuildOS.ShowDialog = function(_, which, text, _, data) dialog = { which = which, text = text, data = data } end
local function accept()
  local d, popped = GuildOS.Dialogs[dialog.which], dialog
  dialog = nil
  return d.OnAccept({}, popped.data)
end
local printed = {}
GuildOS.Print = function(_, m) printed[#printed + 1] = m end

-- An officer's client: its own pool. `as` runs `fn` on it as `who`, and returns what it told the others.
local function client() return { mode = "epgp", config = cfg, standings = {}, log = {}, appliedOps = {}, appliedCount = 0 } end
local function as(pool, who, fn)
  GuildOS.db.points, player, sent = pool, who, {}
  local a, b = fn()
  local out = sent
  sent = nil
  return out, a, b
end
local function deliver(pool, entries)
  GuildOS.db.points = pool
  P:OnSync({ act = "delta", data = { entries = entries } })
end
local function ep(pool, name) local s = pool.standings[K(name)]; return s and s.earned or 0 end
local function gp(pool, name) local s = pool.standings[K(name)]; return s and s.spent or 0 end

-- ── The review's repro: an undo after a 50% decay, with an award arriving in either order ──
do
  local lead, other, third = client(), client(), client()
  local mistake = as(lead, "Lead", function() return P:AwardRow({ name = "Ana", amount = 80, note = "mistake" }) end)
  deliver(other, mistake); deliver(third, mistake)
  local decay = as(lead, "Lead", function() return P:ApplyDecay(50) end)
  deliver(other, decay); deliver(third, decay)
  check(ep(lead, "Ana") == 40 and ep(other, "Ana") == 40, "80 EP by mistake, then a 50% decay: 40 everywhere")
  -- Another officer awards 40, which reaches Lead after the undo and the third client before it.
  local award = as(other, "Other", function() return P:AwardRow({ name = "Ana", amount = 40, note = "boss" }) end)
  deliver(third, award)
  local undo, e, why = as(lead, "Lead", function() return P:UndoLastManual() end)
  check(e == nil and #undo == 0, "the undo is refused: a decay is logged after the entry")
  check(why == "No manual entry of yours to undo since the last decay.", "and says why: " .. tostring(why))
  deliver(lead, award)
  check(ep(lead, "Ana") == 80 and ep(third, "Ana") == 80 and ep(other, "Ana") == 80,
    "every client ends on the same EP, whatever order the award came in (before: 40 on one, 0 on another)")
  -- A popup already open when the decay lands: its answer is refused too.
  local lead2 = client()
  as(lead2, "Lead", function() return P:AwardRow({ name = "Bo", amount = 20, note = "x" }) end)
  as(lead2, "Lead", function() return P:AskUndoLastManual() end)
  check(dialog and dialog.data and dialog.data.op, "the undo asks first, about one entry")
  as(lead2, "Lead", function() return P:ApplyDecay(50) end)
  GuildOS.db.points, player = lead2, "Lead"
  accept()
  check(ep(lead2, "Bo") == 10 and printed[#printed] == "A decay was applied after that entry: it can no longer be undone.",
    "a yes given after a decay came in undoes nothing, and says why: " .. tostring(printed[#printed]))
end

-- ── Without a decay, the clients agree in either order ──────────────
do
  local lead, other = client(), client()
  local mistake = as(lead, "Lead", function() return P:AwardRow({ name = "Cy", amount = 80, note = "mistake" }) end)
  deliver(other, mistake)
  local award = as(other, "Other", function() return P:AwardRow({ name = "Cy", amount = 40, note = "boss" }) end)
  local undo, e = as(lead, "Lead", function() return P:UndoLastManual() end)
  check(e and e.delta == -80 and e.uop == mistake[1].op and e.acct == "ep", "the undo takes the 80 back off the EP")
  deliver(lead, award)
  deliver(other, undo)
  check(ep(lead, "Cy") == 40 and ep(other, "Cy") == 40, "and both clients end on 40, the award before or after it")
  local row
  for _, r in ipairs(other.log) do if r.op == mistake[1].op then row = r end end
  check(row and row.undone, "the other client marks the line undone")
end

-- ── The cap ─────────────────────────────────────────────────────────
do
  local lead = client()
  as(lead, "Lead", function() return P:AwardRow({ name = "Dee", amount = 50, note = "mistake" }) end)
  as(lead, "Other", function() return P:Correct(K("Dee"), "ep", 30, "another officer's") end)
  local _, e = as(lead, "Lead", function() return P:UndoLastManual() end)
  check(e and e.delta == -20 and ep(lead, "Dee") == 0, "what is left is taken back, no more: min(50, 20)")
  check(lead.standings[K("Dee")].current == 0, "and the balance matches EP and GP")
  -- A GP charge undone: never below the base GP either.
  as(lead, "Lead", function() return P:AwardRow({ name = "Dee", amount = 25, note = "item", charge = true }) end)
  _, e = as(lead, "Lead", function() return P:UndoLastManual() end)
  check(e and e.acct == "gp" and e.delta == 25 and gp(lead, "Dee") == 0, "a GP charge undone gives its GP back")
end

-- ── Weekly-cap room given back ──────────────────────────────────────
do
  local lead, other = client(), client()
  GuildOS.db.points = lead
  lead.config = { baseGP = 50, reasons = { { key = "flask", name = "Flask", value = 1, weekly = 5 } } }
  other.config = lead.config
  local given = as(lead, "Lead", function() return P:AwardRow({ name = "Eve", reason = "flask", times = 5 }) end)
  deliver(other, given)
  check(P:WeeklyEarned(K("Eve"), "flask", nil, lead) == 5, "five flasks fill the week")
  local undo = as(lead, "Lead", function() return P:UndoLastManual() end)
  check(P:WeeklyEarned(K("Eve"), "flask", nil, lead) == 0, "the undo gives the week's room back")
  deliver(other, undo)
  check(P:WeeklyEarned(K("Eve"), "flask", nil, other) == 0 and ep(other, "Eve") == 0, "on the other client too")
  local again = as(lead, "Lead", function() return P:AwardRow({ name = "Eve", reason = "flask", times = 5 }) end)
  check(again[1].delta == 5 and ep(lead, "Eve") == 5, "and five flasks given again fit the week")
  -- A uop from someone else than the entry's author: nothing undone, no room given back.
  local forged = { op = "forged-1", key = K("Eve"), name = "Eve", delta = -5, acct = "ep", kind = "correct",
    author = "Other", ts = NOW, uop = again[1].op, rk = "flask", rts = NOW }
  deliver(lead, { forged })
  check(not lead.log[2].undone and P:WeeklyEarned(K("Eve"), "flask", nil, lead) == 5,
    "a uop from another officer than the entry's author marks nothing and gives no room back")
end

-- ── Only one's own manual entries, since the last decay, asked first ──
do
  local lead = client()
  as(lead, "Lead", function() return P:AwardRow({ name = "Fay", amount = 999, note = "weeks ago" }) end)
  as(lead, "Lead", function() return P:ApplyDecay(10) end)
  local _, e, why = as(lead, "Lead", function() return P:UndoLastManual() end)
  check(not e and why == "No manual entry of yours to undo since the last decay.",
    "an entry from before the last decay is never offered (the +999 of weeks ago)")
  as(lead, "Lead", function() return P:AwardRow({ name = "Fay", amount = 10, note = "first" }) end)
  as(lead, "Lead", function() return P:AwardRow({ name = "Fay", amount = 7, note = "second" }) end)
  as(lead, "Lead", function() return P:Charge(K("Fay"), 30, "loot") end)        -- the loot's own
  as(lead, "Other", function() return P:AwardRow({ name = "Fay", amount = 3, note = "theirs" }) end)
  dialog = nil
  as(lead, "Lead", function() return P:AskUndoLastManual() end)
  check(dialog and dialog.text == "Undo Fay's +7 EP (second)? -7 EP will be booked.",
    "the popup names the entry and its amount, past the loot charge and the other officer's: " .. tostring(dialog and dialog.text))
  local first = dialog
  GuildOS.db.points, player = lead, "Lead"
  accept()
  check(ep(lead, "Fay") == 899 + 10 + 3 and printed[#printed]:find("Undone", 1, true), "yes undoes that entry")
  -- A double click: the same answer again undoes nothing more.
  dialog = first
  accept()
  check(ep(lead, "Fay") == 912 and printed[#printed] == "That entry is no longer the last one: nothing was undone.",
    "the same yes twice undoes nothing more: " .. tostring(printed[#printed]))
  -- /gos points undo asks the same, about the next one.
  dialog = nil
  as(lead, "Lead", function() return P:Command("undo") end)
  check(dialog and dialog.text:find("+10 EP (first)", 1, true), "/gos points undo asks about the next one: " .. tostring(dialog and dialog.text))
  dialog = nil
  local _, said = as(lead, "Other", function() return P:Command("undo") end)
  check(dialog and dialog.text:find("+3 EP (theirs)", 1, true) and not said, "each officer is offered their own")
end

-- ── Outside EPGP ────────────────────────────────────────────────────
do
  local lead = client()
  lead.mode = "dkp"
  as(lead, "Lead", function() return P:AwardRow({ name = "Gus", amount = 30, note = "x" }) end)
  as(lead, "Lead", function() return P:AwardRow({ name = "Gus", amount = 10, note = "y", charge = true }) end)
  GuildOS.db.points = lead
  check(P:UndoText(lead.log[1]) == "Undo Gus's -10 points (y)? +10 points will be booked.", "in DKP the popup reads points")
  as(lead, "Lead", function() return P:UndoLastManual() end)
  as(lead, "Lead", function() return P:UndoLastManual() end)
  check(lead.standings[K("Gus")].current == 0 and lead.standings[K("Gus")].earned == 0 and lead.standings[K("Gus")].spent == 0,
    "in DKP both undone leave nothing")
end

print(("points-undo: %d checks passed"):format(checks))
