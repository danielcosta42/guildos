-- No GuildOS file reaches the game's shared, taint-prone UI state (#538).
--
-- An addon's code that writes a Blizzard global, fills the game's shared menu or fade lists, or sets a script on
-- one of the game's frames taints that state; the game's next secure use of it is blocked ("Interface action
-- failed because of an AddOn", ADDON_ACTION_BLOCKED / FORBIDDEN) and blamed on the addon, whatever other addon
-- (Auctionator, #538) was on screen. Scans every Lua file the TOC loads (outside Libs; Core/Probe.lua only lists
-- names) with comments and strings blanked (tools/compat-guard.lua's reader), and exits 1 naming each file:line:
--   - a call to the game's shared menu, popup and fade code (UIDropDownMenu_*, ToggleDropDownMenu, EasyMenu,
--     CloseDropDownMenus, StaticPopup_Show, StaticPopupDialogs, UIFrameFadeIn/Out, UIFrameFlash...); the addon has
--     its own (Compat.ShowMenu, UI:ShowContextMenu, GuildOS:ShowDialog, UI:FadeIn);
--   - the UIDropDownMenuTemplate, which hangs a frame on those lists;
--   - a write through _G (`_G.X =`, `_G["X"] =`) to anything but GuildOS itself or a GuildOS key-binding label;
--   - SetScript on one of the game's own frames (HookScript or hooksecurefunc instead).
-- A plain `Blizzard = ...` or `function Blizzard()` is luacheck's (.luacheckrc lists no Blizzard global as
-- writable). The guard is checked against bad lines of its own first.
--
--   luajit -e 'ADDON="."' tools/taint-guard.lua
ADDON = ADDON or "."
COMPAT_GUARD_LIBRARY = true
local G = dofile(ADDON .. "/tools/compat-guard.lua")
COMPAT_GUARD_LIBRARY = nil

local EXEMPT = { ["Core/Probe.lua"] = true }

-- The game's shared state an addon must not drive: as a bare name (a call, an alias, `_G.Name`).
local FORBIDDEN = {
  "ToggleDropDownMenu", "EasyMenu", "CloseDropDownMenus", "HideDropDownMenu",
  "StaticPopup_Show", "StaticPopupDialogs",
  "UIFrameFadeIn", "UIFrameFadeOut", "UIFrameFade", "UIFrameFlash", "UIFrameFlashStop",
}
local FORBIDDEN_PREFIX = { "UIDropDownMenu_", "UIDROPDOWNMENU_" }

-- The game's own frames (and their numbered families) whose scripts are the game's.
local BLIZZARD_FRAMES = {
  "UIParent", "WorldFrame", "GameTooltip", "ItemRefTooltip", "ShoppingTooltip%d", "DEFAULT_CHAT_FRAME",
  "ChatFrame%d+", "ChatFrame%d+EditBox", "ChatFrame%d+Tab", "GeneralDockManager", "FriendsFrame", "GuildFrame",
  "CommunitiesFrame", "AuctionFrame", "AuctionHouseFrame", "MailFrame", "SendMailFrame", "TradeFrame",
  "MerchantFrame", "GuildBankFrame", "WorldMapFrame", "Minimap", "PlayerFrame", "TargetFrame", "FocusFrame",
  "DropDownList%d", "StaticPopup%d", "LFGParentFrame", "WhoFrame", "CalendarFrame",
}

-- What a `_G` write may name.
local function ownGlobal(name)
  return name == "GuildOS" or (name:find("^BINDING_NAME_") and name:find("GuildOS", 1, true)) and true or false
end

