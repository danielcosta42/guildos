-- The login of a big guild's officer after 2.9.16 (#518 and #519 live), in frames of at most FRAME_UNITS units of
-- work. The maintainer's profile of 2.9.16: twelve minutes, the steady cost down, and one GuildOS frame of 2,526 ms.
-- This runs the whole addon under tools/alloc-budget.lua's stubbed WoW: Forever client twice, in two processes:
--   1. the build: a guild of LOGIN_N (default 1000, a quarter online) played for a while, an officer's points with
--      LOGIN_OPS entries (default 3000: the op list, its buckets over 30 days, the log at its cap, the applied ops),
--      then the SavedVariables written out as the client writes them;
--   2. the login on them: ADDON_LOADED, PLAYER_LOGIN, PLAYER_ENTERING_WORLD, the first roster update, and the first
--      LOGIN_SECONDS (the deferred start-up work, the points' probe and the other officers' answers, played back).
-- It reports the slowest dispatches and, with LOGIN_PROFILE=1, the functions under the slowest one (sampled). It holds,
-- in work units (the same on every machine, not the clock):
--   * no payload over CommSystem.ASYNC_BYTES is compressed in the frame that sends it, no envelope over UNITS units is
--     serialized there (a unit: 1 KiB compressed, SER_ITEMS values serialized), and none of the outbound queue's frames
--     does more than CommSystem.UNITS units (the points' probe and snapshot, 40 to 90 KB here,
--     were compressed in one frame each);
--   * every message the login sent went out (the queue is empty at the end), and the snapshot reached the other
--     officers' clients as sent (played back, it decodes).
--
--   luajit -e 'ADDON="."' tools/login-spike.lua
--   LOGIN_REPORT=1 lua5.1 -e 'ADDON="."' tools/login-spike.lua      (the client's Lua, for the ms)
--   LOGIN_N, LOGIN_OPS, LOGIN_SECONDS: the sizes; LOGIN_INBOX=0: no inbox; LOGIN_GC=stop: the collector stopped
--   LOGIN_PROFILE=1 [LOGIN_PROFILE_KEY=<label>]: sampled functions under the slowest dispatches (or that one)
--   LOGIN_KEEP_SV=1: keep the SavedVariables the build wrote
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
local N = tonumber(os.getenv("LOGIN_N") or "") or 1000
local OPS = tonumber(os.getenv("LOGIN_OPS") or "") or 3000
local SECONDS = tonumber(os.getenv("LOGIN_SECONDS") or "") or 90
local REPORT = os.getenv("LOGIN_REPORT") == "1"
local PROFILE = os.getenv("LOGIN_PROFILE") == "1"
local PHASE = os.getenv("LOGIN_PHASE")
local SV = os.getenv("LOGIN_SV")
local INBOX = os.getenv("LOGIN_INBOX") ~= "0"   -- the companion's inbox (tools/inbox-perf.lua's, at its sizes), publishing on

