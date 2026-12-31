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
--   * the hidden channel is named from the key (GOSF.., 16 characters, letters and digits) and joined with it, taken
--     out of the chat frames, left when the key changes or the family ends;
--   * the player's /g goes on it inside the key press; a family guild's line is drawn as /g with its guild's tag and
--     the speaker's class colour, in the guild chat's colour where the frame takes no replay; never our own echo, our
--     own guild's line, an ignored player's, a secret one or an unknown guild's; the player's switch hides it; a
--     guild in an alliance too draws a family guild's /g once;
--   * the addon messages ("hi", "inv", "took"): a sender on our roster is of our guild at its roster rank, one claiming
--     our guild and not on it is refused, another version's or a burst's are dropped; a claim never moves the
--     main officers' threshold; the account's characters only with the player's consent and never one declined in
--     the alt prompt (both sides must say it); a newcomer gets our hello once; the invite job only from an officer of
--     the full main, a name of a character's shape, with the auto-invite on and its filters, always behind this
--     officer's key press or click, as that member's request, and taken off the other officers' queues once taken;
--   * one key press's channel lines are shared between the family's and the alliance's channel, and a line heard on
--     both is drawn once, never skipped only for its guild; the password is derived from the key; a guild the game
--     does not answer for a moment does not leave the channel;
--   * the family's end is its key and version: a new family with another key is taken, an old end ends nothing else;
--   * the officers' relay for members without the companion: only from an officer, never over our own block, never
--     older, its end only of what it relayed;
--   * ADR-0049: a member hands its copy on ("have") naming the officer it came from, taken only when that officer is
--     one on the roster, never an end; the newest key wins (the higher version within one hour); one block naming no
--     family ends nothing, and an end gives way to a newer block of the family; no family held asks again (now and
--     then, an officer coming online, the first roster), and a copy waits for the roster rather than being lost;
--   * recruiting while the main is full: the keyword whisper on the main's officer is answered and handed to the
--     branch with the whole name, nothing invited there (nor with no branch named); the branch's officer invites (the queue on Anniversary, the /ginvite line to
--     copy with its note on WoW: Forever);
--   * /gos family status never says the key;
--   * an officer's hand-off by hand (Family:Forward, "fwd"): to any other guild, the main full or not, the default
--     guild (recruitTo, then room), the slash command's words, the right-click menu's entry, the honest line to the
--     officer, the opt-in whisper, the sender's gap; taken only from a family officer, for this guild, through the bans.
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
  GuildOS.ClassColors = { MAGE = { r = 0.25, g = 0.78, b = 0.92 }, HUNTER = { r = 0.67, g = 0.83, b = 0.45 } }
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

-- A line on a channel, as CHAT_MSG_CHANNEL hands it (chanBaseName ninth, the GUID twelfth).
local function channelLine(chan, msg, author, guid)
  fire("CHAT_MSG_CHANNEL", msg, author, "", "", "", "", 0, 7, chan, 0, 1, guid)
end
local function addonLine(chan, text, sender)
  fire("CHAT_MSG_ADDON", GuildOS.Family.PREFIX, text, "CHANNEL", sender, "7. " .. chan, 0, 7, chan)
