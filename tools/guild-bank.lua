-- The guild bank (issue #380), run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua,
-- Modules/GuildBankPlan.lua and Modules/GuildBank.lua, with the game's bank played by a stub that
-- moves, merges, splits and locks items as the server does.
--
-- The planner always ends, and ends in the order it promised, losing nothing; a picture travels
-- and only newer tabs replace older ones; a received picture, ledger line, need or request is
-- cleaned and clamped; the ledger never counts a line twice and keeps two equal deposits apart;
-- requests are keyed by their sender and closed only by an officer or their author; organizing
-- runs only where the rank withdraws without limit, and puts a real tab in order.
--
--   luajit -e 'ADDON="."' tools/guild-bank.lua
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
  local w = { scripts = {} }
  return setmetatable(w, { __index = function(_, k)
    if k == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
    return function() end
  end })
end
function CreateFrame() return widget() end
function hooksecurefunc() end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetRealmName() return "Realm" end
PLAYER = "Ana"
function UnitName() return PLAYER end
function UnitClass() return "Warrior", "WARRIOR" end
local NOW, CLOCK = 1790000000, 1000
function GetServerTime() return NOW end
function GetTime() return CLOCK end
time = function() return NOW end
date = os.date
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
C_Timer = { After = function() end, NewTicker = function() end }
-- The guild's levels, for the cleanup's "few are its level".
ROSTER_LEVELS = {}
function GetNumGuildMembers() return #ROSTER_LEVELS end
function GetGuildRosterInfo(i) return "M" .. i, "Rank", 1, ROSTER_LEVELS[i] end
function IsInGuild() return true end
function GetLocale() return "enUS" end

-- ── The items the stub knows ────────────────────────────────────────────
-- id = { name, quality, classID, subClassID, stack }
local ITEMS = {
  [22854] = { "Flask of Relentless Assault", 1, 0, 3, 20 },
  [22861] = { "Flask of Blinding Light", 1, 0, 3, 20 },
  [22832] = { "Super Mana Potion", 1, 0, 1, 20 },
  [23445] = { "Fel Iron Bar", 1, 7, 7, 20 },
  [21877] = { "Netherweave Cloth", 1, 7, 5, 20 },
  [23440] = { "Dawnstone", 3, 3, 1, 20 },
  [28555] = { "Seamaiden's Pendant", 4, 4, 0, 1 },
  [30000] = { "Pattern: Example", 3, 9, 2, 1 },
  -- The cleanup's: name, quality, class, subclass, stack, required level, vendor price (copper).
  [4500] = { "Broken Fang", 0, 15, 0, 20, 0, 25 },
  [4501] = { "Low Sword", 2, 2, 7, 1, 12, 1500 },
  [4502] = { "Old Elixir", 1, 0, 2, 20, 20, 40 },
  [4503] = { "Linen Cloth", 1, 7, 5, 20, 0, 13, 5 },          -- (8th: item level)
  [4504] = { "Minor Scroll", 1, 0, 4, 20, 5, 25 },
  [4505] = { "Blood Shard", 1, 12, 0, 20, 0, 0 },
  [4506] = { "Small Pouch", 1, 1, 0, 1, 0, 25, 5 },
}
local function idOf(item)
  if type(item) == "number" then return item end
  if type(item) == "string" then return tonumber(item:match("item:(%d+)")) or tonumber(item) end
end
local function linkOf(id) return "|cffffffff|Hitem:" .. id .. "::::::::70:::::|h[" .. ITEMS[id][1] .. "]|h|r" end
function GetItemInfoInstant(item)
  local id = idOf(item)
  local it = id and ITEMS[id]
  if not it then return nil end
  return id, "", "", "", "icon" .. id, it[3], it[4]
end
function GetItemInfo(item)
  local id = idOf(item)
  local it = id and ITEMS[id]
  if not it then return nil end
  return it[1], linkOf(id), it[2], it[8] or 100, it[6] or 1, "", "", it[5], "", "icon" .. id, it[7] or 10
end

-- ── The server's bank ──────────────────────────────────────────────────
local BANK
local cursor
local function resetBank()
  BANK = { tabs = {}, money = 1234567, log = {}, moneyLog = {}, current = 1, leader = false }
  cursor = nil
end
local function addTab(name, remaining, canDeposit)
  BANK.tabs[#BANK.tabs + 1] = { name = name, slots = {}, remaining = remaining or -1, canDeposit = canDeposit ~= false }
  return #BANK.tabs
end
function GetNumGuildBankTabs() return #BANK.tabs end
function GetGuildBankTabInfo(tab)
  local t = BANK.tabs[tab]
  if not t then return nil end
  return t.name, "tabicon" .. tab, true, t.canDeposit, t.remaining, t.remaining
end
function GetGuildBankItemInfo(tab, slot)
  local s = BANK.tabs[tab] and BANK.tabs[tab].slots[slot]
  if not s then return nil, 0 end
  return "icon" .. s.id, s.c, s.locked
end
function GetGuildBankItemLink(tab, slot)
  local s = BANK.tabs[tab] and BANK.tabs[tab].slots[slot]
  return s and linkOf(s.id) or nil
end
function QueryGuildBankTab() end
-- The player's bags (bag 0, 16 slots) and gold, a vendor and the bank's gold.
BAG, MONEY = {}, 0
function GetContainerNumSlots(bag) return bag == 0 and 16 or 0 end
function GetContainerItemInfo(bag, slot)
  local it = bag == 0 and BAG[slot]
  if not it then return nil end
  return "icon" .. it.id, it.c, false, ITEMS[it.id][2], false, false, linkOf(it.id), false, (ITEMS[it.id][7] or 10) == 0, it.id
end
function UseContainerItem(bag, slot)
  local it = bag == 0 and BAG[slot]
  if not it or not MERCHANT then return end
  MONEY = MONEY + (ITEMS[it.id][7] or 10) * it.c
  BAG[slot] = nil
end
function GetMoney() return MONEY end
function AutoStoreGuildBankItem(tab, slot)
  local sl = BANK.tabs[tab].slots
  local it = sl[slot]
  if not it then return end
  for k = 1, 16 do
    if not BAG[k] then BAG[k] = { id = it.id, c = it.c }; sl[slot] = nil; return end
  end
end
function DepositGuildBankMoney(c) if c <= MONEY then MONEY = MONEY - c; BANK.money = BANK.money + c end end
function QueryGuildBankLog() end
function GetGuildBankMoney() return BANK.money end
function GetCurrentGuildBankTab() return BANK.current end
function SetCurrentGuildBankTab(tab) BANK.current = tab end
function IsGuildLeader() return BANK.leader end
function CursorHasItem() return cursor ~= nil end
function ClearCursor()
  if cursor and cursor.ghost then return end   -- the server has it; nothing to let go
  -- A swapped-out item on the cursor goes back where the game finds room: the first empty slot.
  if cursor and cursor.held then
    local slots = BANK.tabs[cursor.tab].slots
    for i = 1, 98 do if not slots[i] then slots[i] = BANK.held; break end end
    BANK.held = nil
  end
  cursor = nil
end
function InCombatLockdown() return false end
local moves = 0
-- As in the game, the client shows a drop's result only when the server answers, a moment later,
-- with GUILDBANKBAGSLOTS_CHANGED: until then the tab reads as it was (#380, seen on WoW: Forever).
local LAG = 0.3
local dropNow
function PickupGuildBankItem(tab, slot)
  -- While the server works on a drop, the item still shows on the cursor; another drop then is
  -- one too many (counted, ignored).
  if cursor and cursor.ghost then
    BANK.extraDrops = (BANK.extraDrops or 0) + 1
    return
  end
  -- A server that wants a breath after each move: an operation sent sooner is ignored.
  if BANK.breath and CLOCK - (BANK.lastDone or -99) < BANK.breath then
    BANK.ignored = (BANK.ignored or 0) + 1
    return
  end
  if cursor and GuildOS and GuildOS.GuildBank and not BANK.instant then
    local c = cursor
    if CLOCK - c.at < 0.05 then return end
    local ghost = { ghost = c, tab = c.tab, slot = c.slot, c = c.c, at = c.at }
    cursor = ghost
    GuildOS.Compat.After(LAG, function()
      -- Each drop is the server's own business: it never touches what the player holds meanwhile.
      local ours = cursor
      if ours == ghost then ours = nil end
      cursor = c
      dropNow(tab, slot)
      local after = cursor
      if after == nil then
        cursor = ours
      elseif after == c then
        -- Refused: back on the cursor if it is free, else back where it came from.
        cursor = ours or c
      elseif ours then
        -- A swapped item handed back while the cursor is busy: the game puts it in the first free slot.
        local sl = BANK.tabs[after.tab].slots
        for k = 1, 98 do if not sl[k] then sl[k] = BANK.held; break end end
        BANK.held, cursor = nil, ours
      end
      BANK.lastDone = CLOCK
      if GuildOS.GuildBank:IsOpen() then GuildOS.GuildBank:OnEvent("GUILDBANKBAGSLOTS_CHANGED") end
    end)
    return
  end
  return dropNow(tab, slot)
end
dropNow = function(tab, slot)
  local slots = BANK.tabs[tab].slots
  if not cursor then
    local s = slots[slot]
    if s and BANK.slowPickup then
      -- The server confirms the pickup late: the cursor shows the item only then (or never).
      BANK.pickups = (BANK.pickups or 0) + 1
      local lost = BANK.loseEvery and BANK.pickups % BANK.loseEvery == 0
      GuildOS.Compat.After(BANK.slowPickup, function()
        if not lost and not cursor then cursor = { tab = tab, slot = slot, c = s.c, at = CLOCK } end
      end)
      return
    end
    if s then
      cursor = { tab = tab, slot = slot, c = s.c, at = CLOCK }
      -- The game also says the slots changed on a pickup, and that word can come after the drop.
      GuildOS.Compat.After(0.2, function()
        if GuildOS.GuildBank:IsOpen() then GuildOS.GuildBank:OnEvent("GUILDBANKBAGSLOTS_CHANGED") end
      end)
    end
    return
  end
  -- As in the game: the server confirms a pickup a moment later, and a drop in the same frame is
  -- lost, the item left on the cursor (#380, seen on WoW: Forever).
  if CLOCK - cursor.at < 0.05 then return end
  if BANK.refuse then return end   -- a rank the server will not let move items
  -- A server that throttles: after a burst, it drops moves for a while.
  if BANK.throttle then
    BANK.burst = (BANK.burst or 0) + 1
    if BANK.burst > 4 then
      BANK.quietUntil = CLOCK + 2.5
      BANK.burst = 0
    end
    if CLOCK < (BANK.quietUntil or 0) then return end
  end
  if cursor.held then
    if slots[slot] then return end
    slots[slot], BANK.held, cursor = BANK.held, nil, nil
    return
  end
  local from = BANK.tabs[cursor.tab].slots[cursor.slot]
  local to = slots[slot]
  local n = cursor.c
  local per = ITEMS[from.id][5]
  if not to then
    if n == from.c then slots[slot], BANK.tabs[cursor.tab].slots[cursor.slot] = from, nil
    else slots[slot] = { id = from.id, c = n }; from.c = from.c - n end
  elseif to.id == from.id then
    local take = math.min(n, per - to.c)
    to.c = to.c + take
    from.c = from.c - take
    if from.c <= 0 then BANK.tabs[cursor.tab].slots[cursor.slot] = nil end
  else
    -- A drop on another item: refused (left on the cursor), swapped, or swapped with the other item
    -- handed back on the cursor, depending on BANK.swap.
    BANK.swapsTried = (BANK.swapsTried or 0) + 1
    if BANK.swap == "direct" then
      slots[slot], BANK.tabs[cursor.tab].slots[cursor.slot] = from, to
    elseif BANK.swap == "cursor" then
      slots[slot], BANK.tabs[cursor.tab].slots[cursor.slot] = from, nil
      BANK.held = to
      cursor = { tab = tab, slot = -1, c = to.c, at = CLOCK, held = true }
      moves = moves + 1
      return
    else
      return
    end
  end
  moves = moves + 1
  cursor = nil
  -- A server that counts a move inside the tab as a withdrawal (#712).
  local t = BANK.tabs[tab]
  if BANK.countsMoves and t.remaining > 0 then t.remaining = t.remaining - 1 end
end
function SplitGuildBankItem(tab, slot, count)
  if BANK.breath and CLOCK - (BANK.lastDone or -99) < BANK.breath then
    BANK.ignored = (BANK.ignored or 0) + 1
    return
  end
  local s = BANK.tabs[tab].slots[slot]
  check(s and count >= 1 and count <= s.c, "a split takes no more than the slot holds")
  cursor = { tab = tab, slot = slot, c = count, at = CLOCK }
end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")

-- Timers are held and run by hand; the clock moves with them.
local timers = {}
GuildOS.Compat.After = function(d, fn) timers[#timers + 1] = { at = CLOCK + (d or 0), fn = fn } end
local function runTimers(limit)
  local n = 0
  while #timers > 0 and n < (limit or 100000) do
    table.sort(timers, function(a, b) return a.at < b.at end)
    local t = table.remove(timers, 1)
    if t.at > CLOCK then CLOCK = t.at end
    t.fn()
    n = n + 1
  end
end

local wire = {}
local officers = { Ana = true }
local revs = {}
GuildOS.SyncService = {
  handlers = {},
  -- A shared picture or read waits in GuildBank's inbound queue (issue #499): the suite's handler works it off at
  -- once, so each check below reads the ledger as it is after the message. The queue itself is checked further down.
  On = function(self, d, fn)
    self.handlers[d] = d == "gbank" and function(...) fn(...); GuildOS.GuildBank:DrainInbound() end or fn
  end,
  Publish = function(_, d, act, data, opts) wire[#wire + 1] = { d = d, act = act, data = data, rev = opts and opts.rev } end,
  GetRevision = function(_, d, k) return revs[d .. k] or 0 end,
  NextRevision = function(_, d, k) revs[d .. k] = (revs[d .. k] or 0) + 1; return revs[d .. k] end,
  ShouldApply = function(_, d, k, rev) return (rev or 0) > (revs[d .. k] or 0) end,
  SetRevision = function(_, d, k, rev) revs[d .. k] = rev end,
}
local officer = true
GuildOS.IsOfficer = function() return officer end
GuildOS.IsOfficerByName = function(_, n) return officers[n] == true end
local printed = {}
GuildOS.Print = function(_, msg) printed[#printed + 1] = msg end
GuildOS.Compat.HookTooltip = function() return true end

dofile(ADDON .. "/Modules/GuildBankPlan.lua")
dofile(ADDON .. "/Modules/GuildBank.lua")
dofile(ADDON .. "/Modules/GuildBankCleanup.lua")
local Plan, Bank = GuildOS.GuildBankPlan, GuildOS.GuildBank

local function deliver(msg, sender)
  GuildOS.SyncService.handlers[msg.d]({ act = msg.act, data = msg.data, rev = msg.rev }, sender)
end
local function last(d, act)
  for i = #wire, 1, -1 do if wire[i].d == d and (not act or wire[i].act == act) then return wire[i] end end
end
local function fresh()
  GuildOS.db = { settings = {}, members = {} }
  GuildOS.State.gbank = nil
  revs, wire, printed, timers = {}, {}, {}, {}
  resetBank()
  Bank:Initialize()
  timers = {}
end

-- ── The planner ─────────────────────────────────────────────────────────
math.randomseed(380)
for trial = 1, 400 do
  local swaps = trial % 2 == 0   -- every other run plays a bank that swaps
  local slots, rank, stack = {}, {}, {}
  local nkeys = math.random(1, 10)
  for k = 1, nkeys do
    rank["k" .. k] = Plan.SortKey({ id = k, classID = math.random(0, 15), subClassID = math.random(0, 4),
      quality = math.random(0, 5), name = math.random() < 0.7 and ("n" .. math.random(1, 3)) or nil })
    stack["k" .. k] = ({ 1, 5, 20, 200 })[math.random(1, 4)]
  end
  local before = {}
  for i = 1, 98 do
    if math.random() < 0.6 then
      local k = "k" .. math.random(1, nkeys)
      slots[i] = { k = k, c = math.random(1, stack[k]) }
      before[k] = (before[k] or 0) + slots[i].c
    end
  end
  local n = 0
  while true do
    local m = Plan.PlanMove(slots, 98, rank, stack, swaps)
    if not m then break end
    local dest = slots[m.to]
    check(swaps or dest == nil or dest.k == slots[m.from].k, "without swaps, a move only drops into an empty slot or onto the same item")
    Plan.Apply(slots, m, stack)
    n = n + 1
    if n > 1000 then break end
  end
  check(n <= 1000, "a run ends (trial " .. trial .. ")")
  local target = Plan.Target(slots, 98, rank, stack)
  local after = {}
  for i = 1, 98 do
    local s, w = slots[i], target[i]
    check((s == nil) == (w == nil) and (not s or (s.k == w.k and s.c == w.c)), "a run ends in the target order")
    if s then after[s.k] = (after[s.k] or 0) + s.c end
  end
  for k, v in pairs(before) do check(after[k] == v, "a run loses nothing") end
end
check(Plan.GroupOf(0) == "consumable" and Plan.GroupOf(7) == "trade" and Plan.GroupOf(4) == "gear"
  and Plan.GroupOf(nil) == "other", "items fall in their groups")
check(Plan.SortKey({ id = 1, classID = 0, name = "b" }) < Plan.SortKey({ id = 2, classID = 7, name = "a" }),
  "consumables sort before trade goods")
check(Plan.SortKey({ id = 1, classID = 0, quality = 4, name = "z" }) < Plan.SortKey({ id = 2, classID = 0, quality = 1, name = "a" }),
  "the better quality first within a kind")
check(Plan.SortKey({ id = 9, classID = 0, name = "a" }) < Plan.SortKey({ id = 1, classID = 0 }),
  "an item with no name yet sorts after the named ones, by id")

-- ── The picture on the wire ─────────────────────────────────────────────
local enc = Bank._encodeSlots({ [1] = { id = 22854, c = 20 }, [98] = { id = 28555, c = 1, l = "item:28555:0:0" } })
local dec = Bank._decodeSlots(enc)
check(dec[1].id == 22854 and dec[1].c == 20 and dec[98].l == "item:28555:0:0", "a tab's slots travel as they are")
dec = Bank._decodeSlots("0,1,1;99,1,1;5,0,1;6,1,0;7,1,5000;8,123,4,item:1;bad;9,22854,3,|cffEVIL")
local nslots = 0
for _ in pairs(dec) do nslots = nslots + 1 end
check(nslots == 2 and dec[8] and dec[8].l == "item:1" and dec[9] and dec[9].l == nil,
  "a slot out of range, an empty count, a huge count and a link with escapes are dropped")

fresh()
local changed = Bank:ApplySnapshot({ tabs = { [1] = { n = "Flasks|r", ts = NOW - 100, by = "Bea", s = "1,22854,20" },
  [9] = { ts = NOW, s = "1,1,1" }, [2] = { ts = NOW + 99999, s = "1,1,1" } }, m = 500, mt = NOW - 100 }, "Bea")
local db = Bank:Store()
check(changed and db.tabs[1] and db.tabs[1].slots[1].c == 20 and db.tabs[1].name == "Flasksr",
  "a received tab is kept, its name cleaned")
check(db.tabs[9] == nil and db.tabs[2] == nil, "a tab past the last one, or from the future, is refused")
check(not Bank:ApplySnapshot({ tabs = { [1] = { ts = NOW - 200, s = "1,22832,5" } } }, "Cid") and db.tabs[1].slots[1].id == 22854,
  "an older tab never replaces a newer one")
Bank:ApplySnapshot({ tabs = { [1] = { ts = NOW - 50, s = "1,22832,5;2,22832,7" } } }, "Cid")
check(db.tabs[1].slots[1].id == 22832 and Bank:CountOf(22832) == 12 and Bank:CountOf(22854) == 0,
  "a newer tab replaces the older, and the counts follow")

-- ── Asking and answering ────────────────────────────────────────────────
wire = {}
GuildOS.SyncService.handlers.gbank({ act = "ask", data = { ts = 0, lt = 0 } }, "Dan")
check(last("gbank", "snap") == nil, "an answer waits")
GuildOS.SyncService.handlers.gbank({ act = "snap", data = { tabs = { [1] = { ts = NOW - 50, s = "" } } } }, "Eva")
runTimers()
check(last("gbank", "snap") == nil, "somebody else's answer as new as ours cancels ours")
GuildOS.SyncService.handlers.gbank({ act = "ask", data = { ts = 0, lt = 0 } }, "Dan")
runTimers()
check(last("gbank", "snap") ~= nil, "with no other answer, ours goes out")
wire = {}
GuildOS.SyncService.handlers.gbank({ act = "ask", data = { ts = NOW, lt = NOW } }, "Dan")
runTimers()
check(last("gbank", "snap") == nil, "nobody answers an ask for nothing newer")

-- ── The ledger ──────────────────────────────────────────────────────────
fresh()
local function line(h, ty, n, id, c) return { t = NOW - h * 3600, ty = ty, n = n, id = id, c = c } end
local read1 = { line(5, "d", "Bea", 23445, 20), line(3, "d", "Bea", 23445, 20), line(3, "d", "Bea", 23445, 20), line(1, "w", "Cid", 22854, 2) }
check(Bank:MergeStream(1, read1) == 4, "a first read adds all its lines, two equal deposits included")
NOW = NOW + 2 * 3600
local function shifted(list, hours)
  local out = {}
  for _, e in ipairs(list) do out[#out + 1] = { t = e.t + hours * 3600, ty = e.ty, n = e.n, id = e.id, c = e.c } end
  return out
end
-- The same lines read two hours later, each "hours ago" rounded a little differently, and one new.
local read2 = shifted({ read1[2], read1[3], read1[4] }, 1)
read2[#read2 + 1] = line(0, "d", "Dan", 21877, 20)
check(Bank:MergeStream(1, read2) == 1, "a later read adds only what is new")
check(Bank:MergeStream(1, read2) == 0, "the same read again adds nothing")
check(Bank:MergeStream(1, { read1[1], read1[2] }) == 0, "an old read arriving late adds nothing")
local c = Bank:Contributions(30)
check(c.Bea and c.Bea.di == 60 and c.Cid.wi == 2 and c.Dan.di == 20, "contributions sum each member's lines")
check(Bank:MergeStream(0, { { t = NOW, ty = "d", n = "Eva", g = 50000 } }) == 1 and Bank:Contributions(7).Eva.dg == 50000,
  "the money log is its own stream")
-- A shared read is cleaned before it is merged.
wire = {}
GuildOS.SyncService.handlers.gbank({ act = "log", data = { v = Bank.LEDGER_V, reads = { { k = 99, list = { line(0, "d", "X", 1, 1) } },
  { k = 2, list = { { t = NOW + 999999, ty = "d", n = "X", id = 1, c = 1 }, { t = NOW, ty = "zz" },
    { t = NOW, ty = "d", n = "Fae|r", id = 21877, c = 1e9 } } } } } }, "Fae")
local s2 = Bank:Stream(2)
check(#Bank:Stream(99) == 0 and #s2 == 1 and s2[1].n == "Faer" and s2[1].c == 1000,
  "a shared ledger read loses lines for no tab, from the future or of no kind, and clamps the rest")

-- ── Needs ───────────────────────────────────────────────────────────────
fresh()
officer = true
check(Bank:SetNeed(22854, 60, "raid") and Bank:NeedOf(22854) == 60, "an officer sets a need")
local msg = last("gbankneed", "snap")
check(msg and msg.rev == 1, "and it goes out with a revision")
officer = false
check(not Bank:SetNeed(22854, 10) and Bank:NeedOf(22854) == 60, "a member does not change a need")
revs = {}
GuildOS.SyncService.handlers.gbankneed({ act = "snap", rev = 5, data = { needs = { [22832] = { n = 1e12 }, [0] = { n = 5 }, [21877] = { n = -1 } } } }, "Ana")
check(Bank:NeedOf(22832) == 100000 and Bank:NeedOf(0) == nil and Bank:NeedOf(21877) == nil and Bank:NeedOf(22854) == nil,
  "received needs replace ours, clamped and cleaned")
GuildOS.SyncService.handlers.gbankneed({ act = "snap", rev = 4, data = { needs = {} } }, "Ana")
check(Bank:NeedOf(22832) == 100000, "an older revision is ignored")

-- ── Requests ────────────────────────────────────────────────────────────
fresh()
officer = false
GuildOS.SyncService.handlers.gbankreq({ act = "new", data = { id = "R1", who = "Ana", item = 22854, n = 3, st = "done" } }, "Bea")
local r = Bank:Requests().R1
check(r and r.who == "Bea" and r.st == "open", "a request belongs to its sender and arrives open, whatever it says")
GuildOS.SyncService.handlers.gbankreq({ act = "set", data = { id = "R1", st = "done" } }, "Cid")
check(r.st == "open", "a member who is no officer cannot fill it")
GuildOS.SyncService.handlers.gbankreq({ act = "set", data = { id = "R1", st = "cancelled" } }, "Cid")
check(r.st == "open", "nor cancel somebody else's")
GuildOS.SyncService.handlers.gbankreq({ act = "set", data = { id = "R1", st = "done" } }, "Ana")
check(r.st == "done" and r.by == "Ana", "an officer fills it")
GuildOS.SyncService.handlers.gbankreq({ act = "new", data = { id = "R2", item = 22854, n = 1 } }, "Bea")
GuildOS.SyncService.handlers.gbankreq({ act = "set", data = { id = "R2", st = "cancelled" } }, "Bea-Realm")
check(Bank:Requests().R2.st == "cancelled", "its author cancels it, whichever way the name comes")
check(Bank:Request(22832, 5, "heals") and Bank:IsMe(last("gbankreq", "new").data.who), "I ask, under my own name")

-- ── Organizing a real tab ───────────────────────────────────────────────
fresh()
local free = addTab("Raid", -1)
local limited = addTab("Mats", 0)
local t1 = BANK.tabs[free].slots
t1[3] = { id = 23445, c = 7 }
t1[10] = { id = 22854, c = 5 }
t1[20] = { id = 23445, c = 13 }
t1[21] = { id = 28555, c = 1 }
t1[40] = { id = 22854, c = 20 }
t1[41] = { id = 22854, c = 9 }
t1[55] = { id = 23440, c = 4 }
t1[70] = { id = 22832, c = 20 }
t1[97] = { id = 30000, c = 1 }
BANK.tabs[limited].slots[1] = { id = 21877, c = 20 }
Bank:OnEvent("GUILDBANKFRAME_OPENED")
Bank:OnEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10)
check(Bank:IsOpen(), "the bank opens")
CLOCK = CLOCK + 1
Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
runTimers()
check(Bank:Store().tabs[free] and Bank:Store().tabs[free].slots[3].c == 7, "opening the bank reads the tabs")
check(last("gbank", "snap") ~= nil, "and shares them")

check(select(1, Bank:CanOrganize(free)) == true, "a tab with no withdrawal limit may be organized")
local ok, why = Bank:CanOrganize(limited)
check(not ok and why and why ~= "", "a tab with no withdrawals left today may not, with a reason")
BANK.leader = true
check(select(1, Bank:CanOrganize(limited)) == true, "except by the guild master")
BANK.leader = false
check(#Bank:OrganizableTabs() == 1, "only the tabs I may organize are offered")

local preview, planned = Bank:Preview(free)
check(planned > 0 and #preview == 7, "the preview merges into seven stacks")

moves = 0
check(Bank:StartSort({ free, limited }), "a run starts on what may be organized")
runTimers()
check(Bank:SortState() == nil, "the run ends by itself")
local got = BANK.tabs[free].slots
local want = { { 22832, 20 }, { 22854, 20 }, { 22854, 14 }, { 23445, 20 }, { 23440, 4 }, { 30000, 1 }, { 28555, 1 } }
-- Consumables (the potion, subclass 1, before the flasks, 3), trade goods, the gem, the recipe, then the gear.
local okOrder = true
for i, w in ipairs(want) do
  if not (got[i] and got[i].id == w[1] and got[i].c == w[2]) then okOrder = false end
end
for i = #want + 1, 98 do if got[i] then okOrder = false end end
check(okOrder, "the real tab ends merged and in order")
check(BANK.tabs[limited].slots[1].c == 20, "a tab the rank may not organize is left alone")
check(moves > 0 and cursor == nil, "the moves were made and nothing is left on the cursor")
local said = table.concat(printed, "\n")
check(said:find("Tab 1 organized", 1, true) ~= nil, "the run says what it did")

-- An officer has a number of withdrawals, never "no limit": they may organize (#712).
local function mess(tab)
  BANK.tabs[tab].slots = { [9] = { id = 22854, c = 5 }, [4] = { id = 28555, c = 1 }, [30] = { id = 22854, c = 3 }, [50] = { id = 23440, c = 4 } }
end
mess(limited)
BANK.tabs[limited].remaining = 10
check(Bank:CanOrganize(limited) == true, "a rank with withdrawals left may organize")
check(Bank:StartSort(limited), "and its run starts")
runTimers()
check(BANK.tabs[limited].slots[1].id == 22854 and BANK.tabs[limited].slots[1].c == 8, "and puts the tab in order")
check(BANK.tabs[limited].remaining == 10 and Bank:CanOrganize(limited) == true, "at no cost, so it may again")
-- A server that does count a move as a withdrawal: the run stops after the first one it sees.
mess(limited)
BANK.countsMoves, printed = true, {}
check(Bank:StartSort(limited), "a run starts where moves turn out to count")
runTimers()
check(BANK.tabs[limited].remaining == 9, "it stops after one withdrawal spent")
check(table.concat(printed, "\n"):find("counts each move as one", 1, true) ~= nil, "and says why")
check(not Bank:CanOrganize(limited), "a low allowance no longer organizes this session")
BANK.tabs[limited].remaining = 5000
check(Bank:CanOrganize(limited) == true, "one that covers the longest run still does")
check(Bank:StartSort(limited), "and starts")
runTimers()
check(BANK.tabs[limited].slots[1].id == 22854 and BANK.tabs[limited].slots[1].c == 8 and BANK.tabs[limited].remaining < 5000,
  "and finishes, spending from it")
BANK.countsMoves = nil
BANK.current = free

-- Closing the bank mid-run stops it.
t1 = BANK.tabs[free].slots
t1[1], t1[98] = t1[98], t1[1]
t1[60] = { id = 22854, c = 1 }
check(Bank:StartSort(free), "a second run starts")
Bank:OnEvent("GUILDBANKFRAME_CLOSED")
runTimers()
check(Bank:SortState() == nil and not Bank:IsOpen(), "closing the bank stops the run")

-- A slot that stays locked stops it instead of looping.
Bank:OnEvent("GUILDBANKFRAME_OPENED")
CLOCK = CLOCK + 1
Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
runTimers()
BANK.tabs[free].slots[5] = { id = 23445, c = 1, locked = true }
check(Bank:StartSort(free), "a third run starts")
runTimers()
check(Bank:SortState() == nil and table.concat(printed, "\n"):find("did not answer", 1, true) ~= nil,
  "a slot that never unlocks stops the run, with a reason")

-- ── Regressions from the review ────────────────────────────────────────
-- A full log whose lines share hours is lined up again on the next read, however often.
fresh()
local window = {}
for i = 1, 25 do window[i] = { t = NOW - (i <= 12 and 2 or 1) * 3600, ty = "d", n = "Bea", id = 23445, c = i } end
check(Bank:MergeStream(3, window) == 25, "a full log is taken whole the first time")
for round = 1, 3 do
  local nextRead = {}
  for i = 2, 25 do nextRead[#nextRead + 1] = window[i] end
  nextRead[#nextRead + 1] = { t = NOW, ty = "d", n = "Cid", id = 21877, c = 100 + round }
  check(Bank:MergeStream(3, nextRead) == 1, "the next read adds only its new line (round " .. round .. ")")
  window = nextRead
end
check(#Bank:Stream(3) == 28, "and the stream holds every line once")

-- Recent lines are never added twice, whatever order or age the reads arrive in (in game the
-- ledger filled with copies of the last hour's lines, #380).
fresh()
local recent = { line(1, "d", "Bea", 4592, 7), line(1, "w", "Bea", 5762, 1), line(1, "d", "Cid", 5762, 1), line(1, "d", "Cid", 5762, 1) }
check(Bank:MergeStream(1, recent) == 4, "a first read of recent lines adds them all")
local newer = { recent[1], recent[2], recent[3], recent[4], line(0, "d", "Dan", 6359, 4) }
check(Bank:MergeStream(1, newer) == 1, "a newer read adds its one new line")
check(Bank:MergeStream(1, recent) == 0, "an older read of recent lines, arriving late, adds nothing")
check(Bank:MergeStream(1, { recent[3], recent[4] }) == 0, "nor does a piece of it")
-- A late read of a pattern that repeats (deposit, withdraw, deposit) is held whole, not lined up
-- with the last deposit as if its withdrawal were new.
local again = { line(0.5, "d", "Gus", 2589, 1), line(0.5, "w", "Gus", 2589, 1) }
check(Bank:MergeStream(9, { again[1], again[2], line(0.5, "d", "Gus", 2589, 1) }) == 3 and Bank:MergeStream(9, again) == 0,
  "a late read of a repeating pattern adds nothing")
-- A peer saw a line this client missed, in the middle: only that line and what is newer are added.
local peer = shifted({ recent[2], recent[3], line(1, "w", "Eva", 2589, 2), recent[4], newer[5] }, 0.5)
peer[#peer + 1] = line(0, "d", "Fae", 6359, 1)
check(Bank:MergeStream(1, peer) == 2, "a peer's read adds only the lines this client never saw")
-- The same lines in another order (a history sorted by its own times) add nothing.
check(Bank:MergeStream(1, { newer[5], recent[4], recent[1], recent[3], recent[2] }) == 0, "order plays no part")
check(#Bank:Stream(1) == 7, "and the stream holds every line once")
-- Two equal deposits stay two even when only one was read before.
check(Bank:MergeStream(1, { recent[3], recent[4], line(0, "d", "Cid", 5762, 1) }) == 1, "a third equal deposit is a new line")

-- A deposit equal to one whose line scrolled out of the game's 25 (an organize wrote 24 moves in
-- between) is a new line, though the two are within the hours two reads may disagree by.
fresh()
local d1 = line(1, "d", "Cid", 4503, 1)
check(Bank:MergeStream(1, { d1 }) == 1, "a deposit is read")
local burst = { d1 }
for i = 1, 24 do burst[#burst + 1] = { t = NOW - 3000, ty = "m", n = "Ana", id = 3000 + i, c = 1, t2 = 2 } end
check(Bank:MergeStream(1, burst) == 24, "an organize's moves follow it")
NOW = NOW + 3600
local scrolled = {}
for i = 1, 24 do scrolled[i] = { t = burst[i + 1].t + 1800, ty = "m", n = "Ana", id = 3000 + i, c = 1, t2 = 2 } end
scrolled[25] = line(0, "d", "Cid", 4503, 1)
check(Bank:MergeStream(1, scrolled) == 1, "an equal deposit whose twin scrolled out of the log is new")
-- A peer's history or read with a line this client missed, whose first line agrees with this
-- client's last (Bea deposits the same stack every few hours), adds only the missed and newer lines:
-- a one-line run is not taken as the overlap unless it is the same event.
fresh()
local H = 3600
local function L(t, ty, n, id, c) return { t = t, ty = ty, n = n, id = id, c = c } end
local C0, A, B, C = L(NOW - 2.5 * H, "d", "Bea", 2589, 20), L(NOW - 2 * H, "d", "Dan", 2771, 5), L(NOW - H, "w", "Eva", 22854, 1), L(NOW, "d", "Bea", 2589, 20)
Bank:MergeStream(1, { C0, A, B, C })
GuildOS.SyncService.handlers.gbank({ act = "hist", data = { v = Bank.LEDGER_V, reads = { { k = 1, list = {
  C0, A, L(NOW - 1.5 * H, "d", "Fae", 765, 3), B, C, L(NOW, "d", "Gus", 3575, 2) } } } } }, "Cid")
check(#Bank:Stream(1) == 6, "a history with a missed line adds it and what is newer, nothing twice")
local X, Y, Z, X2 = L(NOW - 2 * H, "w", "Cid", 22854, 1), L(NOW - 1.5 * H, "d", "Dan", 2771, 5), L(NOW - H, "d", "Eva", 765, 3), L(NOW, "w", "Cid", 22854, 1)
Bank:MergeStream(2, { X, Y, Z, X2 })
GuildOS.SyncService.handlers.gbank({ act = "log", data = { v = Bank.LEDGER_V, reads = { { k = 2, list = {
  X, Y, L(NOW - 1.2 * H, "d", "Fae", 3575, 2), Z, X2, L(NOW, "d", "Gus", 2589, 1) } } } } }, "Cid")
check(#Bank:Stream(2) == 6, "and so does a peer's read")
-- More lines than the log holds since the last read: nothing lines up, and a deposit an hour past
-- everything kept is new even with an equal one inside the hours two reads may disagree by.
Bank:MergeStream(3, { L(NOW - 600, "d", "Bea", 2589, 20), L(NOW, "d", "Cid", 4503, 1) })
local gap = {}
for i = 1, 24 do gap[i] = { t = NOW + 1.5 * H, ty = "m", n = "Ana", id = 3000 + i, c = 1, t2 = 2 } end
gap[25] = L(NOW + 1.5 * H, "d", "Cid", 4503, 1)
check(Bank:MergeStream(3, gap) == 25, "a read past a gap is new whole, its equal deposit too")
-- A missed older line goes in at its time, so the next read still lines up with the newest lines.
fresh()
local R1 = {}
for i = 1, 25 do R1[i] = L(NOW - (25 - i) * 240, "d", "P" .. i, 1000 + i, i) end
R1[2] = L(NOW - 23 * 240, "d", "Cid", 4503, 1)
Bank:MergeStream(1, R1)
local older = { L(NOW - 2 * H, "w", "Eva", 22854, 1) }
for i = 1, 25 do older[#older + 1] = R1[i] end
GuildOS.SyncService.handlers.gbank({ act = "hist", data = { v = Bank.LEDGER_V, reads = { { k = 1, list = older } } } }, "Eva")
local s1 = Bank:Stream(1)
check(#s1 == 26 and s1[1].n == "Eva" and s1[#s1].n == "P25", "a missed older line goes in at its time")
local R2 = {}
for i = 3, 25 do R2[#R2 + 1] = R1[i] end
R2[#R2 + 1] = L(NOW + 1800, "d", "Cid", 4503, 1)
R2[#R2 + 1] = L(NOW + 1800, "d", "Dan", 2771, 5)
check(Bank:MergeStream(1, R2) == 2, "and the next read, its equal deposit's twin scrolled out, adds both")

-- The client caches a tab's log, and the log is read again on every log update: the same log read
-- hours later (its "hours ago" as old as when it came) adds nothing, after a reload too; a log the
-- server sent again, one line newer, adds that line.
fresh()
addTab("Raid", -1)
local LOG = {}
for i = 1, 15 do LOG[i] = { "deposit", "Bea", linkOf(23445), i, 9 - math.floor(i / 2) } end
GetNumGuildBankTransactions = function(tab) return tab == 1 and #LOG or 0 end
GetGuildBankTransaction = function(_, i)
  local r = LOG[i]
  if r then return r[1], r[2], r[3], r[4], 1, nil, 0, 0, 0, r[5] end
end
Bank:OnEvent("GUILDBANKFRAME_OPENED")
runTimers()
Bank:ReadLogs()
check(#Bank:Stream(1) == 15, "a tab's log is read whole")
NOW = NOW + 3.5 * 3600
Bank:ReadLogs()
check(#Bank:Stream(1) == 15, "the same cached log read hours later adds nothing")
GuildOS.State.gbank = nil
Bank:OnEvent("GUILDBANKFRAME_OPENED")
runTimers()
Bank:ReadLogs()
check(#Bank:Stream(1) == 15, "nor after a reload")
for _, r in ipairs(LOG) do r[3] = r[3]:gsub("%[.-%]", "[]") end
NOW = NOW + 3600
Bank:ReadLogs()
check(#Bank:Stream(1) == 15, "nor when the client fills in the links of the cached log")
for _, r in ipairs(LOG) do r[3] = linkOf(23445) end
NOW = NOW - 3600
for _, r in ipairs(LOG) do r[5] = r[5] + 3 end
table.remove(LOG, 1)
LOG[#LOG + 1] = { "deposit", "Cid", linkOf(21877), 5, 0 }
Bank:ReadLogs()
check(#Bank:Stream(1) == 16, "a log sent again adds its new line")
GetNumGuildBankTransactions, GetGuildBankTransaction = nil, nil

-- The game gives a line's name as nil until the client knows it ("?" on screen): the line read
-- before its name came and after is one line, whichever comes first; equal deposits by two members,
-- or two by one member, stay apart (#414).
local function M(h, n, g) return { t = NOW - h * 3600, ty = "d", n = n, g = g } end
local function names(k)
  local out = {}
  for _, e in ipairs(Bank:Stream(k)) do out[#out + 1] = e.n or "?" end
  return table.concat(out, ",")
end
fresh()
check(Bank:MergeStream(0, { M(3, "Bea", 500), M(2, nil, 10000), M(2, nil, 50000) }) == 3, "lines without a name are kept")
NOW = NOW + 1800
local added, filled = Bank:MergeStream(0, { M(3.5, "Bea", 500), M(2.5, "Sam", 10000), M(2.5, "Dai", 50000), M(0, "Eva", 100) })
check(added == 1 and filled == 2 and names(0) == "Bea,Sam,Dai,Eva", "the nameless line takes its name when it comes")
check(Bank:Contributions(7).Sam.dg == 10000 and Bank:Contributions(7).Dai.dg == 50000, "and counts for its member")
check(Bank:MergeStream(0, { M(2.5, nil, 10000), M(2.5, nil, 50000), M(0, "Eva", 100) }) == 0 and names(0) == "Bea,Sam,Dai,Eva",
  "a nameless read of named lines adds nothing and keeps the names")
-- With nothing lined up (a peer's history, out of order): the same.
GuildOS.SyncService.handlers.gbank({ act = "hist", data = { v = Bank.LEDGER_V, reads = { { k = 0, list = {
  M(0, nil, 100), M(2.4, nil, 50000), M(3.4, nil, 500), M(2.4, nil, 10000) } } } } }, "Cid")
check(#Bank:Stream(0) == 4 and names(0) == "Bea,Sam,Dai,Eva", "a nameless history of named lines adds nothing")
-- Equal deposits by two members stay two, named or not.
fresh()
Bank:MergeStream(0, { M(2, "Sam", 10000) })
check(Bank:MergeStream(0, { M(2, "Sam", 10000), M(2, "Dai", 10000) }) == 1, "an equal deposit by another member is a new line")
check(Bank:MergeStream(0, { M(1, "Eva", 5), M(2, "Dai", 10000), M(2, "Sam", 10000) }) == 1 and names(0) == "Sam,Dai,Eva",
  "and a history of both, in another order, adds neither again")
fresh()
Bank:MergeStream(0, { M(2, nil, 10000), M(2, nil, 10000) })
added, filled = Bank:MergeStream(0, { M(2, "Sam", 10000), M(2, "Dai", 10000) })
check(added == 0 and filled == 2 and names(0) == "Sam,Dai", "two nameless lines take the two members' names")
-- Two equal deposits by one member in the same hour stay two, whatever was read without a name.
fresh()
Bank:MergeStream(0, { M(2, nil, 10000), M(2, nil, 10000) })
check(Bank:MergeStream(0, { M(2, "Sam", 10000), M(2, "Sam", 10000) }) == 0 and names(0) == "Sam,Sam",
  "two nameless deposits by one member become his two")
fresh()
Bank:MergeStream(0, { M(2, "Sam", 10000), M(2, "Sam", 10000) })
GuildOS.SyncService.handlers.gbank({ act = "hist", data = { v = Bank.LEDGER_V, reads = { { k = 0, list = {
  M(1.8, nil, 10000), M(1.8, "Sam", 10000) } } } } }, "Cid")
check(names(0) == "Sam,Sam", "a history with one of them nameless adds nothing")
GuildOS.SyncService.handlers.gbank({ act = "hist", data = { v = Bank.LEDGER_V, reads = { { k = 0, list = {
  M(1.8, "Sam", 10000), M(1.8, "Sam", 10000), M(1.8, nil, 10000) } } } } }, "Cid")
check(#Bank:Stream(0) == 3, "a third equal deposit, nameless, is a new line")
fresh()
Bank:MergeStream(0, { M(2, "Sam", 10000) })
check(Bank:MergeStream(0, { M(2, nil, 10000), M(2, "Sam", 10000) }) == 1 and names(0) == "Sam,Sam",
  "one member's second equal deposit, read once without a name, is not lost")
-- In game: the money log read before the client knows the names, then again with them.
fresh()
addTab("Raid", -1)
local MLOG = { { "deposit", nil, 50000, 5 }, { "deposit", nil, 10000, 5 }, { "deposit", nil, 10000, 2 } }   -- oldest first
GetNumGuildBankMoneyTransactions = function() return #MLOG end
GetGuildBankMoneyTransaction = function(i)
  local r = MLOG[i]
  if r then return r[1], r[2], r[3], 0, 0, 0, r[4] end
end
Bank:OnEvent("GUILDBANKFRAME_OPENED")
runTimers()
Bank:ReadLogs()
check(#Bank:Stream(0) == 3, "the money log is read before the names come")
NOW = NOW + 3600
MLOG = { { "deposit", "Dai", 50000, 6 }, { "deposit", "Sam", 10000, 6 }, { "deposit", "Sam", 10000, 3 }, { "deposit", "Eva", 100, 0 } }
Bank:ReadLogs()
check(#Bank:Stream(0) == 4 and names(0) == "Dai,Sam,Sam,Eva", "read again with them, each line once, named")
GetNumGuildBankMoneyTransactions, GetGuildBankMoneyTransaction = nil, nil
-- A ledger saved with the pairs is cleaned when it loads: each nameless line goes with its nearest
-- named twin, one twin each; a nameless line with no twin stays.
fresh()
local led = Bank:Store().ledger
local function P(h, n, g) local e = M(h, n, g); e.k = 0; led[#led + 1] = e end
P(30, "Bea", 10000); P(29.5, nil, 10000)                         -- a pair
P(20, "Sam", 10000); P(20, "Sam", 10000); P(19.6, nil, 10000)    -- two by Sam, one read nameless
P(10, "Sam", 5000); P(10, "Dai", 5000); P(9.7, nil, 5000); P(9.7, nil, 5000)
P(5, nil, 777)                                                    -- never named
GuildOS.db.guildBank.namelessV = nil                              -- saved before the fix
Bank:Initialize()
check(names(0) == "Bea,Sam,Sam,Sam,Dai,?", "pairs saved before are cleaned on load, nothing more")
-- Once: a real nameless deposit kept since (a member whose name never came), with an equal named one
-- by another member in the same hour, survives every later load.
P(1, "Bea", 5000000); P(1, nil, 5000000)
Bank:Initialize()
GuildOS.State.gbank = nil
Bank:Initialize()
check(names(0) == "Bea,Sam,Sam,Sam,Dai,?,Bea,?", "a later load drops no nameless line")
-- A nameless read hours from another member's equal deposit is its own line.
fresh()
Bank:MergeStream(0, { M(2, "Bea", 500), M(1, "Eva", 100) })
GuildOS.SyncService.handlers.gbank({ act = "hist", data = { v = Bank.LEDGER_V, reads = { { k = 0, list = {
  M(0.5, nil, 500) } } } } }, "Cid")
check(names(0) == "Bea,Eva,?", "a nameless deposit 1.5 h from an equal named one is new")

-- Reads and histories from a version that kept copies are not taken; this version's are.
fresh()
local hist = { k = 1, list = { line(1, "d", "Bea", 4592, 7), line(1, "d", "Bea", 4592, 7), line(1, "d", "Bea", 4592, 7) } }
GuildOS.SyncService.handlers.gbank({ act = "hist", data = { reads = { hist } } }, "Cid")
GuildOS.SyncService.handlers.gbank({ act = "log", data = { reads = { hist } } }, "Cid")
check(#Bank:Stream(1) == 0, "an old version's reads and history are ignored")
GuildOS.SyncService.handlers.gbank({ act = "hist", data = { v = Bank.LEDGER_V, reads = { hist } } }, "Cid")
check(#Bank:Stream(1) == 3, "this version's history is merged")
Bank:PublishHistory(0)
check(last("gbank", "hist").data.v == Bank.LEDGER_V, "and this version marks the history it sends")
-- A ledger saved before the fix is started over once.
GuildOS.db.guildBank.ledgerV = nil
check(#Bank:Store().ledger == 0 and Bank:Store().ledgerV == Bank.LEDGER_V, "a ledger with copies is started over once")
Bank:MergeStream(1, hist.list)
check(#Bank:Store().ledger == 3, "and kept from then on")
-- Its withdrawals went with it: an item members took, in the bank for 40 days, is not judged
-- untouched (and sold) on the strength of the empty new ledger.
fresh()
local CLr = GuildOS.GuildBankCleanup
Bank:ApplySnapshot({ tabs = { [1] = { ts = NOW - 10, s = "1,28555,1" } } }, "Bea")
local function pendant() for _, r in ipairs(CLr:Rows()) do if r.id == 28555 then return r end end end
pendant()
for key in pairs(CLr:Store().seen) do CLr:Store().seen[key] = NOW - 40 * 86400 end
for i = 1, 3 do Bank:MergeStream(1, { { t = NOW - (10 + i) * 86400, ty = "w", n = "Bea", id = 28555, c = 1 } }) end
check(pendant().verdict == "keep", "an item taken three times lately is kept")
GuildOS.db.guildBank.ledgerV = nil
Bank:Store()
check(pendant().verdict ~= "sell" and pendant().days == 0, "and is not sold once the ledger starts over")
NOW = NOW + 31 * 86400
check(pendant().verdict ~= "sell", "nor a month later, with too little of the new ledger to call it untouched")
NOW = NOW - 31 * 86400

-- Requests a member sends in a backfill are ignored; an officer's are taken, with times clamped.
fresh()
officers = { Ana = true }
GuildOS.SyncService.handlers.gbankreq({ act = "new", data = { id = "Q1", item = 22854, n = 2 } }, "Bea")
GuildOS.SyncService.handlers.gbank({ act = "reqs", data = { req = { Q1 = { id = "Q1", who = "Cid", item = 22854, n = 2,
  st = "done", by = "Ana", at = NOW + 1e9 } } } }, "Cid")
check(Bank:Requests().Q1.st == "open" and Bank:Requests().Q1.who == "Bea", "a member's backfill changes no request")
GuildOS.SyncService.handlers.gbank({ act = "hist", data = { v = Bank.LEDGER_V, reads = {}, req = { Q1 = { id = "Q1", who = "Cid", item = 22854,
  n = 2, st = "done", by = "Ana", at = NOW + 10 } } } }, "Cid")
check(Bank:Requests().Q1.st == "open", "nor does a ledger answer that carries requests")
GuildOS.SyncService.handlers.gbank({ act = "reqs", data = { req = { Q2 = { id = "Q2", who = "Dan", item = 22832, n = 1,
  st = "open", at = NOW + 1e9, ts = NOW + 1e9 } } } }, "Ana")
check(Bank:Requests().Q2 and Bank:Requests().Q2.at <= NOW and Bank:Requests().Q2.ts <= NOW,
  "an officer's backfill is taken, its times no later than now")

-- A picture's tab count is the last reader's, not the highest ever claimed.
Bank:ApplySnapshot({ tabs = { [1] = { ts = NOW - 10, s = "" } }, nt = 8 }, "Eva")
Bank:ApplySnapshot({ tabs = { [1] = { ts = NOW - 5, s = "" } }, nt = 3 }, "Eva")
check(Bank:Store().numTabs == 3, "a forged tab count passes with the next read")

-- A tab the server never answered keeps what the guild knew of it.
fresh()
local one = addTab("Raid", -1)
local two = addTab("Mats", -1)
BANK.tabs[one].slots[1] = { id = 23445, c = 5 }
Bank:ApplySnapshot({ tabs = { [two] = { n = "Mats", ts = NOW - 999, s = "1,21877,20" } } }, "Bea")
Bank:OnEvent("GUILDBANKFRAME_OPENED")
Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")   -- tab 1 answers; tab 2 never does
runTimers()
check(Bank:Store().tabs[one].slots[1].c == 5, "the tab that answered is read")
check(Bank:Store().tabs[two].slots[1] and Bank:Store().tabs[two].slots[1].id == 21877, "the one that did not keeps its old picture")
Bank:OnEvent("GUILDBANKFRAME_CLOSED")

-- Pausing and resuming at once runs one loop, not two: the run takes the moves a plain run takes.
local function layout(slots)
  slots[2] = { id = 23445, c = 3 }; slots[9] = { id = 22854, c = 4 }; slots[15] = { id = 23445, c = 11 }
  slots[33] = { id = 22832, c = 20 }; slots[60] = { id = 22854, c = 16 }; slots[61] = { id = 28555, c = 1 }
end
local function organizeOnce(fidget)
  fresh()
  local tab = addTab("Raid", -1)
  layout(BANK.tabs[tab].slots)
  Bank:OnEvent("GUILDBANKFRAME_OPENED")
  Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
  runTimers()
  moves = 0
  check(Bank:StartSort(tab), "a run starts")
  if fidget then
    for _ = 1, 3 do Bank:PauseSort(true); Bank:PauseSort(false) end
  end
  runTimers()
  return moves
end
local plain = organizeOnce(false)
check(plain > 0 and organizeOnce(true) == plain, "pausing and resuming never doubles the moves")
fresh()
local tabS = addTab("Raid", -1)
layout(BANK.tabs[tabS].slots)
Bank:OnEvent("GUILDBANKFRAME_OPENED")
Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
runTimers()
moves = 0
Bank:StartSort(tabS)
Bank:StopSort("cancel")
Bank:StartSort(tabS)
runTimers()
check(moves == plain, "stopping and starting again at once runs one loop")

-- Reads received from the guild line up just as my own do.
fresh()
local shared = {}
for i = 1, 25 do shared[i] = { t = NOW - (i <= 12 and 2 or 1) * 3600, ty = "d", n = "Bea", id = 23445, c = i } end
GuildOS.SyncService.handlers.gbank({ act = "log", data = { v = Bank.LEDGER_V, reads = { { k = 4, list = shared } } } }, "Bea")
local later = {}
for i = 2, 25 do later[#later + 1] = shared[i] end
later[#later + 1] = { t = NOW, ty = "d", n = "Cid", id = 21877, c = 7 }
GuildOS.SyncService.handlers.gbank({ act = "log", data = { v = Bank.LEDGER_V, reads = { { k = 4, list = later } } } }, "Cid")
check(#Bank:Stream(4) == 26, "a shared read adds only its new line")

-- A member's "reqs" never cancels an officer's answer.
fresh()
officer = true
Bank:Request(22854, 1)
wire = {}
GuildOS.SyncService.handlers.gbank({ act = "ask", data = { ts = 0, lt = 0, rq = 0 } }, "Dan")
GuildOS.SyncService.handlers.gbank({ act = "reqs", data = { req = {}, mark = 1e15 } }, "Cid")
runTimers()
check(last("gbank", "reqs") ~= nil, "a member's answer cannot silence the officer's")

-- One member cannot fill the request list.
fresh()
for i = 1, 30 do
  GuildOS.SyncService.handlers.gbankreq({ act = "new", data = { id = "F" .. i, item = 22854, n = 1 } }, "Bea")
end
local mine = 0
for _, x in pairs(Bank:Requests()) do if x.who == "Bea" then mine = mine + 1 end end
check(mine == 10, "a member keeps at most ten open requests")
for _ = 1, 12 do Bank:Request(22832, 1) end
local own = 0
for _, x in pairs(Bank:Requests()) do if Bank:IsMe(x.who) then own = own + 1 end end
check(own == 10, "and so do I")
-- For you (R3): the open requests an officer may fill, never their own; a member fills none.
check(Bank:OpenRequestCount() == 10, "an officer counts the members' open requests, not their own")
local someone
for _, x in pairs(Bank:Requests()) do if x.who == "Bea" then someone = x break end end
someone.st = "done"
check(Bank:OpenRequestCount() == 9, "a filled request no longer waits")
officer = false
check(Bank:OpenRequestCount() == 0, "a member is never asked to fill one")
officer = true

-- A tab that does not answer ends the queries, so no late answer is taken for the next tab.
fresh()
addTab("A", -1); addTab("B", -1); addTab("C", -1)
BANK.tabs[1].slots[1] = { id = 23445, c = 1 }
Bank:ApplySnapshot({ tabs = { [2] = { ts = NOW - 99, s = "1,21877,3" }, [3] = { ts = NOW - 99, s = "1,21877,4" } } }, "Bea")
Bank:OnEvent("GUILDBANKFRAME_OPENED")
Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")       -- tab 1 answers
runTimers()                                     -- tab 2 never does: the rest is not asked
Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")       -- tab 2's late answer
runTimers()
check(Bank:Store().tabs[3].slots[1].c == 4, "a late answer never marks the next tab answered")
-- An empty read does not wipe a tab seen full unless the bank shows it.
check(Bank:Store().tabs[2].slots[1].c == 3, "nor does an empty read wipe a tab seen holding items")
Bank:OnEvent("GUILDBANKFRAME_CLOSED")

-- A bank that refuses every drop: the item goes back, nothing is lost, the run stops and says why.
fresh()
local tabR = addTab("Raid", -1)
BANK.tabs[tabR].slots[5] = { id = 23445, c = 3 }
BANK.tabs[tabR].slots[9] = { id = 22854, c = 4 }
Bank:OnEvent("GUILDBANKFRAME_OPENED")
Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
runTimers()
BANK.refuse = true
check(Bank:StartSort(tabR), "a run starts on a bank that will refuse it")
runTimers()
BANK.refuse = nil
check(Bank:SortState() == nil and cursor == nil, "a refused drop leaves nothing on the cursor, and the run stops")
check(BANK.tabs[tabR].slots[5].c == 3 and BANK.tabs[tabR].slots[9].c == 4, "and nothing moved")
check(table.concat(printed, "\n"):find("refused the moves", 1, true) ~= nil, "saying the bank refused")
Bank:OnEvent("GUILDBANKFRAME_CLOSED")

-- A server that throttles bursts of moves: the run waits longer and longer, and still finishes.
local throttledPlain = organizeOnce(false)
fresh()
local tabT = addTab("Raid", -1)
layout(BANK.tabs[tabT].slots)
Bank:OnEvent("GUILDBANKFRAME_OPENED")
Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
runTimers()
BANK.throttle = true
check(Bank:StartSort(tabT), "a run starts on a throttling server")
runTimers()
BANK.throttle = nil
local tg = BANK.tabs[tabT].slots
check(Bank:SortState() == nil and tg[1] and tg[1].id == 22832 and tg[2].id == 22854 and tg[2].c == 20,
  "the run waits out the throttle and finishes the tab")
check(throttledPlain > 0 and not table.concat(printed, "\n"):find("Stopped", 1, true), "without giving up")
Bank:OnEvent("GUILDBANKFRAME_CLOSED")

-- The real bank never sees a swap.
check((BANK.swapsTried or 0) <= 1, "a bank that refuses swaps is asked once, then moved around")

-- A full tab out of order says so instead of trying; one free slot is enough.
do
  local full, rk, st = {}, {}, {}
  for i = 1, 98 do
    local k = "k" .. ((i % 3) + 1)
    full[i] = { k = k, c = 1 }
    rk[k] = Plan.SortKey({ id = (i % 3) + 1, classID = 0, name = k })
    st[k] = 1
  end
  local m, why = Plan.PlanMove(full, 98, rk, st)
  check(m == nil and why == "full", "a full tab with nothing to merge cannot be ordered, and says so")
  full[98] = nil
  local n = 0
  while true do
    local mv = Plan.PlanMove(full, 98, rk, st)
    if not mv then break end
    check(full[mv.to] == nil or full[mv.to].k == full[mv.from].k, "with one slot free, every move lands on an empty slot")
    Plan.Apply(full, mv, st)
    n = n + 1
    if n > 600 then break end
  end
  local tgt = Plan.Target(full, 98, rk, st)
  local ordered = true
  for i = 1, 98 do
    local a2, b2 = full[i], tgt[i]
    if (a2 == nil) ~= (b2 == nil) or (a2 and a2.k ~= b2.k) then ordered = false end
  end
  check(n <= 600 and ordered, "and the tab ends in order through that one free slot")
end

-- A bank that swaps: one move per misplaced stack, fewer than through free slots.
local function organizeWith(mode, fill)
  fresh()
  local tab = addTab("Raid", -1)
  fill(BANK.tabs[tab].slots)
  local before = {}
  for _, x in pairs(BANK.tabs[tab].slots) do before[x.id] = (before[x.id] or 0) + x.c end
  BANK.swap = mode
  Bank:OnEvent("GUILDBANKFRAME_OPENED")
  Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
  runTimers()
  moves, BANK.swapsTried, printed = 0, 0, {}
  check(Bank:StartSort(tab), "a run starts (" .. tostring(mode) .. ")")
  runTimers()
  BANK.swap = nil
  local got, plain, rank, stack = BANK.tabs[tab].slots, nil, nil, nil
  local slots = {}
  for i = 1, 98 do if got[i] then slots[i] = { id = got[i].id, c = got[i].c } end end
  plain, rank, stack = Bank:PlanInput(slots)
  local inOrder = Plan.PlanMove(plain, 98, rank, stack) == nil
  local after = {}
  for _, x in pairs(got) do after[x.id] = (after[x.id] or 0) + x.c end
  for id, n in pairs(before) do check(after[id] == n, "nothing is lost (" .. tostring(mode) .. ", item " .. id .. ")") end
  return moves, inOrder, table.concat(printed, "\n"), cursor
end
local function crowded(slots)
  -- Reversed order, few gaps: what a swap does best.
  local ids = { 30000, 28555, 23440, 23445, 21877, 22861, 22854, 22832 }
  for i, id in ipairs(ids) do slots[i] = { id = id, c = ITEMS[id][5] } end
  slots[20] = { id = 22832, c = 20 }
end
local mSwap, okSwap, saidSwap, curSwap = organizeWith("direct", crowded)
check(okSwap and curSwap == nil and not saidSwap:find("Stopped", 1, true), "a swapping bank ends in order")
check(GuildOS.State.gbank.noSwap ~= true, "and none of its swaps is taken for refused, however late the game answers")
local mCur, okCur, _, curCur = organizeWith("cursor", crowded)
check(okCur and curCur == nil, "and so does one that hands the other item back on the cursor")
local mFree, okFree, saidFree = organizeWith(nil, crowded)
check(okFree and not saidFree:find("Stopped", 1, true), "a bank that refuses swaps still ends in order")
check(mSwap < mFree, "swapping takes fewer moves (" .. mSwap .. " against " .. mFree .. ")")
check(GuildOS.State.gbank.noSwap == true, "and a refused swap is remembered for the session")

-- The item shows in hand while the server answers: the run never drops it again meanwhile.
BANK.extraDrops = 0
organizeWith("direct", crowded)
check((BANK.extraDrops or 0) == 0, "no drop is sent again while the server is still answering one")

-- Pickups the server confirms late (1.2 s), one in five never: the drop waits for the item, none is
-- lost, nothing is left in hand, and a pickup never taken is in the log, with its item.
do
  fresh()
  local tab = addTab("Raid", -1)
  crowded(BANK.tabs[tab].slots)
  BANK.swap, BANK.slowPickup, BANK.loseEvery = "direct", 1.2, 5
  Bank:OnEvent("GUILDBANKFRAME_OPENED")
  Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
  runTimers()
  BANK.extraDrops = 0
  check(Bank:StartSort(tab), "a run starts on a slow bank")
  runTimers()
  BANK.swap, BANK.slowPickup, BANK.loseEvery = nil, nil, nil
  local got = BANK.tabs[tab].slots
  check(Bank:SortState() == nil and cursor == nil and (BANK.extraDrops or 0) == 0, "slow pickups: the run ends, nothing in hand, no drop sent twice")
  check(got[1] and got[1].id == 22832, "and the tab is in order")
  local log = table.concat(Bank:Store().trace or {}, "\n")
  check(log:find("PROBLEM pickup not taken", 1, true) and log:find("(id ", 1, true), "a pickup never taken is logged with its item")
  Bank:OnEvent("GUILDBANKFRAME_CLOSED")
end

-- A server that ignores what comes within 0.35 s of the last move: the run pauses between moves and
-- ends in order, with few operations ignored.
do
  fresh()
  local tab = addTab("Raid", -1)
  crowded(BANK.tabs[tab].slots)
  BANK.swap, BANK.breath, BANK.ignored = "direct", 0.35, 0
  Bank:OnEvent("GUILDBANKFRAME_OPENED")
  Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
  runTimers()
  check(Bank:StartSort(tab), "a run starts on a server that wants a breath")
  runTimers()
  local ignored = BANK.ignored
  BANK.swap, BANK.breath = nil, nil
  check(Bank:SortState() == nil and cursor == nil and BANK.tabs[tab].slots[1].id == 22832, "it ends in order, nothing in hand")
  check(ignored <= 1, "and hardly an operation is ignored (" .. ignored .. ")")
  Bank:OnEvent("GUILDBANKFRAME_CLOSED")
end

-- A client that never takes a drop in the pickup's frame: learned once, kept in the settings.
check(GuildOS.db.settings.gbankSameFrame == nil or GuildOS.db.settings.gbankSameFrame == false, "the same-frame finding is a setting")

-- A client that never says the slots changed for a tab it already has (WoW: Forever): the tabs
-- are read all the same, kept and shared.
do
  fresh()
  local t1, t2, t3 = addTab("A", -1), addTab("B", -1), addTab("C", -1)
  BANK.tabs[t1].slots[1] = { id = 23445, c = 5 }
  BANK.tabs[t2].slots[4] = { id = 22854, c = 3 }
  BANK.current = t1
  wire = {}
  Bank:OnEvent("GUILDBANKFRAME_OPENED")   -- and no GUILDBANKBAGSLOTS_CHANGED, ever
  runTimers()
  local db = Bank:Store()
  check(db.tabs[t1] and db.tabs[t1].slots[1].c == 5 and db.tabs[t2] and db.tabs[t2].slots[4].c == 3,
    "with no word from the game, the tabs holding items are read")
  check(db.tabs[t3] == nil, "an empty tab that is not shown is left as known")
  check(last("gbank", "snap") ~= nil, "and the picture goes to the guild")
  Bank:OnEvent("GUILDBANKFRAME_CLOSED")
end

-- ── The cleanup ─────────────────────────────────────────────────────────
local CL = GuildOS.GuildBankCleanup
do
  local J = CL.Judge
  local function v(it) it.have = it.have or 10; it.lowBelow = 30; return (J(it)) end
  check(v({ quality = 0 }) == "sell", "grey goes")
  check(v({ need = 4, have = 10 }) == "sell" and select(2, J({ need = 4, have = 10, lowBelow = 30 })) == 6,
    "past its need, the rest goes")
  check(v({ need = 10, have = 12 }) == "keep", "an item with a need stays")
  check(v({ requested = true, level = 5, classID = 0 }) == "keep" and v({ demandLines = 3, level = 5, classID = 0 }) == "keep",
    "an item asked for, or taken lately, stays whatever its level")
  check(v({ level = 12, classID = 0 }) == "sell" and v({ level = 12, classID = 4 }) == "sell" and v({ level = 5, classID = 1 }) == "sell",
    "consumables, gear and bags below the guild's level go, from the first look")
  check(v({ level = 5, classID = 7 }) == "review" and v({ level = 5, classID = 9 }) == "review",
    "low-level materials and recipes are only reviewed")
  check(v({ classID = 12, level = 1 }) == "review", "quest items are reviewed")
  check(v({ level = 58, classID = 4 }) == "keep", "gear at the guild's level stays")
  check(v({ level = 58, classID = 4, days = 40 }) == "sell", "unless it sat untouched for a month")
end

fresh()
officer, officers = true, { Ana = true }
local tabC = addTab("Raid", -1)
local slC = BANK.tabs[tabC].slots
slC[1] = { id = 4500, c = 7 }       -- grey
slC[2] = { id = 4501, c = 1 }       -- level 12 sword, 2% of the guild near it
slC[3] = { id = 22854, c = 30 }     -- flask, need 10: 15 past 1.5x
slC[4] = { id = 4502, c = 5 }       -- elixir, will be taken often
slC[5] = { id = 4503, c = 20 }      -- linen: a low-level material
slC[6] = { id = 4504, c = 3 }       -- a low-level scroll
slC[7] = { id = 4505, c = 2 }       -- a quest item
Bank:OnEvent("GUILDBANKFRAME_OPENED")
Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
runTimers()
Bank:SetNeed(22854, 10)
Bank:MergeStream(tabC, { { t = NOW - 3600, ty = "w", n = "Bea", id = 4502, c = 1 }, { t = NOW - 1800, ty = "w", n = "Cid", id = 4502, c = 1 } })
local byId = {}
for _, r in ipairs(CL:Rows()) do byId[r.id] = r end
check(byId[4500].verdict == "sell" and byId[4500].vendor == 25 * 7, "the grey stack is to sell, at its vendor value")
check(byId[4501].verdict == "sell", "the low-level sword is to sell, on the first look")
check(byId[4504].verdict == "sell", "and so is the low-level scroll")
check(byId[4503].verdict == "review" and byId[4505].verdict == "review", "linen and the quest item are for review")
check(byId[22854].verdict == "sell" and byId[22854].out == 20, "the flasks past their need are to sell (20 of 30)")
check(byId[4502].verdict == "keep", "the elixir members take is kept")
local items, value = CL:Summary(CL:Rows())
GuildOS:SetSetting("gbankCleanLow", 10)
local byId2 = {}
for _, r in ipairs(CL:Rows()) do byId2[r.id] = r end
check(byId2[4501].verdict == "keep" and byId2[4504].verdict == "sell", "the officers' level cutoff moves what counts as low")
GuildOS:SetSetting("gbankCleanLow", nil)
check(items == 4 and value > 0, "the summary counts what goes and what it makes")

-- Marks: an officer's, shared; a member's, refused.
wire = {}
check(CL:MarkSuggested() == 4 and CL:MarkedCount() == 4, "marking what is suggested marks the four")
check(last("gbankclean", "snap") ~= nil, "and the marks go to the other officers")
officer = false
check(not CL:SetMark("4502", true), "a member does not mark")
officer = true

-- Taking them out at the bank: the grey stack, the sword and 20 flasks (the flask stack of 30 is
-- bigger than the 20 marked, so it stays: only whole stacks come out).
check(CL:WithdrawMarked(), "taking out starts")
runTimers()
check(not CL:IsWithdrawing(), "and ends")
check(slC[1] == nil and slC[2] == nil and slC[3] and slC[3].c == 30, "the marked whole stacks left the bank")
local outs = CL:Mine().out
check(outs[4500] == 7 and outs[4501] == 1, "what came out is noted for selling")
check(CL:Store().clean.marks[tostring(4500)] == nil, "and their marks are done")

-- Selling at a vendor: only what came out; my own grey stack of the same item stays.
BAG[10] = { id = 4500, c = 3 }    -- mine, from before
local before = 0
MERCHANT = true
CL:OnEvent("MERCHANT_SHOW")
MONEY = 1000
local list = CL:ToSell()
check(list[4500] == 7 and list[4501] == 1, "the vendor bar offers what came out")
check(CL:SellOut(), "selling starts")
runTimers()
local mine = 0
for k = 1, 16 do if BAG[k] and BAG[k].id == 4500 then mine = mine + BAG[k].c end end
check(mine == 3, "my own stack of the same item is not sold")
check(CL:Owed() == 25 * 7 + 1500 + 25 * 3, "what it made is owed to the bank")
CL:OnEvent("MERCHANT_CLOSED")
MERCHANT = nil

-- Back at the bank: the gold goes in.
local bankBefore = BANK.money
check(CL:DepositOwed(), "the owed gold is deposited")
check(BANK.money == bankBefore + 25 * 7 + 1500 + 25 * 3 and CL:Owed() == 0, "all of it, and nothing is owed")
Bank:OnEvent("GUILDBANKFRAME_CLOSED")
ROSTER_LEVELS = {}

-- ── The cleanup: regressions from the pre-merge review ──────────────────
do
  -- A stack swapped for another item of the same count while the run waits is not taken; an
  -- organize run cannot start while stacks are coming out.
  fresh()
  officer, officers = true, { Ana = true }
  local tab = addTab("Raid", -1)
  local sl = BANK.tabs[tab].slots
  sl[1] = { id = 4500, c = 7 }
  sl[2] = { id = 4500, c = 7 }
  sl[3] = { id = 4504, c = 7 }       -- a scroll, same count, not marked
  Bank:OnEvent("GUILDBANKFRAME_OPENED")
  Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
  runTimers()
  BAG = {}
  check(CL:SetMark("4500", true), "the grey stacks are marked")
  wire = {}
  check(CL:WithdrawMarked(), "taking out starts")
  check(not Bank:StartSort(tab), "and no organize run starts meanwhile")
  -- Before the second stack goes, someone puts the scroll where it was.
  sl[2], sl[3] = sl[3], nil
  runTimers()
  local scrolls = 0
  for k = 1, 16 do if BAG[k] and BAG[k].id == 4504 then scrolls = scrolls + BAG[k].c end end
  check(scrolls == 0 and sl[2] and sl[2].id == 4504, "the unmarked scroll in its place stays in the bank")
  check(CL:Mine().out[4500] == 7, "only the stack that really came out may be sold")
  check(last("gbankclean", "snap") ~= nil, "the marks left go to the other officers when the run stops")

  -- Another character of the account sells nothing of it.
  MERCHANT = true
  CL:OnEvent("MERCHANT_SHOW")
  PLAYER = "Alt"
  BAG[12] = { id = 4500, c = 7 }     -- the alt's own grey stack
  local altList = CL:ToSell()
  check(next(altList) == nil, "an alt's own items are never sold as the bank's")
  PLAYER = "Ana"

  -- The vendor closing mid-run still owes what was sold.
  MONEY = 0
  check(CL:SellOut(), "selling starts")
  CL:OnEvent("MERCHANT_CLOSED")
  MERCHANT = nil
  runTimers()
  check(CL:Owed() == 25 * 7, "what was sold before the vendor closed is owed, at the vendor's price")
  Bank:OnEvent("GUILDBANKFRAME_CLOSED")
end

-- Ending a run never drops a "take every stack" mark for an item in a tab this officer did not read.
do
  fresh()
  officer, officers = true, { Ana = true }
  local t1 = addTab("Raid", -1)
  local t2 = addTab("Hidden", -1)
  BANK.tabs[t1].slots[1] = { id = 4500, c = 7 }
  BANK.tabs[t2].slots[1] = { id = 4506, c = 1 }   -- a pouch in a tab the client never loads
  Bank:ApplySnapshot({ tabs = { [t2] = { ts = NOW - 99, s = "1,4506,1" } } }, "Bea")
  local hidden = BANK.tabs[t2].slots
  BANK.tabs[t2].slots = {}                        -- reads empty this visit
  Bank:OnEvent("GUILDBANKFRAME_OPENED")
  Bank:OnEvent("GUILDBANKBAGSLOTS_CHANGED")
  runTimers()
  BAG = {}
  CL:SetMark("4500", true)
  CL:SetMark("4506", true)
  CL:WithdrawMarked()
  runTimers()
  BANK.tabs[t2].slots = hidden
  check(CL:IsMarked("4506"), "the pouch's mark stays: its tab was never read")
  check(not CL:IsMarked("4500"), "the grey stack's mark, all taken, is done")
  Bank:OnEvent("GUILDBANKFRAME_CLOSED")
end

-- "Slots freed" counts stacks, not tabs.
do
  fresh()
  Bank:ApplySnapshot({ tabs = { [1] = { ts = NOW - 10, s = "1,4500,5;2,4500,5;3,4500,5" } } }, "Bea")
  local _, _, slots = CL:Summary(CL:Rows())
  check(slots == 3, "three grey stacks free three slots")
end

-- ── Typing an item ──────────────────────────────────────────────────────
fresh()
Bank:ApplySnapshot({ tabs = { [1] = { ts = NOW - 10, s = "1,23445,20;2,22854,20" } } }, "Bea")
check(Bank:ParseItemInput(linkOf(22854)) == 22854 and Bank:ParseItemInput("22832") == 22832, "a link or an id names its item")
check(Bank:ParseItemInput("fel iron") == 23445 and Bank:ParseItemInput("Nothing at all") == nil,
  "a name the bank holds names its item; any other names none")

-- ── Line ids and the bank tax (Ley) ─────────────────────────────────────
do
  fresh()
  PLAYER = "Ana"
  local H = 3600
  local function W(t, n, id, c) return { t = t, ty = "w", n = n, id = id, c = c } end
  local function D(t, n, g) return { t = t, ty = "d", n = n, g = g } end
  -- Every line gets an id, two equal ones of one time two ids.
  Bank:MergeStream(1, { W(NOW - 2 * H, "Cid", 22854, 2), W(NOW - 2 * H, "Cid", 22854, 2) })
  local st = Bank:Stream(1)
  check(#st == 2 and Bank.ValidLid(st[1].lid) and Bank.ValidLid(st[2].lid) and st[1].lid ~= st[2].lid,
    "each ledger line has an id, two equal lines of one time two")
  local keptLid = st[1].lid
  -- A peer read the same lines on its own, an hour off, under other ids: the lines pair, and settle on the lower id.
  local peerA, peerB = W(NOW - 2 * H + 1800, "Cid", 22854, 2), W(NOW - 2 * H + 1800, "Cid", 22854, 2)
  peerA.lid, peerB.lid = "0:peer:a", "0:peer:b"
  check(Bank:MergeStream(1, { peerA, peerB }) == 0, "a peer's own read of the same withdrawals adds nothing")
  st = Bank:Stream(1)
  check(st[1].lid == "0:peer:a" and st[2].lid == "0:peer:b", "and both clients settle on the lower id of each line")
  check(keptLid > "0:peer:a", "(the kept id was the higher)")
  -- The ids go out with a read and come back in a history.
  wire = {}
  Bank:PublishHistory(0)
  local hist = last("gbank", "hist")
  check(hist and hist.data.reads[1].list[1].lid == "0:peer:a", "a history carries each line's id")
  local before = #Bank:Store().ledger
  deliver(hist, "Bea")
  check(#Bank:Store().ledger == before, "and taking it back adds nothing")
  GuildOS.SyncService.handlers.gbank({ act = "log", data = { v = Bank.LEDGER_V, reads = { { k = 3, list = {
    { t = NOW, ty = "w", n = "Dan", id = 21877, c = 1, lid = "bad id with spaces" },
    { t = NOW, ty = "w", n = "Eva", id = 21877, c = 1, lid = "3:w:21877:1:0:0:1790000000:x" } } } } } }, "Fae")
  local s3 = Bank:Stream(3)
  check(#s3 == 2 and s3[1].lid ~= "bad id with spaces" and Bank.ValidLid(s3[1].lid) and s3[2].lid == "3:w:21877:1:0:0:1790000000:x",
    "a shared id is taken when it is well formed, else the line is named here")

  -- The tax: off by default.
  fresh()
  GuildOS.State.coalesce.waiting["gbank.tax"], GuildOS.State.coalesce.at["gbank.tax"] = nil, nil   -- a wait from before, timers gone
  check(Bank:TaxRate() == 0 and not Bank:TaxOn() and next((Bank:TaxBalances())) == nil, "the bank tax is off by default")
  Bank:MergeStream(1, { W(NOW - 5 * H, "Ana", 22854, 4) })
  check(Bank:LineTax(Bank:Stream(1)[1]) == nil, "and taxes nothing")
  BANK.leader = false
  check(not Bank:SetTax(10), "only the Guild Master sets it")
  BANK.leader = true
  wire = {}
  check(Bank:SetTax(10) and Bank:TaxRate() == 10 and Bank:TaxSince() == NOW, "the Guild Master sets 10%, from now")
  local sent = last("guildcfg", "banktax")
  check(sent and sent.data.pct == 10 and sent.data.since == NOW and sent.rev == GuildOS.db.settings.bankTaxAt,
    "it goes to the officers' guild settings with its stamp")
  check(not Bank:SetTax(51) and not Bank:SetTax(2.5) and Bank:TaxRate() == 10, "a rate past 50% or not whole is refused")
  -- Prices: Auctionator's for the flask, the vendor's for the fel iron, none for the third item.
  local prices = { [22854] = 30000 }
  GuildOS.Compat.AuctionPrice = function(id) return prices[id] end
  GuildOS.Compat.ItemValue = function(id) return id == 23445 and 1000 or 0 end
  NOW = NOW + 60
  printed = {}
  Bank:MergeStream(1, { W(NOW, "Ana", 22854, 2), W(NOW, "Ana", 23445, 20), W(NOW, "Bea", 99999, 1),
    { t = NOW, ty = "d", n = "Ana", id = 23445, c = 5 } })
  Bank:MergeStream(0, { D(NOW, "Bea", 500) })
  runTimers()
  local by, rows = Bank:TaxBalances()
  check(by.Ana and by.Ana.tax == 6000 + 2000 and by.Ana.owed == 8000 and by.Ana.lines == 2,
    "a withdrawal's tax is its auction price, else its vendor price, times the count, times the rate; deposits of items pay nothing")
  check(by.Bea and by.Bea.tax == 0 and by.Bea.owed == 0 and by.Bea.paid == 500, "an item with no price is taxed nothing yet, and owing never goes below nothing")
  check(rows[1].name == "Ana" and rows[1].owed == 8000, "who owes most comes first")
  check(Bank:LineTax(Bank:Stream(1)[1]) == nil, "the withdrawal before the tax started is not taxed")
  check(#printed == 1 and printed[1]:find("You owe the guild 80s 0c (bank tax 10%)", 1, true), "my client says what I owe, gently: " .. tostring(printed[1]))
  Bank:MergeStream(0, { D(NOW, "Cid", 100) })
  runTimers()
  check(#printed == 1, "and says it once for each new figure")
  prices[22854] = 90000
  check(Bank:TaxBalances().Ana.owed == 8000, "a price that moves later does not move what was owed")
  -- Gold deposited after the tax started pays it back.
  Bank:MergeStream(0, { D(NOW + 1, "Ana", 5000) })
  check(Bank:TaxBalances().Ana.owed == 3000 and Bank:MyTaxOwed() == 3000, "a gold deposit pays it back")
  -- Two officers' reads of the same withdrawal: one line, one tax.
  GuildOS.SyncService.handlers.gbank({ act = "log", data = { v = Bank.LEDGER_V, reads = { { k = 1, list = {
    W(NOW + 600, "Ana", 22854, 2), W(NOW + 600, "Ana", 23445, 20), W(NOW + 600, "Bea", 99999, 1),
    { t = NOW + 600, ty = "d", n = "Ana", id = 23445, c = 5 } } } } } }, "Cid")
  check(Bank:TaxBalances().Ana.owed == 3000, "another officer's read of the same lines counts nothing twice")
  -- From the guild settings: newest stamp wins, one in the same second keeps the lower rate.
  local at = GuildOS.db.settings.bankTaxAt
  Bank:OnTaxSync({ rev = at - 5, data = { pct = 30, since = NOW } })
  check(Bank:TaxRate() == 10, "an older stamp changes nothing")
  Bank:OnTaxSync({ rev = at, data = { pct = 20, since = NOW } })
  check(Bank:TaxRate() == 10, "the same stamp keeps the lower rate")
  Bank:OnTaxSync({ rev = at, data = { pct = 5, since = NOW } })
  check(Bank:TaxRate() == 5, "and takes a lower one")
  Bank:OnTaxSync({ rev = at + 10, data = { pct = 15 } })
  check(Bank:TaxRate() == 5, "a rate with no start is refused")
  Bank:OnTaxSync({ rev = at + 10, data = { pct = 0 } })
  check(Bank:TaxRate() == 0 and not Bank:TaxOn() and next((Bank:TaxBalances())) == nil, "a newer 0 switches it off everywhere")

  -- The price source (#555): auto by default; the GM picks; it travels with the rate; a line keeps its source.
  fresh()
  BANK.leader = true
  check(Bank:TaxSource() == "auto", "the price source is auto by default, as it always was")
  check(Bank:SetTax(10), "a tax to price under")
  local hasAH = true
  GuildOS.Compat.HasAuctionPrices = function() return hasAH end
  prices = { [22854] = 30000 }
  GuildOS.Compat.AuctionPrice = function(id) return prices[id] end
  GuildOS.Compat.ItemValue = function(id) return ({ [22854] = 500, [23445] = 1000 })[id] or 0 end
  check(select(2, Bank:UnitPrice(22854)) == "a" and select(2, Bank:UnitPrice(23445)) == "v",
    "auto: the auction price when there is one, else the vendor's")
  BANK.leader = false
  check(not Bank:SetTaxSource("vendor") and Bank:TaxSource() == "auto", "only the Guild Master picks the source")
  BANK.leader = true
  check(not Bank:SetTaxSource("bogus") and Bank:TaxSource() == "auto", "an unknown source is refused")
  wire = {}
  local before = GuildOS.db.settings.bankTaxAt
  check(Bank:SetTaxSource("vendor") and Bank:TaxSource() == "vendor", "the Guild Master picks vendor")
  local sentSrc = last("guildcfg", "banktax")
  check(sentSrc and sentSrc.data.src == "vendor" and sentSrc.data.pct == 10 and GuildOS.db.settings.bankTaxAt > before,
    "the source goes out with the rate, under a newer stamp")
  check(Bank:UnitPrice(22854) == 500, "vendor: the vendor price even when an auction price exists")
  check(Bank:SetTaxSource("auction"), "the Guild Master picks auction")
  local p1 = Bank:UnitPrice(22854)
  local p2 = Bank:UnitPrice(23445)
  check(p1 == 30000 and p2 == nil, "auction: an item with no auction price is not priced while a price addon is loaded")
  hasAH = false
  check(Bank:UnitPrice(23445) == 1000, "auction with no price addon loaded at all: the vendor price")
  hasAH = true
  NOW = NOW + 60
  Bank:SetTaxSource("auto")
  Bank:MergeStream(1, { W(NOW, "Ana", 22854, 1), W(NOW, "Ana", 23445, 1) })
  local l1, l2 = Bank:Stream(1)[1], Bank:Stream(1)[2]
  local t1, s1 = Bank:LineTax(l1)
  local t2, s2 = Bank:LineTax(l2)
  check(t1 == 3000 and s1 == "a" and t2 == 100 and s2 == "v", "each taxed line says which price counted it")
  Bank:SetTaxSource("vendor")
  check(Bank:LineTax(l1) == 3000 and select(2, Bank:LineTax(l1)) == "a",
    "a source picked later does not reprice a line already priced")
  -- From the guild settings: a known source is taken with a newer stamp; an older client's (no src) keeps it.
  local at2 = GuildOS.db.settings.bankTaxAt
  Bank:OnTaxSync({ rev = at2 + 1, data = { pct = 10, since = NOW, src = "auction" } })
  check(Bank:TaxSource() == "auction", "another GM client's newer source is taken")
  Bank:OnTaxSync({ rev = at2 + 2, data = { pct = 10, since = NOW } })
  check(Bank:TaxSource() == "auction", "an older client's sync (no source) keeps the source held")
  Bank:OnTaxSync({ rev = at2 + 3, data = { pct = 10, since = NOW, src = "free" } })
  check(Bank:TaxSource() == "auction", "an unknown source from the wire is dropped")
  BANK.leader = nil
end

-- ── Inbound work out of the receive frame (issue #499) ──────────────────
do
  fresh()
  local refreshed = 0
  Bank.uiRefresh = function() refreshed = refreshed + 1 end
  local function L(t, ty, n, id, c) return { t = t, ty = ty, n = n, id = id, c = c } end
  -- A ledger read is only queued in the frame it arrives in: nothing merged, nothing redrawn.
  Bank:OnSync({ act = "log", data = { v = Bank.LEDGER_V, reads = {
    { k = 1, list = { L(NOW - 600, "d", "Bea", 2589, 20) } },
    { k = 2, list = { L(NOW - 500, "w", "Cid", 22854, 1) } },
    { k = 3, list = { L(NOW - 400, "d", "Dan", 2771, 5) } } } } }, "Eva")
  check(#Bank:Stream(1) == 0 and Bank:InboundPending() == 3 and refreshed == 0,
    "a shared read waits in the queue: nothing merged in the frame it came")
  -- Two pictures from one member before the queue runs: the newer takes the older one's place.
  Bank:OnSync({ act = "snap", data = { tabs = { [1] = { ts = NOW - 100, n = "Old", s = "" } } } }, "Eva")
  Bank:OnSync({ act = "snap", data = { tabs = { [1] = { ts = NOW - 50, n = "New", s = "" } } } }, "Eva")
  Bank:OnSync({ act = "snap", data = { tabs = { [2] = { ts = NOW - 50, n = "Two", s = "" } } } }, "Fae")
  check(Bank:InboundPending() == 5, "a second picture from the same member is coalesced, another member's queues")
  -- Each step works off what fits in INBOUND_BUDGET ms (here each clock read moves 1.5 ms), at least one item.
  local fake = 0
  debugprofilestop = function() fake = fake + 1.5; return fake end
  local steps = 0
  local realStep = Bank._InboundStep
  Bank._InboundStep = function(self) steps = steps + 1; return realStep(self) end
  runTimers()
  Bank._InboundStep = realStep
  debugprofilestop = nil
  check(Bank:InboundPending() == 0 and steps >= 2, "the queue drains over several steps (" .. steps .. ")")
  check(#Bank:Stream(1) == 1 and #Bank:Stream(2) == 1 and #Bank:Stream(3) == 1, "every read was merged, as before")
  local db = Bank:Store()
  check(db.tabs[1] and db.tabs[1].name == "New" and db.tabs[2] and db.tabs[2].name == "Two",
    "the newest picture of each member was taken")
  check(refreshed >= 1, "and the bank panel was told")
  -- In combat the queue waits, and works on once combat ends.
  local inCombat = true
  local realCombat = InCombatLockdown
  InCombatLockdown = function() return inCombat end
  Bank:OnSync({ act = "log", data = { v = Bank.LEDGER_V, reads = { { k = 4, list = { L(NOW - 300, "d", "Eva", 765, 2) } } } } }, "Eva")
  runTimers(5)
  check(#Bank:Stream(4) == 0 and Bank:InboundPending() == 1, "in combat a shared read waits")
  inCombat = false
  runTimers()
  InCombatLockdown = realCombat
  check(#Bank:Stream(4) == 1 and Bank:InboundPending() == 0, "and is merged once combat ends")
  -- The same read again: nothing added (the lids built once, the bodies cached, still line up).
  local before = #db.ledger
  GuildOS.SyncService.handlers.gbank({ act = "log", data = { v = Bank.LEDGER_V, reads = {
    { k = 1, list = { L(NOW - 600, "d", "Bea", 2589, 20) } } } } }, "Gus")
  check(#db.ledger == before, "a read already held adds nothing")
  -- The ledger's cap is still LOG_KEEP, the oldest going first, their lids freed.
  fresh()
  for round = 0, 7 do
    local list = {}
    for i = 1, 300 do list[i] = L(NOW - 300000 + round * 18000 + i * 60, "d", "R" .. round, 2000 + i, 1) end
    Bank:MergeStream(round + 1, list)
  end
  local ledger = Bank:Store().ledger
  local nl = 0
  for _ in pairs(Bank:LidSet()) do nl = nl + 1 end
  check(#ledger == 2000 and ledger[1].n == "R1" and ledger[#ledger].n == "R7" and nl == 2000,
    "past LOG_KEEP the oldest lines go in one pass, lids with them")
  Bank.uiRefresh = nil
end

print(string.format("guild-bank: %d checks passed", checks))
