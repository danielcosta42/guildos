-- Whispering a crafter on WoW: Forever, where a name is "First Surname" (issue #579), run against the real
-- Core/Utils.lua, Modules/Professions.lua, Modules/ProfDirectory.lua, Modules/Alliance.lua, UI/ProfessionsPanel.lua,
-- UI/CraftOrdersPanel.lua and UI/CraftFinder.lua under a stubbed Forever client.
--
-- The recipe card's Whisper cut a guildmate's name at its first space: "/w Bia Can you craft [Item]?" whispered
-- "Bia" with the message "Can you craft...", and the game answered "No player named 'Bia Can'". A crafter filed
-- under the first name alone (a record from before 2.9.6, #482) and an ally whose name came in "First-Surname" did
-- the same. Every Whisper now goes to the whole "First-Surname", or is off when only a first name is known and the
-- roster does not single the member out: a surname is never guessed.
--
--   luajit -e 'ADDON="."' tools/crafter-whisper.lua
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

-- ── A permissive frame ──────────────────────────────────────────────────
local function noop() end
local Proxy = {}
-- Methods it does not model are no-ops; any other field is nil, as on a real frame.
local VERBS = { "^Set", "^Register", "^Unregister", "^Enable", "^Disable", "^Clear", "^Start", "^Stop", "^Add",
                "^Hook", "^Raise", "^Lower" }
Proxy.__index = function(_, k)
  local v = rawget(Proxy, k)
  if v ~= nil then return v end
  if type(k) == "string" then
    for _, verb in ipairs(VERBS) do if k:match(verb) then return noop end end
  end
  return nil
end
local all = {}
function Proxy.new(kind, parent)
  local o = setmetatable({ kind = kind, parent = parent, scripts = {}, shown = true, w = 0, h = 0, text = "" }, Proxy)
  all[#all + 1] = o
  return o
end
function Proxy:SetScript(n, fn) self.scripts[n] = fn end
function Proxy:GetScript(n) return self.scripts[n] end
function Proxy:HookScript(n, fn)
  local old = self.scripts[n]
  self.scripts[n] = function(...) if old then old(...) end; fn(...) end
end
function Proxy:SetSize(w, h) self.w, self.h = w, h end
function Proxy:SetWidth(w) self.w = w end
function Proxy:SetHeight(h) self.h = h end
function Proxy:GetWidth() return self.w end
function Proxy:GetHeight() return self.h end
function Proxy:SetText(t) self.text = t end
function Proxy:GetText() return self.text end
function Proxy:GetStringWidth() return #(self.text or "") * 6 end
function Proxy:GetStringHeight() return 14 end
function Proxy:HasFocus() return false end
function Proxy:GetFrameLevel() return 1 end
function Proxy:Show() self.shown = true end
function Proxy:Hide() self.shown = false end
function Proxy:SetShown(v) self.shown = v and true or false end
function Proxy:IsShown() return self.shown end
function Proxy:IsVisible() return self.shown end
function Proxy:GetObjectType() return self.kind end
function Proxy:IsMouseOver() return false end
function Proxy:IsEnabled() return rawget(self, "enabled") ~= false end
function Proxy:SetEnabled(v) self.enabled = v and true or false end
function Proxy:GetFrameLevel() return 1 end
function Proxy:GetName() return self.name end
function Proxy:GetParent() return self.parent end
function Proxy:CreateTexture() return Proxy.new("Texture", self) end
function Proxy:CreateFontString() return Proxy.new("FontString", self) end
function Proxy:SetFont() return true end
function Proxy:SetPoint(point) self.movedTo = point end
function CreateFrame(kind, name, parent)
  local f = Proxy.new(kind, parent)
  f.name = name
  if name then _G[name] = f end
  return f
end
-- Shown, and every parent shown too.
local function visible(o)
  while o do
    if not o.shown then return false end
    o = o.parent
  end
  return true
end
local function texts()
  local out = {}
  for _, o in ipairs(all) do
    if o.kind == "FontString" and visible(o) and o.text ~= "" then out[#out + 1] = o.text end
  end
  return out
end
local function showing(pattern)
  for _, t in ipairs(texts()) do if t:find(pattern, 1, true) then return true end end
  return false
end

-- ── The client: WoW: Forever ────────────────────────────────────────────
local NOW, timers = 1790500000, {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return {} end }
local function runTimers() while #timers > 0 do table.remove(timers, 1)() end end
function GetBuildInfo() return "1.60.1", "70009", "", 16001 end
WOW_PROJECT_ID = 1
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
DEFAULT_CHAT_FRAME = { AddMessage = noop }
SlashCmdList, UISpecialFrames = {}, {}
UIParent, GameTooltip = Proxy.new("Frame"), Proxy.new("GameTooltip")
function GetServerTime() return NOW end
function time() return NOW end
function GetTime() return NOW end
function IsInGuild() return true end
function GetGuildInfo() return "Ordem", "Member", 3 end
function hooksecurefunc() end
HandleModifiedItemClick = function() end
function IsAltKeyDown() return false end
function IsControlKeyDown() return false end
function IsShiftKeyDown() return false end
function debugstack() return "" end
function GetRealmName() return "Classic Beta PvE 2" end
function UnitName(u) if u == "player" then return "Ana" end end
function UnitFullName(u) if u == "player" then return "Ana", "Silva" end end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
C_Spell = { GetSpellInfo = function(id) return { name = "Spell " .. id, iconID = 136000 } end }
C_Item = { GetItemInfo = function(id)
  return "Item " .. id, "|Hitem:" .. id .. "|h[Item " .. id .. "]|h", 1, 1, 1, "", "", 1, "", 134400
end }
-- The guild: two Dudas, so "Duda" alone is either of them.
local ROSTER = { "Ana Silva", "Bia Souza", "Caio Reis", "Duda Melo", "Duda Costa" }
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i)
  local n = ROSTER[i]
  if n then return n, "Member", 3, 20, "Mage", "", "", "", true, 0, "MAGE" end
end
FauxScrollFrame_GetOffset = function() return 0 end
FauxScrollFrame_Update, FauxScrollFrame_OnVerticalScroll, FauxScrollFrame_SetOffset = noop, noop, noop
ChatFrame_SendTell = noop
local opened = {}
ChatFrame_OpenChat = function(text) opened[#opened + 1] = text end

local registry = {}
LibStub = setmetatable({
  NewLibrary = function(_, name) registry[name] = registry[name] or {}; return registry[name] end,
  GetLibrary = function(_, name) return registry[name] end,
  minor = 1,
}, { __call = function(_, name) registry[name] = registry[name] or {}; return registry[name] end })
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }

dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Data.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Libs/LibDeflate.lua")
dofile(ADDON .. "/Core/Style.lua")
dofile(ADDON .. "/UI/Spacing.lua")
dofile(ADDON .. "/UI/Helpers.lua")
dofile(ADDON .. "/UI/Layout.lua")
GuildOS.ProfCatalog = {
  build = "fixture",
  F = { line = 1, yellow = 2, grey = 3, out = 4, outCount = 5, enchant = 6, reqSkill = 7, spec = 8, focus = 9,
        src = 10, recipeItem = 11, category = 12, reagents = 13 },
  professions = { [164] = { child = 2938, primary = true, en = "Blacksmithing" } },
  specs = {},
  stations = {},
  byLine = { [164] = { 2660, 2661, 2662 } },
  recipes = {
    [2660] = { 164, 1, 15, 2862, 1, 0, 0, 0, 0, 1, 0, 0, { 2835, 1 } },
    [2661] = { 164, 1, 15, 2863, 1, 0, 0, 0, 0, 1, 0, 0, { 2835, 1 } },
    [2662] = { 164, 1, 15, 2864, 1, 0, 0, 0, 0, 1, 0, 0, { 2835, 1 } },
  },
}
dofile(ADDON .. "/Modules/Professions.lua")
dofile(ADDON .. "/Modules/ProfDirectory.lua")
dofile(ADDON .. "/UI/ProfessionsPanel.lua")
dofile(ADDON .. "/Modules/RecipeTracker.lua")
dofile(ADDON .. "/Modules/CraftOrders.lua")
dofile(ADDON .. "/UI/CraftOrdersPanel.lua")
dofile(ADDON .. "/UI/CraftFinder.lua")
dofile(ADDON .. "/Modules/Alliance.lua")

local P = GuildOS.Professions
local REALM = "Classic Beta PvE 2"
local BIA = P.KeyFor("Bia Souza")
local CAIO_OLD, DUDA_OLD = "Caio-" .. REALM, "Duda-" .. REALM   -- filed under the first name alone (before 2.9.6)
check(BIA == "Bia Souza-" .. REALM, "a Forever member key is the roster's whole name")
local function knows(id) return { src = "addon", ts = NOW, profs = { [164] = { rank = 50, max = 75, h = 1, n = 1, recipes = { id }, extra = {} } } } end
GuildOS.db = { members = {}, recipes = {}, settings = {}, craftOrders = {}, professions = {
  [BIA] = knows(2660), [CAIO_OLD] = knows(2661), [DUDA_OLD] = knows(2662) } }

-- ── The helper ──────────────────────────────────────────────────────────
check(GuildOS:WhisperName("Bia Souza", BIA) == "Bia Souza", "a guildmate's whole name is whispered whole")
check(GuildOS:WhisperName(nil, BIA) == "Bia Souza", "the key alone gives it too")
check(GuildOS:WhisperName("Bia", BIA) == "Bia Souza", "a first name alone never wins over the key's whole name")
check(GuildOS:WhisperName("Bia-Souza") == "Bia Souza", "a sender's First-Surname is the whole name")
check(GuildOS:WhisperName("Caio", CAIO_OLD) == "Caio Reis", "a first-name key is the roster's one Caio")
check(GuildOS:WhisperName("Duda", DUDA_OLD) == nil, "two Dudas on the roster: no surname is guessed")
check(GuildOS:WhisperName("Bia") == nil, "a first name with no key is never resolved against the roster")
check(GuildOS:WhisperTarget(GuildOS:WhisperName(nil, BIA)) == "Bia-Souza", "and /w takes it as Bia-Souza")

-- ── The recipe card (the Crafts tab): the reported bug ──────────────────
UI = GuildOS.UI
function UI:OpenWindow() return true end
local container = CreateFrame("Frame")
container:SetSize(1200, 620)
local panel = GuildOS:CreateCraftsTab(container)
container.LayoutCrafts(1200)
container.scripts.OnShow(container)
runTimers()
panel.parent:SetSize(900, 600)
panel:Relayout()

local function cardWhisper(item)
  opened = {}
  check(GuildOS:ShowCraftFor(item) and panel.detail.shown, "item " .. item .. " opens its recipe card")
  local w = panel.detail.who[1]
  check(w and w.shown and w.whisper.shown, "item " .. item .. ": its crafter is listed with a Whisper")
  return w.whisper
end
local b = cardWhisper(2862)
check(b:IsEnabled(), "Bia's Whisper is on")
b.scripts.OnClick(b)
check(opened[1] and opened[1]:find("^/w Bia%-Souza Can you craft "),
  "Whisper on the card opens /w Bia-Souza, not /w Bia (got " .. tostring(opened[1]) .. ")")
b = cardWhisper(2863)
b.scripts.OnClick(b)
check(opened[1] and opened[1]:find("^/w Caio%-Reis Can you craft "), "a crafter filed under Caio alone is whispered Caio-Reis")
b = cardWhisper(2864)
check(not b:IsEnabled(), "a Duda whom the roster cannot single out: the Whisper is off")
b.scripts.OnClick(b)
check(#opened == 0, "and a click whispers nobody")

-- ── The Craft Finder ────────────────────────────────────────────────────
local host = CreateFrame("Frame")
local f = GuildOS:CreateRealmSearch(host)
local function finderWhisper(item)
  opened = {}
  f.RunQuery(item)
  local r = f.rows[1]
  check(r and r.shown and r.whisper.shown, "the Craft Finder lists item " .. item .. "'s crafter")
  return r.whisper
end
b = finderWhisper(2862)
b.scripts.OnClick(b)
check(opened[1] and opened[1]:find("^/w Bia%-Souza Can you craft "),
  "the Craft Finder whispers Bia-Souza (got " .. tostring(opened[1]) .. ")")
b = finderWhisper(2863)
check(f.rows[1].name.text == "Caio Reis", "the first-name record shows the roster's whole name")
b.scripts.OnClick(b)
check(opened[1] and opened[1]:find("^/w Caio%-Reis Can you craft "), "and whispers Caio-Reis")
b = finderWhisper(2864)
check(not b:IsEnabled(), "the ambiguous Duda: off in the Craft Finder too")

-- ── An allied crafter ───────────────────────────────────────────────────
local A = GuildOS.Alliance
GuildOS.AllianceLink = { Pact = function() return { tag = "ALLY" } end, Shares = function() return true end }
local DIR = { { guild = "Guilda B", members = {
  { key = "Eva Lopes-" .. REALM, name = "Eva-Lopes", class = "MAGE", recipes = { [2862] = "Blacksmithing" } },
  { key = "Fabi-" .. REALM, name = "Fabi", class = "MAGE", recipes = { [2862] = "Blacksmithing" } } } } }
A.Directory = function() return DIR end
local found = A:FindCrafters(2862)
local by = {}
for _, c in ipairs(found) do by[c.name] = c end
check(by["Eva Lopes"] and by["Eva Lopes"].whisper == "Eva Lopes",
  "an ally named Eva-Lopes is Eva Lopes, whispered without the realm (Ambiguate cut her to Eva)")
check(by["Fabi"] and by["Fabi"].whisper == false, "an ally known by a first name only: no whisper")
f.RunQuery(2862)
local eva, fabi
for i = 1, 3 do
  local r = f.rows[i]
  if r and r.shown and r.name.text == "Eva Lopes" then eva = r end
  if r and r.shown and r.name.text == "Fabi" then fabi = r end
end
check(eva and fabi, "the Craft Finder lists both allies")
opened = {}
eva.whisper.scripts.OnClick(eva.whisper)
check(opened[1] and opened[1]:find("^/w Eva%-Lopes Can you craft "), "the ally is whispered Eva-Lopes")
check(not fabi.whisper:IsEnabled(), "and the first-name-only ally's Whisper is off")

print("crafter-whisper: " .. checks .. " checks passed")
