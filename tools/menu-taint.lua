-- The addon's own menus stay off the game's shared UIDropDownMenu lists where the client has its Menu system
-- (#538, Compat.ShowMenu): those lists are global, the game's frames use them too, and an addon's Initialize or
-- ToggleDropDownMenu taints them (as StaticPopup did, #315). Runs the real Core/Compat.lua's ShowMenu and the four
-- menus that use it (UI/RosterFrame.lua, UI/GuildFinder.lua, UI/RaiderPanel.lua, UI/JoinRequests.lua are read for
-- the old calls) under a stub: with MenuUtil, no UIDropDownMenu call at all and the same lines as context-menu
-- elements; without it, the same lines through the addon's own menu (UI:ShowContextMenu), and still no
-- UIDropDownMenu call even where the client has it.
--
--   luajit -e 'ADDON="."' tools/menu-taint.lua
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

-- ── A stub client: just what Compat.ShowMenu reaches ─────────────────────
UIParent = { name = "UIParent" }
local made = {}
function CreateFrame(_, name, _, template)
  local f = { name = name, template = template }
  made[#made + 1] = f
  return f
end
GuildOS = { Compat = {} }
function GuildOS:SafeCall(fn, ...) return pcall(fn, ...) end

-- Only ShowMenu and the local it uses are taken from the file, so no other part of Compat needs the client.
local src = assert(io.open(ADDON .. "/Core/Compat.lua")):read("*a")
local a = src:find("local function checkedOf(e)", 1, true)
local b = src:find("\nend\n", src:find("function Compat.ShowMenu", 1, true), true)
check(a and b, "Core/Compat.lua has Compat.ShowMenu")
local chunk = assert(loadstring("local Compat = GuildOS.Compat\n" .. src:sub(a, b + 4)))
chunk()
local Compat = GuildOS.Compat

-- The old menu's calls, counted.
local dd = 0
local items, anchor
local function oldMenus()
  function UIDropDownMenu_CreateInfo() dd = dd + 1; return {} end
  function UIDropDownMenu_AddButton(info) dd = dd + 1; items[#items + 1] = info end
  function UIDropDownMenu_Initialize(frame, init) dd = dd + 1; frame.init = init end
  function ToggleDropDownMenu(_, _, frame, a2) dd = dd + 1; items, anchor = {}, a2; frame.init(frame, 1) end
end
oldMenus()

local on, clicked = false, 0
local function draw(add)
  add({ text = "Head", title = true })
  add({ text = "Go", func = function() clicked = clicked + 1 end })
  add({ text = "Pick", radio = true, checked = false, func = function() end })
  add({ text = "Switch", keepOpen = true, checked = function() return on end, func = function() on = not on end })
  add({ text = "Cancel" })
end

-- 1. The game's Menu system: a context menu, nothing of UIDropDownMenu.
local root, owner
local elems = {}
local function elem(kind) return function(_, text, a1, a2) elems[#elems + 1] = { kind = kind, text = text, a1 = a1, a2 = a2 } end end
MenuResponse = { Refresh = 2, Close = 3 }
MenuUtil = { CreateContextMenu = function(o, gen)
  owner, elems = o, {}
  root = { CreateTitle = elem("title"), CreateButton = elem("button"), CreateCheckbox = elem("checkbox"),
           CreateRadio = elem("radio") }
  gen(o, root)
end }
local btn = { name = "chip" }
check(Compat.ShowMenu("GuildOSTestMenu", btn, draw) == true, "with MenuUtil the menu opens")
check(dd == 0 and #made == 0, "with MenuUtil no UIDropDownMenu call and no template frame")
check(owner == btn, "its owner is the button")
check(#elems == 5 and elems[1].kind == "title" and elems[2].kind == "button" and elems[3].kind == "radio"
  and elems[4].kind == "checkbox" and elems[5].kind == "button", "the lines as a title, buttons, a radio and a tick")
elems[2].a1()
check(clicked == 1, "a button runs its function")
check(elems[4].a1() == false, "a tick reads its state at each draw")
check(elems[4].a2() == MenuResponse.Refresh and on == true and elems[4].a1() == true, "a kept-open tick flips and redraws")
check(elems[3].a2() == MenuResponse.Close, "a radio closes the menu")
elems[5].a1()   -- Cancel: nothing happens, no error
check(Compat.ShowMenu("GuildOSTestMenu", "cursor", draw) and owner == UIParent, "at the cursor its owner is UIParent")

-- Dividers (the roster menu's Rank section, #470): tidied first, then the game's CreateDivider.
local divs = Compat.MenuEntries(function(add)
  add({ divider = true }); add({ text = "A" }); add({ divider = true }); add({ divider = true })
  add({ text = "B" }); add({ divider = true })
end)
check(#divs == 3 and divs[1].text == "A" and divs[2].divider and divs[3].text == "B",
  "a divider is never first, last or doubled")
local divided = 0
local keepMU = MenuUtil
MenuUtil = { CreateContextMenu = function(o, gen)
  local r = { CreateTitle = elem("title"), CreateButton = elem("button"), CreateDivider = function() divided = divided + 1 end }
  gen(o, r)
end }
check(Compat.ShowMenu("GuildOSTestMenu", btn, function(add)
  add({ text = "A" }); add({ divider = true }); add({ text = "B" })
end) and divided == 1, "with MenuUtil a divider is the game's own")
MenuUtil = { CreateContextMenu = function(o, gen) gen(o, { CreateButton = elem("button") }) end }
check(Compat.ShowMenu("GuildOSTestMenu", btn, function(add)
  add({ text = "A" }); add({ divider = true }); add({ text = "B" })
end), "a Menu without CreateDivider still opens")
MenuUtil = keepMU

-- 2. No Menu system: the addon's own menu, the same lines; the client's UIDropDownMenu is there and never called.
MenuUtil, MenuResponse = nil, nil
on = false
local ctx
GuildOS.UI = { ShowContextMenu = function(_, a2, gen, x, y)
  ctx = { anchor = a2, x = x, y = y, entries = {} }
  gen(function(e) ctx.entries[#ctx.entries + 1] = e end)
  return true
end }
check(Compat.ShowMenu("GuildOSTestMenu", btn, draw) == true and ctx.anchor == btn, "without MenuUtil the addon's menu opens under the button")
check(dd == 0 and #made == 0, "without MenuUtil still no UIDropDownMenu call and no template frame")
check(#ctx.entries == 5 and ctx.entries[1].title and ctx.entries[2].func and ctx.entries[3].radio
  and ctx.entries[4].keepOpen and ctx.entries[5].func == nil, "the same lines reach it")
check(Compat.ShowMenu("GuildOSTestMenu", "cursor", draw, 3, -3) and ctx.anchor == "cursor" and ctx.x == 3 and ctx.y == -3,
  "at the cursor with the caller's offset")
GuildOS.UI.ShowContextMenu = function() error("boom") end
check(Compat.ShowMenu("GuildOSTestMenu", btn, draw) == false, "a menu that errors is not taken as shown")

-- 3. Neither: false, nothing made.
GuildOS.UI = nil
check(Compat.ShowMenu("GuildOSTestMenu", btn, draw) == false and dd == 0 and #made == 0,
  "with no menu at all ShowMenu says so, and never falls back to UIDropDownMenu")

-- 4. The addon's files never reach UIDropDownMenu (tools/taint-guard.lua checks every file).
local function lines(path)
  local f = io.open(ADDON .. "/" .. path)
  if not f then return "" end
  local s = f:read("*a"); f:close(); return s
end
for _, path in ipairs({ "UI/RosterFrame.lua", "UI/GuildFinder.lua", "UI/RaiderPanel.lua", "UI/JoinRequests.lua" }) do
  local s = lines(path)
  check(s:find("Compat.ShowMenu", 1, true), path .. " opens its menu through Compat.ShowMenu")
  check(not s:find("UIDropDownMenu_Initialize", 1, true) and not s:find("ToggleDropDownMenu", 1, true),
    path .. " calls no UIDropDownMenu itself")
end

print(string.format("menu-taint: %d checks passed", checks))
