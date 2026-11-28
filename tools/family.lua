-- The guild family (site spec 127, issue #449), run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua,
-- Core/WhisperQueue.lua, Libs (LibDeflate, LibSerialize), Modules/Alliance.lua, Modules/AllianceChat.lua,
-- Modules/GuildChat.lua, Modules/AllianceLink.lua, Modules/Family.lua, Modules/RecruitEngagement.lua,
-- Modules/RecruitmentSystem.lua and Modules/ActionQueue.lua under a stubbed client.
--
-- Proves:
--   * GOSGILD1's `family` is held to its shape (Family.Read): every malformed field refuses the whole of it, the
--     ranks of a branch are ten whole numbers 0..9 or left out, recruitTo needs `full` and a branch; a read family
--     reads again as itself (the relay);
--   * its guilds are ours by SameGuildName (capitals aside), the branch's ranks map to the main's, the main's officer
--     rule decides who is an officer of the family, and recruitTo names the branch while the main is full;
--   * the account's own characters in two guilds of the family are one person;
--   * the officers' relay for members without the companion: only from an officer, never over our own block, never
--     older, its end only of what it relayed;
--   * recruiting while the main is full: the keyword whisper on the main's officer is answered, nothing is invited
--     into the full main, and the officer is told to ask an officer of the branch.
--
--   lua5.1 -e 'ADDON="."' tools/family.lua      (or luajit)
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

local function load(game, guild, rank)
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
  ChehulMesh = { Register = function() end, Whisper = function() return true end, Guild = function() return true end }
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

-- ════════════════════════════════════════════════════════════════════════
-- 1. Pure: the contract
-- ════════════════════════════════════════════════════════════════════════
load("tbc", BRANCH, 2)
local F, Link = GuildOS.Family, GuildOS.AllianceLink

local fam = F.Read(contract(), BRANCH)
check(fam and fam.main == MAIN and #fam.guilds == 2 and fam.key == KEY and fam.version == 3, "the contract reads")
check(fam.mine == BRANCH and fam.guilds[2].self and fam.guilds[2].recruits and fam.guilds[1].members == 976, "its guilds as sent")
check(fam.full and fam.recruitTo == BRANCH and fam.ranks[BRANCH][3] == 1, "full, recruitTo and the ranks")
check(F.Read(contract(), "netos da horda") ~= nil, "our guild by SameGuildName, capitals aside")
check(F.Read(contract(), "Outra Guilda") == nil, "a family that does not name our guild is not ours")
check(F.Read(contract(), MAIN) == nil, "nor one whose `self` is another guild than ours")
local again = F.Read(fam, BRANCH)
check(again and F.Same(again, fam), "a read family reads again as itself (the officers' relay sends it so)")

local function bad(over, what) check(F.Read(contract(over), BRANCH) == nil, what) end
bad({ v = 2 }, "another contract version is nothing")
bad({ key = "short" }, "a key that is not 32 characters")
bad({ key = KEY:sub(1, 31) .. "-" }, "a key with a character outside A-Za-z0-9")
bad({ version = 0 }, "version 0")
bad({ version = 2.5 }, "a version that is not whole")
bad({ version = 0 / 0 }, "a version that is NaN")
bad({ main = "Filhos|cffff0000" }, "a name with a bar")
bad({ main = "Filhos\nda Horda" }, "a name of two lines")
bad({ main = string.rep("a", 65) }, "a name of 65 characters")
bad({ guilds = { { name = MAIN, main = true } } }, "a family of one guild")
local six = { { name = MAIN, main = true } }
for i = 2, 6 do six[i] = { name = "G" .. i } end
six[2].self = true
bad({ guilds = six }, "six guilds")
bad({ guilds = { { name = BRANCH, self = true }, { name = MAIN, main = true } } }, "the main not first")
bad({ guilds = { { name = MAIN, main = true }, { name = BRANCH, self = true, main = true } } }, "two mains")
bad({ guilds = { { name = MAIN, main = true }, { name = "filhos da horda", self = true } } }, "a guild twice, capitals aside")
bad({ guilds = { { name = MAIN, main = true }, { name = BRANCH, self = true, members = -1 } } }, "a negative count")
bad({ guilds = { { name = MAIN, main = true }, { name = BRANCH, self = true, recruits = "yes" } } }, "a flag that is not a boolean")
bad({ guilds = { { name = MAIN, main = true }, "Netos" } }, "a guild that is not a table")
bad({ ranks = "0,1,2" }, "ranks that are not a table")
bad({ main = "Outra" }, "a `main` that is not the first guild's")
check(F.Read(contract({ ranks = { [BRANCH] = { 0, 1, 2, 3, 4, 5, 6, 7, 8 } } }), BRANCH).ranks[BRANCH] == nil, "nine ranks: left out")
check(F.Read(contract({ ranks = { [BRANCH] = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10 } } }), BRANCH).ranks[BRANCH] == nil, "a rank of 10: left out")
check(F.Read(contract({ ranks = { [BRANCH] = { 0, 1.5, 2, 3, 4, 5, 6, 7, 8, 9 } } }), BRANCH).ranks[BRANCH] == nil, "a rank that is not whole")
check(next(F.Read(contract({ ranks = { [MAIN] = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, Outra = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 } } }), BRANCH).ranks) == nil,
  "the main's ranks and a guild of no family are left out")
