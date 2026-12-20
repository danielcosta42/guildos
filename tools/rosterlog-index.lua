-- The Roster Log's insert in constant time (2.9.5, #481), run against the real Modules/RosterLog.lua under a stub.
--
-- A login after a week away brought a roster diff of some 700 lines (levels, notes, ranks) on a log already at its
-- caps, and each line read the whole log three times: every id for the dedup, every line to count its kind, and
-- table.remove one at a time to trim; about 60% of a 240 ms frame. RosterLog:_Insert now keeps an index of its
-- store (the ids, a count of each kind) built once from the store and kept in step, and trims in one pass. This
-- holds:
--   * the same answer and the same store, line for line, as the 2.9.4 insert (kept below as the reference) over
--     thousands of random inserts on both quotas past their caps: duplicates by id, the near duplicates of a bulk
--     action, the game's approximate lines, an officer's hidden lines; with the store changed behind its back
--     between inserts (a Prune, a deleted line, a list cleared, lines appended or put in by hand);
--   * an insert on a full log costs about the same as on an empty one (VM instructions, counted with the JIT off),
--     where the old one read the whole log.
--
--   luajit -e 'ADDON="."' tools/rosterlog-index.lua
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

local NOW = 1794000000
function GetServerTime() return NOW end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
GuildOS = {
  db = { rosterLog = { events = {}, hidden = {} } },
  Compat = { After = function() end, RegisterEvent = function() end, IsSecret = function() return false end },
  ShortName = function(_, n) return n end,
  KeyOfRosterName = function(_, n) return n end,
  IsOfficer = function() return true end,
}
dofile(ADDON .. "/Modules/RosterLog.lua")
local RL = GuildOS.RosterLog
local CAP, LOCAL_CAP = RL.CAP, RL.LOCAL_CAP

