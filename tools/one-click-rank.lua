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

-- ── The button: secure over the face, out of combat only ────────────────
local UIstub = {}
function UIstub:CreateButton(parent, text, _, _, _, template)
  local b = newFrame(parent)
  b.label = newFrame(b)
  b.label.text = text
  b.template = template
  return b
end
function UIstub:SetButtonVariant(b, v) b.variant = v return b end
function UIstub:SetDisabledReason(b, r) b.reason = r end
GuildOS.UI = UIstub
dofile(ADDON .. "/UI/RankButtons.lua")
local RB = GuildOS.RankButtons
roster = { { "Tester", 1 }, { "Rowmate", 3 }, { "Reused", 4 } }
local row = newFrame()
local face = UIstub:CreateButton(row, "Promote")
face.variant = "primary"
RB:Attach(face, "promote")
RB:Set(face, { fullName = "Rowmate", key = "r", rankIndex = 3, name = "Rowmate" })
local sec = face.__rank.secure
check(sec and sec.template == "SecureActionButtonTemplate" and sec.variant == "primary", "a secure button styled as the face")
check(sec.shown and sec.parent == row and face.alpha == 0, "laid over the face on its row")
check(sec.attrs.type == "macro" and sec.attrs.macrotext == "/gpromote Rowmate", "its line set as the row is drawn")
RB:Set(face, { fullName = "Reused", key = "u", rankIndex = 4, name = "Reused" })
check(sec.attrs.macrotext == "/gpromote Reused", "a reused row gets its new member's line")
sec.scripts.PreClick(sec, "LeftButton", false)
check(sec.attrs.macrotext == "/gpromote Reused", "the click sets the checked line before the game runs it")
sec.scripts.PostClick(sec, "LeftButton", false)
check(sec.attrs.macrotext == "" and GM:RowStatus("Reused") == "sent", "then clears it, and the row reads sent")
-- Combat: off the row, the face disabled with why; nothing set while locked; back after the fight.
RB._combat.scripts.OnEvent(RB._combat, "PLAYER_REGEN_DISABLED")
combat = true
check(not sec.shown and sec.parent == UIParent and not face.enabled and face.alpha == 1, "combat: the secure button leaves the row")
check(face.reason and face.reason:find("combat", 1, true), "the face says why in its tooltip")
local before = sec.attrs.macrotext
RB:Set(face, { fullName = "Rowmate", key = "r", rankIndex = 3, name = "Rowmate" })
check(sec.attrs.macrotext == before and not sec.shown, "a refresh in combat touches no secure attribute")
combat = false
RB._combat.scripts.OnEvent(RB._combat, "PLAYER_REGEN_ENABLED")
check(sec.shown and face.enabled and sec.attrs.macrotext == "/gpromote Rowmate", "after the fight: back, with the row's line")
-- A removal asks first: the face's click shows the secure Confirm; the line runs only from that.
local kface = UIstub:CreateButton(row, "Remove")
local asked
RB:Attach(kface, "remove", function(on) asked = on end)
RB:Set(kface, { fullName = "Rowmate", key = "r", rankIndex = 3, name = "Rowmate" })
check(kface.__rank.secure == nil, "a removal shows no secure button before its confirmation")
kface.scripts.OnClick(kface)
local ksec = kface.__rank.secure
check(asked == true and ksec and ksec.shown and ksec.label.text == "Confirm" and ksec.variant == "danger"
      and ksec.attrs.macrotext == "/gremove Rowmate", "the first click asks: Confirm runs the game's /gremove")
runTimers()
check(asked == false and not ksec.shown and ksec.attrs.macrotext == "", "unanswered, the confirmation lapses")
-- Where the client cannot run the line, the face queues the member in Bulk actions as before.
GuildOS.State.rankRows.typed = true
queued = {}
RB:Set(face, { fullName = "Rowmate", key = "r", rankIndex = 3, name = "Rowmate" })
check(not sec.shown and face.alpha == 1, "no secure button where the row cannot run the line")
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
