-- The recruitment "Post to channel" popup (Modules/RecruitmentSystem.lua's CreatePopupFrame and ShowSendPopup),
-- run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua and Modules/RecruitmentSystem.lua under a
-- stubbed client whose font strings wrap: a long list of channels (WoW: Forever's) is cut to a few short names and
-- "+N more" on at most two lines, the whole list in its tooltip; the ad starts below its last line, never under it,
-- and the window grows to hold both, also when the game measured the text before laying it out and the layout runs
-- again a frame later (Discord, thanks Ley; #464).
--
--   luajit -e 'ADDON="."' tools/recruit-popup-layout.lua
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

-- A frame that keeps its points, text and size; a font string wraps at 6px a character, 14px a line.
local CHAR, LINE = 6, 14
local early = false
local function newObj(kind)
  local o = { kind = kind, points = {}, shown = true, w = 0, h = 0, text = "", wrap = false }
  return setmetatable(o, { __index = function(t, k)
    if k == "SetPoint" then return function(self, p, rel, rp, x, y)
      if type(rel) ~= "table" then rel, rp, x, y = nil, p, rel, rp end
      self.points[#self.points + 1] = { p, rel, rp, x or 0, y or 0 } end end
    if k == "ClearAllPoints" then return function(self) self.points = {} end end
    if k == "SetText" then return function(self, s) self.text = tostring(s or "") end end
    if k == "GetText" then return function(self) return self.text end end
    if k == "SetWidth" then return function(self, w) self.w = w end end
    if k == "SetHeight" then return function(self, h) self.h = h end end
    if k == "SetSize" then return function(self, w, h) self.w, self.h = w, h end end
    if k == "GetWidth" then return function(self) return self.w end end
    if k == "GetHeight" then return function(self) return self.h end end
    if k == "SetWordWrap" then return function(self, on) self.wrap = on end end
    if k == "Show" then return function(self) self.shown = true end end
    if k == "Hide" then return function(self) self.shown = false end end
    if k == "IsShown" then return function(self) return self.shown end end
    if k == "SetShown" then return function(self, on) self.shown = on and true or false end end
    if k == "SetMaxLines" then return function(self, n) self.maxLines = n end end
    if k == "SetScript" then return function(self, what, fn) self.scripts = self.scripts or {}; self.scripts[what] = fn end end
    -- Before the game has laid the text out (`early`), a string says one line, whatever it holds.
    if k == "GetStringHeight" then return function(self)
      if self.text == "" then return 0 end
      if early or not self.wrap or (self.w or 0) <= 0 then return LINE end
      local lines = math.ceil(#self.text * CHAR / self.w)
      if self.maxLines and self.maxLines > 0 then lines = math.min(lines, self.maxLines) end
      return lines * LINE end end
    if k == "Lines" then return function(self) return math.ceil(#self.text * CHAR / self.w) end end
    if k == "CreateFontString" then return function() return newObj("FontString") end end
    if k == "CreateTexture" then return function() return newObj("Texture") end end
    if type(k) == "string" and k:match("^[A-Z]") then return function() end end
    return nil
  end })
end
function CreateFrame(kind) return newObj(kind or "Frame") end
UIParent = newObj("Frame")
function hooksecurefunc() end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetRealmName() return "Realm" end
function UnitName() return "Me" end
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function InCombatLockdown() return false end
function time() return 1000 end
function strtrim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
local nextFrame = {}
C_Timer = { After = function(d, fn) if d == 0 then nextFrame[#nextFrame + 1] = fn end end,
            NewTicker = function() return { Cancel = function() end } end }
local function runNextFrame() local due = nextFrame; nextFrame = {}; for _, fn in ipairs(due) do fn() end end
local tip = { lines = {} }
GameTooltip = { SetOwner = function() tip.lines = {} end, AddLine = function(_, t) tip.lines[#tip.lines + 1] = t end,
                Show = function() tip.shown = true end, Hide = function() tip.shown = false end }
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/RecruitmentSystem.lua")
local col = { r = 1, g = 1, b = 1, a = 1 }
GuildOS.Colors = setmetatable({}, { __index = function() return col end })
GuildOS.UI = { CreateButton = function() local b = newObj("Button"); b.label = newObj("FontString"); return b end,
  SetButtonVariant = function() end, CreateCloseButton = function() return newObj("Button") end,
  StylePopup = function() end, Edge = function() return 1 end }
GuildOS.ApplyFont = function() end
GuildOS.IsOnGuildDB = function() return true end
GuildOS.IsOfficer = function() return true end

local R = GuildOS.Recruitment
local channels = {}
R._ActiveConfig = function() return { enabled = true, message = "We are recruiting for Karazhan, all roles welcome." } end
R._ResolveChannels = function() return channels, #channels end

local function show(list)
  channels = list
  R:ShowSendPopup()
  return R.popupFrame
end

-- The names: short, each once, three and "+N more".
check(R.ShortChannelName("General - Tirisfal Glades") == "General" and R.ShortChannelName("Trade - City") == "Trade"
  and R.ShortChannelName("LookingForGroup") == "LFG" and R.ShortChannelName("MyGuildChan") == "MyGuildChan",
  "a channel's short name drops its zone, and LookingForGroup is LFG")
check(R.ChannelSummary({}) == "-" and R.ChannelSummary({ "Trade - City" }) == "Trade", "none is -, one is its name")
local forever = { "Trade - City", "General - Tirisfal Glades", "LookingForGroup", "General - Thousand Needles",
  "General - The Barrens", "LocalDefense - The Barrens", "WorldDefense", "GuildRecruitment - City" }
check(R.ChannelSummary(forever) == "Trade, General, LFG +3 more (channels)",
  "Forever's list: Trade, General, LFG and the rest counted (" .. R.ChannelSummary(forever) .. ")")

-- One channel: one line, the ad right below it.
local f = show({ "[2] Trade" })
runNextFrame()
check(f.channelLine.wrap, "the channel line wraps")
local mp = f.msgText.points[1]
check(mp and mp[2] == f.channelLine and mp[1] == "TOPLEFT" and mp[3] == "BOTTOMLEFT" and mp[5] < 0,
  "the ad is anchored below the channel line, not at a fixed height")
local shortH = f.h
check(f.channelLine:GetStringHeight() == LINE and f.channelLine.h == LINE, "one channel: one line, and the line is that tall")

-- WoW: Forever's long list, in channels with long names: never past two lines, the whole list on hover.
local long = {}
for i = 1, 14 do long[i] = string.format("RealmChannelWithALongName%d - Some Zone Far Away", i) end
f = show(long)
runNextFrame()
check(f.channelLine.maxLines == 2, "the channel line is capped at two lines")
check(f.channelLine.h <= 2 * LINE and f.channelLine.h >= LINE, "and its height says so (" .. f.channelLine.h .. ")")
check(f.channelLine:GetText():find("more (channels)", 1, true), "the rest are counted, not listed")
check(f.channelLine:Lines() <= 2, "the text itself fits two lines (" .. f.channelLine:Lines() .. ")")
check(f.h - shortH == f.channelLine.h - LINE, "the window grows by the channel line's extra line: " .. shortH .. " -> " .. f.h)
local top = f.top or 38
local adTop = top + f.channelLine.h + 12
check(f.h >= adTop + f.msgText:GetStringHeight() + 16, "the ad fits below the channels, inside the window")
f.channelHit.scripts.OnEnter(f.channelHit)
check(tip.shown and #tip.lines == #long + 1 and tip.lines[2] == long[1] and tip.lines[#tip.lines] == long[#long],
  "hovering the line shows every channel, full names")
f.channelHit.scripts.OnLeave(f.channelHit)
check(not tip.shown, "and leaving it hides them")

-- Measured before the game laid the text out: one line at first, the right height a frame later.
early = true
f = show(long)
local earlyH = f.h
early = false
check(#nextFrame == 1, "the layout runs again a frame after Show")
runNextFrame()
check(f.h > earlyH and f.channelLine.h == f.channelLine:GetStringHeight(),
  "and then the window and the channel line take the real height: " .. earlyH .. " -> " .. f.h)
check(f.h >= top + f.channelLine.h + 12 + f.msgText:GetStringHeight() + 16, "the ad fits after it, too")

io.write(string.format("recruit-popup-layout: %d checks passed\n", checks))
