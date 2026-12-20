-- The roster menu's rank card (issue #506), run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua,
-- Modules/GuildManager.lua, Modules/BulkActions.lua, UI/BulkPanel.lua, UI/RankButtons.lua and UI/RankCard.lua under
-- a stubbed client.
--
-- The menu offers "Promote one rank..." / "Demote one rank..." only where the game's permission and the member's
-- rank allow it (GuildManager:MenuRankStep: never oneself, nobody at or above one's own rank, never a promotion to
-- it, never below the last rank, never someone outside the roster). The line opens a card at the cursor whose one
-- button runs the game's own /gpromote or /gdemote on its click (the shared secure button, ADR-0068), never the
-- protected call; the card then says "sent" and what the roster shows, and closes once it is done.
--
--   luajit -e 'ADDON="."' tools/roster-rank-card.lua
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

-- ── The step the menu offers ────────────────────────────────────────────
-- Tester is rank 1 (Officer).
roster = { { "Tester", 1 }, { "Boss", 0 }, { "Peer", 1 }, { "Vet", 2 }, { "Mem", 3 }, { "Init", 4 } }
local s = GM:MenuRankStep("promote", "Mem")
check(s and s.action == "promote" and s.fullName == "Mem" and s.from == 3 and s.to == 2, "Mem: one rank up, 3 to 2")
s = GM:MenuRankStep("demote", "Mem")
check(s and s.from == 3 and s.to == 4, "and one rank down, 3 to 4")
local none, why = GM:MenuRankStep("promote", "Vet")
check(none == nil and why == "one", "never a promotion to one's own rank")
check(GM:MenuRankStep("demote", "Vet"), "but a rank under one's own may be demoted")
check(GM:MenuRankStep("promote", "Peer") == nil and GM:MenuRankStep("demote", "Peer") == nil, "nobody at one's own rank")
check(GM:MenuRankStep("demote", "Boss") == nil, "nor above it")
check(GM:MenuRankStep("demote", "Init") == nil and GM:MenuRankStep("promote", "Init"), "never below the last rank")
check(GM:MenuRankStep("promote", "Tester") == nil, "never oneself")
none, why = GM:MenuRankStep("promote", "Stranger")
check(none == nil and why == "member", "an ally or someone who left: no step")
check(select(2, GM:MenuRankStep("remove", "Mem")) == "action", "only promote and demote")
can.promote = false
none, why = GM:MenuRankStep("promote", "Mem")
check(none == nil and why == "permission", "a rank that may not promote: no step")
can.promote = true
GuildOS.MemberMarks = { IsSafe = function() return true end }
check(GM:MenuRankStep("demote", "Mem") == nil and GM:MenuRankStep("promote", "Mem"), "a safe member is never demoted, may be promoted")
GuildOS.MemberMarks = nil

-- ── The card ────────────────────────────────────────────────────────────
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
UIstub.SP = { META = 11, FIELD = 22, FIELD_GAP = 8 }
function UIstub:CreateText(parent, text)
  local fs = newFrame(parent)
  fs.text = text
  function fs:SetTextColor() end
  return fs
end
function UIstub:CreateStatusLine(parent)
  local line = newFrame(parent)
  line.shown = false
  function line:Ok(t) self.text, self.kind, self.shown = t, "ok", true end
  function line:Fail(t) self.text, self.kind, self.shown = t, "bad", true end
  function line:Say(t) self.text, self.kind, self.shown = t, "mute", true end
  function line:Clear() self.text, self.kind, self.shown = "", nil, false end
  return line
end
GuildOS.Colors = { gold2 = { r = 1, g = 0.8, b = 0.4 }, textSoft = { r = 0.7, g = 0.7, b = 0.7 } }
GuildOS.Kit = { HEADER_H = 32, PAD = 14 }
function GuildOS.Kit:Float(title, opts)
  local f = newFrame(UIParent)
  f.shown, f.opts, f.hooks, f.title = false, opts, {}, title
  f.body = newFrame(f)
  function f:SetTitle(t) self.title = t end
  function f:HookScript(k, fn) self.hooks[k] = fn end
  function f:Hide()
    if not self.shown then return end
    self.shown = false
    if self.hooks.OnHide then self.hooks.OnHide(self) end
  end
  return f
end
function GetCursorPosition() return 500, 400 end
function UIParent:GetEffectiveScale() return 1 end
dofile(ADDON .. "/UI/BulkPanel.lua")
dofile(ADDON .. "/UI/RankButtons.lua")
dofile(ADDON .. "/UI/RankCard.lua")
local BN, RC = GuildOS.BulkNext, GuildOS.RankCard
local next1 = BN.Button()

check(RC:Show(GM:MenuRankStep("promote", "Mem")), "the menu's line opens the card")
local card = RC:Frame()
check(card.shown and card.title == "Promote Mem?" and card.opts.strata == "FULLSCREEN_DIALOG", "titled with the member, above the roster")
check(card.ranksFS.text:find("Member", 1, true) and card.ranksFS.text:find("Veteran", 1, true)
      and card.ranksFS.text:find("Member", 1, true) < card.ranksFS.text:find("Veteran", 1, true), "from Member to Veteran")
