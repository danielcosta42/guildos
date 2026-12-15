-- An item's game tooltip on hover (#543), run against the real Core and UI/Helpers.lua: one shared way to show
-- an item wherever loot is listed. A link, an "item:" string or an item id shows the game's tooltip; anything
-- else shows nothing; shift held compares with what is worn; a row's hover is hooked, not replaced; a chat
-- line's item link shows itself, any other link does not. And every loot list goes through it.
--
--   luajit -e 'ADDON="."' tools/item-hover.lua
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
  local f = { shown = true, scripts = {}, hooks = {}, parent = parent }
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  function f:IsShown() return self.shown end
  function f:SetScript(name, fn) self.scripts[name] = fn end
  function f:HookScript(name, fn) self.hooks[name] = self.hooks[name] or {}; table.insert(self.hooks[name], fn) end
  function f:EnableMouse(on) self.mouse = on end
  function f:GetParent() return self.parent end
  function f:CreateFontString() return frame(self) end
  function f:CreateTexture() return frame(self) end
  return setmetatable(f, { __index = function(_, k) if type(k) == "string" and k:match("^%u") then return function() end end end })
end
UIParent = frame()
function CreateFrame(_, _, parent) return frame(parent) end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70888", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
function GetLocale() return "enUS" end
function GetRealmName() return "Realm" end
function GetServerTime() return 1790000000 end
function GetTime() return 1 end
function UnitFullName() return "Lead", "" end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
C_PlayerInfo = { ShouldDisplaySurname = function() return false end }
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
Enum = { SendAddonMessageResult = {} }
UISpecialFrames, SlashCmdList = {}, {}
DEFAULT_CHAT_FRAME = { AddMessage = function() end }

-- The game's tooltip, recording what it was asked.
local tip = { lines = {} }
GameTooltip = tip
function tip:SetOwner(owner, anchor) self.owner, self.anchor, self.link, self.shown, self.compared = owner, anchor, nil, false, false end
function tip:SetHyperlink(link)
  if link == "item:bad" then error("not an item") end
  self.link = link
end
function tip:Show() self.shown = true end
function tip:Hide() self.shown = false end
local shift = false
function IsShiftKeyDown() return shift end
function GameTooltip_ShowCompareItem(t) t.compared = true end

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
local UI = GuildOS.UI

-- ── What it shows ──────────────────────────────────────────────────────
local row = frame()
local LINK = "|cffa335ee|Hitem:28770::::::::70:::::|h[Nathrezim Mindblade]|h|r"
check(UI:ShowItemTooltip(row, LINK) and tip.link == LINK and tip.shown and tip.owner == row and tip.anchor == "ANCHOR_RIGHT",
  "a link shows the game's tooltip, beside the row")
check(UI:ShowItemTooltip(row, 28770) and tip.link == "item:28770", "an item id shows it too")
check(UI:ShowItemTooltip(row, "28770") and tip.link == "item:28770", "and an id written as text")
check(UI:ShowItemTooltip(row, "item:19019") and tip.link == "item:19019", "and an item: string")
check(not UI:ShowItemTooltip(row, nil) and not UI:ShowItemTooltip(row, "") and not UI:ShowItemTooltip(row, "Thunderfury")
  and not UI:ShowItemTooltip(row, 0), "nothing, an empty name, a bare name or no id show nothing")
tip.shown = true
check(not UI:ShowItemTooltip(row, "item:bad") and not tip.shown, "a link the game refuses hides the tooltip instead of erroring")
shift = true
UI:ShowItemTooltip(row, LINK)
check(tip.compared, "shift held compares with what is worn, as the bags do")
shift = false
UI:ShowItemTooltip(row, LINK)
check(not tip.compared, "and only then")

-- ── A row's hover is hooked, not replaced ──────────────────────────────
local r = frame()
r.mine = 0
r:SetScript("OnEnter", function(self) self.mine = self.mine + 1 end)
UI:HoverItem(r, function(self) return self.itemId end)
check(r.mouse == true and r.hooks.OnEnter and r.hooks.OnLeave, "a row takes the hover by hooks, the mouse on")
r.itemId = 19019
tip.link = nil
r.hooks.OnEnter[1](r)
check(tip.link == "item:19019" and tip.shown, "hovering the row shows its item")
r.hooks.OnLeave[1](r)
check(not tip.shown, "leaving hides it")
r.itemId = nil
tip.link = nil
r.hooks.OnEnter[1](r)
check(tip.link == nil, "a row with no item shows nothing")
check(r.scripts.OnEnter ~= nil, "the row's own hover stays its own")

-- ── A chat line's links ────────────────────────────────────────────────
local line = frame()
UI:LinkHover(line)
tip.link = nil
line.scripts.OnHyperlinkEnter(line, "item:28770::::::::70")
check(tip.link == "item:28770::::::::70" and tip.anchor == "ANCHOR_CURSOR", "an item link in a chat line shows the item at the cursor")
tip.link = nil
line.scripts.OnHyperlinkEnter(line, "player:Ana")
check(tip.link == nil, "a player's link shows nothing")
line.scripts.OnHyperlinkLeave(line)
check(not tip.shown, "leaving the link hides it")

-- ── Every loot list goes through the shared hover ──────────────────────
local function read(path) return assert(io.open(ADDON .. "/" .. path)):read("*a") end
check(read("UI/LootWindow.lua"):find("UI:ShowItemTooltip(self, entry.itemLink)", 1, true), "the loot history")
check(read("UI/FeaturePanels.lua"):find("UI:ShowItemTooltip(self, self.itemLink)", 1, true), "the wishlists")
check(read("UI/FeaturePanels.lua"):find("UI:HoverItem(dr, function(self) return self.itemId end)", 1, true), "the priorities' item search")
check(read("UI/LootCouncil.lua"):find("UI:HoverItem(f.itemHover", 1, true), "the loot council's item")
check(read("UI/GuildBankPanel.lua"):find("GuildOS.UI:ShowItemTooltip(owner, l or id)", 1, true), "the guild bank")
check(read("UI/Salao.lua"):find("UI:LinkHover(r)", 1, true) and read("UI/CommunityPanel.lua"):find("UI:LinkHover(card)", 1, true),
  "the Hall's and the Community's guild chat")

print(string.format("item-hover: %d checks passed", checks))
