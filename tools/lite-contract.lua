-- GuildOS Lite's export is the full addon's (issue #480): the companion's payload (Companion:BuildPayload) built by
-- the full addon and by Lite on one fixture has the same keys, at every depth, so the site reads a Lite officer's
-- upload as any other. Each runs under tools/alloc-budget.lua's stubbed WoW: Forever client (a guild of 180, the
-- player an officer), on a guild database saved before this session, with a raid night, an officer's stamped
-- penalty, a loot award, a loot priority and a soft reserve.
--
-- And Lite's own rule (the site's hazards, issue #480): a fresh Lite (a database made this session, nothing set)
-- never sends `rosterComplete`, unstamped `attendanceRules`, or an empty lootBook `prios`, `reserves`, `points`
-- (no standings) or `tmb` (no pools): it leaves them out. The full addon's fresh export, built the same way, is printed beside it for comparison.
--
--   luajit -e 'ADDON="."' tools/lite-contract.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local MODE = os.getenv("LITE_CONTRACT_MODE")   -- full | lite | fullfresh | litefresh: one run, its keys on stdout

if MODE then
  local lite = MODE == "lite" or MODE == "litefresh"
  local fresh = MODE == "fullfresh" or MODE == "litefresh"
  if lite then ALLOC_TOC, ALLOC_ADDON = "GuildOSLite.toc", "GuildOSLite" end
  ALLOC_BEFORE_LOGIN = function()
    if fresh then return end
    -- A guild database saved by an earlier session.
    local saved = { _dbVersion = 2, ["Big Guild-Forever"] = { version = 1 } }
    if lite then GuildOSLiteDB = saved else GuildOSDB = saved end
  end
  ALLOC_HARNESS = function(h)
    local G = GuildOS
    G.Companion:SetEnabled(true)
    local now = GetServerTime()
    -- A raid night in both: the fresh one has no officer's stamp on its penalties (the defaults).
    local start = now - 7200
    G.db.raidTracker.sessions[start] = { startTime = start, endTime = start + 3600, name = "Molten Core", groupTag = "",
      instanceID = 409, size = 40, snapshots = {},
      encounters = { { id = 663, name = "Lucifron", startTime = start + 600, endTime = start + 700, success = true } } }
    if not fresh then
      G.CoreManager:SetPenalty("LATE", 20, "")
      table.insert(G.db.lootHistory, 1, { itemLink = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r",
        itemId = 19019, itemName = "Thunderfury", quality = 5, player = "Member2", playerKey = "Member2-Forever",
        timestamp = start + 650, raid = "Molten Core" })
      G.db.lootPrios[19019] = { { name = "Member2", class = "MAGE", order = 1 } }
      G.db.points = G.db.points or {}
      G.db.points.standings = { ["Member2-Forever"] = { name = "Member2", class = "MAGE", current = 50, earned = 60, spent = 10 } }
      G.db.cores = G.db.cores or {}
      G.db.cores.Main = G.db.cores.Main or {}
      G.db.cores.Main.lootMaster = { tmbList = { { player = "Member2", item = "Thunderfury", priority = 1 } } }
      G.db.softRes = { meta = { source = "softres", listId = "abc", importedAt = now - 100 },
        items = { [19019] = { { name = "Member3", class = "WARRIOR", plusOnes = 0 } } } }
    end
    for _ = 1, 5 do h.simSecond(h.SC.idle) end
    local payload, err = G.Companion:BuildPayload()
    if not payload then io.stderr:write("no payload: " .. tostring(err) .. "\n"); os.exit(1) end
    -- Every key path: a map's keys by name, a list's elements as [].
    local paths = {}
    local function walk(t, at, depth)
      if depth > 6 then return end
      local isList = #t > 0
      for k, v in pairs(t) do
        local p = isList and type(k) == "number" and (at .. "[]") or (at .. "." .. tostring(k))
        paths[p] = true
        if type(v) == "table" then walk(v, p, depth + 1) end
      end
    end
    walk(payload, "", 0)
    for p in pairs(paths) do io.write(p, "\n") end
    io.write("ERRORS ", #h.errors(), "\n")
    os.exit(0)
  end
  dofile(ADDON .. "/tools/alloc-budget.lua")
  return
end

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

local interp, i = arg and arg[-1], -1
while arg and arg[i - 1] do i = i - 1; interp = arg[i] end
check(interp ~= nil, "the interpreter that runs this")

local function keys(mode)
  local p = io.popen("LITE_CONTRACT_MODE=" .. mode .. " " .. interp .. " -e 'ADDON=\"" .. ADDON .. "\"' "
    .. ADDON .. "/tools/lite-contract.lua 2>&1; echo EXIT $?")
  local out = p:read("*a")
  p:close()
  check(out:find("\nEXIT 0") ~= nil or out:find("^EXIT 0"), mode .. " builds its payload: " .. out:sub(1, 400))
  local set, errs = {}, nil
  for line in out:gmatch("[^\n]+") do
    local n = line:match("^ERRORS (%d+)$")
    if n then errs = tonumber(n)
    elseif line:sub(1, 1) == "." then set[line] = true end
  end
  check(errs == 0, mode .. ": no handler errors (" .. tostring(errs) .. ")")
  return set
end

local function diff(a, b)
  local out = {}
  for k in pairs(a) do if not b[k] then out[#out + 1] = k end end
  table.sort(out)
  return out
end

local full, lite = keys("full"), keys("lite")
local n = 0
for _ in pairs(full) do n = n + 1 end
check(n > 40, "the fixture's payload is a rich one (" .. n .. " key paths)")
for _, p in ipairs({ ".rosterComplete", ".attendanceRules", ".attendanceRulesAt", ".lootBook.prios.items[].order[]",
  ".lootBook.reserves.items[].name", ".lootBook.points.pools[].standings[].key",
  ".lootBook.tmb.pools[].entries[].item", ".sessions[].encounters[].name", ".loot[].itemId", ".members[]" }) do
  check(full[p], "the fixture has " .. p)
end
local onlyFull, onlyLite = diff(full, lite), diff(lite, full)
check(#onlyFull == 0, "Lite's payload has every key of the full addon's; missing: " .. table.concat(onlyFull, ", "))
check(#onlyLite == 0, "Lite's payload has no key the full addon's lacks: " .. table.concat(onlyLite, ", "))

-- A fresh Lite leaves out what the site would take as a whole, empty record.
local fullFresh, liteFresh = keys("fullfresh"), keys("litefresh")
check(fullFresh[".attendanceRules"] and fullFresh[".rosterComplete"] and fullFresh[".lootBook.points"],
  "the full addon's fresh export has them (the site's hazards)")
for _, p in ipairs({ ".rosterComplete", ".attendanceRules", ".lootBook.prios", ".lootBook.reserves",
  ".lootBook.points", ".lootBook.tmb" }) do
  check(not liteFresh[p], "a fresh Lite never sends " .. p)
end
local leftOut = diff(fullFresh, liteFresh)
print(string.format("lite-contract: %d key paths, the same in full and Lite; a fresh Lite leaves out %s", n,
  #leftOut > 0 and table.concat(leftOut, ", ") or "nothing"))
print(string.format("lite-contract: %d checks passed", checks))
