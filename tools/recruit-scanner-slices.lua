-- The recruit scanner's /who sweep (issue #467), run against the real Core/Core.lua, Core/Compat.lua,
-- Core/Utils.lua and Modules/RecruitScanner.lua, as each game.
--
-- One /who answers about 50 players, so the scan is a sweep of slices: the whole range first, a full slice split
-- by level, class, race and zone, depth first, one click a /who, at least `gap` apart, never two out, the gap
-- doubled on the server's "too fast", and on WoW: Forever the quiet window open only while a /who is out.
--
--   luajit -e 'ADDON="."' tools/recruit-scanner-slices.lua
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

-- ── The client ──────────────────────────────────────────────────────────
local env
local frames = {}
local function newFrame()
  local f = { events = {}, scripts = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:IsEventRegistered(e) return self.events[e] == true end
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:HookScript() end
  frames[#frames + 1] = f
  return f
end

local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end

local function runTimers(upto)
  while true do
    table.sort(env.timers, function(a, b) return a.at < b.at end)
    local t = env.timers[1]
    if not t or t.at > upto then break end
    table.remove(env.timers, 1)
    env.clock = math.max(env.clock, t.at)
    env.inTimer = true
    t.fn()
    env.inTimer = false
  end
  env.clock = math.max(env.clock, upto)
end

local function load(game, faction)
  env = { clock = 1000, timers = {}, who = {}, toUi = {}, printed = {}, answer = nil }
  frames = {}
  DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) env.printed[#env.printed + 1] = m end }
  CreateFrame = newFrame
  -- The game's post-hook, on a table's function or a global.
  function hooksecurefunc(t, k, fn)
    if type(t) == "string" then t, k, fn = _G, t, k end
    local orig = t[k]
    t[k] = function(...) local r = { orig(...) }; fn(...); return unpack(r) end
  end
  function GetRealmName() return "Realm" end
  function GetLocale() return env.locale or "enUS" end
  function GetServerTime() return 1790000000 end
  function GetTime() return env.clock end
  function UnitFactionGroup() return faction or "Horde" end
  function InCombatLockdown() return false end
  Enum = { SendAddonMessageResult = {} }
  StaticPopupDialogs = {}
  C_Timer = { After = function(d, fn) env.timers[#env.timers + 1] = { at = env.clock + d, fn = fn } end }
  C_CreatureInfo = nil
  ERR_GENERIC_THROTTLE = "You are doing that too fast."
  LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue",
    PRIEST = "Priest", SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid",
    DEATHKNIGHT = "Death Knight", DEMONHUNTER = "Demon Hunter", MONK = "Monk", EVOKER = "Evoker" }
  WhoFrame, LFGWhoListFrame = nil, nil
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "70170", "", 16001 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID, WOW_PROJECT_MAINLINE = 5, 99, 1
  elseif game == "retail" then
    function GetBuildInfo() return "12.0.0", "60000", "", 120000 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID, WOW_PROJECT_MAINLINE = 5, 1, 1
  else
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID, WOW_PROJECT_MAINLINE = 5, 5, 1
  end
  -- The /who: each query kept, the answer the test set handed back by GetNumWhoResults/GetWhoInfo.
  C_FriendList = {
    SendWho = function(q)
      env.who[#env.who + 1] = q
      if env.inTimer then env.timerSends = (env.timerSends or 0) + 1 end
    end,
    SetWhoToUi = function(v) env.toUi[#env.toUi + 1] = v end,
    GetNumWhoResults = function()
      local a = env.answer or {}
      return #a, a.total or #a
    end,
    GetWhoInfo = function(i) return (env.answer or {})[i] end,
  }
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  dofile(ADDON .. "/Modules/RecruitScanner.lua")
  GuildOS.db = { recruitScanner = { minLevel = 0, classes = {}, inbox = {} } }
  GuildOS.db.recruitScanner.maxLevel = GuildOS.Client.maxLevel
  GuildOS.IsOfficer = function() return true end
  local R = GuildOS.RecruitScanner
  R._results, R._contactCd = {}, {}
  return GuildOS, R
end

-- `count` players at `level` (unguilded unless `guild`), named from `prefix`, in `zone`.
local function players(prefix, count, level, opts)
  opts = opts or {}
  local out = {}
  for i = 1, count do
    out[i] = { fullName = prefix .. i, level = type(level) == "function" and level(i) or level,
               filename = opts.class or "MAGE", area = opts.zone or "Orgrimmar",
               fullGuildName = opts.guild }
  end
  out.total = opts.total
  return out
end

local function slicesEq(got, want)
  if #got ~= #want then return false end
  for i, w in ipairs(want) do
    if got[i].lmin ~= w[1] or got[i].lmax ~= w[2] then return false end
  end
  return true
end

-- ── Seeds per cap ───────────────────────────────────────────────────────
do
  local _, R = load("forever")
  check(slicesEq(R:_SeedSlices(1, 60, 60), { { 60, 60 }, { 59, 59 }, { 55, 58 }, { 50, 54 }, { 40, 49 }, { 30, 39 },
    { 20, 29 }, { 10, 19 }, { 1, 9 } }), "60: the cap first, cut finer near it, then the decades")
  check(slicesEq(R:_SeedSlices(1, 70, 70), { { 70, 70 }, { 69, 69 }, { 65, 68 }, { 60, 64 }, { 50, 59 }, { 40, 49 },
    { 30, 39 }, { 20, 29 }, { 10, 19 }, { 1, 9 } }), "70: the same shape")
  local s90 = R:_SeedSlices(1, 90, 90)
  check(s90[1].lmin == 90 and s90[2].lmin == 89 and s90[3].lmin == 85 and s90[3].lmax == 88 and s90[4].lmin == 80
    and s90[4].lmax == 84 and s90[5].lmin == 70 and s90[#s90].lmin == 1 and #s90 == 12, "90: the same shape")
  check(slicesEq(R:_SeedSlices(45, 57, 60), { { 55, 57 }, { 50, 54 }, { 45, 49 } }),
    "the scanner's min and max levels clip the seeds")
  local seen = {}
  for _, s in ipairs(R:_SeedSlices(1, 60, 60)) do
    for l = s.lmin, s.lmax do check(not seen[l], "level " .. l .. " is in one seed"); seen[l] = true end
  end
  for l = 1, 60 do check(seen[l], "level " .. l .. " is in a seed") end
end

-- ── The full test ───────────────────────────────────────────────────────
do
  local _, R = load("anniversary")
  check(not R:_SliceFull(48, 48), "48 of 48 is everyone")
  check(R:_SliceFull(49, 49), "49 is the server's cut")
  check(R:_SliceFull(50, 50), "so is 50")
  check(R:_SliceFull(20, 130), "fewer back than matched is full")
  check(not R:_SliceFull(0, 0) and not R:_SliceFull(3, nil), "nothing, or a client with one answer, is not")
  local C = GuildOS.Compat
  check(select(2, C.NumWhoResults()) == 0, "NumWhoResults answers both values")
  env.answer = players("A", 3, 60, { total = 7 })
  local n, total = C.NumWhoResults()
  check(n == 3 and total == 7, "the second one, the total, is no longer discarded")
end

-- ── The split order ─────────────────────────────────────────────────────
do
  local _, R = load("anniversary")
  local ctx = { cap = 70, classes = { "MAGE", "PRIEST" }, races = { "Orc", "Troll" }, zones = { "Shattrath" } }
  local kids = R:_SplitSlice({ lmin = 1, lmax = 70, root = true }, ctx)
  check(#kids == 10 and kids[1].lmin == 70, "the whole range splits into the seeds")
  kids = R:_SplitSlice({ lmin = 60, lmax = 64 }, ctx)
  check(slicesEq(kids, { { 63, 64 }, { 60, 62 } }), "a band is halved, the higher half first")
  kids = R:_SplitSlice({ lmin = 63, lmax = 64 }, ctx)
  check(slicesEq(kids, { { 64, 64 }, { 63, 63 } }), "down to one level")
  kids = R:_SplitSlice({ lmin = 70, lmax = 70 }, ctx)
  check(#kids == 2 and kids[1].class == "MAGE" and kids[2].class == "PRIEST" and kids[1].lmin == 70,
    "one level splits by class")
  kids = R:_SplitSlice({ lmin = 70, lmax = 70, class = "MAGE" }, ctx)
  check(#kids == 2 and kids[1].race == "Orc" and kids[1].class == "MAGE", "a class splits by race")
  kids = R:_SplitSlice({ lmin = 70, lmax = 70, class = "MAGE", race = "Orc" }, ctx)
  check(#kids == 1 and kids[1].zone == "Shattrath" and kids[1].race == "Orc", "a race splits by the zones seen")
  check(R:_SplitSlice({ lmin = 70, lmax = 70, class = "MAGE", race = "Orc", zone = "Shattrath" }, ctx) == nil,
    "the deepest split has nothing left: truncated")
  check(R:_SplitSlice({ lmin = 70, lmax = 70, class = "MAGE", race = "Orc" }, { classes = {}, races = {}, zones = {} })
    == nil, "no zone seen yet: truncated too")
  kids = R:_SplitSlice({ lmin = 60, lmax = 60, root = true }, ctx)
  check(#kids == 2 and kids[1].class == "MAGE", "a one-level range is split by class, not into one seed")
end

-- ── The filter, the classes and the races ───────────────────────────────
do
  local B = load("forever", "Alliance")
  local C = B.Compat
  check(C.WhoFilter({ lmin = 1, lmax = 9 }) == "1-9", "a band alone")
  check(C.WhoFilter({ lmin = 60, lmax = 60, class = "MAGE", race = "Night Elf", zone = "Ironforge" })
    == '60-60 c-"Mage" r-"Night Elf" z-"Ironforge"', "class, race and zone, quoted")
  check(C.WhoFilter({ lmin = 60, lmax = 60, zone = 'A "B"' }) == '60-60 z-"A B"', "a quote in a name goes")
  local cls = table.concat(C.WhoClasses("Alliance"), ",")
  check(not cls:find("SHAMAN") and cls:find("PALADIN"), "Forever Alliance: no shaman")
  cls = table.concat(C.WhoClasses("Horde"), ",")
  check(cls:find("SHAMAN") and not cls:find("PALADIN"), "Forever Horde: no paladin")
  check(#C.WhoRaces("Alliance") == 4 and C.WhoRaces("Alliance")[3] == "Night Elf", "Forever: Classic's races")
  check(#C.WhoRaces("Bogus") == 8, "a faction not known yet: both")
  C_CreatureInfo = { GetRaceInfo = function(id) return id == 1 and { raceName = "Humain" } or nil end }
  check(C.WhoRaces("Alliance")[1] == "Humain" and #C.WhoRaces("Alliance") == 1,
    "the client's own race names where it has them, never the English beside them")
  C_CreatureInfo = nil
  env.locale = "frFR"
  check(#C.WhoRaces("Alliance") == 0, "a French client that cannot name a race gets none: no English race is asked")
  env.locale = nil
  B = load("anniversary", "Horde")
  C = B.Compat
  check(#C.WhoClasses("Horde") == 9, "TBC: every class on both sides")
  check(#C.WhoRaces("Horde") == 5 and C.WhoRaces("Horde")[5] == "Blood Elf", "TBC: the Blood Elves")
  B = load("retail", "Alliance")
  C = B.Compat
  check(#C.WhoClasses("Alliance") == 13, "retail: thirteen classes")
  check(#C.WhoRaces("Alliance") == 14, "retail: the allied races")
end

-- ── Merge and dedupe ────────────────────────────────────────────────────
do
  local _, R = load("anniversary")
  local into, index = {}, {}
  local a = { { name = "Ana", full = "Ana", level = 70 }, { name = "Bob", full = "Bob", level = 70, guilded = true } }
  check(R:_Merge(into, index, a, {}) == 1 and #into == 1, "the guilded are left out")
  check(R:_Merge(into, index, { { name = "Ana", full = "Ana", level = 70 }, { name = "Cid", level = 69 } }, {}) == 1
    and #into == 2, "a player in two slices is one")
  local _, Rr = load("retail")
  into, index = {}, {}
  Rr:_Merge(into, index, { { name = "Zed", full = "Zed-Gallywix", level = 90 }, { name = "Zed", full = "Zed", level = 90 } }, {})
  check(#into == 2, "retail: two namesakes on two realms are two")
end

-- ── A sweep, click by click ─────────────────────────────────────────────
do
  local B, R = load("forever", "Horde")
  -- The quiet window's frames: an LFG Who list, closed, listening for WHO_LIST_UPDATE.
  local lfg = newFrame()
  lfg.IsShown = function() return false end
  lfg.IsVisible = lfg.IsShown
  lfg:RegisterEvent("WHO_LIST_UPDATE")
  _G.LFGWhoListFrame = lfg
  local repaints = 0
  check(R:Scan(function() repaints = repaints + 1 end) == true and #env.who == 1, "the first click sends the first slice")
  check(env.who[1] == "1-60", "the first slice is the whole range, as the single scan was")
  check(B.Compat._QuietWhoActive() and not lfg:IsEventRegistered("WHO_LIST_UPDATE"), "the quiet window is open while it is out")
  check(env.toUi[#env.toUi] == true, "results to the API")
  check(select(2, R:Scan()) == "busy" and #env.who == 1, "a click while it is out sends nothing")

  env.answer = players("H", 50, 60, { total = 300 })
  fire("WHO_LIST_UPDATE")
  check(not B.Compat._QuietWhoActive() and lfg:IsEventRegistered("WHO_LIST_UPDATE"), "the answer shuts the quiet window")
  check(env.toUi[#env.toUi] == false, "and gives the results back")
  check(#R:GetResults() == 50 and repaints >= 1, "the first click's answer is listed, as before")
  local st = R:SweepStatus()
  check(st.k == 2 and st.n == 10 and not st.done, "full: the nine seeds are next, 2/10")
  check(st.wait > 0 and select(2, R:Scan()) == "gap" and #env.who == 1, "a click before the gap is refused")
  runTimers(env.clock + 3)
  check(math.ceil(R:SweepWait()) == 3, "the button counts the gap down")
  runTimers(env.clock + 3)
  check(R:SweepWait() == 0, "the gap ran out")
  check(R:Scan() == true and env.who[2] == "60-60", "the next click asks the cap, the first seed")
  check(B.Compat._QuietWhoActive(), "the window opens again for it")

  -- A stray answer while ours is out: a level outside the slice.
  env.answer = players("Stray", 5, 12)
  fire("WHO_LIST_UPDATE")
  check(R._scanBusy and B.Compat._QuietWhoActive() and #R:GetResults() == 50, "a stray answer is ignored, ours still out")

  -- The player's own /who, inside the band, while ours is out: its answer is not taken for ours, and ours is asked again.
  C_FriendList.SendWho("60-60")
  env.answer = players("Manual", 3, 60)
  fire("WHO_LIST_UPDATE")
  check(#R:GetResults() == 50 and not R._scanBusy and not B.Compat._QuietWhoActive(),
    "a manual /who inside the band is not absorbed; the window shut")
  check(R._sweep.queue[1].lmin == 60 and R._sweep.queue[1].lmax == 60 and R:SweepStatus().k == 2, "the slice comes again")
  check(select(2, R:Scan()) == "gap", "and the gap runs from the player's /who too")
  runTimers(env.clock + 6)
  check(R:Scan() == true and env.who[#env.who] == "60-60", "asked again")
  -- Another addon's /who through Compat (the roster's Who) is someone else's too.
  B.Compat.SendWho("x-Bob")
  env.answer = players("Bob", 1, 60)
  fire("WHO_LIST_UPDATE")
  check(#R:GetResults() == 50 and not R._scanBusy and R._sweep.queue[1].lmin == 60, "the roster's Who is not absorbed either")
  runTimers(env.clock + 6)
  check(R:Scan() == true and env.who[#env.who] == "60-60", "asked again")

  -- The server's "too fast": the gap doubles and the same slice comes next.
  fire("UI_ERROR_MESSAGE", 3, ERR_GENERIC_THROTTLE)
  check(not R._scanBusy and not B.Compat._QuietWhoActive(), "the refused /who is over, the window shut")
  check(R._whoGap == 12 and R._sweep.queue[1].lmin == 60 and R._sweep.queue[1].lmax == 60, "the gap doubled, the slice kept")
  runTimers(env.clock + 7)
  check(select(2, R:Scan()) == "gap", "6 s is not enough any more")
  runTimers(env.clock + 5)
  check(R:Scan() == true and env.who[#env.who] == "60-60", "the same slice again, after 12 s")
  -- Answered full again: a seed's children go behind the other seeds, so every seed is asked once.
  env.answer = players("C", 49, 60, { zone = "Thunder Bluff" })
  for _, w in ipairs(env.answer) do w.raceStr = "Tauren" end
  fire("WHO_LIST_UPDATE")
  check(R._whoGap == 6, "an answer halves the gap back")
  local q = R._sweep.queue
  check(#q == 16 and q[1].lmin == 59 and q[1].seed and q[9].lmin == 60 and q[9].class == "WARRIOR"
    and q[10].class == "HUNTER", "the seed's classes wait behind the eight seeds left")
  check(#R:GetResults() == 50 + 49, "merged")

  -- Under a seed, depth first: a class full at one level splits by race, at the front; the races seen first.
  for i, sl in ipairs(q) do
    if sl.class == "MAGE" then table.insert(q, 1, table.remove(q, i)); break end   -- the mage child to the front
  end
  check(q[1].class == "MAGE", "the mage slice is next")
  runTimers(env.clock + 6)
  check(R:Scan() == true and env.who[#env.who] == '60-60 c-"Mage"', "asked by class")
  env.answer = players("M", 50, 60, { class = "MAGE" })
  for _, w in ipairs(env.answer) do w.raceStr = "Undead" end
  fire("WHO_LIST_UPDATE")
  check(q[1].race == "Tauren" and q[2].race == "Undead" and q[3].race == "Orc" and q[4].race == "Troll" and q[5].seed,
    "its races go first, the ones the answers named first, then the seeds")
  -- A race slice: an answer of another race is someone else's; /who's part match is ours.
  runTimers(env.clock + 6)
  check(R:Scan() == true and env.who[#env.who] == '60-60 c-"Mage" r-"Tauren"', "asked by race")
  env.answer = players("T", 3, 60, { class = "MAGE" })
  for _, w in ipairs(env.answer) do w.raceStr = "Troll" end
  fire("WHO_LIST_UPDATE")
  check(R._scanBusy, "another race's answer is a stray")
  for _, w in ipairs(env.answer) do w.raceStr = "Tauren" end
  fire("WHO_LIST_UPDATE")
  check(not R._scanBusy, "the race's is ours")
  check(R:_IsStray({ { level = 70, class = "MAGE", race = "Mag'har Orc" } }, { lmin = 70, lmax = 70, race = "Orc" }) == false
    and R:_IsStray({ { level = 70, zone = "Shattrath" } }, { lmin = 70, lmax = 70, zone = "Nagrand" }) == true,
    "race and zone match by a part, as /who does")

  -- The throttle doubling stops at 30.
  for _ = 1, 5 do
    runTimers(env.clock + 31)
    R:Scan()
    fire("UI_ERROR_MESSAGE", ERR_GENERIC_THROTTLE)
  end
  check(R._whoGap == 30, "the gap stops at 30 s")
  -- The timeout: no answer at all.
  local k = R:SweepStatus().k
  runTimers(env.clock + 31)
  check(R:Scan() == true and B.Compat._QuietWhoActive(), "sent")
  runTimers(env.clock + 6)
  check(not R._scanBusy and not B.Compat._QuietWhoActive(), "the timeout shuts the quiet window")
  check(R:SweepStatus().k == k + 1, "and counts the slice")
  -- A new sweep does not wait out the old doubled gap.
  R:StopSweep("restart")
  check(R:SweepStatus().done == "restart" and R._whoGap == 6, "ended: the gap is back to 6")
  runTimers(env.clock + 6)
  check(R:Scan() == true and env.who[#env.who] == "1-60", "a new sweep's first click after 6 s")
  check(not env.timerSends, "no timer ever sent a /who")
  _G.LFGWhoListFrame = nil
end

-- ── The budget ──────────────────────────────────────────────────────────
do
  local _, R = load("anniversary")
  local n = 0
  -- One click, answered by `answer` (its class set to the slice's), or full when no answer is given.
  local function step(answer)
    runTimers(env.clock + 30)
    local ok = R:Scan()
    if ok then
      n = n + 1
      local sl = R._sweep.inFlight
      answer = answer or players("F" .. n .. "x", 50, sl.lmax, { total = 500 })
      if sl.class then for _, w in ipairs(answer) do w.filename = sl.class end end
      env.answer = answer
      fire("WHO_LIST_UPDATE")
    end
    return ok
  end
  -- Every slice full, a budget of 13: the whole range and every one of the ten seeds are asked before any goes deeper.
  R.SWEEP.maxQueries, R.SWEEP.targetUnguilded = 13, 10000
  for _ = 1, 13 do step() end
  check(R:SweepStatus().done == "queries", "maxQueries stops the sweep")
  local asked = {}
  for _, q in ipairs(env.who) do asked[q] = true end
  for _, s in ipairs(R:_SeedSlices(1, 70, 70)) do
    check(asked[s.lmin .. "-" .. s.lmax], "the seed " .. s.lmin .. "-" .. s.lmax .. " was asked")
  end
  check(env.printed[#env.printed]:find("slices not asked", 1, true), "and the end says how many slices were not asked")
  check(R:SweepStatus().notAsked > 0, "the panel can say it too")
  -- A click then starts a new sweep.
  check(step(players("D", 2, 70)) and #R:GetResults() == 2, "the next click starts over")
  check(R:SweepStatus().done == "done", "a whole range that is not full is one click, as before")
  check(env.printed[#env.printed]:find("Scan finished", 1, true), "it says so")

  _, R = load("anniversary")
  R.SWEEP.targetUnguilded = 60
  step()
  step()
  check(R:SweepStatus().done == "target", "enough candidates stops it")

  _, R = load("anniversary")
  step()
  env.clock = env.clock + 601
  check(select(2, R:Scan()) == "time" and R:SweepStatus().done == "time", "so does the time")

  -- Closing the panel pauses: its time stops, and the next click goes on with the same sweep.
  _, R = load("anniversary")
  step()
  R:PauseSweep()
  check(R:SweepStatus().paused and not R:SweepStatus().done, "the panel closed: paused, not ended")
  env.clock = env.clock + 3600
  R:ResumeSweep()
  local before = #env.who
  check(step() and #env.who == before + 1 and env.who[#env.who] == "70-70" and #R:GetResults() == 100,
    "reopened, the click goes on with the next slice, the hour shut away not counted")
  -- A changed filter starts over.
  GuildOS.db.recruitScanner.maxLevel = 65
  R:FiltersChanged()
  check(R:SweepStatus().done == "filters", "a changed filter ends the sweep")
  check(step(players("E", 2, 65)) and env.who[#env.who] == "1-65" and #R:GetResults() == 2, "the next click starts over")

  -- A slice still full at the deepest split is truncated.
  _, R = load("anniversary")
  GuildOS.db.recruitScanner.minLevel, GuildOS.db.recruitScanner.maxLevel = 70, 70
  GuildOS.db.recruitScanner.classes = { MAGE = true }
  runTimers(env.clock + 30)
  R:Scan()
  check(env.who[#env.who] == '70-70 c-"Mage"', "the class the scanner picked is in every slice")
  R._sweep.queue = {}
  R._sweep.inFlight.race, R._sweep.inFlight.zone = "Orc", "Shattrath"
  env.answer = players("M", 50, 70, { zone = "Shattrath" })
  fire("WHO_LIST_UPDATE")
  check(R:SweepStatus().truncated == 1, "full with nothing left to split by: truncated")
  check(not env.timerSends, "no timer ever sent a /who")
end

-- ── A /who that throws does not leave the scanner busy ─────────────────
do
  local B, R = load("forever")
  local realSend = C_FriendList.SendWho
  C_FriendList.SendWho = function() error("boom") end
  check(R:Scan() == true, "the click went through")
  check(not R._scanBusy and not B.Compat._QuietWhoActive(), "a /who that throws: not busy, the window shut")
  check(R._sweep.queue[1] ~= nil, "and the slice waits for the next click")
  C_FriendList.SendWho = realSend
  runTimers(env.clock + 7)
  check(not R._scanBusy, "the timeout after it changes nothing")
end

-- ── The source ──────────────────────────────────────────────────────────
local src = assert(io.open(ADDON .. "/Modules/RecruitScanner.lua", "rb")):read("*a")
check(not src:find("GetNumWhoResults()", 1, true), "the scanner reads both counts through Compat.NumWhoResults")
check(src:find("Next slice (%d/%d)", 1, true) and src:find("Wait %ds", 1, true), "the button says the slice and the wait")

print(("recruit-scanner-slices: %d checks passed"):format(checks))
