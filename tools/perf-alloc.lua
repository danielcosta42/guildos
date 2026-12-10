-- Inbound work out of the receive frame and who allocates (issue #501), run against the real Core/Core.lua,
-- Core/Compat.lua, Core/Utils.lua, Core/MemWho.lua, Modules/CommSystem.lua and Modules/SyncService.lua:
--   * GuildOS.WorkQueue: one step works what fits its budget, at least one item, and gives the frame back; a keyed
--     item replaces the waiting one of its key; nothing is worked while in combat; Drain works everything now;
--   * the guild's broadcasts (BC) wait undecoded, one per sender, and are stored only when worked;
--   * the "prof" and "audit" sync domains wait the same way, are acknowledged in the frame they came, a member's
--     newer profession summary replaces the waiting one, and nothing is handled in combat;
--   * Compat.FindGuildRosterIndex answers exactly as the line-by-line scan did (namesakes, realms, a stale index);
--   * ProfSync's sender check no longer builds the member's record;
--   * /gos debug mem who: the window wraps the frames' scripts and the libraries' calls and puts them back, measures
--     what each made by its file, names timers and tickers by theirs, the timed sections apart, and reports.
--
--   luajit -e 'ADDON="."' tools/perf-alloc.lua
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

-- ── A client whose clock, timers and combat this file moves ─────────────
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
local printed = {}
local frames = {}
function CreateFrame()
  local f = { scripts = {} }
  function f:RegisterEvent() end
  function f:UnregisterEvent() end
  function f:SetScript(s, fn) self.scripts[s] = fn end
  function f:GetScript(s) return self.scripts[s] end
  frames[#frames + 1] = f
  return f
end
function hooksecurefunc() end
local clock, ms = 1000, 0
function GetTime() return clock end
function GetServerTime() return 1794500000 + clock end
function time() return 1794500000 + clock end
function debugprofilestop() return ms end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
function UnitFullName() return "Bishop", "Who" end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function GetRealmName() return "Realm" end
local inCombat = false
function InCombatLockdown() return inCombat end
local timers = {}
C_Timer = {
  After = function(d, fn) timers[#timers + 1] = { at = clock + d, fn = fn } end,
  NewTicker = function(every, fn) timers[#timers + 1] = { at = clock + every, fn = fn, every = every }
    return { Cancel = function() end } end,
}
local function advance(seconds)
  local stop = clock + seconds
  while true do
    local nextI
    for i, t in ipairs(timers) do
      if t.at <= stop and (not nextI or t.at < timers[nextI].at) then nextI = i end
    end
    if not nextI then break end
    local t = table.remove(timers, nextI)
    clock = math.max(clock, t.at)
    if t.every then t.at = clock + t.every; timers[#timers + 1] = t end
    t.fn(t)
  end
  clock = stop
end
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}
SlashCmdList = {}

local ROSTER = { "Ana-Realm", "Bob-Realm", "Bob-Other", "Cy-Realm", "Bishop Who" }
function IsInGuild() return true end
function GetNumGuildMembers() return #ROSTER end
local rosterReads = 0
function GetGuildRosterInfo(i)
  rosterReads = rosterReads + 1
  if ROSTER[i] then return ROSTER[i], "Rank", 3, 70, "", "", "", "", true, 0, "PRIEST" end
end
function GetGuildInfo() return "Guild", "Officer", 1 end

local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
local LD = LibStub("GuildOS-LibDeflate")
LD.DecodeForWoWAddonChannel = function(_, s) return s end
LD.DecompressDeflate = function(_, s) return s end
local LS = LibStub("GuildOS-LibSerialize")
-- Values travel by reference: a test's envelope is the table itself.
local wire, nextId = {}, 0
LS.Serialize = function(_, v) nextId = nextId + 1; local k = "v" .. nextId; wire[k] = v; return k end
LS.Deserialize = function(_, s) local v = wire[s]; return v ~= nil, v end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Core/Commands.lua")
dofile(ADDON .. "/Core/MemWho.lua")
dofile(ADDON .. "/Modules/CommSystem.lua")
dofile(ADDON .. "/Modules/SyncService.lua")
GuildOS.db = { members = {}, settings = {}, sync = {} }
GuildOS.Print = function(_, text) printed[#printed + 1] = text end
local CS, SS, Compat = GuildOS.CommSystem, GuildOS.SyncService, GuildOS.Compat
CS.pendingMessages = CS.pendingMessages or {}
SS.handlers, SS.seenIds, SS.seenCount, SS.pendingAcks = {}, {}, 0, {}

-- ── 1. The work queue ──────────────────────────────────────────────────
do
  local q = GuildOS:NewWorkQueue("test q", { onStep = function() printed[#printed + 1] = "step" end })
  local done = {}
  -- Each item costs 3 ms on the client's clock: a step of a 4 ms budget works two.
  local function work(name) ms = ms + 3; done[#done + 1] = name; return true end
  for i = 1, 5 do q:Push(work, "i" .. i) end
  check(#done == 0 and q:Pending() == 5, "queue: nothing is worked in the frame it is pushed")
  advance(0)
  check(#done == 2 and q:Pending() == 3, "queue: a step works what fits its budget (two of 3 ms in 4 ms)")
  advance(q.GAP)
  advance(q.GAP)
  check(#done == 5 and q:Pending() == 0 and not q.running, "queue: the rest in later steps, then it stops")
  check(done[1] == "i1" and done[5] == "i5", "queue: in the order pushed")

  done = {}
  q:Push(work, "a-old", nil, nil, "a")
  q:Push(work, "b", nil, nil, "b")
  q:Push(work, "a-new", nil, nil, "a")
  check(q:Pending() == 2, "queue: a keyed item replaces the waiting one of its key")
  q:Drain()
  check(#done == 2 and done[1] == "a-new" and done[2] == "b", "queue: in the older one's place, worked by Drain now")
  q:Push(work, "a-again", nil, nil, "a")
  check(q:Pending() == 1, "queue: once worked, a key queues afresh")
  q:Drain()

  done = {}
  inCombat = true
  q:Push(work, "c")
  advance(0)
  advance(5)
  check(#done == 0 and q:Pending() == 1, "queue: nothing is worked while in combat")
  inCombat = false
  advance(q.COMBAT_WAIT)
  check(#done == 1, "queue: out of combat, the waiting work is done")
  local n = 0
  q:Push(function() n = n + 1; error("boom") end)
  q:Push(function() n = n + 1 end)
  advance(0); advance(q.GAP)
  check(n == 2 and q:Pending() == 0, "queue: an item that raises does not stop the next")
end

-- ── 2. Broadcasts (BC) ──────────────────────────────────────────────────
do
  local stored = {}
  GuildOS.DataCollector = { StoreReceivedData = function(_, key, data) stored[#stored + 1] = { key = key, data = data }; return true end }
  local decoded = 0
  local realDeserialize = LS.Deserialize
  LS.Deserialize = function(...) decoded = decoded + 1; return realDeserialize(...) end
  local function bc(sender, data) CS:OnMessageReceived("S:BC:" .. LS:Serialize(data), "GUILD", sender) end
  bc("Ana-Realm", { name = "Ana", class = "MAGE", lastUpdate = 1, n = 1 })
  bc("Ana-Realm", { name = "Ana", class = "MAGE", lastUpdate = 2, n = 2 })
  bc("Cy-Realm", { name = "Cy", class = "PRIEST", lastUpdate = 1, n = 3 })
  check(#stored == 0 and decoded == 0, "BC: nothing is decoded or stored in the frame it came")
  check(CS._bcQueue:Pending() == 2, "BC: one waits per sender")
  advance(0); advance(0.1)
  check(#stored == 2 and stored[1].data.n == 2 and stored[2].data.n == 3,
    "BC: a sender's newer broadcast is the one stored, once; the others in turn")
  check(decoded == 2, "BC: the replaced broadcast is never decoded")
  inCombat = true
  bc("Ana-Realm", { name = "Ana", class = "MAGE", lastUpdate = 3, n = 4 })
  advance(10)
  check(#stored == 2, "BC: none is stored while in combat")
  inCombat = false
  advance(GuildOS.WorkQueue.COMBAT_WAIT)
  check(#stored == 3 and stored[3].data.n == 4, "BC: out of combat, it is")
  LS.Deserialize = realDeserialize
end

-- ── 3. The deferred sync domains ────────────────────────────────────────
do
  local got = {}
  SS:On("prof", function(env, sender) got[#got + 1] = { dom = "prof", act = env.act, n = env.data.n, sender = sender } end)
  SS:On("audit", function(env) got[#got + 1] = { dom = "audit", n = env.data.n } end)
  SS:On("ban", function(env) got[#got + 1] = { dom = "ban", n = env.data.n } end)
  local acks = {}
  local realPublish = SS.Publish
  SS.Publish = function(_, dom, act, data, opts)
    if dom == "ack" then acks[#acks + 1] = { ref = data.ref, target = opts and opts.target } end
  end
  local id = 0
  local function env(dom, act, data, ack)
    id = id + 1
    return { v = 2, id = "e" .. id, dom = dom, act = act, data = data, ack = ack }
  end
  SS.Validate = function() return true end   -- the officer rules are tools/sync-*.lua's; here, only the timing
  SS:OnEnvelope("Ana-Realm", LS:Serialize(env("prof", "sum", { n = 1 })), "GUILD")
  SS:OnEnvelope("Ana-Realm", LS:Serialize(env("prof", "list", { n = 2 })), "GUILD")
  SS:OnEnvelope("Ana-Realm", LS:Serialize(env("prof", "sum", { n = 3 })), "GUILD")
  SS:OnEnvelope("Bob-Realm", LS:Serialize(env("prof", "sum", { n = 4 })), "GUILD")
  SS:OnEnvelope("Ana-Realm", LS:Serialize(env("audit", "add", { n = 5 }, true)), "GUILD")
  SS:OnEnvelope("Ana-Realm", LS:Serialize(env("ban", "add", { n = 6 })), "GUILD")
  check(#got == 1 and got[1].dom == "ban", "sync: a domain not deferred is handled at once; prof and audit wait")
  check(#acks == 1 and acks[1].target == "Ana-Realm", "sync: an acknowledgement asked for goes in the frame it came")
  check(SS:InboundPending() == 4, "sync: a member's newer profession summary replaces the waiting one (4 wait, not 5)")
  advance(0); advance(0.1)
  check(#got == 5, "sync: the waiting handlings are done out of the receive frame")
  check(got[2].act == "sum" and got[2].n == 3 and got[3].act == "list" and got[4].n == 4,
    "sync: in order, the summary in its older place with its newer content")
  inCombat = true
  SS:OnEnvelope("Ana-Realm", LS:Serialize(env("audit", "add", { n = 7 })), "GUILD")
  advance(10)
  check(#got == 5, "sync: the audit trail is not handled in combat")
  inCombat = false
  advance(GuildOS.WorkQueue.COMBAT_WAIT)
  check(#got == 6 and got[6].n == 7, "sync: out of combat, it is")
  SS:OnEnvelope("Ana-Realm", LS:Serialize(env("audit", "add", { n = 8 })), "GUILD")
  SS:DrainInbound()
  check(#got == 7 and SS:InboundPending() == 0, "sync: DrainInbound handles what waits, now")
  SS.Publish = realPublish
end

-- ── 4. The roster index ─────────────────────────────────────────────────
do
  -- The scan as it was before the index (2.9.9), the reference.
  local function scan(name, realm)
    local short = name:match("^([^-]+)") or name
    realm = realm or name:match("^[^-]+%-(.+)$")
    local onlyIdx, hits = nil, 0
    for i = 1, GetNumGuildMembers() do
      local full = GetGuildRosterInfo(i)
      if full then
        local fs = full:match("^([^-]+)") or full
        local fr = full:match("^[^-]+%-(.+)$")
        if fs == short then
          if realm and realm ~= "" and fr == realm then return i end
          hits = hits + 1
          onlyIdx = i
        end
      end
    end
    if hits == 1 then return onlyIdx end
    return nil, hits == 0 and "absent" or "ambiguous"
  end
  local asks = { { "Ana" }, { "Ana-Realm" }, { "Ana", "Other" }, { "Bob" }, { "Bob-Realm" }, { "Bob-Other" },
    { "Bob", "Nowhere" }, { "Cy", "Realm" }, { "Dee" }, { "Bishop Who" }, { "Bishop Who", "Realm" } }
  local function same(what)
    for _, a in ipairs(asks) do
      local i1, w1 = Compat.FindGuildRosterIndex(a[1], a[2])
      local i2, w2 = scan(a[1], a[2])
      check(i1 == i2 and w1 == w2, what .. ": " .. a[1] .. "/" .. tostring(a[2]) .. " answers as the scan did ("
        .. tostring(i1) .. "/" .. tostring(w1) .. " vs " .. tostring(i2) .. "/" .. tostring(w2) .. ")")
    end
  end
  Compat.ForgetRosterIndex()
  same("index")
  rosterReads = 0
  for _ = 1, 50 do Compat.FindGuildRosterIndex("Cy", "Realm") end
  check(rosterReads == 50, "index: a unique member costs one roster read a lookup, not a roster scan")
  -- The roster reorders without an event yet: the index's line is checked, and the scan answers.
  ROSTER[1], ROSTER[4] = ROSTER[4], ROSTER[1]
  same("a reordered roster before its event")
  -- A namesake joins (the count moves): Ana is no longer unique.
  ROSTER[#ROSTER + 1] = "Ana-Other"
  same("a namesake joined")
  table.remove(ROSTER)
  GuildOS:ForgetRosterRanks()
  same("after the roster event")
end

-- ── 5. ProfSync's sender check ──────────────────────────────────────────
do
  GuildOS.Client.isAnniversary = false
  GuildOS.Professions = { MAX_LINES = 10 }
  local recordBuilt = 0
  local realRecord = GuildOS.GetMemberRecord
  GuildOS.GetMemberRecord = function(...) recordBuilt = recordBuilt + 1; return realRecord(...) end
  dofile(ADDON .. "/Modules/ProfSync.lua")
  local PS = GuildOS.ProfSync
  check(PS:SenderKey("Cy-Realm") ~= nil and PS:SenderKey("Stranger-Realm") == nil,
    "prof: a guildmate's sender has a key, a stranger's none")
  check(recordBuilt == 0, "prof: without building the member's whole record")
  GuildOS.GetMemberRecord = realRecord
end

-- ── 6. /gos debug mem who ───────────────────────────────────────────────
do
  -- The collector is held still for the window: what MemWho reads is the heap's rise, a floor by design (Core/MemWho.lua),
  -- and a collection step landing inside a measured call (when depends on the heap's layout, run to run) would read
  -- a 30 KB ticker as 0 KB. Stopped, each row is exactly what its call made, every run.
  collectgarbage("collect")
  collectgarbage("stop")
  local MW = GuildOS.MemWho
  local blob
  local f = GuildOS.CountedCreateFrame("Frame")
  check(GuildOS._FramesBy[f] == "tools/perf-alloc", "who: a frame made here is filed under the file that made it")
  local function onEvent() blob = {}; for i = 1, 2000 do blob[i] = { i } end end
  f:SetScript("OnEvent", onEvent)
  local quiet = GuildOS.CountedCreateFrame("Frame")
  quiet:SetScript("OnUpdate", function() end)
  local tickerRan = 0
  Compat.NewTicker(1, function() tickerRan = tickerRan + 1; local t = {}; for i = 1, 500 do t[i] = { i } end end)
  local realDecompress = LD.DecompressDeflate

  check(MW:Start() and MW.active, "who: the window opens")
  check(not MW:Start(), "who: one window at a time")
  local nScripts, nCalls = MW:WrappedCount()
  check(nScripts >= 2 and nCalls >= 2, "who: the frames' scripts and the libraries' calls are wrapped")
  check(f:GetScript("OnEvent") ~= onEvent and LD.DecompressDeflate ~= realDecompress, "who: by wrappers")
  f:GetScript("OnEvent")(f, "SOME_EVENT")
  f:GetScript("OnEvent")(f, "SOME_EVENT")
  quiet:GetScript("OnUpdate")(quiet, 0.016)
  Compat.After(0, function() local t = {}; for i = 1, 300 do t[i] = { i } end end)
  local t0 = GuildOS.Perf:Start()
  local x = {}
  for i = 1, 400 do x[i] = { i } end
  GuildOS.Perf:Stop("test section", t0)
  LD:DecompressDeflate("abc")
  advance(1)
  local seconds = MW:Stop()
  collectgarbage("restart")
  check(not MW.active and f:GetScript("OnEvent") == onEvent and LD.DecompressDeflate == realDecompress,
    "who: closing it puts every script and call back")

  local row = MW.frames["tools/perf-alloc OnEvent"]
  check(row and row.n == 2 and row.kb > 50, "who: what an event script made is measured under its file (" .. tostring(row and row.kb) .. " KB)")
  local q = MW.frames["tools/perf-alloc OnUpdate"]
  check(q and q.n == 1 and q.kb < 1, "who: a script that makes nothing reads about nothing")
  local timer = MW.frames["timer tools/perf-alloc"]
  check(timer and timer.n == 1 and timer.kb > 5, "who: a timer started in the window is named by the file that started it")
  local ticker = MW.frames["ticker tools/perf-alloc"]
  check(ticker and ticker.n == tickerRan and ticker.kb > 5, "who: a ticker by the file that started it")
  local sec = MW.sections["test section"]
  check(sec and sec.n == 1 and sec.kb > 10, "who: a timed section is measured apart")
  check(MW.libs["LibDeflate:DecompressDeflate"] and MW.libs["LibDeflate:DecompressDeflate"].n == 1,
    "who: the shared libraries' calls are counted apart")

  local lines = {}
  MW:Report(seconds, 9999, function(text) lines[#lines + 1] = text end, 3)
  local text = table.concat(lines, "\n")
  check(lines[1]:find("Where it went", 1, true) and lines[2]:find("tools/perf-alloc OnEvent", 1, true),
    "who: the report lists the largest first")
  check(text:find("Not seen by any of these", 1, true) and text:find("test section", 1, true)
    and text:find("LibDeflate:DecompressDeflate", 1, true), "who: then what none saw, the sections and the libraries")
  local shown = 0
  for _, l in ipairs(lines) do if l:find("^  ") then shown = shown + 1 end end
  check(shown <= 3 + 2 * MW.SHOWN_OTHER, "who: as many rows as asked")

  -- Outside the window the wrappers cost a flag test and measure nothing.
  local before = MW.frames["ticker tools/perf-alloc"].n
  advance(2)
  check(MW.frames["ticker tools/perf-alloc"].n == before and tickerRan > before, "who: a ticker runs unmeasured outside the window")
  local plain = function() end
  check(MW:WrapTimer(plain) == plain, "who: a timer outside the window is not wrapped")

  -- The command: the client's rate, then where it went; one window at a time.
  local mem = 1000
  Compat.AddonMemoryKB = function() mem = mem + 50; return mem end
  printed = {}
  GuildOS:PrintMemoryRate(3, true)
  check(MW.active, "who: the command opens the window")
  f:GetScript("OnEvent")(f, "SOME_EVENT")
  advance(3)
  check(not MW.active and f:GetScript("OnEvent") == onEvent, "who: and closes it when the reading ends")
  local all = table.concat(printed, "\n")
  check(all:find("GuildOS allocated about", 1, true) and all:find("tools/perf-alloc OnEvent", 1, true),
    "who: /gos debug mem who prints the rate and the files")
end

print("perf-alloc: " .. checks .. " checks passed")
