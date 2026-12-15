-- The Officers' Room's one-click Promote, Demote and Remove (ADR-0068), run against the real Core/Core.lua,
-- Core/Compat.lua, Core/Utils.lua, Modules/GuildManager.lua, Modules/RosterLog.lua, Modules/BulkActions.lua and
-- UI/RankButtons.lua under a stubbed client.
--
-- A row's click arms one line, the game's own /gpromote, /gdemote or /gremove for that member, after Bulk actions'
-- checks (never oneself, a rank at or above one's own, the safe list, the member read again by the whole name, never
-- twice before the roster answers); never the protected call. The roster then confirms it ("Promoted to <rank>",
-- logged once, as Bulk actions logs), or after a few seconds the row says it was not confirmed. A block during the
-- click sends the member to the Bulk actions queue and the rows to it for the session. In combat the secure button
-- leaves the row and the face says why; a removal asks first.
--
--   luajit -e 'ADDON="."' tools/one-click-rank.lua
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
local printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) printed[#printed + 1] = msg end }
local function said(text)
  for _, line in ipairs(printed) do
    if tostring(line):find(text, 1, true) then return true end
  end
  return false
end

-- A frame that takes any call, keeps what the tests read (attributes, scripts, parent, shown, enabled, alpha).
local Frame = {}
Frame.__index = function(_, k) return Frame[k] or function(self) return self end end
local function newFrame(parent)
  return setmetatable({ attrs = {}, scripts = {}, parent = parent, shown = true, enabled = true, alpha = 1,
                        events = {} }, Frame)
end
function Frame:RegisterEvent(e) self.events[e] = true end
function Frame:SetScript(k, fn) self.scripts[k] = fn end
function Frame:GetScript(k) return self.scripts[k] end
function Frame:SetAttribute(k, v) self.attrs[k] = v end
function Frame:GetAttribute(k) return self.attrs[k] end
function Frame:SetParent(p) self.parent = p end
function Frame:GetParent() return self.parent end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:SetShown(v) self.shown = v and true or false end
function Frame:IsShown() return self.shown end
function Frame:Enable() self.enabled = true end
function Frame:Disable() self.enabled = false end
function Frame:IsEnabled() return self.enabled end
function Frame:SetAlpha(a) self.alpha = a end
function Frame:GetWidth() return 60 end
function Frame:GetHeight() return 20 end
function Frame:GetFrameLevel() return 3 end
function Frame:GetStringWidth() return 40 end
function Frame:GetText() return self.text end
function Frame:SetText(t) self.text = t end
local frames = {}
function CreateFrame(_, _, parent)
  local f = newFrame(parent)
  frames[#frames + 1] = f
  return f
end
UIParent = newFrame()
function hooksecurefunc() end
WOW_PROJECT_ID, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 5, 5
function GetBuildInfo() return "2.5.5", "65000", "", 20505 end
function GetRealmName() return "Testrealm" end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local NOW, CLOCK = 1790000000, 1000
function GetServerTime() return NOW end
function GetTime() return CLOCK end
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function runTimers()
  local t = timers
  timers = {}
  for _, fn in ipairs(t) do fn() end
end
local rosterAsked = 0
function GuildRoster() rosterAsked = rosterAsked + 1 end
local combat = false
function InCombatLockdown() return combat end
Enum = { SendAddonMessageResult = {} }
function GuildPromote() error("GuildPromote called") end
function GuildDemote() error("GuildDemote called") end
function GuildUninvite() error("GuildUninvite called") end

local RANKS = { "Leader", "Officer", "Veteran", "Member", "Initiate" }
function GuildControlGetNumRanks() return #RANKS end
function GuildControlGetRankName(i) return RANKS[i] end
function IsInGuild() return true end
function GetGuildInfo() return "Test Guild", RANKS[2], 1 end
local can = { promote = true, demote = true, remove = true }
function CanGuildPromote() return can.promote end
function CanGuildDemote() return can.demote end
function CanGuildRemove() return can.remove end

-- { name, rankIndex }
local roster = {}
function GetNumGuildMembers() return #roster end
function GetGuildRosterInfo(i)
  local m = roster[i]
  if not m then return nil end
  return m[1], RANKS[m[2] + 1], m[2], 60, nil, nil, nil, nil, false, nil, "WARRIOR"
end
function GetGuildRosterLastOnline() return 0, 0, 3, 0 end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/GuildManager.lua")
dofile(ADDON .. "/Modules/RosterLog.lua")
dofile(ADDON .. "/Modules/BulkActions.lua")
GuildOS.Compat.PlayerName = function() return "Tester" end
GuildOS.db = { settings = {}, members = {}, rosterLog = { events = {} } }
local GM, BA = GuildOS.GuildManager, GuildOS.BulkActions
GM:Initialize()
BA:Initialize()
local refreshed = 0
GM.RefreshUI = function() refreshed = refreshed + 1 end
-- The Bulk actions queue a fallback opens (QueueRankAction): which member it was asked for.
local queued = {}
BA.StartOneAndSay = function(_, action, key) queued[#queued + 1] = { action = action, key = key } return true end
local function logged(act, target)
  local n = 0
  for _, e in ipairs(GuildOS.db.rosterLog.events) do
    if e.action == act and e.target == target then n = n + 1 end
  end
  return n
end
local function rosterUpdate() GM:ConfirmRows() end

-- ── The pure parts ──────────────────────────────────────────────────────
check(GM.RowDone("promote", 3, true, 2) and not GM.RowDone("promote", 3, true, 3), "a promotion is done when the rank index drops")
check(GM.RowDone("demote", 3, true, 4) and not GM.RowDone("demote", 3, true, 2), "a demotion when it rises")
check(GM.RowDone("remove", 3, false) and not GM.RowDone("remove", 3, true, 3), "a removal when the member is gone")
check(not GM.RowDone("promote", 3, false), "a promoted member gone from the roster is no promotion")
local ctx = { myRank = 1, lowestRank = 4, meKey = "me" }
local m = { fullName = "Candidate", key = "x", rankIndex = 3 }
check(GM.RowCheck("promote", m, 3, ctx, true) == "/gpromote Candidate", "the line is the game's own /gpromote, by name")
check(select(2, GM.RowCheck("promote", m, 3, ctx, false)) == "permission", "without the game's Can* right: none")
check(select(2, GM.RowCheck("promote", nil, 3, ctx, true)) == "member", "a member no longer in the roster: none")
check(select(2, GM.RowCheck("promote", m, 3, ctx, true, true)) == "sent", "never twice before the roster answers")
check(select(2, GM.RowCheck("promote", m, 4, ctx, true)) == "rank", "a rank moved since the row was drawn: none")
check(select(2, GM.RowCheck("promote", { fullName = "Veteran", key = "v", rankIndex = 2 }, 2, ctx, true)) == "one",
      "never a promotion up to one's own rank (Bulk actions' Eligible)")
check(select(2, GM.RowCheck("demote", { fullName = "Me", key = "me", rankIndex = 3 }, 3, ctx, true)) == "one", "never oneself")
check(select(2, GM.RowCheck("remove", { fullName = "Kept", key = "k", rankIndex = 3, safe = true }, 3, ctx, true)) == "safe",
      "a safe member is never removed")
check(select(2, GM.RowCheck("promote", { fullName = "Two\nLines", key = "t", rankIndex = 3 }, 3, ctx, true)) == "name",
      "a name that could carry a second command writes no line")
check(GM.RowStatusText({ status = "done", action = "promote" }, "Veteran") == "Promoted to Veteran", "Promoted to <rank>")
check(GM.RowStatusText({ status = "done", action = "demote" }, "Initiate") == "Demoted to Initiate", "Demoted to <rank>")
check(GM.RowStatusText({ status = "unconfirmed" }) == "not confirmed, check it", "an unanswered click says so")

-- ── Every client runs the rank lines from a secure button ───────────────
for _, game in ipairs({ "ANNIVERSARY", "FOREVER", "RETAIL" }) do
  GuildOS.Client.game = game
  check(GM:RowSecure("promote") and GM:RowSecure("demote") and GM:RowSecure("remove"),
        game .. ": promote, demote and remove run from the row's own button")
end
GuildOS.Client.game = "ANNIVERSARY"

-- ── A click: armed, sent, confirmed, logged once ────────────────────────
roster = { { "Tester", 1 }, { "Candidate", 3 }, { "Slowpoke", 3 }, { "Leaving", 4 } }
check(GM:RowLine("promote", "Candidate") == "/gpromote Candidate", "the row's line, set as it is drawn")
check(GM:ArmRow("promote", "Candidate", 3, true) == nil, "the press event the button does not act on arms nothing")
local line = GM:ArmRow("promote", "Candidate", 3, false)
check(line == "/gpromote Candidate", "the click arms the game's /gpromote for that member")
GM:AfterRowClick(false)
check(GM:RowStatus("Candidate") == "sent" and GM:RowBusy("Candidate"), "the row reads sent while the roster has not answered")
check(said("/gdemote Candidate"), "the chat gives the line that undoes it")
check(GM:RowLine("promote", "Candidate") == "" and GM:ArmRow("promote", "Candidate", 3, false) == nil,
      "a second click before the roster answers runs nothing")
runTimers()
check(rosterAsked == 1, "the roster is asked for again after the click")
roster[2][2] = 2
rosterUpdate()
check(GM:RowStatus("Candidate") == "Promoted to Veteran", "the roster's change: 'Promoted to Veteran' on the row")
check(logged("promote", "Candidate") == 1, "logged in the Roster Log as Bulk actions logs it")
rosterUpdate()
check(logged("promote", "Candidate") == 1, "and only once")
check(not GM:RowActed("Candidate"), "the confirmation stays on the row a moment")
CLOCK = CLOCK + GM.ROW_DONE_SHOWN
check(GM:RowActed("Candidate") and GM:RowStatus("Candidate") == nil, "then the row leaves the candidates")

-- A click the roster never answers: honest after a few seconds.
check(GM:ArmRow("promote", "Slowpoke", 3, false) == "/gpromote Slowpoke", "another member's click")
GM:AfterRowClick(false)
CLOCK = CLOCK + 11
timers = {}
rosterUpdate()
check(GM:RowStatus("Slowpoke") == "not confirmed, check it", "no change in the roster: the row says it was not confirmed")
roster[3][2] = 2
rosterUpdate()
check(GM:RowStatus("Slowpoke") == "Promoted to Veteran", "a late roster still confirms it")

-- Checks on the click: the member read again by the whole name.
check(GM:ArmRow("demote", "Leaving", 3, false) == nil and said("rank changed"), "a rank moved since the row was drawn: nothing runs")
check(GM:ArmRow("promote", "Leaving-Other", 4, false) == nil and said("not in the guild roster"), "never a short-name match")
can.promote = false
check(GM:ArmRow("promote", "Leaving", 4, false) == nil, "the game's Can* right is asked on every click")
can.promote = true

-- A removal: logged as a kick once the member is gone.
check(GM:ArmRow("remove", "Leaving", 4, false) == "/gremove Leaving", "a removal arms the game's /gremove")
GM:AfterRowClick(false)
table.remove(roster, 4)
rosterUpdate()
check(logged("kick", "Leaving") == 1 and said("Leaving: Removed"), "the removal confirmed, logged and said")

-- ── A block during the click: the Bulk actions queue, for the session ──
roster = { { "Tester", 1 }, { "Blocked", 3 } }
check(GM:ArmRow("promote", "Blocked", 3, false), "armed")
GM:OnRowBlocked("ADDON_ACTION_FORBIDDEN", "OtherAddon", "GuildPromote()")
GM:OnRowBlocked("ADDON_ACTION_FORBIDDEN", "GuildOS", "GuildPromote()")
GM:AfterRowClick(false)
check(#queued == 1 and queued[1].action == "promote" and GM:RowStatus("Blocked") == nil,
      "a blocked click is never marked sent: the member goes to the Bulk actions queue")
check(not GM:RowSecure("promote"), "and the rows queue from then on (the old path)")
GuildOS.State.rankRows.typed = nil

-- ── The button: the ONE secure Next, lent over the face (ADR-0038, #584) ─
-- Bulk actions' Next (UI/BulkPanel.lua) is the only secure button that runs a rank line. A row borrows it over its
-- own button as the pointer comes on; a queue (Bulk or a preset) is never interrupted.
local UIstub = {}
function UIstub:CreateButton(parent, text, _, _, name, template)
  local b = newFrame(parent)
  b.label = newFrame(b)
  b.label.text = text
  b.template, b.name, b.variant = template, name, "primary"
  b.hooks = {}
  function b:HookScript(k, fn) self.hooks[k] = fn end
  function b:SetAllPoints(f) self.over = f end
  function b:ClearAllPoints() self.over = nil end
  function b:SetSize(w, h) self.w, self.h = w, h end
  function b:RegisterForClicks() end
  return b
end
function UIstub:SetButtonVariant(b, v) b.variant = v return b end
function UIstub:SetDisabledReason(b, r) b.reason = r end
GuildOS.UI = UIstub
GuildOS.Dialogs = GuildOS.Dialogs or {}
dofile(ADDON .. "/UI/BulkPanel.lua")
local BN = GuildOS.BulkNext
local next1 = BN.Button()
check(next1 and next1.name == "GuildOSBulkNext" and next1.template == "SecureActionButtonTemplate", "the one secure Next exists")
dofile(ADDON .. "/UI/RankButtons.lua")
local RB = GuildOS.RankButtons
local made = 0
for _, f in ipairs(frames) do if f.template == "SecureActionButtonTemplate" then made = made + 1 end end
roster = { { "Tester", 1 }, { "Rowmate", 3 }, { "Reused", 4 } }
local row = newFrame()
local face = UIstub:CreateButton(row, "Promote")
face.template = nil
function face:HookScript(k, fn) self.hooks[k] = fn end
RB:Attach(face, "promote")
RB:Set(face, { fullName = "Rowmate", key = "r", rankIndex = 3, name = "Rowmate" })
check(BN.Borrowed() == nil and face.alpha == 1, "nothing lent before the pointer comes")
face.hooks.OnEnter(face)
check(BN.Borrowed() == face and BN.Owner() and RB:Holder() == face, "the pointer on the face: the one Next is lent to it")
check(next1.parent == row and next1.over == face and next1.shown and face.alpha == 0, "laid over the face on its row")
check(next1.label.text == "Promote", "with the face's own word")
local secure = 0
for _, f in ipairs(frames) do if f.template == "SecureActionButtonTemplate" then secure = secure + 1 end end
check(secure == made, "no second secure button: the row and the queue share one")
next1.scripts.PreClick(next1, "LeftButton", false)
check(next1.attrs.macrotext == "/gpromote Rowmate", "one click: the game's /gpromote for that member, checked now")
next1.scripts.PostClick(next1, "LeftButton", false)
check(next1.attrs.macrotext == "" and GM:RowStatus("Rowmate") == "sent", "then cleared, and the row reads sent")
check(BN.Borrowed() == nil and face.alpha == 1 and next1.variant == "primary", "and the button goes back to the queue's look")
check(GM:ArmRow("promote", "Rowmate", 3, false) == nil, "one press, one change: a second click before the roster answers runs nothing")
-- A reused row: the loan follows the member, never a stale line.
face.hooks.OnEnter(face)
RB:Set(face, { fullName = "Reused", key = "u", rankIndex = 4, name = "Reused" })
check(BN.Borrowed() == nil, "a row reused for another member gives the button back")
face.hooks.OnEnter(face)
next1.scripts.PreClick(next1, "LeftButton", false)
check(next1.attrs.macrotext == "/gpromote Reused", "and lends it again for the new member")
next1.scripts.PostClick(next1, "LeftButton", false)
-- The pointer leaves without a click: the loan ends.
roster = { { "Tester", 1 }, { "Third", 3 } }
RB:Set(face, { fullName = "Third", key = "t", rankIndex = 3, name = "Third" })
face.hooks.OnEnter(face)
check(BN.Borrowed() == face, "lent")
next1.hooks.OnLeave(next1)
check(BN.Borrowed() == nil and face.alpha == 1, "the pointer leaves: given back")
-- A queue holds the button: the rows never take it, and say why.
local keepBusy = BA.Busy
BA.Busy = function() return true end
RB:Set(face, { fullName = "Third", key = "t", rankIndex = 3, name = "Third" })
face.hooks.OnEnter(face)
check(BN.Borrowed() == nil and not face.enabled and face.reason and face.reason:find("bulk queue", 1, true),
      "a queue waits for its Next: the row does not take it, and its tooltip says why")
BA.Busy = keepBusy
local pslot = newFrame()
BN.Borrow(pslot)
RB:Set(face, { fullName = "Third", key = "t", rankIndex = 3, name = "Third" })
face.hooks.OnEnter(face)
check(BN.Borrowed() == pslot and not BN.Owner(), "a preset's runner keeps the button: the same one, never two")
BN.Release(pslot)
RB:Set(face, { fullName = "Third", key = "t", rankIndex = 3, name = "Third" })
check(face.enabled and rawget(face, "reason") == nil, "the queue done: the row's button is back")
-- Combat: the loan ends before the lockdown, the face says why; nothing is set while locked; back after the fight.
face.hooks.OnEnter(face)
local bulkCombat
for _, f in ipairs(frames) do if f.events.PLAYER_REGEN_DISABLED and f ~= RB._combat then bulkCombat = f end end
bulkCombat.scripts.OnEvent(bulkCombat, "PLAYER_REGEN_DISABLED")
RB._combat.scripts.OnEvent(RB._combat, "PLAYER_REGEN_DISABLED")
combat = true
check(BN.Borrowed() == nil and not next1.shown and not face.enabled and face.alpha == 1, "combat: the loan ends, the face is off")
check(face.reason and face.reason:find("combat", 1, true), "the face says why in its tooltip")
face.hooks.OnEnter(face)
check(BN.Borrowed() == nil, "nothing lent while the fight lasts")
combat = false
RB._combat.scripts.OnEvent(RB._combat, "PLAYER_REGEN_ENABLED")
check(face.enabled, "after the fight: the face is back")
-- A removal asks first: the face's click lends the button as Confirm at its right; the line runs only from that.
roster = { { "Tester", 1 }, { "Leaver", 3 } }
local kface = UIstub:CreateButton(row, "Remove")
kface.template = nil
local asked
RB:Attach(kface, "remove", function(on) asked = on end)
RB:Set(kface, { fullName = "Leaver", key = "l", rankIndex = 3, name = "Leaver" })
check(kface.hooks.OnEnter == nil, "a removal never takes the button on hover")
kface.scripts.OnClick(kface)
check(asked == true and BN.Borrowed() == kface and next1.label.text == "Confirm" and next1.variant == "danger"
      and rawget(next1, "over") == nil and kface.alpha == 1, "the first click asks: Confirm, at the face's right")
next1.scripts.PreClick(next1, "LeftButton", false)
check(next1.attrs.macrotext == "/gremove Leaver", "Confirm runs the game's /gremove")
next1.scripts.PostClick(next1, "LeftButton", false)
check(BN.Borrowed() == nil, "and gives the button back")
roster = { { "Tester", 1 }, { "Later", 3 } }
RB:Set(kface, { fullName = "Later", key = "la", rankIndex = 3, name = "Later" })
kface.scripts.OnClick(kface)
runTimers()
check(asked == false and BN.Borrowed() == nil, "unanswered, the confirmation lapses")
-- An absence (guildos-web#1400): never demoted or removed while it runs; promotion still allowed.
GuildOS.Absences = { IsAway = function(_, k) return k == GuildOS:KeyOfRosterName("Later") end }
check(GM:ArmRow("remove", "Later", 3, false) == nil and said("declared an absence"), "an absent member is never removed")
check(GM:ArmRow("promote", "Later", 3, false) == "/gpromote Later", "but may still be promoted")
GuildOS.Absences = nil
-- Where the client cannot run the line, the face queues the member in Bulk actions as before.
GuildOS.State.rankRows.typed = true
queued = {}
RB:Set(face, { fullName = "Later", key = "la", rankIndex = 3, name = "Later" })
face.hooks.OnEnter(face)
check(BN.Borrowed() == nil, "no loan where the row cannot run the line")
face.scripts.OnClick(face)
check(#queued == 1 and queued[1].action == "promote", "the face's click queues the member (the old path)")
GuildOS.State.rankRows.typed = nil

-- ── The panel's rows: one click, never the queue first ──────────────────
local src = io.open(ADDON .. "/UI/ManagementPanel.lua"):read("*a")
local function between(a, b)
  local i = src:find(a, 1, true)
  local j = i and src:find(b, i, true)
  return i and j and src:sub(i, j) or ""
end
local sub = between("local function BuildSuggestSub", "local function BuildMotdSub")
check(sub ~= "" and not sub:find("GuildManager:Promote(", 1, true) and select(2, sub:gsub("RankButtons:Attach%(row%.promo, \"promote\"%)", "")) == 2,
      "Suggestions' Promote buttons are one-click buttons, not the queue")
local ranks = between("local function BuildRanksSub", "local function BuildInactiveSub")
check(ranks:find('RankButtons:Attach(row.downBtn, "demote")', 1, true) and ranks:find('RankButtons:Attach(row.upBtn, "promote")', 1, true)
      and not ranks:find("GuildManager:Promote(", 1, true), "Ranks' arrows are one-click buttons")
local inactive = between("local function BuildInactiveSub", "local function BuildSuggestSub")
check(inactive:find('RankButtons:Attach(row.kickBtn, "remove"', 1, true) and not inactive:find("ConfirmKick", 1, true),
      "Inactivity's Remove is a one-click button with its confirmation")

print(string.format("one-click-rank: %d checks passed", checks))
