-- Skins (Settings > Interface, GuildOSDB.skin; Core/Data.lua's GuildOS.SkinPalettes, Core/Style.lua), run against
-- the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Core/Data.lua, Core/Style.lua, UI/Helpers.lua, UI/Kit.lua
-- and the screens with their own paper shades. Checks that
--   * every skin names every token: each base token of the Salão, and the wood's and the paper's in both modes;
--   * in every skin and mode the paper's inks read (the dark-mode test's checks), and the ink on the wood reads too:
--     the text, its soft and caption inks, the gold and the door on the window, the panel and the popup, a button's
--     label on its fill;
--   * switching writes in place (every module that captured a colour sees it), and the Salão comes back exactly;
--   * a skin's art is on disk, a TGA WoW draws, with the Salão's shapes; its faces are in Media/Fonts.
--
--   luajit -e 'ADDON="."' tools/skins.lua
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
  function f:GetParent() return self.parent end
  function f:SetText(t) self.text_ = t end
  function f:GetText() return self.text_ end
  function f:SetTextColor(r, g, b) self.color = { r = r, g = g, b = b } end
  function f:SetVertexColor(r, g, b) self.color = { r = r, g = g, b = b } end
  function f:CreateFontString() return frame(self) end
  function f:CreateTexture() return frame(self) end
  function f:GetWidth() return 100 end
  function f:GetHeight() return 20 end
  function f:GetFrameLevel() return 1 end
  function f:HookScript() end
  function f:SetScript(n, fn) self.scripts[n] = fn end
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
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
Enum = { SendAddonMessageResult = {} }
UISpecialFrames, SlashCmdList = {}, {}
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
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
dofile(ADDON .. "/UI/Kit.lua")
local UI, C, Kit = GuildOS.UI, GuildOS.Colors, GuildOS.Kit

for _, f in ipairs({ "UI/Salao.lua", "UI/CalendarPanel.lua", "UI/CommunityPanel.lua", "UI/PointsPanel.lua",
  "UI/RaiderPanel.lua", "UI/CraftOrdersPanel.lua", "UI/RecipesPanel.lua", "UI/ModAlerts.lua" }) do
  local ok, err = pcall(dofile, ADDON .. "/" .. f)
  check(ok, f .. " loads: " .. tostring(err))
end

local function hx(c) return string.format("%02x%02x%02x", c.r * 255 + 0.5, c.g * 255 + 0.5, c.b * 255 + 0.5) end
local function snap(c) return { r = c.r, g = c.g, b = c.b, a = c.a } end
local function same(a, b) return a.r == b.r and a.g == b.g and a.b == b.b and a.a == b.a end

-- WCAG contrast of the paper's inks and lines, for whichever paper is on.
local INKS = { "paperInk", "paperSoft", "paperTitle", "paperLink", "quietInk" }
local function readsOn(what, c, grounds)
  for _, g in ipairs(grounds) do
    local ratio = UI.Contrast(c, C[g])
    check(ratio >= 4.5, ("%s reads at %.2f:1 on C.%s, under 4.5:1"):format(what, ratio, g))
  end
end
local function palette(name, lines)
  for _, k in ipairs(INKS) do readsOn(name .. " C." .. k, C[k], { "paper", "paperLight", "paperBox" }) end
  readsOn(name .. " the quiet button's ink", C.quietInk, { "quiet" })
  -- A step's pill at rest: the light one read at 4.15:1, kept; the dark one does no worse than 4:1.
  check(UI.Contrast(C.paperSoft, C.paperShade) >= 4, name .. " the soft ink reads on a step's pill")
  readsOn(name .. " a selected chip's label", C.quiet, { "paperTitle" })
  for _, w in ipairs({ "paperMark", "paperMarkTitle" }) do readsOn(name .. " a glyph's white letter", C.white, { w }) end
  for k, c in pairs(UI.STATUS_INK) do readsOn(name .. " the status ink " .. k, c, { "paper", "paperLight" }) end
  for k, c in pairs(UI.CLASS_INK) do readsOn(name .. " the class ink " .. k, c, { "paper", "paperLight" }) end
  for q, c in pairs(UI.QUALITY_INK) do readsOn(name .. " the quality ink " .. q, c, { "paper", "paperLight" }) end
  for _, k in ipairs({ "text", "textSoft", "label", "labelDim", "ok", "warn", "danger", "info", "epic", "gold", "gold2", "white" }) do
    local r, g, b = UI.PaperRGB(C[k].r, C[k].g, C[k].b)
    readsOn(name .. " C." .. k .. " as the paper prints it", { r = r, g = g, b = b }, { "paper", "paperLight" })
  end
  for file, c in pairs(GuildOS.ClassColors) do
    local r, g, b = UI:InkFor("paper", "class", file)
    readsOn(name .. " a " .. file .. " on the paper", { r = r, g = g, b = b }, { "paper", "paperLight" })
  end
  if lines then
    for _, k in ipairs({ "paperLine", "paperRule" }) do
      local ratio = UI.Contrast(C[k], C.paper)
      check(ratio >= 1.5, ("%s C.%s shows at %.2f:1 on the paper, under 1.5:1"):format(name, k, ratio))
    end
    for _, g in ipairs({ "paperLight", "quiet" }) do
      local ratio = UI.Contrast(C.paperEdge, C[g])
      check(ratio >= 1.5, ("%s the field's and the quiet button's edge shows at %.2f:1 on C.%s"):format(name, ratio, g))
      ratio = UI.Contrast(C.paperRule, C[g])
      check(ratio >= 1.5, ("%s C.paperRule shows at %.2f:1 on C.%s"):format(name, ratio, g))
    end
    local ratio = UI.Contrast(C.paperOffInk, C.paperOff)
    check(ratio >= 3, ("%s a disabled label reads at %.2f:1 on its fill (about 60%% of the paper's)"):format(name, ratio))
  end
