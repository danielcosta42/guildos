-- The SavedVariables of a big guild, key by key, and the /reload's own frame (2.16.0-perf3).
--
-- The maintainer's client (a guild of ~960 on WoW: Forever) showed one GuildOS frame of ~2.5 s around a /reload in an
-- addon profiler, while /gos debug spikes had every handler under 19 ms, "boot files" 178.5 ms, "boot SavedVariables"
-- 45.2 ms and the logout's export 0 ms; GuildOS.lua in SavedVariables was 4.25 MB. This runs tools/login-spike.lua's
-- two processes (a guild of LOGIN_N, default 1000, with months of data, then the login, the warm-up of the companion's
-- export and the logout), writes GuildOSDB out the way the client does (tabs, ["key"] = value,), and reports:
--   * the file's size and each key's (the account's keys, the guild's database key by key), and how long reading it
--     back takes here (loadstring and run, the client's own reading's proxy: "boot SavedVariables" in game);
-- and holds:
--   * one companion export in the file: __companion and the guild's entry in __companionByGuild (what the two
--     companions read, the same export), __companionPieces only fingerprints;
--   * /gos debug spikes typed in the session before starts at ADDON_LOADED (GuildOSDB.__spikesArm): the load's steps
--     with the Lua heap at each, the timers GuildOS files start from C_Timer directly timed under their file, the
--     calls that allocated most, and `off` disarms it;
--   * /gos debug svsize measures a key a frame and lists the biggest.
--
--   luajit -e 'ADDON="."' tools/sv-size.lua
--   SVSIZE_TOP=n: keys listed (default 25); SVSIZE_KEEP=1: keep the files written; LOGIN_N: the guild's size
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
local PHASE = os.getenv("SVSIZE_PHASE")
local TOP = tonumber(os.getenv("SVSIZE_TOP") or "") or 25

