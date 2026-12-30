-- The GuildOS Score in the game (issue #756, specs/gear-score), run against the real Core/Compat.lua,
-- Core/Data.lua, Core/Utils.lua, Data/GearScoreForever.lua and Modules/GearScore.lua under a stubbed client.
--
-- The same gear must be the same score on guildos.me and here: tools/gear-score-fixture.txt holds characters the
-- site scored (guildos-web's tools/gear-score-fixture.mts, how to run it is in tools/gear_score.py), and every
-- number of each one must come out equal: the score, the fit, each stat's line, what was not measured, what is empty.
--
--   luajit -e 'ADDON="."' tools/gear-score.lua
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

local later = {}
local function load(game)
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
  function hooksecurefunc() end
  WOW_PROJECT_MAINLINE, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 1, 5
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "71037", "", 16001 end
    WOW_PROJECT_ID = 99
  elseif game == "anniversary" then
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_ID = 5
  else
    function GetBuildInfo() return "12.1.5", "70448", "", 120105 end
    WOW_PROJECT_ID = 1
  end
  function GetServerTime() return 1791000000 end
  time = function() return 1791000000 end
  function GetRealmName() return "Forever" end
  function UnitName() return "Chehul" end
  function UnitFullName() return "Chehul", "Costa" end
  function UnitClass() return "Warrior", "WARRIOR" end
  function UnitLevel() return 60 end
  strsplit = function(sep, s)
    local out = {}
    for piece in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
    return unpack(out)
  end
  tinsert = table.insert
  C_Timer = { After = function(_, fn) later[#later + 1] = fn end }
  Enum = { SendAddonMessageResult = {} }
  local tests = {}
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test",
              SelfTest = { Register = function(_, name, fn) tests[name] = fn end, tests = tests } }
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Data.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  dofile(ADDON .. "/Data/GearScoreForever.lua")
  dofile(ADDON .. "/Modules/GearScore.lua")
  GuildOS.db = { members = {} }
end

-- ── Only WoW: Forever has weights ───────────────────────────────────────
for _, game in ipairs({ "anniversary", "retail" }) do
  load(game)
  check(GuildOS.GearScoreData == nil and GuildOS.GearScore == nil, game .. " has no score at all")
end

load("forever")
local GS = GuildOS.GearScore
check(GS ~= nil, "Forever has the module")
for name, fn in pairs(GuildOS.SelfTest.tests) do
  if name:find("^gearscore") then
    local ok, why = fn()
    check(ok, name .. ": " .. tostring(why))
  end
end

-- ── The item base: every id finds its own item, and a missing one none ──
local n = 0
for i, text in ipairs(GuildOS.GearScoreData.items) do
  local first = true
  for id in text:gmatch(";(%d+),") do
    id = tonumber(id)
    if first then check(GuildOS.GearScoreData.first[i] == id, "chunk " .. i .. " starts at its first id") first = false end
    local it = GS.Item(id)
    check(it and it.id == id and it.ilvl >= 0 and it.kind.slot ~= "", "item " .. id)
    n = n + 1
  end
end
check(n > 7000, "the whole base is there (" .. n .. ")")
check(GS.Item(1) == nil and GS.Item(900001) == nil and GS.Item("647") == nil, "an unknown id has no item")

-- ── The site's own characters ───────────────────────────────────────────
local function split(s, sep)
  local out = {}
  for piece in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
  return out
end
local rows, scored = {}, 0
for line in io.lines(ADDON .. "/tools/gear-score-fixture.txt") do
  local f = split(line, ";")
  local points = {}
  for i, v in ipairs(split(f[2], "/")) do points[i] = tonumber(v) end
  local gear = {}
  for _, one in ipairs(split(f[4], ",")) do
    local slot, id, enchant, ilvl = one:match("^(%d+):(%d+):(%d+):(%d+)$")
    gear[tonumber(slot)] = { id = tonumber(id), enchantId = tonumber(enchant) > 0 and tonumber(enchant) or nil,
      ilvl = tonumber(ilvl), quality = 4, name = "x", gems = {} }
  end
  -- Through the compact shape a member's row is kept in, as the game reads it.
  local row = { class = f[1], level = 60, spec = { points = points }, prefRoles = f[3] ~= "" and { f[3] } or nil,
    gc = GuildOS.Gear.PackSet(gear) }
  local at = "character " .. (#rows + 1) .. " (" .. f[1] .. " " .. f[2] .. ")"
  rows[#rows + 1] = row
  local before, ready = GS:Kept(row)
  check(before == nil and ready == false, at .. ": not worked out yet")
  local said = GS:Of(row)
  if f[5] == "-" then
    check(said == nil, at .. " has no score on the site")
  else
    scored = scored + 1
    check(said ~= nil, at .. " has a score")
    check(said.score == tonumber(f[5]), string.format("%s: score %d, the site says %s", at, said.score, f[5]))
    check(said.fit == tonumber(f[6]), string.format("%s: fit %d, the site says %s", at, said.fit, f[6]))
    check(table.concat(said.unmeasured, ",") == f[7], at .. ": unmeasured " .. table.concat(said.unmeasured, ","))
    check(table.concat(said.empty, ",") == f[8], at .. ": empty " .. table.concat(said.empty, ","))
    local lines = {}
    for i, l in ipairs(said.lines) do lines[i] = l.stat .. ":" .. l.have .. ":" .. l.perfect end
    check(table.concat(lines, ",") == f[9], at .. ": lines\n  " .. table.concat(lines, ",") .. "\n  " .. f[9])
  end
  check(GS:Of(row) == said and GS:Kept(row) == said, at .. ": worked out once")
end
check(scored > 400, "the site's characters were read (" .. scored .. ")")

-- ── Who has no score ────────────────────────────────────────────────────
local r = rows[1]
local function like(over)
  local out = {}
  for k, v in pairs(r) do out[k] = v end
  for k, v in pairs(over) do out[k] = v ~= "nil" and v or nil end
  return out
end
check(GS:Of(like({ level = 59 })) == nil, "below the level cap")
check(GS:Of(r, nil, 42) == nil, "the roster's level is the one that counts")
check(GS:Of(like({ spec = "nil" })) == nil, "no talents read")
check(GS:Of(like({ spec = { points = { 0, 0, 0 }, treeIndex = 1, tree = "Arms" } })) == nil, "talents read with no point spent")
check(GS:Of(like({ gc = "nil" })) == nil and GS:Of(nil) == nil, "no equipment, no row")
check(GS:Of(like({ class = "nil" }), "WARRIOR") == GS:Of(r), "the roster's class serves a row without one")

-- ── The spec ────────────────────────────────────────────────────────────
check(GS.SpecKey("DRUID", { points = { 0, 51, 0 } }) == "druid/feral", "a cat")
check(GS.SpecKey("DRUID", { points = { 0, 51, 0 } }, { "TANK", "DPS" }) == "druid/feral-tank", "a bear says tank first")
check(GS.SpecKey("DRUID", { points = { 0, 51, 0 } }, { "DPS", "TANK" }) == "druid/feral", "the first role counts, as on the site")
check(GS.SpecKey("DRUID", { points = { 51, 0, 0 } }, { "TANK" }) == "druid/balance", "a moonkin that also tanks")
check(GS.SpecKey("WARRIOR", { points = { 0, 51, 0 } }, { "TANK" }) == "warrior/protection", "a fury tank is weighed as a tank")
check(GS.SpecKey("DRUID", { tree = "Feral Combat" }) == "druid/feral", "the classic name of the tree")
check(GS.SpecKey("HUNTER", { treeIndex = 1 }) == "hunter/beast-mastery", "a reading with no points kept")
check(GS.SpecKey("MONK", { points = { 0, 51, 0 } }) == nil, "a class Forever does not have")

-- ── A new collection is a new score; a list is worked out in slices ─────
local again = like({ gc = GuildOS.Gear.PackSet({ [1] = { id = 647, ilvl = 57 } }) })
check(GS:Of(again) == nil, "one piece is too little to say")
local copy, list = {}, {}
for i, row in ipairs(rows) do
  local c = {}
  for slot, s in pairs(row.gc) do c[slot] = s end
  copy[i] = { class = row.class, level = 60, spec = row.spec, prefRoles = row.prefRoles, gc = c }
  list[i] = { copy[i] }
end
local clock, done = 0, 0
function debugprofilestop() clock = clock + 0.5 return clock end
later = {}
GS:Warm(list, function() done = done + 1 end)
local frames = 0
while #later > 0 do
  local fn = table.remove(later, 1)
  fn()
  frames = frames + 1
end
check(done == 1 and frames > 20, "a long list takes many frames (" .. frames .. ") and says once that it is ready")
for i, row in ipairs(copy) do
  local said, ready = GS:Kept(row)
  check(ready and (said and said.score) == (GS:Of(rows[i]) and GS:Of(rows[i]).score), "warmed " .. i)
end
GS:Warm(list, function() done = done + 1 end)
GS:Warm(list, function() done = done + 10 end)
while #later > 0 do table.remove(later, 1)() end
check(done == 11, "a second list takes the place of the first")

-- ── What an item would do to a score (part 2) ───────────────────────────
do
  local ids = {}
  for _, text in ipairs(GuildOS.GearScoreData.items) do
    for id in text:gmatch(";(%d+),") do ids[#ids + 1] = tonumber(id) end
  end
  local SLOTS = { head = { 1 }, neck = { 2 }, shoulder = { 3 }, back = { 15 }, chest = { 5 }, wrist = { 9 }, hands = { 10 }, waist = { 6 },
    legs = { 7 }, feet = { 8 }, finger = { 11, 12 }, trinket = { 13, 14 } }
  local tried, up, whys = 0, 0, {}
  for i, row in ipairs(rows) do
    local said = GS:Of(row)
    -- A piece of no known level is taken at the others' average, which the new item moves: left out of the comparison.
    local guessed = false
    for slot in pairs(GS.SEAT_SLOT) do
      local x = GuildOS:MemberGear(row)[GS.SEAT_SLOT[slot]]
      if x and (x.ilvl or 0) == 0 and (GS.Item(x.id) or { ilvl = 0 }).ilvl == 0 then guessed = true end
    end
    for step = 1, 40 do
      local id = ids[(i * 977 + step * 193) % #ids + 1]
      local g = GS:Gain(row, nil, nil, id)
      check((g ~= nil) == (said ~= nil), "a gain needs a score")
      if g and g.why then whys[g.why] = (whys[g.why] or 0) + 1 end
      local it = GS.Item(id)
      -- The same number as wearing it: the gear with the item in place, scored from the start.
      if g and g.gain and not guessed and it.ilvl > 0 and SLOTS[it.kind.slot] then
        local best
        for _, slot in ipairs(SLOTS[it.kind.slot]) do
          local gear = {}
          for s, x in pairs(GuildOS:MemberGear(row)) do gear[s] = x end
          for s = 1, 18 do gear[s] = GuildOS:MemberGear(row)[s] end
          local old = gear[slot]
          gear[slot] = { id = id, enchantId = old and old.enchantId, ilvl = it.ilvl, quality = 4, name = "x", gems = {} }
          local with = GS:Of({ class = row.class, level = 60, spec = row.spec, prefRoles = row.prefRoles, gear = gear })
          if with and (not best or with.score > best) then best = with.score end
        end
        check(best == g.to and g.gain == g.to - said.score and g.from == said.score,
          string.format("item %d on character %d: %s, worn it is %s", id, i, tostring(g.to), tostring(best)))
        tried = tried + 1
        if g.gain > 0 then up = up + 1 end
        check(g == GS:Gain(row, nil, nil, id), "worked out once")
      end
    end
  end
  check(tried > 2000 and up > 50, "items were tried on (" .. tried .. ", " .. up .. " up)")
  check(whys.class and whys.hands and whys.random, "and some have no number")
  check(GS:Gain(rows[1], nil, nil, 900001).why == "unknown", "an item the base does not have")
  check(GS:Gain(rows[1], nil, nil, GuildOS:MemberGear(rows[1])[1].id).why == "worn", "one they wear already")
end

print(string.format("ok: %d checks, %d characters scored as the site scores them", checks, scored))