local nofull = F.Read(contract({ full = false }), BRANCH)
check(nofull and not nofull.full and nofull.recruitTo == nil, "recruitTo without full is nothing")
check(F.Read(contract({ recruitTo = MAIN }), BRANCH).recruitTo == nil, "recruitTo the main is nothing")
check(F.Read(contract({ recruitTo = "Outra" }), BRANCH).recruitTo == nil, "recruitTo no guild of the family is nothing")

-- Ranks and the officer rule.
check(F.MainRank(fam, MAIN, 3) == 3, "the main's ranks are its own")
check(F.MainRank(fam, BRANCH, 0) == 0 and F.MainRank(fam, BRANCH, 2) == 1 and F.MainRank(fam, BRANCH, 3) == 3, "a branch's map through ranks")
check(F.MainRank(fam, "netos da horda", 9) == 9, "by SameGuildName")
check(F.MainRank(fam, BRANCH, 10) == nil and F.MainRank(fam, BRANCH, -1) == nil and F.MainRank(fam, "Outra", 0) == nil, "out of range or no family: none")
local noRanks = F.Read(contract({ ranks = {} }), BRANCH)
check(F.MainRank(noRanks, BRANCH, 0) == nil, "a branch the site sent no ranks for maps to nothing")
check(F.IsOfficerRank(fam, BRANCH, 2, 1) and not F.IsOfficerRank(fam, BRANCH, 3, 1), "a branch's rank 2 is the main's 1: an officer")
check(F.IsOfficerRank(fam, BRANCH, 3, 3) and not F.IsOfficerRank(noRanks, BRANCH, 0, 9), "the main's threshold decides")
local to, main = F.Recruit(fam)
check(to == BRANCH and main == MAIN and F.Recruit(nofull) == nil, "recruitTo while the main is full")


