-- The alliance the GreenWall way (issue #348), run against the real Core/Core.lua, Core/Compat.lua,
-- Core/Utils.lua, Libs (LibDeflate, LibSerialize), Modules/Alliance.lua, Modules/AllianceChat.lua,
-- Modules/GuildChat.lua and Modules/AllianceLink.lua under a stubbed client.
--
-- One client of "Guilda A". Proves:
--   * the alliance code is read and refused when it is broken; an officer saves it, the guild hands it
--     on (set / ask / have), the newest wins, a removal sticks, and only an officer's copy counts;
--   * it is the alliance every module reads and names no ambassadors; the ambassador pact is gone and
--     its verbs say where alliances live now (audit #448, specs/salao/alianca.md §3.4);
--   * the hidden channel is joined with the key and taken out of the chat frames, its lines never
--     print raw, and the old pact's public channel is left once;
--   * a line of /g the player sends from a chat box or the Guild tab goes on the channel, inside the
--     key press; officer chat never does;
--   * a channel line from an allied guild is drawn as /g by the frame's own handler, tagged, in the
--     frames that show /g only; ours, our own guild's /g, an unknown guild's are not; the player's
--     switch turns the shared /g off; the room's lines go to the alliance feed, our guild's too;
--     a line too long for its frame goes in parts;
--   * who is on now is who was heard on the channel; a speaker's guild tags their whisper;
--   * the directory and open raids (GOSALLY1) answer nothing without the site's block, and what reads
--     them works once they do (the block itself: tools/guild-block.lua);
--   * an officer blocks an allied guild (review A): its /g and room lines are not shown, it is not on now,
--     /gos ally block|unblock, kept through a key change;
--   * the old pact's channel is left by each of the account's characters, never the code's own channel
--     when the names meet (reviews B, C);
--   * guildos.me's code (GOSGILD1 `alliance`) is held to its shape, wins over a pasted one and the GM's
--     note, is never written into the guild's copy; a new key leaves the old channel and joins with the
--     new one; a block that names none ends the alliance and leaves its channel, the dead code in the
--     note does not come back, another code an officer pasted does;
--   * the short code goes in the guild master's public note and every member reads it from there,
--     nobody online; the guilds are the ones heard on the channel; the relay asks back a newer
--     holder and keeps a copy that came before the roster (issue #431).
--
--   luajit -e 'ADDON="."' tools/alliance-link.lua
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
local NOW = 1791000000
function GetServerTime() return NOW end
time = function() return NOW end
function GetTime() return NOW end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetRealmName() return "Realm" end
function GetNormalizedRealmName() return "Realm" end
function UnitName() return "Ana" end
function GetGuildInfo() return "Guilda A", "Officer", 1, nil end
function IsInGuild() return true end
function GetNumGuildMembers() return 0 end
function Ambiguate(name) return (tostring(name):gsub("%-.*$", "")) end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function strsplit(sep, s, n)
  local out, start = {}, 1
  while true do
    if n and #out == n - 1 then out[#out + 1] = s:sub(start); break end
    local i = s:find(sep, start, true)
    if not i then out[#out + 1] = s:sub(start); break end
    out[#out + 1] = s:sub(start, i - 1)
    start = i + 1
  end
  return unpack(out)
end
function GetPlayerInfoByGUID(guid) if guid == "Player-1-B" then return "Mage", "MAGE" end end
CHAT_GUILD_GET = "|Hchannel:GUILD|h[Guild]|h %s: "
NUM_CHAT_WINDOWS = 2


-- Channels: joined with a password, listed in frames, numbered.
local joined, channelArgs, removed = {}, {}, {}
local chanTable = joined   -- the channels joined (a later `joined` is another test's)
function JoinTemporaryChannel(name, password) joined[name] = password; channelArgs[#channelArgs + 1] = { name, password } end
function GetChannelName(name) return joined[name] and 5 or 0 end
local frameChannels = { { "GOSANUCLEO", 0, "General", 1 }, {} }
function GetChatWindowChannels(i) return unpack(frameChannels[i] or {}) end
function ChatFrame_RemoveChannel(frame, name) removed[#removed + 1] = { frame = frame, name = name } end

local sent = {}
function SendChatMessage(msg, chatType, lang, target) sent[#sent + 1] = { msg = msg, chatType = chatType, target = target } end

-- Two chat frames: the first shows /g. The frame's handler records what it is handed.
local replayed = { {}, {} }
ChatFrame1 = { shows = true }
ChatFrame2 = { shows = false }
function ChatFrame_ContainsMessageGroup(f, group) return group == "GUILD" and f.shows end
function ChatFrame_MessageEventHandler(frame, event, ...)
  local i = frame == ChatFrame1 and 1 or 2
  replayed[i][#replayed[i] + 1] = { event = event, args = { ... } }
  return true
end
DEFAULT_CHAT_FRAME = { AddMessage = function() end }

-- Chat filters, by event.
local filters = {}
function ChatFrame_AddMessageEventFilter(event, fn) filters[event] = filters[event] or {}; table.insert(filters[event], fn) end

-- The chat box and its ParseText, post-hooked as the game does.
local box = { attrs = {}, text = "" }
function box:GetAttribute(k) return self.attrs[k] end
function box:GetText() return self.text end
function box:ParseText() end
ChatFrame1EditBox = box
function hooksecurefunc(a, b, c)
  if type(a) == "table" then
    local orig = a[b]
    a[b] = function(...) local r = orig(...); c(...); return r end
  elseif type(a) == "string" then
    local orig = _G[a]
    _G[a] = function(...) local r = orig(...); b(...); return r end
  end
end

local ignored = {}
C_FriendList = { IsIgnored = function(name) return ignored[name] == true end }
local deferred, defer = {}, false
C_Timer = {
  After = function(_, fn) if defer then deferred[#deferred + 1] = fn else fn() end end,
  NewTicker = function() return { Cancel = function() end } end,
}

local frames = {}
function CreateFrame()
  local f = { events = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:UnregisterAllEvents() self.events = {} end
  function f:SetScript(_, fn) self.fn = fn end
  function f:HookScript() end
  frames[#frames + 1] = f
  return f
end

local registry = {}
LibStub = setmetatable({
  NewLibrary = function(_, name) registry[name] = registry[name] or {}; return registry[name] end,
  GetLibrary = function(_, name, silent)
    if registry[name] or silent then return registry[name] end
    error("no lib " .. name)
  end,
}, { __call = function(_, name, silent)
  if registry[name] or silent then return registry[name] end
  error("no lib " .. name)
end })

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test",
            SelfTest = { Register = function() end } }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Libs/LibDeflate.lua")
dofile(ADDON .. "/Libs/LibSerialize.lua")
dofile(ADDON .. "/Modules/Alliance.lua")
dofile(ADDON .. "/Modules/AllianceChat.lua")
dofile(ADDON .. "/Modules/GuildChat.lua")
dofile(ADDON .. "/Modules/AllianceLink.lua")
GuildOS.State = GuildOS.State or {}
GuildOS.isGuilded = true
GuildOS.db = { members = {} }
local officer = true
GuildOS.IsOfficer = function() return officer end
local officers = { ["Ofi-Realm"] = true, ["Ana-Realm"] = true }
GuildOS.IsOfficerByName = function(_, name) return officers[name] == true end
-- The guild's sync: what we publish, and the handler the module registers.
local published, syncHandlers = {}, {}
GuildOS.SyncService = {
  Publish = function(_, dom, act, data) published[#published + 1] = { dom = dom, act = act, data = data } end,
  On = function(_, dom, fn) syncHandlers[dom] = fn end,
}
local function setCode(line, rev) GuildOS.db.allianceLink = { line = line, rev = rev or 1 } end
-- The hidden channel's name comes from the code: the tag and a hash of the key (follow-up 1).
local CH = GuildOS.AllianceLink.ChannelNameFor("NUCLEO", "Kx7Pq2Lm9Z")
frameChannels[1][1] = CH

local A, Link, Chat, GC = GuildOS.Alliance, GuildOS.AllianceLink, GuildOS.AllianceChat, GuildOS.GuildChat
local printed = {}
GuildOS.Print = function(_, msg) printed[#printed + 1] = msg end
Chat:Prefs()
Link:Initialize()
check(#(filters.CHAT_MSG_CHANNEL or {}) == 1, "the channel's lines get a filter")

-- ── 1. The line ────────────────────────────────────────────────────────
local line = Link.Build("nucleo", "Kx7Pq2Lm9Z", { "Guilda A", "Guilda B", "Guilda C" })
check(line == "GOS=NUCLEO:Kx7Pq2Lm9Z:Guilda A;Guilda B;Guilda C", "the line reads as documented")
local cfg = Link.Parse("Bem-vindos!\n" .. line .. "\nRaide quinta")
check(cfg and cfg.tag == "NUCLEO" and cfg.key == "Kx7Pq2Lm9Z" and #cfg.order == 3, "parsed out of any text around it")
check(cfg.guilds["Guilda B"] == Link.Code("Guilda B") and cfg.codes[Link.Code("Guilda C")] == "Guilda C", "codes both ways")
check(#Link.Code("Guilda B") == 3 and Link.Code("Guilda B") == Link.Code("Guilda B"), "a code is three characters, stable")
check(Link.Parse("GOS=NUCLEO:Kx7Pq2Lm9Z:Guilda A") == nil, "one guild is no alliance")
check(Link.Parse("GOS=NUCLEO:k:Guilda A;Guilda B") == nil, "a key too short is refused")
check(Link.Parse("GOS=...:Kx7Pq2Lm9Z:Guilda A;Guilda B") == nil, "a tag with nothing usable is refused")
check(Link.Parse("nada aqui") == nil and Link.Parse(nil) == nil, "no line, no alliance")
local short = Link.Build("nucleo", "Kx7Pq2Lm9Z")
check(short == "GOS=NUCLEO:Kx7Pq2Lm9Z", "the short code names no guild (issue #431)")
local sc = Link.Parse("Main do GM " .. short)
check(sc and sc.open and sc.tag == "NUCLEO" and sc.key == "Kx7Pq2Lm9Z" and sc.line == short, "read in the middle of a note")
check(#Link.Build(string.rep("T", 12), Link.NewKey()) <= Link.NOTE_MAX, "the longest short code fits a public note")
-- The hidden channel's name (follow-up 1): from the code alone, so every guild agrees; a new key is a new channel.
local longest = Link.ChannelNameFor(string.rep("T", 12), "Zz9Yy8Xx7W")
check(#longest == 22 and longest:match("^[A-Za-z0-9]+$") and longest:sub(1, 16) == "GOSA" .. string.rep("T", 12),
  "the longest channel name is 22 letters and digits, no hyphen, under the 31 the game keeps")
check(Link.ChannelNameFor("NUCLEO", "Kx7Pq2Lm9Z") == Link.ChannelNameFor("nucleo", "Kx7Pq2Lm9Z"), "the same code, the same channel")
check(Link.ChannelNameFor("NUCLEO", "Kx7Pq2Lm9Z") ~= Link.ChannelNameFor("NUCLEO", "Kx7Pq2Lm9Y"), "another key, another channel")
local key = Link.NewKey()
check(#key == Link.KEY_LEN and key:match("^%w+$"), "a new key is alphanumeric")
check(Link.Decode(Link.Encode("G", "abc", "oi gente")) == "G", "a channel line round-trips")
local k2, c2, t2 = Link.Decode("Gabc oi gente")
check(k2 == "G" and c2 == "abc" and t2 == "oi gente", "decoded into kind, code and text")
check(Link.Decode("oi gente") == nil, "a human line is not ours")
check(#Link.Encode("G", "abc", string.rep("é", 200)) <= 255, "a long line fits the chat line")

-- ── 2. The alliance comes from the alliance code ───────────────────────
check(A:Get() == nil and A:Name() == nil, "no code, no alliance")
setCode(line)
local pact = A:Get()
check(pact and pact.source == "link" and pact.tag == "NUCLEO" and A:Name() == "NUCLEO", "the code is the alliance")
check(pact.guilds["Guilda C"] and #pact.guilds["Guilda C"].ambassadors == 0, "and names no ambassadors")
check(A:CanAdminister(), "an officer of a guild in it may hide a line of the room")
setCode("GOS=NUCLEO:Kx7Pq2Lm9Z:Guilda B;Guilda C")
check(A:Get() == nil, "a code that does not name this guild is not this guild's alliance")
setCode(line)
-- The ambassador pact is gone (audit #448): its verbs say where alliances live now.
for _, verb in ipairs({ "create NUC Nucleo", "invite Zed", "leave", "join X-1", "code", "amb add Bob" }) do
  printed = {}
  A:HandleCommand(verb)
  check(#printed == 1 and printed[1] == "Create, invite and leave under Alliance › Manage (the guild master or an officer with the permission), or on guildos.me.", "/gos ally " .. verb .. ": the migration line")
end
printed = {}
A:HandleCommand("")
check(printed[1] == "Alliance NUCLEO [NUCLEO] - 3 guilds", "/gos ally: the alliance and its guilds")
for _, gone in ipairs({ "Create", "Invite", "Leave", "OnMessage", "Send", "ElectBridge", "SendToAmbassadors", "BoardPosts" }) do
  check(A[gone] == nil, "the pact's " .. gone .. " is gone")
end
check(GuildOS.AllianceSync == nil and Link.Candidates == nil and Link.Learn == nil, "and so are its sync and its mesh discovery")
check(Chat.PromoteAmbassadors == nil and Chat.EnsureAmbassadorOwnership == nil, "and the ambassadors' channel moderation")

-- ── 3. The hidden channel ──────────────────────────────────────────────
joined["GOSOLD"] = ""
GuildOS.db.allianceLeaveChannel = "GOSOLD"   -- kept by ResolveGuildDB when it cleared the old pact
local left = {}
function LeaveChannelByName(name) left[#left + 1] = name; joined[name] = nil end
check(Chat:EnsureJoined(), "the watchdog joins it")
check(left[1] == "GOSOLD" and #left == 1, "and leaves the old pact's public channel, once")
check(GuildOS.db.allianceLeaveChannel == "GOSOLD" and GuildOS.db.allianceLeftBy["Ana-Realm"] == true,
  "review B: the name stays for the account's other characters, this one marked as having left it")
check(joined[CH] == "Kx7Pq2Lm9Z", "with the key as the password")
check(#removed == 1 and removed[1].frame == ChatFrame1 and removed[1].name == CH, "and takes it out of the frame that listed it")
Chat:EnsureJoined()
check(#left == 1, "the old channel is left never again")
-- Review B: another character of the account, sharing the guild's db, is in the old channel too and leaves it.
local realUnitName = UnitName
UnitName = function() return "Bia" end
joined["GOSOLD"] = ""
Chat:EnsureJoined()
check(#left == 2 and left[2] == "GOSOLD" and GuildOS.db.allianceLeftBy["Bia-Realm"] == true,
  "review B: a second character of the account leaves the old channel as well")
UnitName = realUnitName
-- Review 2: the hidden channel as 1.27-1.43 named it (GOSA .. TAG, no hash of the key) is left once per character.
do
  local n = #left
  joined["GOSANUCLEO"] = "Kx7Pq2Lm9Z"
  Chat:EnsureJoined()
  check(#left == n + 1 and left[#left] == "GOSANUCLEO" and joined[CH] ~= nil,
    "review 2: the unhashed channel of the code in force is left, the hashed one kept")
  joined["GOSANUCLEO"] = "Kx7Pq2Lm9Z"
  Chat:EnsureJoined()
  check(#left == n + 1, "review 2: once per character (a channel joined again by hand stays)")
  UnitName = function() return "Bia" end
  Chat:EnsureJoined()
  check(#left == n + 2 and left[#left] == "GOSANUCLEO", "review 2: another character of the account leaves it too")
  UnitName = realUnitName
  joined["GOSANUCLEO"] = nil
end
-- Review C: an old pact's channel name that is the hidden channel in force is never left as the old one.
do
  local keepLink, keepLeft = GuildOS.db.allianceLink, GuildOS.db.allianceLeftBy
  local BR = Link.ChannelNameFor("BR", "Kx7Pq2Lm9Z")
  GuildOS.db.allianceLeftBy, GuildOS.db.allianceLeaveChannel = {}, BR
  setCode("GOS=BR:Kx7Pq2Lm9Z", 2)
  Link._pact = nil
  joined[BR] = "Kx7Pq2Lm9Z"
  local n = #left
  Chat:_LeaveLegacy()
  check(#left == n and joined[BR] ~= nil, "review C: the old name that is the channel in force is not left")
  GuildOS.db.allianceLink, GuildOS.db.allianceLeftBy, GuildOS.db.allianceLeaveChannel = keepLink, keepLeft, "GOSOLD"
  joined[BR] = nil
  Link._pact = nil
  GuildOS.db.allianceLinkJoined = nil
  Chat:EnsureJoined()
end
local hidden = filters.CHAT_MSG_CHANNEL[1](nil, "CHAT_MSG_CHANNEL", "Gabc x", "Bob", "", "", "", "", 0, 5, CH)
check(hidden == true, "its lines never print raw")
check(not filters.CHAT_MSG_CHANNEL[1](nil, "CHAT_MSG_CHANNEL", "oi", "Bob", "", "", "", "", 0, 1, "General"), "another channel passes")
check(filters.CHAT_MSG_CHANNEL_NOTICE and filters.CHAT_MSG_CHANNEL_JOIN, "its notices are filtered too")

-- ── 4. Out: the player's own words, in the key press ───────────────────
sent = {}
box.attrs.chatType, box.text = "GUILD", "alguem pra kara?"
box:ParseText(1)
check(#sent == 1 and sent[1].chatType == "CHANNEL" and sent[1].target == 5, "a line of /g goes on the channel")
check(sent[1].msg == "g" .. Link.Code("Guilda A") .. " Guilda A# alguem pra kara?", "framed with our guild's code and name (protocol 2)")
sent = {}
box:ParseText(true)
check(#sent == 1, "a client that sends with true sends too (issue #431)")
sent = {}
box:ParseText(0)
check(#sent == 0, "only the send, not the typing")
box.attrs.chatType = "OFFICER"
box:ParseText(1)
check(#sent == 0, "officer chat never goes")
box.attrs.chatType = "SAY"
box:ParseText(1)
check(#sent == 0, "nor anything else")
GC:Send("pelo addon", nil)
local toChannel = 0
for _, m in ipairs(sent) do if m.chatType == "CHANNEL" then toChannel = toChannel + 1 end end
check(toChannel == 1, "the Guild tab's Send goes on the channel too")
sent = {}
Chat:Send("oi alianca")
check(#sent == 1 and sent[1].msg == "a" .. Link.Code("Guilda A") .. " Guilda A# oi alianca", "the room goes framed as A, with our name")
local log = Chat:Log()
check(log[#log].m == "oi alianca" and log[#log].g == "Guilda A", "and shows in our feed at once")

-- ── 5. In: drawn as /g ─────────────────────────────────────────────────
local recv
for _, f in ipairs(frames) do if f.events.CHAT_MSG_CHANNEL and f.fn then recv = f end end
local function hear(msg, author, chan, guid)
  recv.fn(recv, "CHAT_MSG_CHANNEL", msg, author, "Common", "5. " .. CH, "", "", 0, 5, chan or CH, 0, 77, guid)
end
local function reset() replayed[1], replayed[2] = {}, {} end
reset()
hear("G" .. Link.Code("Guilda B") .. " bora", "Bob-Realm", nil, "Player-1-B")
check(#replayed[1] == 1 and #replayed[2] == 0, "drawn in the frame that shows /g only")
local ev = replayed[1][1]
check(ev.event == "CHAT_MSG_GUILD", "as a line of /g")
-- #618: the chat it came from in front (the alliance's tag), then the guild.
check(ev.args[1]:find("Guilda B]", 1, true) and ev.args[1]:find("bora", 1, true), "tagged with the guild")
check(ev.args[2] == "Bob-Realm" and ev.args[12] == "Player-1-B" and ev.args[11] == 77, "the sender, line and GUID of the channel line")
GuildOS.ClassColors = GuildOS.ClassColors or { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
-- Where the game's handler will not take the replay, the plain line goes in the guild chat's colour, never white.
do
  local keep, got = ChatFrame_MessageEventHandler, nil
  ChatFrame_MessageEventHandler = function() error("refused") end
  ChatTypeInfo = { GUILD = { r = 0.1, g = 0.9, b = 0.2 } }
  ChatFrame1.AddMessage = function(_, text, r, g, b) got = { text = text, r = r, g = g, b = b } end
  hear("G" .. Link.Code("Guilda B") .. " cor", "Bob-Realm", nil, "Player-1-B")
  check(got and got.text:find("cor", 1, true) and got.r == 0.1 and got.g == 0.9 and got.b == 0.2,
    "a line the handler refused prints in the guild chat's colour")
  check(got.text:find("|cff" .. GuildOS:GetClassColorHex("MAGE") .. "Bob|r", 1, true), "and names the speaker in their class colour")
  ChatTypeInfo = nil
  got = nil
  hear("G" .. Link.Code("Guilda B") .. " cor2", "Bob-Realm", nil, "Player-1-B")
  check(got and got.r and got.g == 1.0, "and in the game's guild green without chat settings")
  -- #708: a line a guildmate carried has no GUID, and the game does not know every GUID: the class still colours the
  -- name, with the guild's tag shown or hidden.
  local mage = "|cff" .. GuildOS:GetClassColorHex("MAGE")
  local A = GuildOS.Alliance
  local keepRow = A._DirectoryRow
  A._DirectoryRow = function(_, who)
    if who == "Zeca" then return { name = "Zeca", class = "MAGE" }, "Guilda B" end
    if who == "Outro" then return { name = "Outro", class = "MAGE" }, "Guilda C" end
  end
  for _, style in ipairs({ "full", "off" }) do
    Chat:Prefs().guildTag = style
    got = nil
    hear("G" .. Link.Code("Guilda B") .. " semguid " .. style, "Bob-Realm")
    check(got and got.text:find(mage .. "Bob|r", 1, true), style .. ": no GUID, the class an earlier line said")
    got = nil
    hear("G" .. Link.Code("Guilda B") .. " diretorio " .. style, "Zeca-Realm", nil, "Player-1-Unknown")
    check(got and got.text:find(mage .. "Zeca|r", 1, true), style .. ": a GUID the game does not know, the directory's class")
  end
  Chat:Prefs().guildTag = "full"
  check(Link.ClassOf("Outro", "Guilda B") == nil, "a namesake of another guild gives no class")
  check(Link.ClassOf("Ninguem", "Guilda B") == nil, "nobody known: no class, no error")
  -- The game's chat, which colours by GUID alone: the line is ours when only we know the class, with the chat's clock.
  ChatFrame_MessageEventHandler = keep
  ChatTypeInfo = { GUILD = { r = 0.1, g = 0.9, b = 0.2, colorNameByClass = true } }
  CHAT_TIMESTAMP_FORMAT, BetterDate = "%H:%M ", function() return "20:15 " end
  reset(); got = nil
  hear("G" .. Link.Code("Guilda B") .. " nossa", "Zeca-Realm")
  check(#replayed[1] == 0 and got and got.text:find("20:15 ", 1, true) == 1 and got.text:find(mage .. "Zeca|r", 1, true),
    "class known, GUID not: printed in the class colour, with the clock")
  reset(); got = nil
  hear("G" .. Link.Code("Guilda B") .. " do jogo", "Bob-Realm", nil, "Player-1-B")
  check(#replayed[1] == 1 and got == nil, "a GUID the game knows is still the game's to draw")
  ChatTypeInfo.GUILD.colorNameByClass = false
  reset(); got = nil
  hear("G" .. Link.Code("Guilda B") .. " sem cor", "Zeca-Realm")
  check(#replayed[1] == 1 and got == nil, "and so is every line when the player's /g has no class colours")
  ChatTypeInfo, CHAT_TIMESTAMP_FORMAT, BetterDate = nil, nil, nil
  A._DirectoryRow = keepRow
  A:Gone("Zeca")
  reset()
  ChatFrame_MessageEventHandler, ChatFrame1.AddMessage = keep, nil
end
-- A chat addon with its own window (#540): the line is printed where it reads the game's frames, never replayed.
do
  local loaded = {}
  local keepLoaded, keepDefault = _G.IsAddOnLoaded, DEFAULT_CHAT_FRAME
  IsAddOnLoaded = function(name) return loaded[name] == true end
  local into = {}
  local function sink(tag) return function(_, text) into[#into + 1] = { tag = tag, text = text } end end
  DEFAULT_CHAT_FRAME = { AddMessage = sink("default") }
  ChatFrame1.AddMessage, ChatFrame2.AddMessage = sink(1), sink(2)
  loaded.Chattynator = true
  reset(); into = {}
  hear("G" .. Link.Code("Guilda B") .. " chatty", "Bob-Realm", nil, "Player-1-B")
  check(#replayed[1] == 0 and #into == 1 and into[1].tag == "default" and into[1].text:find("chatty", 1, true)
    and into[1].text:find("Guilda B]", 1, true), "Chattynator: one plain line on the default chat frame, no replay")
  Chat:SetChatFrame(2)
  reset(); into = {}
  hear("G" .. Link.Code("Guilda B") .. " chatty2", "Bob-Realm", nil, "Player-1-B")
  check(#into == 1 and into[1].tag == "default", "Chattynator without its API or settings: the default frame, as before")
  Chat:SetChatFrame(0)
  -- Chattynator's windows and tabs (gmtron, v2.14.0: only the first window, whatever was picked): through its API,
  -- to the tabs that show guild chat, as its saved settings say, in the window picked or in every window.
  local added = {}
  Chattynator = { API = { AddMessageToWindowAndTab = function(w, t, msg, r, g, b)
    added[#added + 1] = { w = w, t = t, msg = msg, g = g }
  end } }
  local GENERAL = { name = "GENERAL", invert = true, groups = { TRADESKILLS = false }, addons = {} }
  local GUILD = { name = "GUILD", groups = { GUILD = true, OFFICER = true }, addons = {} }
  local W2GUILD = { name = "Guilda", groups = { GUILD = true, ADDON = true }, addons = {} }
  local LOOT = { name = "Loot", groups = { LOOT = true }, addons = {} }
  CHATTYNATOR_CURRENT_PROFILE = "Main"
  CHATTYNATOR_CONFIG = { Profiles = { DEFAULT = {}, Main = { windows = {
    { tabs = { GENERAL, GUILD } },
    { tabs = { LOOT, W2GUILD } },
    { tabs = { LOOT } },
  } } } }
  reset(); into = {}; added = {}
  hear("G" .. Link.Code("Guilda B") .. " abas", "Bob-Realm", nil, "Player-1-B")
  check(#into == 0 and #added == 2 and added[1].w == 1 and added[1].t == 1 and added[2].w == 2 and added[2].t == 2
    and added[1].msg:find("abas", 1, true) and added[1].msg:find("Guilda B]", 1, true),
    "Chattynator, automatic: every tab that shows guild chat and takes addon lines, in every window; nothing on the default frame")
  check(Link.ChattyWarning() == "GUILD", "its own Guild tab, which takes no addon lines, is named for the setting")
  Chat:SetChatFrame(2)
  reset(); added = {}
  hear("G" .. Link.Code("Guilda B") .. " janela2", "Bob-Realm", nil, "Player-1-B")
  check(#added == 1 and added[1].w == 2 and added[1].t == 2, "Chattynator, a window picked: its tab of guild chat only")
  check(Link.ChatOutputText():find("Chattynator window 2 tab 2", 1, true), "/gos ally gframe says where")
  Chat:SetChatFrame(1)
  reset(); added = {}
  hear("G" .. Link.Code("Guilda B") .. " janela1", "Bob-Realm", nil, "Player-1-B")
  check(#added == 1 and added[1].w == 1 and added[1].t == 1, "window 1: GENERAL shows guild chat and takes the line")
  GUILD.addons.GuildOS = true
  reset(); added = {}
  hear("G" .. Link.Code("Guilda B") .. " marcado", "Bob-Realm", nil, "Player-1-B")
  check(#added == 2 and added[2].t == 2 and Link.ChattyWarning() == nil,
    "with GuildOS ticked in its Guild tab's filter, that tab takes it too, and nothing is warned of")
  GUILD.addons.GuildOS = nil
  GENERAL.groups.GUILD = false
  reset(); added = {}
  hear("G" .. Link.Code("Guilda B") .. " recusa", "Bob-Realm", nil, "Player-1-B")
  check(#added == 1 and added[1].w == 1 and added[1].t == 1 and Link.ChatOutputText():find("hides addon lines", 1, true),
    "a window whose only guild tab refuses addon lines: the first tab there that takes them, and the status says why")
  GENERAL.groups.GUILD = nil
  local keepNum = NUM_CHAT_WINDOWS
  NUM_CHAT_WINDOWS = 10
  Chat:SetChatFrame(3)
  reset(); added = {}; into = {}
  hear("G" .. Link.Code("Guilda B") .. " semaba", "Bob-Realm", nil, "Player-1-B")
  check(#added == 0 and #into == 1 and into[1].tag == "default",
    "a picked window with no tab that takes addon lines: the default frame, as before")
  Chat:SetChatFrame(9)
  reset(); added = {}
  hear("G" .. Link.Code("Guilda B") .. " semjanela", "Bob-Realm", nil, "Player-1-B")
  check(#added == 2, "a picked window Chattynator does not have: every window, as automatic")
  NUM_CHAT_WINDOWS = keepNum
  Chattynator.API.AddMessageToWindowAndTab = function() error("broken") end
  reset(); into = {}
  hear("G" .. Link.Code("Guilda B") .. " quebrou", "Bob-Realm", nil, "Player-1-B")
  check(#into == 1 and into[1].tag == "default", "its API failing: the default frame")
  Chattynator, CHATTYNATOR_CONFIG, CHATTYNATOR_CURRENT_PROFILE = nil, nil, nil
  Chat:SetChatFrame(0)
  loaded.Chattynator, loaded.EllesmereUIChat = nil, true
  reset(); into = {}
  hear("G" .. Link.Code("Guilda B") .. " elle", "Bob-Realm", nil, "Player-1-B")
  check(#replayed[1] == 0 and #into == 1 and into[1].tag == 1 and into[1].text:find("elle", 1, true),
    "Ellesmere Chat: a plain line in each frame that shows /g, no replay")
  FCF_IsChatWindowIndexActive = function() return false end
  ChatFrame1.shows, ChatFrame2.shows = false, true
  reset(); into = {}
  hear("G" .. Link.Code("Guilda B") .. " fechado", "Bob-Realm", nil, "Player-1-B")
  check(#into == 1 and into[1].tag == "default", "Ellesmere Chat: a closed window is skipped, the default frame takes it")
  ChatFrame1.shows, ChatFrame2.shows, FCF_IsChatWindowIndexActive = true, false, nil
  check(Link.ChatOutputText():find("Ellesmere Chat", 1, true), "/gos ally status names the chat addon")
  loaded.EllesmereUIChat = nil
  -- The game's chat with a window picked: replayed there only, even one that does not list /g.
  Chat:SetChatFrame(2)
  reset(); into = {}
  hear("G" .. Link.Code("Guilda B") .. " janela", "Bob-Realm", nil, "Player-1-B")
  check(#replayed[1] == 0 and #replayed[2] == 1 and replayed[2][1].event == "CHAT_MSG_GUILD" and #into == 0,
    "a picked chat window: the line is drawn there only, as /g")
  check(Chat:ChatFrameLabel() == "Allied /g window: chat 2", "the choice reads as its window")
  check(Chat:SetChatFrame(99) == 0 and Chat:SetChatFrame("x") == 0 and Chat:SetChatFrame(1.5) == 0
    and Chat:SetChatFrame(1) == 1,
    "a window out of range or not a number is automatic")
  Chat:SetChatFrame(NUM_CHAT_WINDOWS)
  check(Chat:NextChatFrame() == 0 and Chat:NextChatFrame() == 1, "the button cycles: the last window, then automatic, then 1")
  Chat:SetChatFrame(0)
  reset()
  hear("G" .. Link.Code("Guilda B") .. " auto", "Bob-Realm", nil, "Player-1-B")
  check(#replayed[1] == 1 and #replayed[2] == 0, "automatic again: every frame that shows /g, as before")
  IsAddOnLoaded, DEFAULT_CHAT_FRAME = keepLoaded, keepDefault
  ChatFrame1.AddMessage, ChatFrame2.AddMessage = nil, nil
end
local entries = GC:Entries(nil)
check(entries[#entries].g == "Guilda B" and entries[#entries].c == "MAGE", "the Guild tab has it, with its guild and class")

reset()
hear("G" .. Link.Code("Guilda A") .. " falso", "Eve-Realm")
check(#replayed[1] == 0, "our own guild's code is not believed")
hear("Gzzz desconhecida", "Eve-Realm")
check(#replayed[1] == 0, "an unknown code is dropped")
hear("G" .. Link.Code("Guilda B") .. " eco", "Ana-Realm")
check(#replayed[1] == 0, "our own echo is dropped")
hear("G" .. Link.Code("Guilda B") .. " outro canal", "Bob-Realm", "General")
check(#replayed[1] == 0, "another channel is not ours")
hear("oi humano", "Bob-Realm")
check(#replayed[1] == 0, "a raw line is not ours")
hear("G" .. Link.Code("Guilda B") .. " pelo codigo", "Cid-Realm")
check(#replayed[1] == 1 and replayed[1][1].args[1]:find("Guilda B]", 1, true),
  "the guild comes from the line's code, never from a roster (issue #431)")
reset()
ignored["Bob-Realm"] = true
hear("G" .. Link.Code("Guilda B") .. " ignorado", "Bob-Realm")
check(#replayed[1] == 0, "an ignored speaker is not shown")
ignored["Bob-Realm"] = nil
-- The game answers no for the spelling chat gives, the list holds the name alone (#705): read from the list.
local ignoreList = { "Zeca", "bob" }
C_FriendList.GetNumIgnores = function() return #ignoreList end
C_FriendList.GetIgnoreName = function(i) return ignoreList[i] end
reset()
hear("G" .. Link.Code("Guilda B") .. " ignorado pela lista", "Bob-Realm")
check(#replayed[1] == 0, "an ignored speaker is not shown when only the list's spelling names them (#705)")
check(GuildOS.Compat.IsIgnored("Bob-OutroReino") == false, "the same name of another realm is somebody else")
check(GuildOS.Compat.IsIgnored("Cid-Realm") == false, "a name off the list is not ignored")
ignoreList = {}
check(Chat:Prefs().guildBridge == true, "the shared /g is on by default")
printed = {}
A:HandleCommand("gchat off")
check(Chat:Prefs().guildBridge == false and printed[1]:find("Allied /g: hidden", 1, true), "/gos ally gchat off turns it off")
hear("G" .. Link.Code("Guilda B") .. " desligado", "Bob-Realm")
check(#replayed[1] == 0, "the switch off shows nothing")
A:HandleCommand("gchat on")
check(Chat:Prefs().guildBridge == true, "and on again")
local before = #Chat:Log()
hear("A" .. Link.Code("Guilda C") .. " oi sala", "Cy-Realm")
check(#replayed[1] == 0 and #Chat:Log() == before + 1, "a room line goes to the alliance feed, not /g")
check(Chat:Log()[#Chat:Log()].g == "Guilda C" and Chat:Log()[#Chat:Log()].n == "Cy", "with its guild and speaker")
before = #Chat:Log()
hear("A" .. Link.Code("Guilda A") .. " oi do colega", "Gui-Realm")
check(#replayed[1] == 0 and #Chat:Log() == before + 1 and Chat:Log()[#Chat:Log()].g == "Guilda A",
  "a guildmate's room line reaches our feed (issue #431)")

-- A line that does not fit with its frame goes in parts, nothing lost (issue #431).
local long = string.rep("palavra ", 40) .. "fim"
local parts = Link.Split("G", "abc", long)
check(#parts == 2, "a long line goes in two parts")
local joined = {}
for _, p in ipairs(parts) do
  check(#p <= Link.MAX_LINE, "each part fits a line of chat")
  local k, c, t = Link.Decode(p)
  check(k == "G" and c == "abc", "each part is framed")
  joined[#joined + 1] = t
end
check(table.concat(joined, " ") == long, "the parts carry the whole line, cut on a space")
check(#Link.Split("G", "abc", "curta") == 1, "a short line is one part")
check(#Link.Split("G", "abc", "   ") == 0, "a blank line is nothing")
-- One key press carries the line's parts, never more than MAX_PARTS; one where the probe heard a second channel
-- line from a key press refused; one for THROTTLE_HOLD seconds after the server said "throttled".
do
  local huge = string.rep("palavra ", 200)
  check(#Link.Split("G", "abc", huge) == Link.MAX_PARTS, "a huge line is cut at MAX_PARTS parts")
  sent = {}
  Link:Say("G", long)
  check(#sent == 2, "a long /g goes in its two parts in the key press")
  sent = {}
  Link:Say("G", huge)
  check(#sent == Link.MAX_PARTS, "never more than MAX_PARTS")
  local keepDB = GuildOSDB
  GuildOSDB = { probeInvite = { build = GuildOS.Client.build, results = { channelTwice = { click = false } } } }
  sent = {}
  local unsent = Link.stats.unsent or 0
  Link:Say("G", long)
  check(#sent == 1 and Link.stats.unsent == unsent + 1, "one part where a key press carries one channel line, the rest counted unsent")
  GuildOSDB = keepDB
  local notice = filters.CHAT_MSG_CHANNEL_NOTICE and recv
  check(notice ~= nil, "the notices are listened to")
  recv.fn(recv, "CHAT_MSG_CHANNEL_NOTICE", "THROTTLED", "", "", "5. " .. CH, "", "", 0, 5, CH)
  check(Link:Throttled(), "the server's throttled notice is heard")
  sent = {}
  Link:Say("G", long)
  check(#sent == 1, "and the next line goes in one part, no more splits")
  NOW = NOW + Link.THROTTLE_HOLD + 1
  sent = {}
  Link:Say("G", long)
  check(#sent == 2 and not Link:Throttled(), "a few seconds later the parts go again")
  ERR_CHAT_THROTTLED = "The number of messages that can be sent to this channel is limited."
  recv.fn(recv, "CHAT_MSG_SYSTEM", ERR_CHAT_THROTTLED)
  check(Link:Throttled(), "the chat's throttle error holds the splits too")
  NOW = NOW + Link.THROTTLE_HOLD + 1
  ERR_CHAT_THROTTLED = nil
end

-- #466: WoW: Forever answers addon messages on the channel with notices of kinds we do not know, with no base name
-- (arg9 empty): hidden all the same, by the "5. Name" of arg4, and the channel's timer sends wait.
do
  local Compat = GuildOS.Compat
  local function hiddenBy(event, ...)
    for _, fn in ipairs(filters[event] or {}) do if fn(nil, event, ...) then return true end end
    return false
  end
  check(hiddenBy("CHAT_MSG_CHANNEL_NOTICE", "NOT_PERMITTED", "", "", "5. " .. CH, "", "", 0, 5, ""),
    "a notice of an unknown kind with an empty base name is hidden (arg4)")
  check(hiddenBy("CHAT_MSG_CHANNEL_NOTICE", "NOT_PERMITTED", "", "", "5. " .. CH, "", "", 0, 5, nil),
    "and with none at all")
  check(not hiddenBy("CHAT_MSG_CHANNEL_NOTICE", "NOT_PERMITTED", "", "", "2. Trade - City", "", "", 0, 2, ""),
    "another channel's notice still prints")
  check(not hiddenBy("CHAT_MSG_CHANNEL", "oi", "Bob", "", "1. General - City", "", "", 0, 1, "General"),
    "and General's lines")
  local NOW0, throttledAt = NOW, Link._throttledAt
  Compat._channelHolds = {}
  NOW = NOW + 1000
  recv.fn(recv, "CHAT_MSG_CHANNEL_NOTICE", "NOT_PERMITTED", "", "", "5. " .. CH, "", "", 0, 5, "")
  local held, left = Compat.ChannelHeld(CH)
  check(held and left == 60, "the refusal holds the channel's timer sends a minute")
  check(Link:JoinError() and Link:JoinError().reason == "NOT_PERMITTED", "and is kept as before")
  NOW = NOW + 61
  recv.fn(recv, "CHAT_MSG_CHANNEL_NOTICE", "NOT_PERMITTED", "", "", "5. " .. CH, "", "", 0, 5, "")
  held, left = Compat.ChannelHeld(CH)
  check(held and left == 120, "refused again: two minutes")
  NOW = NOW + 121
  check(not Compat.ChannelHeld(CH), "past the hold the channel is free")
  recv.fn(recv, "CHAT_MSG_CHANNEL_NOTICE", "YOU_JOINED", "", "", "5. " .. CH, "", "", 0, 5, CH)
  check(not Compat.ChannelHeld(CH) and not Link:JoinError(), "a join notice puts no hold on, and clears the refusal")
  recv.fn(recv, "CHAT_MSG_CHANNEL_NOTICE", "SUSPENDED", "", "", "5. " .. CH, "", "", 0, 5, "")
  recv.fn(recv, "CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", "5. " .. CH, "", "", 0, 5, CH)
  check(not Compat.ChannelHeld(CH), "nor a change or a suspension")
  recv.fn(recv, "CHAT_MSG_CHANNEL_NOTICE", "NOT_PERMITTED", "", "", "5. Other", "", "", 0, 6, "")
  check(not Compat.ChannelHeld(CH) and not Compat.ChannelHeld("Other"), "another channel's refusal holds nothing of ours")
  -- The "too fast" system line: hidden only right after our own timer send, never after the player's own line.
  ERR_CHAT_THROTTLED = "The number of messages that can be sent to this channel is limited."
  NOW = NOW + 100
  Compat._channelHolds = {}
  check(not hiddenBy("CHAT_MSG_SYSTEM", ERR_CHAT_THROTTLED), "no send of ours: the line prints")
  Compat.NoteChannelSend(CH)
  NOW = NOW + 1
  check(hiddenBy("CHAT_MSG_SYSTEM", ERR_CHAT_THROTTLED), "a second after our timer send: hidden")
  check(not hiddenBy("CHAT_MSG_SYSTEM", "You are in a group."), "never another system line")
  recv.fn(recv, "CHAT_MSG_SYSTEM", ERR_CHAT_THROTTLED)
  check(Compat.ChannelHeld(CH), "and that channel's timer sends wait")
  NOW = NOW + 3
  check(not hiddenBy("CHAT_MSG_SYSTEM", ERR_CHAT_THROTTLED), "past OWN_SEND_WINDOW it prints again")
  Compat.NoteChannelSend(CH)
  box.attrs.chatType, box.text = "SAY", "oi"
  box:ParseText(1)
  NOW = NOW + 1
  check(not hiddenBy("CHAT_MSG_SYSTEM", ERR_CHAT_THROTTLED), "the player typed a line meanwhile: it prints, theirs")
  NOW = NOW + 10
  Compat.NoteChannelSend(CH)
  SendChatMessage("/dance", "SAY")   -- a macro's line, or another addon's: SendChatMessage, no chat box
  NOW = NOW + 1
  check(not hiddenBy("CHAT_MSG_SYSTEM", ERR_CHAT_THROTTLED), "a macro's or an addon's line meanwhile: it prints too")
  NOW = NOW + 10
  Compat.NoteChannelSend(CH)
  NOW = NOW + 1
  check(hiddenBy("CHAT_MSG_SYSTEM", ERR_CHAT_THROTTLED), "and with nothing sent meanwhile, ours is hidden again")
  -- /gos ally status names the hold.
  local said = false
  Compat.HoldChannel(CH)
  for _, line in ipairs(Link:StatusReport()) do if line:find("map messages held", 1, true) then said = true end end
  check(said, "/gos ally status says the channel's map messages are held")
  ERR_CHAT_THROTTLED = nil
  -- Back to the hour the checks below were written for.
  Compat._channelHolds, Compat._ownSend, Compat._typedAt = {}, nil, nil
  NOW, Link._throttledAt = NOW0, throttledAt
end

-- A frame without a handler to replay through gets the line as /g reads.
local plain = Link.FormatPlain("Guilda B", "Bob-Realm", "oi")
check(plain:find("|Hchannel:GUILD|h[Guild]|h", 1, true) and plain:find("|Hplayer:Bob-Realm|h", 1, true), "the plain line reads as /g")
local colored = Link.FormatPlain("Guilda B", "Bob-Realm", "oi", "MAGE")
check(colored:find("|Hplayer:Bob-Realm|h[|cff" .. GuildOS:GetClassColorHex("MAGE") .. "Bob|r]|h", 1, true),
  "with the speaker's class, the name is in its class colour")
check(not Link.FormatPlain("Guilda B", "Bob-Realm", "oi", "NOPE"):find("|cff" .. GuildOS:GetClassColorHex("MAGE"), 1, true),
  "an unknown class leaves the name in the line's colour")

-- The guild's name in front of an allied line, as the player chose it (#589): full, a short code or none.
do
  local AC = GuildOS.AllianceChat
  local prefs = AC:Prefs()
  local was = prefs.guildTag
  check(AC.ShortTag("Filhos da Horda") == "FdH", "short code: the initials of the words (" .. AC.ShortTag("Filhos da Horda") .. ")")
  check(AC.ShortTag("Netos") == "Neto", "short code of a one-word name: its first four letters")
  check(AC.ShortTag("Братство Стали") == "БС", "short code keeps whole UTF-8 letters (Cyrillic)")
  check(AC.ShortTag("公会名字很长") == "公会名字", "short code keeps whole UTF-8 letters (CJK)")
  check(AC.ShortTag("") == "" and AC.ShortTag(nil) == "", "no name, no code")
  check(AC.ShortTag("A B C D E F G") == "ABCDE", "at most five letters")
  check(was == "full", "the default is the guild's full name, as before")
  check(Link.FormatPlain("Guilda B", "Bob-Realm", "oi"):find("Guilda B]", 1, true), "full: the whole name")
  prefs.guildTag = "short"
  local short = Link.FormatPlain("Guilda B", "Bob-Realm", "oi")
  check(short:find("[GB]", 1, true) and not short:find("Guilda B]", 1, true), "short: the code instead of the name")
  check(Link.TagText("Guilda B"):find("|cff" .. GuildOS.Alliance.GuildColorHex("Guilda B"), 1, true), "short: still in the guild's colour")
  prefs.guildTag = "off"
  local off = Link.FormatPlain("Guilda B", "Bob-Realm", "oi")
  check(not off:find("Guilda B]", 1, true) and not off:find("[GB]", 1, true) and off:find("|Hplayer:Bob-Realm|h", 1, true),
    "off: no guild tag, the line still reads as /g")
  check(Link.TagText("Guilda B") == "", "off: the replayed line gets no tag either")
  check(Link.TagText("Guilda B", "family"):find("[" .. GuildOS.L["Family"] .. "]", 1, true),
    "off: a family line still says where it came from (#666)")
  prefs.guildTag = "short"
  local fam = Link.TagText("Guilda B", "family")
  check(fam:find("[GB]", 1, true) and not fam:find(GuildOS.L["Family"], 1, true),
    "short: a family line carries only the guild, no word in front (#666)")
  -- The guild's own short name, chosen on guildos.me (#685, guildos-web#1633): it wins over the initials.
  local A = GuildOS.Alliance
  check(A.ReadShort("MMW") == "MMW" and A.ReadShort("Ñandú") == "Ñandú" and A.ReadShort("공대길드") == "공대길드",
    "a short name of 2 to 6 whole characters is read")
  for _, bad in ipairs({ "A", "Seven77", "A|B", "A#B", "[AB]", " AB", "AB ", "A\nB", 12 }) do
    check(A.ReadShort(bad) == nil, "refused: " .. tostring(bad))
  end
  local got = Link.ReadSiteGuilds({ { name = "Guilda B", short = "GdB" }, { name = "Guilda C", short = "C|C" }, { name = "Guilda D" } })
  check(got[1].short == "GdB" and got[2].name == "Guilda C" and got[2].short == nil and got[3].short == nil,
    "the site's guilds carry their short name; one out of shape is passed over, never the guild")
  local heldSite = GuildOS.db.allianceLinkSite
  GuildOS.db.allianceLinkSite = { guilds = got }
  check(A.SiteShort("Guilda B") == "GdB" and A.SiteShort("Guilda D") == nil, "the short name is looked up by guild")
  check(Link.TagText("Guilda B"):find("[GdB]", 1, true), "short: the guild's own name instead of its initials")
  check(Link.TagText("Guilda D"):find("[GD]", 1, true), "a guild that chose none keeps its initials")
  prefs.guildTag = "full"
  check(Link.TagText("Guilda B"):find("Guilda B]", 1, true), "full: the whole name still")
  GuildOS.db.allianceLinkSite = heldSite
  check(AC:NextGuildTag() == "short" and AC:NextGuildTag() == "off" and AC:NextGuildTag() == "full", "the button cycles full, short, off")
  check(AC:GuildTagLabel() ~= "" , "the button names the choice")
  prefs.guildTag = was
end

-- ── 6. Who is on now, and the site's hooks ─────────────────────────────
local online = A:OnlineNow()
local who = {}
for _, p in ipairs(online) do who[#who + 1] = p.name .. "@" .. p.guild end
check(table.concat(who, ",") == "Bob@Guilda B,Cid@Guilda B,Cy@Guilda C",
  "who is on now: the allied speakers heard on the channel, never ours (" .. table.concat(who, ",") .. ")")
local gl = A:Guilds()
check(gl[1].name == "Guilda A" and gl[1].mine and gl[2].name == "Guilda B" and gl[2].online == 2 and gl[3].online == 1,
  "the guilds, ours first, with how many are seen on")
NOW = NOW + A.ONLINE_FOR + 1
check(#A:OnlineNow() == 0, "a speaker silent for a while is no longer counted")
check(A:GuildOfMember("Bob-Realm") == "Guilda B" and A:GuildOfMember("Gui") == nil, "a speaker heard is known by guild, not ours")
local wf = filters.CHAT_MSG_WHISPER and filters.CHAT_MSG_WHISPER[1]
check(wf == nil, "the room's module is not started here: its whisper filter is tested below")
Chat:Initialize()
wf = filters.CHAT_MSG_WHISPER[1]
local _, tagged = wf(nil, "CHAT_MSG_WHISPER", "oi", "Bob-Realm")
check(tagged and tagged:find("Guilda B]", 1, true), "an allied speaker's whisper carries their guild")
check(not wf(nil, "CHAT_MSG_WHISPER", "oi", "Estranho-Realm"), "a stranger's is left alone")
-- The whisper's tag follows "Guild name on allied /g" (#705).
Chat:Prefs().guildTag = "short"
_, tagged = wf(nil, "CHAT_MSG_WHISPER", "oi", "Bob-Realm")
local shortB = Chat.ShortTag("Guilda B")
check(tagged and tagged:find("[" .. shortB .. "]", 1, true) and not tagged:find("Guilda B]", 1, true),
  "with the short code, a whisper carries the short code (#705)")
Chat:Prefs().guildTag = "off"
check(not wf(nil, "CHAT_MSG_WHISPER", "oi", "Bob-Realm"), "with the name hidden, a whisper is left alone (#705)")
Chat:Prefs().guildTag = "full"
-- GOSALLY1 (alianca.md §3.2): empty until the site sends it, and what reads it works once it does.
check(#A:Directory() == 0 and #A:OpenRaids() == 0 and #A:FindCrafters(1234) == 0 and A:MemberInfo("Zeca") == nil,
  "the directory and the open raids answer nothing yet")
local realDir = A.Directory
A.Directory = function() return { { guild = "Guilda C", members = {
  { name = "Zeca", class = "MAGE", level = 70, role = "DPS", recipes = { [1234] = true }, prof = "Tailoring" } } } } end
local info = A:MemberInfo("Zeca-Realm")
check(info and info.guild == "Guilda C" and info.class == "MAGE" and A:GuildOfMember("Zeca") == "Guilda C",
  "a directory row names the guild and the class")
check(#A:FindCrafters(1234) == 0, "a pasted code receives no crafters (site spec 123: the defaults)")
local realShare = Link.Share
Link.Share = function() return Link.ReadShare({ chat = { send = true, recv = true }, crafters = { recv = true } }) end
local crafters = A:FindCrafters(1234)
check(#crafters == 1 and crafters[1].name == "Zeca" and crafters[1].guild == "Guilda C" and not crafters[1].online,
  "and who crafts an item, once this guild receives crafters")
Link.Share = realShare
-- A channel line whose guild the key's list doesn't know is named from the directory, not "Allied guild" (#449).
check(Link:GuildOfLine(Link.Code("Guilda C"), "Zeca-Realm", "G") == "Guilda C",
  "a line from a guild only the site's directory knows carries that guild's name")
A.Directory = realDir

-- ── 6b. What the alliance shares (site spec 123): the reader, and the chat and the room gated both ways ──
check(Link.ReadShare(nil) == nil, "share absent: nil (the defaults)")
check(Link.ReadShare("all") == nil and Link.ReadShare(7) == nil and Link.ReadShare(true) == nil,
  "share not a table: malformed, read as absent")
check(Link.ReadShare({ chat = "yes" }) == nil and Link.ReadShare({ map = true }) == nil,
  "a known item that is not a table: malformed, read as absent")
local rs = Link.ReadShare({ chat = { send = true, recv = 1 }, room = { send = "true", recv = true },
  map = { send = true, recv = false, extra = true }, nonsense = { send = true }, [1] = "x" })
check(rs and rs.chat.send == true and rs.chat.recv == false and rs.room.send == false and rs.room.recv == true,
  "non-boolean values are false, only the boolean true counts")
check(rs.map.send == true and rs.map.recv == false and rs.nonsense == nil, "unknown keys ignored")
check(rs.raids.send == false and rs.raids.recv == false and rs.directory and rs.crafters and rs.bans and rs.candidates,
  "a partial share: the items it leaves out are off")
check(Link.ShareKey(rs) == "1001000000000010", "the share's key: send and recv per item, in order")
check(Link.ShareKey(Link.SHARE_DEFAULT) == "1111000000000000", "the defaults: chat and room both ways, nothing else")
-- ReadSiteCode keeps its checks, and carries the share beside them.
local SITE = "GOS=PACTO:AbCdE12345"
local withShare = Link.ReadSiteCode({ code = SITE, name = "Pacto do Sul", version = 3,
  share = { chat = { send = false, recv = true }, map = { send = true, recv = true } } })
check(withShare and withShare.line == SITE and withShare.share and withShare.share.chat.send == false
  and withShare.share.map.recv == true, "the site's code carries its share")
check(Link.ReadSiteCode({ code = SITE, name = "Pacto do Sul", version = 3, share = "broken" }).share == nil,
  "a broken share leaves the code standing, with the defaults")
check(Link.ReadSiteCode({ code = "GOS=bad", name = "Pacto do Sul", version = 3, share = {} }) == nil
  and Link.ReadSiteCode({ code = SITE, name = "P", version = 3, share = {} }) == nil
  and Link.ReadSiteCode({ code = SITE, name = "Pacto do Sul", version = 0, share = {} }) == nil,
  "a share never makes a bad code good")
-- The pasted code in force here: the defaults.
check(not Link:FromSite() and Link:Share() == Link.SHARE_DEFAULT, "a pasted code: the defaults")
check(Link:Shares("chat", "send") and Link:Shares("chat", "recv") and Link:Shares("room", "send")
  and Link:Shares("room", "recv") and not Link:Shares("map", "send") and not Link:Shares("directory", "recv"),
  "chat and room both ways, the map and the directory not")
do
  local cur
  Link.Share = function() return cur end
  local function set(t) cur = Link.ReadShare(t) end
  -- chat.send off: this guild's /g stays home; the room still goes.
  set({ chat = { send = false, recv = true }, room = { send = true, recv = true } })
  sent = {}
  box.attrs.chatType, box.text = "GUILD", "fica em casa"
  box:ParseText(1)
  check(#sent == 0, "chat.send off: the /g is not said on the channel")
  check(Chat:Send("sala ainda") and #sent == 1 and sent[1].msg:sub(1, 1) == "a", "but the room, sent, still goes")
  -- chat.recv on: allies' /g still shown.
  reset()
  hear("G" .. Link.Code("Guilda B") .. " chega", "Bob-Realm")
  check(#replayed[1] == 1, "chat.recv on: an ally's /g is shown")
  -- chat.recv off, send on: ours goes, theirs is not shown.
  set({ chat = { send = true, recv = false }, room = { send = true, recv = true } })
  sent = {}
  box:ParseText(1)
  check(#sent == 1 and sent[1].chatType == "CHANNEL", "chat.send on: the /g goes")
  reset()
  GuildOS.Alliance._heard = {}
  hear("G" .. Link.Code("Guilda B") .. " nao chega", "Bob-Realm")
  check(#replayed[1] == 0, "chat.recv off: an ally's /g is not shown")
  check(next(GuildOS.Alliance._heard) == nil, "and its speaker is not \"on now\" from a line this guild does not receive")
  -- room.send off: the room's Send fails, nothing goes, nothing in our feed.
  set({ chat = { send = true, recv = true }, room = { send = false, recv = true } })
  sent = {}
  local n0 = #Chat:Log()
  check(not Chat:Send("nao vai") and #sent == 0 and #Chat:Log() == n0, "room.send off: nothing is said in the room")
  hear("A" .. Link.Code("Guilda C") .. " ouvido", "Cy-Realm")
  check(#Chat:Log() == n0 + 1, "room.recv on: an ally's room line reaches the feed")
  set({ chat = { send = true, recv = true }, room = { send = true, recv = false } })
  n0 = #Chat:Log()
  GuildOS.Alliance._heard = {}
  hear("A" .. Link.Code("Guilda C") .. " nao ouvido", "Cy-Realm")
  check(#Chat:Log() == n0, "room.recv off: an ally's room line is not shown")
  check(next(GuildOS.Alliance._heard) == nil, "nor makes its speaker \"on now\"")
  hear("G" .. Link.Code("Guilda B") .. " chega sim", "Bob-Realm")
  check(GuildOS.Alliance._heard["bob"] ~= nil, "a /g line this guild receives still does")
  check(Chat:Send("vai") and #Chat:Log() == n0 + 1, "room.send on: ours goes")
  -- The player's own hide stays on top of the switches.
  set({ chat = { send = true, recv = true }, room = { send = true, recv = true } })
  ignored["Bob-Realm"] = true
  reset()
  hear("G" .. Link.Code("Guilda B") .. " ignorado", "Bob-Realm")
  check(#replayed[1] == 0, "an ignored speaker stays hidden whatever the switches")
  ignored["Bob-Realm"] = nil
  Link.Share = realShare
end

-- ── 7. Officers save the code, the guild hands it on ──────────────────
published = {}
officer = false
check(not Link:SetCode(line), "only an officer saves the code")
officer = true
check(not Link:SetCode("lixo"), "a broken code is refused")
check(not Link:SetCode("GOS=NUCLEO:Kx7Pq2Lm9Z:Guilda B;Guilda C"), "a code without this guild is refused")
local revBefore = GuildOS.db.allianceLink.rev
check(Link:SetCode("  " .. line .. "  "), "an officer saves it")
local held = GuildOS.db.allianceLink
check(held.line == line and held.rev > revBefore and held.by == "Ana-Realm", "kept with a newer revision and its author")
check(#published == 1 and published[1].dom == "allylink" and published[1].act == "set" and published[1].data.line == line,
      "and said to the guild at once")
check(A:Get().source == "link", "and is the alliance at once")

local sync = syncHandlers.allylink
check(type(sync) == "function", "the module listens to the guild's sync")
local function env(act, data) return { act = act, data = data } end
local line2 = Link.Build("NUCLEO", "Kx7Pq2Lm9Z", { "Guilda A", "Guilda B", "Guilda C", "Guilda D" })
sync(env("set", { line = line2, rev = held.rev - 5, by = "Ofi-Realm" }), "Ofi-Realm")
check(GuildOS.db.allianceLink.line == line, "an older revision does not replace the code")
sync(env("set", { line = line2, rev = held.rev + 10, by = "Ofi-Realm" }), "Ofi-Realm")
check(GuildOS.db.allianceLink.line == line2 and A:Get().guilds["Guilda D"], "a newer one from an officer does, and is the alliance")
local r = GuildOS.db.allianceLink.rev
sync(env("have", { line = line, rev = r + 1, by = "Leo-Realm" }), "Leo-Realm")
check(GuildOS.db.allianceLink.line == line2, "a relayed copy naming somebody who is not an officer is refused")
sync(env("have", { line = line, rev = r + 1, by = "Ofi-Realm" }), "Leo-Realm")
check(GuildOS.db.allianceLink.line == line and GuildOS.db.allianceLink.rev == r + 1, "a relayed officer's copy is taken from anybody")
sync(env("have", { line = "GOS=NUCLEO:Kx7Pq2Lm9Z:Guilda B;Guilda C", rev = r + 2, by = "Ofi-Realm" }), "Leo-Realm")
check(GuildOS.db.allianceLink.line == line, "a copy that does not name this guild is refused")

-- Somebody asks: one holder answers after a moment, unless another answered first.
published, defer, deferred = {}, true, {}
sync(env("ask", { rev = 0 }), "Novo-Realm")
check(#published == 0 and #deferred == 1, "the answer waits a moment")
deferred[1]()
check(#published == 1 and published[1].act == "have" and published[1].data.line == line, "then hands over the code")
published, deferred = {}, {}
sync(env("ask", { rev = 0 }), "Novo-Realm")
sync(env("have", { line = line, rev = GuildOS.db.allianceLink.rev, by = "Ofi-Realm" }), "Leo-Realm")
deferred[1]()
check(#published == 0, "and keeps quiet when somebody else answered")
published, deferred = {}, {}
sync(env("ask", { rev = GuildOS.db.allianceLink.rev }), "Leo-Realm")
check(#deferred == 0, "nobody answers who holds nothing newer")
defer = false

-- Turning it off is a revision too: an old copy never brings it back.
check(Link:SetCode(nil), "an officer turns it off")
check(GuildOS.db.allianceLink.line == nil and A:Get() == nil, "the code is gone for the guild")
local off = GuildOS.db.allianceLink.rev
sync(env("have", { line = line, rev = off - 1, by = "Ofi-Realm" }), "Leo-Realm")
check(GuildOS.db.allianceLink.line == nil, "an older copy does not bring it back")

-- At login the client asks the guild for anything newer than it holds.
published = {}
Link._asked = nil
local login
for _, f in ipairs(frames) do if f.events.PLAYER_ENTERING_WORLD and f.events.CHAT_MSG_CHANNEL and f.fn then login = f end end
login.fn(login, "PLAYER_ENTERING_WORLD")
check(#published == 1 and published[1].act == "ask" and published[1].data.rev == off, "at login it asks the guild")

-- ── 8. The guild master's note: nobody has to be online (issue #431) ──
check(Link.NoteLine("GM " .. short) == short, "the code is read out of the note")
check(Link.NoteLine("Main") == nil and Link.NoteLine(line) == nil, "no code, or the listed form, is no note code")
check(Link.WithNoteLine("GM", short) == "GM " .. short, "written after the note's words when they fit")
check(Link.WithNoteLine("Guild Master desde 2019", short) == short, "and alone when they do not")
check(Link.WithNoteLine("GM GOS=VELHA:abcd1234", short) == "GM " .. short, "an old code is replaced")
check(Link.WithNoteLine("GM " .. short, nil) == "GM", "and taken out on removal")

local gmNote, canNote, noteWrites = "GM", true, {}
local rosterRows = 1
GetNumGuildMembers = function() return rosterRows end
function GetGuildRosterInfo(i) if i == 1 then return "Rei-Realm", "Guild Master", 0, 70, "", "", gmNote end end
GuildOS.Compat.CanEditPublicNote = function() return canNote end
GuildOS.Compat.SetGuildPublicNote = function(name, text)
  noteWrites[#noteWrites + 1] = { name = name, text = text }; gmNote = text; return true
end
local roster
for _, f in ipairs(frames) do if f.events.GUILD_ROSTER_UPDATE and f.fn then roster = f end end
check(roster ~= nil, "the module reads the roster when it comes in")

-- Anniversary: the officer's save goes in the guild master's note.
local ok8, inNote = Link:SetCode(short)
check(ok8 and inNote and noteWrites[1].name == "Rei-Realm" and gmNote == "GM " .. short, "the save writes the GM's note")
check(GuildOS.db.allianceLink.note, "and remembers the note holds it")
check(A:Get().open and A:Get().guilds["Guilda A"], "an open code is an alliance with our guild in it")

-- A member with nothing, nobody online: the note alone sets them up.
GuildOS.db.allianceLink = { rev = 0 }
Link._noteSeen = nil
roster.fn(roster, "GUILD_ROSTER_UPDATE")
check(GuildOS.db.allianceLink.line == short and A:Get().source == "link", "a member gets the code from the GM's note at login")
check(not Link:ReadGuildMasterNote(), "the same note read twice changes nothing")
-- The note changes: it wins over ours.
local short2 = Link.Build("NUCLEO", "Zz9Yy8Xx7W")
gmNote = "GM " .. short2
roster.fn(roster, "GUILD_ROSTER_UPDATE")
check(GuildOS.db.allianceLink.line == short2, "a new code in the note replaces ours")
-- Taken out of the same guild master's note: a removal.
gmNote = "GM"
roster.fn(roster, "GUILD_ROSTER_UPDATE")
check(GuildOS.db.allianceLink.line == nil, "a code taken out of the GM's note is a removal")

-- A new guild master with an empty note: not a removal, and an officer's client writes it by itself.
setCode(short, 5)
Link._noteSeen = "Rei-Realm\0GM " .. short
noteWrites = {}
function GetGuildRosterInfo(i) if i == 1 then return "Nova-Realm", "Guild Master", 0, 70, "", "", gmNote end end
gmNote = ""
roster.fn(roster, "GUILD_ROSTER_UPDATE")
check(GuildOS.db.allianceLink.line == short, "a new GM without the code removes nothing")
check(#noteWrites == 1 and noteWrites[1].name == "Nova-Realm" and gmNote == short, "and an officer's client writes it in the new GM's note")
-- A member's client (not an officer) never writes.
officer = false
gmNote, noteWrites, Link._noteSeen = "", {}, nil
roster.fn(roster, "GUILD_ROSTER_UPDATE")
check(#noteWrites == 0, "a member's client never writes a note")
officer = true

-- Where the game forbids writing notes (WoW: Forever, retail): saved, and the guild hands it on by itself.
canNote, gmNote, noteWrites = false, "", {}
published = {}
local ok9, inNote9 = Link:SetCode(short2)
check(ok9 and not inNote9 and #noteWrites == 0 and published[1].act == "set", "no note write: saved, and the sync carries it")
-- Another code in a note this client cannot change: refused with a reason.
gmNote = "GM " .. short
local okNo, why = Link:SetCode(short2)
check(not okNo and type(why) == "string", "another code in a note we cannot change is not overruled")
canNote, gmNote = true, ""

-- A copy from the GM's note relayed by any member: taken when our own copy of the note says the same.
setCode(short, 50)
gmNote = "GM " .. short2
Link._noteSeen = "Nova-Realm\0GM " .. short2   -- as if read already, so only the relay acts
sync(env("have", { line = short2, rev = 60, by = Link.NOTE_BY }), "Membro-Realm")
check(GuildOS.db.allianceLink.line == short2, "a member's relay of the GM's note is taken")
sync(env("have", { line = Link.Build("FAKE", "abcd1234"), rev = 70, by = Link.NOTE_BY }), "Membro-Realm")
check(GuildOS.db.allianceLink.line == short2, "a relay the GM's note does not back is refused")
gmNote = ""

-- ── Guilds are heard on the channel, nobody lists them ─────────────────
setCode(short, GuildOS.db.allianceLink.rev + 1)
Link._noteSeen = "Nova-Realm\0" .. gmNote
check(A:Get().guilds["Guilda B"] == nil, "a guild nobody heard from is not known yet")
-- The line names its own guild (protocol 2).
reset()
hear("g" .. Link.Code("Guilda Bela") .. " Guilda Bela# cheguei", "Bia-Realm")
check(#replayed[1] == 1 and replayed[1][1].args[1]:find("Guilda Bela]", 1, true), "a new guild's line is drawn under its name")
check(A:Get().guilds["Guilda Bela"], "and the guild is known from then on")
reset()
hear("G" .. Link.Code("Guilda Bela") .. " de novo", "Outro-Realm")
check(#replayed[1] == 1 and replayed[1][1].args[1]:find("Guilda Bela]", 1, true), "its code is known from then on")
reset()
hear("Gq9z ninguem sabe", "Xis-Realm")
check(#replayed[1] == 1, "a line of a guild not met yet is shown all the same, never dropped")
-- Who spoke on the channel is on now; nobody else is, and no ChehulNet peer list is read.
_G.ChehulNet = { Peers = function() return { Cid = { ts = 1 } } end }
local seen = {}
for _, p in ipairs(A:OnlineNow()) do seen[p.name] = p.guild end
check(seen.Bia == "Guilda Bela" and seen.Cid == nil, "a speaker of the alliance's guilds is on now, nobody else")
check(A:Get().guilds["Guilda Cid"] == nil, "and nothing outside the channel teaches a guild")
-- Forgotten after a month of silence.
check(A:Get().guilds["Guilda Bela"], "a guild heard is kept")
GuildOS.db.allianceLinkLearned.NUCLEO["Guilda Bela"] = NOW - Link.LEARN_TTL - 1
Link._learnRev = (Link._learnRev or 0) + 1
check(A:Get().guilds["Guilda Bela"] == nil, "a guild silent for a month is forgotten")
_G.ChehulNet = nil
setCode(line, GuildOS.db.allianceLink.rev + 1)
rosterRows = 0
GetNumGuildMembers = function() return 0 end

-- ── 9. The relay works both ways, and waits for the roster ─────────────
published = {}
GuildOS.db.allianceLink.note = true
published, defer, deferred = {}, true, {}
sync(env("ask", { rev = 0 }), "Novo-Realm")
deferred[1]()
check(#published == 1 and published[1].act == "have", "a holder from the GM's note answers too: everybody hands it on")
GuildOS.db.allianceLink.note = nil
defer, deferred, published = false, {}, {}
-- Somebody holding NEWER asks: we ask back, so they answer.
published = {}
Link._askedAt = nil
sync(env("ask", { rev = GuildOS.db.allianceLink.rev + 100 }), "Veio-Realm")
check(#published == 1 and published[1].act == "ask", "an ask from a newer holder makes us ask back")
sync(env("ask", { rev = GuildOS.db.allianceLink.rev + 100 }), "Outro-Realm")
check(#published == 1, "and not once per asker")

-- A relayed officer's copy before the roster loads is kept, then taken.
local rr = GuildOS.db.allianceLink.rev
officers["Novo-Realm"] = nil
sync(env("have", { line = line2, rev = rr + 1, by = "Novo-Realm" }), "Leo-Realm")
check(GuildOS.db.allianceLink.line == line and Link._pending ~= nil, "with no roster yet the copy waits")
officers["Novo-Realm"] = true
GetNumGuildMembers = function() return 5 end
roster.fn(roster, "GUILD_ROSTER_UPDATE")
check(GuildOS.db.allianceLink.line == line2 and Link._pending == nil, "and is taken when the roster comes in")

-- ── 10. Blocking an allied guild (review A) ────────────────────────────
reset()
hear("G" .. Link.Code("Guilda B") .. " antes", "Bob-Realm")
check(#replayed[1] == 1, "a line of Guilda B is drawn before any block")
officer = false
local okB, whyB = A:Block("Guilda B")
check(not okB and whyB == "Only officers can do that.", "only an officer blocks a guild")
officer = true
printed = {}
A:HandleCommand("block Guilda B")
check(A:IsBlocked("Guilda B") and GuildOS.db.allianceLinkBlocked["Guilda B"] == true and printed[1] == "Blocked: Guilda B",
  "/gos ally block: kept in the guild's db, and said")
reset()
hear("G" .. Link.Code("Guilda B") .. " bloqueado", "Bob-Realm")
check(#replayed[1] == 0, "a blocked guild's /g is not drawn")
local logN = #Chat:Log()
hear("A" .. Link.Code("Guilda B") .. " sala bloqueada", "Bob-Realm")
check(#Chat:Log() == logN, "nor its lines in the room")
local onB = false
for _, p in ipairs(A:OnlineNow()) do onB = onB or p.guild == "Guilda B" end
check(not onB, "nor counted as on now")
check(not A:Block(""), "a block names a guild")
A:HandleCommand("unblock Guilda B")
check(not A:IsBlocked("Guilda B"), "/gos ally unblock lifts it")
reset()
hear("G" .. Link.Code("Guilda B") .. " voltei", "Bob-Realm")
check(#replayed[1] == 1, "and its lines are drawn again")
A:HandleCommand("block Guilda C")
check(A:Blocked()[1] == "Guilda C", "the blocked list, for the Officers' Room")

-- ── 11. guildos.me's code (GOSGILD1 `alliance`) wins, and its end is an end ──
local SITE, SITE2 = "GOS=PACTO:AbCdE12345", "GOS=PACTO:ZzYyXx9876"
local P1, P2 = Link.ChannelNameFor("PACTO", "AbCdE12345"), Link.ChannelNameFor("PACTO", "ZzYyXx9876")
local good = Link.ReadSiteCode({ code = SITE, name = "Pacto do Sul", version = 3 })
check(good and good.line == SITE and good.name == "Pacto do Sul" and good.version == 3, "the site's code reads")
local hostile = {
  "GOS=PACTO:AbCdE12345", 42, {},
  { code = SITE .. ":Guilda A;Guilda B", name = "Pacto", version = 1 },   -- the listed form is not the site's
  { code = "GOS=pacto:AbCdE12345", name = "Pacto", version = 1 },          -- lower-case tag
  { code = "GOS=PACTO:AbCdE1234", name = "Pacto", version = 1 },           -- a key of nine
  { code = "GOS=PACTO:AbCdE12345X", name = "Pacto", version = 1 },         -- a key of eleven
  { code = "GOS=ABCDEFGHIJKLM:AbCdE12345", name = "Pacto", version = 1 },  -- a tag of thirteen
  { code = "GOS=PA-CTO:AbCdE12345", name = "Pacto", version = 1 },
  { code = " " .. SITE, name = "Pacto", version = 1 },
  { code = SITE .. "\n", name = "Pacto", version = 1 },
  { code = SITE, name = "P", version = 1 },
  { code = SITE, name = string.rep("x", 49), version = 1 },
  { code = SITE, name = "Pa|cffff0000cto", version = 1 },
  { code = SITE, name = "Pacto\nNovo", version = 1 },
  { code = SITE, name = 7, version = 1 },
  { code = SITE, name = "Pacto", version = 0 },
  { code = SITE, name = "Pacto", version = 1.5 },
  { code = SITE, name = "Pacto", version = "3" },
  { code = SITE, name = "Pacto", version = 0 / 0 },
  { code = string.rep("G", 100000), name = "Pacto", version = 1 },
}
for i, bad in ipairs(hostile) do check(Link.ReadSiteCode(bad) == nil, "a hostile site code is refused (" .. i .. ")") end

local siteBlock
GuildOS.CompanionImport = { GuildBlock = function() return siteBlock end }
local heldBefore = GuildOS.db.allianceLink.line
published, left = {}, {}
-- (`joined` is the split test's above: the channels are read through the client's own GetChannelName.)
local function inChan(name) return GetChannelName(name) > 0 end
local function keyOf(name)
  for i = #channelArgs, 1, -1 do if channelArgs[i][1] == name then return channelArgs[i][2] end end
end
check(Chat:EnsureJoined() and inChan(CH), "the pasted code's channel is the one joined")
siteBlock = { alliance = { code = SITE, name = "Pacto do Sul", version = 3 } }
Chat:EnsureJoined()
local sp = A:Get()
check(sp and sp.site and sp.tag == "PACTO" and A:Name() == "Pacto do Sul" and A:FromSite() and Link:FromSite(),
  "the site's code is the alliance, with the site's name")
check(inChan(P1) and keyOf(P1) == "AbCdE12345" and not inChan(CH) and left[1] == CH,
  "its channel is joined with the site's key, and the pasted code's is left")
check(GuildOS.db.allianceLink.line == heldBefore and Link:Suggest() == heldBefore,
  "the site's code is never written into the guild's copy or offered to copy")
check(#published == 1 and published[1].act == "site" and published[1].data.line == SITE and published[1].data.version == 3
  and published[1].data.name == "Pacto do Sul", "an officer reading it in the block tells the guild, as the site's (follow-up 2)")
check(Link:SetCode(short) and A:Get().tag == "PACTO", "a code pasted while the site's is in force does not replace it")
siteBlock = nil
Chat:EnsureJoined()
check(A:FromSite(), "no block to read (a login, the companion off): the site's last code stands")
siteBlock = { alliance = { code = "GOS=x" } }
Chat:EnsureJoined()
check(A:FromSite() and A:Get().tag == "PACTO", "a damaged `alliance` is read as saying nothing, never as an end")

-- A new key (a guild left, or a reset): the channel keyed with the old one is left, then joined with the new.
left = {}
siteBlock = { alliance = { code = SITE2, name = "Pacto do Sul", version = 4 } }
Chat:EnsureJoined()
check(left[1] == P1 and P1 ~= P2, "a new key is a new channel, and the old one is left")
Chat:EnsureJoined()
check(inChan(P2) and keyOf(P2) == "ZzYyXx9876" and A:Get().version == 4, "and joins it again with the new key")
check(GuildOS.db.allianceLinkJoined["Ana-Realm"].key == "ZzYyXx9876", "remembered per character, with its key")
check(A:IsBlocked("Guilda C"), "a block outlives a key change")

-- The guild left the alliance: the block names none. The site's code ends, the channel is left, and the code
-- it left in the guild master's note (the same dead code) does not come back.
setCode(SITE2, GuildOS.db.allianceLink.rev + 1)
left = {}
siteBlock = { guild = "Guilda A" }
Chat:EnsureJoined()
check(A:Get() == nil and not Link:FromSite(), "a site code that disappears ends the alliance")
check(left[1] == P2 and not inChan(P2), "and leaves its channel")
check(GuildOS.db.allianceLinkSite == nil and GuildOS.db.allianceLinkSiteGone == SITE2, "the end is remembered")
Chat:EnsureJoined()
check(A:Get() == nil, "and stays an end")
-- A code an officer pasted by hand that is another one comes back into force: the chat only.
setCode(short, GuildOS.db.allianceLink.rev + 1)
check(A:Get() and A:Get().tag == "NUCLEO" and not A:FromSite(), "another code an officer pasted is the guild's again")
-- The dead code pasted again by an officer, on purpose, is theirs.
check(Link:SetCode(SITE2) and A:Get() and A:Get().tag == "PACTO" and GuildOS.db.allianceLinkSiteGone == nil,
  "an officer pasting that code again brings it back")
GuildOS.CompanionImport = nil

-- ── 12. The site's code reaches members without the companion, through the guild (follow-up 2) ──
local SITE3, SITE4 = "GOS=PACTO:Mm3Nn4Oo5P", "GOS=PACTO:Qq6Rr7Ss8T"
local P3 = Link.ChannelNameFor("PACTO", "Mm3Nn4Oo5P")
officer = false
GuildOS.db.allianceLinkSite, GuildOS.db.allianceLinkSiteGone = nil, nil
setCode(short, GuildOS.db.allianceLink.rev + 1)
Chat:EnsureJoined()
check(A:Get().tag == "NUCLEO" and not A:FromSite(), "a member with no companion: the pasted code")
local writesBefore = #noteWrites
sync(env("site", { line = SITE3, name = "Pacto do Sul", version = 5 }), "Leo-Realm")
check(not A:FromSite(), "a relay from somebody who is not an officer is refused on receipt too")
sync(env("site", { line = SITE3, name = "Pacto do Sul", version = 5 }), "Ofi-Realm")
check(A:FromSite() and A:Get().version == 5 and A:Name() == "Pacto do Sul", "an officer's relay is the site's code here")
Chat:EnsureJoined()
check(inChan(P3) and keyOf(P3) == "Mm3Nn4Oo5P" and not inChan(CH), "its channel joined, the pasted code's left")
check(#noteWrites == writesBefore and GuildOS.db.allianceLink.line == short, "never into the GM's note nor the guild's copy")
sync(env("site", { line = SITE2, name = "Pacto do Sul", version = 4 }), "Ofi-Realm")
check(A:Get().version == 5, "an older key version never replaces a newer one")
sync(env("site", { line = "GOS=PACTO:bad", name = "Pacto do Sul", version = 9 }), "Ofi-Realm")
sync(env("site", { line = SITE4 .. ":Guilda A;Guilda B", name = "Pacto do Sul", version = 9 }), "Ofi-Realm")
sync(env("site", { line = SITE4, name = "P|r", version = 9 }), "Ofi-Realm")
check(A:Get().version == 5, "a hostile relay is refused as the block's would be")
published = {}
Link._askedAt = nil
Link:Ask()
check(published[1].act == "ask" and published[1].data.site == SITE3, "at login a member asks with the site code it holds")
-- The end travels the same way.
sync(env("site", { gone = SITE3 }), "Leo-Realm")
check(A:FromSite(), "an end from a member is refused")
sync(env("site", { gone = SITE4 }), "Ofi-Realm")
check(A:FromSite(), "an end naming another code ends nothing")
left = {}
sync(env("site", { gone = SITE3 }), "Ofi-Realm")
check(A:FromSite(), "an end that does not say which key version it ended ends nothing")
sync(env("site", { gone = SITE3, version = 5 }), "Ofi-Realm")
Chat:EnsureJoined()
check(not A:FromSite() and A:Get().tag == "NUCLEO" and left[1] == P3 and not inChan(P3),
  "an officer's end: the member leaves the site's alliance and its channel; their own pasted code stands")
sync(env("site", { line = SITE3, name = "Pacto do Sul", version = 5 }), "Ofi-Realm")
check(not A:FromSite(), "the code the site ended is not brought back by a relay of that version")
check(GuildOS.db.allianceLinkSiteGoneOwn == nil, "an end heard from the guild is never this client's to tell")
-- Review 1: an end never touches a pasted code or the GM note's, only a site code held here.
setCode(SITE3, GuildOS.db.allianceLink.rev + 1)
check(A:Get() and A:Get().key == "Mm3Nn4Oo5P" and not A:FromSite(),
  "the same code pasted by hand stands, though a relayed end named it")
GuildOS.db.allianceLinkSiteGone, GuildOS.db.allianceLinkSiteGoneV = nil, nil
sync(env("site", { gone = SITE3, version = 5 }), "Ofi-Realm")
check(A:Get() and A:Get().key == "Mm3Nn4Oo5P" and GuildOS.db.allianceLinkSiteGone == nil,
  "an end for a code held only as a paste ends nothing and records nothing")
setCode(short, GuildOS.db.allianceLink.rev + 1)
GuildOS.db.allianceLinkSiteGone, GuildOS.db.allianceLinkSiteGoneV = SITE3, 5
sync(env("site", { line = SITE3, name = "Pacto do Sul", version = 6 }), "Ofi-Realm")
check(A:FromSite() and A:Get().version == 6, "a relay of a higher key version passes the end")
sync(env("site", { gone = SITE3, version = 5 }), "Ofi-Realm")
check(A:FromSite(), "an end of an older version does not end a newer one")
sync(env("site", { gone = SITE3, version = 6 }), "Ofi-Realm")
check(not A:FromSite() and A:Get().tag == "NUCLEO", "the end of the version held does")
-- A member's own block wins over any relay.
local mine
GuildOS.CompanionImport = { GuildBlock = function() return mine end }
mine = { alliance = { code = SITE4, name = "Pacto do Sul", version = 7 } }
Link:SyncSite()
sync(env("site", { line = "GOS=PACTO:Zz1Zz2Zz3Z", name = "Pacto do Sul", version = 9 }), "Ofi-Realm")
check(A:Get().version == 7 and A:Get().key == "Qq6Rr7Ss8T", "a client that reads the site itself ignores relays")
-- An officer answers a member's ask with what its own block says, once.
officer = true
local function answers(fromSite)
  published, deferred, defer = {}, {}, true
  Link._askedAt = nil
  sync(env("ask", { rev = GuildOS.db.allianceLink.rev, site = fromSite }), "Novo-Realm")
  for _, fn in ipairs(deferred) do fn() end
  defer = false
  local out = {}
  for _, m in ipairs(published) do if m.act == "site" then out[#out + 1] = m.data end end
  return out
end
local ans = answers("")
check(#ans == 1 and ans[1].line == SITE4 and ans[1].version == 7, "an officer answers a member who holds none")
check(#answers(SITE4) == 0, "and not one who holds the same")
mine = { guild = "Guilda A" }
Link:SyncSite()
check(#answers(SITE3) == 0 and #answers(short) == 0,
  "review 1: an officer never ends a code it did not see end itself, whatever the asker names (a pasted one too)")
ans = answers(SITE4)
check(#ans == 1 and ans[1].gone == SITE4 and ans[1].version == 7, "only the code its own block saw end, with its version")
-- A stale officer (a block saying nothing of an alliance it never held) answers nobody.
local keepGone = { GuildOS.db.allianceLinkSiteGone, GuildOS.db.allianceLinkSiteGoneV, GuildOS.db.allianceLinkSiteGoneOwn }
Link.ForgetGone()
check(#answers(SITE4) == 0, "a stale officer whose block names no alliance cannot end a live site code")
GuildOS.db.allianceLinkSiteGone, GuildOS.db.allianceLinkSiteGoneV, GuildOS.db.allianceLinkSiteGoneOwn = keepGone[1], keepGone[2], keepGone[3]
mine = { alliance = { code = SITE4, name = "Pacto do Sul", version = 7 } }
Link:SyncSite()
check(#answers("") == 1, "with the code back in the block, the officer answers again")
published, deferred, defer = {}, {}, true
sync(env("ask", { rev = 0, site = "" }), "Novo-Realm")
sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7 }), "Ofi-Realm")
for _, fn in ipairs(deferred) do fn() end
defer = false
local siteSent = 0
for _, m in ipairs(published) do if m.act == "site" then siteSent = siteSent + 1 end end
check(siteSent == 0, "nobody answers twice: another officer's relay first silences ours")
GuildOS.CompanionImport = nil

-- A code this client only had from a relay: a block that names no alliance (older than it) drops it here and tells
-- the guild nothing (audit #448 review).
do
  officer = true
  GuildOS.db.allianceLinkSite = nil; Link.ForgetGone()
  local blk = nil
  local realCI = GuildOS.CompanionImport
  GuildOS.CompanionImport = { GuildBlock = function() return blk end }
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7 }), "Ofi-Realm")
  check(GuildOS.db.allianceLinkSite and GuildOS.db.allianceLinkSite.relayed, "a relayed code is marked as relayed")
  published = {}
  blk = { guild = "Guilda A" }
  Link:SyncSite()
  local ended = false
  for _, m in ipairs(published) do if m.data and m.data.gone then ended = true end end
  check(not ended and not GuildOS.db.allianceLinkSiteGoneOwn and GuildOS.db.allianceLinkSite == nil,
    "an officer's block that never named a relayed code drops it, and never tells the guild it ended")
  -- The same code later named by this client's own block is its own: its end is told.
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7 }), "Ofi-Realm")
  blk = { guild = "Guilda A", alliance = { code = SITE4, name = "Pacto do Sul", version = 7 } }
  Link:SyncSite()
  check(GuildOS.db.allianceLinkSite and not GuildOS.db.allianceLinkSite.relayed, "an own block naming a relayed code makes it this client's own")
  published = {}
  blk = { guild = "Guilda A" }
  Link:SyncSite()
  local told = false
  for _, m in ipairs(published) do if m.data and m.data.gone == SITE4 then told = true end end
  check(told and GuildOS.db.allianceLinkSiteGoneOwn, "and when it ends, the guild is told")
  GuildOS.CompanionImport = realCI
end

-- The site's share in force, and through the guild to members without the companion (site spec 123).
do
  officer = true
  GuildOS.db.allianceLinkSite = nil; Link.ForgetGone()
  local realCI = GuildOS.CompanionImport
  local SHARE = { chat = { send = false, recv = true }, room = { send = true, recv = true },
                  map = { send = true, recv = true }, directory = { send = true, recv = true } }
  local blk = { guild = "Guilda A", alliance = { code = SITE4, name = "Pacto do Sul", version = 7, share = SHARE } }
  GuildOS.CompanionImport = { GuildBlock = function() return blk end }
  published = {}
  Link:SyncSite()
  check(Link:FromSite() and not Link:Shares("chat", "send") and Link:Shares("chat", "recv") and Link:Shares("map", "send")
    and Link:Shares("directory", "recv") and not Link:Shares("raids", "recv"), "the site's switches are in force")
  local relayed
  for _, m in ipairs(published) do if m.act == "site" then relayed = m.data end end
  check(relayed and type(relayed.share) == "table" and relayed.share.chat.send == false, "and an officer relays them with the code")
  -- The leader flips one switch: same code and version, a new share; it is taken and relayed.
  blk = { guild = "Guilda A", alliance = { code = SITE4, name = "Pacto do Sul", version = 7,
          share = { chat = { send = true, recv = true }, room = { send = true, recv = true } } } }
  published = {}
  check(Link:SyncSite() and Link:Shares("chat", "send") and not Link:Shares("map", "send"), "a new share at the same version is taken")
  check(#published == 1, "and told to the guild")
  check(not Link:SyncSite(), "the same share again changes nothing")
  -- An old site: no share in the block, the defaults.
  blk = { guild = "Guilda A", alliance = { code = SITE4, name = "Pacto do Sul", version = 7 } }
  Link:SyncSite()
  check(Link:Share() == Link.SHARE_DEFAULT and not Link:Shares("directory", "recv"), "an old site's block: the defaults")
  -- A member without the companion: the relay carries the switches, held to their shape again.
  GuildOS.CompanionImport = nil
  GuildOS.db.allianceLinkSite = nil; Link.ForgetGone()
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7, share = { map = { send = true, recv = "yes" } } }),
    "Ofi-Realm")
  check(GuildOS.db.allianceLinkSite and GuildOS.db.allianceLinkSite.relayed and Link:Shares("map", "send")
    and not Link:Shares("map", "recv") and not Link:Shares("chat", "send"), "a relayed share is read as strictly as the block's")
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7, share = { chat = { send = true, recv = true } } }),
    "Ofi-Realm")
  check(Link:Shares("chat", "send") and not Link:Shares("map", "send"), "a relayed new share at the same version is taken")
  -- A 2.2 officer relays the same code with no share at all: that says nothing of the switches, the held ones stand
  -- (the defaults would turn the shared /g and the room back on behind the leader's back).
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7 }), "Ofi-Realm")
  check(Link:Share() ~= Link.SHARE_DEFAULT and Link:Shares("chat", "send") and not Link:Shares("map", "send")
    and GuildOS.db.allianceLinkSite.share ~= nil, "a relay of the same code with no share keeps the share held")
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7, share = "broken" }), "Ofi-Realm")
  check(Link:Share() ~= Link.SHARE_DEFAULT and not Link:Shares("map", "send"),
    "a relay of the same code with a share it cannot read keeps the share held")
  -- The held share with only the map on: a relay without one leaves it so.
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7, share = { map = { send = true, recv = true } } }),
    "Ofi-Realm")
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7 }), "Ofi-Realm")
  check(not Link:Shares("chat", "send") and not Link:Shares("chat", "recv") and Link:Shares("map", "send"),
    "a 2.2 relay never turns the shared /g back on")
  -- A 2.3 officer whose site sends no share relays `false`: the defaults, said out loud (never an answer forever).
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7, share = false }), "Ofi-Realm")
  check(Link:Share() == Link.SHARE_DEFAULT, "a relay of the same code with share = false brings the defaults")
  -- Two officers' reads of the same code: the older block never sets back the newer one's switches.
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7, at = 2000,
    share = { map = { send = true, recv = true } } }), "Ofi-Realm")
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7, at = 1000,
    share = { chat = { send = true, recv = true } } }), "Ofi-Realm")
  check(Link:Shares("map", "send") and not Link:Shares("chat", "send"), "an older block's relay never wins")
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 7, at = 3000,
    share = { chat = { send = true, recv = true } } }), "Ofi-Realm")
  check(Link:Shares("chat", "send") and not Link:Shares("map", "send"), "a newer block's relay is taken")
  -- A new key version (or a new code) with a broken share: nothing held for it, the defaults.
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 8, share = "broken" }), "Ofi-Realm")
  check(GuildOS.db.allianceLinkSite.version == 8 and Link:Share() == Link.SHARE_DEFAULT,
    "a relayed broken share for a code not held: the defaults")
  check(table.concat(Link:StatusReport(), "\n"):find("share (send/recv): chat 11", 1, true), "/gos ally status says the switches")
  -- A member asks with the switches it holds; an officer whose block says other switches for the same code answers.
  sync(env("site", { line = SITE4, name = "Pacto do Sul", version = 8, share = { chat = { send = true, recv = true } } }),
    "Ofi-Realm")
  published = {}
  Link._askedAt = nil
  officer = false
  Link:Ask()
  officer = true
  local ask
  for _, m in ipairs(published) do if m.act == "ask" then ask = m.data end end
  check(ask and ask.site == SITE4 and ask.share == Link.ShareKey(GuildOS.db.allianceLinkSite.share)
    and ask.share == "1100000000000000", "a member asks with the code and the key of the switches it holds")
  local OFFICER_SHARE = { chat = { send = false, recv = false }, room = { send = true, recv = true } }
  blk = { guild = "Guilda A", alliance = { code = SITE4, name = "Pacto do Sul", version = 8, share = OFFICER_SHARE } }
  GuildOS.CompanionImport = { GuildBlock = function() return blk end }
  Link:SyncSite()
  local function answered(data)
    published, deferred, defer = {}, {}, true
    sync(env("ask", data), "Novo-Realm")
    for _, fn in ipairs(deferred) do fn() end
    defer = false
    local out = {}
    for _, m in ipairs(published) do if m.act == "site" then out[#out + 1] = m.data end end
    return out
  end
  local rev = GuildOS.db.allianceLink and GuildOS.db.allianceLink.rev or 0
  local ans = answered({ rev = rev, site = SITE4, share = ask.share })
  check(#ans == 1 and ans[1].line == SITE4 and type(ans[1].share) == "table" and ans[1].share.chat.send == false,
    "the same code under stale switches is answered, with the switches in force")
  check(#answered({ rev = rev, site = SITE4, share = Link.ShareKey(Link.ReadShare(OFFICER_SHARE)) }) == 0,
    "the same code under the same switches is not")
  check(#answered({ rev = rev, site = SITE4 }) == 0, "a 2.2 asker (no share in the ask) holding the code: as before, no answer")
  check(#answered({ rev = rev, site = "" }) == 1, "and one holding none is answered")
  GuildOS.CompanionImport = realCI
end

-- ── 9. A member who changes guild mid-session (#471) ─────────────────────
-- The db is resolved at login only: after /gquit and an invite to "Unbroken", it is still Guilda A's, with its code.
-- None of it is in force there: no /g on the channel, the channel left at once, nothing written into Unbroken's
-- guild master note, no answer to Unbroken's asks, nothing taken from them.
do
  local realCI9 = GuildOS.CompanionImport
  GuildOS.CompanionImport = nil
  GuildOS.db.allianceLinkSite, GuildOS.db.allianceLinkSiteGone, GuildOS.db.allianceLinkSiteGoneOwn = nil, nil, nil
  GuildOS.db.allianceLinkLearned, GuildOS.db.allianceLinkBlocked = nil, nil
  setCode(short, (GuildOS.db.allianceLink and GuildOS.db.allianceLink.rev or 0) + 100)
  GuildOS.guildKey, GuildOS.dbGuildName = "Guilda A-Realm", "Guilda A"
  Link._pact = nil
  check(GuildOS:IsOnGuildDB() and GuildOS:StillOnGuildDB(), "on the guild the db was loaded for")
  Link:Rejoin(); Link:EnsureJoined()
  check(chanTable[CH] ~= nil and Link:ChannelName() == CH, "the alliance's channel is joined")
  -- Into Unbroken, the same session: the game says the new guild, the db stays.
  local guildNow = "Unbroken"
  GetGuildInfo = function() return guildNow, "Guild Master", 0, nil end
  for _, f in ipairs(frames) do
    if f.events.PLAYER_GUILD_UPDATE and f.fn then f.fn(f, "PLAYER_GUILD_UPDATE") end
  end
  check(not GuildOS:StillOnGuildDB(), "another guild's db now")
  check(chanTable[CH] == nil, "the channel is left at once")
  check(Link:Config() == nil and A:Get() == nil and Link:ChannelName() == nil, "the old guild's code is not in force")
  check(GuildOS.db.allianceLink.line == short, "and stays the old guild's, untouched")
  sent = {}
  box.attrs.chatType, box.text = "GUILD", "oi unbroken"
  box:ParseText(1)
  check(#sent == 0, "the new guild's /g never goes on the old alliance's channel")
  Link:Rejoin(); Link:EnsureJoined()
  check(chanTable[CH] == nil, "and the channel is not joined again")
  -- Unbroken's guild master note holds no code: an officer's client never writes the old one there.
  local ubNote, ubWrites = "", {}
  GetNumGuildMembers = function() return 1 end
  function GetGuildRosterInfo(i) if i == 1 then return "Aerius-Realm", "Guild Master", 0, 70, "", "", ubNote end end
  GuildOS.Compat.CanEditPublicNote = function() return true end
  GuildOS.Compat.SetGuildPublicNote = function(name, text) ubWrites[#ubWrites + 1] = { name = name, text = text }; return true end
  Link._noteSeen = nil
  for _, f in ipairs(frames) do
    if f.events.GUILD_ROSTER_UPDATE and f.fn then f.fn(f, "GUILD_ROSTER_UPDATE") end
  end
  check(#ubWrites == 0 and not Link:_RepairNote(), "no note write in the new guild")
  check(#select(2, Link:SetCode(short)) > 0 and #ubWrites == 0, "an officer's save is refused until a reload")
  -- Unbroken's members ask: nobody answers with the old guild's code; what they say is not taken either.
  published, defer, deferred = {}, true, {}
  sync(env("ask", { rev = 0, site = "" }), "Novo-Realm")
  for _, fn in ipairs(deferred) do fn() end
  defer = false
  local had = false
  for _, m in ipairs(published) do if m.act == "have" or m.act == "site" then had = true end end
  check(not had, "no have answer to the new guild's ask")
  sync(env("set", { line = short2, rev = GuildOS.db.allianceLink.rev + 1, by = "Aerius-Realm" }), "Aerius-Realm")
  check(GuildOS.db.allianceLink.line == short, "nothing of the new guild is written into the old one's db")
  published = {}
  Link._askedAt = nil
  Link:Ask()
  check(#published == 0, "and nothing is asked of it")
  -- Back in the guild the db is for (an invite back): the code is in force again.
  guildNow = "Guilda A"
  GetGuildInfo = function() return guildNow, "Officer", 1, nil end
  check(GuildOS:StillOnGuildDB() and Link:Config() ~= nil, "back in the db's guild, its code is in force again")
  -- Transient answers: the game says no guild while IsInGuild() still says yes (a login, a zone change), for as long
  -- as it likes: still the db's guild. The name the game spells otherwise (capitals, a realm's form): the same guild.
  Link:Rejoin(); Link:EnsureJoined()
  check(chanTable[CH] ~= nil, "joined again")
  GetGuildInfo = function() return nil end
  NOW = NOW + GuildOS.GUILD_SETTLE * 10
  check(GuildOS:StillOnGuildDB(), "no guild's name while IsInGuild() says yes: still the db's guild")
  GetGuildInfo = function() return "guilda a", "Officer", 1, nil end
  check(GuildOS:StillOnGuildDB(), "the same guild spelled with other capitals is the same guild")
  -- A /gquit: no guild at all, for a moment first (the last answer stands), then for good.
  GetGuildInfo = function() return nil end
  IsInGuild = function() return false end
  check(GuildOS:StillOnGuildDB(), "out of any guild for a moment: the last answer stands")
  NOW = NOW + GuildOS.GUILD_SETTLE + 1
  check(not GuildOS:StillOnGuildDB() and Link:Config() == nil, "out of any guild for GUILD_SETTLE seconds is out")
  IsInGuild = function() return true end
  GetGuildInfo = function() return guildNow, "Officer", 1, nil end
  check(GuildOS:StillOnGuildDB(), "and its guild back is its guild: a false answer is never kept for the session")
  -- A false answer is asked again on PLAYER_GUILD_UPDATE too.
  GuildOS._onDB, GuildOS._onDBName = false, guildNow
  GuildOS:ForgetOnGuildDB()
  check(GuildOS:StillOnGuildDB(), "forgotten on PLAYER_GUILD_UPDATE")

  -- The relog: the game rejoins the old channel, and the new guild's db holds no record of it.
  Link:Rejoin(); Link:EnsureJoined()
  local OLD = Link.ChannelNameFor("VELHO", "Ab12Cd34Ef")
  chanTable[OLD] = "Ab12Cd34Ef"
  chanTable["GOSFabcdef123456"] = "x"
  chanTable["GOSAPACTO"] = "x"   -- the 1.27-1.43 naming has no hash: not this shape (LeaveUnhashed's)
  chanTable["GOSAlliance"] = "x"   -- a player's own channel
  chanTable["GOSAFDHxyz12AB"] = "x"
  GetChannelList = function()
    local out = {}
    local n = 0
    for name in pairs(chanTable) do n = n + 1; out[#out + 1] = n; out[#out + 1] = name; out[#out + 1] = false end
    return unpack(out)
  end
  check(Link.IsChannelShape(OLD) and Link.IsChannelShape(CH), "the code's channels have the shape")
  check(not Link.IsChannelShape("GOSAlliance") and not Link.IsChannelShape("GOSAPACTO")
    and not Link.IsChannelShape("GOSAFDHxyz12AB") and not Link.IsChannelShape("GOSA123456abcdef")
    and not Link.IsChannelShape("GOSA" .. string.rep("A", 13) .. "abcdef"), "and nothing else has: length, charset, a letter in the tag")
  check(Link:LeaveForeign() == 1 and chanTable[OLD] == nil, "an alliance channel with no record here is left at login")
  check(chanTable[CH] ~= nil and chanTable["GOSFabcdef123456"] ~= nil and chanTable["GOSAPACTO"] ~= nil
    and chanTable["GOSAlliance"] ~= nil and chanTable["GOSAFDHxyz12AB"] ~= nil,
    "never the one in force, the family's, a player's, nor another shape")
  -- One this character joined is left whatever its name (the record at the account's root).
  GuildOSDB = GuildOSDB or {}
  GuildOS:NoteHiddenChannel("GOSAOdd", true)
  chanTable["GOSAOdd"] = "x"
  check(Link:LeaveForeign() == 1 and chanTable["GOSAOdd"] == nil, "a channel recorded as joined here is left")
  GetChannelList = nil
  chanTable["GOSFabcdef123456"], chanTable["GOSAPACTO"], chanTable["GOSAlliance"], chanTable["GOSAFDHxyz12AB"] = nil, nil, nil, nil

  -- ── 10. The site's list is the alliance (#471) ─────────────────────────
  local SITE10 = "GOS=NUCLEO:Kx7Pq2Lm9Z"
  local listed = { { name = "Guilda A", self = true, members = {} },
                   { name = "Guilda B", members = { { key = "Bob-Realm", name = "Bob", class = "MAGE", level = 70 },
                                                    { key = "Aerius-Realm", name = "Aerius", class = "MAGE", level = 70 } } },
                   { name = "Guilda C", members = {} } }
  local ally10 = { guild = "Guilda A", at = NOW, alliance = { name = "Pacto", tag = "NUCLEO", version = 1 }, guilds = listed, raids = {} }
  local read10 = false
  GuildOS.CompanionImport = {
    GuildBlock = function() return { guild = "Guilda A", alliance = { code = SITE10, name = "Pacto", version = 1 } } end,
    AllianceBlock = function() read10 = true; return ally10 end,
    AllianceBlockIfRead = function() return read10 and ally10 or nil end,
  }
  Link:SyncSite()
  Link:Rejoin(); Link:EnsureJoined()
  check(Link:FromSite() and Link:ChannelName() == CH, "the site's code is in force")
  -- Before the block is read: the list is not known, and nothing forces the read.
  check(Link:SiteList() == nil and not read10, "the list only once the block was read, never read for it")
  read10 = true
  GuildOS.db.allianceLinkLearned = { NUCLEO = { Unbroken = NOW, ["Guilda B"] = NOW } }
  Link._pact = nil
  check(A:Get().guilds["Guilda B"] and A:Get().guilds["Unbroken"], "a guild heard and not on the list stays heard: the list may be old")
  reset()
  -- A guild that joined under the same key version, after the list was written: its unknown speakers are heard.
  hear(Link.Encode("G", Link.Code("Guilda D"), "chegamos", "Guilda D"), "Dani-Realm")
  check(#replayed[1] == 1 and replayed[1][1].args[1]:find("Guilda D]", 1, true),
    "a guild newer than the site's list is still heard")
  reset()
  -- A member the list names under Guilda B, now saying they are of Unbroken: changed guild and kept the key.
  hear(Link.Encode("G", Link.Code("Unbroken"), "oi", "Unbroken"), "Aerius-Realm")
  check(#replayed[1] == 0, "a member the list names under another guild is not believed")
  hear(Link.Encode("G", Link.Code("Unbroken"), "oi"), "Aerius-Realm")
  check(#replayed[1] == 0, "even with no name (protocol 1): never 'Allied guild'")
  check(not A:Get().guilds["Unbroken"], "and the guild only a mover named is no ally")
  local names10 = {}
  for _, g in ipairs(A:Guilds()) do names10[g.name] = true end
  check(names10["Guilda B"] and names10["Guilda C"] and not names10["Unbroken"], "nor among the alliance's guilds")
  -- Audit C7 (#618): moving between two guilds of the alliance before the list caught up is shown under the guild
  -- the line names, which is one of ours, and counted.
  local moved0 = Link.stats.moved or 0
  hear(Link.Encode("G", Link.Code("Guilda C"), "sou da C", "Guilda C"), "Bob-Realm")
  check(#replayed[1] == 1 and replayed[1][1].args[1]:find("Guilda C]", 1, true) and (Link.stats.moved or 0) == moved0 + 1,
    "a mover between two listed guilds is shown under the guild the line names, and counted")
  reset()
  hear(Link.Encode("G", Link.Code("Guilda B"), "sou da B", "Guilda B"), "Bob-Realm")
  check(#replayed[1] == 1, "under the guild it names, shown")
  -- An old line names no guild: the list's guild for the speaker stands when the code is that guild's.
  reset()
  hear(Link.Encode("G", Link.Code("Guilda B"), "linha antiga"), "Bob-Realm")
  check(#replayed[1] == 1 and replayed[1][1].args[1]:find("Guilda B]", 1, true),
    "a protocol-1 line of a listed member under their own guild's code is shown under that guild")
  -- Movers are pruned: old entries go, and the table never grows past 64.
  local mv = Link:Movers("CAP")
  mv.Velha = NOW - Link.LEARN_TTL - 1
  for i = 1, 70 do mv["G" .. i] = NOW - 70 + i end
  mv = Link:Movers("CAP")
  local nmv = 0
  for _ in pairs(mv) do nmv = nmv + 1 end
  check(nmv == 64 and mv.Velha == nil and mv.G1 == nil and mv.G70, "the movers table drops expired and oldest entries, capped at 64")
  -- By the whole key: Bob of another realm is somebody else (retail and Anniversary namesakes).
  reset()
  hear(Link.Encode("G", Link.Code("Guilda C"), "outro Bob", "Guilda C"), "Bob-Outro")
  check(#replayed[1] == 1, "a namesake of another realm is not the listed member")
  -- Somebody of Unbroken the list does not name: heard as before, and Unbroken is heard again.
  reset()
  hear(Link.Encode("G", Link.Code("Unbroken"), "somos novos", "Unbroken"), "Uma-Realm")
  check(#replayed[1] == 1 and A:Get().guilds["Unbroken"], "an unknown speaker of an unlisted guild is heard as before")
  -- Our own /g goes whatever the list says: the guild change is what stops a mover (Config), not a list.
  table.remove(listed, 1)
  sent = {}
  box.attrs.chatType, box.text = "GUILD", "oi aliados"
  box:ParseText(1)
  check(#sent == 1, "a list that does not name us never mutes our /g")
  GuildOS.CompanionImport = realCI9
  GuildOS.guildKey = nil
  GuildOS._onDB = nil
end
print(("alliance-link: %d checks passed"):format(checks))
