-- The Family tab's logic (Modules/FamilyHealth.lua, ADR-0048), run against the real Core, Compat, Utils,
-- AllianceLink, Family, Recruitment and ActionQueue under the stubbed client of tools/family.lua.
--
-- Proves:
--   * the pure parts: percent of the cap, outdated versions, the shapes a ping and its answer may carry, the
--     permission gate (a guild master of a family guild only), each guild's row (ours from the roster, the others
--     from the site or an answer, officers heard, the guild master, versions), the alerts (nearly full at the
--     threshold, no officer heard in N days only where this client can hear, the target's auto-invite off), and the
--     forwarded recruits' log (capped, aged out, updated, lost);
--   * the test path: only a family officer, from a timer as an addon message where the channel takes them, as a "~"
--     line from the click where it does not (WoW: Forever), one a PING_GAP; the answers listed within the wait;
--   * the answer: by itself, only a family officer, only to a family officer, once a nonce, one an ANSWER_GAP, never
--     where its own channel takes no addon message;
--   * an older client (no FamilyHealth) ignores a ping both as an addon message and as a line, and sends nothing;
--   * the log follows a forward sent ("sent", "taken" by whom) and a job received ("received", "taken").
--
--   luajit -e 'ADDON="."' tools/family-health.lua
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

local KEY = "Ab3dEf6hIj9kLm2nOp5qRs8tUv1wXy4z"
local KEY2 = "Zz9yXx8wVv7uTt6sRr5qPp4oNn3mLl2k"
local MAIN, BRANCH = "Filhos da Horda", "Netos da Horda"
local function contract(over)
  local f = {
    v = 1, main = MAIN,
    guilds = { { name = MAIN, main = true, members = 976, cap = 1000 },
               { name = BRANCH, self = true, members = 12, cap = 1000, recruits = true } },
    key = KEY, version = 3,
    ranks = { [BRANCH] = { 0, 1, 1, 3, 4, 4, 6, 7, 8, 9 } },
    full = true, recruitTo = BRANCH,
  }
  for k, v in pairs(over or {}) do f[k] = v end
  return f
end

-- ── The client ──────────────────────────────────────────────────────────
local env
local function fire(event, ...)
  for _, h in ipairs(env.handlers) do
    if h.events[event] and h.frame._fn then h.frame._fn(h.frame, event, ...) end
  end
end

local function load(game, guild, rank, old)
  env = { handlers = {}, timers = {}, sent = {}, addon = {}, invited = {}, printed = {}, joined = {}, left = {},
          removed = {}, replayed = { {}, {} }, added = {}, clock = 100, hardware = false, ignored = {}, secret = {},
          roster = {}, guild = guild, rank = rank or 0, canInvite = true, replayFails = false }
  DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) env.printed[#env.printed + 1] = tostring(m) end }
  function CreateFrame()
    local f, ev = {}, {}
    function f:RegisterEvent(e) ev[e] = true end
    function f:UnregisterEvent(e) ev[e] = nil end
    function f:UnregisterAllEvents() for k in pairs(ev) do ev[k] = nil end end
    function f:SetScript(_, fn) self._fn = fn; env.handlers[#env.handlers + 1] = { frame = self, events = ev } end
    function f:HookScript() end
    function f:SetAttribute() end
    return f
  end
  WOW_PROJECT_MAINLINE, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 1, 5
  UnitFullName, C_PlayerInfo = nil, nil
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "70170", "", 16001 end
    WOW_PROJECT_ID = 99
  else
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_ID = 5
  end
  function GetRealmName() return "Realm" end
  function GetNormalizedRealmName() return "Realm" end
  function UnitName() return "Ana" end
  function GetServerTime() return 1791000000 end
  function GetTime() return env.clock end
  time = function() return 1791000000 end
  function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
  function strsplit(sep, s)
    local out = {}
    for part in (tostring(s) .. sep):gmatch("(.-)%" .. sep) do out[#out + 1] = part end
    return unpack(out)
  end
  function Ambiguate(name) return (tostring(name):gsub("%-.*$", "")) end
  function IsInGuild() return true end
  function GetGuildInfo() return env.guild, "Rank", env.rank end
  function GetNumGuildMembers() return #env.roster end
  function GetGuildRosterInfo(i) local r = env.roster[i]; if r then return r[1], "R", r[2] end end
  function CanGuildInvite() return env.canInvite end
  function InCombatLockdown() return false end
  function GetPlayerInfoByGUID(guid) if guid == "Player-1-B" then return "Mage", "MAGE" end end
  function issecretvalue(v) return env.secret[v] == true end
  CHAT_GUILD_GET = "|Hchannel:GUILD|h[Guild]|h %s: "
  ChatTypeInfo = { GUILD = { r = 0.1, g = 0.9, b = 0.2 } }
  NUM_CHAT_WINDOWS = 2
  ERR_TOO_MANY_CHAT_CHANNELS = "You have joined too many channels."
  Enum = { SendAddonMessageResult = {} }
  StaticPopupDialogs = {}
  C_Timer = { After = function(d, fn) env.timers[#env.timers + 1] = { at = env.clock + d, fn = fn } end,
              NewTicker = function() return { Cancel = function() end } end }
  -- Channels: joined with a password, numbered.
  function JoinTemporaryChannel(name, password) env.joined[name] = password end
  function GetChannelName(name)
    local i = 0
    for n in pairs(env.joined) do i = i + 1; if n == name then return (n:sub(1, 4) == "GOSF" and 7 or 5) end end
    return 0
  end
  function LeaveChannelByName(name) env.joined[name] = nil; env.left[#env.left + 1] = name end
  function GetChatWindowChannels(i) if i == 1 then local out = {}; for n in pairs(env.joined) do out[#out + 1] = n; out[#out + 1] = 0 end; return unpack(out) end end
  function ChatFrame_RemoveChannel(frame, name) env.removed[#env.removed + 1] = { frame = frame, name = name } end
  function SendChatMessage(msg, chatType, _, target)
    env.sent[#env.sent + 1] = { msg = msg, chatType = chatType, target = target }
  end
  C_ChatInfo = { SendAddonMessage = function(prefix, text, channel, target)
    env.addon[#env.addon + 1] = { prefix = prefix, text = text, channel = channel, target = target }
    return true
  end, RegisterAddonMessagePrefix = function() return true end }
  C_FriendList = { IsIgnored = function(n) return env.ignored[n] == true end, SendWho = function() end,
                   SetWhoToUi = function() end }
  C_GuildInfo = { Invite = function(name)
    if game == "forever" then error("ADDON_ACTION_FORBIDDEN") end
    env.invited[#env.invited + 1] = name
  end }
  ChatFrame1 = { shows = true, AddMessage = function(_, m, r, g, b) env.added[#env.added + 1] = { m = m, r = r, g = g, b = b } end }
  ChatFrame2 = { shows = false }
  function ChatFrame_ContainsMessageGroup(f, group) return group == "GUILD" and f.shows end
  function ChatFrame_MessageEventHandler(frame, event, ...)
    if env.replayFails then error("no replay") end
    local i = frame == ChatFrame1 and 1 or 2
    env.replayed[i][#env.replayed[i] + 1] = { event = event, args = { ... } }
  end
  local filters = {}
  env.filters = filters
  function ChatFrame_AddMessageEventFilter(event, fn) filters[event] = filters[event] or {}; table.insert(filters[event], fn) end
  local box = { attrs = {}, text = "" }
  function box:GetAttribute(k) return self.attrs[k] end
  function box:GetText() return self.text end
  function box:ParseText() end
  env.box = box
  ChatFrame1EditBox = box
  ChatFrame2EditBox = nil
  function hooksecurefunc(a, b, c)
    if type(a) == "table" then
      local orig = a[b]
      a[b] = function(...) local r = orig(...); c(...); return r end
    end
  end
  local registry = {}
  LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
    GetLibrary = function(_, n) return registry[n] end },
    { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
  GuildOSDB = {}
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test",
              SelfTest = { Register = function() end } }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  dofile(ADDON .. "/Core/WhisperQueue.lua")
  dofile(ADDON .. "/Libs/LibDeflate.lua")
  dofile(ADDON .. "/Libs/LibSerialize.lua")
  dofile(ADDON .. "/Modules/Alliance.lua")
  dofile(ADDON .. "/Modules/AllianceChat.lua")
  dofile(ADDON .. "/Modules/GuildChat.lua")
  dofile(ADDON .. "/Modules/AllianceLink.lua")
  dofile(ADDON .. "/Modules/Family.lua")
  dofile(ADDON .. "/Modules/RecruitEngagement.lua")
  dofile(ADDON .. "/Modules/RecruitmentSystem.lua")
  dofile(ADDON .. "/Modules/ActionQueue.lua")
  GuildOS.State = GuildOS.State or {}
  GuildOS.State.coalesce = GuildOS.State.coalesce or { at = {}, waiting = {} }
  GuildOS.isGuilded = true
  GuildOS.ClassColors = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
  GuildOS.db = { members = {}, settings = { officerMaxRank = 1 },
                 recruitment = { welcomeEnabled = false, welcomeMessage = "", channels = {},
                                 autoInvite = { enabled = true, keyword = "ginv", cooldownSec = 300 } } }
  GuildOS.CommSystem = { MSG_TYPES = { WELCOME_INTENT = "WI", WELCOME_CLAIM = "WC" }, SendMessage = function() end }
  env.officer = true
  GuildOS.IsOfficer = function() return env.officer end
  env.officers = { ["Ofi"] = true }
  GuildOS.IsOfficerByName = function(_, name) return env.officers[name] == true end
  env.published, env.sync = {}, {}
  GuildOS.SyncService = {
    Publish = function(_, dom, act, data) env.published[#env.published + 1] = { dom = dom, act = act, data = data } end,
    On = function(_, dom, fn) env.sync[dom] = fn end,
  }
  -- The companion's block, as CompanionImport:GuildBlock hands it.
  env.block = nil
  GuildOS.CompanionImport = { GuildBlock = function() return env.block end }
  GuildOS.Print = function(_, msg) env.printed[#env.printed + 1] = tostring(msg) end
  GuildOS.AllianceChat:Prefs()
  GuildOS.AllianceLink:Initialize()
  GuildOS.Family:Initialize()
  GuildOS.Recruitment:Initialize()
  -- An older client: no FamilyHealth at all (it knows neither "ping" nor "pong").
  if not old then
    dofile(ADDON .. "/Modules/FamilyHealth.lua")
    GuildOS.FamilyHealth:Initialize()
  end
  GuildOS.VERSION = "2.10.1"
  return GuildOS
end

local function runTimers(upTo)
  while true do
    table.sort(env.timers, function(a, b) return a.at < b.at end)
    local t = env.timers[1]
    if not t or t.at > upTo then break end
    table.remove(env.timers, 1)
    env.clock = t.at
    t.fn()
  end
  env.clock = upTo
end

-- A line on a channel, as CHAT_MSG_CHANNEL hands it (chanBaseName ninth, the GUID twelfth).
local function channelLine(chan, msg, author, guid)
  fire("CHAT_MSG_CHANNEL", msg, author, "", "", "", "", 0, 7, chan, 0, 1, guid)
end
local function addonLine(chan, text, sender)
  fire("CHAT_MSG_ADDON", GuildOS.Family.PREFIX, text, "CHANNEL", sender, "7. " .. chan, 0, 7, chan)
end

local F, FH, AQ, CH
local function famMsg(kind, gi_, rank_, fields_, sender)
  addonLine(CH, F.EncodeMsg(kind, 3, gi_, rank_, fields_), sender)
end
local function famLine(kind, gi_, rank_, fields_, sender)
  channelLine(CH, F.JobLine(F.EncodeMsg(kind, 3, gi_, rank_, fields_)), sender)
end
local function addonsOf(kind)
  local out = {}
  for _, a in ipairs(env.addon) do
    if a.prefix == F.PREFIX and a.text:find("^1\t" .. kind .. "\t") then out[#out + 1] = a end
  end
  return out
end
local function channelSent()
  local out = {}
  for _, m in ipairs(env.sent) do if m.chatType == "CHANNEL" then out[#out + 1] = m end end
  return out
end
local function start(game, guild, rank, over, old)
  load(game, guild, rank, old)
  F, FH, AQ = GuildOS.Family, GuildOS.FamilyHealth, GuildOS.ActionQueue
  env.block = { guild = guild, at = 1790999000, family = contract(over) }
  env.roster = { { "Ana", rank } }
  fire("PLAYER_ENTERING_WORLD")
  runTimers(130)
  CH = F:ChannelName()
end
local NOTFULL = { full = false, guilds = { { name = MAIN, main = true, self = true, members = 700, cap = 1000 },
                                           { name = BRANCH, members = 12, cap = 1000 } } }
local NOTFULL_B = { full = false, guilds = { { name = MAIN, main = true, members = 700, cap = 1000 },
                                             { name = BRANCH, self = true, members = 12, cap = 1000 } } }

-- ════════════════════════════════════════════════════════════════════════
-- 1. Pure
-- ════════════════════════════════════════════════════════════════════════
start("tbc", MAIN, 0, NOTFULL)
check(FH.Percent(987, 1000) == 98 and FH.Percent(950, 1000) == 95 and FH.Percent(nil, 1000) == nil
  and FH.Percent(5, 0) == nil, "percent of the cap, whole; nil when unknown")
check(FH.Outdated("2.9.24", "2.10.1") == true and FH.Outdated("2.10.1", "2.10.1") == false
  and FH.Outdated("2.11.0", "2.10.1") == false and FH.Outdated("2.9.24-family1", "2.10.1") == true
  and FH.Outdated("test", "2.10.1") == nil, "outdated by dotted numbers; no version: can't tell")
check(FH.Version("2.10.1") == "2.10.1" and FH.Version("2.9.24-family1") and FH.Version("a|cff") == nil
  and FH.Version(("9"):rep(30)) == nil and FH.Version("") == nil, "a version an answer may carry")
check(FH.Nonce("ab12cd") and not FH.Nonce("ab12c") and not FH.Nonce("ab12c!") and not FH.Nonce(nil), "a nonce's shape")
check(#FH.NewNonce() == FH.NONCE_LEN and FH.Nonce(FH.NewNonce()), "a new nonce has the shape")
local p = FH.ReadPong(FH.PongFields("ab12cd", "2.10.1", false, 987, 4))
check(p and p.nonce == "ab12cd" and p.v == "2.10.1" and p.ai == false and p.m == 987 and p.kv == 4, "an answer reads back, the key's version too")
p = FH.ReadPong(FH.PongFields("ab12cd", "bad|v", nil, nil))
check(p and p.v == nil and p.ai == nil and p.m == nil and p.kv == nil, "an answer's unknowns stay unknown")
check(FH.ReadPong({ "x", "2.10.1" }) == nil and FH.ReadPong(nil) == nil, "no nonce: no answer")

local fam = F:Get()
check(FH.CanEditFamily(fam, MAIN, 0) and FH.CanEditFamily(fam, BRANCH, 0), "a guild master of any family guild may change the family's settings")
check(not FH.CanEditFamily(fam, MAIN, 1) and not FH.CanEditFamily(fam, BRANCH, 2) and not FH.CanEditFamily(fam, MAIN, nil),
  "an officer may not (read-only)")
check(not FH.CanEditFamily(fam, "Outra Guilda", 0) and not FH.CanEditFamily(nil, MAIN, 0), "nor a guild master of a guild outside the family")

local rows = FH.BuildRows(fam, {
  mine = MAIN, ownMembers = 987, ownGM = "Ana", ownOfficers = { "Ana", "Bia" },
  heard = { ["Neto"] = { g = BRANCH, r = 0, at = 100 }, ["Raso"] = { g = BRANCH, r = 5, at = 300 },
            ["Neta"] = { g = BRANCH, r = 2, at = 200 } },
  isOfficer = function(g, r) return F.IsOfficerRank(fam, g, r, 1) end,
  seen = { [BRANCH] = 50 }, vers = { [BRANCH] = { Neto = { v = "2.9.0" }, Neta = { v = "2.10.1" } } },
  inv = { [BRANCH] = { ai = false } }, ours = "2.10.1", canHear = true })
check(#rows == 2 and rows[1].mine and rows[1].members == 987 and rows[1].membersFrom == "roster" and rows[1].pct == 98
  and rows[1].gm == "Ana" and #rows[1].officers == 2 and rows[1].lastSeen == nil, "our row: the roster's count, guild master and officers")
check(rows[2].members == 12 and rows[2].membersFrom == "site" and rows[2].cap == 1000, "another guild: the site's count")
check(rows[2].gm == "Neto" and #rows[2].officers == 2 and rows[2].lastSeen == 200,
  "its officers heard (never a member), rank 0 the guild master, the newest officer heard")
check(rows[2].outdated == 1 and rows[2].versions[1].who == "Neta" and not rows[2].versions[1].outdated
  and rows[2].versions[2].outdated, "the officers' versions, the older ones marked")
check(rows[2].autoInvite == false, "their auto-invite as answered")
local f2 = contract({ full = false, guilds = { { name = MAIN, main = true, self = true }, { name = BRANCH } } })
local r2 = FH.BuildRows(F.Read(f2, MAIN), { mine = MAIN, mem = { [BRANCH] = { m = 40 } } })
check(r2[2].members == 40 and r2[2].membersFrom == "answer" and r2[2].cap == FH.CAP_DEFAULT and r2[1].members == nil,
  "no count from the site: an answer's, the game's cap by default; no roster: unknown")

local DAY = 86400
local T = 100 * DAY
local function kinds(list)
  local out = {}
  for _, a in ipairs(list) do out[#out + 1] = a.kind .. ":" .. a.guild end
  table.sort(out)
  return table.concat(out, ",")
end
local A = { { name = MAIN, mine = true, pct = 95, canHear = true }, { name = BRANCH, pct = 94, lastSeen = T - 4 * DAY, canHear = true } }
check(kinds(FH.Alerts(A, { now = T })) == "full:" .. MAIN .. ",quiet:" .. BRANCH, "nearly full at 95% by default; no officer in 3 days")
check(kinds(FH.Alerts(A, { now = T, fullPct = 96, quietDays = 5 })) == "", "the thresholds are the player's")
check(kinds(FH.Alerts(A, { now = T, fullPct = 90 })) == "full:" .. MAIN .. ",full:" .. BRANCH .. ",quiet:" .. BRANCH, "a lower threshold")
local never = { { name = BRANCH, canHear = true } }
check(kinds(FH.Alerts(never, { now = T, since = T - 4 * DAY })) == "quiet:" .. BRANCH, "never heard, after listening 3 days: quiet")
check(kinds(FH.Alerts(never, { now = T, since = T - DAY })) == "", "not before listening that long")
check(kinds(FH.Alerts({ { name = BRANCH, lastSeen = T - 9 * DAY } }, { now = T, since = 0 })) == "",
  "where this client cannot hear, never quiet (can't tell)")
check(kinds(FH.Alerts({ { name = BRANCH, autoInvite = false } }, { now = T, target = BRANCH })) == "noinvite:" .. BRANCH
  and kinds(FH.Alerts({ { name = BRANCH, autoInvite = false } }, { now = T, target = MAIN })) == ""
  and kinds(FH.Alerts({ { name = BRANCH } }, { now = T, target = BRANCH })) == "",
  "the target's auto-invite off, only when answered so")

local log = {}
for i = 1, 60 do FH.LogAdd(log, { n = "P" .. i, g = BRANCH, s = "sent", dir = "out" }, 1000 + i) end
check(#log == FH.LOG_MAX and log[1].n == "P60" and log[#log].n == "P11", "the log keeps the newest LOG_MAX")
FH.LogAdd(log, { n = "New", s = "sent", dir = "out" }, 1061 + FH.LOG_TTL)
check(#log == 1 and log[1].n == "New", "and none older than LOG_TTL")
check(FH.LogSet(log, "new-Realm", "taken", "Neto (" .. BRANCH .. ")", 5) and log[1].s == "taken" and log[1].by:find("Neto"),
  "a took names the entry by its name, any realm or capitals")
check(not FH.LogSet(log, "Nobody", "taken", "x", 5), "a took for nobody of ours: nothing")
log = {}
FH.LogAdd(log, { n = "Old", s = "sent", dir = "out" }, 0)
FH.LogAdd(log, { n = "Fresh", s = "received", dir = "in" }, FH.LOST_AFTER)
check(FH.LogExpire(log, FH.LOST_AFTER + 1) == 1 and log[2].s == "lost" and log[1].s == "received", "open past LOST_AFTER: lost")

-- ════════════════════════════════════════════════════════════════════════
-- 2. The test path, from the main's officer (Anniversary: the channel takes addon messages)
-- ════════════════════════════════════════════════════════════════════════
check(GuildOS.Compat.ChannelAddonOK() and FH:CanHear(), "Anniversary: the channel carries addon messages")
local ch = FH:Channel()
check(ch.joined and ch.addonOK and not ch.refused and not ch.held, "the channel: joined, addon messages OK")
local n0 = #addonsOf("ping")
local ok, via = FH:TestPath()
check(ok and via == "addon" and #addonsOf("ping") == n0, "the test goes from a timer, never inside the click")
runTimers(env.clock)
local ping = addonsOf("ping")[n0 + 1]
local nonce = FH:Ping().nonce
check(ping and ping.text == "1\tping\t3\t1\t0\t" .. nonce and ping.target == 7, "a ping with its nonce on the family channel")
local again, why, left = FH:TestPath()
check(not again and why == "wait" and left and left > 0, "one test a PING_GAP")
env.clock = env.clock + 1
famMsg("pong", 2, 0, { nonce, "2.9.0", "0", "15", "3" }, "Neto-Realm")
famMsg("pong", 2, 1, { "zz99zz", "2.10.1", "1", "15" }, "Neta-Realm")
local P = FH:Ping()
check(P.answers["Neto"] and P.answers["Neto"].guild == BRANCH and P.answers["Neto"].v == "2.9.0" and P.answers["Neto"].kv == 3
  and not P.answers["Neta"],
  "the answers to our nonce are listed; another test's are not")
local store = FH:Store()
check(store.vers[BRANCH].Neta.v == "2.10.1" and store.vers[BRANCH].Neto.v == "2.9.0" and store.inv[BRANCH].ai == true,
  "every answer heard keeps its guild's versions and auto-invite")
runTimers(env.clock + FH.PING_WAIT)
check(FH:Ping().done, "the wait ends")
famMsg("pong", 2, 0, { nonce, "2.10.1", "0", "15" }, "Late-Realm")
check(not FH:Ping().answers["Late"], "an answer after the wait is not listed")
store.inv[BRANCH] = { ai = false }
rows = FH:Rows()
check(rows[2].outdated >= 1 and rows[2].autoInvite == false and rows[2].lastSeen, "the tab's rows from what was heard")
check(FH:Target() == BRANCH and kinds(FH:CurrentAlerts(rows)):find("noinvite:" .. BRANCH, 1, true), "the target's auto-invite off is an alert")
local S = FH:Source()
check(S.active and S.source == "site" and S.version == 3 and S.ended == nil and FH:Shown(), "the source and key version, as /gos family status says")
local R = FH:Routing()
check(R.main == MAIN and R.order[1] == MAIN and R.target == BRANCH and not R.full, "the routing, as the site set it")
check(FH:CanEdit(), "the main's guild master may change it (on the site)")
check(FH:Pref("fullPct") == 95 and FH:SetPref("fullPct", 120) == 100 and FH:SetPref("fullPct", "80") == 80
  and FH:SetPref("quietDays", 0) == 1 and FH:Pref("quietDays") == 1, "the thresholds, held to their range")

-- A member may not test.
env.rank = 5
check(select(2, FH:TestPath()) == "officer", "only a family officer tests the path")
env.rank = 0

-- ════════════════════════════════════════════════════════════════════════
-- 3. The log: a forward sent, then taken
-- ════════════════════════════════════════════════════════════════════════
check(F:Forward("Recruta-Realm") == true, "a forward goes")
runTimers(env.clock)
local L1 = FH:Log()[1]
check(L1 and L1.n == "Recruta-Realm" and L1.g == BRANCH and L1.s == "sent" and L1.dir == "out", "the log says it was sent, and where")
env.clock = env.clock + 5
famMsg("took", 2, 0, { "Recruta-Realm" }, "Neto-Realm")
check(FH:Log()[1].s == "taken" and FH:Log()[1].by == "Neto (" .. BRANCH .. ")", "taken, and by whom")
check(F:Forward("Victim|cffff0000x", BRANCH) == false and FH:Log()[1].n == "Recruta-Realm", "a forward that did not go is not logged")

-- ════════════════════════════════════════════════════════════════════════
-- 4. The answer, on the branch's officer
-- ════════════════════════════════════════════════════════════════════════
start("tbc", BRANCH, 0, NOTFULL_B)
env.roster = { { "Ana", 0 }, { "Ofi", 0 }, { "Raso", 6 } }
local nP = #addonsOf("pong")
famMsg("ping", 1, 0, { "abc123" }, "Chefe-Realm")
check(#addonsOf("pong") == nP, "never inside the event: from a timer")
runTimers(env.clock + FH.ANSWER_MAX + 1)
local pong = addonsOf("pong")[nP + 1]
check(pong and pong.text == "1\tpong\t3\t2\t0\tabc123\t2.10.1\t1\t3\t3",
  "a family officer answers by itself: nonce, version, auto-invite, members, the key's version")
env.clock = env.clock + 10
famMsg("ping", 1, 0, { "abc123" }, "Chefe-Realm")
runTimers(env.clock + FH.ANSWER_MAX + 1)
check(#addonsOf("pong") == nP + 1, "once a nonce")
env.clock = env.clock + 10
famMsg("ping", 1, 5, { "def456" }, "Raso-Realm")
famMsg("ping", 1, 0, { "bad!!x" }, "Chefe-Realm")
runTimers(env.clock + FH.ANSWER_MAX + 1)
check(#addonsOf("pong") == nP + 1, "never to a member who is no officer, nor a malformed nonce")
env.clock = env.clock + 10
famMsg("ping", 1, 0, { "ggg111" }, "Chefe-Realm")
famMsg("ping", 1, 1, { "hhh222" }, "Chefa-Realm")
runTimers(env.clock + FH.ANSWER_MAX + 1)
check(#addonsOf("pong") == nP + 2, "one answer an ANSWER_GAP, whoever asks")
env.rank = 6
env.roster[1][2] = 6
env.clock = env.clock + 10
famMsg("ping", 1, 0, { "iii333" }, "Chefe-Realm")
runTimers(env.clock + FH.ANSWER_MAX + 1)
check(#addonsOf("pong") == nP + 2, "a member never answers")
env.rank, env.roster[1][2] = 0, 0

-- A job received, then taken by another officer of ours.
env.clock = env.clock + 10
famMsg("fwd", 1, 0, { "Novo-Realm", "2" }, "Chefe-Realm")
local Lin = FH:Log()[1]
check(Lin and FH.SameName(Lin.n, "Novo") and Lin.s == "received" and Lin.dir == "in" and Lin.g == MAIN and AQ:Pending() == 1,
  "a job received is logged, the queue as before")
env.officers["Ofi-Realm"] = true
famMsg("took", 2, 0, { "Novo-Realm" }, "Ofi-Realm")
check(FH:Log()[1].s == "taken" and FH:Log()[1].by:find("^Ofi") and AQ:Pending() == 0,
  "another officer of ours took it: logged, and off the queue (Family's handler still runs)")

-- ════════════════════════════════════════════════════════════════════════
-- 5. WoW: Forever, no channel probe: the line fallback, and nobody can answer
-- ════════════════════════════════════════════════════════════════════════
start("forever", MAIN, 0, NOTFULL)
check(not FH:CanHear() and not FH:Channel().addonOK, "WoW: Forever without a probe: addon messages limited (can't tell)")
check(FH:Channel().check and FH:Channel().check:find("Hidden channel check: pending", 1, true)
  and not FH:Channel().check:find("/gos", 1, true), "the channel card says the automatic check is pending, no command to type (#535)")
local nA, nS = #env.addon, #channelSent()
ok, via = FH:TestPath()
local line = channelSent()[nS + 1]
check(ok and via == "line" and #env.addon == nA and line and line.msg == "~1~ping~3~1~0~" .. FH:Ping().nonce and line.target == 7,
  "the ping as a \"~\" line of the channel from the click, no addon message")
start("forever", BRANCH, 0, NOTFULL_B)
famLine("ping", 1, 0, { "abc123" }, "Chefe-Realm")
runTimers(env.clock + FH.ANSWER_MAX + 1)
check(FH:State().answered["abc123"] and #addonsOf("pong") == 0 and #channelSent() == 0,
  "a ping line is read, but no answer can go from a timer here (and never a line without a key press)")

-- The family ended (two blocks of different hours naming none, ADR-0049): the tab still shows, with "ended at vN".
env.block = { guild = BRANCH, at = 1791000000, family = nil }
F:SyncSite()
check(FH:Source().active, "one block naming none ends nothing")
env.block = { guild = BRANCH, at = 1791003600, family = nil }
F:SyncSite()
S = FH:Source()
check(not S.active and S.ended == 3 and FH:Shown() and #FH:Rows() == 0, "an ended family: the tab shows \"ended at v3\"")

-- ════════════════════════════════════════════════════════════════════════
-- 6. An older client (no FamilyHealth) ignores the new kinds
-- ════════════════════════════════════════════════════════════════════════
start("tbc", BRANCH, 0, NOTFULL_B, true)
check(GuildOS.FamilyHealth == nil and F.LINE_KINDS.ping == nil, "an older client knows no ping")
local na, ns, dropped = #env.addon, #env.sent, F.stats.msgDropped
famMsg("ping", 1, 0, { "abc123" }, "Chefe-Realm")
famMsg("pong", 1, 0, { "abc123", "2.10.1", "1", "5" }, "Chefe-Realm")
env.clock = env.clock + 10
famLine("ping", 1, 0, { "abc123" }, "Chefe-Realm")
runTimers(env.clock + 10)
check(#env.addon == na and #env.sent == ns, "it sends nothing back")
check(F.stats.msgDropped == dropped + 1, "the line of an unknown kind is dropped, as any but \"fwd\"")
check(#env.added == 0, "and nothing is drawn in the chat")

print(string.format("family-health: %d checks passed", checks))
