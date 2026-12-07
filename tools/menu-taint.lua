-- The addon's own menus stay off the game's shared UIDropDownMenu lists where the client has its Menu system
-- (#538, Compat.ShowMenu): those lists are global, the game's frames use them too, and an addon's Initialize or
-- ToggleDropDownMenu taints them (as StaticPopup did, #315). Runs the real Core/Compat.lua's ShowMenu and the four
-- menus that use it (UI/RosterFrame.lua, UI/GuildFinder.lua, UI/RaiderPanel.lua, UI/JoinRequests.lua are read for
-- the old calls) under a stub: with MenuUtil, no UIDropDownMenu call at all and the same lines as context-menu
-- elements; without it, the same lines through UIDropDownMenu as before.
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
local a = src:find("local oldMenus = {}", 1, true)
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

-- 2. No Menu system: UIDropDownMenu as before, the same lines.
MenuUtil, MenuResponse = nil, nil
on = false
check(Compat.ShowMenu("GuildOSTestMenu", btn, draw) == true and anchor == btn, "without MenuUtil the old menu opens under the button")
check(#made == 1 and made[1].template == "UIDropDownMenuTemplate" and made[1].name == "GuildOSTestMenu", "its frame is made once")
check(items[1].isTitle and items[1].notCheckable, "a title")
check(items[2].notCheckable and items[2].func, "a button")
check(items[3].checked == false and not items[3].isNotRadio, "a radio")
check(items[4].checked == false and items[4].isNotRadio and items[4].keepShownOnClick, "a kept-open tick")
check(items[5].notCheckable and items[5].func == nil, "Cancel")
Compat.ShowMenu("GuildOSTestMenu", btn, draw)
check(#made == 1, "and reused")

-- 3. Neither: false, nothing made.
UIDropDownMenu_Initialize = nil
check(Compat.ShowMenu("GuildOSTestMenu", btn, draw) == false, "with no menu at all ShowMenu says so")

-- 4. The addon's files reach UIDropDownMenu only through Compat.ShowMenu.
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
