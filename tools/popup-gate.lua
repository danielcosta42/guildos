-- No GuildOS popup opens outside the one queue (#612): every window an event or the login opens goes through
-- GuildOS:ShowWhenClear, so it waits for combat to end and, inside a dungeon, raid or battleground, for the player
-- to leave. Read straight from the code (Core, Modules, UI), no client needed.
--
-- For each function that opens one of those windows (OPENERS), every call must be one of:
--   * inside the function handed to ShowWhenClear (the queue opens it);
--   * on a line (or under the `if` just above it) that asks whether the window is already shown (a redraw in
--     place: IsShown);
--   * one of ALLOWED: opened by the player's own click or command, with the reason.
-- And no StaticPopup_Show at all: GuildOS's dialogs go through GuildOS:ShowDialog, which answers a click.
--
--   luajit -e 'ADDON="."' tools/popup-gate.lua
--
-- Exits 1 when a popup opens outside the queue.
ADDON = ADDON or "."

local checks, fails = 0, {}
local function check(cond, what)
  checks = checks + 1
  if not cond then fails[#fails + 1] = what end
end

-- The functions that open a window an event or the login brings (the ones handed to ShowWhenClear).
local OPENERS = {
  "ShowProfessionReminder", "ShowModAlert", "ShowAltRemovedDialog", "ShowMainLeftDialog", "_ShowPopupNow",
  "ShowWelcomePopup", "ShowSendPopup", "ShowDeparturePopup", "ShowWelcomeBackNotice", "ShowRaidPrompt",
  "_JoinRequestToastNow", "RefreshToast", "ShowTyped", "groupsToastNow", "ShowFoundingLetter",
}
-- file:opener -> why that call may open the window by itself.
local ALLOWED = {
  ["UI/RosterFrame.lua:ShowSendPopup"] = "the Send Now button: the player's own click",
  ["UI/SettingsPanel.lua:ShowFoundingLetter"] = "the settings button that opens the letter: the player's own click",
}

local function read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local function files()
  local list = {}
  local p = io.popen('find "' .. ADDON .. '/Core" "' .. ADDON .. '/Modules" "' .. ADDON .. '/UI" -name "*.lua"')
  for line in p:lines() do list[#list + 1] = line end
  p:close()
  table.sort(list)
  return list
end

-- The code with comments and strings blanked (same length, newlines kept), so keywords are only code.
local function strip(src)
  local out, i, n = {}, 1, #src
  local function blank(s) return (s:gsub("[^\n]", " ")) end
  while i <= n do
    local c = src:sub(i, i)
    local two = src:sub(i, i + 1)
    if two == "--" then
      local eq = src:match("^%[(=*)%[", i + 2)
      local j
      if eq then
        local _, e = src:find("%]" .. eq .. "%]", i + 4 + #eq)
        j = e or n
      else
        j = (src:find("\n", i) or (n + 1)) - 1
      end
      out[#out + 1] = blank(src:sub(i, j)); i = j + 1
    elseif c == '"' or c == "'" then
      local j = i + 1
      while j <= n do
        local d = src:sub(j, j)
        if d == "\\" then j = j + 2
        elseif d == c or d == "\n" then break
        else j = j + 1 end
      end
      out[#out + 1] = c .. blank(src:sub(i + 1, j - 1)) .. c; i = j + 1
    elseif c == "[" and src:match("^%[=*%[", i) then
      local eq = src:match("^%[(=*)%[", i)
      local _, e = src:find("%]" .. eq .. "%]", i + 2 + #eq)
      e = e or n
      out[#out + 1] = blank(src:sub(i, e)); i = e + 1
    else
      out[#out + 1] = c; i = i + 1
    end
  end
  return table.concat(out)
end

local isOpener = {}
for _, name in ipairs(OPENERS) do isOpener[name] = true end

-- Walks the code's words, keeping the stack of open blocks; a `function` that opens right after `ShowWhenClear(`
-- is a queued block, and every call inside it is the queue's. (`while` and `for` open with their `do`.)
local function scan(path, rel)
  local code = strip(read(path) or "")
  local rawLines = {}
  for l in ((read(path) or "") .. "\n"):gmatch("([^\n]*)\n") do rawLines[#rawLines + 1] = l end
  local stack, pendingQueue, line = {}, false, 1
  local pos, n = 1, #code
  while pos <= n do
    local s, e, word = code:find("([%a_][%w_]*)", pos)
    if not s then break end
    for _ in code:sub(pos, s - 1):gmatch("\n") do line = line + 1 end
    local before = code:sub(math.max(1, s - 1), s - 1)
    local after = code:match("^%s*(%(?)", e + 1)
    local member = before == "." or before == ":"
    if not member then
      if word == "function" then
        -- Queued only when it is the function handed to ShowWhenClear (on its line or the next).
        stack[#stack + 1] = { queued = pendingQueue and line - pendingQueue <= 1 }
        pendingQueue = false
      elseif word == "if" or word == "do" then
        stack[#stack + 1] = { queued = false }
      elseif word == "repeat" then
        stack[#stack + 1] = { queued = false, rep = true }
      elseif word == "end" or word == "until" then
        stack[#stack] = nil
      end
    end
    if word == "ShowWhenClear" and after == "(" then pendingQueue = line end
    local raw = rawLines[line] or ""
    local defines = raw:find("function [%w_.:]*" .. word .. "%(") ~= nil
    if isOpener[word] and after == "(" and not defines then
      local queued = false
      for _, b in ipairs(stack) do if b.queued then queued = true break end end
      local key = rel .. ":" .. word
      -- A redraw: the line, or the `if` just above it, asks whether the window is shown.
      local guarded = raw:find("IsShown%(") ~= nil or (rawLines[line - 1] or ""):find("IsShown%(") ~= nil
      local ok = queued or guarded or ALLOWED[key] ~= nil
      check(ok, rel .. ":" .. line .. ": " .. word .. " opens a popup outside GuildOS:ShowWhenClear")
    end
    if word == "StaticPopup_Show" and after == "(" then
      check(false, rel .. ":" .. line .. ": StaticPopup_Show opens a popup outside the queue")
    end
    pos = e + 1
  end
  check(#stack == 0, rel .. ": blocks read as balanced (the scan understood the file)")
end

local seen = 0
for _, path in ipairs(files()) do
  local rel = path:gsub("^" .. ADDON:gsub("%p", "%%%0") .. "/", "")
  scan(path, rel)
  seen = seen + 1
end
check(seen > 50, "the scan found the addon's files")

-- Each opener is still a function somewhere (a rename would make this harness blind to it).
local all = {}
for _, path in ipairs(files()) do all[#all + 1] = read(path) or "" end
local blob = table.concat(all, "\n")
for _, name in ipairs(OPENERS) do
  check(blob:find("function [%w_.:]*" .. name .. "%(") ~= nil, name .. " is still defined")
end
-- And each allowance still points at a real call.
for key in pairs(ALLOWED) do
  local file, name = key:match("^(.-):(.+)$")
  local src = read(ADDON .. "/" .. file) or ""
  check(src:find(name .. "%(") ~= nil, key .. ": the allowed call is still there")
end

if #fails > 0 then
  for _, f in ipairs(fails) do io.stderr:write("FAIL: " .. f .. "\n") end
  os.exit(1)
end
print(("popup-gate: %d checks passed"):format(checks))