-- ════════════════════════════════════════════════════════════════════════
-- 2. A client of the branch
-- ════════════════════════════════════════════════════════════════════════
check(not F:Active() and F:Guilds()[1] == nil and not F:IsFamilyGuild(MAIN), "no block: no family")
env.block = { guild = BRANCH, at = 1790999000, family = contract() }
env.roster = { { "Ana", 2 }, { "Ofi", 0 }, { "Neto", 5 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
check(F:Active() and #F:Guilds() == 2 and F:Mine() == BRANCH and not F:IsMain(), "the block's family is in force")
check(F:IsFamilyGuild("FILHOS DA HORDA") and F:IsFamilyGuild(BRANCH) and not F:IsFamilyGuild("Outra"), "IsFamilyGuild, SameGuildName's rules")
check(F:IsOtherGuild(MAIN) and not F:IsOtherGuild(BRANCH), "the other guilds of the family")
check(F:MainRankOf(BRANCH, 2) == 1 and F:Full() and F:RecruitTo() == BRANCH and F:Redirect() == nil, "ranks, full, recruitTo; a branch redirects nothing")
GuildOSDB.accountChars = { ["Ana-Realm"] = { name = "Ana", guild = BRANCH }, ["Alt-Realm"] = { name = "Alt", guild = MAIN },
                           ["Fora-Realm"] = { name = "Fora", guild = "Outra" } }
check(F:SamePerson("Ana-Realm", "Alt-Realm") and not F:SamePerson("Ana-Realm", "Fora-Realm"), "this account's own characters in the family")
check(F:AltsLine("Ana-Realm") == "In the family: Alt (" .. MAIN .. ")" and F:AltsLine("Fora-Realm") == nil, "the member card's line")
check(env.published[#env.published].dom == "family" and env.published[#env.published].act == "site", "an officer with the block tells the guild")
-- The block names none: the family ends.
env.block = { guild = BRANCH, at = 1790999600 }
F:SyncSite()
check(not F:Active() and GuildOS.db.familyGone == 3, "a block that names none ends it")
check(env.published[#env.published].data.gone == 3, "and the officer tells the guild")

-- ════════════════════════════════════════════════════════════════════════
-- 3. The relay, on a member without the companion
-- ════════════════════════════════════════════════════════════════════════
load("tbc", BRANCH, 5)
F = GuildOS.Family
env.officer = false
env.roster = { { "Ana", 5 }, { "Ofi", 0 } }
local relay = env.sync.family
relay({ act = "site", data = { f = contract(), at = 1790999000 } }, "Ninguem")
check(not F:Active(), "a relay from a member is refused")
relay({ act = "site", data = { f = contract({ key = "x" }), at = 1790999000 } }, "Ofi")
check(not F:Active(), "a relay that is not the contract is refused")
relay({ act = "site", data = { f = contract(), at = 1790999000 } }, "Ofi")
check(F:Active() and GuildOS.db.familySite.relayed, "an officer's relay is taken")
relay({ act = "site", data = { f = contract({ version = 2, key = KEY2 }), at = 1790999900 } }, "Ofi")
check(GuildOS.db.familySite.version == 3, "an older version never replaces it")
relay({ act = "site", data = { f = contract({ full = false }), at = 1790998000 } }, "Ofi")
check(GuildOS.db.familySite.full == true, "nor an older block of the same version")
relay({ act = "site", data = { f = contract({ full = false }), at = 1790999100 } }, "Ofi")
check(GuildOS.db.familySite.full == nil, "a newer block of it does")
relay({ act = "site", data = { gone = 2 } }, "Ofi")
check(F:Active(), "an end of an older version ends nothing")
relay({ act = "site", data = { gone = 3 } }, "Ofi")
check(not F:Active() and GuildOS.db.familyGone == 3, "its end ends it")
relay({ act = "site", data = { f = contract(), at = 1790999999 } }, "Ofi")
check(not F:Active(), "and the version that ended does not come back")
env.block = { guild = BRANCH, at = 1790999000, family = contract({ version = 5, key = KEY2 }) }
relay({ act = "site", data = { f = contract({ version = 6 }), at = 1790999999 } }, "Ofi")
check(not GuildOS.db.familySite or not GuildOS.db.familySite.relayed, "never over this client's own block")


-- ════════════════════════════════════════════════════════════════════════
-- 4. The full main's officer: the keyword whisper goes to the branch
-- ════════════════════════════════════════════════════════════════════════
load("tbc", MAIN, 0)
F = GuildOS.Family
env.block = { guild = MAIN, at = 1790999000, family = contract({ guilds = {
  { name = MAIN, main = true, self = true, members = 990, cap = 1000 },
  { name = BRANCH, members = 12, cap = 1000, recruits = true } } }) }
env.roster = { { "Ana", 0 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
check(F:IsMain() and F:Redirect() == BRANCH, "the main is full: newcomers go to the branch")
check(F:MainOfficerMax() == 1 and F:IsOfficer(MAIN, 1), "the main's officer rule is its own threshold")
local lines = F:BadgeLines()
check(F:BadgeText() == "Family: " .. MAIN .. " \194\183 " .. BRANCH and lines[1]:find("990/1000", 1, true)
  and lines[#lines] == MAIN .. " is full: newcomers go to " .. BRANCH .. ".", "the members tile's badge and tooltip")
local nInvited = #env.invited
fire("CHAT_MSG_WHISPER", "ginv", "Recruta-Realm")
runTimers(env.clock + 30)
check(#env.invited == nInvited and GuildOS.ActionQueue:Pending() == 0, "nothing is invited to the full main")
local reply
for _, s in ipairs(env.sent) do if s.chatType == "WHISPER" then reply = s end end
check(reply and reply.target == "Recruta-Realm" and reply.msg == MAIN .. " is full. You will be invited to " .. BRANCH .. ", the family's other guild.",
  "the newcomer is told where they go")
local askAny = false
for _, p in ipairs(env.printed) do if p:find("Ask an officer of " .. BRANCH .. " to invite them", 1, true) then askAny = true end end
check(askAny, "the main's officer is told to ask an officer of the branch")
local nSent = #env.sent
fire("CHAT_MSG_WHISPER", "ginv", "Recruta-Realm")
check(#env.sent == nSent, "once a cooldown")

print(("family: %d checks passed"):format(checks))
