-- No module cuts an addon message's sender at its first hyphen (2.9.6, #482).
--
-- WoW: Forever's names carry a surname: the roster says "Ana Costa", an addon message's sender "Ana-Costa". A cut at
-- the first hyphen (`sender:match("^([^-]+)")`, `strsplit("-", sender)`, or KeyOfRosterName on the raw sender) keeps
-- "Ana" and reads the surname as a realm: the member is filed under a key no roster line has, or under a namesake's,
-- and an officer's message is checked against the wrong member. Core/Utils.lua's GuildOS:SenderName, ShortName,
-- SenderKey and SenderRealm read a sender right on every client; this guard keeps the cut from coming back.
--
-- Scans every Lua file the TOC loads (outside Libs), comments blanked, and exits 1 naming each file:line where a
-- variable whose name holds "sender" is cut. Exempt: Core/Utils.lua (where the helpers live) and Modules/ChehulNet.lua
-- (shared verbatim with other addons; it cannot call into GuildOS). A chat line's `author` is not an addon sender and
-- is not checked here.
--
--   luajit -e 'ADDON="."' tools/sender-cut-guard.lua
ADDON = ADDON or ROOT or "."
local EXEMPT = { ["Core/Utils.lua"] = true, ["Modules/ChehulNet.lua"] = true }

local SENDER = "[%w_]*[Ss]ender[%w_]*"
local PATTERNS = {
  -- sender:match("^([^-]+)"), sender:match("^([^%-]+)"), (sender or ""):match(...), sender and sender:match(...)
  { SENDER .. "%s*:%s*match%s*%(%s*[\"']%^%(%[%^%%?%-%]%+%)[\"']", "sender cut at its first hyphen" },
  { "%(%s*" .. SENDER .. "%s+or%s+[\"'][\"']%s*%)%s*:%s*match%s*%(%s*[\"']%^%(%[%^%%?%-%]%+%)[\"']", "sender cut at its first hyphen" },
  -- sender:match("-(.+)$"): its "realm", which on Forever is the surname
  { SENDER .. "%s*:%s*match%s*%(%s*[\"']%-%(%.%+%)%$[\"']", "sender's realm read off the hyphen (GuildOS:SenderRealm)" },
  -- strsplit("-", sender)
  { "strsplit%s*%(%s*[\"']%-[\"']%s*,%s*" .. SENDER .. "%f[^%w_]", "sender split at the hyphen" },
  -- KeyOfRosterName(sender): a roster line's name, not a sender (GuildOS:SenderKey)
  { "KeyOfRosterName%s*%(%s*" .. SENDER .. "%s*%)", "KeyOfRosterName of a raw sender (GuildOS:SenderKey)" },
}

-- Blank comments, keeping every newline (string literals stay: the patterns read them).
local function uncomment(src)
  local out, i, n = {}, 1, #src
  local function keepLines(s) return (s:gsub("[^\n]", " ")) end
  while i <= n do
    local c = src:sub(i, i)
    if c == "-" and src:sub(i, i + 1) == "--" then
      local eq = src:match("^%[(=*)%[", i + 2)
      local stop
      if eq then
        local _, e = src:find("]" .. eq .. "]", i + 2, true)
        stop = e or n
      else
        stop = (src:find("\n", i, true) or (n + 1)) - 1
      end
      out[#out + 1] = keepLines(src:sub(i, stop))
      i = stop + 1
    elseif c == '"' or c == "'" then
      local j = i + 1
      while j <= n do
        local d = src:sub(j, j)
        if d == "\\" then j = j + 2
        elseif d == c or d == "\n" then break
        else j = j + 1 end
      end
      out[#out + 1] = src:sub(i, j)
      i = j + 1
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  return table.concat(out)
end

local function scan(rel, src)
  local hits, lineNo = {}, 0
  for line in (uncomment(src) .. "\n"):gmatch("([^\n]*)\n") do
    lineNo = lineNo + 1
    for _, p in ipairs(PATTERNS) do
      if line:find(p[1]) then hits[#hits + 1] = string.format("%s:%d: %s", rel, lineNo, p[2]) end
    end
  end
  return hits
end

-- The guard catches what it is for, and leaves what is fine.
local SELF = {
  { 'local short = sender:match("^([^-]+)") or sender', 1 },
  { 'local n = sender and sender:match("^([^%-]+)") or ""', 1 },
  { 'name = (sender or ""):match("^([^-]+)") or sender', 1 },
  { 'local key = GuildOS:GetPlayerKey(short, sender:match("-(.+)$"))', 1 },
  { 'if strsplit("-", senderName) == me then end', 1 },
  { 'local k = GuildOS:KeyOfRosterName(sender)', 1 },
  { 'local short = GuildOS:ShortName(sender)', 0 },
  { 'local key = GuildOS:SenderKey(sender)', 0 },
  { 'local s = author:match("^([^-]+)") or author', 0 },
  { '-- sender:match("^([^-]+)") in a comment', 0 },
}
for _, t in ipairs(SELF) do
  local n = #scan("self", t[1])
  if n ~= t[2] then
    io.stderr:write(string.format("FAIL: the guard reads %q as %d hit(s), not %d\n", t[1], n, t[2]))
    os.exit(1)
  end
end

local files = {}
for line in io.lines(ADDON .. "/GuildOS.toc") do
  line = line:gsub("\r", "")
  if line ~= "" and not line:match("^#") then
    local rel = line:gsub("\\", "/")
    if rel:match("%.lua$") and not rel:match("^Libs/") and not EXEMPT[rel] then files[#files + 1] = rel end
  end
end

local all = {}
for _, rel in ipairs(files) do
  local f = io.open(ADDON .. "/" .. rel, "r")
  if f then
    for _, h in ipairs(scan(rel, f:read("*a"))) do all[#all + 1] = h end
    f:close()
  end
end
if #all > 0 then
  io.stderr:write("A sender is cut at its first hyphen; use GuildOS:SenderKey, ShortName or SenderRealm (#482):\n")
  for _, h in ipairs(all) do io.stderr:write("  " .. h .. "\n") end
  os.exit(1)
end
print(string.format("sender-cut-guard: %d files clean", #files))