local function scan(rel, src)
  local hits = {}
  local function hit(n, what) hits[#hits + 1] = string.format("%s:%d: %s", rel, n, what) end
  local raws = {}
  for raw in (src .. "\n"):gmatch("([^\n]*)\n") do raws[#raws + 1] = raw end
  local n = 0
  for line in (G.blank(src) .. "\n"):gmatch("([^\n]*)\n") do
    n = n + 1
    local raw = raws[n] or ""
    local function bare(pat, label)
      local from = 1
      while true do
        local s, e = line:find(pat, from)
        if not s then break end
        local before = line:sub(1, s - 1)
        local recv = before:match("([%w_]+)%s*[%.:]%s*$")
        local sep = before:match("[%.:]%s*$")
        if not sep or recv == "_G" then hit(n, label or line:sub(s, e)) end
        from = e + 1
      end
    end
    for _, name in ipairs(FORBIDDEN) do bare("%f[%w_]" .. name .. "%f[^%w_]") end
    for _, p in ipairs(FORBIDDEN_PREFIX) do bare("%f[%w_]" .. p .. "[%w_]*") end
    -- By string: _G["UIDropDownMenu_AddButton"], rawget(_G, "UIFrameFadeIn").
    for name in raw:gmatch("[\"']([%w_]+)[\"']") do
      for _, f in ipairs(FORBIDDEN) do if name == f then hit(n, name .. " (by name)") end end
      for _, p in ipairs(FORBIDDEN_PREFIX) do if name:sub(1, #p) == p then hit(n, name .. " (by name)") end end
    end
    if raw:find("UIDropDownMenuTemplate", 1, true) and not raw:match("^%s*%-%-") then
      hit(n, "UIDropDownMenuTemplate")
    end
    -- Writes through _G.
    for name in line:gmatch("%f[%w_]_G%s*%.%s*([%w_]+)%s*=[^=]") do
      if not ownGlobal(name) then hit(n, "_G." .. name .. " written") end
    end
    for s in line:gmatch("()%f[%w_]_G%s*%[") do
      local key, rest = raw:sub(s):match("^_G%s*%[%s*[\"']([^\"']+)[\"']%s*%]%s*(.?.?)")
      if rest and rest:match("^=[^=]") or rest == "=" then
        if not ownGlobal(key) then hit(n, "_G[\"" .. key .. "\"] written") end
      elseif not key then
        local after = line:sub(s):match("^_G%s*%b[]%s*(.?.?)")
        if after and (after:match("^=[^=]") or after == "=") then hit(n, "_G[...] written") end
      end
    end
    -- SetScript on the game's frames.
    for recv in line:gmatch("([%w_]+)%s*:%s*SetScript%s*%(") do
      local before = line:match("([%w_%.]*)" .. recv .. "%s*:%s*SetScript")
      if before == "" or before == nil or before == "_G." then
        for _, p in ipairs(BLIZZARD_FRAMES) do
          if recv:match("^" .. p .. "$") then hit(n, recv .. ":SetScript") end
        end
      end
    end
  end
  return hits
end

-- ── The guard itself, on lines of its own ───────────────────────────────
local function expect(src, want, what)
  local hits = scan("t.lua", src)
  if (#hits > 0) ~= want then
    io.stderr:write("FAIL: guard " .. what .. " (" .. (hits[1] or "no hit") .. ")\n")
    os.exit(1)
  end
end
expect('UIDropDownMenu_AddButton(info)\n', true, "flags a menu call")
expect('local f = CreateFrame("Frame", "X", UIParent, "UIDropDownMenuTemplate")\n', true, "flags the template")
expect('ToggleDropDownMenu(1, nil, f, "cursor")\n', true, "flags the menu toggle")
expect('UIFrameFadeIn(self, 0.1, 0, 1)\n', true, "flags the game's fade")
expect('local fade = rawget(_G, "UIFrameFadeOut")\n', true, "flags a fade by name")
expect('_G.ToggleGuildFrame = function() end\n', true, "flags a _G write")
expect('_G["ChatFrame_OnEvent"] = nil\n', true, "flags a _G string write")
expect('GameTooltip:SetScript("OnShow", fn)\n', true, "flags SetScript on the game's tooltip")
expect('ChatFrame1EditBox:SetScript("OnEnterPressed", fn)\n', true, "flags SetScript on a chat box")
expect('StaticPopupDialogs["X"] = {}\n', true, "flags a popup of the game's")
expect('_G.GuildOS = _G.GuildOS or {}\n', false, "lets GuildOS itself be written")
expect('_G["BINDING_NAME_CLICK GuildOSBulkNext:LeftButton"] = "Next"\n', false, "lets a GuildOS binding label be written")
expect('if _G["X"] == nil then end\n', false, "lets _G be read")
expect('GameTooltip:HookScript("OnShow", fn)\n', false, "lets the tooltip be hooked")
expect('row:SetScript("OnClick", fn); self.GameTooltip:SetScript("OnShow", fn)\n', false, "lets our own frames take scripts")
expect('local name = "UIDropDownMenu_AddButton"\n', true, "flags a forbidden name as a string (a lookup by name)")
expect('error("UIFrameFadeIn is never used here")\n', false, "lets a sentence name it")
expect('-- never UIDropDownMenu_AddButton or ToggleDropDownMenu here\n', false, "ignores comments")
expect('UI:FadeIn(f, 0.1); Compat.ShowMenu("M", b, draw)\n', false, "lets the addon's own fade and menu through")

-- ── Every file the TOC loads ────────────────────────────────────────────
local all = {}
for _, rel in ipairs(G.files(ADDON)) do
  if not EXEMPT[rel] then
    local fh = io.open(ADDON .. "/" .. rel, "rb")
    if not fh then
      all[#all + 1] = rel .. ":0: listed in the TOC but missing"
    else
      local src = fh:read("*a"); fh:close()
      for _, h in ipairs(scan(rel, src)) do all[#all + 1] = h end
    end
  end
end
for _, h in ipairs(all) do io.stderr:write(h .. "\n") end
if #all > 0 then
  io.stderr:write(#all .. " taint-prone use(s) of the game's shared UI (#538); see tools/taint-guard.lua's header.\n")
  os.exit(1)
end
print("taint-guard: no file reaches the game's shared menus, fades, popups, globals or frame scripts")
