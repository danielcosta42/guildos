-- The Loot window and its dropdown (issue #346), the real UI files on the real modules under a stubbed
-- client, in both interface styles (the flat "guildos" one and "forever"):
--   * the dropdown: a button that shows the value chosen, a list under it that a click opens, a click
--     on a row chooses, a click outside or Escape closes, and a long list scrolls;
--   * the Loot window: an officer edits the rule (the model, its settings, the answers) and the accounts
--     (the award row, the points' settings) of the guild or of a core; a member reads the rule as
--     players will read it and the standings, and edits nothing;
--   * no loot setting is reachable from two places: Settings > Loot and the core's Config tab only
--     point to the window, and the code that writes each setting is in one UI file;
--   * the master looter's table: the boss's items with where each stands, the candidates in the rule's
--     order with why each is there, the decision in a sentence that follows that order, an Award
--     button whose label says who (the relabel that never showed), End now, Disenchant, Cancel, the
--     night's awards and Undo; every way in (the loot window, a roll announced, a bag click);
--   * the raider's popup: the item and what it is, what the player wears there, where they stand in
--     the rule (reserve, lists, counters, points and what entering costs), the rule's buttons and the
--     line that names the rule;
--   * Raids › Cores: the list with size, fill and origin, the header with origin and the raid's mark,
--     the sub-tabs, the role meters, the role as a dropdown, the guests of the night, the Discord's
--     notes, the format and the penalties that say when they are saved, the columns that drop;
--   * the core sign-up: one card a core with where the player stands always in sight (Cancel request
--     shown with no hover), when it raids and who leads it, its loot rule in one line;
--
--   luajit -e 'ADDON="."' tools/loot-window.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local checks = 0
local STYLE = "guildos"
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL (" .. STYLE .. "): " .. tostring(what) .. "\n")
    os.exit(1)
  end
end

-- ── A frame that keeps what the screens read back, and takes anything else ──
local Frame = {}
local VERBS = { "Set", "Get", "Is", "Clear", "Enable", "Register", "Unregister", "Raise", "Lower", "Start", "Stop", "Add" }
local allFrames
local function newFrame(kind, parent, name)
  local f = setmetatable({ kind = kind, parent = parent, children = {}, scripts = {}, shown = true, w = 0, h = 0,
                           enabled = true, alpha = 1, name = name, points = {} }, { __index = function(_, k)
    if Frame[k] then return Frame[k] end
    if type(k) ~= "string" then return nil end
    for _, verb in ipairs(VERBS) do
      if k:find("^" .. verb) then return function() end end
    end
    return nil
  end })
  if parent and parent.children then parent.children[#parent.children + 1] = f end
  allFrames[#allFrames + 1] = f
  if name then _G[name] = f end
  return f
end
function Frame:SetSize(w, h) self.w, self.h = w, h end
function Frame:SetWidth(w) self.w = w end
function Frame:SetHeight(h) self.h = h end
function Frame:GetWidth() return self.w end
function Frame:GetHeight() return self.h end
function Frame:GetParent() return self.parent end
function Frame:GetName() return self.name end
function Frame:IsShown() return self.shown end
function Frame:IsVisible()
  local f = self
  while f do
    if not f.shown then return false end
    f = f.parent
  end
  return true
end
function Frame:Show()
  local was = self.shown
  self.shown = true
  if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function Frame:Hide()
  local was = self.shown
  self.shown = false
  if was and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function Frame:SetShown(v) if v then self:Show() else self:Hide() end end
function Frame:SetScript(name, fn) self.scripts[name] = fn end
function Frame:GetScript(name) return self.scripts[name] end
function Frame:HookScript(name, fn)
  local prev = self.scripts[name]
  self.scripts[name] = prev and function(...) prev(...); fn(...) end or fn
end
function Frame:SetPoint(...) self.points[#self.points + 1] = { ... } end
function Frame:ClearAllPoints() self.points = {} end
function Frame:CreateTexture() return newFrame("Texture", self) end
function Frame:CreateFontString() return newFrame("FontString", self) end
function Frame:SetText(t) self.text = t; if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self, false) end end
function Frame:GetText() return self.text or "" end
function Frame:GetStringWidth() return #(self.text or "") * 6 end
function Frame:GetStringHeight() return 12 end
function Frame:SetFont() return true end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:SetFrameLevel(l) self.level = l end
function Frame:SetAlpha(a) self.alpha = a end
function Frame:GetAlpha() return self.alpha end
function Frame:Enable() self.enabled = true; if self.scripts.OnEnable then self.scripts.OnEnable(self) end end
function Frame:Disable() self.enabled = false; if self.scripts.OnDisable then self.scripts.OnDisable(self) end end
function Frame:SetEnabled(v) if v then self:Enable() else self:Disable() end end
function Frame:IsEnabled() return self.enabled end
function Frame:IsMouseOver() return false end
function Frame:HasFocus() return false end   -- the shared field's hint asks it (UI:CreateInput, #371)
function Frame:SetChecked(v) self.checked = v and true or nil end
function Frame:GetChecked() return self.checked end
function Frame:SetTexture(t) self.texture = t end
function Frame:SetScrollChild(c) self.scrollChild = c end
function Frame:SetBackdrop(b) self.backdrop = b end
function Frame:SetResizeBounds(w, h) self.minBounds = { w, h } end
function Frame:SetBackdropBorderColor(r, g, b) self.border = { r, g, b } end
function Frame:SetBackdropColor(r, g, b, a) self.bg = { r, g, b, a } end
function Frame:SetTextColor(r, g, b) self.color = { r, g, b } end
function Frame:SetVerticalScroll(v) self.vscroll = v end
function Frame:SetFrameStrata(s) self.strata = s end
-- Only the ones shown: a screen hides what it drew before, and what is hidden needs nothing more.
function Frame:GetChildren()
  local out = {}
  for _, c in ipairs(self.children) do
    if c.shown and c.kind ~= "FontString" and c.kind ~= "Texture" then out[#out + 1] = c end
  end
  return unpack(out)
end
function Frame:GetRegions()
  local out = {}
  for _, c in ipairs(self.children) do
    if c.shown and (c.kind == "FontString" or c.kind == "Texture") then out[#out + 1] = c end
  end
  return unpack(out)
end

-- Every visible button with this label under `root`, or every one anywhere.
local function walk(f, visit)
  visit(f)
  for _, c in ipairs(f.children) do walk(c, visit) end
end
local function buttons(root, label)
  local out = {}
  walk(root, function(f)
    if f.kind == "Button" and f:IsVisible() and f.label and f.label.text == label then out[#out + 1] = f end
  end)
  return out
end
local function click(root, label, nth)
  local b = buttons(root, label)[nth or 1]
  check(b ~= nil and b.scripts.OnClick ~= nil, "there is a button \"" .. label .. "\" to click")
  CLOCK = CLOCK + 1   -- a click a second: the loot table lets one go right after its button changed (#722)
  b.scripts.OnClick(b)
  return b
end
local function texts(root)
  local out = {}
  walk(root, function(f)
    if f.kind == "FontString" and f:IsVisible() and f.text and f.text ~= "" then out[#out + 1] = f.text end
  end)
  return table.concat(out, "\n")
end
local function shows(root, text) return texts(root):find(text, 1, true) ~= nil end

-- ── The client ──────────────────────────────────────────────────────────
local function load(style)
  allFrames = {}
  STYLE = style
  UIParent = newFrame("Frame")
  UIParent:SetSize(1920, 1080)
  function CreateFrame(kind, name, parent) return newFrame(kind, parent, name) end
  GameTooltip = newFrame("GameTooltip")
  UISpecialFrames = {}
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  RAID_CLASS_COLORS = { MAGE = { r = 0.4, g = 0.8, b = 1 } }
  STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
  function hooksecurefunc() end
  function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
  WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
  function GetLocale() return "enUS" end
  function GetRealmName() return "Realm" end
  function UnitName(unit) if unit == "player" then return "Lead" end end
  function UnitClass() return "Mage", "MAGE" end
  function GetServerTime() return 1791000000 end
  CLOCK = 100
  function GetTime() return CLOCK end
  time, date = os.time, os.date
  function strtrim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
  format, strlower = string.format, string.lower
  function wipe(t) for k in pairs(t) do t[k] = nil end return t end
  function tContains(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
  C_Timer = { After = function(_, fn) fn() end, NewTicker = function() return { Cancel = function() end } end,
              NewTimer = function() return { Cancel = function() end } end }
  function UIFrameFadeIn() end
  function IsInGuild() return true end
  function IsInRaid() return false end
  function GetNumGroupMembers() return 0 end
  function GetNumGuildMembers() return 0 end
  function SendChatMessage() end
  GuildOSDB = {}
  C_Texture = nil
  if style == "forever" then
    local atlases = {}
    for line in io.lines(ADDON .. "/tools/data/forever-atlas-elements.txt") do
      if not line:find("^#") then atlases[(line:gsub(" %*$", "")):lower()] = true end
    end
    C_Texture = { GetAtlasInfo = function(n) return atlases[tostring(n):lower()] and { width = 32, height = 32 } or nil end }
    GuildOSDB.style = "forever"
  end
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Data.lua")
  dofile(ADDON .. "/Core/Style.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  GuildOS.Style:Resolve()
  dofile(ADDON .. "/UI/Spacing.lua")
  dofile(ADDON .. "/UI/Helpers.lua")
  dofile(ADDON .. "/UI/Layout.lua")
  GuildOS.Print = function() end
  GuildOS.SafeCall = function(_, fn, ...) return fn(...) end   -- an error in a paint fails the test, loudly
  check(GuildOS.Style.current == "salao", "the Salão's one look on the " .. style .. " client")
  return GuildOS.UI
end

-- ── 1. The dropdown ─────────────────────────────────────────────────────
local function dropdown(UI)
  local parent = newFrame("Frame", UIParent)
  local dd = UI:CreateDropdown(parent, 160, 22)
  check(dd.kind == "Button" and dd.label and dd.w >= 160, "a dropdown is a button of the width asked")
  local picked = {}
  dd.onSelect = function(_, v) picked[#picked + 1] = v end
  dd:SetPlaceholder("Pick one")
  check(dd.label.text == "Pick one", "with nothing chosen it says so")
  dd:SetOptions({ { value = "near", text = "Nearest" }, { value = "up", text = "Up" }, { value = "down", text = "Down" } })
  dd:SetValue("up")
  check(dd.label.text == "Up" and dd:GetValue() == "up" and #picked == 0, "SetValue shows the value and tells nobody")
  check(UI:DropdownOpenFor() == nil, "the list is closed until a click")

  dd.scripts.OnClick(dd)
  local list = _G.GuildOSDropdownList
  check(list and list:IsShown() and UI:DropdownOpenFor() == dd, "a click opens the shared list, for this dropdown")
  check(list.strata == "FULLSCREEN_DIALOG", "the list is a popup over the window")
  local anchored = list.points[1]
  check(anchored and anchored[1] == "TOPLEFT" and anchored[2] == dd and anchored[3] == "BOTTOMLEFT", "anchored under its button")
  check(tContains(UISpecialFrames, "GuildOSDropdownList"), "Escape closes it, as every window of the addon")
  local rows = {}
  for _, r in ipairs(list.rows) do if r:IsShown() then rows[#rows + 1] = r end end
  check(#rows == 3 and rows[1].label.text == "Nearest" and rows[2].label.text == "Up" and rows[3].label.text == "Down",
    "one row an option, in their order")
  check(rows[2].mark:IsShown() and not rows[1].mark:IsShown(), "the value chosen is marked")
  check(list.h == 3 * 22 + 8, "the list is as tall as its rows, 4px in (#449)")
  rows[3].scripts.OnClick(rows[3])
  check(dd:GetValue() == "down" and dd.label.text == "Down" and picked[1] == "down", "a click on a row chooses it and says so")
  check(not list:IsShown() and not list.catcher:IsShown() and UI:DropdownOpenFor() == nil, "and closes the list")

  dd.scripts.OnClick(dd)
  check(list:IsShown() and list.catcher:IsShown(), "open again, a sheet catches the clicks outside it")
  list.catcher.scripts.OnClick(list.catcher)
  check(not list:IsShown() and #picked == 1, "a click outside closes it and chooses nothing")
  dd.scripts.OnClick(dd)
  dd.scripts.OnClick(dd)
  check(not list:IsShown(), "a second click on the button closes it")
  dd.scripts.OnClick(dd)
  list:Hide()   -- what Escape does to a frame of UISpecialFrames
  check(not list.catcher:IsShown() and UI:DropdownOpenFor() == nil, "Escape closes it whole")
  dd.scripts.OnClick(dd)
  parent:Hide()
  dd.scripts.OnHide(dd)
  check(not list:IsShown(), "and so does the button going away with its window")
  parent:Show()

  -- A long list scrolls, and a second dropdown reuses the list.
  local many = UI:CreateDropdown(parent, 120, 22)
  local opts = {}
  for i = 1, 25 do opts[i] = { value = i, text = "Option " .. i } end
  many:SetOptions(opts)
  many:SetValue(7)
  many.scripts.OnClick(many)
  check(UI:DropdownOpenFor() == many and list.h == 10 * 22 + 8, "past ten rows the list keeps ten rows tall")
  check(list.scroll.scrollChild == list.child and list.child.h == 25 * 22, "and scrolls the rest")
  local shown = 0
  for _, r in ipairs(list.rows) do if r:IsShown() then shown = shown + 1 end end
  check(shown == 25, "every option has its row")
  list.rows[7].scripts.OnClick(list.rows[7])
  check(many:GetValue() == 7 and dd:GetValue() == "down", "a choice is the owner's, not the other dropdown's")
  dd.scripts.OnClick(dd)
  shown = 0
  for _, r in ipairs(list.rows) do if r:IsShown() then shown = shown + 1 end end
  check(shown == 3, "the rows a shorter list does not need are hidden")
  dd:Close()
  check(not list:IsShown(), "Close closes it from code")

  -- A value with a colour of its own (an item quality) keeps it on the button.
  local q = UI:CreateDropdown(parent, 120, 22)
  q:SetOptions({ { value = 4, text = "Epic", color = { r = 0.64, g = 0.21, b = 0.93 } } })
  q:Select(4)
  check(q.label.color and math.abs(q.label.color[1] - 0.64) < 1e-6, "a coloured option paints the button's label")
  -- A disabled option cannot be chosen.
  q:SetOptions({ { value = 1, text = "One" }, { value = 2, text = "Two", disabled = true } })
  q.scripts.OnClick(q)
  check(not list.rows[2]:IsEnabled() and list.rows[1]:IsEnabled(), "a disabled option's row cannot be clicked")
  q:Close()

  -- The Save button that says whether the box holds what was saved.
  local box = newFrame("EditBox", parent)
  box:SetText("30")
  local saved = 0
  local btn = UI:AttachSaveButton(box, function() saved = saved + 1 end, { state = true })
  check(btn.label.text == "Saved" and not btn:IsEnabled(), "a box with nothing typed reads Saved")
  box.text = "45"
  box.scripts.OnTextChanged(box, true)
  check(btn.label.text == "Save" and btn:IsEnabled(), "typing turns it back into Save")
  btn.scripts.OnClick(btn)
  check(saved == 1 and btn.label.text == "Saved" and not btn:IsEnabled(), "and saving says so")
end


-- ── 2. The Loot window ──────────────────────────────────────────────────
local officer = true
local function loadModules()
  dofile(ADDON .. "/Modules/CoreManager.lua")
  dofile(ADDON .. "/Modules/Points.lua")
  dofile(ADDON .. "/Modules/LootRule.lua")
  dofile(ADDON .. "/Modules/LootMaster.lua")
  dofile(ADDON .. "/Modules/LootHandover.lua")
  GuildOS.db = { settings = { lootSystem = "rolls", modules = {} }, members = {}, altLinks = {}, cores = {},
    lootHistory = {}, lootMaster = { awardHistory = {} }, points = {},
    raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
  GuildOS.IsOfficer = function() return officer end
  GuildOS.IsOfficerByName = function() return officer end
  GuildOS.Points:Initialize()
  GuildOS.LootMaster:LoadCfg()
  GuildOS.Wishlist = { GetItemInterest = function() return nil end }   -- what the Lists tab and the popup read
  GuildOS.LootMasterStatus = function() return "Master Loot: Lead" end   -- Core/Commands.lua's
  dofile(ADDON .. "/UI/FeaturePanels.lua")
  dofile(ADDON .. "/UI/SettingsPanel.lua")
  dofile(ADDON .. "/UI/LootWindow.lua")
  dofile(ADDON .. "/UI/PointsPanel.lua")
  dofile(ADDON .. "/UI/CorePanel.lua")
  GuildOS.CreateRolePicker = function(_, parent) return newFrame("Frame", parent) end
  UI_OPENED = nil
  GuildOS.UI.OpenWindow = function(_, id, sub, filter) UI_OPENED = { id, sub, filter } return true end
end

-- Lay the scroll children out as the client would: the stub has no layout engine.
local function sized(root, w)
  walk(root, function(f)
    if f.kind == "ScrollFrame" then f:SetSize(w, 400) end
    if f.scrollChild then f.scrollChild:SetWidth(w - 12) end
  end)
end

local function lootWindow(width)
  local box = newFrame("Frame", UIParent)
  box:SetSize(width or 680, 470)
  GuildOS:CreateLootWindow(box)
  sized(box, (width or 680) - 40)
  return box
end

-- The frames of `root` that carry `field` (a setting's key, a dropdown's role), visible ones only.
local function tagged(root, field, value)
  local out = {}
  walk(root, function(f)
    if f:IsVisible() and f[field] ~= nil and (value == nil or f[field] == value) then out[#out + 1] = f end
  end)
  return out
end
local function typeAndSave(box, text)
  box.text = text
  box.scripts.OnTextChanged(box, true)
  box.saveButton.scripts.OnClick(box.saveButton)
end

local function lootTab(UI)
  loadModules()
  local LM, LR, CM, P = GuildOS.LootMaster, GuildOS.LootRule, GuildOS.CoreManager, GuildOS.Points

  -- The officer's Rule tab, on the guild.
  local win = lootWindow()
  check(type(win.SelectSub) == "function" and win.ActiveSub() == "rule", "the tab opens on Rule, and takes a deep link")
  local rule = win.panels.rule
  rule.Draw("")
  check(#buttons(rule, "MS > OS +1") == 1 and #buttons(rule, "DKP / Points") == 1 and #buttons(rule, "Add answer") == 1,
    "an officer sees the models as a list and the answers' editor")
  check(#tagged(rule, "isScope") == 1, "and a selector: the guild or a core")
  -- Audit R8, B16: no TMB among them (it was the wishlist), and the choice says it plays without the site's rule.
  check(#buttons(rule, "TMB") == 0 and #buttons(rule, "Wishlist") == 1 and shows(rule, "Without a rule from the site, use:"),
    "no TMB model, and the models are what plays without a rule from the site")
  check(shows(rule, "Who may ask.") and shows(rule, "Who takes it.") and shows(rule, "The higher roll"),
    "and the rule as players will read it, in the rule's order")
  check(shows(rule, "How it is handed over."), "and how the item is handed over: the master looter's Award click (#554)")
  check(not GuildOS.LootRule:Active().decide or GuildOS.LootRule:Active().decide.by ~= "auto"
    or shows(rule, "The order names the winner in the raid; the master looter still clicks Give to hand the item over. The game moves loot only from that click."),
    "where the order decides, the editor says the Award click still hands the item over (#554)")

  -- Retail's loot council by trade (issue #185) has its one button on the Rule tab since #367, on the
  -- terms Settings' quick button had: its module exists (retail only: Modules/TradeCouncil.lua returns
  -- early anywhere else) and GuildOS runs the guild's loot. Every member's, as it was.
  do
    dofile(ADDON .. "/Modules/TradeCouncil.lua")
    check(GuildOS.TradeCouncil == nil and #buttons(rule, "Loot Council") == 0 and rule.content.councilButton == nil,
      "no loot council on this client, and no button for it on the Rule tab")
    local opened = 0
    GuildOS.TradeCouncil = {}   -- the module, as retail has it
    GuildOS.ShowTradeCouncil = function() opened = opened + 1 end
    rule.Draw("")
    local council = buttons(rule, "Loot Council")
    check(#council == 1 and council[1] == rule.content.councilButton and council[1].variant == "secondary",
      "with the module: one Loot Council button on the Rule tab, a secondary one")
    click(rule, "Loot Council")
    check(opened == 1, "which opens the loot council")
    officer = false
    rule.Draw("")
    check(#buttons(rule, "Loot Council") == 1, "a member has it too: offering an item, answering one")
    officer = true
    local sys = GuildOS.db.settings.lootSystem
    GuildOS.db.settings.lootSystem = "external"
    rule.Draw("")
    check(not GuildOS:LootSystemActive() and #buttons(rule, "Loot Council") == 0 and rule.content.councilButton == nil,
      "none while the guild's loot is another addon's (External / Off)")
    GuildOS.db.settings.lootSystem = sys
    GuildOS.TradeCouncil, GuildOS.ShowTradeCouncil = nil, nil
    rule.Draw("")
    check(#buttons(rule, "Loot Council") == 0, "and none again without the module")
  end

  local wl = tagged(rule, "lootKey", "wishlistOnlyMode")
  check(#wl == 1, "the wishlist-only switch is here, once")
  wl[1].onChanged(wl[1], true)
  check(GuildOS.db.lootMaster.wishlistOnlyMode == true and LM.WISHLIST_ONLY_MODE == true, "and writes the key it always did")
  local thr = tagged(rule, "lootKey", "lootThreshold")[1]
  check(thr and thr.options and #thr.options == 4, "the loot threshold is a dropdown of the four qualities")
  thr:Select(4)
  check(GuildOS.db.lootMaster.lootThreshold == 4 and LM:GetLootThreshold() == 4, "a choice saves it")
  local dur = tagged(rule, "lootKey", "rollDuration")[1]
  check(dur and dur.saveButton.label.text == "Saved", "the roll duration's box shows it is saved")
  typeAndSave(dur, "45")
  check(GuildOS.db.lootMaster.rollDuration == 45 and LM.ROLL_DURATION == 45, "a typed duration is saved")
  typeAndSave(dur, "500")
  check(GuildOS.db.lootMaster.rollDuration == 45 and dur.text == "45", "one out of bounds is refused, and the box says what holds")
  -- The tiebreakers (issue #778): what the rule in force does, a loot system's or a saved one.
  local function switch(key) return tagged(rule, "lootKey", key)[1] end
  check(switch("attTiebreaker").checked and switch("recvPenalty").checked, "the free roll counts both, and says so")
  switch("attTiebreaker").onChanged(nil, false)
  check(not LR:OrdersBy("attendance", LR:For("")) and not switch("attTiebreaker").checked, "off: attendance leaves the order")
  switch("attTiebreaker").onChanged(nil, true)
  check(LR:AddResponse("SELL", "sell") and LR:IsSaved(""), "an answer added: the rule is a saved one")
  GuildOS.db.lootMaster.attTiebreaker = false   -- turned off on a version from before, when it changed nothing
  rule.Draw("")
  check(switch("attTiebreaker").checked and shows(rule, "This was turned off before") and shows(rule, "A saved rule is in force."),
    "a saved rule that counts attendance says so, whatever the setting says")
  switch("attTiebreaker").onChanged(nil, true)
  check(not shows(rule, "This was turned off before"), "kept on by choice: the note goes")
  switch("attTiebreaker").onChanged(nil, false)
  check(not LR:OrdersBy("attendance", LR:For("")) and not switch("attTiebreaker").checked and #LR:For("").responses == 3,
    "off: attendance leaves the saved rule, whose answers stay")
  typeAndSave(switch("minAttendancePct"), "60")
  check(LR:MinAttendance(LR:For("")) == 60 and switch("minAttendancePct").text == "60", "the least attendance is the saved rule's")
  check(not switch("rollDuration") and #tagged(rule, "ruleKey", "time") == 1, "a saved rule shows one time to answer, not two")
  click(rule, "Back to the loot system's rule")
  check(not LR:IsSaved("") and switch("rollDuration") and not switch("attTiebreaker").checked, "the loot system's rule keeps the choices")
  typeAndSave(switch("minAttendancePct"), "0")
  click(rule, "MS > OS +1")
  check(GuildOS:GetLootSystem("") == "plus1", "a model is a click")
  check(not switch("attTiebreaker") and not switch("recvPenalty"), "a system that reads no tiebreaker shows no switch for one")
  rule.Draw("")
  check(shows(rule, "The answer: MS > OS") and shows(rule, "Who holds less +1"), "and what players read follows it")

  -- At the window's narrow band an answer's controls wrap instead of running past the edge.
  local ruleContent = rule.content
  ruleContent:SetWidth(480)
  rule.Draw("")
  local past = 0
  walk(ruleContent, function(f)
    if f:IsVisible() and (f.kind == "Button" or f.kind == "EditBox") and f.points[1] and f.points[1][1] == "TOPLEFT"
      and type(f.points[1][2]) == "number" and f.points[1][2] + f.w > 480 then past = past + 1 end
  end)
  check(past == 0, "at 480px nothing of the editor runs past the edge (" .. past .. " did)")
  ruleContent:SetWidth(628)

  -- A core's rule: Follow the guild, its own model, and the way to its accounts.
  check(CM:Create("Alpha"), "a core")
  local scope = tagged(rule, "isScope")[1]
  scope:Select("Alpha")
  check(#buttons(rule, "Follow the guild") == 1, "a core offers to follow the guild: " .. #buttons(rule, "Follow the guild"))
  check(shows(rule, "Following the guild"), "a core follows the guild until it picks: " .. texts(rule):sub(1, 300))
  click(rule, "DKP / Points")
  check(CM:GetLootSystem("Alpha") == "dkp" and GuildOS:GetLootSystem("") == "plus1", "its pick is its own")
  check(#buttons(rule, "Open Accounts") == 1, "a model on points says its settings are in Accounts")
  click(rule, "Open Accounts")
  check(win.ActiveSub() == "accounts" and win.panels.accounts.Scope() == "Alpha", "and opens them, on that core")

  -- The officer's Accounts: the award row, on the core picked.
  local acc = win.panels.accounts
  sized(acc, 640)
  acc.Refresh()
  local who
  walk(acc, function(f) if f.kind == "EditBox" and f:IsVisible() and not who then who = f end end)
  local reason = tagged(acc, "isReason")[1]
  check(who and reason and #buttons(acc, "Award") == 1 and #buttons(acc, "Charge") == 1, "who, a reason, Award and Charge")
  check(reason.options[#reason.options].text == "Other (type it)", "the reason is a named one, or typed")
  who.text = "Ana"
  local amount
  walk(acc, function(f) if f.kind == "EditBox" and f:IsVisible() and f ~= who and not amount then amount = f end end)
  amount.text = "10"
  click(acc, "Award")
  check(P:InCore("Alpha", P.Get, P, P:KeyOf("Ana")) == 10 and P:Get(P:KeyOf("Ana")) ~= 10, "an award lands in the core's pool")
  amount.text = "3"
  click(acc, "Charge")
  check(P:InCore("Alpha", P.Get, P, P:KeyOf("Ana")) == 7, "and a charge too")
  check(shows(acc, "Ana") and shows(acc, "7"), "the standings show it")
  P:InCore("Alpha", P.SetReason, P, "don", "Donation", 5, 2)
  acc.Refresh()
  check(reason.options[1].text == "Donation: 5 points, up to 2 a week", "a named reason is offered with its points and its cap")
  reason:Select("don")
  who.text, amount.text = "Bo", "3"
  click(acc, "Award")
  check(P:InCore("Alpha", P.Get, P, P:KeyOf("Bo")) == 2, "given three times, held to its cap of two a week")
  click(acc, "Account settings")
  local boss = tagged(acc, "pointsKey", "bossAward")[1]
  check(boss and #buttons(acc, "Back to the standings") == 1, "the points' settings are behind one button")
  typeAndSave(boss, "15")
  check(P:GetDBForCore("Alpha").config.bossAward == 15 and P:GetDBForCore("").config.bossAward ~= 15, "and save on the core's pool")
  -- The refund to the losers (Discord 1569080957267353680): right under the entry cost, greyed out with its reason
  -- while entering costs nothing, live as soon as an entry cost is saved.
  local entry = tagged(acc, "pointsKey", "entryCost")[1]
  local refund = tagged(acc, "pointsKey", "refundPct")[1]
  check(entry and refund and refund.points[1][3] < entry.points[1][3] and entry.points[1][3] - refund.points[1][3] <= 30,
    "the losers' refund sits right under the cost to enter a roll")
  typeAndSave(entry, "0")
  check(refund.pointsOff and refund.pointsHint.text:find("Only works with a cost to enter a roll", 1, true),
    "no entry cost: the refund is off and says why")
  typeAndSave(entry, "5")
  check(not refund.pointsOff and refund.pointsHint.text:find("given back", 1, true),
    "an entry cost saved: the refund can be set, the hint says what it does")
  typeAndSave(refund, "40")
  check(P:GetDBForCore("Alpha").config.refundPct == 40, "and it saves")
  typeAndSave(entry, "0")
  local mode = tagged(acc, "isMode")[1]
  -- Audit R9, B16: the "Loot Council" mode did nothing; DKP is the one left, and a pool saved with it reads DKP.
  check(mode and #mode.options == 1 and mode.options[1].value == "dkp", "the mode offers DKP alone, no council")
  P:GetDBForCore("Alpha").mode = "council"
  check(P:GetMode("Alpha") == "dkp", "a pool saved in the council mode reads as DKP")
  P:InCore("Alpha", P.SetMode, P, "council")
  check(P:GetDBForCore("Alpha").mode == "council" and P:GetMode("Alpha") == "dkp", "and the council mode cannot be chosen")
  P:GetDBForCore("Alpha").mode = "dkp"
  click(acc, "Back to the standings")

  -- The core picked is renamed while the tab is open (another officer, or the Discord's rename by
  -- moveCore, #339): the next refresh is on the same core under its new name (review of web #928; it
  -- fell back to the guild's), it neither throws nor makes the old core again. The Rule tab too.
  for _, linked in ipairs({ false, true }) do
    GuildOS:RefreshLootRuleTab(rule.content, "Alpha")
    check(CM:Rename("Alpha", "Alpha2"), "the core renamed")
    GuildOS.db.coreLink = linked and { since = 1 } or nil
    local ok, err = pcall(acc.Refresh)
    check(ok, "the accounts refresh after the core's rename (linked " .. tostring(linked) .. "): " .. tostring(err))
    check(acc.Scope() == "Alpha2" and GuildOS.db.cores.Alpha == nil,
      "on the renamed core, the old name not made again (linked " .. tostring(linked) .. "): " .. tostring(acc.Scope()))
    click(acc, "Account settings")
    click(acc, "Back to the standings")
    check(GuildOS.db.cores.Alpha == nil, "nor by the settings")
    GuildOS:RefreshLootRuleTab(rule.content)
    check(rule.content.__lootScope == "Alpha2", "the Rule tab follows the rename too: " .. tostring(rule.content.__lootScope))
    GuildOS.db.coreLink = nil
    check(CM:Rename("Alpha2", "Alpha"), "and back")
    acc.Refresh()
    check(acc.Scope() == "Alpha", "and follows it back")
  end
  -- A core no one answers to any more (deleted): the guild's.
  check(CM:Create("Omega") and CM:Rename("Omega", "Omega2"), "another core, renamed")
  acc.SetScope("Omega2")
  check(CM:Delete("Omega2"), "and deleted")
  acc.Refresh()
  check(acc.Scope() == "", "a deleted core's scope falls back to the guild's")
  acc.SetScope("Omega")
  check(acc.Scope() == "", "and so does its old name")
  acc.SetScope("Alpha")

  -- Points for bank donations (Snuchyboochy): on the guild's own pool only, turned on with a rate and a reason.
  GuildOS.GuildBank = { Store = function() return { ledger = {} } end }
  click(acc, "Account settings")
  check(not shows(acc, "Points for bank donations"), "a core's pool has no bank donations' points")
  click(acc, "Back to the standings")
  acc.SetScope("")
  P:InCore("", P.SetReason, P, "gift", "Gift", 5, 50)
  click(acc, "Account settings")
  check(shows(acc, "Points for bank donations") and shows(acc, "Off. Deposits to the guild bank earn nothing."),
    "the guild's pool offers them, off by default")
  P:SetBankEp(true, 3, "gift")
  acc.Refresh()
  check(shows(acc, "On: each deposit to the guild bank earns these points") and #buttons(acc, "Turn off") == 1,
    "on, it says what it does and offers to turn it off")
  click(acc, "Turn off")
  check(not P:BankEpConfig().on, "and the button turns it off")
  click(acc, "Back to the standings")
  GuildOS.GuildBank = nil
  acc.SetScope("Alpha")

  -- The loot settings live here alone: no page of Settings has one, nor a pointer, since #367.
  -- (Modules holds only the features' on/off switches, and needs the registry this file does not load.)
  local LOOT_CONTROLS = { "Wishlist Auto-Council", "Roll Duration", "Rarity threshold", "Disenchanter", "Bank character",
    "Points per boss", "Min. Attendance", "Auto-announce", "LOOT SYSTEM", "LOOT MASTER", "Wishlist-only mode",
    "Roll duration", "Loot threshold", "Mode:" }
  for _, page in ipairs({ "profile", "interface", "chat", "rules", "data" }) do
    local settings = newFrame("Frame", UIParent)
    settings:SetSize(560, 900)
    GuildOS:RefreshSettingsPanel(settings, page)
    check(#buttons(settings, "Open Loot") == 0, "Settings > " .. page .. " has no pointer to the loot settings")
    for _, label in ipairs(LOOT_CONTROLS) do
      check(not shows(settings, label), "Settings > " .. page .. " has no \"" .. label .. "\"")
    end
  end

  local cores = newFrame("Frame", UIParent)
  cores:SetSize(780, 540)
  GuildOS:CreateCoresPanel(cores)
  sized(cores, 540)
  cores.scripts.OnShow(cores)
  local alphaRow
  walk(cores, function(f) if f.coreName == "Alpha" and f.scripts.OnClick and f:IsVisible() then alphaRow = alphaRow or f end end)
  check(alphaRow, "the core is listed")
  alphaRow.scripts.OnClick(alphaRow)
  click(cores, "Config")
  for _, label in ipairs(LOOT_CONTROLS) do
    check(not shows(cores, label), "the core's Config tab has no \"" .. label .. "\" left")
  end
  check(#buttons(cores, "Open Loot") == 0, "nor the way to the Loot window: its Rule tab has that")
  click(cores, "Rule")
  check(#buttons(cores, "Open Loot") == 1 and shows(cores, "Loot: DKP (fixed price)"), "the core's Rule tab says what the core plays")
  for _, label in ipairs(LOOT_CONTROLS) do
    check(not shows(cores, label), "and edits none of it: no \"" .. label .. "\"")
  end
  click(cores, "Open Loot")
  check(UI_OPENED[3] == "Alpha", "and its button opens the Loot window's Rule tab on that core")

  -- Each loot setting is written from one UI file.
  local function read(path)
    local f = assert(io.open(ADDON .. "/" .. path, "rb"))
    local src = f:read("*a")
    f:close()
    return src
  end
  local WRITES = {
    { "SetLootSetting(", "UI/LootWindow.lua" }, { "SetLootSystem(", "UI/LootWindow.lua" },
    { "SetConfigKey(", "UI/PointsPanel.lua" }, { "Points:SetMode(", "UI/PointsPanel.lua" },
    { "P:SetMode(", "UI/PointsPanel.lua" }, { "wishlistOnlyMode", "UI/LootWindow.lua" },
  }
  local uiFiles = {}
  for line in io.popen('ls "' .. ADDON .. '/UI"'):lines() do uiFiles[#uiFiles + 1] = "UI/" .. line end
  for _, w in ipairs(WRITES) do
    for _, path in ipairs(uiFiles) do
      if path ~= w[2] then
        check(not read(path):find(w[1], 1, true), w[1] .. " is written from " .. w[2] .. " alone, not " .. path)
      end
    end
  end
  for _, path in ipairs(uiFiles) do
    check(not read(path):find("SaveCfgKey(", 1, true) and not read(path):find("SetLootConfigKey(", 1, true),
      path .. " writes no loot setting behind the Loot window's back")
  end

  -- What players read, from the rule's own blocks.
  local d = LR:Describe({ v = 1, model = "custom", time = 25,
    responses = { { key = "MS", label = "Main", ask = "roll", cost = 1 }, { key = "OS", label = "Off", ask = "roll", cost = 0 } },
    filters = { { k = "attendance", min = 50, act = "downgrade", from = "MS", to = "OS" }, { k = "points", min = 4, act = "block" } },
    order = { { k = "softres" }, { k = "response" }, { k = "roll" } },
    exceptions = { { on = { cat = "recipe" }, to = "bank" } } })
  check(d.who == "Everyone in the raid. With attendance below 50%, Main counts as Off. Whoever holds fewer than 4 points may not ask.",
    "who may ask, filter by filter: " .. d.who)
  check(d.how == "Main, Off, pass, within 25 seconds.", "how to ask, with the rule's own time: " .. d.how)
  check(d.order[1] == "Who reserved the item" and d.order[2] == "The answer: Main > Off" and d.order[3] == "The higher roll",
    "who takes it, in the order")
  check(d.exceptions == "recipes: the guild bank.", "and what goes elsewhere: " .. tostring(d.exceptions))
  -- #554: every rule says the item is handed over by the master looter's Award click, never by the rule.
  check(d.handover and d.handover:find("Give to <name>", 1, true) and d.handover:find("never by the rule", 1, true),
    "and how the item reaches the winner: the Award click (#554)")
  check(LR:Describe({ v = 1, model = "custom", decide = { by = "ml" }, responses = { { key = "MS", label = "Main", ask = "roll" } },
    order = { { k = "roll" } } }).handover ~= nil, "said for a master looter's rule too")
  check(select(2, LM:SetLootSetting("colour", 1, "")) == "key" and select(2, LM:SetLootSetting("lootThreshold", 9, "")) == "range",
    "a setting that is none, or a threshold that is no quality, is refused")
  check(LM:SetLootSetting("minAttendancePct", 140, "") == 100 and LM:SetLootSetting("bank", "  Vault ", "Alpha") == "Vault"
    and CM:GetLootConfig("Alpha").bank == "Vault" and CM:GetLootConfig("").bank ~= "Vault", "and the others are held to their bounds, on their core")
  check(select(2, P:AwardRow({ name = "" })) == "name" and select(2, P:AwardRow({ name = "Ana" })) == "amount"
    and select(2, P:AwardRow({ name = "Ana", reason = "nope" })) == "reason", "the award row needs who, and points or a reason")
  check(P:SetConfigKey("decayPct", 250, "") == 100 and P:SetConfigKey("decayRound", "sideways", "") == nil
    and P:SetConfigKey("autoAward", 1, "") == true and P:SetConfigKey("nonsense", 1, "") == nil, "the points' settings are held to theirs")

  -- A member reads, and edits nothing.
  officer = false
  local mine = lootWindow()
  local r2 = mine.panels.rule
  r2.Draw("")
  check(#buttons(r2, "MS > OS +1") == 0 and #buttons(r2, "Add answer") == 0 and #tagged(r2, "lootKey") == 0,
    "a member sees no model to pick, no editor and no setting")
  check(shows(r2, "Model: MS > OS +1") and shows(r2, "Who may ask.") and shows(r2, "Who takes it."),
    "but reads the model and the rule as players will read it")
  check(#tagged(r2, "isScope") == 1, "of the guild or of any core")
  mine.SelectSub("accounts", "Alpha")
  local a2 = mine.panels.accounts
  sized(a2, 640)
  a2.Refresh()
  check(#buttons(a2, "Award") == 0 and #buttons(a2, "Charge") == 0 and #buttons(a2, "Account settings") == 0,
    "nor the award row, nor the points' settings")
  check(shows(a2, "Ana") and shows(a2, "Bo"), "and reads the standings of the core")
  mine.SelectSub("lists")
  check(shows(mine.panels.lists, "Your wishlist is yours to keep"), "the lists say where their own wishlist is")
  -- And open it (#742): red before, the only button was on the officers' list.
  local wishOpened = 0
  GuildOS.ShowWishlistFrame = function() wishOpened = wishOpened + 1 end
  local own = buttons(mine.panels.lists, "My Wishlist")
  check(#own == 1, "a member has one My Wishlist button: " .. #own)
  own[1].scripts.OnClick(own[1])
  check(wishOpened == 1 and #buttons(mine.panels.lists, "Manage Prios") == 0, "it opens their own list, and no priority is theirs to edit")
  mine.SelectSub("history")
  check(mine.ActiveSub() == "history", "and the history opens")
  officer = true
end

-- ── 3. The master looter's table ───────────────────────────────────────
local LINK1 = "|cffa335ee|Hitem:28770::::::::70:::::|h[Crown of the Abyssal Wind]|h|r"
local LINK2 = "|cffa335ee|Hitem:30627::::::::70:::::|h[Ring of the Oath]|h|r"
local LINK3 = "|cffa335ee|Hitem:30628::::::::70:::::|h[Shard of the Bond]|h|r"
local function lootTable()
  loadModules()
  local LM, LR = GuildOS.LootMaster, GuildOS.LootRule
  local said = {}
  LM.SafeSendChat = function(_, msg) said[#said + 1] = msg end
  LM.SafeSendChatAuto = LM.SafeSendChat
  LM.SafeSendAddon = function() end
  LM.SendEcho = function() end
  LM.IsMasterLooter = function() return true end
  LM.GetPlayerContext = function() return { att25 = 90, recvThisLockout = 0 } end
  function GetInstanceInfo() return "Karazhan", "raid", 9, "", 10, 0, false, 532 end
  function IsInRaid() return true end
  function GetItemInfo(link)
    local name = tostring(link):match("%[(.-)%]")
    return name, link, 4, 70, 70, "Armor", "Cloth", 1, "INVTYPE_HEAD", 133000, 0, 4, 1, 1
  end
  -- The rule of the table's sentence: the reserve first, then the answer, then the roll.
  check(LR:Set({ v = 1, model = "custom", order = { { k = "softres" }, { k = "response" }, { k = "roll" } } }) == true,
    "a rule that orders by the reserve, the answer and the roll")

  LM:ShowLootFrame({ { slot = 1, link = LINK1, name = "Crown of the Abyssal Wind", quality = 4 },
                     { slot = 2, link = LINK2, name = "Ring of the Oath", quality = 4 } })
  local f = _G.GuildOSLootTable
  check(f and f:IsShown() and LM.lootFrame == f and LM.rollFrame == f, "the loot window and the roll tracker are one table")
  -- A surface of its own (#413): with only StylePopup's border it opened see-through, the world behind it.
  check(f.__look and f.__look.fill.color and f.__look.fill.color[4] == 1, "the table has an opaque background")
  -- The loot master answers in the raiders' popup (#633): no "Your roll" here. The item's line ends at the steps.
  local function menu(label)
    click(f, "More")
    local entries = GuildOS.UI:ContextMenuEntries() or {}
    for _, e in ipairs(entries) do
      if e.text == label then GuildOS.UI:CloseContextMenu(); e.func(); return true end
    end
    GuildOS.UI:CloseContextMenu()
    return false
  end
  local function inMenu(label)
    click(f, "More")
    local found = false
    for _, e in ipairs(GuildOS.UI:ContextMenuEntries() or {}) do found = found or e.text == label end
    GuildOS.UI:CloseContextMenu()
    return found
  end
  check(f.itemText.w and f.itemText.w <= f.w - 214 - 34 - 50 and shows(f, "Crown of the Abyssal Wind") and f.itemBtn:IsShown(),
    "the item by its icon and its name, inside the column")
  local stripW = -6   -- a 6px gap between the controls, none after the last
  for _, c in ipairs(f.strip.children) do
    if c.kind ~= "Texture" then stripW = stripW + (c.kind == "FontString" and c:GetStringWidth() or c.w) + 6 end
  end
  check(f.minBounds and f.minBounds[1] >= stripW + 214 + 34 and f.w >= f.minBounds[1],
    "the table is never narrower than the strip's controls: " .. tostring(f.minBounds and f.minBounds[1]) .. " for " .. stripW)
  f:SetSize(1000, 480)
  LM:RefreshRollFrame()
  check(f.itemRows[1]:IsShown() and f.itemRows[2]:IsShown() and f.itemRows[1].stateKey == "queued", "the boss's items, each with its state")
  check(f.selected and f.selected.link == LINK1, "the first is picked")
  check(f.openBtn:IsShown() and f.openBtn:IsEnabled() and not f.endBtn:IsShown() and not f.awardBtn:IsShown(),
    "before its roll: Start roll, the one button")
  check(f.steps[1].text == "1 Pick item" and f.steps[2].text == "2 Rolling" and f.steps[3].text == "3 Give", "the three steps")
  check(not f.strip:IsShown() and #buttons(f, "Your roll:") == 0, "no strip and no Your roll at first")
  check(menu("Answer for someone") and f.strip:IsShown(), "More opens Answer for someone")
  check(menu("Answer for someone") and not f.strip:IsShown(), "and closes it")
  check(not f.layout.byKey.att and not f.layout.byKey.plus, "no +1 and no Att% columns: the row's tooltip has them")
  check(shows(f, "Nobody has it on a list: open a roll."), "the decision says what to do")
  -- No setting lives in the table any more: the wishlist council and the disenchanter are the Rule tab's.
  check(not shows(f, "Wishlist Council") and #buttons(f, ">") == 0, "no wishlist-council box and no disenchanter picker")
  local src = assert(io.open(ADDON .. "/Modules/LootMaster.lua", "rb")):read("*a")
  check(not src:find('SaveCfgKey("wishlistOnlyMode"', 1, true), "nothing in the loot master writes the wishlist-only switch any more")

  -- A guild's own five answers (Crucial's EPGP rule): "Your roll" has a button for each, by its label, never by its
  -- key and never the first two alone.
  do
    local five = { { key = "HUNTER", label = "Hunter" }, { key = "MSBIG", label = "MS big upgrade" },
      { key = "MSSMALL", label = "MS small upgrade" }, { key = "OS", label = "Off spec" }, { key = "TRANSMOG", label = "Transmog" } }
    local keepRule = LR:Active()
    check(LR:Set({ v = 1, model = "custom", responses = five, order = { { k = "response" }, { k = "pr" } } }) == true,
      "a rule of five answers of the guild's own")
    LM:RefreshRollFrame()
    local labels = {}
    for i, o in ipairs(f.forAnswer.options) do labels[i] = o.text end
    check(table.concat(labels, ",") == "Hunter,MS big upgrade,MS small upgrade,Off spec,Transmog",
      "answering for someone offers each answer by its label: " .. table.concat(labels, ","))
    check(LR:Set(keepRule) == true, "the rule of before again")
    LM:RefreshRollFrame()
  end
  -- PR is read, never its sorting offset: under the guild's minimum EP (no EP and no GP, a new raider) a dash, and
  -- with no minimum, no EP over no GP is 0.
  do
    local byPR = { v = 1, model = "custom", order = { { k = "pr" } } }
    check(LM:WhyHere({ pr = 0 - GuildOS.Points.NO_PRIORITY, rollType = "MS" }, byPR) == "PR \226\128\148",
      "under the minimum EP, PR is a dash: " .. LM:WhyHere({ pr = 0 - GuildOS.Points.NO_PRIORITY, rollType = "MS" }, byPR))
    check(LM:WhyHere({ pr = 0, rollType = "MS" }, byPR) == "PR 0.00", "no EP and no GP above the minimum: PR 0.00")
    check(LM:WhyHere({ pr = 2.5, rollType = "MS" }, byPR) == "PR 2.50", "a PR as it is: " .. LM:WhyHere({ pr = 2.5, rollType = "MS" }, byPR))
    check(GuildOS.Points.PRText(nil) == "\226\128\148" and GuildOS.Points.PRText(0 / 0) == "\226\128\148", "and no PR at all is a dash too")
    -- The site's EPGP model orders by the EP over GP ratio (#661): the loot master reads it as PR.
    local byRatio = { v = 1, model = "epgp", order = { { k = "response" }, { k = "ratio", num = "ep", den = "gp" }, { k = "roll" } } }
    local w = LM:WhyHere({ ep = 300, gp = 100, gpBase = 50, rollType = "OS" }, byRatio)
    check(w == "PR 2.00", "the EP/GP ratio shows as PR: " .. w)
    w = LM:WhyHere({ ep = 0, gp = 0, gpBase = 0, rollType = "OS" }, byRatio)
    check(w == "PR 0.00", "no EP yet: PR 0.00 (" .. w .. ")")
    w = LM:WhyHere({ dkp = 40, ep = 10, gp = 0, gpBase = 0, rollType = "MS" },
      { v = 1, model = "custom", order = { { k = "ratio", num = "dkp", den = "ep" } } })
    check(w == "DKP/EP 4.00", "another ratio by its accounts: " .. w)
  end

  -- "Award to..." (issue #738): straight to somebody, from the button, the More menu and a right-click on an item.
  do
    local keep = { GetNumGroupMembers, UnitExists, LM.AwardByHand, GuildOS.Compat.UnitWholeName }
    local people = { "Ana", "Bo" }
    function GetNumGroupMembers() return #people end
    function UnitExists(u) return people[tonumber(tostring(u):match("raid(%d+)"))] ~= nil end
    GuildOS.Compat.UnitWholeName = function(u) return people[tonumber(tostring(u):match("raid(%d+)"))], nil, "MAGE" end
    local asked
    LM.AwardByHand = function(_, item, who, key) asked = { item.link, who, key } return nil, "no" end
    check(f.handBtn:IsShown() and f.handBtn:IsEnabled() and inMenu("Award to..."), "before a roll: Award to... in the row and in More")
    click(f, "Award to...")
    local h = f.hand
    check(h:IsShown() and h.item.link == LINK1 and shows(h, "Crown of the Abyssal Wind"), "it opens on the item picked")
    check(not h.go:IsEnabled() and shows(h, "Pick a raid member"), "with nobody picked, the button waits and the panel says so")
    h.to:SetValue("Bo"); h.to.onSelect(h.to, "Bo")
    check(h.go:IsEnabled() and h.go.label.text:find("Give to Bo", 1, true), "the button says who: " .. tostring(h.go.label.text))
    check(shows(h, "You hand it over by trade."), "and that it goes by trade")
    h.go.scripts.OnClick(h.go)
    check(asked and asked[1] == LINK1 and asked[2] == "Bo" and asked[3] == "MS", "the click gives it to Bo for the first answer")
    check(h:IsShown() and h.err.text == "no", "a refusal stays on the panel with its reason")
    -- Given: the main button of the table stands under the cursor, and the second half of a double click is let go.
    LM.AwardByHand = function() return true end
    f.settledAt = 0
    h.go.scripts.OnClick(h.go)
    f.openBtn.scripts.OnClick(f.openBtn)
    check(not h:IsShown() and not (LM.activeLoot and LM.activeLoot.sid), "a double click on Give starts no roll")
    CLOCK, f.goNext = CLOCK + 1, nil
    click(f, "Award to...")
    LM.AwardByHand = function(_, item, who, key) asked = { item.link, who, key } return nil, "no" end
    click(h, "Disenchant")
    check(h.key == "DE" and shows(h, "Pick who disenchants it."), "to disenchant, somebody is picked too")
    click(h, "Cancel")
    check(not h:IsShown(), "Cancel closes it")
    f.itemRows[2].scripts.OnClick(f.itemRows[2], "RightButton")
    check(h:IsShown() and h.item.link == LINK2 and f.selected.link == LINK2, "a right-click on another item opens it there")
    f.itemRows[1].scripts.OnClick(f.itemRows[1], "LeftButton")
    check(not h:IsShown() and f.selected.link == LINK1, "and picking another item closes it")
    f:SetSize(f.minBounds[1], 480)
    LM:RefreshRollFrame()
    check(f.handBtn:IsShown() or inMenu("Award to..."), "at the least width, it is in reach still")
    f:SetSize(1000, 480)
    LM:RefreshRollFrame()
    GetNumGroupMembers, UnitExists, LM.AwardByHand, GuildOS.Compat.UnitWholeName = keep[1], keep[2], keep[3], keep[4]
  end

  -- A roll: the candidates in the rule's order, and why.
  click(f, "Start roll")
  check(not inMenu("Award to...") and not f.handBtn:IsShown(), "while a roll is open, nothing goes by hand")
  check(LM.activeLoot and LM.activeLoot.link == LINK1 and f.itemRows[1].stateKey == "rolling", "Start roll announces the item")
  check(f.endBtn:IsShown() and f.endBtn:IsEnabled() and not f.openBtn:IsShown() and not f.awardBtn:IsShown(),
    "and End roll now takes its place")
  check(f.steps[1].text == "\226\156\147 1 Pick item" and f.steps[2].text == "2 Rolling", "step 1 done, step 2 now: " .. f.steps[1].text .. "/" .. f.steps[2].text)
  check(inMenu("Cancel roll") and not inMenu("Roll anyway"), "More can cancel the roll")
  local function K(n) return GuildOS:GetPlayerKey(n) end
  LM.rolls[K("Kawa")] = { name = "Kawa", class = "MAGE", rollType = "MS", roll = 93 }
  LM.rolls[K("Rias")] = { name = "Rias", class = "MAGE", rollType = "MS", roll = 17, softRes = { hard = false } }
  LM.rolls[K("Chehul")] = { name = "Chehul", class = "MAGE", rollType = "MS", roll = 41, softRes = { hard = false } }
  LM.rolls[K("Dean")] = { name = "Dean", class = "MAGE", rollType = "PASS", roll = 0 }
  LM:RefreshRollFrame()
  local order = {}
  for i = 1, 4 do order[i] = f.rows[i].cells.name.text end
  check(table.concat(order, ",") == "Chehul,Rias,Kawa,Dean", "the candidates in the rule's order, a pass last: " .. table.concat(order, ","))
  check(f.rows[1].cells.why.text == "reserved" and f.rows[3].cells.why.text == "", "why each is there: the reserve the rule compares")
  check(f.rows[4].cells.answer.text == "Passed", "a pass says so")
  local sentence = f.decision.text
  check(sentence == "Chehul leads: both reserved the item (Rias too), and their roll 41 beats Rias's 17.",
    "the decision in a sentence, in the rule's order: " .. tostring(sentence))
  check(not f.awardBtn:IsShown(), "Give waits for the answers to close")
  check(f.rows[1].tip and table.concat(f.rows[1].tip, "|"):find("Attendance", 1, true) == nil, "a row's tooltip")
  click(f, "End roll now")
  check(LM.activeLoot.ended and f.decision.text:find("^Chehul wins: both reserved the item"), "End roll now closes it: " .. f.decision.text)
  check(f.awardBtn:IsShown() and f.awardBtn:IsEnabled() and f.awardBtn.label.text == "Give to Chehul \194\183 trade" and not f.endBtn:IsShown(),
    "and Give says who, the one button: " .. tostring(f.awardBtn.label.text))
  LM.lootWindowOpen = true
  LM:RefreshRollFrame()
  check(f.awardBtn.label.text == "Give to Chehul", "from the open loot window: no trade said")
  LM.lootWindowOpen = false
  LM:RefreshRollFrame()
  check(f.steps[3].text == "3 Give" and f.steps[2].text == "\226\156\147 2 Rolling", "step 3 now")
  -- Rolled again (issue #737): the same item from nothing, in one click, with a winner on the table or with nobody.
  do
    local kept, sid = LM.rolls, LM.activeLoot.sid
    check(f.againBtn:IsShown() and inMenu("Roll again"), "ended and not given: Roll again, in the row and in More")
    f.settledAt = GetTime() + 10
    f.againBtn.scripts.OnClick(f.againBtn)
    check(LM.activeLoot.sid == sid, "a click right after the button came is let go")
    f.settledAt = 0
    f.againBtn.scripts.OnClick(f.againBtn)
    local dlg
    for _, d in ipairs(allFrames) do if d.which == "GUILDOS_ROLL_AGAIN" and d:IsShown() then dlg = d end end
    check(dlg and dlg.text.text:find("Roll Crown of the Abyssal Wind again? The answers so far (3) are dropped.", 1, true)
      and LM.activeLoot.sid == sid, "answers in: it asks first, and says how many go: " .. tostring(dlg and dlg.text.text))
    dlg.button2.scripts.OnClick(dlg.button2)
    check(LM.activeLoot.sid == sid and LM.rolls == kept, "Keep the answers keeps them")
    f.againBtn.scripts.OnClick(f.againBtn)
    LM.activeLoot.sid = "other"
    dlg.button1.scripts.OnClick(dlg.button1)
    check(LM.activeLoot.sid == "other" and LM.rolls == kept, "an answer to a question of another roll does nothing")
    LM.activeLoot.sid = sid
    f.againBtn.scripts.OnClick(f.againBtn)
    dlg.button1.scripts.OnClick(dlg.button1)
    local loot = LM.activeLoot
    check(loot.link == LINK1 and loot.sid ~= sid and not loot.ended and next(LM.rolls) == nil, "a new roll of the item, no old answer in it")
    check(f.endBtn:IsShown() and not f.againBtn:IsShown() and not inMenu("Roll again"), "rolling: End roll now, and no Roll again")
    LM:EndRolling(true)
    LM:RefreshRollFrame()
    check(f.openBtn:IsShown() and f.openBtn:IsEnabled() and f.openBtn.label.text == "Roll again" and not f.awardBtn:IsShown(),
      "nobody answered: Roll again is the one button, not a Give for nobody")
    check(f.times:IsShown() and not f.againBtn:IsShown(), "with the roll time to pick")
    check(shows(f, "Nobody asked for it.") and not shows(f, "Nobody has asked for it yet."), "and it says nobody asked, not that nobody has yet")
    f.settledAt = 0
    f.openBtn.scripts.OnClick(f.openBtn)
    check(LM.activeLoot.link == LINK1 and not LM.activeLoot.ended, "and it rolls again, with nothing to ask about")
    LM.rolls = kept
    LM:EndRolling(true)
    LM:RefreshRollFrame()
    check(f.awardBtn:IsShown() and f.awardBtn.label.text:find("Chehul", 1, true), "answers in: Give is back")
    f.settledAt = 0
  end
  -- Closed by mistake with the item still to give (Discord 1575506871723364392): a line says how to get it back,
  -- /gos lm and the line's link reopen it as it was; nothing left to give, it stays closed.
  do
    local printed = {}
    local keepPrint = GuildOS.Print
    GuildOS.Print = function(_, m) printed[#printed + 1] = tostring(m) end
    check(LM:HasUndelivered(), "an ended roll not delivered is still to give")
    f:Hide()
    check(printed[#printed] and printed[#printed]:find("still to give", 1, true)
      and printed[#printed]:find("/gos lm reopens the loot table.", 1, true),
      "closing the table says how to reopen it (no chat links on this client: the command): " .. tostring(printed[#printed]))
    check(LM:Reopen() and f:IsShown() and f.selected and f.selected.link == LINK1, "Reopen brings it back, the item still picked")
    local cmd = assert(io.open(ADDON .. "/Core/Commands.lua", "rb")):read("*a")
    check(cmd:find('msg == "lm" or msg == "lootmaster"', 1, true) and cmd:find("GuildOS.LootMaster:Reopen()", 1, true),
      "/gos lm reopens it")
    -- A client with the game's addon links: the line carries a link, and a click on it reopens the table.
    local hooked = {}
    local keepHook, keepLU, keepLT = hooksecurefunc, LinkUtil, LinkTypes
    hooksecurefunc = function(name, fn) hooked[name] = fn end
    LinkUtil, LinkTypes = { RegisterLinkHandler = function() end }, { AddOn = "addon" }
    LM:RegisterChatLink()
    LM.lootWindowOpen = true
    LM:OnLootClosed()
    check(printed[#printed]:find("|Haddon:GuildOS:lm|h[Reopen the loot table]|h", 1, true),
      "the game's loot window closing: the line has the link: " .. printed[#printed])
    f:Hide()
    check(type(hooked.SetItemRef) == "function", "one hook after the game's SetItemRef, nothing replaced")
    hooked.SetItemRef("addon:GuildOS:lm", "[Reopen the loot table]", "LeftButton")
    check(f:IsShown(), "a click on the link reopens the table")
    hooked.SetItemRef("item:28770", "[x]", "LeftButton")
    check(f:IsShown(), "another link does nothing of ours")
    local delivered = LM.activeLoot.delivered
    LM.activeLoot.delivered = true
    local keepItems = LM.lootItems
    LM.lootItems = {}
    check(not LM:HasUndelivered() and not LM:Reopen(), "nothing left to give: nothing to reopen")
    LM.lootItems, LM.activeLoot.delivered = keepItems, delivered
    hooksecurefunc, LinkUtil, LinkTypes = keepHook, keepLU, keepLT
    GuildOS.Print = keepPrint
  end
  -- The rule's order changes, and so do the sentence and the button.
  check(LR:Set({ v = 1, model = "custom", order = { { k = "response" }, { k = "roll" } } }) == true, "a rule that reads only the roll")
  LM.activeLoot.rule = LR:Active()
  LM:RefreshRollFrame()
  check(f.rows[1].cells.name.text == "Kawa" and f.decision.text == "Kawa wins: their roll 93 beats Chehul's 41. Click Give to hand it over.",
    "the sentence follows the order: " .. f.decision.text)
  -- The master looter picks someone else.
  f.rows[2].scripts.OnClick(f.rows[2])
  check(f.awardBtn.label.text == "Give to Chehul \194\183 trade" and f.decision.text:find("You picked Chehul instead.", 1, true), "a click on a row picks them")
  f.rows[4].scripts.OnClick(f.rows[4])
  check(f.awardBtn.label.text == "Give to Chehul \194\183 trade", "a pass cannot be picked")
  click(f, "Give to Chehul \194\183 trade")
  check(LM.activeLoot == nil and said[#said]:find("delivered to Chehul", 1, true), "Give gives it: " .. tostring(said[#said]))
  check(f.itemRows[1].stateKey == "awarded" and f.itemRows[1].state.text == "\226\156\147 to Chehul", "the item says who got it")
  -- On to the next item (issue #722), with the line that says who got the last one and its Undo.
  check(f.selected and f.selected.link == LINK2 and f.openBtn:IsShown(), "after Give, the next item is picked")
  check(f.status.text == "\226\156\147 Crown of the Abyssal Wind \226\134\146 Chehul", "and the line says what went to whom: " .. tostring(f.status.text))
  check(f.nightHdr.text == "Delivered tonight (1) \226\150\184" and not (f.nightLines[1] and f.nightLines[1]:IsShown()),
    "the night's awards folded on one line: " .. tostring(f.nightHdr.text))
  f.nightToggle.scripts.OnClick(f.nightToggle)
  check(GuildOS.db.lootMaster.nightOpen == true and f.nightHdr.text:find("\226\150\190", 1, true), "a click opens it, kept")
  check(shows(f, "Crown of the Abyssal Wind \226\134\146 Chehul"), "and the night's awards list it")
  -- Change who got it (issue #681): the line is a button; the raid's others to pick from; Move moves it.
  do
    local keepRaid, keepNum, keepUN, keepWhole = IsInRaid, GetNumGroupMembers, UnitName, GuildOS.Compat.UnitWholeName
    local raid = { "Lead", "Chehul", "Kawa" }
    IsInRaid = function() return true end
    GetNumGroupMembers = function() return #raid end
    UnitExists = UnitExists or function() return true end
    GuildOS.Compat.UnitWholeName = function(unit) local i = tonumber(tostring(unit):match("^raid(%d+)$")); return i and raid[i] end
    local line
    for _, l in ipairs(f.nightLines) do if l:IsVisible() and l.award then line = l end end
    check(line and line.award.player == "Chehul" and line.scripts.OnClick, "the night's line is a button")
    line.scripts.OnClick(line)
    check(f.move:IsShown() and shows(f.move, "Given to Chehul"), "a click opens Change who got it: " .. texts(f.move))
    local names = {}
    for _, o in ipairs(f.move.to.options) do names[#names + 1] = o.value end
    check(table.concat(names, ",") == "Kawa,Lead", "the raid's others to pick from, never Chehul: " .. table.concat(names, ","))
    check(not f.move.go:IsEnabled(), "Move waits for a pick")
    check(line.wash:IsShown(), "the line whose change is open stays marked")
    check(f.move.err.text == "", "an officer is told no refusal before the pick")
    f.move.to:Select("Kawa")
    check(f.move.go:IsEnabled() and f.move.go.label.text == "Move to Kawa", "picked: Move to Kawa")
    click(f.move, "Move to Kawa")
    check(not f.move:IsShown() and said[#said]:find("moved from Chehul to Kawa", 1, true), "Move moves it: " .. tostring(said[#said]))
    check(shows(f, "Crown of the Abyssal Wind \226\134\146 Kawa") and not shows(f, "\226\134\146 Chehul"), "the night's list names Kawa")
    officer = false
    LM:RefreshRollFrame()
    check(not line:IsEnabled(), "a raider who is no officer cannot click it")
    officer = true
    LM:RefreshRollFrame()
    IsInRaid, GetNumGroupMembers, UnitName, GuildOS.Compat.UnitWholeName = keepRaid, keepNum, keepUN, keepWhole
  end
  check(f.undoNow:IsShown() and inMenu("Undo last award"), "Undo right there, and in More")
  click(f, "Undo")
  check(f.itemRows[1].stateKey == "queued" and not shows(f, "\226\134\146 Chehul") and not f.undoNow:IsShown(), "Undo takes it back")
  check(f.selected.link == LINK1, "and picks the item it took back")

  -- Disenchant and Cancel.
  f.itemRows[2].scripts.OnClick(f.itemRows[2])
  check(f.selected.link == LINK2 and inMenu("Disenchant") and not inMenu("Cancel roll"), "another item: Disenchant, nothing to cancel")
  GuildOS.LootMaster:SetLootSetting("disenchanter", "Dis", "")
  menu("Disenchant")
  check(said[#said]:find("delivered to Disenchant (Dis)", 1, true), "Disenchant sends it to the disenchanter: " .. tostring(said[#said]))
  click(f, "Start roll")
  check(inMenu("Cancel roll"), "a roll can be cancelled")
  menu("Cancel roll")
  check(LM.activeLoot == nil and f.openBtn:IsShown(), "and Cancel roll cancels it")

  -- The roll time (issue #722): a click a time, the rule's own first; more time while a roll is open.
  do
    local sent = {}
    LM.SafeSendAddon = function(_, _, msg) sent[#sent + 1] = msg end
    local function lit()
      local out = {}
      for _, b in ipairs(f.timeBtns) do if b:IsShown() then out[#out + 1] = b.label.text .. (b.secs == LM:TimeFor(LR:Active()) and "*" or "") end end
      return table.concat(out, " ")
    end
    check(f.times:IsShown() and lit() == "10 15 20 30* 45 60" and not f.moreTime:IsShown(), "the times to pick, the rule's own lit: " .. lit())
    f.timeBtns[2].scripts.OnClick(f.timeBtns[2])
    check(LM:PickedRollTime() == 15 and lit() == "10 15* 20 30 45 60", "a click picks 15 seconds: " .. lit())
    click(f, "Start roll")
    local loot = LM.activeLoot
    check(loot.rollTime == 15 and loot.endTime - GetServerTime() == 15 and LM:RollTime() == 15, "and the roll is open for 15")
    check(f.clock.text == "0:15" and f.bar:IsShown() and f.moreTime:IsShown() and not f.times:IsShown(), "the clock says so: " .. tostring(f.clock.text))
    click(f, "+10 seconds")
    check(loot.endTime - GetServerTime() == 25 and f.clock.text == "0:25" and sent[#sent] == "TIME|" .. loot.sid .. "|25",
      "ten seconds more, for the raid too: " .. tostring(sent[#sent]))
    for _ = 1, 40 do LM:ExtendRoll() end
    check(loot.endTime - GetServerTime() == 300, "never past five minutes")
    LM:PickRollTime(45)
    check(LM:RollTime() == 300 and LM:TimeFor(LR:Active()) == 45, "a time picked meanwhile is the next roll's")
    LM:EndRolling(true)
    check(LM:ExtendRoll() == nil, "a closed roll gets no more time")
    LM:CancelRolling()
    LM:PickRollTime(30)
    check(GuildOS.db.lootMaster.rollPick == nil and LM:TimeFor(LR:Active()) == 30, "the rule's own time takes the pick back")
    check(LM:PickRollTime(3) == false and LM:PickRollTime(301) == false, "never out of the rule's bounds")
    LM:PickRollTime(20)
    GuildOS.db.lootMaster.rollPick.at = GetServerTime() - 13 * 3600
    check(LM:PickedRollTime() == nil, "last night's pick is not tonight's")
    GuildOS.db.lootMaster.rollPick = { secs = 20, at = GetServerTime(), core = "another" }
    check(LM:PickedRollTime() == nil, "nor another core's")
    GuildOS.db.lootMaster.rollPick = nil
    LM.SafeSendAddon = function() end
    LM:RefreshRollFrame()
  end
  -- Given from the corpse: the table waits for the game's word, then goes on (issue #722).
  do
    local keepLink, keepLoot = GetLootSlotLink, LM.activeLoot
    local onCorpse = { [1] = LINK1, [2] = LINK2 }
    GetLootSlotLink = function(slot) return onCorpse[slot] end
    LM.lootWindowOpen = true
    f.itemRows[1].scripts.OnClick(f.itemRows[1])
    LM:SetActiveLoot(LINK1, 1, 28770)
    f.goNext = { link = LINK1, had = #LM:AwardsOf(LINK1) }
    LM:AwaitGive(1, LINK1, "Kawa")
    LM:RefreshRollFrame()
    check(f.selected.link == LINK1 and f.itemRows[1].stateKey ~= "awarded", "still on the corpse: still picked, not given")
    onCorpse[1] = nil
    LM:OnLootSlotCleared(1)
    check(f.itemRows[1].stateKey == "awarded" and f.selected.link == LINK2 and f.undoNow:IsShown(),
      "the slot clears: given, and the next item is picked with nothing clicked")
    f.act.undo()
    check(f.selected.link == LINK1, "Undo goes back to it")
    LM.lootWindowOpen, LM.activeLoot, GetLootSlotLink = false, keepLoot, keepLink
    f.itemRows[2].scripts.OnClick(f.itemRows[2])
  end
  -- The main button changed by itself: a click already on its way does nothing (issue #722).
  do
    local clock = GetTime
    local now = GetTime() + 10
    GetTime = function() return now end
    f.itemRows[2].scripts.OnClick(f.itemRows[2])
    f.openBtn.scripts.OnClick(f.openBtn)
    check(LM.activeLoot and LM.activeLoot.link == LINK2, "a click right after picking an item counts")
    f.endBtn.scripts.OnClick(f.endBtn)
    check(not LM.activeLoot.ended, "a double click on Start roll does not end the roll")
    LM.rolls[K("Kawa")] = { name = "Kawa", class = "MAGE", rollType = "MS", roll = 93 }
    LM:EndRolling()
    now = now + 0.5
    f.awardBtn.scripts.OnClick(f.awardBtn)
    check(LM.activeLoot and not LM.activeLoot.delivered, "time ran out under End roll now: the click gives nothing")
    now = now + 0.2
    f.awardBtn.scripts.OnClick(f.awardBtn)
    check(f.itemRows[2].stateKey == "awarded", "a moment later Give gives")
    f.openBtn.scripts.OnClick(f.openBtn)
    check(LM.activeLoot == nil, "and a second click does not start the next item's roll")
    f.act.undo()
    GetTime = clock
    f.itemRows[2].scripts.OnClick(f.itemRows[2])
  end
  -- What is picked reads on its gold wash too: 4.5:1 for the item's name and the line under it.
  do
    local function lum(c)
      local function l(v) return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
      return 0.2126 * l(c[1]) + 0.7152 * l(c[2]) + 0.0722 * l(c[3])
    end
    local g = GuildOS.Colors.gold2
    local body = { 0x1d / 255, 0x13 / 255, 0x0a / 255 }
    local wash = { body[1] + (g.r - body[1]) * 0.16, body[2] + (g.g - body[2]) * 0.16, body[3] + (g.b - body[3]) * 0.16 }
    for i, ground in ipairs({ body, wash }) do
      for _, part in ipairs({ "name", "state" }) do
        local ink = f.itemRows[i][part].color
        local ratio = ink and (lum(ink) + 0.05) / (lum(ground) + 0.05) or 0
        check(ratio >= 4.5, string.format("item %d's %s reads at 4.5:1: %.2f", i, part, ratio))
      end
    end
  end
  -- Two copies of one item: one given, the other is still to give.
  do
    local keep, sel = LM.lootItems, f.selected
    local a, b = { link = LINK3, name = "Shard of the Bond", quality = 4 }, { link = LINK3, name = "Shard of the Bond", quality = 4 }
    LM.lootItems = { a, b }
    local realAwards = LM.NightAwards
    LM.NightAwards = function() return { { link = LINK3, player = "Kawa", timestamp = GetServerTime() } } end
    check(LM:ItemState(a) == "awarded" and LM:ItemState(b) == "queued", "of two copies, the first is given and the second is not")
    LM.NightAwards, LM.lootItems, f.selected = realAwards, keep, sel
  end
  -- One roll for two copies from the bags (issue #772): a line each, and Give goes from one winner to the next.
  do
    local keep, sel, real = LM.lootItems, f.selected, LM.CopiesInBags
    local realLoot, realRolls, realShown = LM.activeLoot, LM.rolls, LM.lootShownAt
    LM.activeLoot, LM.rolls, LM.lootItems, LM.lootWindowOpen, LM.lootShownAt = nil, {}, {}, false, GetServerTime() + 1
    local server = GetServerTime
    GetServerTime = function() return server() + 2 end
    LM.CopiesInBags = function() return 2 end
    LM:AnnounceItem(LINK3, nil, true)
    check(#LM.lootItems == 2 and f.itemText:GetText():find("^2x "), "two copies from the bags: a line each, and the item says 2x")
    LM.rolls[K("Kawa")] = { name = "Kawa", class = "MAGE", rollType = "MS", roll = 93 }
    LM.rolls[K("Brun")] = { name = "Brun", class = "MAGE", rollType = "MS", roll = 60 }
    LM.rolls[K("Cato")] = { name = "Cato", class = "MAGE", rollType = "MS", roll = 12 }
    LM:EndRolling()
    check(f.chosen == "Kawa", "the best answer first")
    f.settledAt = 0
    f.awardBtn.scripts.OnClick(f.awardBtn)
    check(f.itemRows[1].stateKey == "awarded" and f.selected == LM.lootItems[2] and f.chosen == "Brun",
      "one given: the other copy is picked, for the second winner")
    f.settledAt = 0
    f.itemRows[1].scripts.OnClick(f.itemRows[1])
    check(f.selected == LM.lootItems[2], "a click on the copy given stays on the one to give")
    f.awardBtn.scripts.OnClick(f.awardBtn)
    check(f.itemRows[2].stateKey == "awarded" and LM.activeLoot == nil, "and both are given")
    LM:UndoLastAward(); LM:UndoLastAward()
    GetServerTime, LM.CopiesInBags, LM.pendingTrades = server, real, {}
    LM.activeLoot, LM.rolls, LM.lootShownAt, LM.lootItems, f.selected = realLoot, realRolls, realShown, keep, sel
    f.goNext, f.picked = nil, nil
    f:StopUndo()
    LM:RefreshRollFrame()
  end

  -- The answer for someone: a dropdown of the rule's answers.
  check(f.forAnswer.options[1].value == "MS" and f.forAnswer.options[2].value == "OS", "the answer for someone is the rule's answers")

  -- A narrow table drops columns by priority; a wide one shows them all.
  f:SetSize(600, 360)
  LM:RefreshRollFrame()
  local L1 = f.layout.byKey
  check(L1.name.shown and L1.answer.shown and L1.roll.shown, "at 600px the name, the answer and the roll stay")
  f:SetSize(1100, 480)
  LM:RefreshRollFrame()
  check(f.layout.byKey.rank.shown and f.layout.byKey.why.shown, "and the rest come back with room")

  -- A roll announced from a bag: its item joins the list and is picked.
  LM:SetActiveLoot(LINK3, nil, 30628)
  LM:ShowRollFrame()
  check(f.selected.link == LINK3 and #LM.lootItems == 3, "a roll from a bag adds its item to the table")
  LM:CancelRolling()
  f:Hide()
  LR:Set(nil)
end

-- ── 4. The raider's popup ──────────────────────────────────────────────
-- The raid's list for points (issue #738): who, what it comes to, and one click.
local function raidPoints()
  loadModules()
  dofile(ADDON .. "/UI/Kit.lua")
  dofile(ADDON .. "/UI/RaidPoints.lua")
  local P = GuildOS.Points
  GuildOS.db.settings.lootSystem = "epgp"
  local function K(n) return GuildOS:GetPlayerKey(n) end
  local real = P.RaidPlayers
  P.RaidPlayers = function() return { { key = K("Ana"), name = "Ana", class = "MAGE", start = true },
    { key = K("Bo"), name = "Bo", class = "MAGE" }, { key = K("Cy"), name = "Cy", class = "MAGE", start = true, left = true } }, true end
  officer = false
  check(GuildOS:ShowRaidPoints("") == nil, "a member opens no list")
  officer = true
  local w = GuildOS:ShowRaidPoints("")
  check(w and w:IsShown() and shows(w, "Add EP") and shows(w, "Take back GP"), "EPGP: the four things to do")
  check(not w.go:IsEnabled() and shows(w, "Choose who, in the list."), "nobody chosen: the footer says so")
  click(w, "Everyone in the raid")
  check(shows(w, "2 of 3 chosen"), "everyone in the raid leaves out who left")
  click(w, "Here at the start")
  check(w.chosen[K("Ana")] and w.chosen[K("Cy")] and not w.chosen[K("Bo")], "here at the start: who left too, not who came later")
  check(shows(w, "Type how many points each."), "then the points")
  w.amount:SetText("25")
  check(shows(w, "Type the reason: the history keeps it.") and not w.go:IsEnabled(), "then the reason")
  w.note:SetText("on time")
  check(w.go:IsEnabled() and w.go.label.text == "Add EP: 2 \195\151 25", "the button says it all: " .. w.go.label.text)
  check(w.rows[1].after.text == "25" and w.rows[2].after.text == "" and P:EP(K("Ana")) == 0, "what Ana would hold, not given yet")
  w.go.scripts.OnClick(w.go)
  check(P:EP(K("Ana")) == 25 and P:EP(K("Cy")) == 25 and P:EP(K("Bo")) == 0, "one click gives both")
  check(w.amount.text == "" and not w.go:IsEnabled() and shows(w, "Done: +25 EP for 2 player(s)."), "and a second click gives nothing twice")
  -- Somebody joins while an officer marks names: the rows move, and a click on its way is let go.
  local list = P.RaidPlayers()
  P.RaidPlayers = function() local l = { { key = K("Aaron"), name = "Aaron", class = "MAGE" } } for _, p in ipairs(list) do l[#l + 1] = p end return l, true end
  w.scripts.OnEvent(w)
  w.rows[1].scripts.OnClick(w.rows[1])
  check(not w.chosen[K("Aaron")], "the rows just moved: the click marks nobody")
  CLOCK = CLOCK + 1
  w.rows[1].scripts.OnClick(w.rows[1])
  check(w.chosen[K("Aaron")], "a moment later it does")
  P.RaidPlayers = function() return list, true end
  w.scripts.OnEvent(w)
  CLOCK = CLOCK + 1
  click(w, "Take back EP")
  w.amount:SetText("40")
  check(w.rows[1].after.text == "at the lowest  0", "taking back 40 of 25 stops at 0 and says so: " .. w.rows[1].after.text)
  w:Hide()
  GuildOS.db.settings.lootSystem = "dkp"
  w = GuildOS:ShowRaidPoints("")
  check(shows(w, "Award points") and shows(w, "Charge points") and not shows(w, "Add GP"), "DKP: award and charge")
  P.RaidPlayers = function() return {}, false end
  w:Draw()
  check(shows(w, "You are not in a raid") and #buttons(w, "Here at the start") == 0, "out of a raid it says so")
  w:Hide()
  P.RaidPlayers = real
end

local function popup()
  loadModules()
  local LM, P = GuildOS.LootMaster, GuildOS.Points
  local sent = {}
  LM.SendAnswer = function(_, key, bid, note) sent[#sent + 1] = { key = key, bid = bid, note = note } end
  INVTYPE_HEAD = "Head"
  function GetItemInfo(link)
    local id = tonumber(tostring(link):match("item:(%d+)"))
    local name = tostring(link):match("%[(.-)%]")
    return name, link, 4, id == 99999 and 66 or 76, 70, "Armor", "Cloth", 1, "INVTYPE_HEAD", 133000
  end
  local WORN = "|cff0070dd|Hitem:99999::::::::70:::::|h[Arcanist Cowl]|h|r"
  function GetInventoryItemLink(unit, slot) if unit == "player" and slot == 1 then return WORN end end
  GuildOS.SoftRes = { GetReserves = function() return { { name = "Lead" } } end }
  GuildOS.Wishlist = { GetItemInterest = function() return { { name = "Lead", order = 2, type = "wishlist" } } end }
  GuildOS:SetLootSystem("plus1")
  local ask = { responses = { { key = "MS", label = "Main spec", ask = "roll" }, { key = "OS", label = "Off spec", ask = "roll" },
    { key = "TMOG", label = "Transmog", ask = "roll" } }, bids = false }
  LM:ShowRollPopup(LINK1, 30, 28770, ask)
  local f = LM.rollPopup
  check(f and f:IsShown() and f.w == 380, "the popup opens")
  check(f.__look and f.__look.fill.color and f.__look.fill.color[4] == 1, "on a background of its own (#413)")
  check(shows(f, "Crown of the Abyssal Wind") and shows(f, "Head \194\183 Cloth \194\183 item level 76"), "with the item and what it is")
  check(shows(f, "You wear") and shows(f, "Arcanist Cowl") and f.diffText.text == "+10 item level", "what the player wears there, and the gain")
  -- The GuildOS Score's seat is the one compared with (issue #756), and an item of another class does not read as a gain.
  do
    local realWorn, gain = GetInventoryItemLink, { why = "class" }
    GuildOS.GearScore = { MyGain = function() return gain end, SEAT_SLOT = { finger2 = 12 } }
    GuildOS.ScoreTip = { GainLine = function(g, all) return g.gain and "+5" or (all and "not for your class") or nil, GuildOS.Colors.ok end }
    LM:ShowRollPopup(LINK1, 30, 28770, ask)
    local dim = GuildOS.Colors.labelDim
    check(shows(f, "not for your class") and f.diffText.color and f.diffText.color[1] == dim.r, "another class's item: said, and its item level in grey")
    gain = { gain = 5, from = 1, to = 6, seat = "finger2" }
    local asked
    function GetInventoryItemLink(_, slot) asked = slot; return WORN end
    LM:ShowRollPopup(LINK1, 30, 28770, ask)
    check(asked == 12 and shows(f, "Arcanist Cowl"), "a ring is compared with the one it would replace, not always the first")
    GuildOS.GearScore, GuildOS.ScoreTip, GetInventoryItemLink = nil, nil, realWorn
    LM:ShowRollPopup(LINK1, 30, 28770, ask)
  end
  -- The item stands out: its icon framed in its quality's colour, its name at 15 in that colour, no brackets.
  check(f.itemIcon and f.itemIcon.shown and f.itemIcon.w == 40 and f.itemIcon.icon.texture ~= nil, "the item's icon, 40 wide")
  check(f.itemIcon.border and math.abs(f.itemIcon.border[1] - 0xa3 / 255) < 0.01 and math.abs(f.itemIcon.border[3] - 0xee / 255) < 0.01,
    "framed in the item's quality colour")
  check(f.itemText.text == "|cffa335eeCrown of the Abyssal Wind|r", "the name in that colour, without brackets: " .. tostring(f.itemText.text))
  local tipLink, modified
  GameTooltip.SetOwner = function() end
  GameTooltip.SetHyperlink = function(_, link) tipLink = link end
  HandleModifiedItemClick = function(link) modified = link end
  f.itemIcon.scripts.OnEnter(f.itemIcon)
  check(tipLink == LINK1, "hovering the icon shows the item's tooltip")
  f.parts.itemNameHit.scripts.OnClick(f.parts.itemNameHit)
  check(modified == LINK1, "a click on the name hands the link to the game (Shift links, Ctrl tries on)")
  f.parts.wornHit.scripts.OnEnter(f.parts.wornHit)
  check(tipLink == WORN, "hovering what is worn shows its tooltip")
  HandleModifiedItemClick = nil
  check(f.parts.itemNameHit.h >= 40 and f.parts.wornHit.h >= 24, "the name's and the worn item's targets are 40 and 24+ tall")
  -- A long name wraps to two lines: the line under it follows, and the block grows (UX review of #657).
  local realH = Frame.GetStringHeight
  Frame.GetStringHeight = function(self)
    local w = self.w or 0
    return (w > 0 and math.max(1, math.ceil(#(self.text or "") * 9 / w)) or 1) * 12
  end
  local LONG = "|cffff8000|Hitem:17182::::::::70:::::|h[Sulfuras, Hand of Ragnaros of the Eternal Flame]|h|r"
  LM:ShowRollPopup(LONG, 30, 17182, ask)
  local what = f.parts.what
  check(what.points[1][2] == f.itemText and what.points[1][3] == "BOTTOMLEFT", "the item line hangs under the name")
  check(f.parts.itemNameHit.h >= 12 * 2 + 3 + 12, "the target covers both name lines and the item line: " .. tostring(f.parts.itemNameHit.h))
  Frame.GetStringHeight = realH
  LM:ShowRollPopup(LINK1, 30, 28770, ask)
  -- More time from the loot master (issue #722): only for the roll on screen, from the one who opened it.
  do
    local keepHeard = LM.heard
    LM.heard = { sender = "Boss", sid = "ab12", link = LINK1 }
    LM:OnTimeMessage("ab12|90", "Stranger")
    LM:OnTimeMessage("ab13|90", "Boss")
    LM:OnTimeMessage("ab12|301", "Boss")
    LM:OnTimeMessage("ab12|0", "Boss")
    LM:OnTimeMessage("junk", "Boss")
    check(f.clock.text == "0:30", "a stranger, another roll or a bad figure changes nothing: " .. tostring(f.clock.text))
    LM:OnTimeMessage("ab12|90", "Boss")
    check(f.clock.text == "1:30" and f:IsShown(), "the loot master's gives the popup the time: " .. tostring(f.clock.text))
    LM.heard = keepHeard
    LM:ShowRollPopup(LINK1, 30, 28770, ask)
  end
  check(f.standing[1] == "Reserved the item" and f.standing[2] == "Wishlist #2" and f.standing[3] == "+1 tonight: 0",
    "where they stand: the reserve, the wishlist place, the counter: " .. table.concat(f.standing, ", "))
  check(#buttons(f, "Main spec") == 1 and #buttons(f, "Off spec") == 1 and #buttons(f, "Transmog") == 1 and #buttons(f, "Pass") == 1,
    "the rule's buttons, and Pass")
  check(f.ruleText.text == "Rule of the guild: MS > OS +1. Your click rolls /roll in chat, for the whole raid to see.",
    "and the line that names the rule: " .. tostring(f.ruleText.text))
  check(f.clock.text == "0:30", "the clock counts what is left")
  check(f.howText and f.howText.text == "Decided in this order: Main spec > Off spec > Transmog, less +1, the roll.",
    "one sentence says how the item is decided: " .. tostring(f.howText and f.howText.text))
  click(f, "Off spec")
  check(sent[1] and sent[1].key == "OS" and f:IsShown() and f.answered, "an answer is sent and the popup stays (#633)")
  check(#buttons(f, "Main spec") == 0 and #buttons(f, "Change answer") == 1, "the buttons give way to the list, and Change answer")
  check(f.answeredSet.change.variant == "ghost" and f.answeredSet.change.h >= 24, "Change answer is a link, 24 high")

  -- Everyone's answers, as the loot master's addon tells them (#633).
  local realFromML = LM.IsFromMasterLooter
  LM.IsFromMasterLooter = function(_, who) return who == "ML" end
  LM.heard = { sender = "ML", sid = "A1", spec = ask, link = LINK1 }
  LM:OnStanding("A1|1|1|1|o||Ana~MS~88~reserved^Lead~OS~74~^Bo~PASS~~", "ML")
  check(shows(f, "Ana") and shows(f, "You") and shows(f, "Main spec \194\183 reserved") and shows(f, "88") and shows(f, "passed"),
    "every row: the name, the answer and why, the number, a pass: " .. texts(f))
  check(f.answeredSet.place.text == "You are #2 of 2.", "and the raider's place: " .. tostring(f.answeredSet.place.text))
  LM:OnStanding("A1|1|1|1|o||Zed~MS~99~", "ML")
  check(not shows(f, "Zed"), "a standing no newer than the one shown is not read")
  LM:OnStanding("A1|2|1|1|o||Zed~MS~99~", "Other")
  check(not shows(f, "Zed"), "nor one from anybody but the loot master")
  -- In parts, out of order, and more than the list shows at once: the wheel scrolls.
  local many = {}
  for i = 1, 12 do many[i] = ("P%02d~MS~%d~"):format(i, 100 - i) end
  LM:OnStanding("A1|3|2|2|o||" .. table.concat(many, "^", 7, 12), "ML")
  check(not shows(f, "P01"), "half a standing waits for the rest")
  LM:OnStanding("A1|3|1|2|o||" .. table.concat(many, "^", 1, 6), "ML")
  check(shows(f, "P01") and shows(f, "P08") and not shows(f, "P09") and shows(f, "Scroll for 4 more."), "eight rows, and how many more")
  f.answeredSet.scripts.OnMouseWheel(f.answeredSet, -4)
  check(shows(f, "P12") and not shows(f, "P04") and not shows(f, "Scroll for"), "the wheel shows the rest")
  -- The end: who won and why, and no more changing the answer.
  LM:OnStanding("A1|4|1|1|e|Ana|Ana~MS~88~reserved^Lead~OS~74~", "ML")
  check(f.ended and f.answeredSet.place.text == "Ana wins: Main spec 88, reserved.", "the winner, and why: " .. tostring(f.answeredSet.place.text))
  LM:OnWhyMessage("A1|attendance 92%, over Lead's 80%", "Other")
  check(not LM.heard.decided, "why is read from the loot master alone")
  LM:OnWhyMessage("A1|attendance 92%, over Lead's 80%", "ML")
  LM:RefreshPopupList()
  do   -- a rule note of more than one line makes the window taller under the list too (issue #778)
    local popup = LM.rollPopup
    local more, before = popup.footMore, popup.h
    popup.footMore = (more or 0) + 24
    LM:RefreshPopupList()
    check(popup.h == before + 24, "the list keeps the room of a longer rule note")
    popup.footMore = more
    LM:RefreshPopupList()
  end
  check(f.answeredSet.place.text == "Ana wins: Main spec 88. Why: attendance 92%, over Lead's 80%.",
    "what decided, when it was not the roll (#778): " .. tostring(f.answeredSet.place.text))
  check(#buttons(f, "Change answer") == 0 and f.clock.text == "done" and f:IsShown(), "no more Change answer; it stays a moment")
  LM:ShowRollPopup(LINK1, 30, 28770, ask)
  LM.heard = { sender = "ML", sid = "A2", spec = ask, link = LINK1 }
  check(#buttons(f, "Main spec") == 1 and not f.answered and not f.answeredSet:IsShown(), "the next item asks again")
  LM:OnStanding("A2|1|1|1|x||", "ML")
  check(not f:IsShown(), "a roll cancelled closes it")
  LM.IsFromMasterLooter = realFromML
  LM.heard = nil

  -- On points: the balance and what entering costs.
  GuildOS:SetLootSystem("dkp")
  P:SetConfigKey("entryCost", 4, "")
  P:SetConfigKey("refundPct", 50, "")
  P:Adjust(P:KeyOf("Lead"), 18, "start", "award")
  GuildOS.SoftRes, GuildOS.Wishlist = nil, nil
  function GetInventoryItemLink() return nil end
  LM:ShowRollPopup(LINK1, 30, 28770, ask)
  f = LM.rollPopup
  check(f.pointsText and f.pointsText.text == "Points: 18. Entering this roll costs 4; whoever loses gets 2 back.",
    "the balance and the price of entering: " .. tostring(f.pointsText and f.pointsText.text))
  check(f.standing[1] == "Not on your lists" and not shows(f, "You wear"), "nothing worn or listed: it says so, and no empty block")
  -- On EPGP (#674): EP, GP and priority, and what the item adds to the GP for each answer.
  P:SetConfigKey("entryCost", 0, "")
  GuildOS:SetLootSystem("epgp")
  LM:ShowRollPopup(LINK1, 30, 28770, ask)
  f = LM.rollPopup
  local epgpLine = f.pointsText and f.pointsText.text or ""
  check(epgpLine:find("^EP %d+ \194\183 GP %d+ \194\183 PR ") and epgpLine:find("\nThis item: ", 1, false)
    and epgpLine:find("GP", 1, true), "EPGP: EP, GP, PR and the item's price per answer: " .. epgpLine)
  -- A price line that wraps (4 answers, German): the block grows by it, the buttons move down (UX review of #675).
  local shortTop, shortH = f.bodyTop, f.pointsH
  local realH2 = Frame.GetStringHeight
  Frame.GetStringHeight = function(self) if self == f.pointsText then return 48 end return realH2(self) end
  LM:ShowRollPopup(LINK1, 30, 28770, ask)
  check(shortH == 28 and f.pointsH == 52 and f.bodyTop == shortTop + 24,
    "four lines of price: 52 reserved, the body 24 lower: " .. tostring(f.pointsH) .. " " .. tostring(f.bodyTop - shortTop))
  Frame.GetStringHeight = realH2
  local prices = LM:GPPrices(LINK1, { v = 1, order = { { k = "response" } },
    responses = { { key = "MS", cost = 1 }, { key = "OS", cost = 0 } }, effects = { { k = "charge", acct = "gp", price = "fixed", value = 80 } } })
  check(#prices == 2 and prices[1].gp == 80 and prices[2].gp == 0, "a fixed price: MS 80, OS nothing")
  check(LM:EPGPLines({ ep = 300, gp = 140, pr = 300 / 140, prices = prices }) == "EP 300 \194\183 GP 140 \194\183 PR 2.14\nThis item: MS +80 GP \194\183 OS free",
    "the two lines read: " .. LM:EPGPLines({ ep = 300, gp = 140, pr = 300 / 140, prices = prices }))
  check(#LM:GPPrices(LINK1, { v = 1, order = { { k = "response" } }, effects = { { k = "charge", acct = "gp", price = "bid" } } }) == 0,
    "a price that is a bid is not known before: no line")
  GuildOS:SetLootSystem("dkp")
  -- A loot master from before: MS, OS and Pass by /roll.
  local rolled
  function RandomRoll(a, b) rolled = a .. "-" .. b end
  LM:ShowRollPopup(LINK1, 30, 28770, nil)
  f = LM.rollPopup
  check(#buttons(f, "MS") == 1 and #buttons(f, "OS") == 1 and #buttons(f, "Pass") == 1, "a loot master from before: MS, OS, Pass")
  check(f.ruleText.text:find("/roll", 1, true), "and the line says they are /roll")
  click(f, "OS")
  check(rolled == "1-99", "OS is /roll 1-99")

  -- One popup frame, filled again on every roll (#449): no new frame for the same rule, and painted once.
  local Style = GuildOS.Style
  local paints, realPaint = 0, Style.Paint
  Style.Paint = function(st, frame, ...) if frame == f then paints = paints + 1 end; return realPaint(st, frame, ...) end
  LM:ShowRollPopup(LINK1, 30, 28770, ask)
  local framesBefore = #allFrames
  LM:ShowRollPopup(LINK1, 20, 28770, ask)
  LM:ShowRollPopup(LINK1, 30, 28770, nil)
  LM:ShowRollPopup(LINK1, 30, 28770, ask)
  check(LM.rollPopup == f, "the same popup frame every roll")
  check(#allFrames == framesBefore, "a roll again makes no new frame (" .. (#allFrames - framesBefore) .. " made)")
  check(paints == 0, "and its surface is not painted again (" .. paints .. ")")
  Style.Paint = realPaint
  check(#buttons(f, "Main spec") == 1 and #buttons(f, "MS") == 0 and #buttons(f, "Pass") == 1,
    "only this rule's buttons show, the other rule's set hidden")
  check(f.clock.text == "0:30" and f.ruleText.text:find("Rule of", 1, true), "the clock and the rule's line are this roll's")
  click(f, "Main spec")
  check(sent[#sent].key == "MS" and f:IsShown() and f.answered, "and its answer still goes, the popup staying")

  -- The time left comes from the clock, not from counting ticks (#619): at 2 FPS a 0.1 s ticker fires twice a
  -- second, and a 30 s roll still ends at 30 s of real time.
  local now, onTick = 500, nil
  local realGetTime, realNewTicker = GetTime, C_Timer.NewTicker
  GetTime = function() return now end
  C_Timer.NewTicker = function(_, fn) onTick = fn; return { Cancel = function() end } end
  local sounds = 0
  PlaySound = function() sounds = sounds + 1 end
  LM:ShowRollPopup(LINK1, 30, 28770, ask)
  f = LM.rollPopup
  check(f:IsShown() and f.clock.text == "0:30" and onTick, "a roll opens at 0:30 with its ticker")
  for _ = 1, 20 do now = now + 0.5; onTick() end   -- 10 s at 2 ticks a second
  check(f.clock.text == "0:20", "after 10 s at 2 FPS the clock reads 0:20, not 0:28: " .. tostring(f.clock.text))
  now = now + 15; onTick()                         -- a 15 s freeze (a loading screen)
  check(f:IsShown() and f.clock.text == "0:05", "a long frame is counted whole: " .. tostring(f.clock.text))
  check(sounds == 1, "and the last 5 s warn once")
  now = now + 5; onTick()
  check(not f:IsShown(), "and at 30 s of real time the popup closes")
  GetTime, C_Timer.NewTicker, PlaySound = realGetTime, realNewTicker, nil
end

-- ── 5. Raids › Cores ───────────────────────────────────────────────────
local function cores()
  loadModules()
  local CM = GuildOS.CoreManager
  function GetGuildRosterInfo(i)
    local roster = { { "Pug-Realm", "PRIEST", true }, { "Bea-Realm", "MAGE", false } }
    local m = roster[i]
    if m then return m[1], "Raider", 2, 70, "Priest", "Zone", "", "", m[3], 0, m[2] end
  end
  function GetNumGuildMembers() return 2 end
  GuildOS.KeyOfRosterName = function(_, full) return full end
  -- A linked guild: one core of the Discord, one only in this game from before the link.
  check(CM:Create("Bravo"), "a core of this game")
  CM:Create("Alfa")
  GuildOS.db.cores.Alfa.discordTag = "alfa"
  GuildOS.db.cores.Alfa.raidSize = 10
  GuildOS.db.cores.Alfa.discordWaiting = { "Dean_Ales" }
  local K = function(n) return n .. "-Realm" end
  CM:AddMember(K("Chehul"), { name = "Chehul", class = "PRIEST", role = "healer", src = "discord" }, "Alfa")
  CM:AddMember(K("Kawa"), { name = "Kawa", class = "WARRIOR", role = "tank", src = "discord" }, "Alfa")
  GuildOS.db.coreLink = { since = GetServerTime() - 7200, seenAt = GetServerTime() - 7200 }
  CM:AddGuest(K("Xablau"), { name = "Xablau", class = "MAGE", role = "rdps" }, "Alfa", true)

  local panel = newFrame("Frame", UIParent)
  panel:SetSize(780, 540)
  GuildOS:CreateCoresPanel(panel)
  sized(panel, 520)
  panel.scripts.OnShow(panel)
  local rows = {}
  walk(panel, function(f) if f.coreName and f:IsVisible() then rows[f.coreName] = f end end)
  check(rows.Alfa and rows.Bravo, "the guild's cores are listed")
  check(rows.Alfa.sub.text == "10 \194\183 2 of 10 \194\183 from Discord \194\183 1 guest",
    "with size, fill, origin and its guests (thanks Yazrakh): " .. rows.Alfa.sub.text)
  check(rows.Bravo.sub.text:find("only in this game", 1, true), "and a core only this game has says so")
  check(shows(panel, "New cores are born on Discord") and shows(panel, "Received from the site"), "a linked guild is told where cores are born")
  rows.Alfa.scripts.OnClick(rows.Alfa)
  check(shows(panel, "Alfa") and shows(panel, "from Discord") and #buttons(panel, "Rename") == 0,
    "the header says the origin, and a Discord core is not renamed here")
  check(#buttons(panel, "Roster") == 1 and #buttons(panel, "Requests") == 1 and #buttons(panel, "Rule") == 1 and #buttons(panel, "Config") == 1,
    "sub-tabs Roster, Requests, Rule, Config")
  check(shows(panel, "Tanks") and shows(panel, "Healers") and shows(panel, "1 / "), "a card a role, who it has of what the format asks")
  local roleCards = 0
  walk(panel, function(f) if f.isCard and f.role and f:IsVisible() then roleCards = roleCards + 1 end end)
  check(roleCards == 4, "four role cards (" .. roleCards .. ")")
  -- Every visible text and frame drawn on a card lies inside the card (#449).
  local function rectOf(f, memo)
    if memo[f] then return memo[f] end
    memo[f] = { l = 0, t = 0, r = 0, b = 0 }
    local w = (f.w or 0) > 0 and f.w or (f.kind == "FontString" and f:GetStringWidth() or 0)
    local h = (f.h or 0) > 0 and f.h or (f.kind == "FontString" and f:GetStringHeight() or 0)
    local pts, r = f.points or {}, nil
    if #pts == 0 then
      local base = f.scrollOwner and rectOf(f.scrollOwner, memo) or (f.parent and rectOf(f.parent, memo)) or { l = 0, t = 0 }
      r = { l = base.l, t = base.t, r = base.l + w, b = base.t + h }
    else
      local L, R, T, B, CX, CY
      for _, p in ipairs(pts) do
        local point, rel, relPoint, x, y = p[1], nil, nil, 0, 0
        if type(p[2]) == "table" then
          rel = p[2]
          if type(p[3]) == "string" then relPoint, x, y = p[3], p[4] or 0, p[5] or 0 else x, y = p[3] or 0, p[4] or 0 end
        else
          x, y = p[2] or 0, p[3] or 0
        end
        rel = rel or f.parent
        relPoint = relPoint or point
        local o = rel and rectOf(rel, memo) or { l = 0, t = 0, r = 0, b = 0 }
        local ax = (relPoint:find("LEFT") and o.l) or (relPoint:find("RIGHT") and o.r) or (o.l + o.r) / 2
        local ay = (relPoint:find("TOP") and o.t) or (relPoint:find("BOTTOM") and o.b) or (o.t + o.b) / 2
        ax, ay = ax + x, ay - y
        if point:find("LEFT") then L = ax elseif point:find("RIGHT") then R = ax else CX = ax end
        if point:find("TOP") then T = ay elseif point:find("BOTTOM") then B = ay else CY = ay end
      end
      if not L and not R then L = (CX or 0) - w / 2; R = L + w elseif not L then L = R - w elseif not R then R = L + w end
      if not T and not B then T = (CY or 0) - h / 2; B = T + h elseif not T then T = B - h elseif not B then B = T + h end
      r = { l = L, t = T, r = R, b = B }
    end
    memo[f] = r
    return r
  end
  local function insideCards(root, what)
    walk(root, function(f) if f.scrollChild then f.scrollChild.scrollOwner = f end end)
    local memo, n = {}, 0
    walk(root, function(card)
      if not (card.isCard and card:IsVisible()) then return end
      local box = rectOf(card, memo)
      local function visit(d)
        if d ~= card then
          if d.kind == "ScrollFrame" or d.kind == "Texture" or not d:IsVisible() then return end   -- a list scrolls, clipped
          if not (d.kind == "FontString" and (d.text or "") == "") then
            local r = rectOf(d, memo)
            n = n + 1
            check(r.l >= box.l - 0.5 and r.r <= box.r + 0.5 and r.t >= box.t - 0.5 and r.b <= box.b + 0.5,
              what .. ": " .. tostring(d.kind) .. " \"" .. tostring(d.text or (d.label and d.label.text) or "") .. "\" lies inside its card "
              .. string.format("(%d,%d,%d,%d in %d,%d,%d,%d)", r.l, r.t, r.r, r.b, box.l, box.t, box.r, box.b))
          end
        end
        for _, c in ipairs(d.children) do visit(c) end
      end
      visit(card)
    end)
    return n
  end
  check(insideCards(panel, "the core's roster") > 30, "every text and control of the core's screen lies inside its card")
  local roleDD
  walk(panel, function(f) if f:IsVisible() and f.memberKey == K("Kawa") then roleDD = f end end)
  check(roleDD and #roleDD.options == 4 and roleDD:GetValue() == "tank", "each member's role is a dropdown of the four")
  roleDD:Select("mdps")
  check(GuildOS.db.cores.Alfa.members[K("Kawa")].role == "mdps", "and a choice changes it, through CoreManager")
  check(shows(panel, "Guests of the night (1)") and shows(panel, "Xablau"), "the guests of the night")
  check(#buttons(panel, "Add guest") == 1, "with a pug from outside the guild added by name")
  check(shows(panel, "Dean_Ales") and shows(panel, "waiting for a character"), "who the Discord has with no character")
  check(shows(panel, "Who joins and leaves the core is decided on Discord"), "and what is the Discord's to decide")
  check(#buttons(panel, "Remove") == 1, "a Discord member is not removed here; a guest is")
  local picker
  walk(panel, function(f) if f:IsVisible() and f.isMemberPicker then picker = f end end)
  check(picker and #picker.options == 2, "the guild's people to invite, in a dropdown")
  picker:Select("Pug-Realm")
  click(panel, "Invite")
  check(GuildOS.db.cores.Alfa.guests["Pug-Realm"] and GuildOS.db.cores.Alfa.guests["Pug-Realm"].role == "healer",
    "invited as a guest, in their class's role")
  -- The columns drop by priority at a narrow width.
  sized(panel, 320)
  panel.scripts.OnSizeChanged(panel)
  rows.Alfa.scripts.OnClick(rows.Alfa)
  local layout = panel.memberLayout
  check(layout.byKey.name.shown and layout.byKey.role.shown and not layout.byKey.origin.shown, "narrow: the origin goes first, the member and the role stay")
  sized(panel, 520)
  rows.Alfa.scripts.OnClick(rows.Alfa)
  -- A core of this game: its format and its penalties.
  walk(panel, function(f) if f.coreName and f:IsVisible() then rows[f.coreName] = f end end)
  rows.Bravo.scripts.OnClick(rows.Bravo)
  click(panel, "Config")
  check(#buttons(panel, "10-man") == 1 and #buttons(panel, "25-man") == 1, "TBC's two formats are two buttons")
  click(panel, "10-man")
  check(CM:GetRaidSize("Bravo") == 10, "and a click is the format")
  check(insideCards(panel, "the core's config") > 10, "the Config form lies inside its card")
  local late
  walk(panel, function(f) if f:IsVisible() and f.penaltyKey == "LATE" then late = f end end)
  check(late and late.saveButton.label.text == "Saved", "a penalty's box says it is saved")
  late.text = "20"
  late.scripts.OnTextChanged(late, true)
  check(late.saveButton.label.text == "Save", "typing says it is not, yet")
  late.saveButton.scripts.OnClick(late.saveButton)
  check(CM:GetPenalties("Bravo").LATE == 20 and late.saveButton.label.text == "Saved", "and saving does")
  click(panel, "Requests")
  check(shows(panel, "Pending Sign-ups (0)"), "the requests")
end

-- ── 6. The core sign-up ────────────────────────────────────────────────
local function signup()
  loadModules()
  local CM = GuildOS.CoreManager
  local sent
  CM.BroadcastSignup = function(_, core, note, role) sent = { core = core, note = note, role = role } end
  local me = GuildOS:GetPlayerKey("Lead", "Realm")
  CM:Create("Alfa"); CM:Create("Bravo"); CM:Create("Sat")
  CM:AddMember(me, { name = "Lead", class = "MAGE", role = "rdps" }, "Alfa")
  GuildOS.db.cores.Alfa.schedule, GuildOS.db.cores.Alfa.leader = "Wed and Sun, 21h", "Chehul"
  GuildOS.db.cores.Bravo.signups = { [me] = { name = "Lead", class = "MAGE", role = "rdps", ts = GetServerTime() - 3 * 3600 } }
  GuildOS:ShowCoreSignupFrame()
  local f = _G.GuildOSCoreSignupFrame
  check(f and f:IsShown(), "the sign-up window opens")
  f.content:SetWidth(430)
  GuildOS:ShowCoreSignupFrame()   -- a second call closes it
  check(not f:IsShown(), "and the same call closes it")
  GuildOS:ShowCoreSignupFrame()
  check(f.states.Alfa == "you are a starter" and f.states.Bravo:find("^request sent ") and f.states.Sat:find("^missing "),
    "each card says where the player stands: " .. tostring(f.states.Bravo) .. " / " .. tostring(f.states.Sat))
  check(shows(f, "Wed and Sun, 21h") and shows(f, "leader Chehul") and shows(f, "no leader set"), "when it raids and who leads it")
  check(shows(f, "Loot: Rolls (MS > OS)"), "the core's loot rule in one line")
  local cancel = buttons(f, "Cancel request")
  check(#cancel == 1 and cancel[1]:IsVisible() and cancel[1].variant == "danger", "Cancel request is in sight, with no hover to find it")
  check(not shows(f, "Pending"), "and nothing says Pending in English")
  local src = assert(io.open(ADDON .. "/UI/FeaturePanels.lua", "rb")):read("*a")
  check(not src:find('"Pending "', 1, true), "the untranslated Pending is gone from the code")
  cancel[1].scripts.OnClick(cancel[1])
  check(not GuildOS.db.cores.Bravo.signups[me], "Cancel takes the request back")
  click(f, "Ask for a place")
  check(sent and sent.core == "Bravo", "Ask for a place asks, on its own core")
  click(f, "See the rule", 3)
  check(UI_OPENED and UI_OPENED[1] == "loot" and UI_OPENED[3] == "Sat", "See the rule opens the core's rule in the Loot window")
  f:Hide()
end

-- ── 4b. The corpse's items in the raid's chat (issue #658) ─────────────
local function lootList()
  loadModules()
  local LM = GuildOS.LootMaster
  local said = {}
  local realSay = LM.SafeSendChat
  LM.SafeSendChat = function(_, msg, channel) said[#said + 1] = { msg = msg, channel = channel } end
  local A = "|cffa335ee|Hitem:28770::::::::70:::::|h[Crown of the Abyssal Wind]|h|r"
  local B = "|cffa335ee|Hitem:28771::::::::70:::::|h[Gauntlets of the Dragonslayer]|h|r"
  local guid = "Creature-0-1-2-3-17257-0001"
  local realGUID = GuildOS.Compat.LootSourceGUID
  GuildOS.Compat.LootSourceGUID = function() return guid end
  LM.lootListSaid = nil
  LM:AnnounceLootList({ { slot = 1, link = A }, { slot = 2, link = B } })
  check(#said == 1 and said[1].msg == "Loot: " .. A .. " " .. B and said[1].channel == "RAID",
    "opening a corpse says its items in the raid's chat: " .. tostring(said[1] and said[1].msg))
  LM:AnnounceLootList({ { slot = 1, link = A }, { slot = 2, link = B } })
  check(#said == 1, "opening the same corpse again says nothing")
  guid = "Creature-0-1-2-3-17257-0002"
  LM:AnnounceLootList({ { slot = 1, link = A } })
  check(#said == 2 and said[2].msg == "Loot: " .. A, "another corpse is said")
  -- No source GUID on this client: the set of links keys the corpse.
  GuildOS.Compat.LootSourceGUID = function() return nil end
  LM:AnnounceLootList({ { slot = 1, link = B }, { slot = 2, link = A } })
  LM:AnnounceLootList({ { slot = 1, link = A }, { slot = 2, link = B } })
  check(#said == 3, "without a GUID the same items, in any order, are said once")
  -- Many items: lines under 255 bytes, no link cut.
  local many = {}
  for i = 1, 6 do many[i] = { slot = i, link = ("|cffa335ee|Hitem:%d::::::::70:::::|h[Item of the Long Name %d]|h|r"):format(30000 + i, i) } end
  local before = #said
  LM:AnnounceLootList(many)
  local joined, ok = "", true
  for i = before + 1, #said do
    ok = ok and #said[i].msg <= 255 and said[i].msg:find("^Loot: ") ~= nil
    joined = joined .. said[i].msg
  end
  local all = true
  for _, it in ipairs(many) do all = all and joined:find(it.link, 1, true) ~= nil end
  check(#said - before >= 2 and ok and all, "a long list splits into lines of 255 bytes or less, every link whole")
  -- WoW: Forever with a probe that measured its timer line dropped: nothing.
  local realNC, realBlocked = GuildOS.Compat.NeedsClick, LM.TimerChatBlocked
  GuildOS.Compat.NeedsClick = function() return true end
  LM.TimerChatBlocked = function() return true end
  before = #said
  LM:AnnounceLootList({ { slot = 1, link = "|cffa335ee|Hitem:1|h[X]|h|r" } })
  check(#said == before, "where the chat is measured blocked, nothing is said")
  GuildOS.Compat.NeedsClick, LM.TimerChatBlocked = realNC, realBlocked
  GuildOS.Compat.LootSourceGUID, LM.SafeSendChat = realGUID, realSay
end

for _, style in ipairs({ "guildos", "forever" }) do
  local UI = load(style)
  dropdown(UI)
  lootTab(UI)
  lootTable()
  popup()
  lootList()
  cores()
  signup()
  raidPoints()
end

-- A room that opens one of these sub-tabs hides the window's own bar (#447): the panels start where it was.
do
  local box = lootWindow()
  local bar, panel
  for _, c in ipairs(box.children) do
    if c.kind == "Frame" and c.h == 28 and c.points[1] and c.points[1][1] == "TOPLEFT" and not bar then bar = c end
  end
  box.SelectSub("history")
  for _, c in ipairs(box.children) do if c.shown and c ~= bar and c.kind == "Frame" then panel = c end end
  check(type(box.SetSubBarShown) == "function", "the Loot window lets a room hide its sub-tab bar")
  -- The client replaces an anchor of the same name; the stub keeps them all, so read the newest TOPLEFT.
  local function topLeft(fr)
    local last
    for _, pt in ipairs(fr and fr.points or {}) do if pt[1] == "TOPLEFT" then last = pt end end
    return last
  end
  box.SetSubBarShown(false)
  local p = topLeft(panel)
  check(bar and not bar.shown and p and p[1] == "TOPLEFT" and p[2] == bar and p[3] == "TOPLEFT",
    "hidden, the bar is gone and the open panel starts at its top")
  box.SetSubBarShown(true)
  p = topLeft(panel)
  check(bar.shown and p and p[2] == bar and p[3] == "BOTTOMLEFT", "shown again, the panel is back under it")
end

-- The points switched off at login (#650, dean8888 on 2.16.14): the module goes for the session, and neither the
-- Accounts tab nor the switch that turns them back on may go with it while the rule in force uses points.
do
  local P = GuildOS.Points
  local startup = GuildOS.State.startup
  GuildOS.Points = nil
  startup.dropped.dkp = true
  GuildOS.db.settings.modules.dkp = false
  GuildOS.db.settings.lootSystem = "epgp"
  check(GuildOS:PointsSwitchedOff() and GuildOS:LootSystemShowsDKP(),
    "switched off at login, the points' switch still shows while the rule uses EPGP")
  local box = lootWindow()
  local tab
  walk(box, function(f) if f.key == "accounts" then tab = f end end)
  check(tab ~= nil, "and the Loot window keeps its Accounts tab")
  box.SelectSub("accounts")
  local acc = box.panels.accounts
  check(acc and acc:IsVisible() and shows(acc, "Points are switched off on this character"),
    "which says the points are off on this character")
  local reloaded = false
  local was = ReloadUI
  ReloadUI = function() reloaded = true end
  click(acc, "Turn on and reload")
  ReloadUI = was
  check(GuildOS:IsFeatureEnabled("dkp") and reloaded, "and its button turns them on and reloads")

  GuildOS.db.settings.modules.dkp = false
  GuildOS.db.settings.lootSystem = "rolls"
  check(not GuildOS:LootSystemShowsDKP(), "on a rule with no points, the switch stays out of the way")
  box = lootWindow()
  tab = nil
  walk(box, function(f) if f.key == "accounts" then tab = f end end)
  check(tab == nil, "and so does the Accounts tab")

  GuildOS.Points = P
  startup.dropped.dkp = nil
  GuildOS.db.settings.modules.dkp = nil
end

print(("loot-window: %d checks passed"):format(checks))
