-- The officers' Engagement tab, run against the real UI/ManagementPanel.lua with generic frame stubs.
--
-- "1426x stack overflow" in ManagementPanel.lua:96 (7/11): every member's self-report repaints the tab,
-- and each repaint made a new frame per member and only hid the old ones. In a big guild the content
-- grew to thousands of frames, until `{ content:GetChildren() }` blew the Lua stack on every report.
-- The rows are reused now, and nothing is drawn while the tab is off screen.
--
--   luajit -e 'ADDON="."' tools/engagement-panel.lua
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

-- A frame that takes any call. Children are kept per parent, the way GetChildren reads them.
local created, visible = 0, true
local Frame = {}
Frame.__index = function(_, k)
  return Frame[k] or function(self) return self end
end
function Frame.new(parent)
  created = created + 1
  local f = setmetatable({ children = {}, shown = true, label = nil }, Frame)
  if parent and parent.children then parent.children[#parent.children + 1] = f end
  return f
end
function Frame:GetChildren() return unpack(self.children) end
function Frame:GetWidth() return 600 end
function Frame:GetHeight() return 400 end
function Frame:GetStringWidth() return 40 end
function Frame:IsVisible() return visible end
function Frame:IsShown() return self.shown end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:SetShown(v) self.shown = v and true or false end
function Frame:CreateTexture() return setmetatable({ children = {} }, Frame) end
function Frame:CreateFontString() return setmetatable({ children = {} }, Frame) end
function Frame:SetText(t) self.text = t end
function Frame:GetText() return self.text end
function CreateFrame(_, _, parent) return Frame.new(parent) end
function time() return 1794000000 end
format = string.format
StaticPopupDialogs = {}
function StaticPopup_Show() end
function GetNumGuildMembers() return 0 end
function GetGuildRosterInfo() end
function GuildControlGetNumRanks() return 5 end
function GuildControlGetRankName(i) return "Rank" .. i end
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetServerTime() return 1794000000 end
function date(...) return os.date(...) end

GuildOS = {
  L = setmetatable({}, { __index = function(_, k) return k end }),
  Colors = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1, a = 1 } end }),
}
-- Every UI helper hands back a frame (a button carries a label); the panel only draws through them.
GuildOS.UI = setmetatable({}, { __index = function()
  return function(_, parent)
    local f = Frame.new(type(parent) == "table" and parent or nil)
    f.label = setmetatable({ children = {} }, Frame)
    f.checkbox = setmetatable({ children = {} }, Frame)
    f.edit = setmetatable({ children = {} }, Frame)   -- a text area's field (UI:CreateTextArea)
    f.text = nil
    return f
  end
end })
function GuildOS:SafeCall(fn, ...) return pcall(fn, ...) end
function GuildOS:TimeAgo() return "now" end
function GuildOS:IsOfficer() return true end
-- Any other module the other tabs read while they are built: a table whose every method answers nothing.
local anything = setmetatable({}, { __index = function() return function() return nil end end, __call = function() return nil end })
setmetatable(GuildOS, { __index = function() return anything end })
GuildOS.db = { settings = {} }

local rows = {}
for i = 1, 40 do rows[i] = { name = "Member" .. i, posts7 = i, invites7 = 1, joins7 = 0, last = 1794000000 } end
GuildOS.RecruitEngagement = { GetAggregate = function()
  return { rows = rows, totals = { posts7 = 1, invites7 = 1, joins7 = 0, conv = 0, postsPrev = 0, invitesPrev = 0, joinsPrev = 0 } }
end }