-- The client's writer, near enough: a tab an indent level, ["key"] = value, a line each.
local function write(path, root)
  local out = {}
  local function dump(v, ind)
    local t = type(v)
    if t == "string" then out[#out + 1] = string.format("%q", v)
    elseif t == "number" then
      out[#out + 1] = (v == math.floor(v) and v < 2^53 and v > -2^53) and string.format("%d", v) or string.format("%.17g", v)
    elseif t == "boolean" then out[#out + 1] = tostring(v)
    elseif t == "table" then
      out[#out + 1] = "{\n"
      for k, x in pairs(v) do
        local tk, tx = type(k), type(x)
        if (tk == "string" or tk == "number" or tk == "boolean")
           and (tx == "string" or tx == "number" or tx == "boolean" or tx == "table") then
          out[#out + 1] = ind .. "\t["
          dump(k, "")
          out[#out + 1] = "] = "
          dump(x, ind .. "\t")
          out[#out + 1] = ",\n"
        end
      end
      out[#out + 1] = ind .. "}"
    else out[#out + 1] = "nil" end
  end
  out[#out + 1] = "GuildOSDB = "
  dump(root, "")
  out[#out + 1] = "\n"
  local f = assert(io.open(path, "w"))
  f:write(table.concat(out))
  f:close()
end

-- Bytes a value takes as written above at indent `depth`, and how many tables.
local function sizeOf(v, depth)
  local t = type(v)
  if t == "string" then return #string.format("%q", v), 0 end
  if t ~= "table" then return #tostring(v), 0 end
  local n, tabs = 2 + depth, 1
  for k, x in pairs(v) do
    local a = sizeOf(k, 0)
    local b, c = sizeOf(x, depth + 1)
    n, tabs = n + depth + 1 + a + 5 + b + 2, tabs + c
  end
  return n, tabs
end

local function report(path)
  local src = assert(io.open(path)):read("*a")
  GuildOSDB = nil
  local t0 = os.clock()
  assert(loadstring(src))()
  local ms = (os.clock() - t0) * 1000
  local _, tables = sizeOf(GuildOSDB, 0)
  print(string.format("sv-size: %s: %.0f KB, %d tables, read back in %.0f ms here (%s)", path:match("[^/]+$"),
    #src / 1024, tables, ms, jit and "luajit" or _VERSION))
  local rows = {}
  for k, v in pairs(GuildOSDB) do
    if type(v) == "table" and type(k) == "string" and k:find("-", 1, true) and v.settings then
      for k2, v2 in pairs(v) do
        local b, c = sizeOf(v2, 2)
        rows[#rows + 1] = { "[" .. k .. "]." .. tostring(k2), b, c }
      end
    else
      local b, c = sizeOf(v, 1)
      rows[#rows + 1] = { tostring(k), b, c }
    end
  end
  table.sort(rows, function(a, b) return a[2] > b[2] end)
  for i = 1, math.min(TOP, #rows) do
    print(string.format("  %8.1f KB %7d tables  %s", rows[i][2] / 1024, rows[i][3], rows[i][1]))
  end
  return #src, GuildOSDB
end

-- ── The driver: login-spike's build, then its login through this file ──
if not PHASE then
  local exe, i = nil, -1
  while arg and arg[i] do exe = arg[i]; i = i - 1 end
  exe = exe or "luajit"
  local script = (arg and arg[0]) or (ADDON .. "/tools/sv-size.lua")
  local built, after = os.tmpname(), os.tmpname()
  local function run(env, file)
    local cmd = string.format("%s %s -e 'ADDON=%q' %s 2>&1; echo \"__exit $?\"", env, exe, ADDON, file)
    local p = assert(io.popen(cmd))
    local code
    for line in p:lines() do
      local c = line:match("^__exit (%d+)$")
      if c then code = c elseif line:match("^sv%-size") or line:match("FAIL") then
        print(line)
        -- On stderr too: CI keeps only the stderr of each tools/*.lua (#614), so its log names the check.
        if line:match("FAIL") then io.stderr:write(line .. "\n") end
      end
    end
    p:close()
    return code == "0"
  end
  -- No Guild OS file takes LibDeflate by the shared name (another addon's copy may own it): its own, always.
  local shared = {}
  for line in io.lines(ADDON .. "/GuildOS.toc") do
    local f = line:gsub("\r", ""):gsub("\\", "/")
    if f:match("%.lua$") and not f:match("^#") and not f:match("^Libs/") then
      local src = io.open(ADDON .. "/" .. f) and io.open(ADDON .. "/" .. f):read("*a") or ""
      if src:find('LibStub%(%s*"LibDeflate"') or src:find("GetLibrary%(%s*\"LibDeflate\"") then shared[#shared + 1] = f end
    end
  end
  if #shared > 0 then
    local msg = "sv-size: FAIL: LibDeflate by the shared name in " .. table.concat(shared, ", ")
    print(msg); io.stderr:write(msg .. "\n"); os.exit(1)
  end
  local ok = run(string.format("LOGIN_PHASE=build LOGIN_SV=%q", built), ADDON .. "/tools/login-spike.lua")
  if ok then
    report(built)
    -- /gos debug spikes typed in that session: armed for this load.
    local f = assert(io.open(built, "a"))
    f:write("GuildOSDB.__spikesArm = true\n")
    f:close()
    ok = run(string.format("SVSIZE_PHASE=login LOGIN_PHASE=login LOGIN_SV=%q SVSIZE_OUT=%q", built, after), script)
  end
  if ok then
    local bytes, db = report(after)
    local function check(cond, what)
      if not cond then print("sv-size: FAIL: " .. what); io.stderr:write("sv-size: FAIL: " .. what .. "\n"); ok = false end
    end
    local text, map = db.__companion, db.__companionByGuild
    check(type(text) == "string" and #text > 0, "the logout wrote the companion's export")
    local copies, same = 0, false
    for _, e in pairs(type(map) == "table" and map or {}) do
      copies = copies + 1
      if type(e) == "table" and type(text) == "string" and e.body == text:sub(#"GOSCOMP1:" + 1) then same = true end
    end
    check(copies == 1 and same, "one export: __companion and its guild's entry are the same, no other copy (" .. copies .. ")")
    check(type(db.__companionPieces) ~= "string" or #db.__companionPieces < 16 * 1024, "the export's pieces are fingerprints only")
    check(bytes < 12 * 1024 * 1024, string.format("the file of a guild of 1000 stays under 12 MB: %.1f MB", bytes / 1048576))
  end
  if os.getenv("SVSIZE_KEEP") then print("sv-size: kept " .. built .. " and " .. after)
  else os.remove(built); os.remove(after) end
  print("sv-size: " .. (ok and "ok" or "failed"))
  os.exit(ok and 0 or 1)
end

-- ── The login (login-spike's), its harness caught, and this file's checks at its end ──
-- Another addon loaded before Guild OS with the official LibDeflate 1.0.2 (WeakAuras, Details!...): the same minor
-- as Guild OS's copy, without its additions. Under the shared name it kept it, and Guild OS's export compressed with
-- it in one frame (2.16.2-perf5). Theirs answers nothing Guild OS may call.
local theirs
function ALLOC_AFTER_FILE(f)
  if f == "Libs/LibStub.lua" then theirs = LibStub:NewLibrary("LibDeflate", 3) end
end
local H
setmetatable(_G, { __newindex = function(t, k, v)
  if k == "ALLOC_HARNESS" and type(v) == "function" then
    local inner = v
    v = function(h) H = h; return inner(h) end
  end
  rawset(t, k, v)
end })

local realExit = os.exit
os.exit = function(code)
  os.exit = realExit
  setmetatable(_G, nil)
  if code ~= 0 or not H then return realExit(code) end
  local failed = false
  local function check(cond, what)
    if cond then return end
    print("sv-size: FAIL: " .. what)
    failed = true
  end
  local ours = LibStub("GuildOS-LibDeflate", true)
  check(LibStub("LibDeflate") == theirs and ours ~= theirs and ours and ours.CompressDeflateOpen ~= nil,
    "Guild OS's LibDeflate is its own, whatever another addon registered first under the shared name")
  local S = GuildOS.Spikes
  check(S.active and S.atLoad, "/gos debug spikes, typed the session before, started at ADDON_LOADED")
  local want = { "start", "files", "SavedVariables", "to PLAYER_LOGIN (every addon)", "PLAYER_LOGIN",
    "to PLAYER_ENTERING_WORLD", "PLAYER_ENTERING_WORLD", "first frame drawn" }
  local marks = S:Marks()
  for i, label in ipairs(want) do
    check(marks[i] and marks[i][1] == label and type(marks[i][3]) == "number", "the load's step " .. i .. " is " .. label)
  end
  -- A timer a GuildOS file starts from C_Timer directly: timed under its file, and what it allocated kept. The stub's
  -- debugstack says nothing; the client's names the file, as this one does.
  debugstack = function(level)
    local info = debug.getinfo((level or 1) + 1, "S")
    return info and info.short_src or ""
  end
  -- The recorder keeps only its KEEP slowest calls: the login's own (30-40 ms on a busy runner) could push this
  -- file's timers out of the list and fail the checks by timing alone (#614 follow-up). They are set aside while the
  -- checks run, on an empty list, and noted back after.
  local held, heldAlloc = {}, {}
  for _, r in ipairs(S:Top()) do held[#held + 1] = r end
  for _, r in ipairs(S:AllocTop()) do heldAlloc[#heldAlloc + 1] = r end
  S:Reset()
  local keep
  GuildOS.Timer.After(0, function()
    local t0 = os.clock()
    keep = {}
    collectgarbage("stop")   -- a collection inside the call hides what it allocated (Spikes says so); none here
    for i = 1, 200000 do keep[i] = { i } end
    collectgarbage("restart")
    while os.clock() - t0 < 0.03 do end
  end)
  H.simSecond(H.SC.idle)
  local timed, alloc = false, false
  for _, r in ipairs(S:Top()) do if r[2] == "timer tools/sv-size" then timed = true end end
  for _, r in ipairs(S:AllocTop()) do if r[2] == "timer tools/sv-size" then alloc = true end end
  check(keep and timed, "a direct C_Timer callback is timed under the file that started it")
  check(alloc, "the calls that allocated most are kept, with what they allocated")
  S:Reset()
  -- A timer started by a tail call from a timed one (`return C_Timer.After(0, step)`, the export's warm-up does):
  -- named by the file of the call that started it, never this recorder's.
  local tailRan
  GuildOS.Timer.After(0, function()
    return GuildOS.Timer.After(0, function()
      local t0 = os.clock()
      while os.clock() - t0 < 0.04 do end
      tailRan = true
    end)
  end)
  H.simSecond(H.SC.idle)
  -- Every timer the list holds now is one of the two above (the outer one too, when the runner made it 1 ms or more):
  -- each named by this file, whatever each took.
  local tailName, timers = nil, 0
  for _, r in ipairs(S:Top()) do
    if r[2]:match("^timer ") then
      timers = timers + 1
      if r[2] ~= "timer tools/sv-size" or not tailName then tailName = r[2] end
    end
  end
  check(tailRan and timers > 0 and tailName == "timer tools/sv-size",
    "a timer started by a tail call is named by its file: " .. tostring(tailName))
  -- The login's calls back in the list as they were, for the report below.
  S:Reset()
  for i, r in ipairs(held) do S:Top()[i] = r end
  for i, r in ipairs(heldAlloc) do S:AllocTop()[i] = r end
  -- The export's warm-up (2.16.1-perf4: a step of 2.6 s and 146 MB on the maintainer's client): with a part of the
  -- export far bigger than the build's data (a field of 200,000 values), no step over WARM_MS by much.
  local CE = GuildOS.Companion
  -- The game's calendar at its caps (CalendarSnapshot: 40 events, 200 answers each), and a warm-up as it runs in
  -- play: no step over 20 ms.
  local now = GetServerTime()
  local cal = { at = now, events = {} }
  for e = 1, GuildOS.CalendarSnapshot.EVENTS_MAX do
    local rsvps = {}
    for r = 1, GuildOS.CalendarSnapshot.INVITES_MAX do
      rsvps[r] = { name = "Member" .. (e * 7 + r) .. "-Forever", status = (r % 3 == 0) and "tentative" or "accepted", role = "dps" }
    end
    cal.events["e" .. e] = { key = "e" .. e, eventId = tostring(e), title = "Raid night " .. e, startsAt = now + e * 43200,
      calendarType = "GUILD_EVENT", guildEvent = true, eventType = 1, description = string.rep("Bring flasks. ", 30),
      creator = "Member2", detailsAt = now, rsvps = rsvps }
  end
  GuildOS.db.gameCalendar = cal
  local function warmOnce()
    CE.stats.warmMaxMs, CE.stats.warmMaxAt = 0, nil
    CE:MarkChanged()
    CE._StartWarm()
    local runs, frames = CE.stats.warmRuns, 0
    while frames < 20000 and CE.stats.warmRuns == runs do H.stepFrame(); frames = frames + 1 end
    return frames
  end
  -- The longest step is one CPU-time sample: a collection or a busy CI runner can land in any one warm-up
  -- (#614). The best of three is held to the limit: a step that is really too long is long in all three.
  local frames, bestMs, bestAt
  for _ = 1, 3 do
    CE._ForgetPieces()
    frames = warmOnce()
    if not bestMs or CE.stats.warmMaxMs < bestMs then bestMs, bestAt = CE.stats.warmMaxMs, CE.stats.warmMaxAt end
    if bestMs <= 20 then break end
  end
  print(string.format("sv-size: a warm-up with the game's calendar at its caps: %d frames, longest step %.1f ms (%s)",
    frames, bestMs, tostring(bestAt)))
  check(bestMs <= 20, string.format("no warm-up step over 20 ms, in the best of three warm-ups: %.1f (%s)", bestMs,
    tostring(bestAt)))
  local big = {}
  for i = 1, 2000 do
    local row = {}
    for j = 1, 100 do row["f" .. j] = i * j end
    big["k" .. i] = row
  end
  local rules = GuildOS.GuildRules
  local forExport = rules.ForExport
  rules.ForExport = function() return { text = big, at = 1 } end
  CE.stats.warmMaxMs, CE.stats.warmMaxAt = 0, nil
  CE._ForgetPieces()
  CE:MarkChanged()
  CE._StartWarm()
  local runs, frames = CE.stats.warmRuns, 0
  while frames < 20000 and CE.stats.warmRuns == runs do H.stepFrame(); frames = frames + 1 end
  print("sv-size: the warm-up took " .. frames .. " frames")
  rules.ForExport = forExport
  print(string.format("sv-size: the export's warm-up with a field of 200,000 values: longest step %.1f ms (%s)",
    CE.stats.warmMaxMs, tostring(CE.stats.warmMaxAt)))
  check(not CE._Warming(), "the warm-up finished")
  check(CE.stats.warmMaxMs < 100, string.format("no warm-up step over 100 ms: %.1f (%s)", CE.stats.warmMaxMs,
    tostring(CE.stats.warmMaxAt)))
  local lines = S:Lines()
  local hasLoad = false
  for _, l in ipairs(lines) do if l:find("load (Lua heap", 1, true) then hasLoad = true end end
  check(hasLoad, "/gos debug spikes says the load's steps")
  print("sv-size: /gos debug spikes after the login says:")
  for _, l in ipairs(lines) do print("sv-size:   " .. l) end
  S:Command("off")
  check(not S.active and GuildOSDB.__spikesArm == nil, "/gos debug spikes off stops it and disarms the next loads")
  -- /gos debug svsize: a key a frame, the biggest listed.
  local rows, frames
  local keys = 0
  for k, v in pairs(GuildOSDB) do
    if k == GuildOS.guildKey then for _ in pairs(v) do keys = keys + 1 end else keys = keys + 1 end
  end
  local printed = 0
  local print0 = GuildOS.Print
  GuildOS.Print = function(self, ...) printed = printed + 1; return print0(self, ...) end
  GuildOS:PrintSVSize(function(r) rows = r end)
  frames = 0
  while not rows and frames < keys + 200 do H.stepFrame(); frames = frames + 1 end
  GuildOS.Print = print0
  check(rows and #rows == keys, "/gos debug svsize measured every key: " .. tostring(rows and #rows) .. " of " .. keys)
  check(frames >= keys, "a key a frame: " .. frames .. " frames for " .. keys .. " keys")
  check(rows and rows[1] and rows[1][2] >= (rows[#rows] or rows[1])[2], "biggest first")
  check(printed >= math.min(GuildOS.SVSIZE_SHOWN, keys) + 1, "it lists the biggest")
  S:Command("off")
  write(os.getenv("SVSIZE_OUT"), GuildOSDB)
  return realExit(failed and 1 or 0)
end
dofile(ADDON .. "/tools/login-spike.lua")
