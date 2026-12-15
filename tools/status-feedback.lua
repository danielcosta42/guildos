-- Feedback where the player clicked (issue #597), run against the real Core/Core.lua, Core/Compat.lua,
-- Core/Utils.lua, Core/Data.lua, Core/Style.lua, UI/Spacing.lua, UI/Helpers.lua and UI/Forms.lua:
--   * the result line (UI:CreateStatusLine): green and printed on success, gone after 4 s unless a newer result
--     took its place; red on an error, kept until the next result; a card's line (Card:Status) is a row only
--     while it shows, and lays the board out as it comes and goes;
--   * "x of y" (UI:CountOf), the roster's count, in the paper's ink on a card;
--   * the screens that use them: the roster, Recruitment's cards, the ban list, the presets, Bulk actions, and
--     the empty states of Sessions, Points and Craft orders.
--
--   luajit -e 'ADDON="."' tools/status-feedback.lua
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

local function frame(parent)
  local f = { shown = true, scripts = {}, parent = parent, points = {} }
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  function f:SetShown(on) if on then self:Show() else self:Hide() end end
  function f:IsShown() return self.shown end
  function f:SetScript(name, fn) self.scripts[name] = fn end
  function f:HookScript(name, fn) local p = self.scripts[name]; self.scripts[name] = p and function(...) p(...); fn(...) end or fn end
  function f:GetParent() return self.parent end
  function f:SetText(t) self.text_ = t end
  function f:GetText() return self.text_ end
  function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
  function f:ClearAllPoints() self.points = {} end
  function f:GetStringHeight() return 14 end
  function f:GetStringWidth() return 10 end
  function f:SetWidth(w) self.width = w end
  function f:GetWidth() return self.width or 100 end
  function f:SetHeight(h) self.height = h end
  function f:GetHeight() return self.height or 0 end
  function f:GetFrameLevel() return 1 end
  function f:SetTextColor(r, g, b) self.color = { r, g, b } end
  function f:CreateFontString() return frame(self) end
  function f:CreateTexture() return frame(self) end
  function f:GetRegions() return end
  return setmetatable(f, { __index = function(_, k) if type(k) == "string" and k:match("^%u") then return function() end end end })
end
UIParent = frame()
function CreateFrame(_, _, parent) return frame(parent) end
function hooksecurefunc() end
function GetBuildInfo() return "2.5.5", "70888", "", 20505 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetLocale() return "enUS" end
function GetRealmName() return "Realm" end
function GetServerTime() return 1790000000 end
function GetTime() return 1 end
function UnitFullName() return "Lead", "" end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
STANDARD_TEXT_FONT = "Fonts\\ARIALN.TTF"
CANCEL = "Cancel"
C_PlayerInfo = { ShouldDisplaySurname = function() return false end }
-- The game's timer, run by hand: each call to fire() runs what waited that many seconds.
local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = { d = d, fn = fn } end,
  NewTicker = function() return { Cancel = function() end } end }
local function fire()
  local due = timers
  timers = {}
  for _, t in ipairs(due) do t.fn() end
  return due
end
Enum = { SendAddonMessageResult = {} }
UISpecialFrames, SlashCmdList = {}, {}
local printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }

GuildOSDB = {}
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Core/Data.lua")
dofile(ADDON .. "/Core/Style.lua")
GuildOS.db = { settings = {} }
dofile(ADDON .. "/UI/Spacing.lua")
dofile(ADDON .. "/UI/Helpers.lua")
dofile(ADDON .. "/UI/Forms.lua")
local UI, C, Forms = GuildOS.UI, GuildOS.Colors, GuildOS.Forms