dofile(ADDON .. "/UI/Spacing.lua"); rawset(GuildOS.UI, "SP", GuildOS.Spacing)   -- the spacing standard (#449)
dofile(ADDON .. "/UI/Forms.lua")
GuildOS.Forms = rawget(GuildOS, "Forms")
dofile(ADDON .. "/UI/ManagementPanel.lua")
-- The real build-once helper (UI/Helpers.lua, issue #493) and a start-up guard that runs what it is given.
do
  local src = assert(io.open(ADDON .. "/UI/Helpers.lua", "rb")):read("*a")
  local body = assert(src:match("\n(function Helpers:BuildSubOnce.-\nend)\n"), "UI:BuildSubOnce in UI/Helpers.lua")
  assert(loadstring("local Helpers = GuildOS.UI\n" .. body))()
end
local startups = {}
function GuildOS:RunStartup(name, _, fn, ...)
  startups[#startups + 1] = name
  local ok = pcall(fn, ...)
  return ok
end
local printed = {}
function GuildOS:Print(s) printed[#printed + 1] = s end

local parent = Frame.new(nil)
local before = created
GuildOS:CreateManagementPanel(parent, nil)
local roomFrames = created - before
-- Issue #493: the room builds the screen it opens on, Ranks; the other fourteen are empty areas until shown.
check(parent.subPanels.ranks.built and not parent.subPanels.engage.built and not parent.subPanels.log.built
  and not parent.subPanels.ban.built and not parent.subPanels.former.built, "only Ranks is built with the room")
check(rawget(GuildOS, "recruitEngagementRefresh") == nil and parent.subPanels.engage.refresh == nil,
  "the Engagement screen is not built until it shows")
-- What other modules call before the screen exists does nothing and raises nothing.
check(pcall(function() GuildOS.RecruitEngagement:GetAggregate() end) and pcall(parent.RefreshActive),
  "a refresh before the build raises nothing")
parent.SelectSub("engage")
check(parent.subPanels.engage.built and parent.activeSub == "engage" and parent.subPanels.engage.panel.shown,
  "a deep link builds the screen it names and shows it")
check(startups[#startups] == "Tab:management/engage", "the build is a /gos debug perf row: " .. tostring(startups[#startups]))
local refresh = GuildOS.recruitEngagementRefresh
check(type(refresh) == "function", "the Engagement tab registers its repaint")
local n = #startups
for _ = 1, 3 do parent.SelectSub("ranks"); parent.SelectSub("engage") end
check(#startups == n, "each screen is built once")
-- What the room used to make at once, measured: every screen built, against the room as it now opens.
do
  local probe = Frame.new(nil)
  local at = created
  GuildOS:CreateManagementPanel(probe, nil)
  local lazy = created - at
  for _, key in ipairs({ "inactive", "suggest", "motd", "log", "ban", "engage", "presets", "bulk", "remind", "marks",
    "audit", "former", "alerts", "alertrules" }) do probe.SelectSub(key) end
  local all = created - at
  check(lazy == roomFrames and lazy < all, "the room opens with fewer frames than all its screens: " .. lazy .. " < " .. all)
  print(string.format("engagement-panel: the Officers' Room opens with %d stub frames; every screen built, %d", lazy, all))
end
-- A screen whose builder raises is refused, said once, and the room stays where it was.
do
  local probe = Frame.new(nil)
  GuildOS:CreateManagementPanel(probe, nil)
  local realBulk = GuildOS.BuildBulkSub
  GuildOS.BuildBulkSub = function() error("boom") end
  printed = {}
  probe.SelectSub("bulk")
  check(probe.activeSub == "ranks" and probe.subPanels.bulk.failed and not probe.subPanels.bulk.panel.shown,
    "a builder that raises leaves the room on Ranks")
  check(#printed == 1 and printed[1]:find("Bulk actions could not start", 1, true), "and says so: " .. tostring(printed[1]))
  probe.SelectSub("bulk")
  check(#printed == 1 and probe.activeSub == "ranks", "once: asked again, it is refused quietly")
  GuildOS.BuildBulkSub = realBulk
end

refresh()
local afterFirst = created
for _ = 1, 300 do refresh() end
check(created == afterFirst, "300 more reports reuse the rows: no new frames (" .. (created - afterFirst) .. " made)")

local engage = parent.subPanels.engage.panel
local function shownRows()
  local n = 0
  local function walk(f)
    for _, c in ipairs(f.children) do
      if rawget(c, "shown") and rawget(c, "nameFS") then n = n + 1 end
      walk(c)
    end
  end
  walk(engage)
  return n
end
check(shownRows() == 40, "every member has a row (" .. shownRows() .. ")")
for i = 31, 40 do rows[i] = nil end
refresh()
check(shownRows() == 30 and created == afterFirst, "fewer members: the extra rows hide, nothing new is made")

-- Off screen, a report draws nothing; showing the tab draws it.
visible = false
rows[1].name = "Renamed"
refresh()
local nameOf1
local function find(f)
  for _, c in ipairs(f.children) do
    local fs = rawget(c, "nameFS"); if fs and rawget(fs, "text") then nameOf1 = nameOf1 or fs.text end
    find(c)
  end
end
find(engage)
check(nameOf1 == "Member1", "a report while the tab is hidden draws nothing")
visible = true
parent.SelectSub("engage")
nameOf1 = nil
find(engage)
check(nameOf1 == "Renamed", "opening the tab draws what came in meanwhile")

-- Who recruited whom: a Recruited column; a member known only to the guild log shows a dash for posts; and with
-- no guild log and no inviter anywhere the recruit columns are dashes and the card says why, not zeros.
local function firstRow()
  local hit
  local function walk(f)
    for _, c in ipairs(f.children) do
      if not hit and rawget(c, "recruitedFS") and rawget(c, "shown") then hit = c end
      walk(c)
    end
  end
  walk(engage)
  return hit
end
local function notes()
  local out = {}
  local function walk(f)
    for _, c in ipairs(f.children) do
      local t = rawget(c, "text")
      if type(t) == "string" then out[#out + 1] = t end
      walk(c)
    end
  end
  walk(engage)
  return table.concat(out, "\n")
end
local totals = { posts7 = 3, invites7 = 2, joins7 = 1, joinsPrev = 0, recruited = 4, conv = 0, postsPrev = 0,
  invitesPrev = 0, top = { { name = "Pia", recruited = 4 } } }
GuildOS.RecruitEngagement.GetAggregate = function()
  return { rows = { { key = "Pia", name = "Pia", reported = false, part = true, posts7 = 0, invites7 = 2, joins7 = 1,
    recruited = 4, last = 1794000000 } }, totals = totals }
end
refresh()
local r1 = firstRow()
check(r1 and r1.recruitedFS.text == "4" and r1.joinsFS.text == "1" and r1.postsFS.text == "-",
  "Recruited shows the guild log's count; no report, no posts to show")
check(r1.statusFS.text == "No report", "and the member is marked as not reporting: " .. tostring(r1.statusFS.text))
check(notes():find("Top recruiters: Pia 4", 1, true), "the top recruiters lead the card")
totals.noLog, totals.top, totals.recruited, totals.joins7 = true, {}, 0, 0
GuildOS.RecruitEngagement.GetAggregate = function()
  return { rows = { { key = "Zed", name = "Zed", part = false, posts7 = 9, invites7 = 0, joins7 = 0, recruited = 0,
    last = 1794000000 } }, totals = totals }
end
refresh()
r1 = firstRow()
check(r1.recruitedFS.text == "-" and r1.joinsFS.text == "-" and r1.postsFS.text == "9",
  "without the guild log, recruits are a dash, not a zero that looks like data")
check(r1.statusFS.text == "Off rotation", "an opted-out member is off the post rotation: " .. tostring(r1.statusFS.text))
check(notes():find("cannot read the game's guild log", 1, true), "and the card says why")

-- Leadership > Ranks (#371). Built row by row, a 943-member guild was a 26,000px scroll child the client
-- did not draw at all, and each roster update stacked another 943 frames on it (3,764 after four, seen in
-- game). Now only the rows that fit exist, refilled from the roster on every refresh and scroll.
local roster = {}
for i = 1, 943 do roster[i] = { "Member" .. i .. "-Realm", "Rank", 1, 60, nil, nil, nil, nil, true, nil, "MAGE" } end
function GetNumGuildMembers() return #roster end
function GetGuildRosterInfo(i) return unpack(roster[i]) end
function GuildOS:GetClassColor() return 1, 1, 1 end
local fauxTotal, fauxShown
FauxScrollFrame_Update = function(_, total, shown) fauxTotal, fauxShown = total, shown end
FauxScrollFrame_GetOffset = function() return 0 end
FauxScrollFrame_OnVerticalScroll = function() end
function GuildOS:SafeCall(fn, ...) return true, fn(...) end   -- let a failing refresh raise here
local beforeRanks = created
parent.SelectSub("ranks")
local firstRanks = created
for _ = 1, 4 do parent.SelectSub("ranks") end
check(created == firstRanks, "four more roster updates make no new frames (" .. (created - firstRanks) .. " made)")
check(firstRanks - beforeRanks < 200, "a 943-member guild gets the rows that fit, not one per member ("
  .. (firstRanks - beforeRanks) .. " frames)")
local named, firstName = 0, nil
local function scanRanks(f)
  for _, c in ipairs(f.children) do
    local fs = rawget(c, "nameFS")
    if fs and rawget(c, "shown") and rawget(fs, "text") then
      named = named + 1
      firstName = firstName or fs.text
    end
    scanRanks(c)
  end
end
scanRanks(parent.subPanels.ranks.panel)
check(fauxTotal == 943 and fauxShown == 14 and named == 14,
  "the list knows all 943 and fills the 14 rows a 400px list holds (" .. named .. ")")
check(firstName == "Member1", "sorted by rank, then name")

-- Leadership > MOTD on WoW: Forever (#377): an addon's GuildSetMOTD is forbidden there, so the field only
-- shows the message and its button opens the game's guild panel, saying why.
function Frame:Disable() self.disabled = true end
function Frame:Enable() self.disabled = false end
local viaGame = true
GuildOS.GuildManager = {
  GetMOTD = function() return "Raid at 8" end, GetGuildInfo = function() return "" end,
  CanSetMOTD = function() return true end, CanSetGuildInfo = function() return true end,
  MOTDNeedsGamePanel = function() return viaGame end,
}
parent.SelectSub("motd")
local motdPanel = parent.subPanels.motd.panel
local motdArea, motdBtn, motdNote = motdPanel.motdArea, motdPanel.motdBtn, motdPanel.motdNote
check(motdArea.edit.disabled and motdBtn.label.text == "Edit in guild panel" and motdBtn.shown
  and motdNote.text == "On WoW: Forever only the game's guild panel can change the message of the day.",
  "on WoW: Forever the MOTD field only shows it, its button opens the game's panel and the note says why")
viaGame = false
parent.SelectSub("motd")
check(not motdArea.edit.disabled and motdBtn.label.text == "Save MOTD" and motdNote.text == "",
  "elsewhere the field is edited and saved from the addon")

-- Officers' Room > Ban list (audit M3): every keystroke in its filter and every ban that syncs in repaints it, and
-- each repaint made a new row of frames per ban. The rows are reused now. Lifting asks first, and Share is
-- offered only for a ban in force while the guild has an alliance on guildos.me (audit B6, B7).
local bans = {}
for i = 1, 30 do bans[i] = { key = "ban" .. i, name = "Banned" .. i, reason = "r", author = "Off", ts = 1 } end
bans[30].expiry = 1   -- a temporary ban that ran out
local lifted, asked = {}, {}
local siteAlliance = false
GuildOS.BanList = {
  List = function() return bans end,
  AllianceBans = function() return nil end,
  StillInGuild = function() return {} end,
  IsShared = function() return false end,
  CanShare = function(_, key) return siteAlliance and key ~= "ban30" end,
  HasSiteAlliance = function() return siteAlliance end,
  ConfirmRemoveKey = function(_, key) asked[#asked + 1] = key end,
  RemoveKey = function(_, key) lifted[#lifted + 1] = key end,
}
GuildOS.BulkActions = { Collect = function() return {} end, Context = function() return {} end }
-- The stub frames answer an unset text with a function: an empty filter.
strtrim = strtrim or function(x) return type(x) == "string" and (x:gsub("^%s+", ""):gsub("%s+$", "")) or "" end
parent.SelectSub("ban")
local banRefresh = parent.subPanels.ban.refresh   -- built with the panel
check(type(banRefresh) == "function", "the ban list registers its repaint")
banRefresh()
local afterBans = created
for _ = 1, 200 do banRefresh() end
check(created == afterBans, "200 repaints of the ban list reuse its rows (" .. (created - afterBans) .. " made)")
local banPanel = parent.subPanels.ban.panel
local function banRows()
  local out = {}
  local function walk(f)
    for _, c in ipairs(f.children) do
      if rawget(c, "cells") and rawget(c, "shown") then out[#out + 1] = c end
      walk(c)
    end
  end
  walk(banPanel)
  return out
end
local shown = banRows()
check(#shown == 30, "every ban has a row (" .. #shown .. ")")
local anyShare = false
for _, r in ipairs(shown) do if r.share.shown then anyShare = true end end
check(not anyShare, "with no alliance on guildos.me, no Share button")
siteAlliance = true
banRefresh()
shown = banRows()
local shareShown = 0
for _, r in ipairs(shown) do if r.share.shown then shareShown = shareShown + 1 end end
check(shareShown == 29, "with one, Share on each ban in force, not on the one that ran out (" .. shareShown .. ")")
for i = 11, 30 do bans[i] = nil end
banRefresh()
check(#banRows() == 10 and created == afterBans, "fewer bans: the extra rows hide, nothing new is made")
local ui = assert(io.open(ADDON .. "/UI/ManagementPanel.lua", "rb")):read("*a")
check(ui:find("GuildOS.BanList:ConfirmRemoveKey(key, who)", 1, true) and not ui:find("BanList:RemoveKey(key) end end)", 1, true),
  "the x asks before it lifts")

-- Officers' Room > Audit Log (the ~150 MB in game): every refresh made a row of frames per log line (up to 1500)
-- and only hid the old ones, and RosterLog fired it on every event, synced or not, with the tab hidden, on every
-- key press in the search and every resize step. Now a virtual list: the rows that fit, refilled; a line arriving
-- while the tab is hidden marks it stale, drawn when it shows. The chips count each kind of line.
do
  local hooks = {}
  function Frame:HookScript(name, fn) hooks[self] = hooks[self] or {}; hooks[self][name] = fn; return self end
  local function fireHook(f, name) local h = hooks[f] and hooks[f][name]; if h then h(f) end end
  function Frame:SetScript(name, fn) rawset(self, "scripts", rawget(self, "scripts") or {}); self.scripts[name] = fn; return self end
  local logLines = {}
  local LOGKIND = { "join", "leave", "kick", "promote", "level", "note", "back", "rename", "gone", "demote" }
  for i = 1, 1500 do
    logLines[i] = { action = LOGKIND[(i % #LOGKIND) + 1], target = "M" .. i, timestamp = 1794000000 - i, id = "l" .. i,
      detail = (i % 3 == 0) and "Raider" or nil }
  end
  GuildOS.GuildManager.GetLog = function() return logLines end
  GuildOS.RosterLog = { Refresh = function(self) if self.uiRefresh then self.uiRefresh() end end }
  function GuildOS.RosterLog:Add(evt) table.insert(logLines, 1, evt); self:Refresh(); return true end
  GuildOS.MemberHistory = { GetLevelMode = function() return "milestones" end, LEVEL_MODES = { "milestones", "all", "off" } }
  -- The real ones make no frame (the stub's every UI call does): a chip's on/off look, a button's variant.
  rawset(GuildOS.UI, "SetSelected", function() end)
  rawset(GuildOS.UI, "SetButtonVariant", function() end)
  local p2 = Frame.new(nil)
  GuildOS.RosterLog.uiRefresh = nil
  GuildOS:CreateManagementPanel(p2, nil)
  check(p2.subPanels.log.refresh == nil and GuildOS.RosterLog.uiRefresh == nil, "the Audit Log is not built with the room")
  check(pcall(GuildOS.RosterLog.Refresh, GuildOS.RosterLog), "a log line before it is built raises nothing")
  -- Former members joins the log's and the ban list's repaints; built first, the Audit Log must not drop its hook.
  local formerCalls = 0
  GuildOS.BuildFormerMembersSub = function()
    local prev = GuildOS.RosterLog.uiRefresh
    GuildOS.RosterLog.uiRefresh = function(...) if prev then prev(...) end; formerCalls = formerCalls + 1 end
  end
  p2.SelectSub("former")
  p2.SelectSub("log")
  local logPanel, logRefresh = p2.subPanels.log.panel, p2.subPanels.log.refresh
  check(type(GuildOS.RosterLog.uiRefresh) == "function", "the log registers its repaint with RosterLog")
  GuildOS.RosterLog:Refresh()
  check(formerCalls == 1, "opened after Former members, the log keeps Former members' hook (" .. formerCalls .. ")")
  local function logRows()
    local out = {}
    local function walk(f)
      for _, c in ipairs(f.children) do
        if rawget(c, "whenFS") and rawget(c, "shown") then out[#out + 1] = c end
        walk(c)
      end
    end
    walk(logPanel)
    return out
  end
  visible = true
  logRefresh()
  local afterLog = created
  check(#logRows() <= 20 and #logRows() > 0, "1500 lines get the rows that fit, not one each (" .. #logRows() .. ")")
  for _ = 1, 5 do logRefresh() end
  check(created == afterLog, "refreshes after the first make no new frames (" .. (created - afterLog) .. ")")
  visible = false
  for i = 1, 50 do GuildOS.RosterLog:Add({ action = "join", target = "H" .. i, timestamp = 1794000000 + i, id = "h" .. i }) end
  check(created == afterLog, "50 lines with the tab hidden make 0 frames (" .. (created - afterLog) .. ")")
  local firstText = logRows()[1] and logRows()[1].descFS.text or ""
  check(not firstText:find("H50", 1, true), "and nothing is drawn while it is hidden")
  visible = true
  fireHook(logPanel, "OnShow")
  check(logRows()[1].descFS.text:find("H50", 1, true) and created == afterLog, "showing it draws what came in meanwhile, with the same rows")
  -- The search: every key press refilters, with the same rows.
  local search
  local function findSearch(f)
    for _, c in ipairs(f.children) do
      if hooks[c] and hooks[c].OnTextChanged then search = search or c end
      findSearch(c)
    end
  end
  findSearch(logPanel)
  check(search ~= nil, "the search box hooks its typing")
  for _, t in ipairs({ "M", "M1", "M12", "M123", "" }) do
    search.text = t
    fireHook(search, "OnTextChanged")
  end
  check(created == afterLog, "typing in the search makes no new frames (" .. (created - afterLog) .. ")")
  -- The chips: counts, and a click filters.
  local chipList = {}
  local function walkChips(f)
    for _, c in ipairs(f.children) do
      if rawget(c, "kind") and rawget(c, "base") then chipList[#chipList + 1] = c end
      walkChips(c)
    end
  end
  walkChips(logPanel)
  check(#chipList == 9, "nine chips: Joins, Leaves, Kicks, Rank changes, Levels, Notes, Returns, Renames, All")
  local byKind = {}
  for _, c in ipairs(chipList) do byKind[c.kind] = c end
  check(byKind.all.label.text == "All (1550)" and byKind.rename.label.text == "Renames (150)"
    and byKind.rank.label.text == "Rank changes (300)" and byKind.join.label.text == "Joins (200)"
    and byKind.leave.label.text == "Leaves (300)", "each chip counts its lines: " .. tostring(byKind.join.label.text))
  byKind.rename.scripts.OnClick(byKind.rename)
  local shownR = logRows()
  local onlyRenames = #shownR > 0
  for _, r in ipairs(shownR) do if r.entry.action ~= "rename" then onlyRenames = false end end
  check(onlyRenames and created == afterLog, "Renames: only the renames, with the same rows")
  byKind.all.scripts.OnClick(byKind.all)
  check(logRows()[1].entry.action ~= nil and #logRows() > 0, "All again")
end

-- ── Suggestions: Keep rank and its Undo (#707) ──────────────────────────
do
  local cand = { key = "Cara-R", markKey = "Cara-R", name = "Cara", fullName = "Cara", rankName = "Member", rankIndex = 4, class = "MAGE", attendance = 95 }
  local keptNow, calls = false, {}
  local gm = GuildOS.GuildManager
  GuildOS.GuildManager = setmetatable({ CanPromote = function() return false end, RowBusy = function() return false end,
    GetSuggestions = function() return { trialsReady = {}, stuckInRank = {}, promoteCandidates = keptNow and {} or { cand },
      rankKept = keptNow and { cand } or {} } end }, { __index = function() return function() end end })
  local marks, rm = GuildOS.MemberMarks, GuildOS.RosterMaint
  GuildOS.RosterMaint = { StuckDays = function() return 90 end }
  GuildOS.MemberMarks = { SetRankKept = function(self, k, v)
    calls[#calls + 1] = { k, v }
    keptNow = v ~= nil
    self.rankRefresh()
    return true
  end }
  -- Buttons with a hover and a rest of their own, as UI:CreateButton sets them, and hooks that run after a script.
  local realHook, realButton, realTip = Frame.HookScript, rawget(GuildOS.UI, "CreateButton"), GameTooltip
  local tip = {}
  GameTooltip = { SetOwner = function() end, AddLine = function() end, Show = function() tip.shown = true end,
    Hide = function() tip.shown = false end }
  function Frame:HookScript(name, fn)
    local was = (rawget(self, "scripts") or {})[name]
    self:SetScript(name, function(...) if was then was(...) end; fn(...) end)
  end
  rawset(GuildOS.UI, "CreateButton", function(_, holder)
    local b = Frame.new(holder)
    b.label = setmetatable({ children = {} }, Frame)
    b.look = "rest"
    b:SetScript("OnEnter", function(self) self.look = "hover" end)
    b:SetScript("OnLeave", function(self) self.look = "rest" end)
    return b
  end)
  local p3 = Frame.new(nil)
  GuildOS:CreateManagementPanel(p3, nil)
  p3.SelectSub("suggest")
  check(not p3.subPanels.suggest.failed, "Suggestions builds")
  p3.subPanels.suggest.refresh()
  local function find(field)
    local hit
    local function walk(f)
      for _, c in ipairs(f.children or {}) do
        if rawget(c, field) and rawget(c, "member") then hit = hit or c end
        walk(c)
      end
    end
    walk(p3.subPanels.suggest.panel)
    return hit
  end
  local row = find("keep")
  check(row and row.member == cand and row.keep.shown, "a candidate's row has Keep rank, for an officer who may not promote too")
  row.keep.scripts.OnEnter(row.keep)
  check(row.keep.look == "hover" and tip.shown, "the pointer on it lights it up and shows why")
  row.keep.scripts.OnLeave(row.keep)
  check(row.keep.look == "rest" and not tip.shown, "off it, the button rests and the tooltip goes")
  row.keep.scripts.OnClick(row.keep)
  check(calls[1][1] == "Cara-R" and calls[1][2] == 4, "its click keeps the rank they hold now")
  local kept = find("undo")
  check(kept and kept.member == cand, "the member goes to the kept card at once")
  kept.undo.scripts.OnClick(kept.undo)
  check(calls[2][1] == "Cara-R" and calls[2][2] == nil and not keptNow, "Undo takes it back")
  Frame.HookScript, GameTooltip = realHook, realTip
  rawset(GuildOS.UI, "CreateButton", realButton)
  GuildOS.GuildManager, GuildOS.MemberMarks, GuildOS.RosterMaint = gm, marks, rm
end

print("engagement-panel: " .. checks .. " checks passed")
