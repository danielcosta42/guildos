-- The recruitment engagement screen (issue #51), run against the real Core/Core.lua,
-- Core/Compat.lua, Core/Utils.lua and Modules/RecruitEngagement.lua.
--
-- Also who recruited whom: the recruits of every member from the audit log's joins (the game's guild log
-- names the inviter), whoever made the invite and whether or not they run Guild OS.
--
-- Every client sends its own self-report over GUILD and officers keep what arrives. But
-- CommSystem drops a client's own messages, so the viewer's own report never arrived: on
-- Anniversary never, and on WoW: Forever not since PlayerName learned the surname — a
-- beta officer had 55 posts recorded and a screen of zeros. The viewer's own numbers now
-- come from its own client.
--
--   luajit -e 'ADDON="."' tools/recruit-engagement.lua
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

-- ── The client the files need while they load ───────────────────────────
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function CreateFrame()
  local f = {}
  function f:RegisterEvent() end
  function f:SetScript() end
  return f
end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70124", "", 16001 end
function GetRealmName() return "Classic Beta PvE 2" end
function UnitName() return "Chehul" end
function UnitFullName() return "Chehul", "Costa" end
function IsInGuild() return true end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }   -- what makes Compat know surnames
local NOW = 1790951000
function time() return NOW end
Enum = { SendAddonMessageResult = {} }
local registry = {}
LibStub = setmetatable({
  NewLibrary = function(_, name) registry[name] = registry[name] or {}; return registry[name] end,
  GetLibrary = function(_, name) return registry[name] end,
}, { __call = function(_, name) registry[name] = registry[name] or {}; return registry[name] end })
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }

dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/RecruitEngagement.lua")
local RE = GuildOS.RecruitEngagement

-- What the beta's SavedVariables held: posts recorded here, and a stale zero report of
-- myself from before the surname, plus another member's report that did arrive.
local me = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName(), GetRealmName())
check(me == "Chehul Costa-Classic Beta PvE 2", "my key carries the surname, like the envelope sender does")
local zeros = { 0, 0, 0, 0, 0, 0, 0 }
GuildOS.db = {
  myRecruitStats = { posts = { NOW - 3600, NOW - 7200, NOW - 90000 }, invites = { NOW - 600 }, joins = {}, pending = {} },
  recruitStats = {
    [me] = { daily = { posts = zeros, invites = zeros, joins = zeros }, prev = {}, part = true, last = 0, receivedAt = NOW - 6 * 86400 },
    ["Cherry Arrow-Classic Beta PvE 2"] = {
      daily = { posts = { 0, 0, 2, 0, 0, 0, 0 }, invites = zeros, joins = zeros }, prev = {}, part = true, last = NOW - 3 * 86400,
      receivedAt = NOW - 3600,
    },
  },
}

local agg = RE:GetAggregate(NOW)
local mine, theirs
for _, row in ipairs(agg.rows) do
  if row.key == me then mine = row end
  if row.key:find("^Cherry Arrow") then theirs = row end
end
check(mine and mine.posts7 == 3 and mine.invites7 == 1, "my own posts and invites show, read from this client, not the dropped echo")
check(mine and not mine.stale, "and they are fresh, not the stale report from before the surname")
check(theirs and theirs.posts7 == 2, "another member's report still shows as it arrived")
check(agg.totals.posts7 == 5 and agg.totals.invites7 == 1, "and the totals add both")
check(GuildOS.db.recruitStats[me].receivedAt == NOW - 6 * 86400, "nothing new is written to the received store")

-- ── Who recruited whom (the Engagement screen showed Invites 0 and Joined 0 for everyone) ─────
-- Posts were self-reported and arrived, but invites and joins counted only what a client running Guild OS saw
-- of its OWN invites made through Guild OS: a /ginvite, the game's menus, or a member without the addon
-- never counted. The game's guild log names the inviter of each join, and GuildEventLog writes it on the audit
-- log's join line; the screen reads its recruits from there. Synthetic names throughout.
check(agg.totals.noLog == true, "no guild log on this client and no inviter in the audit log: the screen says so")

