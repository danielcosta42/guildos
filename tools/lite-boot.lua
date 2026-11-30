-- GuildOS Lite boots (issue #480): the Lite TOC, every file it lists, run under tools/alloc-budget.lua's stubbed
-- WoW: Forever client (a guild of 180, 35 online, the player an officer), then the login and three idle minutes.
-- This holds:
--   * every file loads and every handler of the login and the idle minutes runs without an error (the absent modules
--     of the full addon are absent, not broken);
--   * Lite loads none of the full addon's UI: no GuildOS.Style, Kit, Salao or window, and no frame is dressed with a
--     texture or font under Media\ but the one logo (LITE_ART), nor with a custom backdrop;
--   * the guild's database resolves into GuildOSLiteDB, which GuildOSDB points at;
--   * with both enabled (LITE_BOOT_BOTH=1, run from here), Lite yields: the full addon's GuildOS, inbox and login
--     are untouched, one line asks the player to disable one of the two, and at logout the full addon's database is
--     copied into GuildOSLiteDB, the in-game extras' keys left out;
--   * the heap after a full collection and the login's longest dispatch stay under budget (HEAP_BUDGET_KB,
--     FRAME_MS), and are printed beside the full addon's (the same run with LITE_BOOT_FULL=1).
--
--   luajit -e 'ADDON="."' tools/lite-boot.lua
--   LITE_BOOT_FULL=1 ...    the same login of the full addon, for the comparison (no Lite checks)
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local FULL = os.getenv("LITE_BOOT_FULL") == "1"
local BOTH = os.getenv("LITE_BOOT_BOTH") == "1"
local HEAP_BUDGET_KB = 14 * 1024     -- the plan's ceiling, after a full collection, the UI closed
local FRAME_MS = 200                 -- tools/boot-perf.lua's: no single dispatch of the login over it
local LITE_ART = { ["Interface\\AddOns\\GuildOSLite\\Media\\lite-logo"] = true }

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