local face = card.act
check(face.label.text == "Promote" and face.shown and face.enabled, "its button says Promote")
check(card.cancel.label.text ~= nil and card.cancel.scripts.OnClick, "and Cancel closes it")
check(BN.Borrowed() == nil, "nothing lent before the pointer comes onto the button")
face.hooks.OnEnter(face)
check(BN.Borrowed() == face and next1.over == face and next1.parent == card.body, "the pointer on it: the shared secure button over it")
next1.scripts.PreClick(next1, "LeftButton", false)
check(next1.attrs.macrotext == "/gpromote Mem", "one click: the game's own /gpromote for that member")
next1.scripts.PostClick(next1, "LeftButton", false)
RC:Refresh()
check(card.status.text == "sent" and not face.enabled, "the card says sent, and its button is off (one change per click)")
check(GM:ArmRow("promote", "Mem", 3, false) == nil, "never a second line before the roster answers")
roster[5][2] = 2
rosterUpdate()
RC:Refresh()
check(card.status.kind == "ok" and card.status.text == "Promoted to Veteran", "the roster shows it: Promoted to Veteran")
runTimers()
check(not card.shown and RC:Step() == nil and BN.Borrowed() == nil, "a moment later the card closes, the button given back")

check(card.cancel.label.text == "Close", "with the result in, Cancel reads Close")

-- Where the card opens: never with its button under the cursor (a double click on the menu line must not promote).
local pt = { RC.Anchor(140) }
check(pt[1] == "TOPLEFT" and pt[5] == 420, "mid-screen: hanging from just above the cursor")
function GetCursorPosition() return 500, 100 end
pt = { RC.Anchor(140) }
check(pt[1] == "BOTTOMLEFT" and pt[5] == 120, "near the bottom edge: standing 20 px above the cursor, all of it")
function GetCursorPosition() return 500, 159 end
check(RC.Anchor(140) == "BOTTOMLEFT", "still within a card's height and 20 px of the edge")
function GetCursorPosition() return 500, 400 end

-- Demote on the same card: its own button at the same place, the other one hidden.
roster = { { "Tester", 1 }, { "Low", 3 } }
check(RC:Show(GM:MenuRankStep("demote", "Low")) and card.title == "Demote Low?", "Demote opens the same card")
check(card.cancel.label.text ~= "Close", "a new card: Cancel again")
local dface = card.faces.demote
check(dface and dface ~= face and dface.shown and not face.shown and dface.label.text == "Demote", "with its own Demote button")
dface.hooks.OnEnter(dface)
next1.scripts.PreClick(next1, "LeftButton", false)
check(next1.attrs.macrotext == "/gdemote Low", "it runs the game's /gdemote")
next1.scripts.PreClick(next1, "LeftButton", false)
next1.scripts.PostClick(next1, "LeftButton", false)
card:Hide()

-- Escape or Cancel before the click: nothing runs, the button goes back.
roster = { { "Tester", 1 }, { "Maybe", 3 } }
RC:Show(GM:MenuRankStep("promote", "Maybe"))
face.hooks.OnEnter(face)
check(BN.Borrowed() == face, "lent")
card.cancel.scripts.OnClick(card.cancel)
check(not card.shown and BN.Borrowed() == nil and GM:RowStatus("Maybe") == nil, "Cancel: nothing sent, the button back")

-- Where the client cannot run the line: the button queues the member in Bulk actions (the old path).
GuildOS.State.rankRows.typed = true
queued = {}
RC:Show(GM:MenuRankStep("promote", "Maybe"))
face.scripts.OnClick(face)
check(#queued == 1 and queued[1].action == "promote", "no secure line here: Bulk actions' queue, as before")
GuildOS.State.rankRows.typed = nil
card:Hide()

-- ── The menu itself ─────────────────────────────────────────────────────
local rf = assert(io.open(ADDON .. "/UI/RosterFrame.lua", "rb")):read("*a")
local menu = rf:sub(rf:find("local function buildMemberMenu", 1, true) or 1, rf:find("function GuildOS:ShowMemberContextMenu", 1, true) or 0)
check(menu:find('MenuRankStep("promote"', 1, true) and menu:find('MenuRankStep("demote"', 1, true),
      "the menu offers a rank line only with a step")
check(menu:find("RankCard:Show(s)", 1, true), "and the line opens the card")
check(not menu:find("(GUILD_PROMOTE or", 1, true) and not menu:find("(GUILD_DEMOTE or", 1, true),
      "never the game's GUILD_PROMOTE label (it reads 'Promote to Guildmaster' on some clients)")
check(menu:find('L["Copy name"]', 1, true), "Copy name is in the menu (#470)")
local toc = assert(io.open(ADDON .. "/GuildOS.toc", "rb")):read("*a")
check(toc:find("UI\\RankButtons.lua\nUI\\RankCard.lua", 1, true), "the TOC loads the card after the rank buttons")

print(string.format("roster-rank-card: %d checks passed", checks))