end

-- The ink on the wood: what the window, a panel and a popup carry, and a button's label on its fill.
local function wood(name)
  for _, ground in ipairs({ "bg", "panel", "popup", "well" }) do
    for _, ink in ipairs({ "text", "textSoft", "label", "gold", "gold2", "door" }) do
      readsOn(name .. " C." .. ink .. " on the wood", C[ink], { ground })
    end
  end
  readsOn(name .. " the primary button's label", C.crimsonInk, { "crimson" })
  readsOn(name .. " the dark button's label", C.darkInk, { "darkButton" })
  readsOn(name .. " a label on gold", C.onGold, { "gold" })
  readsOn(name .. " the crest's letter", C.crestInk, { "crest" })
  check(UI.Contrast(C.lineHi, C.bg) >= 1.8, name .. " the metal line shows on the window")
  check(UI.Contrast(C.line, C.bg) >= 1.15, name .. " a row's line shows on the window")
end

-- ── Every skin names every token ──────────────────────────────────────────
local SKINS = { "salao", "engenhoca" }
for _, id in ipairs(GuildOS.Style.ORDER) do check(GuildOS.SkinPalettes[id], "Core/Data.lua has the palette of " .. id) end
check(#GuildOS.Style.ORDER == #SKINS, "the two skins")
for _, id in ipairs(SKINS) do
  local P = GuildOS.SkinPalettes[id]
  for _, k in ipairs(GuildOS.SKIN_BASE_KEYS) do check(P.base[k] and P.base[k].r, ("%s names the base token %s"):format(id, k)) end
  for k in pairs(P.base) do check(C[k] ~= nil, ("%s's token %s is a colour of the palette"):format(id, k)) end
  for _, mode in ipairs({ "light", "dark" }) do
    for _, k in ipairs(GuildOS.WOOD_KEYS) do check(P.wood[mode][k], ("%s %s names the wood token %s"):format(id, mode, k)) end
    for _, k in ipairs(GuildOS.PAPER_KEYS) do check(P.paper[mode][k], ("%s %s names the paper token %s"):format(id, mode, k)) end
  end
end
local tokens = 0
for k, c in pairs(C) do
  if type(c) == "table" and c.r and k ~= "white" then
    local known = GuildOS.SkinPalettes.salao.base[k] or GuildOS.SkinPalettes.salao.wood.light[k]
      or GuildOS.SkinPalettes.salao.paper.light[k]
    -- The legacy keys are copies of a token (Core/Data.lua's ALIASES).
    if known then tokens = tokens + 1 end
  end
end
check(tokens >= 50, ("the palette's tokens are counted (%d)"):format(tokens))

-- ── The four looks read ───────────────────────────────────────────────────
local before, ids = {}, {}
for k, c in pairs(C) do if type(c) == "table" and c.r then before[k] = snap(c); ids[k] = c end end
local shadesBefore = {}
for i, s in ipairs(GuildOS.PaperShades) do shadesBefore[i] = snap(s.c) end
local fontsBefore = {}
for k, v in pairs(GuildOS.Fonts) do if type(v) == "table" then fontsBefore[k] = v.file end end

local steps = {}
for _, id in ipairs(SKINS) do
  for _, dark in ipairs({ false, true }) do
    local name = ("%s %s:"):format(id, dark and "dark" or "light")
    GuildOSDB.skin, GuildOSDB.darkMode = id ~= "salao" and id or nil, dark or nil
    GuildOS.Style:Resolve()
    check(GuildOS.Style:Current() == id and GuildOS.skin == id and GuildOS:IsDarkPaper() == dark, name .. " Style:Resolve reads the choice")
    for k, c in pairs(C) do
      if type(c) == "table" and c.r then check(c == ids[k], name .. " C." .. k .. " is the same table") end
    end
    palette(name, dark)
    wood(name)
    -- The screens' own shades stay on the paper: a step from it, about as far as on the parchment.
    for i, s in ipairs(GuildOS.PaperShades) do
      if not s.wood then
        local step, key = UI.Contrast(s.c, C.paper), (dark and "d" or "l") .. i
        if id == "salao" then
          steps[key] = step
        else
          check(step <= steps[key] * 1.25 + 0.1, ("%s screen shade #%d stays near the paper (%.2f:1, the Salão's %.2f:1)")
            :format(name, i, step, steps[key]))
        end
      end
    end
    local tint = GuildOS.WoodTint
    check((tint ~= nil) == dark, name .. " the boards are tinted only with dark cards")
  end
end

-- ── And back to the Salão's light: exactly as it was ──────────────────────
GuildOSDB.skin, GuildOSDB.darkMode = nil, nil
GuildOS.Style:Resolve()
for k, c in pairs(C) do
  if type(c) == "table" and c.r then check(same(c, before[k]), "back to the Salão, C." .. k .. " is as it was") end
end
for i, s in ipairs(GuildOS.PaperShades) do check(same(s.c, shadesBefore[i]), ("back to the Salão, screen shade #%d"):format(i)) end
for k, f in pairs(fontsBefore) do check(GuildOS.Fonts[k].file == f, "back to the Salão, the face of " .. k) end
check(GuildOS.Style.ART.wood:find("\\Salao\\wood$"), "back to the Salão, its boards")
check(GuildOS.WoodTint == nil, "and no tint on them")
-- The Salão's light palette is the shipped one (the parchment, the gold, the crimson, the crest's red).
local SHIPPED = { paper = "f3e4c2", gold = "ffd100", crimson = "b0261b", bg = "24170d", lineHi = "6b5326",
  crest = "6b1c12", crestInk = "ffd24a", entryLine = "4a3519", close = "c3271d", closeLine = "d6a84b" }
for k, h in pairs(SHIPPED) do check(hx(C[k]) == h, ("the Salão's C.%s is #%s (%s)"):format(k, h, hx(C[k]))) end

-- ── A skin's art and faces are on disk ────────────────────────────────────
local function onDisk(path)
  local rel = path:gsub("^Interface\\AddOns\\GuildOS\\", ""):gsub("\\", "/")
  local f = io.open(ADDON .. "/" .. rel, "rb")
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  return data
end
-- A texture's sides, from its BLP2 (tools/tga2blp.py) or its 32-bit top-left TGA; the path has no extension, so
-- the client takes the .blp, else the .tga.
local function size(data)
  if data:sub(1, 4) == "BLP2" then
    return data:byte(13) + data:byte(14) * 256, data:byte(17) + data:byte(18) * 256
  end
  return data:byte(13) + data:byte(14) * 256, data:byte(15) + data:byte(16) * 256
end
local function texture(path)
  return onDisk(path .. ".blp") or onDisk(path .. ".tga")
end
for id, own in pairs(GuildOS.Style.SKIN_ART) do
  check(GuildOS.Style:Has(id), id .. "'s art belongs to a skin")
  for _, name in ipairs(own.names) do
    check(GuildOS.Style.ART[name] ~= nil, ("%s's %s replaces a texture the look names"):format(id, name))
    local data = texture(own.dir .. name)
    check(data ~= nil, ("%s's %s is on disk (.blp or .tga)"):format(id, name))
    local w, h = size(data)
    if data:sub(1, 4) == "BLP2" then
      check(data:byte(5) == 1 and data:byte(12) == 1, ("%s's %s is a BLP2 with mipmaps"):format(id, name))
    else
      check(data:byte(3) == 2 and data:byte(17) == 32 and data:byte(18) == 0x28, ("%s's %s is a 32-bit top-left TGA"):format(id, name))
      check(#data == 18 + w * h * 4, ("%s's %s holds every pixel"):format(id, name))
    end
    -- The same shape as the Salão's, where the slices depend on it (a box, a bar, a disc).
    local mine = texture(GuildOS.Style.ART_DIR .. name)
    if ({ card = 1, ["card-line"] = 1, shadow = 1, button = 1, ["button-soft"] = 1, ["button-line"] = 1, pill = 1,
          ["pill-line"] = 1, orb = 1, disc = 1, circle = 1, ring = 1, ["ring-dash"] = 1 })[name] then
      local sw, sh = size(mine)
      check(w == sw and h == sh, ("%s's %s is %dx%d, as the Salão's"):format(id, name, sw, sh))
    end
  end
end
for id, faces in pairs(GuildOS.SkinFaces) do
  for role, file in pairs(faces) do
    check(onDisk(file) ~= nil, ("%s's %s face is on disk (%s)"):format(id, role, file))
  end
end

print(("skins: %d checks passed"):format(checks))