-- ── 2.9.4's insert, the reference (Modules/RosterLog.lua, verbatim but for the constants) ────────────────
local APPROX_TOL, NEAR_DUP, NEAR_DUP_SCAN = 2 * 3600, 30, 20
local function oldInsert(self, evt, store)
    store = store or (GuildOS.db.rosterLog and GuildOS.db.rosterLog.events)
    if not store or not evt then return false end
    evt.timestamp = evt.timestamp or GetServerTime()
    evt.id = evt.id or self:_EventId(evt.action, evt.target, evt.author, evt.timestamp)
    for i = 1, #store do
        if store[i].id == evt.id then return false end   -- dedup
    end
    local dbStore = GuildOS.db and GuildOS.db.rosterLog and GuildOS.db.rosterLog.events
    if store == dbStore and self:IsHidden(evt) then return false end
    if evt.approx then
        local tol = math.max(APPROX_TOL, tonumber(evt.tol) or 0)
        for i = #store, 1, -1 do
            local e = store[i]
            if e.action == evt.action and e.target == evt.target and (e.detail == nil or evt.detail == nil or e.detail == evt.detail)
                and math.abs((e.timestamp or 0) - evt.timestamp) <= tol then
                if evt.author and not e.author then e.author = evt.author end
                return false
            end
        end
    end
    for i = #store, math.max(1, #store - NEAR_DUP_SCAN), -1 do
        local e = store[i]
        if evt.author ~= nil and e.action == evt.action and e.target == evt.target and e.author == evt.author and e.detail == evt.detail
            and math.abs((e.timestamp or 0) - evt.timestamp) <= NEAR_DUP then
            return false
        end
    end
    store[#store + 1] = evt
    local isLoc = evt.loc and true or false
    local n, cap = 0, isLoc and LOCAL_CAP or CAP
    for i = 1, #store do
        if (store[i].loc and true or false) == isLoc then n = n + 1 end
    end
    local i = 1
    while n > cap and store[i] do
        if (store[i].loc and true or false) == isLoc then
            table.remove(store, i)
            n = n - 1
        else
            i = i + 1
        end
    end
    return true
end

local function copy(e)
  local o = {}
  for k, v in pairs(e) do o[k] = v end
  return o
end
local function same(a, b)
  if #a ~= #b then return false, "length " .. #a .. " vs " .. #b end
  for i = 1, #a do
    local x, y = a[i], b[i]
    for k, v in pairs(x) do if y[k] ~= v then return false, "line " .. i .. " field " .. k end end
    for k in pairs(y) do if x[k] == nil then return false, "line " .. i .. " field " .. k end end
  end
  return true
end

-- ── 1. The same log as 2.9.4, over random work ───────────────────────────
local ACTIONS = { "join", "leave", "kick", "promote", "demote", "level", "note", "back", "gone" }
local seed = 4810
local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n + 1 end
local function randomEvent(t)
  local a = ACTIONS[rnd(#ACTIONS)]
  local loc = rnd(3) == 1
  local e = { action = a, target = "M" .. rnd(60), timestamp = t, loc = loc or nil }
  if rnd(2) == 1 then e.author = "Off" .. rnd(3) end
  if rnd(2) == 1 then e.detail = "Rank" .. rnd(4) end
  if rnd(9) == 1 then e.approx, e.tol = true, rnd(3) * 3600 end
  if rnd(15) == 1 then e.id = "fixed" .. rnd(40) end   -- an id another line may hold (a backfill's, a sync's)
  return e
end
for round = 1, 3 do
  local newStore, oldStore = {}, {}
  -- `db`: the db's own store, where an officer's hidden lines count.
  local db = round == 2
  if db then
    GuildOS.db.rosterLog.events, newStore = newStore, newStore
    GuildOS.db.rosterLog.hidden = { { id = "fixed3" }, { action = "kick", target = "M7", t = NOW + 50000 } }
  end
  local t = NOW
  for step = 1, round == 1 and 6000 or 4000 do
    t = t + rnd(40) - 5   -- now and then a line older than the last
    local e = randomEvent(t)
    local a, b = copy(e), copy(e)
    local got = RL:_Insert(a, newStore)
    local want
    if db then
      -- The reference against the db's store too, with the same hidden lines.
      GuildOS.db.rosterLog.events = oldStore
      want = oldInsert(RL, b, oldStore)
      GuildOS.db.rosterLog.events = newStore
    else
      want = oldInsert(RL, b, oldStore)
    end
    check(got == want, "round " .. round .. " step " .. step .. ": the same answer (" .. tostring(got) .. " vs " .. tostring(want) .. ")")
    local ok, why = same(newStore, oldStore)
    check(ok, "round " .. round .. " step " .. step .. ": the same log (" .. tostring(why) .. ")")
    -- The store changed behind the index's back, as Prune, Hide, Clear and a module's own append do.
    local r = round == 1 and 0 or rnd(200)
    if r == 1 then
      RL:Prune(t + 90 * 86400 - 30000, newStore); RL:Prune(t + 90 * 86400 - 30000, oldStore)
    elseif r == 2 and #newStore > 3 then
      local i = rnd(#newStore)
      table.remove(newStore, i); table.remove(oldStore, i)
    elseif r == 3 then
      local x = { action = "join", target = "Hand" .. step, timestamp = t, id = "hand" .. step }
      newStore[#newStore + 1] = x; oldStore[#oldStore + 1] = copy(x)
    elseif r == 4 and #newStore > 0 then
      -- a line rewritten in place under the same length: the last one, so the index sees it changed
      local x = { action = "leave", target = "Swap" .. step, timestamp = t, id = "swap" .. step, loc = rnd(2) == 1 or nil }
      newStore[#newStore] = x; oldStore[#oldStore] = copy(x)
    elseif r == 5 and round == 3 then
      newStore, oldStore = {}, {}
    end
  end
  local real, loc = 0, 0
  for _, e in ipairs(newStore) do if e.loc then loc = loc + 1 else real = real + 1 end end
  check(real <= CAP and loc <= LOCAL_CAP, "round " .. round .. ": within both caps")
  if round == 1 then check(real == CAP and loc == LOCAL_CAP, "round 1 reached both caps: " .. real .. "/" .. loc) end
end
GuildOS.db.rosterLog.events, GuildOS.db.rosterLog.hidden = {}, {}

-- Several over the cap at once (a store a module filled by hand): the oldest of that kind go, in one pass.
do
  local a, b = {}, {}
  for i = 1, LOCAL_CAP + 40 do
    local x = { action = "level", target = "L" .. i, timestamp = NOW + i, id = "l" .. i, loc = true }
    a[i], b[i] = x, copy(x)
    if i % 50 == 0 then a[#a + 1] = { action = "join", target = "J" .. i, timestamp = NOW + i, id = "j" .. i }; b[#b + 1] = copy(a[#a]) end
  end
  local e = { action = "level", target = "Last", timestamp = NOW + 9999, loc = true }
  check(RL:_Insert(copy(e), a) == oldInsert(RL, copy(e), b), "over the cap by 41: the same answer")
  local ok, why = same(a, b)
  check(ok, "and the same log, the 41 oldest level-ups gone, the joins kept (" .. tostring(why) .. ")")
end

-- ── 2. Constant time: a full log costs what an empty one does ─────────────
if jit then jit.off() end   -- the count hook sees every instruction only in the interpreter
local function cost(fn, store, n)
  local count = 0
  debug.sethook(function() count = count + 1 end, "", 100)
  for i = 1, n do fn(RL, { action = (i % 2 == 0) and "note" or "level", target = "C" .. i, detail = "x",
    timestamp = NOW + 100000 + i, loc = true }, store) end
  debug.sethook()
  return count * 100 / n
end
local function full()
  local s = {}
  for i = 1, CAP do s[#s + 1] = { action = "join", target = "F" .. i, timestamp = NOW + i, id = "f" .. i } end
  for i = 1, LOCAL_CAP do s[#s + 1] = { action = "level", target = "G" .. i, timestamp = NOW + i, id = "g" .. i, loc = true } end
  return s
end
local fullStore = full()
RL:_Insert({ action = "join", target = "warm", timestamp = NOW }, fullStore)   -- the index, built once
local onFull = cost(RL._Insert, fullStore, 726)
local onEmpty = cost(RL._Insert, {}, 726)
local oldOnFull = cost(oldInsert, full(), 200)
check(onFull < 4 * onEmpty + 400, string.format("an insert on a full log (%.0f instructions) costs about one on an empty log (%.0f)", onFull, onEmpty))
check(onFull * 20 < oldOnFull, string.format("and a small part of 2.9.4's (%.0f instructions an insert)", oldOnFull))
print(string.format("rosterlog-index: %d checks passed (an insert on a full log: %.0f VM instructions, 2.9.4: %.0f)",
  checks, onFull, oldOnFull))