-- ── The SavedVariables, written and read as Lua ─────────────────────────
local function dump(out, v, indent)
  local t = type(v)
  if t == "string" then out[#out + 1] = string.format("%q", v)
  elseif t == "number" then out[#out + 1] = (v == math.floor(v) and v < 2^53 and v > -2^53) and string.format("%d", v) or string.format("%.17g", v)
  elseif t == "boolean" then out[#out + 1] = tostring(v)
  elseif t == "table" then
    out[#out + 1] = "{\n"
    for k, x in pairs(v) do
      local tk, tx = type(k), type(x)
      if (tk == "string" or tk == "number" or tk == "boolean") and (tx == "string" or tx == "number" or tx == "boolean" or tx == "table") then
        out[#out + 1] = indent .. "["
        dump(out, k, "")
        out[#out + 1] = "]="
        dump(out, x, indent .. " ")
        out[#out + 1] = ",\n"
      end
    end
    out[#out + 1] = indent .. "}"
  else out[#out + 1] = "nil" end
end

-- ── The driver: the build, then the login, each in its own process ──────
if not PHASE then
  local exe, i = nil, -1
  while arg and arg[i] do exe = arg[i]; i = i - 1 end
  exe = exe or "luajit"
  local script = (arg and arg[0]) or (ADDON .. "/tools/login-spike.lua")
  local sv = os.tmpname()
  local function run(phase)
    local cmd = string.format("LOGIN_PHASE=%s LOGIN_SV=%q %s -e 'ADDON=%q' %s 2>&1; echo \"__exit $?\"", phase, sv, exe, ADDON, script)
    local p = assert(io.popen(cmd))
    local code
    for line in p:lines() do
      local c = line:match("^__exit (%d+)$")
      if c then code = c else print(line) end
    end
    p:close()
    return code == "0"
  end
  local ok = run("build") and run("login")
  if os.getenv("LOGIN_KEEP_SV") then print("login-spike: SavedVariables kept at " .. sv) else os.remove(sv) end
  os.exit(ok and 0 or 1)
end

ALLOC_GUILD_N, ALLOC_ONLINE = N, math.floor(N / 4)

if PHASE == "build" then
  function ALLOC_HARNESS(H)
    local P = GuildOS.Points
    -- the member history's first look and the roster passes: a few minutes of play
    for _ = 1, 120 do H.simSecond(H.SC.idle) end
    -- An officer's points: OPS entries over the last 30 days, the newest last, applied as an officer's own
    local now = GetServerTime()
    local pool = P:Pool()
    for i = 1, OPS do
      local t = now - math.floor((OPS - i) * (30 * 86400 - 3600) / OPS)
      local op = string.format("%X-%04X.%04X.%X", t, (i * 7919) % 0x10000, 0x1234 + i % 3, i)
      local key = "Member" .. (2 + i % (N - 1)) .. "-Forever"
      P:ApplyEntry({ key = GuildOS:LocalMemberKey(key), delta = (i % 5 == 0) and -30 or 10, reason = "Boss " .. (i % 12),
        author = "Officer" .. (i % 3), kind = (i % 5 == 0) and "item" or "award", ts = t, op = op,
        acct = "Officer" .. (i % 3) .. "|" .. i }, pool)
      P:MarkApplied(op, pool)
    end
    local k = pool.knownOps
    H.check(type(k) == "table" and #k.list > 0, "the build made the points' op list")
    local out = { "GuildOSDB=" }
    dump(out, GuildOSDB, "")
    out[#out + 1] = "\n"
    local f = assert(io.open(SV, "w"))
    f:write(table.concat(out))
    f:close()
    local buckets = 0
    for _ in pairs(k.buckets or {}) do buckets = buckets + 1 end
    print(string.format("login-spike: built a guild of %d, %d points entries (%d listed, %d buckets, %d log lines)", N, OPS,
      #k.list, buckets, #(pool.log or {})))
    os.exit(0)
  end
  dofile(ADDON .. "/tools/alloc-budget.lua")
  return
end

-- ── The login ───────────────────────────────────────────────────────────
ALLOC_MEASURE_LOGIN = true
ALLOC_LABEL = true
ALLOC_TIME = {}
local BOOT
local WORST = { ms = 0 }

-- tools/inbox-perf.lua's inbox builder, read from its file (one inbox for both harnesses).
local function inboxBuilder()
  local src = assert(io.open(ADDON .. "/tools/inbox-perf.lua")):read("*a")
  local a = src:find("local CLASSES = ", 1, true)
  local b = select(2, src:find("\n  return inbox, #ally %- 9\nend\n", a))
  assert(a and b, "tools/inbox-perf.lua's buildInbox")
  return assert(loadstring(src:sub(a, b) .. "\nreturn buildInbox"))()
end

-- Sampled CPU by trigger and function (LOGIN_PROFILE=1): which functions ran under the slowest dispatch.
local SAMPLES = {}
local function startProfile()
  local getinfo, keyOf = debug.getinfo, setmetatable({}, { __mode = "k" })
  debug.sethook(function()
    local trig = CURRENT
    if not trig then return end
    local row = SAMPLES[trig]
    if not row then row = { n = 0, incl = {}, self = {} }; SAMPLES[trig] = row end
    row.n = row.n + 1
    local seen, first = {}, true
    for level = 2, 60 do
      local i = getinfo(level, "Sf")
      if not i then break end
      local k = i.func and keyOf[i.func]
      if k == nil then
        k = (i.what == "Lua" and not i.short_src:find("tools/")) and ((i.short_src:gsub("^%./", "")) .. ":" .. i.linedefined) or false
        if i.func then keyOf[i.func] = k end
      end
      if k then
        if first then row.self[k] = (row.self[k] or 0) + 1; first = false end
        if not seen[k] then seen[k] = true; row.incl[k] = (row.incl[k] or 0) + 1 end
      end
    end
  end, "", 1000)
end

function ALLOC_BEFORE_LOGIN()
  local chunk = assert(loadfile(SV))
  chunk()
  if INBOX then
    _G.GuildOSInbox = inboxBuilder()()
    _G.GuildOSInboxAck = { at = GetServerTime() - 1800, members = N }
    local init = GuildOS.InitModules
    GuildOS.InitModules = function(self, ...)
      if self.db and self.db.settings then self.db.settings.companion = true end
      return init(self, ...)
    end
  end
  if PROFILE then startProfile() end
  -- LOGIN_GC=stop: the collector stopped through the login, so a dispatch's ms are its own work (the stub's garbage
  -- collection steps land wherever they fall).
  if os.getenv("LOGIN_GC") == "stop" then collectgarbage("stop") end
  -- The first sync's heaviest send: this officer's whole snapshot, as its answer to a probe (Reconcile) sends it, at
  -- login + 40 s; the other officers' copies of it come back through the harness's playback (TakeSnapshot).
  C_Timer.After(40, function() GuildOS.Points:BroadcastSnapshot("", "answer") end)
  -- What each send compressed (LOGIN_REPORT=1): the payload's size and time, by the trigger it ran under.
  if REPORT then
    local LD = LibStub("LibDeflate")
    local raw = LD.CompressDeflate
    LD.CompressDeflate = function(self, str, ...)
      local t0 = os.clock()
      local r = raw(self, str, ...)
      local ms = (os.clock() - t0) * 1000
      if ms > 5 then
        print(string.format("  compress %7d bytes in %6.1f ms under %s (%s)", #str, ms, tostring(CURRENT), str:sub(1, 12):gsub("%c", ".")))
      end
      return r
    end
  end
  C_Timer.After(SECONDS, function() BOOT, ALLOC_TIME = ALLOC_TIME, {} end)
end

function ALLOC_HARNESS(H)
  local check = H.check
  for _ = 1, SECONDS + 5 do H.simSecond(H.SC.idle) end
  check(BOOT ~= nil, "the login's dispatches were kept")
  local rows = {}
  for k, r in pairs(BOOT) do rows[#rows + 1] = { key = k, n = r.n, total = r.total * 1000, max = r.max * 1000 } end
  table.sort(rows, function(a, b) return a.max > b.max end)
  print("login-spike: slowest dispatches of the login (ms):")
  for i = 1, math.min(REPORT and 25 or 8, #rows) do
    local r = rows[i]
    print(string.format("  %-58s n=%-5d total=%8.1f max=%8.1f", r.key, r.n, r.total, r.max))
  end
  -- Each tab's first opening (LOGIN_TABS=1): the player's action, timed apart from the login.
  if os.getenv("LOGIN_TABS") == "1" then
    for _, id in ipairs({ "home", "roster", "raids", "loot", "dkp", "wishlist", "recipes", "guild", "bank", "winterveil",
        "groups", "journal", "achievements", "alliance", "recruitment", "trials", "management", "web", "settings" }) do
      local t0 = os.clock()
      local ok = pcall(GuildOS.UI.OpenWindow, GuildOS.UI, id)
      local open = (os.clock() - t0) * 1000
      t0 = os.clock()
      for _ = 1, 2 do H.simSecond(H.SC.idle) end
      print(string.format("  open %-14s %s %8.1f ms, then 2 s %8.1f ms", id, ok and "  " or "!!", open, (os.clock() - t0) * 1000))
    end
  end
  if PROFILE then
    debug.sethook()
    local want = os.getenv("LOGIN_PROFILE_KEY")   -- a trigger's label to show, else the three slowest
    for i = 1, math.min(3, #rows) do
      if want then for _, r in ipairs(rows) do if r.key:find(want, 1, true) then rows[i] = r end end end
      local row = SAMPLES[rows[i].key]
      if row then
        print(string.format("login-spike: under %s (%d samples), inclusive / self:", rows[i].key, row.n))
        for _, part in ipairs({ row.incl, row.self }) do
          local l = {}
          for k, v in pairs(part) do l[#l + 1] = { k, v } end
          table.sort(l, function(a, b) return a[2] > b[2] end)
          for j = 1, math.min(12, #l) do print(string.format("    %5.1f%%  %s", 100 * l[j][2] / row.n, l[j][1])) end
          print("    --")
        end
      end
    end
  end
  local CS, st = GuildOS.CommSystem, GuildOS.CommSystem.outStats
  print(string.format("login-spike: work units: largest payload compressed at once %d bytes (limit %d), most units in one queue frame %d (limit %d), most in one frame %d, %d messages queued",
    st.maxSync, CS.ASYNC_BYTES, st.maxStep, CS.UNITS, st.maxUnits, st.queued))
  check(st.maxSync <= CS.ASYNC_BYTES, string.format("no payload over %d bytes compressed at once: %d", CS.ASYNC_BYTES, st.maxSync))
  check(st.maxStep <= CS.UNITS, string.format("no frame of the outbound queue over %d KiB: %d", CS.UNITS, st.maxStep))
  check(st.queued > 0, "the big sends went through the outbound queue")
  check(CS:OutboundWaiting() == 0, "the outbound queue is empty once the login is over")
  local errs = H.errors()
  check(#errs == 0, "no handler error: " .. tostring(errs[1]))
  print(string.format("login-spike: %d handler errors under the stub", #errs))
  for i = 1, math.min(5, #errs) do print("  " .. errs[i]) end
  os.exit(0)
end
dofile(ADDON .. "/tools/alloc-budget.lua")