end
local function pressEnter(chatType, text)
  env.box.attrs.chatType, env.box.text = chatType, text
  env.box:ParseText(1)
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
-- The name each guild chose for the chat on guildos.me (#685): read where it fits, passed over (never the block) where not.
do
  local c = contract()
  c.guilds[1].short, c.guilds[2].short = "FdH", "bad|one"
  local withShort = F.Read(c, BRANCH)
  check(withShort and withShort.guilds[1].short == "FdH" and withShort.guilds[2].short == nil,
    "a guild's short name rides the family; one out of shape is left out, the block kept")
end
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

-- The channel's name.
local CH = F.ChannelNameFor(KEY)
check(CH:match("^GOSF[0-9a-z]+$") and #CH == 16 and #CH <= 31, "GOSF and twelve base-36 characters, under the 31 the game keeps")
check(F.ChannelNameFor(KEY) == CH and F.ChannelNameFor(KEY2) ~= CH, "the same key, the same channel; another key, another")
check(CH ~= Link.ChannelNameFor("TAG", KEY) and CH:sub(1, 4) ~= "GOSA", "never an alliance's channel")
local PW, PW2 = F.ChannelPasswordFor(KEY), F.ChannelPasswordFor(KEY2)
check(PW:match("^[0-9a-z]+$") and #PW == 16 and PW ~= KEY and PW ~= CH and PW2 ~= PW, "the password: 16 base-36 characters of the key's hash, never the key")

-- The invite job's name.
local IN = F.InviteName
check(IN("Recruta") and IN("Recruta-Realm") and IN("Chehul Costa") and IN("Chehul-Costa") and IN("Zoë-Area52")
  and IN("Bob-Mal'Ganis"), "a character's shape: letters, a Forever surname, a realm")
check(not IN("Victim|cffff0000x") and not IN("a\nb") and not IN("Bob Ana Lia") and not IN("Bob!") and not IN("1Bob")
  and not IN("") and not IN(string.rep("a", 97)) and not IN("Bob-") and not IN(" Bob"), "anything else is refused")

-- The family's end, by key first.
local G = { version = 3, key = KEY }
check(F.Ended(G, { key = KEY, version = 3 }) and F.Ended(G, { key = KEY, version = 2 }), "an end covers its key's versions up to its own")
check(not F.Ended(G, { key = KEY, version = 4 }) and not F.Ended(G, { key = KEY2, version = 1 }), "never a newer version, nor another key's")

-- The addon messages.
local msg = F.EncodeMsg("hi", 3, 2, 4, { "-", "Ana-Realm@2" })
check(msg == "1\thi\t3\t2\t4\t-\tAna-Realm@2", "a message reads as documented")
local k, v, gi, r, fields = F.DecodeMsg(msg)
check(k == "hi" and v == 3 and gi == 2 and r == 4 and fields[2] == "Ana-Realm@2", "and decodes")
check(select(4, F.DecodeMsg(F.EncodeMsg("inv", 3, 1, nil, { "Bob" }))) == nil, "no rank is nil")
local long = {}
for i = 1, 40 do long[i] = "Character" .. i .. "-Realm@1" end
check(#F.EncodeMsg("hi", 3, 1, 0, long) <= 255, "a message is cut to 255 bytes, a whole field at a time")
check(F.DecodeMsg("2\thi\t3\t1\t0") == nil and F.DecodeMsg("1\tHI\t3\t1\t0") == nil and F.DecodeMsg("1\thi\t3\t9\t0") == nil
  and F.DecodeMsg("1\thi\t3\t1") == nil and F.DecodeMsg("1\thi\tx\t1\t0") == nil, "malformed messages are nothing")

-- A line's guild: by its code, and the name it says.
check(F.GuildOfLine(fam, Link.Code(MAIN), MAIN) == MAIN and F.GuildOfLine(fam, Link.Code(MAIN), nil) == MAIN, "by code and name")
check(F.GuildOfLine(fam, Link.Code(MAIN), "Outra") == nil and F.GuildOfLine(fam, "zzz", nil) == nil, "a name or code of no family guild")
check(F.GuildOfLine(fam, Link.Code(MAIN), "filhos da horda") == MAIN, "a name capitals aside")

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
check(env.joined[CH] == PW, "the channel is joined with the key's derived password")
local removedOurs = false
for _, rm in ipairs(env.removed) do if rm.name == CH then removedOurs = true end end
check(removedOurs, "and taken out of the chat frames")
check(GuildOS.db.familyJoined and GuildOS.db.familyJoined[GuildOS:GetPlayerKey("Ana", "Realm")].key == KEY, "recorded per character")
check(env.filters.CHAT_MSG_CHANNEL[2](nil, "CHAT_MSG_CHANNEL", "x", "Bob", "", "", "", "", 0, 7, CH) == true, "its raw lines never print")
check(env.filters.CHAT_MSG_CHANNEL[2](nil, "CHAT_MSG_CHANNEL", "x", "Bob", "", "", "", "", 0, 1, "General") == false, "General's do")
check(env.published[#env.published].dom == "family" and env.published[#env.published].act == "site", "an officer with the block tells the guild")

-- The shared /g, out.
pressEnter("GUILD", "boa noite familia")
local out
for _, s in ipairs(env.sent) do if s.chatType == "CHANNEL" and s.target == 7 then out = s end end
check(out and out.msg == "g" .. Link.Code(BRANCH) .. " " .. BRANCH .. "# boa noite familia", "a /g goes on the family channel, inside the key press")
local before = #env.sent
pressEnter("OFFICER", "so oficiais")
check(#env.sent == before, "officer chat never does")

-- The shared /g, in.
local line = Link.Split("G", Link.Code(MAIN), "ola netos", MAIN)[1]
channelLine(CH, line, "Bob-Realm", "Player-1-B")
local rp = env.replayed[1][#env.replayed[1]]
check(rp and rp.event == "CHAT_MSG_GUILD" and rp.args[1]:find("[" .. MAIN .. "]", 1, true) and not rp.args[1]:find("Family", 1, true) and rp.args[1]:find("ola netos", 1, true),
  "a line of the main is drawn as /g, its guild in front")
check(#env.replayed[2] == 0, "only in the frames that show /g")
check(GuildOS.GuildChat:AlliedLog()[1].g == MAIN and GuildOS.GuildChat:AlliedLog()[1].c == "MAGE", "and in the Hall's guild chat, with the class")
local shown = F.stats.shown
channelLine(CH, Link.Split("G", Link.Code(BRANCH), "nossa", BRANCH)[1], "Neto-Realm")
check(F.stats.shown == shown, "our own guild's line is not drawn: the game already did")
channelLine(CH, line, "Ana-Realm")
check(F.stats.shown == shown, "nor our own echo")
channelLine(CH, Link.Split("G", Link.Code("Outra"), "oi", "Outra")[1], "Zed-Realm")
check(F.stats.shown == shown and F.stats.dropped > 0, "nor an unknown guild's")
env.ignored["Iggy-Realm"] = true
channelLine(CH, line, "Iggy-Realm")
check(F.stats.shown == shown, "nor an ignored player's")
env.secret["segredo"] = true
channelLine(CH, "segredo", "Bob-Realm")
check(F.stats.shown == shown, "nor a secret one")
F:SetBridge(false)
channelLine(CH, line, "Bob-Realm")
check(F.stats.shown == shown and F.stats.withheld == 1 and not F:Bridge(), "the player's switch hides it")
GuildOS.Family:HandleCommand("gchat on")
check(F:Bridge(), "/gos family gchat on brings it back")
env.replayFails = true
channelLine(CH, line, "Bob-Realm", "Player-1-B")
env.replayFails = false
local a = env.added[#env.added]
check(a and a.r == 0.1 and a.g == 0.9 and a.b == 0.2, "a frame that takes no replay prints it in the guild chat's colour")
check(a.m:find(MAIN .. "]", 1, true) and a.m:find("|cff" .. GuildOS:GetClassColorHex("MAGE"), 1, true), "tagged, the speaker in their class colour")
check(F.stats.shown == shown + 1, "counted")
env.replayFails = true
channelLine(CH, line:gsub("ola netos", "sem guid"), "Bob-Realm")
env.replayFails = false
a = env.added[#env.added]
check(a.m:find("sem guid", 1, true) and a.m:find("|cff" .. GuildOS:GetClassColorHex("MAGE"), 1, true),
  "a line with no GUID keeps the class colour an earlier one gave (#708)")
-- #726: a family has no directory. The class the carrying guildmate says colours a speaker never heard with a GUID.
do
  local mage = "|cff" .. GuildOS:GetClassColorHex("MAGE")
  local function said(text, who, guid)
    env.replayFails = true
    channelLine(CH, line:gsub("ola netos", text), who, guid)
    env.replayFails = false
    return env.added[#env.added].m
  end
  local none = Link.noClass.noGuid
  check(not said("sem classe", "Rosa-Realm"):find(mage .. "Rosa", 1, true) and Link.noClass.noGuid == none + 1,
    "nobody knows the class: plain, and counted")
  Link.LearnClass("Rosa", "NOTACLASS", true)
  check(GuildOS.db.alliedClasses.rosa == nil, "a word that is no class is not kept")
  dofile(ADDON .. "/Modules/ChatRelay.lua")
  local R = GuildOS.ChatRelay
  R:Register({ id = "fam", index = function() return F:ChannelIndex() end, isChannel = function(b) return b == CH end,
               deliver = function() end })
  R:OnAddon("2\tRosa-Realm\tMAGE", "Bob-Realm", 7, CH)
  -- A line heard on both channels, its link coloured for another reader or its word filtered, is one line (#729).
  local q = "|cff%s|Hquest:8310:60|h[Hunt]|h|r"
  check(not F.Seen("fam", "Zed", q:format("ffff00"), 5000) and F.Seen("ally", "Zed", q:format("808080"), 5001), "a link's colour")
  check(not F.Seen("ally", "Zed", "thats %^&*", 5002) and F.Seen("fam", "Zed", "thats darn", 5003), "the filter's symbols")
  check(not F.Seen("fam", "Zed", "thats darn", 5003 + F.DUP_WINDOW + 1), "past the window it is another line")
  GuildOS.ChatRelay = nil
  check(said("com classe", "Rosa-Realm"):find(mage .. "Rosa", 1, true), "the relay's word colours the name")
  Link.LearnClass("Rosa", "PRIEST", true)
  check(GuildOS.db.alliedClasses.rosa == "MAGE", "and never replaces a known class")
  -- A GUID the game learns a moment later: the next line is coloured, whatever it carries.
  local keep, know = GetPlayerInfoByGUID, false
  GetPlayerInfoByGUID = function() if know then return "Mage", "MAGE" end end
  local keepAfter, later = GuildOS.Compat.After, nil
  GuildOS.Compat.After = function(_, fn) later = fn end
  said("guid novo", "Tito-Realm", "Player-1-T")
  know = true
  later()
  GuildOS.Compat.After = keepAfter
  GetPlayerInfoByGUID = keep
  check(said("depois", "Tito-Realm"):find(mage .. "Tito", 1, true), "a GUID asked again colours the next line")
  -- #770: the first line of somebody the game does not know yet waits for the class, their next ones behind it.
  local timers = {}
  know = false
  GetPlayerInfoByGUID = function(g) if know and g ~= "Player-1-X" then return "Hunter", "HUNTER" end end
  GuildOS.Compat.After = function(s, fn) timers[#timers + 1] = { s = s, fn = fn } end
  local function fire() local t = timers; timers = {}; for _, x in ipairs(t) do x.fn() end end
  local hunter = "|cff" .. GuildOS:GetClassColorHex("HUNTER")
  local at = #env.added
  said("primeira", "Caco-Realm", "Player-1-C")
  said("segunda", "Caco-Realm", "Player-1-C")
  check(#env.added == at, "a first line waits for the class the game was asked")
  know = true
  env.replayFails = true
  fire()
  env.replayFails = false
  check(#env.added == at + 2 and env.added[at + 1].m:find("primeira", 1, true) and env.added[at + 2].m:find("segunda", 1, true),
    "then both are drawn, in order")
  check(env.added[at + 1].m:find(hunter .. "Caco", 1, true), "in the class colour")
  know = false
  at = #env.added
  local unknown = Link.noClass.unknown
  said("nunca", "Xis-Realm", "Player-1-X")
  env.replayFails = true
  fire()
  env.replayFails = false
  check(#env.added == at + 1 and Link.noClass.unknown == unknown + 1, "a class that never comes: drawn plain, counted once")
  said("de novo", "Xis-Realm", "Player-1-X")
  check(#env.added == at + 2, "and never waited for again")
  timers = {}
  -- A copy that is not drawn still names the class: the relay came first, with no GUID.
  know = true
  F.Seen("ally", "Duda", "repetida", env.clock)
  at = #env.added
  said("repetida", "Duda-Realm", "Player-1-D")
  check(#env.added == at and GuildOS.db.alliedClasses.duda == "HUNTER", "a second copy, not drawn, teaches the class")
  F:_OnJoin("Bia-Realm", "Player-1-E")
  check(GuildOS.db.alliedClasses.bia == "HUNTER", "somebody joining the channel is known before their first line")
  GuildOS.Compat.After = keepAfter
  GetPlayerInfoByGUID = keep
  local st = table.concat(F:StatusReport(), "\n")
  check(st:find("names without a class colour", 1, true), "/gos family status says how many had none")
  for i = 1, Link.CLASS_MAX + 5 do Link.LearnClass("n" .. i, "MAGE") end
  local n = 0
  for _ in pairs(GuildOS.db.alliedClasses) do n = n + 1 end
  check(n <= Link.CLASS_MAX, "the list is bounded")
end

-- The addon messages.
local function famMsg(kind, gi_, rank_, fields_, sender, version)
  addonLine(CH, F.EncodeMsg(kind, version or 3, gi_, rank_, fields_), sender)
end
check(not F:IsOfficer(BRANCH, 3) and F:IsOfficer(BRANCH, 2), "a branch's rank 2 is the main's 1: an officer under the default")
famMsg("hi", 1, 0, { "9" }, "Random-Realm")
check(F:MainOfficerMax() == 1 and GuildOS.db.familyMainMax == nil, "a claim never widens the main's threshold (review R3)")
env.clock = env.clock + 10
famMsg("hi", 1, 0, { "0" }, "Chefe-Realm")
check(F:MainOfficerMax() == 1 and F:IsOfficer(BRANCH, 2) and GuildOS.db.familyMainMax == nil,
  "nor narrows it, and nothing of it is kept (review of c72e0dc: a forged 0 dropped every rank-1 officer's job)")
local dropped = F.stats.msgDropped
famMsg("hi", 2, 0, { "-" }, "Impostor-Realm")
check(F.stats.msgDropped == dropped + 1, "a sender claiming our guild who is not on our roster is refused")
famMsg("hi", 1, 0, { "-" }, "Neto-Realm")
check(F.heard["Neto"] and F.heard["Neto"].g == BRANCH and F.heard["Neto"].r == 5, "one on our roster is ours at its roster rank, whatever it claims")
famMsg("hi", 1, 0, { "-" }, "Velho-Realm", 2)
check(F.stats.msgDropped == dropped + 2, "another version's message is dropped")
famMsg("hi", 1, 4, { "-" }, "Burst-Realm")
famMsg("hi", 1, 6, { "-" }, "Burst-Realm")
check(F.heard["Burst"].r == 4, "a second message of a kind within SENDER_GAP is dropped")
local n0 = F.stats.msgDropped
env.clock = env.clock + 0.5
famMsg("zz", 1, 0, {}, "Chefe-Realm")
famMsg("zz", 1, 0, {}, "Chefe-Realm")
check(F.stats.msgDropped == n0, "an unknown kind is heard and handed to nobody")

-- One person in two guilds: both characters must say it.
env.roster[#env.roster + 1] = { "Jim", 6 }
F._ranksAt = nil
famMsg("hi", 1, 4, { "-", "Joe-Realm@1", "Jim-Realm@2" }, "Joe-Realm")
check(not F:SamePerson("Joe-Realm", "Jim-Realm"), "one side's claim is not enough")
env.clock = env.clock + 10
famMsg("hi", 2, 4, { "-", "Joe-Realm@1", "Jim-Realm@2" }, "Jim-Realm")
check(F:SamePerson("Joe-Realm", "Jim-Realm") and F:SamePerson("Jim-Realm", "Joe-Realm"), "both: one person")
local alts = F:AltsOf("Jim-Realm")
check(#alts == 1 and alts[1].key == "Joe-Realm" and alts[1].guild == MAIN, "Jim's character in the main")
check(F:AltsLine("Jim-Realm") == "In the family: Joe (" .. MAIN .. ")", "the member card's line")
famMsg("hi", 1, 4, { "-", "Kim-Realm@1", "Jim-Realm@2" }, "Kim-Realm")
check(not F:SamePerson("Kim-Realm", "Jim-Realm"), "nobody attaches themselves to somebody else")
GuildOSDB.accountChars = { ["Ana-Realm"] = { name = "Ana", guild = BRANCH }, ["Alt-Realm"] = { name = "Alt", guild = MAIN },
                           ["Fora-Realm"] = { name = "Fora", guild = "Outra" } }
check(F:SamePerson("Ana-Realm", "Alt-Realm") and not F:SamePerson("Ana-Realm", "Fora-Realm"), "this account's own characters in the family")
F._hiSaid = nil
local nAddon = #env.addon
check(not F:SharesChars() and F:SayHi() and #env.addon == nAddon + 1, "hi once a session")
local hi = env.addon[#env.addon]
check(hi.prefix == F.PREFIX and hi.channel == "CHANNEL" and hi.target == 7 and not hi.text:find("Realm@", 1, true),
  "the account's characters are not named until the player says so (Settings › Privacy)")
check(not F:SayHi(), "and not again")
F:SetSharesChars(true)
check(F:SayHi(true), "again, once the player turns it on")
hi = env.addon[#env.addon]
check(hi.text:find("Alt-Realm@1", 1, true) and hi.text:find("Ana-Realm@2", 1, true) and not hi.text:find("Fora", 1, true),
  "now naming the account's family characters")
GuildOSDB.accountChars["Neg-Realm"] = { name = "Neg", guild = MAIN }
GuildOSDB.altAsk = { v = 1, pairs = { ["Ana-Realm|Neg-Realm"] = { d = "no" } } }
GuildOS.AltAutoDetect = { _Asks = function() return GuildOSDB.altAsk.pairs end }
check(F:SayHi(true) and not env.addon[#env.addon].text:find("Neg-Realm", 1, true)
  and env.addon[#env.addon].text:find("Alt-Realm@1", 1, true), "never a character the player said no to in the alt question")
GuildOS.AltAutoDetect = nil
F:SetSharesChars(false)
-- Somebody new says hello: an officer's goes back once, after a moment (they did not hear the one we said earlier).
runTimers(env.clock + F.HI_REPLY_MAX + 1)   -- answers still pending from the hellos above
F._hiSaid, F._hiReplyAt = true, nil
local nHi = #env.addon
env.clock = env.clock + 10
famMsg("hi", 1, 0, { "-" }, "Novo-Realm")
check(#env.addon == nHi, "not at once")
runTimers(env.clock + F.HI_REPLY_MAX + 1)
check(#env.addon == nHi + 1 and env.addon[#env.addon].text:find("^1\thi\t"), "a newcomer to the channel gets an officer's hello")
env.clock = env.clock + 10
famMsg("hi", 1, 0, { "-" }, "Outro2-Realm")
runTimers(env.clock + F.HI_REPLY_MAX + 1)
check(#env.addon == nHi + 1, "at most one a HI_REPLY_GAP")
famMsg("hi", 1, 0, { "-" }, "Novo-Realm")
runTimers(env.clock + F.HI_REPLY_MAX + 1)
check(#env.addon == nHi + 1, "and never to somebody already heard")
env.clock = env.clock + F.HI_REPLY_GAP + 1
env.officers["Ofi-Realm"] = true
famMsg("hi", 1, 0, { "-" }, "Novo3-Realm")
famMsg("hi", 2, 0, { "-" }, "Ofi-Realm")
runTimers(env.clock + F.HI_REPLY_MAX + 1)
check(#env.addon == nHi + 1, "another officer of ours answered first: ours stays quiet")
-- A plain member of ours saying hello meanwhile does not keep the officer's answer back.
env.clock = env.clock + F.HI_REPLY_GAP + 1
famMsg("hi", 1, 0, { "-" }, "Novo4-Realm")
famMsg("hi", 2, 7, { "-" }, "Membro-Realm")
runTimers(env.clock + F.HI_REPLY_MAX + 1)
check(#env.addon == nHi + 2, "a member's hello never keeps an officer's answer back")
env.officer = false
env.clock = env.clock + F.HI_REPLY_GAP + 1
famMsg("hi", 1, 0, { "-" }, "Novo5-Realm")
runTimers(env.clock + F.HI_REPLY_MAX + 1)
check(#env.addon == nHi + 2, "a member never answers")
env.officer = true

-- The invite job, on this branch officer's client.
local AQ = GuildOS.ActionQueue
check(F:MainOfficerMax() == 1, "back to 1 with no main officer heard")
env.clock = env.clock + 10
famMsg("inv", 1, 3, { "Recruta-Realm" }, "Raso-Realm")
-- Any rank's job is only that member's request (the main's officer threshold is not known on a branch): queued
-- behind this officer's key press, never invited.
local req = AQ:Peek()
check(req and req.name == "Recruta, asked by Raso" and #env.invited == 0,
  "a job from a member of the main who is no officer: a request waiting for a click, never an invite")
AQ:Clear()
GuildOS.db.recruitment.autoInvite.enabled = false
env.clock = env.clock + 10
famMsg("inv", 1, 0, { "Recruta-Realm" }, "Chefe-Realm")
check(AQ:Pending() == 0 and #env.invited == 0, "the auto-invite off: a job does nothing (review R2)")
GuildOS.db.recruitment.autoInvite.enabled = true
env.clock = env.clock + 10
famMsg("inv", 1, 0, { "Victim|cffff0000x" }, "Chefe-Realm")
check(AQ:Pending() == 0 and #env.invited == 0, "a name that is no character's: nothing (review R2)")
env.clock = env.clock + 10
famMsg("inv", 1, 0, { "Recruta-Realm" }, "Chefe-Realm")
local item = AQ:Peek()
check(item and item.name == "Recruta, asked by Chefe" and item.verb == "invite to " .. BRANCH and #env.invited == 0,
  "a job waits for this officer's key press or click, even where the game would invite at once, as that member's request")
local said = false
for _, p in ipairs(env.printed) do if p:find("Chefe asks you to invite Recruta-Realm to " .. BRANCH, 1, true) then said = true end end
check(said, "and is told who asks")
local nTook = #env.addon
env.hardware = true
AQ:Next()
env.hardware = false
check(env.invited[1] == "Recruta-Realm", "the key press invites the whole name")
check(env.addon[nTook + 1] and env.addon[nTook + 1].text:find("^1\ttook\t3\t2\t2\tRecruta%-Realm$"), "and tells the family it was taken")
-- Another officer of ours took one: off this queue.
env.clock = env.clock + 10
famMsg("inv", 1, 0, { "Segundo-Realm" }, "Chefe-Realm")
check(AQ:Pending() == 1, "another job waits")
famMsg("took", 2, 0, { "Segundo-Realm" }, "Intruso-Realm")
check(AQ:Pending() == 1, "a 'took' from somebody not on our roster changes nothing")
famMsg("took", 2, 0, { "Segundo-Realm" }, "Neto-Realm")
check(AQ:Pending() == 1, "nor one from a member of ours who is no officer (review of c72e0dc)")
env.officers["Ofi-Realm"] = true
famMsg("took", 2, 0, { "Segundo-Realm" }, "Ofi-Realm")
check(AQ:Pending() == 0, "one from our officer takes it off")
-- The keyword's filters: a /who first, behind a key press too.
GuildOS.db.recruitment.autoInvite.minLevel = 10
env.clock = env.clock + 10
famMsg("inv", 1, 0, { "Filtro-Realm" }, "Chefe-Realm")
check(AQ:Peek() and AQ:Peek().kind == "who" and #env.invited == 1, "with filters, the /who waits for the key press")
local R = GuildOS.Recruitment
env.hardware = true
AQ:Next()
env.hardware = false
check(R._whoJob and R._whoJob.name == "Filtro", "the key press runs the /who, its job held for its answer")
R:_FinishWho("Filtro", { level = 5, class = "MAGE" })
check(R._whoJob == nil and AQ:Pending() == 0, "a level under the filter: nothing, and the job is gone")
GuildOS.db.recruitment.autoInvite.minLevel = 0
R:_MarkInvited("Filtro", 0, 0)
R:_DoInvite("Filtro")
local plain = AQ:Peek()
check(plain and plain.name == "Filtro" and not plain.force and plain.verb == nil or (not plain and env.invited[#env.invited] == "Filtro"),
  "a later keyword invite of the same name is a plain one: no family job takes it over")
AQ:Clear()
R._whoBusy = nil
env.canInvite = false
env.clock = env.clock + 10
famMsg("inv", 1, 0, { "Outro" }, "Chefe-Realm")
check(AQ:Pending() == 0, "a character that may not invite does nothing")
env.canInvite = true

-- An alliance too: both work, and a family guild's /g is drawn once.
GuildOS.db.allianceLink = { line = "GOS=NUCLEO:Kx7Pq2Lm9Z", rev = 1 }
GuildOS.AllianceLink:_Changed()
local ACH = Link.ChannelNameFor("NUCLEO", "Kx7Pq2Lm9Z")
check(env.joined[ACH] == "Kx7Pq2Lm9Z" and env.joined[CH] == PW, "the alliance's channel and the family's, both")
local sentBefore = #env.sent
pressEnter("GUILD", "duas vezes")
check(#env.sent == sentBefore + 2, "a /g goes on both channels")
local function count(from)
  local f, a = 0, 0
  for i = from, #env.sent do if env.sent[i].target == 7 then f = f + 1 elseif env.sent[i].target == 5 then a = a + 1 end end
  return f, a
end
sentBefore = #env.sent
pressEnter("GUILD", string.rep("palavra ", 90))
local fN, aN = count(sentBefore + 1)
check(fN == 3 and aN == 3, "a long line: each channel its own lines of the press (review of c72e0dc)")
-- Where a second channel line of a press is refused (the probe), both share one, taking turns.
GuildOSDB.probeInvite = { build = GuildOS.Client.build, results = { channelTwice = { click = false } } }
sentBefore = #env.sent
pressEnter("GUILD", "uma vez")
local f1, a1 = count(sentBefore + 1)
sentBefore = #env.sent
pressEnter("GUILD", "outra vez")
local f2, a2 = count(sentBefore + 1)
check(f1 + a1 == 1 and f2 + a2 == 1 and f1 + f2 == 1 and a1 + a2 == 1, "one line a press, the channels in turn")
check(table.concat(F:StatusReport(), "\n"):find("one channel line a key press", 1, true)
  and table.concat(Link:StatusReport(), "\n"):find("one channel line a key press", 1, true), "both statuses say so")
GuildOSDB.probeInvite = nil
-- A family guild's line heard on both channels is drawn once, whichever comes first; nothing is left out by guild.
local function allyLine(text, author, id)
  fire("CHAT_MSG_CHANNEL", Link.Split("G", Link.Code(MAIN), text, MAIN)[1], author, "", "", "", "", 0, 5, ACH, 0, id, "Player-1-B")
end
env.clock = env.clock + 30
local allyShown, famShown = Link.stats.shown, F.stats.shown
channelLine(CH, Link.Split("G", Link.Code(MAIN), "pelos dois", MAIN)[1], "Bob-Realm", "Player-1-B")
allyLine("pelos dois", "Bob-Realm", 2)
check(F.stats.shown == famShown + 1 and Link.stats.shown == allyShown and (Link.stats.family or 0) == 1,
  "the family's copy drawn, the alliance's not")
allyLine("so pela alianca", "Bob-Realm", 3)
check(Link.stats.shown == allyShown + 1, "a family guild's line heard only on the alliance's channel is drawn (review R3b)")
allyLine("primeiro a alianca", "Cid-Realm", 4)
channelLine(CH, Link.Split("G", Link.Code(MAIN), "primeiro a alianca", MAIN)[1], "Cid-Realm")
check(Link.stats.shown == allyShown + 2 and F.stats.shown == famShown + 1, "the alliance's first: the family's copy is not drawn")
env.clock = env.clock + 30
channelLine(CH, Link.Split("G", Link.Code(MAIN), "pelos dois", MAIN)[1], "Bob-Realm", "Player-1-B")
check(F.stats.shown == famShown + 2, "the same words later are a new line")
fire("CHAT_MSG_CHANNEL", Link.Split("G", Link.Code("Aliada"), "da alianca", "Aliada")[1], "Cid-Realm", "", "", "", "", 0, 5, ACH, 0, 5)
check(Link.stats.shown == allyShown + 3, "and an allied guild's as before")
-- The family's /g hidden: hidden from the alliance's channel too.
F:SetBridge(false)
env.clock = env.clock + 30
allyLine("escondido", "Bob-Realm", 6)
check(Link.stats.shown == allyShown + 3, "the family's /g hidden: a family guild's line on the alliance's channel is hidden too")
fire("CHAT_MSG_CHANNEL", Link.Split("G", Link.Code("Aliada"), "ainda", "Aliada")[1], "Cid-Realm", "", "", "", "", 0, 5, ACH, 0, 7)
check(Link.stats.shown == allyShown + 4, "an allied guild's still shows")
F:SetBridge(true)

-- Status: never the key.
local status = table.concat(F:StatusReport(), "\n")
check(status:find(CH, 1, true) and status:find("version 3", 1, true) and not status:find(KEY, 1, true), "/gos family status: never the key")

-- A new key: the old channel is left, the new one joined.
env.block = { guild = BRANCH, at = 1790999500, family = contract({ key = KEY2, version = 4 }) }
F:EnsureJoined()
F:EnsureJoined()
local CH2 = F.ChannelNameFor(KEY2)
check(env.joined[CH] == nil and env.joined[CH2] == PW2, "a branch joined or left: a new channel")
-- The game answers no guild for a moment (a reload): the channel stays.
env.guild = nil
F:EnsureJoined()
check(env.joined[CH2] == PW2, "a guild the game does not answer for a moment leaves nothing")
env.clock = env.clock + 30
F:EnsureJoined()
check(env.joined[CH2] == PW2, "nor half a minute of it")
env.guild = BRANCH
F:EnsureJoined()
check(env.joined[CH2] == PW2 and F._guildUnknownSince == nil, "the guild back: as it was")
env.guild = nil
F:EnsureJoined()
env.clock = env.clock + F.GUILD_SETTLE + 1
F:EnsureJoined()
check(env.joined[CH2] == nil, "a guild gone for good: the channel is left")
env.guild = BRANCH
F:EnsureJoined()
-- The block names none: once is nothing (a poll the site failed to build, ADR-0049); a later block naming none too ends
-- the family, its channel is left.
env.block = { guild = BRANCH, at = 1790999600 }
F:EnsureJoined()
check(F:Active() and env.joined[CH2] == PW2, "one block that names none ends nothing")
check(table.concat(F:StatusReport(), "\n"):find("version 4", 1, true), "and the status still reads the family")
F:EnsureJoined()
check(F:Active(), "nor does reading that same block again")
env.block = { guild = BRANCH, at = 1791003200 }
F:EnsureJoined()
check(not F:Active() and env.joined[CH2] == nil and F.GoneOf(GuildOS.db).version == 4 and F.GoneOf(GuildOS.db).key == KEY2,
  "a later block that names none too ends it, by its key and version")
check(F.GoneOf(GuildOS.db).at == 1790999600, "the end's hour is the first block that named none")
check(env.published[#env.published].data.gone.version == 4 and env.published[#env.published].data.gone.key == KEY2,
  "and the officer tells the guild")

-- An officer answers a member's ask after a random moment, unless another officer's relay came first; a second ask
-- does not re-arm the answer the first one no longer needed.
do
  load("tbc", BRANCH, 0)
  local Fa = GuildOS.Family
  env.block = { guild = BRANCH, at = 1790999000, family = contract() }
  Fa:SyncSite()
  local function sites()
    local n = 0
    for _, p in ipairs(env.published) do if p.dom == "family" and p.act == "site" then n = n + 1 end end
    return n
  end
  local base = sites()
  env.sync.family({ act = "ask", data = { version = 1, at = 0 } }, "Ana")
  env.clock = env.clock + 0.001
  env.sync.family({ act = "site", data = { f = contract(), at = 1790999000 } }, "Ofi")   -- another officer answered
  env.clock = env.clock + 0.001
  env.sync.family({ act = "ask", data = { version = 1, at = 0 } }, "Bia")
  runTimers(env.clock + 10)
  check(sites() - base == 1, "the first ask's answer stays unneeded; only the second ask is answered (" .. (sites() - base) .. ")")
  env.block = nil
end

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
relay({ act = "site", data = { f = contract({ version = 2 }), at = 1790999900 } }, "Ofi")
check(GuildOS.db.familySite.version == 3, "an older version of its key never replaces it")
relay({ act = "site", data = { f = contract({ version = 9, key = KEY2 }), at = 1790990000 } }, "Ofi")
check(GuildOS.db.familySite.key == KEY, "another key from an older block does not")
relay({ act = "site", data = { f = contract({ full = false }), at = 1790998000 } }, "Ofi")
check(GuildOS.db.familySite.full == true, "nor an older block of the same version")
relay({ act = "site", data = { f = contract({ full = false }), at = 1790999100 } }, "Ofi")
check(GuildOS.db.familySite.full == nil, "a newer block of it does")
relay({ act = "site", data = { gone = { version = 2, key = KEY } } }, "Ofi")
check(F:Active(), "an end of an older version ends nothing")
relay({ act = "site", data = { gone = { version = 9, key = KEY2 } } }, "Ofi")
check(F:Active(), "an end of another key's family ends nothing (review R1b)")
relay({ act = "site", data = { gone = 3 } }, "Ofi")
check(F:Active(), "an end that names no key is nothing")
relay({ act = "site", data = { gone = { version = 3, key = KEY } } }, "Ofi")
check(not F:Active() and F.GoneOf(GuildOS.db).version == 3, "its end ends it")
relay({ act = "site", data = { f = contract(), at = 1790999100 } }, "Ofi")
check(not F:Active(), "and the copy that ended does not come back (an end with no hour: the copy it ended's)")
relay({ act = "site", data = { f = contract(), at = 1790999999 } }, "Ofi")
check(F:Active() and F.GoneOf(GuildOS.db) == nil, "a newer block of that version does: the end is not sticky (ADR-0049)")
relay({ act = "site", data = { gone = { version = 3, key = KEY, at = 1790999500 } } }, "Ofi")
check(F:Active(), "an end from a block older than the copy held ends nothing")
relay({ act = "site", data = { gone = { version = 3, key = KEY, at = 1791003600 } } }, "Ofi")
check(not F:Active(), "a newer end does")
relay({ act = "site", data = { f = contract(), at = 1791000000 } }, "Ofi")
check(not F:Active(), "and a copy from before it stays out")
relay({ act = "site", data = { f = contract({ key = KEY2, version = 1 }), at = 1791000000 } }, "Ofi")
check(F:Active() and GuildOS.db.familySite.key == KEY2, "a new family with another key restarting at version 1 is taken (review R1)")
env.block = { guild = BRANCH, at = 1790999000, family = contract({ version = 5, key = KEY2 }) }
F:SyncSite()
relay({ act = "site", data = { f = contract({ version = 6 }), at = 1790999999 } }, "Ofi")
check(GuildOS.db.familySite.version == 5 and not GuildOS.db.familySite.relayed, "never over this client's own block")

-- ════════════════════════════════════════════════════════════════════════
-- 3b. Members hand the copy on; asked again; the roster waited for (ADR-0049)
-- ════════════════════════════════════════════════════════════════════════
local function lastOf(act)
  for i = #env.published, 1, -1 do
    local p = env.published[i]
    if p.dom == "family" and p.act == act then return p, i end
  end
end
local function countOf(act)
  local n = 0
  for _, p in ipairs(env.published) do if p.dom == "family" and p.act == act then n = n + 1 end end
  return n
end
check(F.OnlineName("|Hplayer:Ofi|h[Ofi]|h has come online.", "|Hplayer:%s|h[%s]|h has come online.") == "Ofi",
  "the name in the game's online notice")
check(F.OnlineName("Ofi has gone offline.", "|Hplayer:%s|h[%s]|h has come online.") == nil, "and nothing else")
check(F.Newer({ key = KEY2, version = 4, at = 5 }, { key = KEY, version = 3, at = 5 })
  and not F.Newer({ key = KEY, version = 3, at = 5 }, { key = KEY2, version = 4, at = 5 }),
  "another key in the same hour: the higher version is the newer")
check(not F.Newer({ key = KEY, version = 3, at = 5 }, { key = KEY, version = 3, at = 5 }) and F.Newer({ key = KEY }, nil),
  "nothing is newer than itself; anything than no copy")

-- A member nobody's officer reached gets the family from another member, naming the officer it came from.
load("tbc", BRANCH, 5)
F = GuildOS.Family
env.officer = false
env.roster = { { "Ana", 5 }, { "Ofi", 0 }, { "Bia", 5 } }
env.sync.family({ act = "have", data = { f = contract(), at = 1790999000, by = "Bia" } }, "Bia")
check(not F:Active(), "a copy that names a member as its officer is refused")
env.sync.family({ act = "have", data = { f = contract(), at = 1790999000 } }, "Bia")
check(not F:Active(), "a copy that names no officer is refused")
env.sync.family({ act = "have", data = { gone = { version = 3, key = KEY }, by = "Ofi" } }, "Bia")
check(not F:Active() and F.GoneOf(GuildOS.db) == nil, "an end is never handed on")
env.sync.family({ act = "have", data = { f = contract(), at = 1790999000, by = "Ofi" } }, "Bia")
check(F:Active() and GuildOS.db.familySite.relayed and GuildOS.db.familySite.by == "Ofi",
  "a member's copy naming an officer of ours is taken, and keeps that officer")
F:EnsureJoined()
check(env.joined[CH] == PW, "and its channel joined")
check(table.concat(F:StatusReport(), "\n"):find("relay of Ofi", 1, true), "the status says whose copy it is")

-- It hands it on in turn: after the officers' moment, unless somebody's copy came first.
local haves = countOf("have")
env.clock = env.clock + 1
env.sync.family({ act = "ask", data = { version = 0, at = 0 } }, "Novo")
runTimers(env.clock + F.ANSWER_MAX + F.HAVE_MAX + 1)
local h = lastOf("have")
check(countOf("have") == haves + 1 and h.data.by == "Ofi" and h.data.f.key == KEY and h.data.gone == nil,
  "a member answers an ask with the copy it holds, naming its officer")
env.sync.family({ act = "ask", data = { version = 0, at = 0 } }, "Novo2")
env.clock = env.clock + 0.5
env.sync.family({ act = "have", data = { f = contract(), at = 1790999000, by = "Ofi" } }, "Bia")
runTimers(env.clock + F.ANSWER_MAX + F.HAVE_MAX + 1)
check(countOf("have") == haves + 1, "not when another copy answered first")
env.sync.family({ act = "ask", data = { version = 3, at = 1790999000, key = KEY } }, "Igual")
runTimers(env.clock + F.ANSWER_MAX + F.HAVE_MAX + 1)
check(countOf("have") == haves + 1, "nor to somebody holding the same copy")
env.clock = env.clock + F.ASK_GAP + 1
local asks = countOf("ask")
env.sync.family({ act = "ask", data = { version = 4, at = 1790999500, key = KEY2 } }, "Novato")
check(countOf("ask") == asks + 1, "an asker holding a newer copy is asked back")

-- The newest key wins: a newer copy moves the member to the new channel; an older one never moves it back.
env.sync.family({ act = "have", data = { f = contract({ key = KEY2, version = 4 }), at = 1790999000, by = "Ofi" } }, "Bia")
F:EnsureJoined()
F:EnsureJoined()
check(GuildOS.db.familySite.key == KEY2 and env.joined[F.ChannelNameFor(KEY2)] == PW2 and env.joined[CH] == nil,
  "another key in the same hour with a higher version is taken, and its channel joined instead")
env.sync.family({ act = "site", data = { f = contract(), at = 1790999000 } }, "Ofi")
check(GuildOS.db.familySite.key == KEY2, "the older key of that hour never comes back")
GuildOS.db.familySite.by = nil
env.clock = env.clock + 1
env.sync.family({ act = "ask", data = { version = 0, at = 0 } }, "Novo3")
runTimers(env.clock + F.ANSWER_MAX + F.HAVE_MAX + 1)
check(lastOf("have").data.f.key == KEY, "a copy that names no officer is not handed on")

-- No family held: asked again every ASK_EVERY seconds, and when an officer of ours comes online.
load("tbc", BRANCH, 5)
F = GuildOS.Family
env.officer = false
env.roster = { { "Ana", 5 }, { "Ofi", 0 }, { "Bia", 5 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(env.clock + F.ASK_DELAY + 1)
asks = countOf("ask")
check(asks == 1, "the login asks once (" .. asks .. ")")
F:_Tick()
check(countOf("ask") == asks, "the watchdog does not ask again at once")
env.clock = env.clock + F.ASK_EVERY + 1
F:_Tick()
check(countOf("ask") == asks + 1, "it does past ASK_EVERY while no family is held")
ERR_FRIEND_ONLINE_SS = "|Hplayer:%s|h[%s]|h has come online."
env.clock = env.clock + F.ASK_GAP + 1
fire("CHAT_MSG_SYSTEM", "|Hplayer:Bia|h[Bia]|h has come online.")
runTimers(env.clock + F.ONLINE_ASK + 1)
check(countOf("ask") == asks + 1, "a member coming online asks nothing")
fire("CHAT_MSG_SYSTEM", "|Hplayer:Ofi|h[Ofi]|h has come online.")
runTimers(env.clock + F.ONLINE_ASK + 1)
check(countOf("ask") == asks + 2, "an officer of ours coming online is asked a moment later")

-- The roster not in yet (nobody reads as an officer): the copy waits for it instead of being lost.
env.officers = {}
env.sync.family({ act = "have", data = { f = contract(), at = 1790999000, by = "Ofi" } }, "Bia")
check(not F:Active(), "a copy whose officer cannot be checked yet is not taken")
env.officers = { ["Ofi"] = true }
fire("GUILD_ROSTER_UPDATE")
runTimers(env.clock + F.UI_GAP + 1)
check(F:Active() and GuildOS.db.familySite.by == "Ofi", "the roster in: the waiting copy is taken")
-- A forged one stays out whatever the roster says.
load("tbc", BRANCH, 5)
F = GuildOS.Family
env.officer = false
env.roster = { { "Ana", 5 }, { "Ofi", 0 }, { "Bia", 5 } }
env.sync.family({ act = "have", data = { f = contract(), at = 1790999000, by = "Bia" } }, "Bia")
fire("GUILD_ROSTER_UPDATE")
runTimers(env.clock + F.UI_GAP + 1)
check(not F:Active(), "a copy naming a member stays out once the roster is in")
-- The first roster with no family held asks again (the login's answer may have come before anybody read as an officer).
fire("PLAYER_ENTERING_WORLD")
runTimers(env.clock + F.ASK_DELAY + 1)
asks = countOf("ask")
F._rosterSeen = nil
fire("GUILD_ROSTER_UPDATE")
runTimers(env.clock + F.UI_GAP + 1)
check(countOf("ask") == asks + 1, "the first roster of the session asks again while no family is held")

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
check(F:KnownMainOfficer("Ana-Realm") and not F:KnownMainOfficer("Fora-Realm"), "the main vouches only for officers on its own roster")
local lines = F:BadgeLines()
check(F:BadgeText() == "Family: " .. MAIN .. " \194\183 " .. BRANCH and lines[1]:find("990/1000", 1, true)
  and lines[#lines] == MAIN .. " is full: newcomers go to " .. BRANCH .. ".", "the members tile's badge and tooltip")
-- A branch officer heard on the channel, so the main's officer is told whom to ask.
addonLine(F:ChannelName(), F.EncodeMsg("hi", 3, 2, 0, { "-" }), "Neta-Realm")
local nAddon2, nInvited = #env.addon, #env.invited
fire("CHAT_MSG_WHISPER", "ginv", "Recruta-Realm")
runTimers(env.clock + 30)
check(#env.invited == nInvited and GuildOS.ActionQueue:Pending() == 0, "nothing is invited to the full main")
local reply
for _, s in ipairs(env.sent) do if s.chatType == "WHISPER" then reply = s end end
check(reply and reply.target == "Recruta-Realm" and reply.msg == MAIN .. " is full. You will be invited to " .. BRANCH .. ", the family's other guild.",
  "the newcomer is told where they go")
local job = env.addon[nAddon2 + 1]
check(job and job.prefix == F.PREFIX and job.text:find("^1\tinv\t3\t1\t0\tRecruta%-Realm$"), "the job goes to the branch on the family channel, the whole name")
local told = false
for _, p in ipairs(env.printed) do if p:find("Ask Neta to invite them", 1, true) then told = true end end
check(told, "the main's officer is told whom to ask")
local nAddon3 = #env.addon
fire("CHAT_MSG_WHISPER", "ginv", "Recruta-Realm")
check(#env.addon == nAddon3, "once a cooldown")
env.joined[F:ChannelName()] = nil
fire("CHAT_MSG_WHISPER", "ginv", "Outro-Realm")
local askAny = false
for _, p in ipairs(env.printed) do if p:find("Ask an officer of " .. BRANCH .. " to invite them", 1, true) then askAny = true end end
check(askAny and #env.addon == nAddon3, "out of the family channel: told to ask an officer of the branch")

-- Full, and the site names no branch for newcomers: nothing invited into the main, the officer told (review R7).
load("tbc", MAIN, 0)
F = GuildOS.Family
env.block = { guild = MAIN, at = 1790999000, family = contract({ recruitTo = false, guilds = {
  { name = MAIN, main = true, self = true, members = 999, cap = 1000 }, { name = BRANCH, members = 12, cap = 1000 } } }) }
env.roster = { { "Ana", 0 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
check(F:Full() and not F:Redirect() and F:MainFull(), "full with no branch named")
fire("CHAT_MSG_WHISPER", "ginv", "Recruta-Realm")
runTimers(env.clock + 30)
local noBranch = false
for _, p in ipairs(env.printed) do if p:find("names no branch for newcomers: Recruta was not invited", 1, true) then noBranch = true end end
check(#env.invited == 0 and GuildOS.ActionQueue:Pending() == 0 and noBranch, "never invited into a full main; the officer is told")

-- ════════════════════════════════════════════════════════════════════════
-- 5. WoW: Forever's branch officer: the /ginvite line to copy, with why
-- ════════════════════════════════════════════════════════════════════════
load("forever", BRANCH, 0)
F = GuildOS.Family
env.block = { guild = BRANCH, at = 1790999000, family = contract() }
env.roster = { { "Ana", 0 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
check(F:Active(), "the family on WoW: Forever")
-- #705: chat writes "First-Surname", the ignore list the roster's "First Surname" (or the first name alone).
do
  local had = GuildOS.Client.has.surnames
  GuildOS.Client.has.surnames = true   -- the client with surnames, whatever this stub's build reads as
  local list = { "Ana Lima" }
  C_FriendList.GetNumIgnores = function() return #list end
  C_FriendList.GetIgnoreName = function(i) return list[i] end
  check(GuildOS.Compat.IsIgnored("Ana-Lima"), "WoW: Forever: the chat spelling of an ignored whole name is ignored")
  list = { "Ana" }
  check(GuildOS.Compat.IsIgnored("Ana-Lima"), "WoW: Forever: an entry of the first name alone matches it")
  list = { "Bia Lima" }
  check(not GuildOS.Compat.IsIgnored("Ana-Lima"), "WoW: Forever: another name is not ignored")
  C_FriendList.GetNumIgnores, C_FriendList.GetIgnoreName = nil, nil
  GuildOS.Client.has.surnames = had
end
-- #466: WoW: Forever refuses addon messages on custom channels, and each refusal is a line in the player's chat. With
-- no /gos debug probe channel measuring one through, nothing goes on the channel: not the hello at HI_DELAY, not the
-- watchdog's, not a job's.
local function onChannel()
  local n = 0
  for _, m in ipairs(env.addon) do if m.channel == "CHANNEL" then n = n + 1 end end
  return n
end
check(onChannel() == 0 and not F._hiSaid, "WoW: Forever, no channel probe: no hello went on the channel")
check(not F:SayHi() and not F:Send("hi", { "-" }) and onChannel() == 0, "nor any other addon message")
-- #535: the probe gates sending only. An unprobed client still hears the others' messages on the channel.
check(not GuildOS.Compat.ChannelAddonOK(), "(unprobed) this client cannot send")
local droppedBefore = F.stats.msgDropped
addonLine(F:ChannelName(), F.EncodeMsg("hi", 3, 1, 1, { "2" }), "Oficial-Sobrenome")
check(F.heard["Oficial"] or F.heard["Oficial-Sobrenome"] or F.heard["Oficial Sobrenome"],
  "(unprobed) a hello from the main's officer is heard all the same")
check(F.stats.msgDropped == droppedBefore, "(unprobed) and not dropped")
GuildOSDB.probeChannel = { timer = false, click = true }
check(not F:Send("hi", { "-" }) and onChannel() == 0, "nor once the probe measured a timer's refused")
GuildOSDB.probeChannel = { timer = true, click = true, heard = { timer = false }, build = GuildOS.Client.build }
check(not F:Send("hi", { "-" }) and onChannel() == 0, "nor when the probe's timer message never came back")
-- #535: the status says where the automatic channel check stands, and never asks the player to type the probe.
local function statusHas(text)
  for _, line in ipairs(F:StatusReport()) do if line:find(text, 1, true) then return true end end
  return false
end
check(statusHas("Hidden channel check: off (the test message did not come back)") and not statusHas("/gos debug probe channel"),
  "/gos family status says the check measured them off, and why, with no command to type")
GuildOSDB.probeChannel = { timer = false, click = true, build = GuildOS.Client.build }
check(statusHas("Hidden channel check: off (the game refused the test message)"), "a refusal is said as one")
GuildOSDB.probeChannel = { timer = true, click = true, heard = { timer = true }, build = "1" }
check(statusHas("Hidden channel check: pending. It runs by itself a moment after login."),
  "a measure of another build is pending: the check runs by itself on this one")
GuildOSDB.probeChannel = nil
check(statusHas("Hidden channel check: pending."), "and so is no measure at all")
GuildOS.Probe = { AutoChannelWhy = function() return "combat", false end }
check(statusHas("Hidden channel check: pending (in combat or an encounter). It tries again in a minute."),
  "what keeps the check from running is said, and that it tries again")
GuildOS.Probe.AutoChannelWhy = function() return "channels", true end
check(statusHas("Hidden channel check: pending (too many channels joined). It tries again at the next login."),
  "and once no look is left this session, that the next login tries again")
GuildOS.Probe = nil
GuildOSDB.probeChannel = { timer = true, click = true, heard = { timer = true }, build = GuildOS.Client.build }
check(F:Send("hi", { "-" }) and onChannel() == 1, "the probe heard one come back on this build: it goes")
check(statusHas("Hidden channel check: on.") and not statusHas("/gos debug probe channel"), "and the status says it is on")
addonLine(F:ChannelName(), F.EncodeMsg("inv", 3, 1, 0, { "Recruta" }), "Chefe-Sobrenome")
local AQ = GuildOS.ActionQueue
check(AQ:NextTyped() == "Recruta" and AQ:TypedNote("Recruta"):find("asks you to invite Recruta: " .. MAIN .. " is full", 1, true)
  and #env.invited == 0, "the line to copy, its note saying who asks and why")
local nT = #env.addon
AQ:OfferTyped("Antes", nil, function() error("never") end)
AQ:DoneTyped(true)
check(env.addon[nT + 1] and env.addon[nT + 1].text:find("\ttook\t", 1, true), "copied: the family is told it was taken")
nT = #env.addon
AQ:DoneTyped()
check(#env.addon == nT, "closed without copying: nothing told, the other officers keep it (review of c72e0dc)")
addonLine(F:ChannelName(), F.EncodeMsg("inv", 3, 1, 0, { "Outra" }), "Chefe2-Sobrenome")
check(AQ:NextTyped() == "Outra", "another job's line")
env.roster[#env.roster + 1] = { "Ofi", 0 }
env.roster[#env.roster + 1] = { "Membro", 7 }
F._ranksAt = nil
addonLine(F:ChannelName(), F.EncodeMsg("took", 3, 2, 0, { "Outra" }), "Membro")
check(AQ:NextTyped() == "Outra", "a member's 'took' changes nothing")
addonLine(F:ChannelName(), F.EncodeMsg("took", 3, 2, 0, { "Outra" }), "Ofi")
check(AQ:NextTyped() == nil, "another officer of ours took it: the line goes")
check(AQ:TypedNote("Recruta") == nil, "the note goes with its line")

-- ════════════════════════════════════════════════════════════════════════
-- 6. A refusal of the channel holds its addon messages, longer each time (#466)
-- ════════════════════════════════════════════════════════════════════════
load("tbc", BRANCH, 0)
F = GuildOS.Family
env.block = { guild = BRANCH, at = 1790999000, family = contract() }
env.roster = { { "Ana", 0 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
local chan = F:ChannelName()
check(F:Active() and F:ChannelIndex() and F:Send("hi", { "-" }), "TBC Anniversary, no probe: the family's messages go")
-- The notice as WoW: Forever hands it: a kind we do not know, no base name, the channel only in arg4.
local function refuse(kind)
  fire("CHAT_MSG_CHANNEL_NOTICE", kind or "NOT_PERMITTED", "", "", "7. " .. chan, "", "", 0, 7, "")
end
local function hidden(event, ...)
  for _, fn in ipairs(env.filters[event] or {}) do if fn(nil, event, ...) then return true end end
  return false
end
check(hidden("CHAT_MSG_CHANNEL_NOTICE", "NOT_PERMITTED", "", "", "7. " .. chan, "", "", 0, 7, ""),
  "a notice of our channel with an empty base name is hidden all the same (arg4)")
check(not hidden("CHAT_MSG_CHANNEL_NOTICE", "NOT_PERMITTED", "", "", "2. Trade - City", "", "", 0, 2, ""),
  "another channel's is not")
local t0 = env.clock
refuse()
check(not F:Send("hi", { "-" }), "a refusal: the channel's messages wait")
env.clock = t0 + 59
check(not F:Send("hi", { "-" }), "for a minute")
env.clock = t0 + 61
check(F:Send("hi", { "-" }), "then go again")
refuse()
env.clock = t0 + 61 + 119
check(not F:Send("hi", { "-" }), "refused again after the hold: two minutes now")
env.clock = t0 + 61 + 121
check(F:Send("hi", { "-" }), "and then it goes")
local t1 = env.clock
refuse("THROTTLED")
env.clock = t1 + 239
check(not F:Send("hi", { "-" }), "\"throttled\" holds it too, doubled again: four minutes")
for _ = 1, 6 do env.clock = env.clock + 2000; refuse(); env.clock = env.clock + 1 end
env.clock = env.clock + 61
check(F:Send("hi", { "-" }), "a quiet quarter of an hour past a hold starts it again at a minute")
for _ = 1, 8 do refuse(); env.clock = env.clock + GuildOS.Compat.CHANNEL_HOLD_MAX + 1 end
refuse()
local held, left = GuildOS.Compat.ChannelHeld(chan, env.clock)
check(held and left == GuildOS.Compat.CHANNEL_HOLD_MAX and GuildOS.Compat.CHANNEL_HOLD_MAX == 900,
  "refused time after time: never held past a quarter of an hour")
env.clock = env.clock + GuildOS.Compat.CHANNEL_HOLD_MAX + 1
refuse("YOU_JOINED")
check(F:Send("hi", { "-" }), "a join notice holds nothing")
-- A channel throttle on the client's result: the hello (BULK, said again by the next tick) is dropped; a job ("inv",
-- "took": one-shot, NORMAL) is retried after 1, 2, 4 and 8 seconds (#466 review).
GuildOS.Compat._channelHolds = {}
local realSend, results = C_ChatInfo.SendAddonMessage, {}
C_ChatInfo.SendAddonMessage = function(...)
  realSend(...)
  return table.remove(results, 1) or true
end
local function lastKind() return env.addon[#env.addon].text:match("^%d+\t(%a+)\t") end
local n0, nT = #env.addon, #env.timers
results = { 8 }
check(F:Send("hi", { "-" }) and #env.addon == n0 + 1 and #env.timers == nT, "a throttled hello: no retry")
for _, kind in ipairs({ "inv", "took" }) do
  results = { 8, 8 }
  local n = #env.addon
  check(F:Send(kind, { "Recruta" }, "NORMAL") and #env.addon == n + 1, "a job (" .. kind .. ") goes")
  runTimers(env.clock + 1)
  check(#env.addon == n + 2 and lastKind() == kind, "throttled: retried after a second (" .. kind .. ")")
  runTimers(env.clock + 2)
  check(#env.addon == n + 3 and lastKind() == kind, "and again after two (" .. kind .. ")")
  runTimers(env.clock + 10)
  check(#env.addon == n + 3, "then it went: no more (" .. kind .. ")")
end
C_ChatInfo.SendAddonMessage = realSend


-- ════════════════════════════════════════════════════════════════════════
-- 7. A member who changes guild mid-session (#471), WoW: Forever
-- ════════════════════════════════════════════════════════════════════════
load("forever", BRANCH, 4)
F, Link = GuildOS.Family, GuildOS.AllianceLink
env.officer = false
env.block = { guild = BRANCH, at = 1791000000 - 60, family = contract() }
GuildOS.guildKey, GuildOS.dbGuildName = BRANCH .. "-" .. GuildOS:GuildRealm(), BRANCH
fire("PLAYER_ENTERING_WORLD")
runTimers(env.clock + 30)
local FCH = F.ChannelNameFor(KEY)
check(F:Active() and env.joined[FCH] ~= nil, "(7) the family's channel is joined on WoW: Forever")
check(F.IsChannelShape(FCH) and F.IsChannelShape(F.ChannelNameFor(KEY2)), "(7) the family's channels have the shape")
check(not F.IsChannelShape("GOSFriendsofmine") and not F.IsChannelShape("GOSFabc123") and not F.IsChannelShape("GOSFABCDEF123456"),
  "(7) a player's channel has not: length, charset, a digit")
env.sent = {}
pressEnter("GUILD", "oi filhos")
local toFam = 0
for _, m in ipairs(env.sent) do if m.chatType == "CHANNEL" then toFam = toFam + 1 end end
check(toFam == 1, "(7) the /g goes on the family's channel with no background messages (no probe)")
-- A family guild's line is drawn with no hello heard first (background messages are off on Forever).
env.replayed, env.added = { {}, {} }, {}
channelLine(FCH, Link.Encode("G", Link.Code(MAIN), "bem-vindos", MAIN), "Bia-Rocha", "Player-1-B")
check(#env.replayed[1] + #env.added == 1, "(7) a family guild's /g is drawn with no hello heard")
channelLine(FCH, Link.Encode("G", Link.Code("Unbroken"), "oi", "Unbroken"), "Aerius-Talonstrike")
check(#env.replayed[1] + #env.added == 1, "(7) a guild not in the family's list is dropped")
-- Into Unbroken, the same session.
env.guild = "Unbroken"
env.left = {}
fire("PLAYER_GUILD_UPDATE")
check(env.joined[FCH] == nil and env.left[1] == FCH, "(7) the family's channel is left at once")
check(not F:Active() and GuildOS.db.familySite ~= nil, "(7) the old family is not in force, and is not wiped")
env.sent = {}
pressEnter("GUILD", "oi unbroken")
toFam = 0
for _, m in ipairs(env.sent) do if m.chatType == "CHANNEL" then toFam = toFam + 1 end end
check(toFam == 0, "(7) the new guild's /g never goes on the old family's channel")
F:EnsureJoined()
check(env.joined[FCH] == nil, "(7) and it is not joined again")
-- Unbroken's companion block or officers never write into the old guild's db, nor are answered from it.
local held7 = GuildOS.db.familySite
env.block = { guild = "Unbroken", at = 1791000000, family = contract({ key = KEY2, version = 9,
  guilds = { { name = "Unbroken", main = true }, { name = "Outra", self = true } }, main = "Unbroken", ranks = {} }) }
check(not F:SyncSite() and GuildOS.db.familySite == held7, "(7) the new guild's block is not taken into the old db")
env.officers["Ofi"] = true
env.sync.family({ act = "site", data = { f = contract({ key = KEY2, version = 9 }) } }, "Ofi")
check(GuildOS.db.familySite == held7, "(7) nor an officer's relay")
env.published = {}
env.officer = true
env.sync.family({ act = "ask", data = { version = 0, at = 0 } }, "Novo")
runTimers(env.clock + 10)
F._askedAt = nil
F:Ask()
check(#env.published == 0, "(7) no answer to the new guild's ask, and nothing asked of it")
-- The relog: a family channel with no record here is left once at login.
env.guild = BRANCH
env.block = { guild = BRANCH, at = 1791000000 - 60, family = contract() }
F._mineOf = nil
F:EnsureJoined()
local OLDF = F.ChannelNameFor(KEY2)
env.joined[OLDF] = "x"
env.joined["GOSAFDHabc123"] = "x"
env.joined["GOSFriendsofmine"] = "x"
function GetChannelList()
  local out, n = {}, 0
  for name in pairs(env.joined) do n = n + 1; out[#out + 1] = n; out[#out + 1] = name; out[#out + 1] = false end
  return unpack(out)
end
check(F:LeaveForeign() == 1 and env.joined[OLDF] == nil, "(7) a family channel with no record is left at login")
check(env.joined[FCH] ~= nil and env.joined["GOSAFDHabc123"] ~= nil and env.joined["GOSFriendsofmine"] ~= nil,
  "(7) never the one in force, the alliance's, nor a player's own")
GetChannelList = nil
GuildOS.guildKey = nil
-- ════════════════════════════════════════════════════════════════════════
-- 8. Sending a player to another guild of the family by hand (Family:Forward, "fwd")
-- ════════════════════════════════════════════════════════════════════════
-- Pure: where a forward goes, and the slash command's words.
do
  local P = F.Read(contract({ full = false, guilds = {
    { name = MAIN, main = true, members = 600, cap = 1000 },
    { name = BRANCH, self = true, members = 900, cap = 1000 },
    { name = "Bisnetos da Horda", members = 100, cap = 1000 } } }), BRANCH)
  check(F.ForwardTarget(P, MAIN) == "Bisnetos da Horda", "(8) no recruitTo: the branch with the most room, never the main for room")
  check(F.ForwardTarget(P, MAIN, "netos da horda") == BRANCH and F.ForwardTarget(P, MAIN, MAIN) == nil
    and F.ForwardTarget(P, MAIN, "Outra") == nil, "(8) a guild named: that one, by SameGuildName; never ours nor one of no family")
  local R2 = F.Read(contract({ guilds = {
    { name = MAIN, main = true, members = 999, cap = 1000 },
    { name = BRANCH, self = true, members = 900, cap = 1000, recruits = true },
    { name = "Bisnetos da Horda", members = 100, cap = 1000 } } }), BRANCH)
  check(F.ForwardTarget(R2, MAIN) == BRANCH, "(8) the main full: recruitTo first, room or not")
  check(F.ForwardTarget(R2, BRANCH) == "Bisnetos da Horda", "(8) from recruitTo itself: the next by room")
  local full = F.Read(contract({ full = false, guilds = {
    { name = MAIN, main = true }, { name = BRANCH, self = true, members = 1000, cap = 1000 } } }), BRANCH)
  check(F.ForwardTarget(full, BRANCH) == MAIN, "(8) nothing with room: the first other guild, the main")
  local n, g = F.ParseSend(P, "Recruta-Realm Netos da Horda")
  check(n == "Recruta-Realm" and g == BRANCH, "(8) a name, then the guild's name with its spaces")
  n, g = F.ParseSend(P, "Ana Lima bisnetos da horda", true)
  check(n == "Ana Lima" and g == "Bisnetos da Horda", "(8) WoW: Forever's surname and a guild in any case")
  n, g = F.ParseSend(P, "Ana Lima", true)
  check(n == "Ana Lima" and g == nil, "(8) a whole name and no guild: the default")
  n, g = F.ParseSend(P, "Recruta Outra Guilda")
  check(n == "Recruta" and g == "Outra Guilda", "(8) a guild the family does not have stays a guild, never part of the name")
  check(F.ParseSend(P, "   ") == nil, "(8) nothing typed: nothing")
end

-- The main, NOT full: an officer sends a player to the branch by hand; the branch's officer may accept it.
local menus = {}
Menu = { ModifyMenu = function(tag, fn) menus[tag] = fn end }
load("tbc", MAIN, 0)
F = GuildOS.Family
env.block = { guild = MAIN, at = 1790999000, family = contract({ full = false, guilds = {
  { name = MAIN, main = true, self = true, members = 700, cap = 1000 }, { name = BRANCH, members = 12, cap = 1000 } } }) }
env.roster = { { "Ana", 0 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
check(F:Active() and not F:Full() and not F:Redirect() and F:CanForward(), "(8) the main is not full; its officer may send by hand")
local n8 = #env.addon
check(F:Forward("Recruta-Realm") == true and #env.addon == n8, "(8) Forward says the job went, never sent inside the click")
runTimers(env.clock)
check(env.addon[n8 + 1] and env.addon[n8 + 1].text:find("^1\tfwd\t3\t1\t0\tRecruta%-Realm\t2\t1$"),
  "(8) a \"fwd\" job on the family channel: the whole name and the branch's index")
local function printedHas(s) for _, p in ipairs(env.printed) do if p:find(s, 1, true) then return true end end return false end
check(printedHas("Sent Recruta-Realm to " .. BRANCH .. "'s officers on the family channel. This client cannot tell which of them are online")
  and not printedHas("is online right now"), "(8) no officer of the branch heard: sent, and who is online cannot be told (never \"nobody online\")")
local sentWhispers = 0
for _, s in ipairs(env.sent) do if s.chatType == "WHISPER" then sentWhispers = sentWhispers + 1 end end
check(sentWhispers == 0 and not F:ForwardWhispers(), "(8) the player is not whispered unless the officer turns it on")
-- A branch officer heard: named.
addonLine(F:ChannelName(), F.EncodeMsg("hi", 3, 2, 0, { "-" }), "Neta-Realm")
env.clock = env.clock + 10
F:SetForwardWhispers(true)
n8 = #env.addon
F:HandleCommand("send Outro-Realm netos da horda")
runTimers(env.clock)
local outro = false
for i = n8 + 1, #env.addon do if env.addon[i].text:find("^1\tfwd\t3\t1\t0\tOutro%-Realm\t2\t1$") then outro = true end end
check(outro, "(8) /gos family send <name> <guild>")
check(printedHas("Sent Outro-Realm to " .. BRANCH .. "'s officers (Neta)."), "(8) and told which officers of it were heard")
local w
for _, s in ipairs(env.sent) do if s.chatType == "WHISPER" then w = s end end
check(w and w.target == "Outro-Realm" and w.msg == "Hi! I've passed your request from " .. MAIN .. " to " .. BRANCH
  .. ", a guild of the same family; an officer there will invite you.", "(8) with the switch on, the player is whispered where they go")
F:SetForwardWhispers(false)
-- Two at once: the second waits SENDER_GAP, or the others would drop it.
env.clock = env.clock + 10
n8 = #env.addon
F:Forward("Um-Realm", BRANCH)
F:Forward("Dois-Realm", BRANCH)
runTimers(env.clock)
check(#env.addon == n8 + 1, "(8) a second name at once waits its turn")
runTimers(env.clock + F.SENDER_GAP + 1)
local dois = false
for i = n8 + 2, #env.addon do if env.addon[i].text:find("^1\tfwd\t.*\tDois%-Realm\t2\t1$") then dois = true end end
check(dois, "(8) and goes after the sender's gap")
-- Refusals.
n8 = #env.addon
F:Forward("Victim|cffff0000x", BRANCH)
F:HandleCommand("send Recruta Outra Guilda")
F:Forward("Recruta-Realm", MAIN)
check(#env.addon == n8 and printedHas("is not a character's name.") and printedHas("No other guild of the family is called Outra Guilda"),
  "(8) a name no character has, a guild of no family, our own guild: nothing sent, the officer told why")
env.rank = 5
check(not F:CanForward() and F:Forward("Recruta-Realm") == false and #env.addon == n8
  and printedHas("Only an officer of the family can send a player to another guild of it."), "(8) a member may not send")
-- The right-click menu on a name (retail's Menu.ModifyMenu): only for a family officer.
local function openMenu(tag, ctx)
  local root = { items = {} }
  function root:CreateDivider() self.items[#self.items + 1] = "-" end
  function root:CreateButton(text, fn)
    local b = { text = text, fn = fn, items = {} }
    b.CreateButton, b.CreateCheckbox = root.CreateButton, root.CreateCheckbox
    self.items[#self.items + 1] = b
    return b
  end
  function root:CreateCheckbox(text, get, set)
    self.items[#self.items + 1] = { text = text, get = get, set = set, check = true }
  end
  menus[tag](nil, root, ctx)
  return root
end
check(menus.MENU_UNIT_PLAYER and menus.MENU_UNIT_FRIEND, "(8) the player menus took the entry (unit frames, a name in chat)")
check(#openMenu("MENU_UNIT_FRIEND", { name = "Recruta", server = "Outro" }).items == 0, "(8) nothing on a member's menu")
env.rank = 0
check(#openMenu("MENU_UNIT_FRIEND", { name = "Ana" }).items == 0, "(8) nor on this character's own name")
local root = openMenu("MENU_UNIT_FRIEND", { name = "Recruta", server = "Outro" })
local entry = root.items[2]
check(root.items[1] == "-" and entry and entry.text == "Send to family guild" and #entry.items == 2 and entry.items[1].text == BRANCH,
  "(8) an officer's: \"Send to family guild\", one line a guild")
local cb8 = entry.items[2]
check(cb8.check and cb8.text == "Whisper the player where they go" and not cb8.get(), "(8) then the whisper switch, a checkbox")
cb8.set()
check(F:ForwardWhispers() and cb8.get(), "(8) a click on it turns it on")
cb8.set()
check(not F:ForwardWhispers(), "(8) and off")
env.clock = env.clock + 10
n8 = #env.addon
entry.items[1].fn()
runTimers(env.clock)
check(env.addon[n8 + 1] and env.addon[n8 + 1].text:find("^1\tfwd\t3\t1\t0\tRecruta%-Outro\t2\t1$"), "(8) its click sends the name with its realm")
env.joined[F:ChannelName()] = nil
n8 = #env.addon
check(F:Forward("Fora-Realm") == false and #env.addon == n8
  and printedHas("Fora-Realm could not be sent: this character is not in the family channel (/gos family join)."),
  "(8) out of the channel: told it did not go, and why")
Menu = nil

-- The branch's officer: the main is not full, the job is accepted only as a forward from a family officer.
load("tbc", BRANCH, 0)
F = GuildOS.Family
AQ = GuildOS.ActionQueue
env.block = { guild = BRANCH, at = 1790999000, family = contract({ full = false }) }
env.roster = { { "Ana", 0 }, { "Ofi", 0 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
check(F:Active() and not F:Full(), "(8) the branch, the main not full")
CH = F:ChannelName()
famMsg("inv", 1, 0, { "Velho-Realm" }, "Chefe-Realm")
check(AQ:Pending() == 0, "(8) an automatic hand-off still needs the main full")
env.clock = env.clock + 10
famMsg("fwd", 1, 5, { "Recruta-Realm", "2" }, "Raso-Realm")
check(AQ:Pending() == 0, "(8) a forward from a member of the main who is no officer: nothing")
famMsg("fwd", 1, 0, { "Recruta-Realm", "1" }, "Chefe-Realm")
check(AQ:Pending() == 0, "(8) a forward for another guild (the main): nothing here")
famMsg("fwd", 2, 0, { "Recruta-Realm", "2" }, "Intruso-Realm")
check(AQ:Pending() == 0, "(8) one claiming our guild and not on our roster: nothing")
famMsg("fwd", 2, 0, { "Recruta-Realm", "2" }, "Ofi-Realm")
check(AQ:Pending() == 0, "(8) nor from an officer of our own guild (they invite by themselves)")
env.clock = env.clock + 10
GuildOS.BanList = { IsBanned = function(_, n) return n == "Banido-Realm" end, AllianceBansFor = function() return nil end }
famMsg("fwd", 1, 0, { "Banido-Realm", "2" }, "Chefe-Realm")
check(AQ:Pending() == 0, "(8) a banned name: nothing, the bans still gate a forward")
env.clock = env.clock + 10
famMsg("fwd", 1, 0, { "Recruta-Realm", "2" }, "Chefe-Realm")
local job8 = AQ:Peek()
check(job8 and job8.name == "Recruta, asked by Chefe (" .. MAIN .. ")" and job8.force and #env.invited == 0,
  "(8) a family officer's forward waits for this officer's key press, the main not full")
check(printedHas("Chefe (" .. MAIN .. "), an officer of the family, sends you Recruta-Realm to invite to " .. BRANCH .. "."),
  "(8) and says who sent it, not that the main is full")
env.officers["Ofi-Realm"] = true
famMsg("took", 2, 0, { "Recruta-Realm" }, "Ofi-Realm")
check(AQ:Pending() == 0, "(8) another officer of ours took it: off this queue")
GuildOS.BanList = nil

-- The main's officer gets a forward from a branch officer (rank 2 maps to the main's 1).
load("tbc", MAIN, 0)
F = GuildOS.Family
AQ = GuildOS.ActionQueue
env.block = { guild = MAIN, at = 1790999000, family = contract({ full = false, guilds = {
  { name = MAIN, main = true, self = true, members = 700, cap = 1000 }, { name = BRANCH, members = 12, cap = 1000 } } }) }
env.roster = { { "Ana", 0 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
CH = F:ChannelName()
famMsg("fwd", 2, 3, { "Volta-Realm", "1" }, "Neto-Realm")
check(AQ:Pending() == 0, "(8) a branch member below the officers: nothing")
env.clock = env.clock + 10
famMsg("fwd", 2, 2, { "Volta-Realm", "1" }, "Neta-Realm")
check(AQ:Peek() and AQ:Peek().name == "Volta, asked by Neta (" .. BRANCH .. ")", "(8) a branch officer may send one to the main")

-- (8) on WoW: Forever: the channel takes no addon message (#466, Compat.ChannelAddonOK), so the job goes as a line of
-- the channel inside the officer's key press or click, and the branch's officer reads it with the same checks.
load("forever", MAIN, 0)
F = GuildOS.Family
env.block = { guild = MAIN, at = 1790999000, family = contract({ full = false, guilds = {
  { name = MAIN, main = true, self = true, members = 700, cap = 1000 }, { name = BRANCH, members = 12, cap = 1000 } } }) }
env.roster = { { "Ana", 0 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
local function channelSent()
  local out = {}
  for _, m in ipairs(env.sent) do if m.chatType == "CHANNEL" then out[#out + 1] = m end end
  return out
end
check(F:CanForward() and not GuildOS.Compat.ChannelAddonOK() and select(2, F:_SendReady()) == "addon",
  "(8) WoW: Forever, no channel probe: no addon message may go on the channel, and _SendReady says so")
local nA, nS = #env.addon, #channelSent()
check(F:Forward("Recruta-Realm") == true, "(8) WoW: Forever: Forward says the job went")
local fl = channelSent()[nS + 1]
check(#env.addon == nA and fl and fl.target == 7 and fl.msg == "~1~fwd~3~1~0~Recruta-Realm~2~1",
  "(8) WoW: Forever: as a line of the family channel from the key press, no addon message")
check(F.LineJob(fl.msg) == F.EncodeMsg("fwd", 3, 1, 0, { "Recruta-Realm", 2, 1 }) and F.LineJob("gabc x") == nil,
  "(8) the line carries the addon message's text; a /g line is none")
check(printedHas("Sent Recruta-Realm to " .. BRANCH .. "'s officers on the family channel. This client cannot tell which of them are online"),
  "(8) WoW: Forever: told it went, and honestly that who is online cannot be known (no hello travels)")
check(not printedHas("could not be sent: the family channel is not open"), "(8) never the old line that blamed the channel")
nS = #channelSent()
check(F:Forward("Dois-Realm") == false and #channelSent() == nS
  and printedHas("Dois-Realm could not be sent: the family channel is busy. Try again in a few seconds."),
  "(8) WoW: Forever: a second name at once cannot wait for the sender's gap (no timer sends a line): told to try again")
env.clock = env.clock + 10
local lockdown = GuildOS.Compat.InChatLockdown
GuildOS.Compat.InChatLockdown = function() return true end
check(F:Forward("Tres-Realm") == false and #channelSent() == nS
  and printedHas("Tres-Realm could not be sent: the game is holding chat messages right now (combat or an encounter)."),
  "(8) chat held by the game: told so, nothing sent")
GuildOS.Compat.InChatLockdown = lockdown
F:_OnNotice("THROTTLED", "7. " .. F:ChannelName())
check(F:Throttled() and F:Forward("Quatro-Realm") == false and #channelSent() == nS
  and printedHas("Quatro-Realm could not be sent: the family channel is busy."), "(8) the server said too fast: told so")
env.clock = env.clock + 10
-- Daniel's probe on WoW: Forever: the command's message not sent, the timer's came back. The addon message goes,
-- and only from a timer, never inside the command or click.
GuildOSDB.probeChannel = { timer = true, click = false, heard = { timer = true, click = false }, build = GuildOS.Client.build }
env.clock = env.clock + GuildOS.Compat.CHANNEL_HOLD_MAX   -- past the hold the throttle notice above set
nA, nS = #env.addon, #channelSent()
check(GuildOS.Compat.ChannelAddonOK() and F:Forward("Seis-Realm") == true and #env.addon == nA
  and #channelSent() == nS + 1 and channelSent()[nS + 1].msg == "~1~fwd~3~1~0~Seis-Realm~2~1",
  "(8) WoW: Forever, the probe heard a timer's (Daniel's): no addon message inside the command, but the line from it")
runTimers(env.clock)
check(env.addon[nA + 1] and env.addon[nA + 1].channel == "CHANNEL" and env.addon[nA + 1].text:find("\tfwd\t.*\tSeis%-Realm\t2\t1$")
  and #channelSent() == nS + 1, "(8) and the addon message from the timer: both ways, for a receiver that misses one")
GuildOSDB.probeChannel = nil
env.clock = env.clock + 10
nS = #channelSent()
env.joined[F:ChannelName()] = nil
check(F:Forward("Cinco-Realm") == false and #channelSent() == nS
  and printedHas("Cinco-Realm could not be sent: this character is not in the family channel"), "(8) WoW: Forever, out of the channel")

-- The branch's officer on WoW: Forever: the line, from a family officer only, onto the /ginvite line to copy.
load("forever", BRANCH, 0)
F = GuildOS.Family
AQ = GuildOS.ActionQueue
env.block = { guild = BRANCH, at = 1790999000, family = contract({ full = false }) }
env.roster = { { "Ana", 0 }, { "Ofi", 0 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
CH = F:ChannelName()
local function famLine(kind, gi_, rank_, fields_, sender)
  channelLine(CH, F.JobLine(F.EncodeMsg(kind, 3, gi_, rank_, fields_)), sender)
end
local drawn = #env.added + #env.replayed[1]
famLine("fwd", 1, 5, { "Recruta-Realm", "2" }, "Raso-Realm")
check(AQ:Pending() == 0 and AQ:NextTyped() == nil, "(8) WoW: Forever: a line from a member of the main who is no officer: nothing")
famLine("fwd", 2, 0, { "Recruta-Realm", "2" }, "Ofi-Realm")
check(AQ:NextTyped() == nil, "(8) nor from an officer of our own guild")
famLine("fwd", 1, 0, { "Recruta-Realm", "1" }, "Chefe-Realm")
check(AQ:NextTyped() == nil, "(8) nor one for another guild")
env.clock = env.clock + 10
famLine("hi", 1, 0, { "-" }, "Chefe2-Realm")
check(F.heard.Chefe2 == nil, "(8) a line carries only \"fwd\": never another kind (a hello so said is not heard)")
env.clock = env.clock + 10
famLine("fwd", 1, 0, { "Recruta-Realm", "2" }, "Chefe-Realm")
check(AQ:NextTyped() == "Recruta-Realm" and #env.invited == 0, "(8) WoW: Forever: a family officer's line: the /ginvite line to copy")
check(#env.added + #env.replayed[1] == drawn, "(8) a job's line is never drawn as /g")

-- (9) Reach (v2.9.21 hotfix): a sender whose probe heard its own timer message went by the addon message alone, and an
-- officer of the other guild on the same version never got it. Now both ways, taken once; a forward needs no auto-invite;
-- a main officer below the default threshold is believed by a branch when the job says the main's threshold.
load("tbc", MAIN, 2)
F = GuildOS.Family
env.block = { guild = MAIN, at = 1790999000, family = contract({ full = false, guilds = {
  { name = MAIN, main = true, self = true, members = 700, cap = 1000 }, { name = BRANCH, members = 12, cap = 1000 } } }) }
env.roster = { { "Ana", 2 } }
GuildOS.db.settings.officerMaxRank = 2
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
local function lines()
  local out = {}
  for _, m in ipairs(env.sent) do if m.chatType == "CHANNEL" then out[#out + 1] = m.msg end end
  return out
end
local nA9, nL9 = #env.addon, #lines()
check(F:CanForward() and F:Forward("Recruta-Realm") == true, "(9) a main officer of rank 2 under a threshold of 2 sends")
check(lines()[nL9 + 1] == "~1~fwd~3~1~2~Recruta-Realm~2~2" and #env.addon == nA9,
  "(9) the line from the click at once, carrying the main's threshold")
runTimers(env.clock)
check(env.addon[nA9 + 1] and env.addon[nA9 + 1].text == "1\tfwd\t3\t1\t2\tRecruta-Realm\t2\t2", "(9) and the addon message from a timer")
-- The whisper: this character's switch, set where the send happens.
check(not F:ForwardWhispers(), "(9) the whisper is off by default")
env.clock = env.clock + 10
local w9 = #env.sent
F:HandleCommand("send Um-Realm netos da horda -w")
local last = env.sent[#env.sent]
check(last.chatType == "WHISPER" and last.target == "Um-Realm" and last.msg == "Hi! I've passed your request from " .. MAIN
  .. " to " .. BRANCH .. ", a guild of the same family; an officer there will invite you." and #env.sent > w9,
  "(9) /gos family send ... -w: the player whispered from the command itself, and the guild not read as part of the name")
check(F:ForwardWhispers() and GuildOSDB.familyWhisper["Ana-Realm"] == true, "(9) and remembered for this character")
F:SetWhisperTemplate("Oi! %s -> %s, 100% sure |cffff0000x")
check(F:WhisperTemplate() == "Oi! %s -> %s, 100% sure cffff0000x", "(9) the officers' own text, no bar kept")
env.clock = env.clock + 10
F:HandleCommand("send Dois-Realm")
check(env.sent[#env.sent].msg == "Oi! " .. MAIN .. " -> " .. BRANCH .. ", 100% sure cffff0000x", "(9) sent with its %s filled and other % kept")
env.clock = env.clock + 10
w9 = #env.sent
F:HandleCommand("send Tres-Realm -nw")
for i = w9 + 1, #env.sent do check(env.sent[i].chatType ~= "WHISPER", "(9) -nw: no whisper") end
check(not F:ForwardWhispers() and GuildOSDB.familyWhisper["Ana-Realm"] == false, "(9) and off remembered")
F:SetWhisperTemplate("")
check(F:WhisperTemplate() == nil, "(9) an empty text is the default again")
check(F.WhisperText("%s is full, %s next %d %%", "A", "B") == "A is full, B next %d %", "(9) WhisperText never breaks on a %")
local fullFam = F:Get()
fullFam.full, fullFam.recruitTo = true, BRANCH
check(F:WhisperFor(BRANCH) == "Hi! " .. MAIN .. " is full, so I've passed your request to " .. BRANCH .. "; an officer there will invite you.",
  "(9) the default says ours is full when it is")
fullFam.full, fullFam.recruitTo = false, nil
local spec = F:_PlayerMenu("Recruta-Outro")
local chk = spec and spec.items[#spec.items]
check(chk and chk.check and chk.text == "Whisper the player where they go" and not chk.check.get(), "(9) the right-click menu has the switch")
chk.check.set(true)
check(F:ForwardWhispers(), "(9) and it sets this character's switch")
F:SetForwardWhispers(false)
-- Surnames (WoW: Forever): the whisper goes to the name the game takes.
GuildOS.Client.has.surnames = true
UnitFullName = function() return "Ana", nil end
F:SetForwardWhispers(true)
env.clock = env.clock + 10
F:Forward("Ana Lima", BRANCH)
check(env.sent[#env.sent].chatType == "WHISPER" and env.sent[#env.sent].target == "Ana-Lima", "(9) a surname's whisper by WhisperTarget")
GuildOS.Client.has.surnames = false
UnitFullName = nil

-- The branch's officer: the auto-invite OFF, a main officer of rank 2.
load("tbc", BRANCH, 0)
F = GuildOS.Family
AQ = GuildOS.ActionQueue
env.block = { guild = BRANCH, at = 1790999000, family = contract({ full = false }) }
env.roster = { { "Ana", 0 } }
GuildOS.db.recruitment.autoInvite.enabled = false
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
CH = F:ChannelName()
famMsg("fwd", 1, 2, { "Recruta-Realm", "2" }, "Chefe-Realm")
check(AQ:Pending() == 0, "(9) a main sender of rank 2 that says no threshold: refused (the branch knows only 1)")
env.clock = env.clock + 10
famMsg("fwd", 1, 2, { "Recruta-Realm", "2", "12" }, "Chefe-Realm")
check(AQ:Pending() == 0, "(9) nor with a threshold out of range")
env.clock = env.clock + 10
famMsg("fwd", 1, 2, { "Recruta-Realm", "2", "2" }, "Chefe-Realm")
check(AQ:Pending() == 1 and AQ:Peek().name == "Recruta, asked by Chefe (" .. MAIN .. ")",
  "(9) with the main's threshold 2: taken, the auto-invite off (a forward is no auto-invite)")
env.clock = env.clock + 1
channelLine(CH, F.JobLine(F.EncodeMsg("fwd", 3, 1, 2, { "Recruta-Realm", "2", "2" })), "Chefe-Realm")
env.clock = env.clock + 10
channelLine(CH, F.JobLine(F.EncodeMsg("fwd", 3, 1, 2, { "Recruta-Realm", "2", "2" })), "Chefe-Realm")
local told = 0
for _, pl in ipairs(env.printed) do if pl:find("sends you Recruta-Realm", 1, true) then told = told + 1 end end
check(AQ:Pending() == 1 and told == 1, "(9) the same job by the other way: taken once, told once")
GuildOS.db.recruitment.autoInvite.enabled = false
env.clock = env.clock + 10
local fam9 = F:Get()
fam9.full, fam9.recruitTo = true, BRANCH
famMsg("inv", 1, 0, { "Auto-Realm" }, "Chefe2-Realm")
check(AQ:Pending() == 1, "(9) the automatic hand-off still needs the auto-invite on")

-- The branch's Guild Master (rank 0) on WoW: Forever, the auto-invite off (Daniel's receiver): the line of a main
-- officer reaches the /ginvite line to copy; no check leaves rank 0 out.
load("forever", BRANCH, 0)
F = GuildOS.Family
AQ = GuildOS.ActionQueue
env.block = { guild = BRANCH, at = 1790999000, family = contract({ full = false }) }
env.roster = { { "Ana", 0 } }
GuildOS.db.recruitment.autoInvite.enabled = false
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
CH = F:ChannelName()
check(select(3, GetGuildInfo("player")) == 0 and F:IsOfficer(BRANCH, 0) and F:CanForward(), "(9) the branch's GM is an officer of the family")
channelLine(CH, F.JobLine(F.EncodeMsg("fwd", 3, 1, 0, { "Gm-Realm", "2", "1" })), "Daniel-Realm")
check(AQ:NextTyped() == "Gm-Realm", "(9) the branch's GM, auto-invite off, WoW: Forever: the job from a main GM's line")
env.clock = env.clock + 10
addonLine(CH, F.EncodeMsg("fwd", 3, 1, 0, { "Gmdois-Realm", "2", "1" }), "Daniel-Realm")
local typed = {}
while AQ:NextTyped() do typed[#typed + 1] = AQ:NextTyped(); AQ:DoneTyped() end
check(typed[1] == "Gm-Realm" and typed[2] == "Gmdois-Realm", "(9) and by the addon message too")

-- ════════════════════════════════════════════════════════════════════════
-- 10. The shared /g's diagnostics: echo, drops by reason, coverage, versions
-- ════════════════════════════════════════════════════════════════════════
load("tbc", BRANCH, 2)
F, Link = GuildOS.Family, GuildOS.AllianceLink
env.block = { guild = BRANCH, at = 1790999000, family = contract() }
env.roster = { { "Ana", 2 }, { "Ofi", 0 }, { "Neto", 5 } }
fire("PLAYER_ENTERING_WORLD")
runTimers(130)
CH = F:ChannelName()
local function famSent()
  local out = {}
  for _, x in ipairs(env.sent) do if x.chatType == "CHANNEL" and x.target == 7 then out[#out + 1] = x.msg end end
  return out
end

-- Our own /g comes back from the channel: confirmed; one that never does reads lost.
local n0 = #famSent()
pressEnter("GUILD", "eco")
local mine1 = famSent()[n0 + 1]
check(mine1 and F.stats.echo.sent == 1 and #F.pending == 1, "(10) a /g part sent waits for its echo")
channelLine(CH, mine1, "Ana-Realm")
check(F.stats.echo.confirmed == 1 and #F.pending == 0, "(10) its echo confirms it")
pressEnter("GUILD", "perdido")
runTimers(env.clock + F.ECHO_WAIT + 1)
check(F.stats.echo.lost == 1 and #F.pending == 0, "(10) no echo within ECHO_WAIT: lost")

-- A long /g in two parts whose second never comes back: one line a press from then on, said once.
n0 = #famSent()
pressEnter("GUILD", string.rep("palavra ", 60))
local parts = {}
for i = n0 + 1, #famSent() do parts[#parts + 1] = famSent()[i] end
check(#parts >= 2, "(10) a long /g goes in parts")
channelLine(CH, parts[1], "Ana-Realm")
check(not F:OnePerPress(), "(10) not yet: only the first came back so far")
runTimers(env.clock + F.ECHO_WAIT + 1)
check(F:OnePerPress() and printedHas("each /g goes to the family in one line"), "(10) the second part lost: one line a press, said")
n0 = #famSent()
pressEnter("GUILD", string.rep("palavra ", 60))
check(#famSent() == n0 + 1 and F.stats.drop.unsent >= 1, "(10) the next long /g goes in one line, the rest counted unsent")

-- The server says too fast: the part just sent is the one it dropped.
runTimers(env.clock + F.ECHO_WAIT + 1)
env.clock = env.clock + 10
pressEnter("GUILD", "rapido")
F:_OnNotice("THROTTLED", "7. " .. CH)
check(F.stats.drop.throttled == 1 and #F.pending == 0, "(10) throttled: counted, not left waiting")

-- Chat held by the game.
env.clock = env.clock + 10
local held = GuildOS.Compat.InChatLockdown
GuildOS.Compat.InChatLockdown = function() return true end
pressEnter("GUILD", "em combate")
GuildOS.Compat.InChatLockdown = held
check(F.stats.drop.lockdown == 1, "(10) a lockdown: counted as held by the game")

-- In: why a family line was not drawn.
local mainLine = Link.Split("G", Link.Code(MAIN), "ola", MAIN)[1]
channelLine(CH, Link.Split("G", Link.Code("Outra"), "oi", "Outra")[1], "Zed-Realm")
check(F.stats.drop.code == 1, "(10) an unknown guild's line: code")
env.ignored["Iggy-Realm"] = true
channelLine(CH, mainLine, "Iggy-Realm")
check(F.stats.drop.ignored == 1, "(10) an ignored player's: ignored")
F:SetBridge(false)
env.clock = env.clock + 20
channelLine(CH, Link.Split("G", Link.Code(MAIN), "escondido", MAIN)[1], "Bob-Realm")
F:SetBridge(true)
check(F.stats.drop.hidden == 1, "(10) the player's switch: hidden")
ChatFrame1.shows = false
local shown = F.stats.shown
env.clock = env.clock + 20
channelLine(CH, Link.Split("G", Link.Code(MAIN), "ninguem ve", MAIN)[1], "Bob-Realm")
env.clock = env.clock + 20
channelLine(CH, Link.Split("G", Link.Code(MAIN), "de novo", MAIN)[1], "Bob-Realm")
ChatFrame1.shows = true
local warned = 0
for _, x in ipairs(env.printed) do if x:find("no chat window here shows guild chat", 1, true) then warned = warned + 1 end end
check(F.stats.drop.undrawn == 2 and F.stats.shown == shown and warned == 1, "(10) no frame shows /g: undrawn, not shown, warned once")
env.clock = env.clock + 20
channelLine(CH, Link.Split("G", Link.Code(MAIN), "visto", MAIN)[1], "Bob-Realm", "Player-1-B")
check(F.stats.shown == shown + 1, "(10) a drawn line counts as shown")

-- The last /g of each guild, kept across sessions.
check(GuildOS.db.familyLast and GuildOS.db.familyLast[MAIN] and GuildOS.db.familyLast[MAIN].who == "Bob"
  and F:LastHeard(MAIN).who == "Bob", "(10) the last /g heard of a guild is kept in the db")
F.last = {}
check(F:LastHeard(MAIN) and F:LastHeard(MAIN).who == "Bob", "(10) and read back after a reload")
GuildOS.db.familyLast.Outra = { t = 1, who = "X" }
env.clock = env.clock + 20
channelLine(CH, Link.Split("G", Link.Code(MAIN), "poda", MAIN)[1], "Bob-Realm", "Player-1-B")
check(GuildOS.db.familyLast.Outra == nil, "(10) only the family's guilds are kept")

-- The version in "hi", and who runs an old one.
check(F.HiVersion({ "-", "v:2.16.15" }) == "2.16.15" and F.HiVersion({ "-", "Ana-Realm@2" }) == nil
  and F.HiVersion({ "-", "v:x|y" }) == nil, "(10) HiVersion reads v:<version> only")
check(F.ReadAccount(F:Get(), GuildOS:LocalMemberKey("Ana-Realm"), { "-", "v:2.16.15", "Ana-Realm@2", "Ana-Outro@1" }) ~= nil,
  "(10) the account's characters still read with the version beside them")
GuildOS.VERSION = "2.16.15"
F._hiSaid = nil
env.addon = {}
F:SayHi(true)
local hi = env.addon[#env.addon]
check(hi and hi.text:find("\tv:2.16.15", 1, true), "(10) our hello says our version")
local function famMsg2(kind, gi_, rank_, fields_, sender)
  addonLine(CH, F.EncodeMsg(kind, 3, gi_, rank_, fields_), sender)
end
env.clock = env.clock + 10
famMsg2("hi", 1, 0, { "-", "v:2.14.0" }, "Velho-Realm")
famMsg2("hi", 1, 0, { "-", "v:2.16.15" }, "Novo-Realm")
famMsg2("hi", 1, 5, { "-" }, "Neto-Realm")
local old = {}
for _, o in ipairs(F:Outdated()) do old[o.who] = o.v or "none" end
check(old.Velho == "2.14.0" and old.Neto == "none" and old.Novo == nil, "(10) older than 2.15.1, or no version said: listed")

check(F.Older("2.14.0", "2.15.1") and F.Older("2.15", "2.15.1") and not F.Older("2.15.1", "2.15.1")
  and not F.Older("2.16.0", "2.15.1") and not F.Older("3.0", "2.15.1"), "(10) Older compares dotted numbers")

-- Who of ours is on the channel, against who is online.
local cov
for _, r in ipairs(F:Coverage({ "Ana", "Ofi", "Neto" })) do if r.mine then cov = r end end
check(cov and cov.online == 3 and cov.onChannel == 2 and #cov.missing == 1 and cov.missing[1] == "Ofi",
  "(10) our guild: online, on the channel, the missing named")
local main
for _, r in ipairs(F:Coverage({})) do if r.guild == MAIN then main = r end end
check(main and main.onChannel == 2 and main.online == nil, "(10) another guild: who the channel heard, its online unknown")

-- "Too many channels" lifts itself once a slot is free.
F._joinError = { name = CH, reason = "TOO_MANY_CHANNELS", t = 1 }
GetChannelList = function()
  local out = {}
  for i = 1, 10 do out[#out + 1] = i; out[#out + 1] = "C" .. i; out[#out + 1] = false end
  return unpack(out)
end
check(not F:_FreeSlot() and F:JoinError(), "(10) ten channels: the refusal stands")
GetChannelList = function() return 1, "General", false, 2, "Trade", false end
check(F:_FreeSlot() and F:JoinError() == nil, "(10) a slot free: lifted, to be tried again")
GetChannelList = nil

-- /gos family status says it all, never the key.
local report = table.concat(F:StatusReport(), "\n")
check(report:find("not shown / not delivered:", 1, true) and report:find("your /g echo:", 1, true)
  and not report:find(KEY, 1, true), "(10) the status report lists drops and the echo")
print(("family: %d checks passed"):format(checks))