local art = {}                        -- every path a frame was dressed with
local function spied(path)
  if type(path) == "string" then art[#art + 1] = path end
end
ALLOC_SPY = function(M)
  for _, name in ipairs({ "SetTexture", "SetNormalTexture", "SetPushedTexture", "SetHighlightTexture",
                          "SetDisabledTexture", "SetCheckedTexture", "SetStatusBarTexture", "SetMask" }) do
    M[name] = function(_, path) spied(path) end
  end
  M.SetFont = function(_, path) spied(path) end
  M.SetBackdrop = function(_, b)
    if type(b) == "table" then spied(b.bgFile); spied(b.edgeFile); art[#art + 1] = "backdrop" end
  end
end

if not FULL and not BOTH then ALLOC_TOC, ALLOC_ADDON = "GuildOSLite.toc", "GuildOSLite" end

-- Both enabled: the full addon loads (OptionalDeps), then Lite's files run with the full GuildOS in place.
local said, fullTable, fullInbox = {}, nil, nil
if BOTH then
  ALLOC_AFTER_LOAD = function(loadToc, tocFiles)
    fullTable, fullInbox = GuildOS, GuildOSInbox
    local print0 = GuildOS.Print
    GuildOS.Print = function(self, msg, ...) said[#said + 1] = tostring(msg); return print0(self, msg, ...) end
    GuildOSInbox = fullInbox   -- what the companion left the full addon
    loadToc(tocFiles("GuildOSLite.toc"), "GuildOSLite")
  end
end
ALLOC_MEASURE_LOGIN = true
ALLOC_TIME = {}
local baseKB
ALLOC_BEFORE_LOAD = function()
  collectgarbage("collect"); collectgarbage("collect")
  baseKB = collectgarbage("count")
end

local settledErrs = {}
ALLOC_SETTLED = function(errs) for i, e in ipairs(errs) do settledErrs[i] = e end end

ALLOC_HARNESS = function(h)
  local login = 0
  for _, row in pairs(ALLOC_TIME) do if row.max > login then login = row.max end end
  for _ = 1, 180 do h.simSecond(h.SC.idle) end
  local heap = h.fullKB() - baseKB
  local errs = {}
  for _, e in ipairs(settledErrs) do errs[#errs + 1] = "login: " .. e end
  for _, e in ipairs(h.errors()) do errs[#errs + 1] = e end
  -- What GuildOS:RunStartup and GuildOS:RecordError caught: a module that failed to start says so only there.
  local st = GuildOS.State
  for name, why in pairs(st and st.startup and st.startup.failed or {}) do errs[#errs + 1] = "startup " .. tostring(name) .. ": " .. tostring(why) end
  for _, e in ipairs(st and st.errors or {}) do
    errs[#errs + 1] = "recorded: " .. (type(e) == "table" and tostring(e.msg or e.message or e.text or e[1]) or tostring(e))
  end
  local slow = 0
  for _, row in pairs(ALLOC_TIME) do if row.max > slow then slow = row.max end end
  local idle = h.scenario(h.SC.idle, 1)
  if BOTH then
    check(#errs == 0, #errs .. " handler errors with both enabled: " .. tostring(errs[1]))
    check(GuildOS == fullTable and not GuildOS.IS_LITE and GuildOS.ADDON_NAME == "GuildOS", "the full addon keeps _G.GuildOS")
    check(GuildOS.__yield == true and GuildOSInbox == fullInbox, "Lite yields and the full addon's inbox is put back")
    check(GuildOS.db ~= nil and GuildOSDB[GuildOS.guildKey] == GuildOS.db, "the full addon's database is its own")
    local told = 0
    for _, m in ipairs(said) do if m:find("GuildOS Lite is resting", 1, true) then told = told + 1 end end
    check(told == 1, "one line says both are enabled (" .. told .. ")")
    GuildOS.db.guildBank = { tabs = { 1, 2 } }    -- an extra's key, to be left out
    h.FIRE("PLAYER_LOGOUT")
    local lite = GuildOSLiteDB
    check(type(lite) == "table" and lite.__migrated and lite.__migrated.guilds >= 1, "the database is copied at logout")
    local g = lite[GuildOS.guildKey]
    check(g and g ~= GuildOS.db and g.guildBank == nil and type(g.members) == "table" and next(g.members) ~= nil
      and type(g.raidTracker) == "table", "the guild's database copied, the extras' keys left out")
    lite.__liteRan = true
    lite.marker = 1
    h.FIRE("PLAYER_LOGOUT")
    check(lite.marker == 1, "once Lite has run alone, its database is never overwritten")
    print(string.format("both: Lite yields, %d checks passed", checks))
    os.exit(0)
  end
  local line = string.format("%s: heap %.0f KB after a full collection, longest login dispatch %.0f ms, longest of "
    .. "the first three minutes %.0f ms, idle garbage %.0f KB a minute, %d handler errors",
    FULL and "full" or "lite", heap, login * 1000, slow * 1000, idle, #errs)
  if FULL then print(line); os.exit(0) end

  for i = 1, math.min(#errs, 15) do io.stderr:write("  " .. errs[i] .. "\n") end
  check(#errs == 0, #errs .. " handler errors under the stub")
  check(GuildOS.IS_LITE == true and GuildOS.ADDON_NAME == "GuildOSLite", "Lite's identity")
  check(GuildOS.db ~= nil and rawget(_G, "GuildOSLiteDB") ~= nil and GuildOSDB == GuildOSLiteDB
    and GuildOSLiteDB[GuildOS.guildKey] == GuildOS.db, "the guild's database lives in GuildOSLiteDB")
  for _, k in ipairs({ "Style", "Kit", "Salao", "RosterFrame", "Tour" }) do
    check(rawget(GuildOS, k) == nil, "no skin or window in Lite: GuildOS." .. k .. " is absent")
  end
  for _, p in ipairs(art) do
    check(p ~= "backdrop", "no custom backdrop in Lite")
    check(not p:find("[\\/]Media[\\/]") or LITE_ART[p], "no GuildOS art in Lite: " .. p)
  end
  check(heap < HEAP_BUDGET_KB, string.format("heap %.0f KB, budget %d", heap, HEAP_BUDGET_KB))
  check(slow * 1000 < FRAME_MS, string.format("longest dispatch %.0f ms, budget %d", slow * 1000, FRAME_MS))
  print(line)

  -- The full addon's login on the same client, for the comparison.
  local interp, i = arg and arg[-1], -1
  while arg and arg[i - 1] do i = i - 1; interp = arg[i] end
  if interp then
    local p = io.popen("LITE_BOOT_FULL=1 " .. interp .. " -e 'ADDON=\"" .. ADDON .. "\"' " .. ADDON .. "/tools/lite-boot.lua 2>/dev/null")
    local out = p and p:read("*a") or ""
    if p then p:close() end
    if out ~= "" then io.write(out) end
  end
  if interp then
    local p = io.popen("LITE_BOOT_BOTH=1 " .. interp .. " -e 'ADDON=\"" .. ADDON .. "\"' " .. ADDON .. "/tools/lite-boot.lua 2>&1; echo EXIT $?")
    local out = p and p:read("*a") or ""
    if p then p:close() end
    io.write(out)
    check(out:find("EXIT 0", 1, true) ~= nil, "the run with both enabled passes")
  end
  print(string.format("lite-boot: %d checks passed", checks))
  os.exit(0)
end

dofile(ADDON .. "/tools/alloc-budget.lua")
