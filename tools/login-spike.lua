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
--   LOGIN_RICH=0: none of a big guild's months of data (members' gear, raid nights, loot, journal, events, chat)
--   LOGIN_LOGOUT=0: no PLAYER_LOGOUT at the end (the /reload's last frame, timed; LOGIN_LOGOUT_PROFILE=1 samples it)
--   LOGIN_API=1: the client calls of the dispatches that made the most; LOGIN_TABS=1 [LOGIN_TABPROF=<tab>]: each
--     tab's first opening (a global TABPROF(fn) samples the one named)
--   LOGIN_STRICT=1: the clock gates too: no dispatch over LOGIN_SPIKE_MS (50), the logout under LOGIN_LOGOUT_MS (20)
-- And, in work units: the logout's export and the Raids tab count each core's raid nights once a frame (2.15.1).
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

-- What a big guild's officer keeps after months of play (LOGIN_RICH, on unless 0), at the sizes of a guild of ~1000
-- on WoW: Forever: every member's gear and professions, half a year of raid nights with their roll-ups, the loot
-- history and the journal at their caps, a month of calendar events with 40 answers each, the guild chat log.
local RICH = os.getenv("LOGIN_RICH") ~= "0"
local CLASSES9 = { "WARRIOR", "MAGE", "PRIEST", "ROGUE", "DRUID", "HUNTER", "WARLOCK", "PALADIN", "SHAMAN" }
local function richData(now)
  local db = GuildOS.db
  local function key(i) return GuildOS:LocalMemberKey("Member" .. (2 + i % (N - 1)) .. "-Forever") end
  db.members = db.members or {}
  for i = 1, N do
    local k = key(i)
    local row = db.members[k] or {}
    db.members[k] = row
    if not row.gc and not row.gear then
      local gc = {}
      for s = 1, 18 do
        local id = 16800 + (i * 7 + s * 13) % 3000
        gc[s] = string.format("%d:%d:::%d:4\tEpic %d\t|cffa335ee|Hitem:%d:%d::::::::60|h[Epic %d]|h|r", id, 1800 + s,
          66 + s, id, id, 1800 + s, id)
      end
      row.gc = gc
    end
    row.name, row.realm = row.name or ("Member" .. (2 + i % (N - 1))), row.realm or "Forever"
    row.class, row.level, row.avgIlvl = row.class or CLASSES9[i % 9 + 1], row.level or 60, row.avgIlvl or 70
    row.lastUpdate = row.lastUpdate or (now - i * 60)
    row.professions = row.professions or { { name = "Mining", rank = 300, max = 300 }, { name = "Tailoring", rank = 290, max = 300 } }
  end
  -- 104 raid nights of 40, compacted as ended nights are.
  local rt = db.raidTracker
  rt.sessions = rt.sessions or {}
  for night = 1, 104 do
    local start = now - night * 43200 - 3600
    local players, people, first, last = {}, {}, {}, {}
    for r = 1, 40 do
      local k = key(night * 3 + r)
      players[k] = true
      people[k] = { n = 6, chits = 6 }
      first[k], last[k] = true, true
    end
    local enc = {}
    for b = 1, 8 do
      enc[b] = { name = "Boss " .. b, startTime = start + b * 600, endTime = start + b * 600 + 240, success = true, encounterID = 1000 + b }
    end
    rt.sessions[start] = { instanceID = 409 + night % 3, name = "Raid " .. night % 3, size = 40, startTime = start,
      endTime = start + 10800, groupTag = (night % 2 == 0) and "Core A" or "Core B", players = players, encounters = enc,
      roll = { n = 6, people = people, first = first, last = last }, isGuildRaid = true, leader = key(night) }
  end
  db.lootHistory = db.lootHistory or {}
  for i = 1, 500 do
    local id = 16800 + i % 400
    db.lootHistory[#db.lootHistory + 1] = { itemId = id, itemLink = string.format("|cffa335ee|Hitem:%d::::::::60|h[Epic %d]|h|r", id, id),
      itemName = "Epic " .. id, quality = 4, player = "Member" .. (2 + i % (N - 1)), playerKey = key(i), timestamp = now - i * 3000,
      raidName = "Raid " .. i % 3, class = CLASSES9[i % 9 + 1] }
  end
  db.journal = type(db.journal) == "table" and db.journal or {}
  db.journal.entries = db.journal.entries or {}
  local me = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName())
  for i = 1, 1000 do
    local subj = (i % 25 == 0) and me or key(i)
    db.journal.entries[#db.journal.entries + 1] = (i % 2 == 0)
      and { id = "j" .. i, type = "dungeon.clear", subjectKey = subj, at = now - (1000 - i) * 3000,
            data = { dungeonId = 10 + i % 12, bosses = 4, fullClear = true, secs = 1800 } }
      or { id = "j" .. i, type = "level.up", subjectKey = subj, at = now - (1000 - i) * 3000, data = { level = 10 + i % 50 } }
  end
  db.calendar = type(db.calendar) == "table" and db.calendar or { events = {}, deleted = {} }
  db.calendar.events = db.calendar.events or {}
  for e = 1, 60 do
    local rsvps = {}
    for r = 1, 40 do
      rsvps[key(e * 5 + r)] = { status = (r % 4 == 0) and "tentative" or "accept", role = "dps", class = CLASSES9[r % 9 + 1], ts = now - e * 1000 }
    end
    local id = string.format("ev%04d", e)
    db.calendar.events[id] = { id = id, title = "Raid night " .. e, when = now + (e - 30) * 86400, size = 40, note = "",
      kind = "raid", author = "Member2", createdAt = now - 40 * 86400, canceled = false, rsvps = rsvps, shareAlliance = false }
  end
  db.guildChatLog = db.guildChatLog or {}
  for i = 1, 200 do
    db.guildChatLog[#db.guildChatLog + 1] = { t = now - (200 - i) * 60, n = "Member" .. (2 + i % (N - 1)),
      c = CLASSES9[i % 9 + 1], m = "line " .. i .. " of the guild's chat, lfg dungeon" }
  end
end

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
    if RICH then richData(now) end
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


-- The client's API calls per dispatch (LOGIN_API=1): every global function and C_* namespace function of the stub,
-- counted under the trigger that ran; the dispatches that made the most are listed (the C side the stub answers at
-- once costs the real client its own time: a dispatch of thousands of calls is a spike the ms here cannot show).
local APICOUNT, APIBY, APIMAX = 0, {}, {}
local function countApi()
  local skip = { pairs = true, ipairs = true, type = true, tostring = true, tonumber = true, select = true, next = true,
    pcall = true, error = true, assert = true, unpack = true, rawget = true, rawset = true, setmetatable = true,
    getmetatable = true, print = true, xpcall = true, loadstring = true, loadfile = true, dofile = true, require = true,
    collectgarbage = true, rawequal = true, tinsert = true, tremove = true, wipe = true, strsplit = true, strtrim = true,
    format = true, strjoin = true, max = true, min = true, floor = true, debugprofilestop = true, GetTime = true, time = true,
    date = true, strlower = true, strupper = true, strsub = true, strfind = true, strmatch = true, gsub = true, sort = true,
    hooksecurefunc = true, securecall = true, LibStub = true, CreateFrame = true, ALLOC_TIME_HOOK = true,
    ALLOC_BEFORE_LOGIN = true, ALLOC_HARNESS = true, issecretvalue = true, geterrorhandler = true, seterrorhandler = true }
  local function wrap(tbl, name, label)
    local fn = tbl[name]
    tbl[name] = function(...)
      if CURRENT then
        APICOUNT = APICOUNT + 1
        local per = APIBY[CURRENT]
        if not per then per = {}; APIBY[CURRENT] = per end
        per[label] = (per[label] or 0) + 1
      end
      return fn(...)
    end
  end
  for k, v in pairs(_G) do
    if type(v) == "function" and type(k) == "string" and not skip[k] and k:match("^%u") then wrap(_G, k, k)
    elseif type(v) == "table" and type(k) == "string" and k:match("^C_") then
      for f, g in pairs(v) do if type(g) == "function" then wrap(v, f, k .. "." .. f) end end
    end
  end
  local prev = ALLOC_TIME_HOOK
  local last = 0
  function ALLOC_TIME_HOOK(key, dt)
    local n = APICOUNT - last
    last = APICOUNT
    local m = APIMAX[key]
    if not m or n > m.n then APIMAX[key] = { n = n, ms = dt * 1000 } end
    if prev then prev(key, dt) end
  end
end
function ALLOC_BEFORE_LOGIN()
  if os.getenv("LOGIN_API") == "1" then countApi() end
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
    local LD = LibStub("GuildOS-LibDeflate")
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
      local ok = (rawget(_G, "TABPROF") and os.getenv("LOGIN_TABPROF") == id) and TABPROF(function() return GuildOS.UI:OpenWindow(id) end)
        or pcall(GuildOS.UI.OpenWindow, GuildOS.UI, id)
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
  if os.getenv("LOGIN_API") == "1" then
    local l = {}
    for k, m in pairs(APIMAX) do l[#l + 1] = { k, m.n, m.ms } end
    table.sort(l, function(a, b) return a[2] > b[2] end)
    print("login-spike: most client calls in one dispatch:")
    for i = 1, math.min(12, #l) do
      local per, top = APIBY[l[i][1]] or {}, {}
      for name, n in pairs(per) do top[#top + 1] = { name, n } end
      table.sort(top, function(a, b) return a[2] > b[2] end)
      local s2 = {}
      for j = 1, math.min(4, #top) do s2[j] = top[j][1] .. " " .. top[j][2] end
      print(string.format("  %7d calls (%6.1f ms)  %-50s all dispatches: %s", l[i][2], l[i][3], l[i][1], table.concat(s2, ", ")))
    end
  end
  -- The /reload's other half (LOGIN_LOGOUT, on unless 0): PLAYER_LOGOUT, which no handler can spread over frames.
  if os.getenv("LOGIN_LOGOUT") ~= "0" then
    ALLOC_TIME = {}
    if os.getenv("LOGIN_LOGOUT_PROFILE") == "1" then SAMPLES = {}; startProfile() end
    local RT = GuildOS.RaidTracker
    local walks0 = RT.totalsWalks
    collectgarbage("stop")
    local kb0 = collectgarbage("count")
    H.FIRE("PLAYER_LOGOUT")
    LOGOUT_KB = collectgarbage("count") - kb0
    collectgarbage("restart")
    LOGOUT_WALKS = RT.totalsWalks - walks0
    if os.getenv("LOGIN_LOGOUT_PROFILE") == "1" then
      debug.sethook()
      for trig, row in pairs(SAMPLES) do
        for _, part in ipairs({ row.incl, row.self }) do
          local l = {}
          for k3, v in pairs(part) do l[#l + 1] = { k3, v } end
          table.sort(l, function(a, b) return a[2] > b[2] end)
          print("  under " .. trig)
          for j = 1, math.min(15, #l) do print(string.format("    %5.1f%%  %s", 100 * l[j][2] / row.n, l[j][1])) end
        end
      end
    end
    local l, total = {}, 0
    for k2, r in pairs(ALLOC_TIME) do l[#l + 1] = { k2, r.max * 1000 }; total = total + r.total * 1000 end
    table.sort(l, function(a, b) return a[2] > b[2] end)
    print(string.format("login-spike: PLAYER_LOGOUT (the /reload's last frame) %.1f ms in all, %.0f KB allocated, wrote %s:",
      total, LOGOUT_KB, tostring(GuildOSDB.__lastLogoutPath)))
    for i = 1, math.min(REPORT and 8 or 3, #l) do print(string.format("  %-58s %8.1f ms", l[i][1], l[i][2])) end
    LOGOUT_MS = total
  end
  -- The guards of the 2.15.1 reload spike, in work (the same on every machine): the export at logout counted each
  -- core's nights once (it walked every session for every member: a quarter of the frame), its JSON at level 9 only
  -- none since 2.15.2 (it writes the warm-up's string); the Raids tab, opened, counts them once a core (it did per member, in its sort).
  -- With LOGIN_STRICT=1 the clock too: no login dispatch over LOGIN_SPIKE_MS (50), the logout under LOGIN_LOGOUT_MS.
  if LOGOUT_WALKS then
    print(string.format("login-spike: the logout walked the raid sessions %d times", LOGOUT_WALKS))
    check(LOGOUT_WALKS <= 8, "the logout's export counts each core's nights once: " .. LOGOUT_WALKS .. " walks")
  end
  do
    local RT = GuildOS.RaidTracker
    local w0 = RT.totalsWalks
    H.simSecond(H.SC.idle)
    local ok = pcall(GuildOS.UI.OpenWindow, GuildOS.UI, "raids")
    local walks = RT.totalsWalks - w0
    print(string.format("login-spike: the Raids tab opened, %d walks of the raid sessions", walks))
    check(ok, "the Raids tab opens")
    check(walks <= 12, "the Raids tab counts each core's nights once a frame: " .. walks .. " walks")
  end
  if os.getenv("LOGIN_STRICT") == "1" then
    local SPIKE = tonumber(os.getenv("LOGIN_SPIKE_MS") or "") or 50
    for _, r in ipairs(rows) do check(r.max < SPIKE, string.format("%s took %.1f ms in one dispatch, over %d", r.key, r.max, SPIKE)) end
    local LIMIT = tonumber(os.getenv("LOGIN_LOGOUT_MS") or "") or 20
    check(not LOGOUT_MS or LOGOUT_MS < LIMIT, string.format("the logout took %.1f ms, over %d", LOGOUT_MS or 0, LIMIT))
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
