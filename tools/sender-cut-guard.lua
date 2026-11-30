-- No module cuts an addon message's sender at its first hyphen (2.9.6, #482).
--
-- WoW: Forever's names carry a surname: the roster says "Ana Costa", an addon message's sender "Ana-Costa". A cut at
-- the first hyphen (`sender:match("^([^-]+)")`, `strsplit("-", sender)`, or KeyOfRosterName on the raw sender) keeps
-- "Ana" and reads the surname as a realm: the member is filed under a key no roster line has, or under a namesake's,
-- and an officer's message is checked against the wrong member. Core/Utils.lua's GuildOS:SenderName, ShortName,
-- SenderKey and SenderRealm read a sender right on every client; this guard keeps the cut from coming back.
--
-- Scans every Lua file the TOC loads (outside Libs), comments blanked, and exits 1 naming each file:line where a
-- variable whose name holds "sender" is cut, directly or through a helper of the same file that cuts its first
-- parameter (KeyOfRosterName, Ambiguate's "short") and is called with one. Exempt: Core/Utils.lua (where the helpers live) and Modules/ChehulNet.lua
-- (shared verbatim with other addons; it cannot call into GuildOS). A chat line's `author` is not an addon sender and
-- is not checked here.
--
--   luajit -e 'ADDON="."' tools/sender-cut-guard.lua
ADDON = ADDON or ROOT or "."
local EXEMPT = { ["Core/Utils.lua"] = true, ["Modules/ChehulNet.lua"] = true }

-- Helpers that only show a name, by file: a call's sender written in a line, never a key or a check. CallToArms's
-- short(e.sender) prints "by Ana" on WoW: Forever: a display matter, left as it is (#482).
local DISPLAY_ONLY = { ["Modules/CallToArms.lua"] = { short = true } }

local SENDER = "[%w_]*[Ss]ender[%w_]*"
local PATTERNS = {
  -- sender:match("^([^-]+)"), sender:match("^([^%-]+)"), (sender or ""):match(...), sender and sender:match(...)
  { SENDER .. "%s*:%s*match%s*%(%s*[\"']%^%(%[%^%%?%-%]%+%)[\"']", "sender cut at its first hyphen" },
  { "%(%s*" .. SENDER .. "%s+or%s+[\"'][\"']%s*%)%s*:%s*match%s*%(%s*[\"']%^%(%[%^%%?%-%]%+%)[\"']", "sender cut at its first hyphen" },
  -- sender:match("-(.+)$"): its "realm", which on Forever is the surname
  { SENDER .. "%s*:%s*match%s*%(%s*[\"']%-%(%.%+%)%$[\"']", "sender's realm read off the hyphen (GuildOS:SenderRealm)" },
  -- strsplit("-", sender)
  { "strsplit%s*%(%s*[\"']%-[\"']%s*,%s*" .. SENDER .. "%f[^%w_]", "sender split at the hyphen" },
  -- Ambiguate(sender, "short"): "Ana" for Forever's "Ana-Costa" (GuildOS:ShortName)
  { "Ambiguate%s*%(%s*%(?%s*" .. SENDER .. "%f[^%w_][^,]*,%s*[\"']short[\"']", "Ambiguate's \"short\" of a sender (GuildOS:ShortName)" },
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

-- A cut inside a helper: a function whose first parameter it cuts (KeyOfRosterName of it, Ambiguate's "short" of
-- it), called somewhere in the same file with a sender. Each is { pattern of the body, given the parameter, why }.
local function esc(s) return (s:gsub("%W", "%%%0")) end
local HELPER_CUTS = {
  { function(p) return "KeyOfRosterName%s*%(%s*" .. esc(p) .. "%s*%)" end, "KeyOfRosterName of a raw sender (GuildOS:SenderKey)" },
  { function(p) return "Ambiguate%s*%(%s*%(?%s*" .. esc(p) .. "[^,]*,%s*[\"']short[\"']" end,
    "Ambiguate's \"short\" of a raw sender: \"Ana\" on WoW: Forever (GuildOS:ShortName)" },
}

local function scan(rel, src)
  local hits, lineNo, lines = {}, 0, {}
  for line in (uncomment(src) .. "\n"):gmatch("([^\n]*)\n") do
    lineNo = lineNo + 1
    lines[lineNo] = line
    for _, p in ipairs(PATTERNS) do
      if line:find(p[1]) then hits[#hits + 1] = string.format("%s:%d: %s", rel, lineNo, p[2]) end
    end
  end
  -- Helpers: a function's lines run to the first "end" at the indentation its "function" line has. A helper cuts
  -- when its body cuts one of its parameters, itself or through another helper of the file that cuts (GuildBank's
  -- IsMe -> sameName -> keyName); it is flagged where it is called with a sender, in any place.
  local funcs = {}
  for i, line in ipairs(lines) do
    local indent, name, params = line:match("^(%s*)[%w_%s]-function%s+([%w_.:]+)%s*%(([%w_,%s]*)%)")
    if not name then indent, name, params = line:match("^(%s*)[%w_%s.]-([%w_]+)%s*=%s*function%s*%(([%w_,%s]*)%)") end
    if name then
      local rest = line:match("function[^(]*%b()(.*)$") or ""
      local body = { rest }
      for j = rest:find("%f[%w_]end%s*$") and #lines + 1 or i + 1, #lines do
        if lines[j]:match("^" .. indent .. "end%f[^%w_]") then break end
        body[#body + 1] = lines[j]
      end
      body = table.concat(body, "\n")
      local ps = {}
      for p in params:gmatch("[%w_]+") do if p ~= "self" then ps[#ps + 1] = p end end
      -- A helper that cuts only on Anniversary and retail (it asks RealmBound or isRetail first) is right there.
      if #ps > 0 and not body:find("RealmBound%s*%(") and not body:find("isRetail") then
        funcs[#funcs + 1] = { line = i, name = name, short = name:match("([%w_]+)$"), params = ps, body = body }
      end
    end
  end
  local cutting = {}   -- short name -> { why, name, line }
  repeat
    local grew = false
    for _, f in ipairs(funcs) do
      if not cutting[f.short] then
        for _, p in ipairs(f.params) do
          for _, h in ipairs(HELPER_CUTS) do
            if not cutting[f.short] and f.body:find(h[1](p)) then cutting[f.short], grew = { h[2], f.name, f.line }, true end
          end
          for other, why in pairs(cutting) do
            if not cutting[f.short] and other ~= f.short
              and f.body:find("%f[%w_]" .. esc(other) .. "%s*%([^)]-%f[%w_]" .. esc(p) .. "%f[^%w_]") then
              cutting[f.short], grew = { why[1], f.name .. " -> " .. why[2], f.line }, true
            end
          end
        end
      end
    end
  until not grew
  for short, why in pairs(cutting) do
    if DISPLAY_ONLY[rel] and DISPLAY_ONLY[rel][short] then why = nil end
    for k, l in ipairs(why and lines or {}) do
      if k ~= why[3] and l:find("%f[%w_]" .. esc(short) .. "%s*%([^)]-%f[%w_]" .. SENDER .. "%s*[,)]") then
        hits[#hits + 1] = string.format("%s:%d: %s, through %s (line %d)", rel, k, why[1], why[2], why[3])
      end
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
  { 'local function keyName(name)\n    return GuildOS:KeyOfRosterName(name)\nend\nlocal k = keyName(sender)', 1 },
  { 'local function keyName(name)\n    return GuildOS:KeyOfRosterName(name)\nend\nlocal k = keyName(rosterName)', 0 },
  { 'local function ShortName(name)\n    return (Ambiguate and Ambiguate(name or "", "short")) or name\nend\nlocal s = ShortName(sender)', 1 },
  { 'local function ShortName(name)\n    return GuildOS:ShortName(name or "") or name\nend\nlocal s = ShortName(sender)', 0 },
  { 'local function keyName(n)\n  return GuildOS:KeyOfRosterName(n)\nend\nlocal function sameName(a, b)\n  return keyName(a) == keyName(b)\nend\nfunction M:IsMe(name) return sameName(name, me) end\nif M:IsMe(sender) then end', 1 },
  { 'local function keyName(n)\n  return GuildOS:SenderKey(n)\nend\nlocal function sameName(a, b)\n  return keyName(a) == keyName(b)\nend\nif sameName(x.who, sender) then end', 0 },
  { 'local short = Ambiguate(sender, "short")', 1 },
  { 'local function Whole(name)\n    if GuildOS:RealmBound() then return GuildOS:KeyOfRosterName(name) end\n    return name\nend\nlocal w = Whole(sender)', 0 },
  { 'local who = (Ambiguate and Ambiguate(e.sender or "", "short")) or e.sender', 0 },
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