GuildOS.db.rosterLog = { events = {
  -- the game's join line, its inviter filled in from the guild log
  { action = "join", target = "Newa Vale", author = "Cherry Arrow", timestamp = NOW - 3600, id = "j1" },
  -- the guild log's approximate copy of the same join: one recruit
  { action = "join", target = "Newa Vale", author = "Cherry Arrow", timestamp = NOW - 5400, approx = true, tol = 7200, id = "j2" },
  { action = "join", target = "Newb Vale", author = "Cherry Arrow", timestamp = NOW - 9 * 86400, id = "j3" },
  -- recruited by a member who has no Guild OS at all
  { action = "join", target = "Newc Vale", author = "Dara Moss", timestamp = NOW - 2 * 86400, id = "j4" },
  { action = "join", target = "Newd Vale", author = "Dara Moss", timestamp = NOW - 60 * 86400, id = "j5" },
  -- a join nobody is known to have invited
  { action = "join", target = "Newe Vale", timestamp = NOW - 86400, id = "j6" },
} }
-- My own /ginvite: the game's "You have invited X to join your guild." line.
ERR_GUILD_INVITE_S = "You have invited %s to join your guild."
RE:_OnSystem("You have invited Newf Vale to join your guild.")
RE:_OnSystem("You have invited Newf Vale to join your guild.")   -- the same line twice is one invite
check(#GuildOS.db.recruitSeenInvites == 1 and GuildOS.db.recruitSeenInvites[1].by == "Chehul Costa",
  "my own invite line is kept once, under my name")
-- The guild log's invites, as GuildEventLog:Merge hands them over.
RE:NoteInvite("Dara Moss", "Newc Vale", NOW - 2 * 86400 - 600, 7200)
RE:NoteInvite("Dara Moss", "Newg Vale", NOW - 3 * 86400, 7200)

agg = RE:GetAggregate(NOW)
local by = {}
for _, row in ipairs(agg.rows) do by[row.name] = row end
local cherry, dara, mine2 = by["Cherry Arrow"], by["Dara Moss"], by["Chehul Costa"]
check(agg.totals.noLog == false, "an inviter in the audit log: the recruit columns are data")
check(cherry and cherry.joins7 == 1 and cherry.joinsPrev == 1 and cherry.recruited == 2,
  "a reporting member's recruits come from the audit log, the duplicate join once")
check(cherry and cherry.posts7 == 2 and cherry.reported, "and their self-reported posts stay")
check(dara and dara.reported == false and dara.recruited == 2 and dara.joins7 == 1 and dara.invites7 == 2,
  "a member without Guild OS shows the recruits and invites the guild log names")
check(mine2 and mine2.invites7 == 1, "my /ginvite counts once: the greater of my report and the line, not both")
check(agg.rows[1].recruited == 2 and agg.rows[2].recruited == 2 and agg.rows[#agg.rows].recruited == 0,
  "sorted by Recruited")
check(agg.totals.joins7 == 2 and agg.totals.joinsPrev == 1 and agg.totals.recruited == 4,
  "the guild's recruits this week, last week and in 90 days")
check(#agg.totals.top == 2, "top recruiters: the two who recruited")
check(GuildOS.db.rosterLog.events[1].author == "Cherry Arrow" and #GuildOS.db.rosterLog.events == 6,
  "the audit log is only read")

-- The module's own self-tests (/gos selftest), run here too.
local cases = {}
GuildOS.SelfTest = { Register = function(_, name, fn) cases[#cases + 1] = { name = name, fn = fn } end }
RE:_RegisterTests()
check(#cases >= 10, "the self-tests registered")
for _, c in ipairs(cases) do
  local ran, ok, msg = pcall(c.fn)
  check(ran and ok, "self-test " .. c.name .. ": " .. tostring(msg or ok))
end

print(("recruit-engagement: %d checks passed"):format(checks))