local function near(c, r, g, b) return math.abs(c[1] - r) < 0.01 and math.abs(c[2] - g) < 0.01 and math.abs(c[3] - b) < 0.01 end
local function lastPrinted() return printed[#printed] or "" end

-- ── The result line ─────────────────────────────────────────────────────
local wood = frame(UIParent)
wood.__dark = true
local line = UI:CreateStatusLine(wood)
check(not line:IsShown() and not line:Active(), "a new line shows nothing")
local changes = 0
line.onChange = function() changes = changes + 1 end

line:Ok("Guild invite sent to Nyx.")
local OK, BAD = UI.STATUS_ICON.ok, UI.STATUS_ICON.bad
check(line:IsShown() and line:Active() and line:GetText() == OK .. "Guild invite sent to Nyx.", "a success shows on the line, a tick first")
check(OK:find("ReadyCheck-Ready", 1, true) and BAD:find("ReadyCheck-NotReady", 1, true), "a tick and a cross: never the colour alone")
check(lastPrinted():find("Guild invite sent to Nyx.", 1, true), "and is printed: the chat keeps the history")
check(near(line.color, C.ok.r, C.ok.g, C.ok.b), "in green")
check(changes == 1, "the line says it changed")
check(#timers == 1 and timers[1].d == UI.STATUS_OK_SECONDS and UI.STATUS_OK_SECONDS == 4, "a success is gone after 4 s")
fire()
check(not line:IsShown() and not line:Active() and line:GetText() == "", "4 s later the line is empty")
check(changes == 2, "and says so")

local n = #printed
line:Fail("Enter a player name to invite.")
check(line:IsShown() and near(line.color, C.danger.r, C.danger.g, C.danger.b) and line:GetText() == BAD .. "Enter a player name to invite.",
  "an error shows in red, a cross first")
check(lastPrinted() == "|cffFFD700[GuildOS]|r Enter a player name to invite.", "the chat gets the text alone")
check(#printed == n + 1, "and is printed")
check(#timers == 0, "an error starts no timer: it stays")

line:Ok("Banned Nyx")
check(line:GetText() == OK .. "Banned Nyx" and near(line.color, C.ok.r, C.ok.g, C.ok.b), "the next result takes the error's place")
line:Fail("Officers only.")
fire()   -- the success's timer, after an error took its place
check(line:IsShown() and line:GetText() == BAD .. "Officers only.", "an older success's timer never clears a newer result")

line:Say("Bulk action stopped.", true)
check(line:GetText() == "Bulk action stopped." and #timers == 1, "neutral (a queue stopped): no tick, gone as a success is")
fire()
check(not line:Active(), "and gone")

line:Ok("A", true)
check(lastPrinted() ~= "|cffFFD700[GuildOS]|r A", "quiet: shown, not printed (the chat already has it)")
line:Clear()
check(not line:IsShown() and not line:Active(), "Clear empties it")
fire()

-- On a card (the paper) the statuses take the paper's inks.
local paper = frame(UIParent)
paper.__paper = true
local pline = UI:CreateStatusLine(paper)
pline:Ok("Saved", true)
local ink = UI.STATUS_INK.ok
check(near(pline.color, ink.r, ink.g, ink.b), "on the paper, the paper's green")
pline:Fail("Nope", true)
ink = UI.STATUS_INK.bad
check(near(pline.color, ink.r, ink.g, ink.b), "and the paper's red")
fire()

-- ── A card's line: a row only while it shows ─────────────────────────────
local card = frame(UIParent)
card.__paper = true
card.rows = {}
for k, fn in pairs(Forms.CardMethods) do card[k] = fn end
local laid = 0
card.board = { width = 300, Layout = function() laid = laid + 1 end }
local cline = card:Status()
check(#card.rows == 1 and card.rows[1].obj == cline, "Card:Status adds the line as the card's next row")
check(not card.rows[1].shown(), "an empty line takes no room")
cline:Fail("Already posting to: Trade", true)
check(card.rows[1].shown() and laid == 1, "a result makes it a row and lays the board out")
check(card.rows[1].place(cline, 260) == 14 and cline.width == 260, "the row wraps at the card's width")
cline:Ok("Recruitment message updated.", true)
check(laid == 2, "each result lays it out")
fire()
check(not card.rows[1].shown() and laid == 3, "gone, the board is laid out without it")

-- The way back (undo-support): a button beside a success, for as long as it shows.
local undone = 0
cline:Ok("Bulk actions done: 3 done, 0 waiting for the roster, 0 skipped.", true, { "Undo", function() undone = undone + 1 end })
local undoBtn = cline.actButton()
check(undoBtn and undoBtn:IsShown() and undoBtn.label:GetText() == "Undo", "a success with a way back shows its button")
check(card.rows[1].place(cline, 260) >= UI.SP.HIT, "the row is as tall as the button")
check(#timers == 0, "a line with a way back never goes on a timer (WCAG 2.2.1)")
undoBtn.scripts.OnClick()
check(undone == 1 and not cline:Active() and not undoBtn:IsShown(), "a click runs it once and the line goes")
cline:Ok("Saved", true)
check(not undoBtn:IsShown(), "a success with no way back shows no button")
fire()

-- ── "x of y" ─────────────────────────────────────────────────────────────
local s = UI:CountOf(12, 340, wood)
check(s == "|cfff6e9cf12|r of 340", "on the wood, the roster's count as it always read (got " .. s .. ")")
s = UI:CountOf(3, 40, paper)
local pi = C.paperInk
check(s == string.format("|cff%02x%02x%02x3|r of 40", math.floor(pi.r * 255 + 0.5), math.floor(pi.g * 255 + 0.5),
  math.floor(pi.b * 255 + 0.5)), "on the paper, the shown count in the paper's ink (got " .. s .. ")")
check(UI:CountOf(nil, nil) == "|cfff6e9cf0|r of 0", "nothing to count reads 0 of 0")

-- ── The screens that use them ───────────────────────────────────────────
local function read(p) return assert(io.open(ADDON .. "/" .. p, "rb")):read("*a") end
local function has(p, text) return read(p):find(text, 1, true) ~= nil end

local roster = read("UI/RosterFrame.lua")
check(roster:find("UI:CountOf(shown, numTotal, self.resultText)", 1, true), "the roster counts with UI:CountOf")
check(roster:find("statusLine:SetAllPoints(resultText)", 1, true), "the roster's result line sits where \"N of M\" is")
check(roster:find('RosterResult(host, true, string.format(L["Guild invite sent to %s."]', 1, true)
  and roster:find('RosterResult(host, false, L["Enter a player name to invite."])', 1, true), "the invite says its result there")
check(roster:find('RosterResult(nil, true, L["Note added for "]', 1, true), "an officer note added from a row too")
check(roster:find("line.countAt ~= shown then line:Clear()", 1, true), "a new count (filters, search) clears the line over it, a red one too")
for _, card in ipairs({ "postResult", "msgResult", "chanResult", "welcomeResult", "aiResult" }) do
  check(roster:find(card .. " = ", 1, true) and roster:find(card .. ":", 1, true), "Recruitment's " .. card .. " card has its result line")
end
for _, old in ipairs({ 'GuildOS:Print(L["Recruitment message updated."])', 'GuildOS:Print(L["Discord link updated."])',
  'GuildOS:Print(L["Welcome message updated."])', 'GuildOS:Print(string.format(L["Interval set to %ds."]',
  'GuildOS:Print(L["Already posting to:' }) do
  check(not roster:find(old, 1, true), "no longer only in chat: " .. old)
end
check(has("UI/ManagementPanel.lua", "local banResult = formCard:Status()")
  and has("UI/ManagementPanel.lua", 'banResult:Ok(L["Banned "] .. n)'), "a ban says it on its card")
check(has("UI/ManagementPanel.lua", "local presetResult = card:Status()")
  and has("UI/ManagementPanel.lua", 'presetResult:Fail(L["No members match this preset."])')
  , "the presets say Apply's result")
check(has("UI/BulkPanel.lua", "local startResult = card:Status()")
  and has("UI/BulkPanel.lua", 'startResult:Fail(BA:WhyText(why or "empty"))'), "Bulk actions says why Start did not start")
check(has("UI/BulkPanel.lua", 'startResult:Ok(text, true, { L["Undo"], function() undo(back, keys) end })')
  and has("UI/BulkPanel.lua", 'local UNDO = { promote = "demote", demote = "promote" }'),
  "a promotion or a demotion through offers Undo: the same members the other way; a removal does not")
check(has("UI/BulkPanel.lua", 'panel:HookScript("OnHide", function() if startResult.act then startResult:Clear() end end)')
  and has("UI/BulkPanel.lua", "elseif startResult.act then startResult:Clear() end"),
  "Undo stays until the next queue starts or the panel closes")
check(has("UI/ManagementPanel.lua", 'presetResult:Say(L["Bulk action stopped."])'), "Stop is neutral, not a success")
check(has("UI/BulkPanel.lua", "UI:CountOf(#preview, GetNumGuildMembers() or 0, summary)"), "Bulk actions' preview says x of y")
check(has("UI/FeaturePanels.lua", 'UI:CreateEmptyState(sessCard, "R", 380)')
  and has("UI/FeaturePanels.lua", "sessionContent.showAll()"), "Sessions with none: the empty state, and All while only 25-man show")
check(has("UI/PointsPanel.lua", 'UI:CreateEmptyState(body, "0", 380)'), "Points with none: the empty state")
check(has("UI/CraftOrdersPanel.lua", 'UI:CreateEmptyState(area, "?", 300)')
  and has("UI/CraftOrdersPanel.lua", 'q:Select("open")'), "Craft orders with none: the empty state, and the open orders from For me")

print("status-feedback: " .. checks .. " checks passed")
