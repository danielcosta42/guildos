-- What Guild OS costs over a long session without a reload (the 2.9.15 launch pass). The maintainer's Addon Profiler
-- figures for 2.9.15 over 133 minutes of play: 0.115 ms a frame on average, 43.6 s in all, 9,429 frames over 1 ms,
-- 1,115 over 5, 495 over 10, 11 over 50, peak 73 ms. This runs the whole addon under tools/alloc-budget.lua's stubbed
-- WoW: Forever client (a guild of SESSION_N, default 500, a quarter online) through a session: the window closed in
-- town, a raid in combat with the window closed, then the window open on the Hall and the Members tab. It reports,
-- per trigger (a frame's OnUpdate, a timer, an event's handler, by its function's file:line), the CPU a minute,
-- the dispatches, the longest one and how many took over 1, 5 and 16 ms; per stretch the frames' average and the
-- worst frame (its timers and OnUpdates added up, and what they were). A tab's opening is the player's action: each
-- stretch on a tab starts ten seconds after it. Timers made during a frame run from the next one (alloc-budget.lua),
-- as the client's C_Timer.After(0).
-- A measuring harness first; the guard it holds: no single dispatch outside the login over SESSION_SPIKE_MS
-- (default 50, three frames lost), and the closed window's idle cost a frame under SESSION_IDLE_MS (default 0.02).
--
--   luajit -e 'ADDON="."' tools/session-perf.lua                       (the suite's run: 2 minutes a stretch)
--   SESSION_MINUTES=10 lua5.1 -e 'ADDON="."' tools/session-perf.lua    (the client's Lua: the numbers that matter)
--   SESSION_TOP=n: rows a stretch (default 12); SESSION_STRICT=1: the ms limits fail the run too (they only report)
--   SESSION_ROSTER_US=n: n microseconds of client time a roster line (GetGuildRosterInfo), which the stub has none of
--   SESSION_API=1: also the calls into the client a minute by trigger (widget methods, GetGuildRosterInfo): what the
--     stub answers at once costs the real client C time (layout, text measuring)
--   SESSION_PROFILE=1: also the addon's functions by sampled CPU (every 1000 VM instructions), self and inclusive
--
-- What a stub cannot model: the C side (layout, text, textures), every API answers at once; os.clock is this
-- machine's. Read the numbers as Lua work only, and relative to each other.
ADDON = ADDON or "."

local MINUTES = tonumber(os.getenv("SESSION_MINUTES") or "") or 2
local TOP = tonumber(os.getenv("SESSION_TOP") or "") or 12
-- Wall-clock limits only report unless SESSION_STRICT=1 (a CI runner's clock is no gate); the gate is what the stub
-- counts the same on every machine: the calls into the client and the OnUpdates run while the window is closed.
local STRICT = os.getenv("SESSION_STRICT") == "1"
local SPIKE_MS = tonumber(os.getenv("SESSION_SPIKE_MS") or "") or 50
local IDLE_MS = tonumber(os.getenv("SESSION_IDLE_MS") or "") or 0.02
local FPS = 60
local PROFILE = os.getenv("SESSION_PROFILE") == "1"   -- sampled CPU per function (self and inclusive), each stretch
local API = os.getenv("SESSION_API") == "1"           -- calls into the client (widget methods, roster reads), per trigger
local API_DETAIL = tonumber(os.getenv("SESSION_API_DETAIL") or "") or 5
-- The client's own time for a roster line (a C call answering 17 values, strings among them), which the stub
-- answers at once: SESSION_ROSTER_US=2 spends 2 microseconds a GetGuildRosterInfo call, to read the roster's reads
-- as the client pays them.
local ROSTER_US = tonumber(os.getenv("SESSION_ROSTER_US") or "") or 0

ALLOC_GUILD_N = tonumber(os.getenv("SESSION_N") or "") or 500
ALLOC_ONLINE = math.floor(ALLOC_GUILD_N / 4)
ALLOC_LABEL = true
ALLOC_MEASURE_LOGIN = true     -- every dispatch through run()'s timed branch (HIST is nil until a stretch)
ALLOC_TIME = {}

local HIST                       -- [key] = { n, ms, max, o1, o5, o16 }
-- A frame's own work (its timers and OnUpdates, at one clock reading) adds up: the worst frame. An event's dispatch
-- stands alone (the harness fires a second's events together; the client spreads them).
local FRAME_AT, FRAME_MS, FRAME_TOP, FRAME_TOPMS, WORST, WORST_AT = nil, 0, "-", 0, 0, "-"
local FRAME_PARTS, WORST_PARTS = {}, "-"
function ALLOC_TIME_HOOK(key, dt)
  if not HIST then return end
  local ms = dt * 1000
  if key:find("^timer") or key:find("^OnUpdate") then
    local now = GetTime()
    if now ~= FRAME_AT then FRAME_AT, FRAME_MS, FRAME_TOPMS, FRAME_PARTS = now, 0, 0, {} end
    FRAME_MS = FRAME_MS + ms
    FRAME_PARTS[#FRAME_PARTS + 1] = string.format("%s %.1f", key, ms)
    if ms > FRAME_TOPMS then FRAME_TOP, FRAME_TOPMS = key, ms end   -- the frame's biggest part names it
    if FRAME_MS > WORST then WORST, WORST_AT, WORST_PARTS = FRAME_MS, FRAME_TOP, table.concat(FRAME_PARTS, " + ") end
  end
  local h = HIST[key]
  if not h then h = { n = 0, ms = 0, max = 0, o1 = 0, o5 = 0, o16 = 0 }; HIST[key] = h end
  h.n, h.ms = h.n + 1, h.ms + ms
  if ms > h.max then h.max = ms end
  if ms > 1 then h.o1 = h.o1 + 1 end
  if ms > 5 then h.o5 = h.o5 + 1 end
  if ms > 16 then h.o16 = h.o16 + 1 end
end

function ALLOC_HARNESS(H)
  local clockNow = os.clock
  -- Tickers alive (not cancelled), by the file:line of their function: one left running is a cost every period.
  local LIVE = setmetatable({}, { __mode = "k" })
  local rawTicker = C_Timer.NewTicker
  C_Timer.NewTicker = function(d, fn, n)
    local o = rawTicker(d, fn, n)
    local i = debug.getinfo(fn, "S")
    LIVE[o] = { where = (i.short_src:gsub("^.*launch%-perf/", ""):gsub("^%./", "")) .. ":" .. (i.linedefined or 0), every = d, n = n }
    return o
  end
  -- Calls into the client by trigger (SESSION_API=1): the widgets' methods through their shared metatable, and the
  -- roster's reads.
  local APIN, APIWHAT = {}, {}
  do   -- counted always (the gate); listed with SESSION_API=1
    local mt = getmetatable(CreateFrame("Frame"))
    local rawIndex = mt.__index
    local wrapped = {}
    mt.__index = function(t, k)
      local m = rawIndex(t, k)
      if type(m) ~= "function" then return m end
      -- by name: the stub answers every method it does not model with the same no-op
      local slot = wrapped[k]
      local w = slot and slot.m == m and slot.w
      if not w then
        w = function(...)
          if HIST then
            local c = CURRENT or "<harness>"
            APIN[c] = (APIN[c] or 0) + 1
            local per = APIWHAT[c]
            if not per then per = {}; APIWHAT[c] = per end
            per[k] = (per[k] or 0) + 1
          end
          return m(...)
        end
        wrapped[k] = { m = m, w = w }
      end
      return w
    end
    local rawRoster = GetGuildRosterInfo
    GetGuildRosterInfo = function(...)
      if HIST then
        local c = CURRENT or "<harness>"
        APIN[c] = (APIN[c] or 0) + 1
        local per = APIWHAT[c]
        if not per then per = {}; APIWHAT[c] = per end
        per.GetGuildRosterInfo = (per.GetGuildRosterInfo or 0) + 1
        -- and who read it (the function that called, file:line), under "roster@"
        local i = debug.getinfo(2, "S")
        local who = "roster@" .. ((i and i.short_src or "?"):gsub("^.*launch%-perf/", ""):gsub("^%./", "")) .. ":" .. (i and i.linedefined or 0)
        per[who] = (per[who] or 0) + 1
      end
      return rawRoster(...)
    end
  end
  if ROSTER_US > 0 then
    local raw, clock = GetGuildRosterInfo, os.clock
    GetGuildRosterInfo = function(...)
      local stop = clock() + ROSTER_US / 1e6
      while clock() < stop do end
      return raw(...)
    end
  end
  local function liveTickers()
    local by = {}
    for o, t in pairs(LIVE) do
      if not o:IsCancelled() and not t.n then by[t.where] = (by[t.where] or 0) + 1 end
    end
    local list = {}
    for k, v in pairs(by) do list[#list + 1] = string.format("%s x%d", k, v) end
    table.sort(list)
    return table.concat(list, ", ")
  end
  local failed = false
  local function guard(cond, what)
    if cond then return end
    print("session-perf: " .. (STRICT and "FAIL: " or "over: ") .. what)
    failed = failed or STRICT
  end

  -- One stretch: `minutes` of the scenario, every dispatch timed; the frames' own CPU (timers and OnUpdates) apart
  -- from the second's events.
  local function stretch(name, sc, minutes)
    HIST = {}
    WORST, WORST_AT, FRAME_AT, WORST_PARTS = 0, "-", nil, "-"
    local eventsMs = 0
    local SELF, INCL, samples = {}, {}, 0
    local hook
    if PROFILE then
      local getinfo, keyOf = debug.getinfo, {}
      local seen = {}
      hook = function()
        samples = samples + 1
        local level, first = 2, true
        for k in pairs(seen) do seen[k] = nil end
        while true do
          local i = getinfo(level, "Sf")
          if not i then break end
          local k = i.func and keyOf[i.func]
          if k == nil then
            local src = i.short_src or "?"
            if i.what ~= "Lua" or src:find("tools/") then k = false
            else k = (src:gsub("^.*launch%-perf/", ""):gsub("^%./", "")) .. ":" .. (i.linedefined or 0) end
            if i.func then keyOf[i.func] = k end
          end
          if k then
            if first then SELF[k] = (SELF[k] or 0) + 1; first = false end
            if not seen[k] then seen[k] = true; INCL[k] = (INCL[k] or 0) + 1 end
          end
          level = level + 1
        end
      end
    end
    for _ = 1, minutes * 60 do
      local t0 = clockNow()
      if hook then debug.sethook(hook, "", 1000) end
      H.simSecond(sc)
      if hook then debug.sethook() end
      eventsMs = eventsMs + (clockNow() - t0) * 1000
    end
    local rows, total, maxAll, maxWhat = {}, 0, 0, "-"
    local o1, o5, o16 = 0, 0, 0
    for k, h in pairs(HIST) do
      rows[#rows + 1] = { k = k, h = h }
      total = total + h.ms
      o1, o5, o16 = o1 + h.o1, o5 + h.o5, o16 + h.o16
      if h.max > maxAll then maxAll, maxWhat = h.max, k end
    end
    table.sort(rows, function(a, b) return a.h.ms > b.h.ms end)
    local simFrames = minutes * 60 * FPS
    -- the addon's own dispatches; the run's whole time (the harness's stub and driver too) apart
    print(string.format("== %s: %d min: the addon %.1f ms a minute (%.4f ms a frame; run %.1f), longest dispatch %.2f ms (%s), worst frame of timers and OnUpdates %.2f ms (%s), over 1/5/16 ms: %d/%d/%d",
      name, minutes, total / minutes, total / simFrames, eventsMs / minutes, maxAll, maxWhat, WORST, WORST_AT, o1, o5, o16))
    print("   worst frame: " .. WORST_PARTS)
    print("   tickers running: " .. liveTickers())
    print("     ms/min    calls/min    max ms  >1ms >5ms >16ms  trigger")
    for i = 1, math.min(TOP, #rows) do
      local r = rows[i]
      print(string.format("  %9.2f  %10.1f  %8.2f  %4d %4d %5d  %s", r.h.ms / minutes, r.h.n / minutes, r.h.max,
        r.h.o1, r.h.o5, r.h.o16, r.k))
    end
    local calls = 0
    for _, v in pairs(APIN) do calls = calls + v end
    local onUpdates = 0
    for k, h in pairs(HIST) do if k:find("^OnUpdate") then onUpdates = onUpdates + h.n end end
    if API then
      local list = {}
      for k, v in pairs(APIN) do list[#list + 1] = { k, v } end
      table.sort(list, function(a, b) return a[2] > b[2] end)
      print("   client calls a minute, by trigger:")
      for i = 1, math.min(TOP, #list) do
        local per, top = APIWHAT[list[i][1]], {}
        for m, n in pairs(per) do top[#top + 1] = { m, n } end
        table.sort(top, function(a, b) return a[2] > b[2] end)
        local s2 = {}
        for j = 1, math.min(API_DETAIL, #top) do s2[j] = top[j][1] .. " " .. math.floor(top[j][2] / minutes) end
        print(string.format("  %9.0f  %s  (%s)", list[i][2] / minutes, list[i][1], table.concat(s2, ", ")))
      end
    end
    for k in pairs(APIN) do APIN[k] = nil; APIWHAT[k] = nil end
    if PROFILE and samples > 0 then
      for _, pair in ipairs({ { "self", SELF }, { "inclusive", INCL } }) do
        local list = {}
        for k, v in pairs(pair[2]) do list[#list + 1] = { k, v } end
        table.sort(list, function(a, b) return a[2] > b[2] end)
        print(string.format("   sampled %s, %% of %d samples:", pair[1], samples))
        for i = 1, math.min(TOP * 2, #list) do print(string.format("  %6.2f%%  %s", 100 * list[i][2] / samples, list[i][1])) end
      end
    end
    HIST = nil
    print(string.format("   client calls %d a minute, OnUpdates run %d a minute", calls / minutes, onUpdates / minutes))
    return { calls = calls / minutes, onUpdates = onUpdates / minutes, perFrame = total / simFrames, max = math.max(maxAll, WORST), maxWhat = WORST > maxAll and ("frame of " .. WORST_AT) or maxWhat }
  end

  -- /gos debug spikes (Core/Spikes.lua) on for the whole run: what it adds is counted in every stretch below.
  local SP = GuildOS.Spikes
  SP:Command()
  local closed = stretch("idle, window closed", H.SC.idle, MINUTES)
  -- the raid in combat, the window closed (goActive opens it on the Hall: closed again before the count)
  pcall(H.goActive)
  local function closeWindow() if GuildOS.RosterFrame then GuildOS.RosterFrame:Hide() end end
  closeWindow()
  local raidClosed = stretch("raid in combat, window closed", H.SC.active, MINUTES)
  -- Opening a tab is the player's action, its frames are not counted: ten seconds after it.
  local function settle() for _ = 1, 10 do H.simSecond(H.SC.active) end end
  local okHall = pcall(GuildOS.UI.OpenWindow, GuildOS.UI, "home")
  settle()
  local hall = okHall and stretch("raid in combat, window on the Hall", H.SC.active, MINUTES)
  local okRoster = pcall(GuildOS.UI.OpenWindow, GuildOS.UI, "roster")
  settle()
  local roster = okRoster and stretch("raid in combat, window on the Members tab", H.SC.active, MINUTES)
  closeWindow()
  local after = stretch("idle, window closed after the Members tab", H.SC.idle, MINUTES)

  for _, s in ipairs({ closed, raidClosed, hall or closed, roster or closed, after }) do
    guard(s.max < SPIKE_MS, string.format("a dispatch took %.1f ms (%s), over %d", s.max, s.maxWhat, SPIKE_MS))
  end
  guard(after.perFrame < IDLE_MS, string.format("the window closed again costs %.3f ms a frame idle, over %.2f", after.perFrame, IDLE_MS))
  guard(closed.perFrame < IDLE_MS, string.format("the closed window costs %.3f ms a frame idle, over %.2f", closed.perFrame, IDLE_MS))
  -- The deterministic gate: what the stub counts, the same on any machine. Budgets a minute, for a guild of 500
  -- (scaled with its size), with room over what this build makes (about 600 idle and 5,300 in the raid, window closed;
  -- 2,500 and 12,000 before the 2.9.15 launch pass).
  local scale = ALLOC_GUILD_N / 500
  local function gate(cond, what)
    if cond then return end
    print("session-perf: FAIL: " .. what)
    failed = true
  end
  -- Closed again after the Members tab the player is still in the raid with Chat Tweaks on (about 3,400; 4,600 before).
  local IDLE_CALLS, RAID_CALLS, AFTER_CALLS = 1500 * scale, 8000 * scale, 4000 * scale
  gate(closed.calls <= IDLE_CALLS, string.format(
    "the closed window idle makes %d calls into the client a minute, budget %d", closed.calls, IDLE_CALLS))
  gate(after.calls <= AFTER_CALLS, string.format(
    "the window closed again makes %d calls into the client a minute, budget %d", after.calls, AFTER_CALLS))
  gate(raidClosed.calls <= RAID_CALLS, string.format(
    "the raid with the window closed makes %d calls into the client a minute, budget %d", raidClosed.calls, RAID_CALLS))
  gate(closed.onUpdates == 0 and raidClosed.onUpdates == 0 and after.onUpdates == 0, string.format(
    "OnUpdates run while the window is closed: %d / %d / %d a minute", closed.onUpdates, raidClosed.onUpdates, after.onUpdates))
  -- The recorder kept the slowest calls, slowest first, each named by its file and event or timer, and says them.
  local top = SP:Top()
  local lines = SP:Lines()
  print("session-perf: /gos debug spikes says:")
  for _, l in ipairs(lines) do print("  " .. l) end
  gate(#top > 0 and #top <= SP.KEEP and (#top < 2 or top[1][1] >= top[2][1]) and type(top[1][2]) == "string"
    and top[1][2]:find("%.lua") == nil and #lines > #top,
    "the spike recorder keeps at most five calls, slowest first, named by file and event or timer")
  local f, seen = CreateFrame("Frame"), false
  f:SetScript("OnEvent", function() seen = true end)
  SP:_Watch(f, "Test/Frame")
  f:GetScript("OnEvent")(f, "TEST_EVENT")
  gate(seen, "a watched frame's handler still runs")
  SP:Command("off")
  gate(not SP.active, "/gos debug spikes off stops it")
  local errs = H.errors()
  print(string.format("session-perf: %d handler errors under the stub", #errs))
  os.exit(failed and 1 or 0)
end

dofile(ADDON .. "/tools/alloc-budget.lua")
