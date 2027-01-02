-- Bulk actions by rules, one member per click (issue #420), run against the real Core/Core.lua,
-- Core/Compat.lua, Core/Utils.lua, Modules/GuildManager.lua, Modules/RosterLog.lua and
-- Modules/BulkActions.lua under a stubbed client.
--
-- The rules pick who they say and never oneself, a higher rank, a promotion to one's own rank or a
-- demotion below the last; a removal starts only confirmed; a click arms one line, the game's own
-- /gpromote, /gdemote or /gremove, never the protected call; who left or changed rank is skipped; what
-- the roster then shows goes to the Roster Log once, beside the game's own message; WoW: Forever, or a
-- click the game blocked, shows the line in the copy box to type (ADR-0046).
--
--   luajit -e 'ADDON="."' tools/bulk-actions.lua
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
local printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) printed[#printed + 1] = msg end }
local function said(text)
  for _, line in ipairs(printed) do
    if tostring(line):find(text, 1, true) then return true end
  end
  return false
end
function CreateFrame()
  local f = {}
  function f:RegisterEvent() end
  function f:SetScript(_, fn) self.onEvent = fn end
  return f
end
function hooksecurefunc() end
WOW_PROJECT_ID, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 5, 5
function GetBuildInfo() return "2.5.5", "65000", "", 20505 end
function GetRealmName() return "Dreamscythe" end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local NOW, CLOCK = 1790000000, 1000
function GetServerTime() return NOW end
function GetTime() return CLOCK end
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local rosterAsked = 0
function GuildRoster() rosterAsked = rosterAsked + 1 end
local combat = false
function InCombatLockdown() return combat end
Enum = { SendAddonMessageResult = {} }
-- The protected calls: an addon that calls them is refused by the game. Here, they fail the test.
function GuildPromote() error("GuildPromote called") end
function GuildDemote() error("GuildDemote called") end
function GuildUninvite() error("GuildUninvite called") end

-- The guild: ranks 0 (GM) .. 4, this character an officer at rank 1.
local RANKS = { "Guild Master", "Officer", "Veteran", "Member", "Initiate" }
function GuildControlGetNumRanks() return #RANKS end
function GuildControlGetRankName(i) return RANKS[i] end
function IsInGuild() return true end
local myRank = 1
function GetGuildInfo() return "Os Guardioes", RANKS[myRank + 1], myRank end
local can = { promote = true, demote = true, remove = true }
function CanGuildPromote() return can.promote end
function CanGuildDemote() return can.demote end
function CanGuildRemove() return can.remove end

-- { name, rankIndex, level, online, daysOffline }
local roster
local function setRoster(list) roster = list end
function GetNumGuildMembers() return #roster end
function GetGuildRosterInfo(i)
  local m = roster[i]
  if not m then return nil end
  return m[1], RANKS[m[2] + 1], m[2], m[3], nil, nil, nil, nil, m[4], nil, "WARRIOR"
end
function GetGuildRosterLastOnline(i)
  local m = roster[i]
  if not m or m[4] then return nil end
  return 0, 0, m[5] or 0, 0
end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/GuildManager.lua")
dofile(ADDON .. "/Modules/RosterLog.lua")
dofile(ADDON .. "/Modules/BulkActions.lua")

GuildOS.Compat.PlayerName = function() return "Arthas" end
GuildOS.db = { settings = {}, members = {}, rosterLog = { events = {} } }
local BA, Compat = GuildOS.BulkActions, GuildOS.Compat
BA:Initialize()
local key = function(n) return GuildOS:GetPlayerKey(n) end
-- The copy box's draw call (UI/BulkCopyBox.lua's): each step it is asked to show, false for "hide".
local boxSteps = {}
BA.boxUI = function(step) boxSteps[#boxSteps + 1] = step or false end
local function lastBox() return boxSteps[#boxSteps] end
-- The Bulk panel's queue: started from its confirmation, which lists who (the only one batched or keyed: ADR-0066).
local function confirmedStart(raw, action) return BA:Start(raw, action, true, (BA:Preview(raw, action))) end

-- ── The line the game runs ──────────────────────────────────────────────
check(Compat.GuildRankCommand("promote", "Bob") == "/gpromote Bob", "a promotion is the game's /gpromote")
check(Compat.GuildRankCommand("remove", "Bob-Dreamscythe") == "/gremove Bob", "off retail the realm is left out")
SLASH_GUILD_DEMOTE1 = "/gdegradar"
check(Compat.GuildRankCommand("demote", "Bob") == "/gdegradar Bob", "the client's own spelling of the command")
check(Compat.GuildRankCommand("promote", "Bob\n/gquit") == nil and Compat.GuildRankCommand("promote", "a b") == nil,
      "a name that could carry a second command writes no line")
check(Compat.GuildRankCommand("invite", "Bob") == nil, "an unknown action writes no line")

-- ── The rules (pure) ────────────────────────────────────────────────────
local r = BA.Rules({ days = "30", rank = -1, levelMin = "", attMax = "150", noAddon = false })
check(r.days == 30 and r.rank == nil and r.levelMin == nil and r.attMax == nil and r.noAddon == nil,
      "empty, out of range and 'any' rules are no rules")
check(not BA.HasRule(BA.Rules({})) and BA.HasRule(BA.Rules({ rank = 3 })), "a rank alone is a rule; nothing is none")

local ctx = { myRank = 1, lowestRank = 4, meKey = "me" }
check(not BA.Eligible({ key = "me", rankIndex = 3 }, "remove", ctx), "never oneself")
check(not BA.Eligible({ key = "x", rankIndex = 1 }, "remove", ctx) and not BA.Eligible({ key = "x", rankIndex = 0 }, "demote", ctx),
      "never someone at or above one's own rank")
check(not BA.Eligible({ key = "x", rankIndex = 2 }, "promote", ctx) and BA.Eligible({ key = "x", rankIndex = 3 }, "promote", ctx),
      "a promotion never up to one's own rank")
check(not BA.Eligible({ key = "x", rankIndex = 4 }, "demote", ctx) and BA.Eligible({ key = "x", rankIndex = 3 }, "demote", ctx),
      "a demotion never below the lowest rank")

local members = {
  { key = "a", name = "Ana", rankIndex = 4, level = 60, daysOffline = 40, hasAddon = false },
  { key = "b", name = "Bia", rankIndex = 4, level = 20, daysOffline = 90, hasAddon = true, attendance = 10 },
  { key = "c", name = "Caio", rankIndex = 3, level = 60, daysOffline = nil, hasAddon = false, attendance = 95 },
  { key = "d", name = "Duda", rankIndex = 4, level = 60, daysOffline = 31, hasAddon = false },
}
local out, why = BA.Match(members, BA.Rules({}), "remove", ctx)
check(#out == 0 and why == "rule", "no rule picks nobody")
out = BA.Match(members, BA.Rules({ days = 30 }), "remove", ctx)
check(#out == 3 and out[1].name == "Bia" and out[2].name == "Ana" and out[3].name == "Duda",
      "offline 30+ days, longest offline first; an online member is never offline")
out = BA.Match(members, BA.Rules({ days = 30, levelMin = 50, noAddon = true }), "remove", ctx)
check(#out == 2 and out[1].name == "Ana", "the level and the GuildOS rules narrow it")
out = BA.Match(members, BA.Rules({ attMax = 50 }), "remove", ctx)
check(#out == 1 and out[1].name == "Bia", "an unknown attendance meets no attendance rule")
out = BA.Match(members, BA.Rules({ rank = 3, attMin = 90 }), "promote", ctx)
check(#out == 1 and out[1].name == "Caio", "the current rank and attendance pick the promotion")

-- ── The live roster ─────────────────────────────────────────────────────
setRoster({
  { "Arthas", 1, 60, true },
  { "Bob", 4, 60, false, 60 },
  { "Cid", 3, 60, false, 45 },
  { "Dan", 4, 30, true },
  { "Eve", 2, 60, false, 100 },
})
GuildOS.db.members[key("Cid")] = { lastUpdate = 5 }
local list = BA:Preview({ days = 30 }, "demote")
check(#list == 2 and list[1].name == "Eve" and list[2].name == "Cid", "demote: rank 4 is the lowest, Bob is passed over")
can.demote = false
local _, w = BA:Preview({ days = 30 }, "demote")
check(w == "permission", "without the rank's right nothing is previewed")
can.demote = true
list = BA:Preview({ days = 30, noAddon = true }, "remove")
check(#list == 2 and list[1].name == "Eve" and list[2].name == "Bob", "without GuildOS: Cid's client was heard")

local ok, sw = BA:Start({ days = 30 }, "remove")
check(not ok and sw == "confirm" and BA:Queue() == nil, "a removal starts only confirmed")
ok, sw = BA:Start({}, "promote")
check(not ok and sw == "rule", "no rule starts nothing")
combat = true
ok, sw = BA:Start({ days = 30 }, "promote", true)
check(not ok and sw == "combat", "nothing starts in combat")
combat = false

-- ── One click, one member ───────────────────────────────────────────────
ok = BA:Start({ days = 30 }, "promote")
local q = BA:Queue()
check(ok and q and #q.items == 2 and q.items[1].name == "Bob" and q.items[2].name == "Cid",
      "promote: Bob (rank 4) and Cid (rank 3); Eve at rank 2 would reach the officer's own rank")
check(BA:NextLabel() == "Promote Bob", "the button names the action and the member")
check(BA:Arm(true) == nil and BA:Queue().items[1].status == "pending", "the press does nothing on this client: the release acts")
local line = BA:Arm(false)
check(line == "/gpromote Bob", "the click arms the game's line for Bob only")
BA:AfterClick(false)
check(q.items[1].status == "sent" and q.pos == 2, "the click sent it and goes on to Cid")
check(said("Sent /gpromote Bob. Next: Cid."), "the chat says what was sent and who is next")
check(#timers == 2, "the timers only ask for the roster and look at it, never another action")
for _, fn in ipairs(timers) do fn() end
timers = {}
check(rosterAsked == 1 and q.items[1].status == "sent", "the roster is asked for; too soon to call it unconfirmed")

-- The roster shows Bob promoted; the game's own guild message logged it a second before.
GuildOS.RosterLog._ready = true
GuildOS.RosterLog:Add({ action = "promote", target = "Bob", author = "Arthas", detail = "Member", timestamp = NOW })
roster[2][2] = 3
NOW = NOW + 3
BA:Confirm()
local events = GuildOS.db.rosterLog.events
check(q.items[1].status == "done" and #events == 1, "Bob is done, and logged once beside the game's message")

-- Cid changed rank meanwhile: skipped.
roster[3][2] = 2
check(BA:Arm(false) == nil and q.items[2].status == "skipped" and q.items[2].why == "rank",
      "a member whose rank moved since the list is skipped")
check(said("Bulk actions done: 1 done, 0 waiting for the roster, 1 skipped."), "the end says what was done")
check(BA:NextLabel() == "Done", "and the button says so")
roster[3][2] = 3

-- A demotion, logged by the click alone when no guild message comes.
ok = BA:Start({ days = 30, rank = 3 }, "demote")
q = BA:Queue()
check(ok and #q.items == 2 and q.items[1].name == "Bob", "a new queue replaces the finished one")
check(BA:Arm(false) == "/gdegradar Bob", "demote arms the client's demote")
BA:AfterClick(false)
roster[2][2] = 4
NOW = NOW + 60
BA:Confirm()
local last = events[#events]
check(q.items[1].status == "done" and last.action == "demote" and last.author == "Arthas" and last.detail == "Initiate",
      "a change the roster shows goes to the Roster Log with the new rank")
local n = #events
GuildOS.RosterLog:Add({ action = "demote", target = "Bob", author = "Arthas", detail = "Initiate", timestamp = NOW + 4 })
check(#events == n, "the game's own message a few seconds later is the same event, not a second one")
GuildOS.RosterLog:Add({ action = "join", target = "Zed", timestamp = NOW + 10 })
GuildOS.RosterLog:Add({ action = "leave", target = "Zed", timestamp = NOW + 20 })
GuildOS.RosterLog:Add({ action = "join", target = "Zed", timestamp = NOW + 30 })
check(#events == n + 3, "a join, a leave and a join again are three events, whatever their seconds")

-- A removal: the one who left meanwhile is skipped; the removed one is done when gone.
setRoster({
  { "Arthas", 1, 60, true },
  { "Bob", 4, 60, false, 45 },
  { "Gil", 4, 60, false, 50 },
})
ok = BA:Start({ days = 30 }, "remove", true)
q = BA:Queue()
check(ok and #q.items == 2 and q.items[1].name == "Gil", "a confirmed removal starts")
table.remove(roster, 3)   -- Gil left on his own
line = BA:Arm(false)
check(line == "/gremove Bob" and q.items[1].status == "skipped" and q.items[1].why == "left",
      "who left the guild is skipped, the click goes to the next")
BA:AfterClick(false)
table.remove(roster, 2)
NOW = NOW + 60
BA:Confirm()
check(q.items[2].status == "done" and events[#events].action == "kick", "a removal is logged as the game logs one")

-- Combat and the rank's right are checked at every click.
setRoster({ { "Arthas", 1, 60, true }, { "Bob", 4, 60, false, 45 } })
BA:Start({ days = 30 }, "promote")
combat = true
check(BA:Arm(false) == nil and BA:Queue().items[1].status == "pending", "no line in combat")
combat = false
can.promote = false
check(BA:Arm(false) == nil and said("Your guild rank may not do this."), "no line without the rank's right")
can.promote = true

-- A block the game raises while this click runs its line: the member is never marked sent, and from then on the
-- line goes to the copy box. Another addon's block, or one for another function, is not ours.
printed = {}
check(BA:Arm(false) == "/gpromote Bob", "armed")
BA:OnBlocked("ADDON_ACTION_FORBIDDEN", "SomeOtherAddon", "GuildPromote")
BA:OnBlocked("MACRO_ACTION_BLOCKED", "CastSpellByName")
check(not BA:Typed(), "another addon's block, or another function's, changes nothing")
BA:OnBlocked("MACRO_ACTION_BLOCKED", "GuildPromote")
BA:AfterClick(false)
check(BA:Typed() and lastBox() and lastBox().item.name == "Bob" and lastBox().line == "/gpromote Bob",
      "blocked during the click: typed mode on, and the copy box opens on Bob's line")
check(not said("Sent /gpromote Bob") and not said("blocked the click"), "no chat line for the blocked click")
printed = {}
local nBox = #boxSteps
check(BA:Arm(false) == nil and BA:Queue().items[1].status == "sent" and #boxSteps == nBox + 1
      and lastBox().item.name == "Bob", "typed: the click arms nothing and shows the box on Bob again")
check(#printed == 0, "and says nothing in chat")
-- A block after the click is over (nothing armed) never puts a sent member back.
BA:OnBlocked("MACRO_ACTION_BLOCKED", "GuildPromote")
check(BA:Queue().items[1].status == "sent", "a member already sent is never put back")
-- The copy box's member waits as long as the officer takes to type it.
CLOCK = CLOCK + 20
for _, fn in ipairs(timers) do fn() end
timers = {}
check(BA:Queue().items[1].status == "sent", "the box's member is never 'not confirmed' while the box shows it")
-- Closed by hand: no change in the roster for a while then reads "not confirmed".
BA:HideBox()
check(lastBox() == false and not BA:BoxOpen(), "closing the box hides it")
CLOCK = CLOCK + 20
BA:Confirm()
check(BA:Queue().items[1].status == "unconfirmed", "no change seen in the roster: not confirmed, check it")
check(BA:Arm(false) == nil and lastBox().item.name == "Bob" and BA:Counts().sent == 1,
      "Next opens the box again on the same member, nobody new is sent")
printed = {}
roster[2][2] = 3
BA:Confirm()
check(BA:Queue().items[1].status == "done", "the roster shows it: done")
check(lastBox() == false and not BA:BoxOpen() and said("Bulk actions done: 1 done, 0 waiting for the roster, 0 skipped."),
      "the queue through: the box goes and the one summary line is said")
check(#printed == 1, "and nothing else in chat")
GuildOS.State.bulk.typed = nil

-- The rules are checked again before each click: who logged in since is no longer 30 days offline.
setRoster({ { "Arthas", 1, 60, true }, { "Bob", 4, 60, false, 45 }, { "Cid", 4, 60, false, 50 } })
BA:Start({ days = 30 }, "remove", true)
roster[3][4] = true   -- Cid logs in
check(BA:Arm(false) == "/gremove Bob" and BA:Queue().items[1].status == "skipped" and BA:Queue().items[1].why == "rules",
      "who no longer meets the rules is skipped, the click goes to the next")
BA:AfterClick(false)

-- The removal's confirmation queues exactly the list it showed.
local shown = BA:Preview({ days = 30 }, "remove")
roster[#roster + 1] = { "Dan", 4, 60, false, 90 }
check(BA:Start({ days = 30 }, "remove", true, shown) and #BA:Queue().items == #shown,
      "the queue is the list the dialog showed, not one made again")
BA:Stop()

-- WoW: Forever: a surname goes as the roster spells it, space kept (measured in game 2026-12-06: `/gdemote First
-- Last` from a secure button demoted; the hyphen is ignored by the server there).
GuildOS.Client.game, GuildOS.Client.isAnniversary, GuildOS.Client.has.surnames = "FOREVER", false, true
check(Compat.GuildRankCommand("promote", "Chehul Druida") == "/gpromote Chehul Druida", "a Forever surname keeps its space")
check(Compat.GuildRankCommand("demote", "Chehul-Druida") == "/gdegradar Chehul Druida"
      and Compat.GuildRankCommand("remove", "Chehul Druida-Realm") == "/gremove Chehul Druida",
      "a chat spelling and a realm suffix go back to the roster's name")
check(Compat.GuildRankCommand("promote", "Bob") == "/gpromote Bob", "a name without a surname as it is")
check(Compat.GuildRankCommand("promote", "Ana Lima Costa") == nil and Compat.GuildRankCommand("promote", "  ") == nil,
      "more than one space, or nothing at all, writes no line")
check(Compat.GuildRankCommand("promote", "Chehul;Druida") == nil and Compat.GuildRankCommand("promote", "a/b") == nil,
      "a ; or a / never reaches the line")
-- /ginvite stays typed on Forever (#256); the rank commands run from the secure button there.
check(Compat.SecureGuildMacro("invite") == false and Compat.SecureGuildMacro("promote") and Compat.SecureGuildMacro("demote")
      and Compat.SecureGuildMacro("remove"), "Forever: the rank lines on the button, /ginvite never")
check(Compat.GuildRankCommand("invite", "Bob") == nil, "the bulk line is never a /ginvite")
printed = {}
check(Compat.GuildInvite("Bob") == false and said("/ginvite Bob"), "a guild invite on Forever is shown to type")
check(Compat.SecureGuildBatch(), "Forever: several members a press")

-- ── Forever: the secure button, batched ──
-- Each press: as many members as fit in one macrotext (255), one line each, one rank step per member.
local longRoster = { { "Arthas", 1, 60, true } }
for i = 1, 20 do
  longRoster[#longRoster + 1] = { string.format("Membro%02d Sobrenomelongo", i), 3, 60, false, 40 + i }
end
setRoster(longRoster)
printed, boxSteps = {}, {}
check(confirmedStart({ days = 30 }, "demote") and not BA:Typed() and #boxSteps == 0, "Forever: a queue starts on the button, no box")
check(BA:HotkeyWanted() == "F8", "the key for Next is F8 while the queue waits")
local text = BA:Arm(false)
local nLines = 0
for _ in text:gmatch("[^\n]+") do nLines = nLines + 1 end
local lineLen = #"/gdegradar Membro01 Sobrenomelongo"
check(#text <= 255 and nLines == math.floor((255 + 1) / (lineLen + 1)) and nLines > 1,
      "one press packs as many lines as fit in 255 characters (" .. nLines .. ")")
check(text:find("/gdegradar Membro20 Sobrenomelongo", 1, true) == 1, "longest offline first, the surname with its space")
BA:AfterClick(false)
q = BA:Queue()
check(BA:Counts().sent == nLines and q.items[nLines + 1].status == "pending", "the press sent exactly those members")
local second = BA:Arm(false)
check(second and not second:find("Membro20", 1, true) and select(2, second:gsub("\n", "")) + 1 <= nLines,
      "the next press takes the next members, never one still waiting for the roster")
BA:AfterClick(false)
-- The roster shows the first press's members demoted: done.
for i = 2, #roster do if roster[i][1]:find("Membro2") or roster[i][1]:find("Membro1[3-9]") then roster[i][2] = 4 end end
BA:Confirm()
check(BA:Counts().done >= nLines, "members advance as the roster confirms")
BA:Stop()
check(BA:HotkeyWanted() == nil, "no key once the queue stops")
-- One step per member per press: the same member twice in a queue goes once a press.
setRoster({ { "Arthas", 1, 60, true }, { "Chehul Druida", 3, 60, false, 40 }, { "Bob", 3, 60, false, 45 } })
local twice = BA:ListFor({ key("Chehul Druida"), key("Bob") })
twice[#twice + 1] = twice[2]
check(BA:Start({ days = 30 }, "demote", true, twice) and #BA:Queue().items == 3, "a list with Chehul Druida twice")
text = BA:Arm(false)
check(text == "/gdegradar Bob\n/gdegradar Chehul Druida", "one press: each member once (" .. tostring(text) .. ")")
BA:AfterClick(false)
BA:Stop()
-- Toward a rank two steps away: one step a press, the next only once the roster shows the first.
setRoster({ { "Arthas", 1, 60, true }, { "Chehul Druida", 2, 60, false, 40 } })
check(BA:StartOne("demote", key("Chehul Druida"), 4), "Chehul Druida toward the last rank")
check(BA:Arm(false) == "/gdegradar Chehul Druida", "the first press: one step")
BA:AfterClick(false)
check(BA:Arm(false) == nil, "no second line for the same member before the roster shows the first")
roster[2][2] = 3
BA:Confirm()
check(BA:Arm(false) == "/gdegradar Chehul Druida", "the roster shows it: the next press takes the next step")
BA:AfterClick(false)
BA:Stop()
-- A block raised while a batched press runs: nobody of the press is marked sent, the copy box takes over.
setRoster(longRoster)
for i = 2, #roster do roster[i][2] = 3 end
confirmedStart({ days = 30 }, "demote")
printed, boxSteps = {}, {}
check(BA:Arm(false):find("\n", 1, true), "a batched press armed")
BA:OnBlocked("MACRO_ACTION_BLOCKED", "C_GuildInfo.Demote")
BA:AfterClick(false)
check(BA:Typed() and lastBox() and lastBox().item.name == "Membro20 Sobrenomelongo"
      and lastBox().line == "/gdegradar Membro20 Sobrenomelongo" and BA:Counts().sent == 1,
      "blocked: typed mode, the copy box on the first member, the rest still pending")
check(not said("Sent "), "no 'sent' line for the blocked press")
check(BA:HotkeyWanted() == nil, "no key while the copy box is the way")
BA:Stop()
SLASH_GUILD_DEMOTE1 = nil

-- ── Forever: an officer's "OK" on a trial never promotes a batch (hotfix, ADR-0066) ──
-- Reported on WoW: Forever: an "OK" on a trial, then one press, promoted 7 members; again, 10 others. Every queue
-- packed as many members as fit in one press, the key (F8) clicked Next anywhere while one waited, and the trial's
-- "Queue promotion" left a list queued earlier running. Now only a queue the officer started in the Bulk panel,
-- after the confirmation that lists who, takes several a press or the key; every other one is one member a press.
do
  GuildOS.Client.game, GuildOS.Client.has.surnames = "FOREVER", true
  GuildOS.State.bulk.typed = nil   -- the button runs the lines (no block seen)
  local many = { { "Arthas", 1, 60, true } }
  for i = 1, 12 do many[#many + 1] = { string.format("Recruta%02d", i), 4, 60, false, 40 + i } end
  many[#many + 1] = { "Trialzinho", 4, 60, false, 1 }
  setRoster(many)
  local function lines(t) local n = 0; for _ in (t or ""):gmatch("[^\n]+") do n = n + 1 end; return n end
  -- A list queued earlier from a screen (a preset, Suggestions, a popup), still waiting.
  local keys = {}
  for i = 1, 12 do keys[i] = key(string.format("Recruta%02d", i)) end
  check(BA:StartList("promote", BA:ListFor(keys)) and #BA:Queue().items == 12, "a list of 12 queued from a screen")
  -- The queue a preset's Apply starts (Officers' Room > Presets, #1393, ModPresets:ApplyPreset): this list queue.
  check(not BA:Queue().explicit and BA:HotkeyWanted() == nil, "a screen's list (a preset's Apply): no key for Next")
  check(BA:HotkeyWanted() == nil, "a queue not set up in the Bulk panel arms no key (F8)")
  -- The trial's popup: "Queue promotion" (TrialTracker's OnAccept) while that list waits.
  printed = {}
  local before = BA:Queue()
  check(not BA:StartOneAndSay("promote", key("Trialzinho"), nil, "Trialzinho") and BA:Queue() == before
        and #before.items == 12 and before.items[1].status == "pending",
        "the trial's OK neither replaces nor runs the waiting list")
  check(said("Trialzinho") and said("not queued"), "and says the trial was not queued, and why")
  -- The next press of that list: one member, never a batch.
  local t = BA:Arm(false)
  check(lines(t) == 1, "a list from a screen is one member a press (" .. lines(t) .. " lines)")
  BA:AfterClick(false)
  check(BA:Counts().sent == 1, "exactly one sent")
  BA:Stop()
  -- The trial's popup with nothing running: that member alone, one line, no key.
  check(BA:StartOneAndSay("promote", key("Trialzinho"), nil, "Trialzinho") and #BA:Queue().items == 1,
        "the trial's OK queues that member alone")
  check(BA:HotkeyWanted() == nil, "a popup's queue arms no key")
  check(BA:Arm(false) == "/gpromote Trialzinho", "its press promotes the trial alone")
  printed = {}
  BA:AfterClick(false)
  check(said("Trialzinho") and said("/gdemote Trialzinho"), "after the press: who, and the line that undoes it")
  BA:Stop()
  -- The Bulk panel's own queue, confirmed with its list: several a press, and the key.
  local shownList = BA:Preview({ days = 30 }, "promote")
  check(BA:Start({ days = 30 }, "promote", true, shownList) and BA:HotkeyWanted() == "F8",
        "the panel's confirmed queue: the key for Next")
  t = BA:Arm(false)
  check(lines(t) > 1, "the panel's confirmed queue packs several a press")
  printed = {}
  BA:AfterClick(false)
  check(said("/gpromote Trialzinho") or said("/gpromote Recruta"), "the chat lists every member of the press")
  check(said("/gdemote Recruta12") or said("/gdemote Trialzinho"), "and the demote lines that undo it")
  BA:Stop()
  -- Unconfirmed (a command, a screen without the list): one a press.
  check(BA:Start({ days = 30 }, "promote") and lines(BA:Arm(false)) == 1 and BA:HotkeyWanted() == nil,
        "a queue started without the panel's confirmation: one a press, no key")
  BA:AfterClick(false)
  BA:Stop()
  -- No popup's OK or Enter reaches the secure button: the dialogs bind no key and never click it. Enter on a
  -- dialog (issue #596) is read by the dialog alone and only answers it (acceptDialog): it binds nothing.
  local helpers = io.open(ADDON .. "/UI/Helpers.lua"):read("*a")
  local dlg = helpers:match("local function newDialog.-\nend\n") or ""
  local keys = dlg:match('SetScript%("OnKeyDown".-\n    end%)') or ""
  check(dlg ~= "" and keys ~= "" and not dlg:find("GuildOSBulkNext", 1, true) and not dlg:find("Binding", 1, true)
        and not keys:find("Click", 1, true), "the addon's dialogs bind no key and never reach Next")
  for _, f in ipairs({ "Modules/TrialTracker.lua", "UI/ManagementPanel.lua", "Modules/ModPresets.lua", "UI/Helpers.lua" }) do
    local src = io.open(ADDON .. "/" .. f):read("*a")
    check(not src:find(":Click(", 1, true) and not src:find("GuildOSBulkNext", 1, true),
          f .. " never clicks the secure Next button")
  end
end
GuildOS.State.bulk.typed = true   -- back to the copy box the next section starts from

-- The copy box (ADR-0046), the fallback once a click was blocked: from Start, one member at a time, never a chat
-- line per step, on to the next by itself when the roster shows the change; Skip, Stop, Retry and /gos bulk next
-- drive the same box.
setRoster({ { "Arthas", 1, 60, true }, { "Bob", 4, 60, false, 45 }, { "Chehul Druida", 4, 60, false, 40 } })
printed, boxSteps = {}, {}
check(BA:Start({ days = 30 }, "promote"), "Forever: a queue starts")
local st = lastBox()
check(st and st.item.name == "Bob" and st.line == "/gpromote Bob" and st.action == "promote" and st.actionText == "Promote"
      and st.pos == 1 and st.total == 2, "the box opens at once on the first member: name, action, 1 of 2, the line")
check(BA:Queue().items[1].status == "sent" and BA:Focus() == BA:Queue().items[1], "the box's member is the one acted on")
check(#printed == 0, "no chat line when the queue starts or a step shows")
check(BA:NextLabel() == "Promote Bob", "Next names the box's member")
local p1, p2 = BA:Progress()
check(p1 == 1 and p2 == 2, "the panel reads 1 of 2")
CLOCK = CLOCK + 30
for _, fn in ipairs(timers) do fn() end
timers = {}
check(BA:Queue().items[1].status == "sent" and lastBox().item.name == "Bob", "the box waits for the officer, however long")
-- The roster shows Bob promoted: the box goes on to the next member by itself, line selected again.
roster[2][2] = 3
BA:Confirm()
st = lastBox()
check(BA:Queue().items[1].status == "done" and st and st.item.fullName == "Chehul Druida"
      and st.line == "/gpromote Chehul Druida" and st.pos == 2, "done: the box moves to the next, the surname with its space")
check(#printed == 0, "still no chat line")
-- /gos bulk next and Next show the same member again, never the one after.
BA:Command("next")
check(lastBox().item.fullName == "Chehul Druida" and BA:Counts().sent == 1, "/gos bulk next shows the box again")
-- Skip: the member is skipped, the queue is through, the box goes, the one summary.
check(BA:Skip() and BA:Queue().items[2].status == "skipped" and BA:Queue().items[2].why == "you", "Skip passes over the box's member")
check(lastBox() == false and said("Bulk actions done: 1 done, 0 waiting for the roster, 1 skipped.") and #printed == 1,
      "the queue through: the box hides and the summary is the one chat line")
-- Stop from the box: the summary, the queue dropped, the box hidden.
roster[2][2] = 4
printed = {}
BA:Start({ days = 30 }, "promote")
BA:StopBox()
check(BA:Queue() == nil and lastBox() == false and said("Bulk actions done: 0 done, 1 waiting for the roster, 0 skipped."),
      "Stop: the summary, and the queue is dropped")
-- Closed by hand, the member never typed: not confirmed after the wait; Retry puts them back and the box takes them.
BA:Start({ days = 30, rank = 4 }, "promote")
BA:HideBox()
CLOCK = CLOCK + 16
BA:Confirm()
check(BA:Queue().items[1].status == "unconfirmed" and BA:Current() == BA:Queue().items[2], "unconfirmed after the wait")
boxSteps = {}
check(BA:RetryUnconfirmed() == 1 and lastBox() and lastBox().item == BA:Queue().items[1] and BA:Queue().items[1].status == "sent",
      "Retry puts the member back, and the box opens on them")
BA:Command("retry")
check(BA:Queue().items[1].status == "sent", "a member in the box is not retried")
-- Never the protected call (the stubs raise), and no line for a name that could carry a second command.
check(Compat.GuildRankCommand("promote", "Chehul;Druida") == nil, "a ; never reaches the line")
BA:Stop()
GuildOS.State.bulk.typed = nil
GuildOS.Client.game, GuildOS.Client.isAnniversary, GuildOS.Client.has.surnames = "ANNIVERSARY", true, false
roster[2][2] = 4
check(not Compat.SecureGuildBatch() and Compat.SecureGuildMacro("invite"), "elsewhere one member a press, as before")

-- Elsewhere a typed command only says who is next: it may not run the game's command.
BA:Start({ days = 30 }, "promote")
printed = {}
BA:Command("next")
check(BA:Queue().items[1].status == "pending" and said("/click GuildOSBulkNext"), "/gos bulk next names the macro and acts on nobody")
check(BA:Skip() and BA:Queue().items[1].why == "you", "skip passes over the member")
BA:Command("stop")
check(BA:Queue() == nil, "stop drops the queue")

-- The key-down option: with it, the button listens to press and release and exactly one arms the line; the macro
-- says it is a press when the option is on. Without it, the release acts.
local keyDown = "1"
function GetCVar(name) return name == "ActionButtonUseKeyDown" and keyDown or nil end
local registered
local fakeButton = { RegisterForClicks = function(_, ...) registered = { ... } end }
Compat.SecureClicks(fakeButton)
check(#registered == 2, "with the option, press and release are both registered")
check(Compat.SecureClickActs(true) and not Compat.SecureClickActs(false), "key-down on: the press arms, the release does not")
check(Compat.ClickMacro("GuildOSBulkNext") == "/click GuildOSBulkNext LeftButton 1", "and the macro presses")
keyDown = "0"
check(Compat.SecureClickActs(false) and not Compat.SecureClickActs(true), "key-down off: the release arms, the press does not")
check(Compat.ClickMacro("GuildOSBulkNext") == "/click GuildOSBulkNext", "and the macro is a plain /click")
GetCVar = nil
Compat.SecureClicks(fakeButton)
check(#registered == 1 and Compat.SecureClickActs(false) and not Compat.SecureClickActs(true), "without the option: the release")

-- Retail keeps the realm, and a member is found by the whole name: Bob-A gone while Bob-B stays is gone.
GuildOS.Client.isRetail = true
check(Compat.GuildRankCommand("promote", "Bob-Azralon") == "/gpromote Bob-Azralon", "retail keeps the realm")
setRoster({ { "Arthas", 1, 60, true }, { "Bob-Azralon", 4, 60, false, 45 }, { "Bob-Gallywix", 3, 60, false, 45 } })
BA:Start({ days = 30, rank = 4 }, "promote")
check(#BA:Queue().items == 1 and BA:Queue().items[1].fullName == "Bob-Azralon", "the queue holds Bob-Azralon")
table.remove(roster, 2)
check(BA:Arm(false) == nil and BA:Queue().items[1].why == "left", "Bob-Azralon left: Bob-Gallywix does not stand in for him")
GuildOS.Client.isRetail = false

-- One member from the roster's menu, Ranks, Inactivity, Suggestions or Discipline (audit M11): a queue of one, run by
-- one click of Next, never the protected call and never the game's panel.
local GM = GuildOS.GuildManager
setRoster({ { "Arthas", 1, 60, true }, { "Bob", 4, 60, false, 45 }, { "Cid", 3, 60, false, 2 }, { "Dee", 2, 60, true } })
printed = {}
check(GM:Promote("Bob") and BA:Queue() and #BA:Queue().items == 1 and BA:Queue().items[1].fullName == "Bob"
  and BA:Queue().action == "promote", "Promote queues that one member")
check(BA:Arm(false) == "/gpromote Bob", "and the click runs the game's /gpromote for them")
BA:AfterClick(false)
check(not GM:Demote("Cid") and said("still running"), "a queue still waiting for the roster is never replaced")
roster[2][2] = 3
BA:Confirm()
check(BA:Queue().items[1].status == "done", "the roster shows it: done")
check(GM:Kick("Cid") and BA:Queue().action == "remove" and BA:Arm(false) == "/gremove Cid", "Remove queues the removal")
BA:AfterClick(false)
BA:Stop()
printed = {}
check(not GM:Promote("Nobody") and said("Nobody is not in the guild roster."), "somebody not on the roster: said so")
check(not GM:Promote("Dee") and said("Your guild rank may not do this to Dee."), "a promotion up to one's own rank is refused")
-- Toward a rank, one step per click (Discipline's rank step).
check(GM:QueueRankAction("demote", "Cid", nil, 4) and BA:Queue().target == 4 and BA:Arm(false) == Compat.GuildRankCommand("demote", "Cid"),
  "toward a rank: a demotion step")
BA:AfterClick(false)
BA:Stop()
check(not GM:QueueRankAction("demote", "Bob", nil, 3) and said("Bob is already at that rank."), "already there: said so")
local menuSrc = assert(io.open(ADDON .. "/UI/RosterFrame.lua", "rb")):read("*a")
check(not menuSrc:find("SETRANK", 1, true) and not menuSrc:find("ConfirmSetRank", 1, true), "the Set Rank submenu is gone")
local gmSrc = assert(io.open(ADDON .. "/Modules/GuildManager.lua", "rb")):read("*a")
check(not gmSrc:find("function GuildManager:SetRank", 1, true), "and so is SetRank, whose rank choice was thrown away")

-- ── Time in rank and in the guild, the player's alts (specs/salao/manutencao-roster.md) ──
local rr = BA.Rules({ rankDaysMin = "60", tenureDaysMin = "365", countAlts = true })
check(rr.rankDaysMin == 60 and rr.tenureDaysMin == 365 and rr.countAlts and BA.HasRule(rr), "days in rank and in the guild are rules")
check(BA.Rules({ rankDaysMin = "0", tenureDaysMin = "abc" }).rankDaysMin == nil and not BA.HasRule(BA.Rules({ countAlts = true })),
  "nothing set is none; counting alts alone picks nobody")
check(BA.Meets({ rankDays = 60, tenureDays = 400 }, rr) and not BA.Meets({ rankDays = 59, tenureDays = 400 }, rr)
  and not BA.Meets({ rankDays = 60 }, rr), "both must hold; an unknown time meets neither")
local byDays = BA.Rules({ days = 30, countAlts = true })
check(not BA.Meets({ daysOffline = 45, playerDays = 3 }, byDays) and BA.Meets({ daysOffline = 45, playerDays = 31 }, byDays)
  and BA.Meets({ daysOffline = 45 }, byDays) and BA.Meets({ daysOffline = 45, playerDays = 3 }, BA.Rules({ days = 30 })),
  "counting the alts, a character whose alt was seen within the days is kept; without, it is not")

-- ── Seen lately, several ranks, mains or alts, the attendance of the last days ──
do
  local rl = BA.Rules({ seenDays = "7", ranks = { 4, 3, 3, -1, "x" }, who = "alt" })
  check(rl.seenDays == 7 and rl.ranks[3] and rl.ranks[4] and not rl.ranks[-1] and rl.who == "alt" and BA.HasRule(rl),
    "seen within, several ranks and mains or alts are rules")
  local none = BA.Rules({ seenDays = "0", ranks = {}, who = "any", recentDays = "28", recentRaids = "4", target = 2 })
  check(none.seenDays == nil and none.ranks == nil and none.who == nil and not BA.HasRule(none),
    "nothing chosen is no rule; how the attendance is counted, or where to move to, picks nobody alone")
  local seen = BA.Rules({ seenDays = 7 })
  check(BA.Meets({ daysOffline = 7 }, seen) and BA.Meets({ online = true }, seen) and not BA.Meets({ daysOffline = 8 }, seen)
    and not BA.Meets({}, seen), "seen in the last 7 days: today counts, 8 days does not, unknown does not")
  local seenAlts = BA.Rules({ seenDays = 7, countAlts = true })
  check(BA.Meets({ daysOffline = 40, playerDays = 2 }, seenAlts) and not BA.Meets({ daysOffline = 40, playerDays = 2 }, seen),
    "counting the alts, one seen lately is the player seen lately")
  local two = BA.Rules({ ranks = { 3, 4 } })
  check(BA.Meets({ rankIndex = 3 }, two) and BA.Meets({ rankIndex = 4 }, two) and not BA.Meets({ rankIndex = 2 }, two), "any of the ranks")
  local mains, alts = BA.Rules({ who = "main" }), BA.Rules({ who = "alt" })
  local m1, a1, solo = { key = "m", group = "m" }, { key = "a", group = "m" }, { key = "s" }
  check(BA.Meets(m1, mains) and BA.Meets(solo, mains) and not BA.Meets(a1, mains) and BA.Meets(a1, alts)
    and not BA.Meets(m1, alts) and not BA.Meets(solo, alts), "a main is a group's main or a character with no alts linked")
  local late = BA.Rules({ attMin = 50, recentDays = 28, recentRaids = 4 })
  check(BA.Meets({ attendance = 10, recent = 50, recentTotal = 4 }, late) and not BA.Meets({ attendance = 90, recent = 49, recentTotal = 8 }, late)
    and not BA.Meets({ attendance = 90, recent = 100, recentTotal = 3 }, late) and not BA.Meets({ attendance = 90 }, late),
    "over the last days: that attendance and not the overall one, and nobody with fewer raids to judge by")
end

-- ── The attendance of the last days (Modules/RaidTracker.lua, pure) ──
do
  dofile(ADDON .. "/Modules/RaidTracker.lua")
  local RT, D = GuildOS.RaidTracker, 86400
  local real = RT.IsProgressionNight
  RT.IsProgressionNight = function(_, s) return s.big ~= false end
  local function night(ago, core, who, more)
    local t = { startTime = NOW - ago * D, endTime = NOW - ago * D + 7200, groupTag = core, isGuildRaid = true, players = {} }
    for _, k in ipairs(who) do t.players[k] = {} end
    for k, v in pairs(more or {}) do t[k] = v end
    return t
  end
  local nights = RT:NightsOf({
    night(2, "Red", { "Ana", "Bia" }), night(9, "Red", { "Ana" }), night(16, "Red", { "Bia" }), night(40, "Red", { "Bia" }),
    night(3, "Blue", { "Caio" }), night(4, "Red", { "Pug" }, { isGuildRaid = false }), night(5, "Red", { "Few" }, { big = false }),
    night(2, "Red", { "Late" }, { startTime = NOW - 2 * D + 9000, endTime = NOW - 2 * D + 9900 }),   -- the same evening, a second raid
  }, NOW - 28 * D, NOW)
  check(#nights == 4, "guild nights of the last 28 days that count, two raids of one evening once: " .. #nights)
  local pct, total = RT.NightsAttendance({ "Ana" }, nights)
  check(total == 3 and math.floor(pct) == 66, "two of the three nights of her own core; the other core's night is not one she missed")
  pct, total = RT.NightsAttendance({ "Late" }, nights)
  check(total == 3 and math.floor(pct) == 33, "the second raid of an evening is that evening")
  pct, total = RT.NightsAttendance({ "Ana", "Bia" }, nights)
  check(total == 3 and pct == 100, "the player's characters together")
  pct, total = RT.NightsAttendance({ "Gone" }, nights, "Red")
  check(pct == 0 and total == 3, "a raider of the core who came to none")
  check(RT.NightsAttendance({ "Gone" }, nights) == nil, "somebody of no core is not judged")
  pct, total = RT.NightsAttendance({ "Ana" }, nights, nil, function(at) return at < NOW - 10 * D end)
  check(pct == 100 and total == 2, "a night missed while away is left out")
  pct, total = RT.NightsAttendance({ "Ana" }, nights, nil, function() return true end)
  check(pct == 100 and total == 2, "and one attended while away counts")
  -- Who joined halfway: the nights before that were not theirs to come to.
  GuildOS.db.raidTracker = { sessions = { night(2, "Red", { "Ana", "New" }), night(9, "Red", { "Ana" }), night(16, "Red", { "Ana" }), night(23, "Red", { "Ana" }) } }
  local joined = { New = NOW - 5 * D, Ana = NOW - 400 * D }
  local keepMH = GuildOS.MemberHistory
  GuildOS.MemberHistory = { JoinedAt = function(_, k) return joined[k] end }
  local last = RT:RecentNights(28, NOW)
  pct, total = RT:RecentAttendance({ "New" }, last)
  check(pct == 100 and total == 1, "joined 5 days ago: judged by the one night since, not by four")
  pct, total = RT:RecentAttendance({ "New", "Ana" }, last)
  check(pct == 100 and total == 4, "an alt that joined late: the player was there before")
  pct, total = RT:RecentAttendance({ "New", "Who" }, last)
  check(math.floor(pct) == 25 and total == 4, "a character of unknown join was there before GuildOS: every night counts")
  -- One look at the queue reads a frame's attendance once, however many members it checks.
  local asked, keepRA = 0, RT.RecentAttendance
  RT.RecentAttendance = function(...) asked = asked + 1; return keepRA(...) end
  setRoster({ { "Arthas", 1, 60, true }, { "Ana", 4, 60, true }, { "New", 4, 60, true } })
  for _, s in ipairs(GuildOS.db.raidTracker.sessions) do
    local by = {}
    for k in pairs(s.players) do by[key(k)] = {} end
    s.players = by
  end
  joined = { [key("New")] = joined.New, [key("Ana")] = joined.Ana }
  local rec = { attMin = 50, recentDays = 28 }
  local l = BA:Preview(rec, "promote")
  check(#l == 2 and asked == 3, "each member's once: " .. #l .. " " .. asked)
  confirmedStart(rec, "promote", l)
  BA:Current(); BA:Current()
  check(asked == 3, "looked at again in the same frame, not counted again: " .. asked)
  CLOCK = CLOCK + 1
  BA:Current()
  check(asked == 6, "in a later one it is")
  BA:Stop()
  RT.RecentAttendance, GuildOS.MemberHistory = keepRA, keepMH
  RT.IsProgressionNight = real
  GuildOS.RaidTracker = nil
end

-- ── To a chosen rank (#732): one step a press, until each is there ──
do
  setRoster({ { "Arthas", 1, 60, true }, { "Bob", 2, 60, false, 45 }, { "Cid", 3, 60, false, 50 }, { "Dan", 4, 60, false, 60 } })
  local l = BA:Preview({ days = 30, target = 4 }, "demote")
  check(#l == 2 and l[1].name == "Cid" and l[2].name == "Bob", "only who is still above that rank")
  l = BA:Preview({ days = 30, target = 3 }, "demote")
  check(#l == 1 and l[1].name == "Bob", "who is at it already is not moved past it")
  l = BA:Preview({ days = 30, target = 1 }, "promote")
  check(#l == 0, "never to one's own rank")
  l = BA:Preview({ days = 30, target = 2 }, "promote")
  check(#l == 2 and l[1].name == "Dan" and l[2].name == "Cid", "a promotion up to that rank")
  check(#BA:Preview({ days = 30, target = 2 }, "remove") == 3, "a removal has no rank to go to")
  confirmedStart({ days = 30, target = 4, rank = 2 }, "demote")
  local qq = BA:Queue()
  check(#qq.items == 1 and BA:Arm(false) == "/gdemote Bob", "Bob, one step")
  BA:AfterClick(false)
  roster[2][2] = 3
  BA:Confirm()
  check(#qq.items == 2 and qq.items[1].status == "done" and qq.items[2].status == "pending" and qq.items[2].rankIndex == 3,
    "one step on and not there: queued again, though his rank is no longer the rule's")
  check(BA:Current() == qq.items[2], "and he is next")
  roster[2][4] = true   -- he logs in halfway
  check(BA:Current() == nil and qq.items[2].status == "skipped" and qq.items[2].why == "rules",
    "seen since: he stays where he is, as before any other press")
  roster[2][4] = false
  confirmedStart({ days = 30, target = 4, rank = 3 }, "demote")
  BA:Arm(false); BA:AfterClick(false)
  for i = 2, 3 do roster[i][2] = 4 end
  BA:Confirm()
  check(BA:Current() == nil and BA:Counts().pending == 0, "at the rank: done, not queued again")
  BA:Stop()
end

-- ── The Next button docks whenever the tab refreshes (Discord, thanks Wasabi) ──
-- Built in combat (or after a load in combat), the panel docked it only at a later combat edge; if none came, Next
-- was missing. UI/BulkPanel.lua's file level, under its own stubs: the button made lazily out of combat, docked by
-- Dock (what the panel's refresh and OnShow call), never in combat.
do
  local keepCF, keepUI = CreateFrame, GuildOS.UI
  local events = {}
  local function obj()
    local o = { shown = true, points = {} }
    function o:RegisterEvent(e) events[e] = self end
    function o:SetScript(k, fn) self[k] = fn end
    function o:Hide() self.shown = false end
    function o:Show() self.shown = true end
    function o:SetParent(p) self.parent = p end
    function o:ClearAllPoints() self.points = {} end
    function o:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function o:SetAttribute() end
    function o:RegisterForClicks() end
    return o
  end
  CreateFrame = function() return obj() end
  UIParent = UIParent or obj()
  local made = 0
  GuildOS.UI = { CreateButton = function() made = made + 1; local b = obj(); b.label = { SetText = function() end }; return b end,
    SetButtonVariant = function() end }
  GuildOS.Dialogs = GuildOS.Dialogs or {}
  combat = true
  dofile(ADDON .. "/UI/BulkPanel.lua")
  local BN = GuildOS.BulkNext
  check(BN and BN.Button() == nil and made == 0, "loaded in combat: no secure button yet")
  -- A question a preset opens by itself (ADR-0070): Enter stays the game's, and a removal is still the danger one.
  local byHand, byItself = GuildOS.Dialogs.GUILDOS_BULK_REMOVE, GuildOS.Dialogs.GUILDOS_BULK_ASK
  check(byItself.noEnter and not byHand.noEnter and byItself.danger({ action = "remove" }) and byItself.OnAccept == byHand.OnAccept,
    "the one that opens by itself does not take Enter")
  local slot = obj()
  BN.SetSlot(slot)
  BN.Dock()
  check(BN.Button() == nil, "and none made or docked while the fight lasts")
  combat = false
  BN.Dock()   -- the tab's next refresh or OnShow, with no combat edge in between
  local b = BN.Button()
  check(b and made == 1 and b.parent == slot and b.shown and b.points[1] and b.points[1][2] == slot,
    "out of combat, the tab's refresh makes it and docks it in its slot")
  BN.Dock()
  check(made == 1, "made once")
  -- The Presets screen runs a preset's queue in place (#1393): it borrows the same button, then gives it back.
  local presetSlot = obj()
  BN.Borrow(presetSlot)
  check(b.parent == presetSlot and b.shown and BN.Borrowed() == presetSlot and made == 1,
    "a preset's runner docks the one secure Next in its own slot")
  BN.Release(obj())
  check(b.parent == presetSlot, "a release by another slot changes nothing")
  BN.Release(presetSlot)
  check(b.parent == slot and BN.Borrowed() == nil, "released: back in the Bulk panel's slot")
  events.PLAYER_REGEN_DISABLED.OnEvent(nil, "PLAYER_REGEN_DISABLED")
  check(not b.shown and b.parent ~= slot, "combat starts: it leaves the window")
  events.PLAYER_REGEN_ENABLED.OnEvent(nil, "PLAYER_REGEN_ENABLED")
  check(b.shown and b.parent == slot, "combat ends: back in its slot")
  -- The key for Next: an override binding on the panel's own frame while a queue waits, out of combat only.
  local overrides = {}
  SetOverrideBindingClick = function(owner, prio, k, btn, mouse)
    check(not combat, "never bound in combat")
    overrides[k] = { owner = owner, prio = prio, btn = btn, mouse = mouse }
  end
  ClearOverrideBindings = function(owner)
    check(not combat, "never cleared in combat")
    for k, o in pairs(overrides) do if o.owner == owner then overrides[k] = nil end end
  end
  local keepGame, keepSur = GuildOS.Client.game, GuildOS.Client.has.surnames
  GuildOS.Client.game, GuildOS.Client.has.surnames = "FOREVER", true
  setRoster({ { "Arthas", 1, 60, true }, { "Bob", 4, 60, false, 45 }, { "Cid", 4, 60, false, 50 } })
  confirmedStart({ days = 30 }, "promote")
  local o = overrides.F8
  check(o and o.btn == "GuildOSBulkNext" and o.mouse == "LeftButton" and o.prio == true and o.owner ~= b
        and BN.BoundKey() == "F8", "a queue waits: F8 clicks Next (an override on the panel's own frame)")
  events.PLAYER_REGEN_DISABLED.OnEvent(nil, "PLAYER_REGEN_DISABLED")
  check(overrides.F8 == nil and BN.BoundKey() == nil, "combat starts: the key is dropped before the lockdown")
  combat = true
  BA:Refresh()
  check(overrides.F8 == nil, "nothing bound during the fight")
  combat = false
  events.PLAYER_REGEN_ENABLED.OnEvent(nil, "PLAYER_REGEN_ENABLED")
  check(overrides.F8 ~= nil, "after the fight: bound again")
  BA:SetHotkey("F10")
  check(overrides.F8 == nil and overrides.F10 ~= nil, "another key chosen in the panel: that one")
  BA:SetHotkey(BA.HOTKEY_OFF)
  check(next(overrides) == nil, "off: no key")
  BA:SetHotkey("F8")
  BA:Arm(false); BA:AfterClick(false)
  check(BA:Counts().pending == 0 and overrides.F8 == nil, "every member sent: the key goes")
  confirmedStart({ days = 30 }, "promote")
  check(overrides.F8 ~= nil, "a new queue: back")
  BA:Stop()
  BA:StartOne("promote", key("Bob"))
  check(BA:Queue() and next(overrides) == nil, "a one-member queue (a popup's, a menu's): no key")
  BA:Stop()
  check(next(overrides) == nil, "Stop: the key goes")
  GuildOS.Client.game, GuildOS.Client.has.surnames = keepGame, keepSur
  local panelSrc = io.open(ADDON .. "/UI/BulkPanel.lua"):read("*a")
  check(panelSrc:find("refresh = function()\n        -- Docked at every refresh", 1, true)
    and panelSrc:find('panel:HookScript("OnShow", function() dock() end)', 1, true),
    "the panel docks it at every refresh and whenever it is shown")
  CreateFrame, GuildOS.UI = keepCF, keepUI
end

-- ── Marks on the game's own guild panel (opt-in; ADR-0046) ──
check(BA.MarkKind(nil, nil) == nil and BA.MarkKind({ status = "skipped" }, nil) == nil
      and BA.MarkKind({ status = "unconfirmed" }, nil) == nil and BA.MarkKind({ status = "done" }, nil) == "done",
      "a mark for pending, sent and done only")
local it = { status = "sent" }
check(BA.MarkKind(it, it) == "next" and BA.MarkKind(it, nil) == "sent", "the focused member is 'next'")
GuildOS.Client.game = "FOREVER"
GuildOS.State.bulk.typed = true   -- the copy box (a click was blocked): the marks are its companion
setRoster({ { "Arthas", 1, 60, true }, { "Bob", 4, 60, false, 45 }, { "Cid", 4, 60, false, 50 }, { "Dan", 4, 60, false, 40 } })
boxSteps = {}
BA:Start({ days = 30 }, "promote")
local marks, mAction = BA:Marks()
check(mAction == "promote" and marks.Cid == "next" and marks.Bob == "pending" and marks.Dan == "pending",
      "the box's member is next, the rest pending")
roster[3][2] = 3
BA:Confirm()
marks = BA:Marks()
check(marks.Cid == "done" and marks.Bob == "next" and lastBox().item.name == "Bob", "done and the next one, as the box moves on")
local byShort = BA.ByShort({ ["Bob-Realm"] = "next" })
check(byShort.Bob == "Bob-Realm", "by short name")
check(BA.RowMark(marks, BA.ByShort(marks), { [2] = "Bob" }, 2, nil) == "next", "a row by its roster index")
check(BA.RowMark(marks, BA.ByShort(marks), {}, nil, "Cid") == "done", "a row by the name it shows")
check(BA.RowMark({ ["Bob-Realm"] = "next" }, byShort, {}, nil, "Bob") == "next", "a short name shown finds the whole one")
check(BA.RowMark(marks, BA.ByShort(marks), {}, nil, "Zed") == nil and BA.RowMark(marks, {}, {}, nil, nil) == nil,
      "a row of somebody else, or with nothing to read, has no mark")
check(not BA:GuildMarksOn(), "the marks are off by default")

-- The two windows, loaded under stubs: the copy box draws the step; the marks read the game's panel and never write it.
do
  local keepCF, keepUI, keepKit, keepColors = CreateFrame, GuildOS.UI, GuildOS.Kit, GuildOS.Colors
  local keepAfter, keepRecord = GuildOS.Compat.After, GuildOS.RecordError
  local evts = {}
  local function obj()
    local o = { shown = false, points = {}, hooks = {}, scripts = {} }
    function o:RegisterEvent(e) evts[e] = self end
    function o:SetScript(k, fn) self.scripts[k] = fn end
    function o:HookScript(k, fn) self.hooks[k] = fn end
    function o:Hide() local was = self.shown; self.shown = false; if was and self.hooks.OnHide then self.hooks.OnHide(self) end end
    function o:Show() local was = self.shown; self.shown = true; if not was and self.hooks.OnShow then self.hooks.OnShow(self) end end
    function o:IsShown() return self.shown end
    function o:SetShown(v) if v then self:Show() else self:Hide() end end
    function o:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function o:ClearAllPoints() self.points = {} end
    function o:SetText(t) self.text = t end
    function o:GetText() return self.text end
    function o:SetTextColor(r, g, b) self.color = { r, g, b } end
    function o:SetFocus() self.focused = true end
    function o:HasFocus() return self.focused end
    function o:ClearFocus() self.focused = false end
    function o:HighlightText() self.highlighted = (self.highlighted or 0) + 1 end
    function o:CreateTexture() return obj() end
    for _, k in ipairs({ "SetSize", "EnableMouse", "SetFrameStrata", "SetAllPoints", "SetJustifyH", "SetWidth",
                         "SetWordWrap", "SetTexture", "SetHeight" }) do o[k] = function() end end
    return o
  end
  CreateFrame = function() return obj() end
  UIParent = UIParent or obj()
  local col = { r = 1, g = 1, b = 1 }
  GuildOS.Colors = setmetatable({}, { __index = function() return col end })
  GuildOS.UI = { SP = { META = 10, FIELD = 24, FIELD_GAP = 6, BODY = 12, PAD = 8 },
    CreateText = function() return obj() end, CreateInput = function() return obj() end,
    CreateButton = function() local b = obj(); b.label = obj(); return b end, SetButtonVariant = function() end }
  GuildOS.Kit = { HEADER_H = 30, PAD = 12, Float = function(_, _, o2) local f = obj(); f.body = obj(); f.onClose = o2.onClose; return f end }
  GuildOS.Compat.After = function(_, fn) fn() end
  GuildOS.ClassColors = GuildOS.ClassColors or {}
  dofile(ADDON .. "/UI/BulkCopyBox.lua")
  dofile(ADDON .. "/UI/BulkGuildMarks.lua")
  local CB = GuildOS.BulkCopyBox
  GuildOS.RecordError = function(_, e) io.stderr:write("error in a window: " .. tostring(type(e) == "table" and e.msg or e) .. "\n") end
  -- The copy box on the queue's member: the line in the box, focused and selected; read-only; hidden in combat.
  BA:OpenBox()
  local f = CB.Frame()
  check(f and f.shown and f.box.text == "/gpromote Bob" and f.box.focused and (f.box.highlighted or 0) > 0
        and f.nameFS.text == "Bob", "the copy box shows Bob's line, focused and selected")
  f.box.text = "/gpromote Bobx"
  f.box.hooks.OnTextChanged(f.box, true)
  check(f.box.text == "/gpromote Bob", "typing into the box puts the line back")
  f.box.focused, f.box.highlighted = false, 0
  f.hooks.OnMouseDown(f)
  check(f.box.focused and f.box.highlighted > 0, "clicking the window selects the line again")
  IsControlKeyDown = function() return true end
  f.box.hooks.OnKeyDown(f.box, "C")
  check(not f.box.focused, "Ctrl+C lets go of the focus, so the next Enter opens the chat box")
  check(f.box.scripts.OnEnterPressed ~= nil, "Enter in the box only lets go")
  f.box.scripts.OnEnterPressed(f.box)
  check(BA:Queue().items[2].status == "sent" and BA:Counts().done == 1, "and sends nothing, marks nothing")
  evts.PLAYER_REGEN_DISABLED.scripts.OnEvent(nil, "PLAYER_REGEN_DISABLED")
  check(not f.shown and BA:BoxOpen(), "combat: the window goes, the box stays open")
  evts.PLAYER_REGEN_ENABLED.scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
  check(f.shown and f.box.text == "/gpromote Bob", "after combat: back on the same member")
  f:Hide()
  check(not BA:BoxOpen(), "closed by hand (Escape, the close): the box is off until Next")
  BA:OpenBox()
  check(f.shown, "Next opens it again")

  -- The marks: the game's frames are read-only tables here (a write raises), with only getters on them.
  local function blizzard(t)
    return setmetatable(t, { __newindex = function(_, k) error("wrote a Blizzard frame's field " .. tostring(k)) end })
  end
  local function row(idx, name)
    return blizzard({ guildIndex = idx, IsVisible = function() return true end, GetRight = function() return 380 end }),
           blizzard({ GetText = function() return name end })
  end
  GuildFrame = blizzard({ IsVisible = function() return true end, GetRight = function() return 400 end })
  GuildFrameButton1, GuildFrameButton1Name = row(2, "Bob")
  GuildFrameButton2, GuildFrameButton2Name = row(3, "Cid")
  GuildFrameButton3, GuildFrameButton3Name = row(1, "Arthas")
  local GMk = GuildOS.BulkGuildMarks
  check(GMk.Supported(), "the classic panel's rows exist: the opt-in is offered")
  local keepRow = GuildFrameButton1
  GuildFrameButton1 = nil
  check(not GMk.Supported(), "no known rows (Forever's Blizzard_Communities): the opt-in is not offered")
  GuildFrameButton1 = keepRow
  GMk.Sync()
  check(#GMk.Labels() == 0, "off: nothing drawn")
  BA:SetGuildMarks(true)
  check(BA:GuildMarksOn(), "the opt-in is kept")
  GMk.Draw()
  local labs = GMk.Labels()
  check(#labs == 2 and labs[1].shown and labs[1].text.text:find("Promote", 1, true) and labs[1].text.text:find(">>", 1, true)
        and labs[1].points[1][2] == GuildFrameButton1 and labs[1].points[1][4] == 24,
        "Bob's row: '>> Promote', anchored just past the panel's right edge")
  check(labs[2].text.text == "done" and labs[2].icon.shown, "Cid's row: done, with the tick")
  GuildFrame = blizzard({ IsVisible = function() return false end })
  GMk.Draw()
  check(not labs[1].shown and not labs[2].shown, "the game's panel closed: the marks go")
  GuildFrame, GuildFrameButton1, GuildFrameButton2, GuildFrameButton3 = nil, nil, nil, nil
  GMk.Draw()
  check(not labs[1].shown, "no such panel on this client: nothing drawn, no error")
  local src = io.open(ADDON .. "/UI/BulkGuildMarks.lua"):read("*a"):gsub("%-%-[^\n]*", "")
  check(not src:find("HookScript", 1, true) and not src:find("hooksecurefunc", 1, true) and not src:find("SetParent", 1, true),
        "the marks hook nothing and parent nothing to the game's frames")
  BA:SetGuildMarks(false)
  BA:Stop()
  check(not GuildOS.BulkCopyBox.Frame().shown, "Stop hides the copy box")
  CreateFrame, GuildOS.UI, GuildOS.Kit, GuildOS.Colors = keepCF, keepUI, keepKit, keepColors
  IsControlKeyDown = nil
  GuildOS.Compat.After, GuildOS.RecordError = keepAfter, keepRecord
end
GuildOS.Client.game = "ANNIVERSARY"
GuildOS.State.bulk.typed = nil

print("bulk-actions: " .. checks .. " checks passed")
