-- GuildOS Lite's own locale files (issue #480, phase 8): Lite/Locales/<locale>.lua hold, of each Locales/<locale>.lua,
-- only the strings the files GuildOS Lite loads name. The full addon's ten files are 3.7 MB, most of it the screens
-- Lite does not ship. Generated, never edited: this harness regenerates them in memory and fails when a file on disk
-- differs (a string added to a shared module, or a translation changed), as tools/chehulnet-lock.sh fails on a
-- copy that drifted. It also checks that GuildOSLite.toc loads Lite/Locales/ and none of Locales/<locale>.lua.
--
-- A string is kept when any file of the Lite TOC (its own locale files aside) holds it as a string literal: L["..."]
-- and the tables of keys a module reads through L both count. A key
-- built at run time from pieces is not seen, and shows in English.
--
--   luajit -e 'ADDON="."' tools/lite-locales.lua                       check
--   LITE_LOCALES_WRITE=1 luajit -e 'ADDON="."' tools/lite-locales.lua  regenerate Lite/Locales/
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
local WRITE = os.getenv("LITE_LOCALES_WRITE") == "1"
local LOCALES = { "enUS", "ptBR", "esES", "deDE", "frFR", "ruRU", "koKR", "zhCN", "zhTW", "itIT" }

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

local function read(rel)
  local f = io.open(ADDON .. "/" .. rel, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

-- The Lite TOC's files.
local toc = read("GuildOSLite.toc")
check(toc ~= nil, "GuildOSLite.toc is there")
local files, listed = {}, {}
for line in toc:gmatch("[^\r\n]+") do
  if not line:match("^%s*#") and line:match("%S") then
    local f = line:gsub("%s+$", ""):gsub("\\", "/")
    files[#files + 1] = f
    listed[f] = true
  end
end
for _, loc in ipairs(LOCALES) do
  check(listed["Lite/Locales/" .. loc .. ".lua"], "GuildOSLite.toc loads Lite/Locales/" .. loc .. ".lua")
  check(not listed["Locales/" .. loc .. ".lua"], "GuildOSLite.toc loads none of the full addon's Locales/" .. loc .. ".lua")
end
check(listed["Locales/Locale.lua"], "GuildOSLite.toc still loads Locales/Locale.lua (GuildOS.L)")

-- Every string literal of the Lite files (comments are scanned too: a key named there costs a line, nothing more).
local used = {}
local function literals(src)
  local i, n = 1, #src
  while i <= n do
    local c = src:sub(i, i)
    if c == '"' or c == "'" then
      local j = i + 1
      while j <= n do
        local d = src:sub(j, j)
        if d == "\\" then j = j + 2
        elseif d == c or d == "\n" then break
        else j = j + 1 end
      end
      local lit = src:sub(i, j)
      local fn = loadstring("return " .. lit)
      local ok, v = false, nil
      if fn then ok, v = pcall(fn) end
      if ok and type(v) == "string" then used[v] = true end
      i = j + 1
    elseif c == "[" and src:match("^%[=*%[", i) then
      local eq = src:match("^%[(=*)%[", i)
      local _, e = src:find("]" .. eq .. "]", i, true)
      e = e or n
      used[src:sub(i + #eq + 2, e - #eq - 2)] = true
      i = e + 1
    else
      i = i + 1
    end
  end
end
local scanned = 0
for _, f in ipairs(files) do
  if f:match("%.lua$") and not f:find("^Lite/Locales/") and not f:find("^Locales/") and not f:find("^Libs/") then
    local src = read(f)
    check(src ~= nil, f .. " is on disk")
    literals(src)
    scanned = scanned + 1
  end
end
check(scanned > 80, "the Lite files are scanned (" .. scanned .. ")")

-- One locale file run the way the client runs it: GetLocale answering its language. Its translations, and the lines
-- before its first string that decide whether it runs at all (the locale test, esES's for esMX too).
-- `master`: enUS's whole list (GuildOS.LOCALE_MASTER); without it, enUS gives what the client keeps (the entries whose
-- English is not the key).
local function load(loc, master)
  local rel = "Locales/" .. loc .. ".lua"
  local src = read(rel)
  check(src ~= nil, rel .. " is on disk")
  local L = {}
  local env = setmetatable({ GuildOS = { L = L, LOCALE_MASTER = master or nil }, GetLocale = function() return loc end },
    { __index = _G })
  local fn = assert(loadstring(src, rel))
  setfenv(fn, env)
  check(pcall(fn), rel .. " runs")
  local head = {}
  for line in src:gmatch("[^\n]*") do
    line = line:gsub("\r$", "")
    if line == "local L = GuildOS.L" then break end
    if line ~= "" and not line:match("^%-%-") and not line:match("^if GuildOS%.__yield") then head[#head + 1] = line end
  end
  return L, head
end

local function quote(s)
  return '"' .. s:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t") .. '"'
end

local master = load("enUS", true)
local total, kept = 0, 0
for k in pairs(master) do
  total = total + 1
  if used[k] then kept = kept + 1 end
end
check(kept > 300, "the Lite files use the master list's strings (" .. kept .. " of " .. total .. ")")

local sizes, fullSizes = 0, 0
for _, loc in ipairs(LOCALES) do
  local L, head = load(loc)
  local keys = {}
  for k, v in pairs(L) do
    if used[k] and type(v) == "string" then keys[#keys + 1] = k end
  end
  table.sort(keys)
  local out = {
    "-- Generated by tools/lite-locales.lua from Locales/" .. loc .. ".lua: only the strings GuildOS Lite's files use.",
    "-- Do not edit: change Locales/" .. loc .. ".lua, then LITE_LOCALES_WRITE=1 luajit -e 'ADDON=\".\"' tools/lite-locales.lua",
    "if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)",
  }
  for _, line in ipairs(head) do out[#out + 1] = line end
  if #keys > 0 then out[#out + 1] = "local L = GuildOS.L" end   -- enUS keeps none: every key Lite uses is its English
  for _, k in ipairs(keys) do out[#out + 1] = "L[" .. quote(k) .. "] = " .. quote(L[k]) end
  local text = table.concat(out, "\n") .. "\n"
  local rel = "Lite/Locales/" .. loc .. ".lua"
  if WRITE then
    local f = assert(io.open(ADDON .. "/" .. rel, "wb"))
    f:write(text)
    f:close()
  end
  check(read(rel) == text, rel .. " is what Locales/" .. loc .. ".lua gives for Lite's strings: regenerate it "
    .. "(LITE_LOCALES_WRITE=1 luajit -e 'ADDON=\".\"' tools/lite-locales.lua)")
  -- It loads as the client loads it, and answers what the full file answers for every string kept.
  local L2 = {}
  local fn = assert(loadstring(text, rel))
  setfenv(fn, setmetatable({ GuildOS = { L = L2 }, GetLocale = function() return loc end }, { __index = _G }))
  check(pcall(fn), rel .. " runs")
  for _, k in ipairs(keys) do
    if L2[k] ~= L[k] then check(false, rel .. ": " .. k .. " reads as the full file's") end
  end
  sizes = sizes + #text
  fullSizes = fullSizes + #read("Locales/" .. loc .. ".lua")
end
print(string.format("lite-locales: %d checks passed; %d of %d strings, %.0f KB in Lite/Locales against %.0f KB in Locales",
  checks, kept, total, sizes / 1024, fullSizes / 1024))
