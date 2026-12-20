-- Every texture the addon names is in Media/, and nothing it names dangles (branch claude/art-blp: the art became
-- BLP2, tools/tga2blp.py, and a few files stayed TGA). A path the client cannot find draws as a green square, or
-- nothing, and no error says which; this catches it here.
--
-- What it reads:
--   * every string literal in the addon's Lua (not tools/, not Libs/) that names Interface\AddOns\GuildOS\Media\...,
--     and every `<local> .. "literal"` where <local> is such a Media prefix (UI/Minimap.lua's MEDIA and the like);
--   * the paths built at run time: Core/Style.lua's ART in each skin, UI/VeilFx.lua's PATH and GlobePath over
--     Modules/WinterVeil.lua's scenes and the four rarities, UI/Onboarding.lua's painting keys, and
--     Modules/Achievements.lua's insignias (each series, 1..DRAWN).
-- A texture path has no extension (the client takes the .blp, else the .tga), or names a file that is on disk as
-- written. A name on disk as both .blp and .tga is ambiguous and fails.
--
--   luajit -e 'ADDON="."' tools/media-refs.lua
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

local PREFIX = "Interface\\AddOns\\GuildOS\\"
local MEDIA = PREFIX .. "Media\\"   -- what GuildOS.MEDIA is in the full addon

local function read(rel)
  local f = io.open(ADDON .. "/" .. rel, "rb")
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  return data
end

local function exists(rel)
  local f = io.open(ADDON .. "/" .. rel, "rb")
  if f then f:close() end
  return f ~= nil
end

-- A client path -> the file on disk it reaches, or nil and why.
local resolved, refs = {}, 0
local function resolve(path, where)
  refs = refs + 1
  check(path:sub(1, #PREFIX) == PREFIX, where .. ": " .. path .. " is under the addon's folder")
  local rel = path:sub(#PREFIX + 1):gsub("\\", "/")
  check(rel:find("^Media/"), where .. ": " .. path .. " is under Media")
  check(not rel:find("/$"), where .. ": " .. path .. " names a file, not a folder")
  local ext = rel:match("%.(%w+)$")
  if ext and ext:lower() ~= "blp" and ext:lower() ~= "tga" then
    check(exists(rel), where .. " names " .. rel .. ", which ships")   -- a font, a sound
    resolved[rel] = true
    return
  end
  if ext then
    check(exists(rel), where .. " names " .. rel .. ", which ships")
    resolved[rel] = true
    return
  end
  local blp, tga = exists(rel .. ".blp"), exists(rel .. ".tga")
  check(blp or tga, where .. " names " .. rel .. ", which ships as .blp or .tga")
  check(not (blp and tga), rel .. " is on disk as both .blp and .tga: which one the client draws is not ours to choose")
  resolved[rel .. (blp and ".blp" or ".tga")] = true
end

-- 1. The literals.
local p = io.popen('git -C "' .. ADDON .. '" ls-files "*.lua"')
local files = {}
for line in p:lines() do
  if not line:find("^tools/") and not line:find("^Libs/") then files[#files + 1] = line end
end
p:close()
check(#files > 100, "the scan covers the addon's files (" .. #files .. ")")

local literal, joined = 0, 0
for _, rel in ipairs(files) do
  local src = read(rel)
  -- the source without its comments, so a path in prose is not a reference
  local code = src:gsub("%-%-%[(=*)%[.-%]%1%]", ""):gsub("%-%-[^\n]*", "")
  local prefixes = {}
  for name, value in code:gmatch('local%s+([%w_]+)%s*=%s*"(Interface\\\\AddOns\\\\GuildOS\\\\Media\\\\[^"]-)"') do
    prefixes[name] = value:gsub("\\\\", "\\")
  end
  -- GuildOS.MEDIA (Core/Config.lua, issue #480): the same folder, under the addon's own name. A local set to it, or
  -- to it joined to a subfolder, is a prefix; GuildOS.MEDIA .. "literal" is a reference.
  for name, tail in code:gmatch('local%s+([%w_]+)%s*=%s*GuildOS%.MEDIA%s*%.%.%s*"([^"]-)"') do
    prefixes[name] = MEDIA .. tail:gsub("\\\\", "\\")
  end
  for name, rest in code:gmatch('local%s+([%w_]+)%s*=%s*GuildOS%.MEDIA([^\n]*)') do
    if not rest:find("^%s*%.%.") then prefixes[name] = MEDIA end
  end
  -- and a local joined from such a prefix (local FONT_DIR = MEDIA .. "Fonts\\") is one too
  for name, base, tail in code:gmatch('local%s+([%w_]+)%s*=%s*([%w_]+)%s*%.%.%s*"([^"]-\\\\)"') do
    if prefixes[base] then prefixes[name] = prefixes[base] .. tail:gsub("\\\\", "\\") end
  end
  for tail in code:gmatch('GuildOS%.MEDIA%s*%.%.%s*"([^"]+)"') do
    local full = MEDIA .. tail:gsub("\\\\", "\\")
    if not full:find("\\$") then
      joined = joined + 1
      resolve(full, rel .. " (GuildOS.MEDIA .. \"" .. tail .. "\")")
    end
  end
  for value in code:gmatch('"(Interface\\\\AddOns\\\\GuildOS\\\\Media\\\\[^"]-)"') do
    value = value:gsub("\\\\", "\\")
    -- a whole path; a folder prefix ("...\\Media\\" or "...\\Salao\\") is checked through what it is joined to
    if not value:find("\\$") then
      literal = literal + 1
      resolve(value, rel)
    end
  end
  for name, tail in code:gmatch('([%w_]+)%s*%.%.%s*"([^"]+)"') do
    if prefixes[name] then
      local full = prefixes[name] .. tail:gsub("\\\\", "\\")
      if not full:find("\\$") then
        joined = joined + 1
        resolve(full, rel .. " (" .. name .. " .. \"" .. tail .. "\")")
      end
    end
  end
end
check(literal + joined >= 10, "the source names textures directly (" .. literal .. " + " .. joined .. ")")

-- 2. The paths built at run time.
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), Dialogs = {}, MEDIA = MEDIA }
dofile(ADDON .. "/Core/Style.lua")
local S = GuildOS.Style

local function artOf(where)
  local n = 0
  for name, path in pairs(S.ART) do
    resolve(path, where .. " Style.ART." .. name)
    n = n + 1
  end
  return n
end
check(artOf("the Salão's") >= 20, "the look names its textures")
for id, own in pairs(S.SKIN_ART) do
  for _, name in ipairs(own.names) do resolve(own.dir .. name, id .. "'s own " .. name) end
end

-- The onboarding's paintings: Picture:Path is ART_DIR .. "onboarding\\" .. key.
do
  local ui = read("UI/Onboarding.lua")
  check(ui:find('GuildOS%.Style%.ART_DIR %.%. "onboarding\\\\" %.%. key\n'), "UI.Picture's path is ART_DIR .. onboarding\\ .. key")
  local list = ui:match("Picture%.KEYS = {}%s*for _, key in ipairs%(({.-})%) do")
  check(list ~= nil, "UI/Onboarding.lua lists the paintings' keys")
  local nk = 0
  for key in list:gmatch('"([%w%-]+)"') do
    resolve(S.ART_DIR .. "onboarding\\" .. key, "UI.Picture " .. key)
    nk = nk + 1
  end
  check(nk >= 20, "every painting is checked (" .. nk .. ")")
end

-- Winter Veil: Fx.PATH, and every globe GlobePath can name.
do
  GuildOS.CountedCreateFrame = function() end
  dofile(ADDON .. "/UI/VeilFx.lua")
  local Fx = GuildOS.VeilFx
  local np = 0
  for key, path in pairs(Fx.PATH) do
    if not path:find("\\$") then
      resolve(path, "VeilFx.PATH." .. key)
      np = np + 1
    end
  end
  check(np >= 7, "the Veil's own files are checked (" .. np .. ")")
  local scenes = read("Modules/WinterVeil.lua"):match("WV%.SCENES = (%b{})")
  check(scenes ~= nil, "Modules/WinterVeil.lua lists the scenes")
  local ng = 0
  for _, big in ipairs({ false, true }) do
    resolve(Fx.GlobePath(nil, nil, big), "the closed globe" .. (big and ", 256" or ""))
    for scene in scenes:gmatch('"([%w%-]+)"') do
      for _, rarity in ipairs(Fx.RARITY_ORDER) do
        resolve(Fx.GlobePath(scene, rarity, big), "the globe " .. scene .. "-" .. rarity .. (big and ", 256" or ""))
        ng = ng + 1
      end
    end
  end
  check(ng == 40, "every globe, at 128 and at 256 (" .. ng .. ")")
end

-- The Renown insignias: Media\<series><n>, n = 1..DRAWN.
do
  local src = read("Modules/Achievements.lua")
  local drawn = tonumber(src:match("local DRAWN = (%d+)"))
  local series = src:match("local SERIES = (%b{})")
  check(drawn and series, "Modules/Achievements.lua says how many insignias it carries, and their series")
  check(src:find('%(MEDIA %.%. series %.%. math%.min%(DRAWN'), "the insignia's path is Media\\ .. series .. n")
  for prefix in series:gmatch('"([%w%-]+)"') do
    for n = 1, drawn do resolve(PREFIX .. "Media\\" .. prefix .. n, "the insignia " .. prefix .. n) end
  end
end

-- 3. What ships and nothing names (not a failure: a texture can wait for its screen), and no name twice.
local orphans, textures = {}, 0
local q = io.popen('cd "' .. ADDON .. '" && find Media -type f \\( -name "*.blp" -o -name "*.tga" \\) | sort')
for rel in q:lines() do
  textures = textures + 1
  local base = rel:gsub("%.%w+$", "")
  check(not (exists(base .. ".blp") and exists(base .. ".tga")), base .. " ships once, not as both .blp and .tga")
  if not resolved[rel] then orphans[#orphans + 1] = rel end
end
q:close()
check(textures > 50, "Media holds the art (" .. textures .. " textures)")
local n = 0
for _ in pairs(resolved) do n = n + 1 end
if #orphans > 0 then print("media-refs: shipped but never named: " .. table.concat(orphans, ", ")) end
print(("media-refs: %d checks passed, %d references to %d files, %d textures in Media"):format(checks, refs, n, textures))
