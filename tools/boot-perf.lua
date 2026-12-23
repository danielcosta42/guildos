-- The login of a big guild's officer stays in small frames (issue #484), run against the whole addon under
-- tools/alloc-budget.lua's stubbed WoW: Forever client (a guild of 208, 48 online, the player an officer).
--
-- The maintainer measured, in a guild of 208 on WoW: Forever, one GuildOS frame of about 2.28 s at every /reload, the
-- worst of every addon, with nothing of /gos debug perf covering it. The SavedVariables here are the size that guild's
-- are: 208 member rows with their gear, 1500 keys of member history, the Roster Log at both its caps (1000 + 500),
-- 1000 profession lines with their recipes, the roster last seen, the first sightings, and an older copy of the same
-- guild (the "Guild-" key of #394) as big again. Then the login as the client plays it. This holds:
--   * no single dispatch of the login (ADDON_LOADED, PLAYER_LOGIN, PLAYER_ENTERING_WORLD, the first roster update,
--     every timer and frame script of the first BOOT_SECONDS) over FRAME_MS;
--   * /gos debug perf has a "boot <step>" row for each step of the load (ADDON_LOADED, PLAYER_LOGIN, the database,
--     each module's start), and still lists them under "Since load" after Perf:Reset;
--   * the older copy is left as it was saved: no default, conversion or stamp but its first sighting is written to it;
--   * the player is told of that copy once, COPY_NOTICE_DELAY after login, where to merge it, and never again for it;
--   * the main windows, opened, closed, opened again and refreshed, make no new frame after their first drawing
--     (GuildOS.framesMade);
--   * each tab's first opening makes at most its budget of frames, its sub-tabs built only when they first show, a
--     refresh before then raising nothing and a deep link building the one it names (issue #493);
--   * the member history stays at its ceiling while the other officers' records arrive (MemberHistory.CapOnInsert).
--
--   luajit -e 'ADDON="."' tools/boot-perf.lua
--   BOOT_REPORT=1 ...   the slowest dispatches, the boot rows and each tab's first opening (frames, KB)
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local FRAME_MS = 200      -- the issue's target: no GuildOS frame over 200 ms at load
local BOOT_SECONDS = 70   -- the login's deferred work: the settled history scan comes at 45 s
local REPORT = os.getenv("BOOT_REPORT") == "1"

ALLOC_GUILD_N, ALLOC_ONLINE = 208, 48
ALLOC_MEASURE_LOGIN = true
ALLOC_LABEL = true
ALLOC_TIME = {}

local BOOT                -- ALLOC_TIME of the login's first BOOT_SECONDS
local COPY_KEY = "Big Guild-"
local copySnapshot        -- the older copy's top-level keys as saved
local said = {}           -- every line GuildOS:Print said

local CLASSES = { "WARRIOR", "MAGE", "PRIEST", "ROGUE", "DRUID", "HUNTER", "WARLOCK", "PALADIN", "SHAMAN" }

-- One guild's saved data, at the sizes of the maintainer's.
local function guildData(now)
  local db = { version = 1, schema = { gear = 1, recipes = 2, history = 1 }, settings = {}, _opened = now - 3600 }
  local members, firstSeen, base = {}, {}, { at = now - 7200, m = {} }
  for i = 1, 208 do
    local name = i == 1 and "Me" or ("Member" .. i)
    local gc = {}
    for s = 1, 18 do
      local id = 16800 + (i * 7 + s * 13) % 3000
      gc[s] = string.format("%d:%d:::%d:4\tEpic %d\t|cffa335ee|Hitem:%d:%d::::::::60|h[Epic %d]|h|r", id, 1800 + s,
        66 + s, id, id, 1800 + s, id)
    end
    members[name] = { name = name, realm = "Forever", class = CLASSES[i % 9 + 1], level = 60, race = "Human",
      avgIlvl = 70, spec = "Arms", addonVersion = "2.9.5", lastSync = now - i, lastUpdate = now - i, gc = gc,
      professions = { { name = "Mining", rank = 300, max = 300 }, { name = "Blacksmithing", rank = 295, max = 300 } } }
    firstSeen[name] = now - 86400 * (i % 300)
    base.m[name .. "-Forever"] = { r = i % 8, rn = "Rank" .. (i % 8), lv = 50 + i % 11, n = "note " .. i,
      o = (i % 3 == 0) and ("alt of Member" .. (i - 1)) or "main", off = i % 20, c = CLASSES[i % 9 + 1],
      g = string.format("Player-1-%08d", i) }
  end
  db.members, db.firstSeen, db.memberHistoryBase = members, firstSeen, base
  -- The member history: the 208 present, and former members up to 1500 keys.
  local h = {}
  for i = 1, 1500 do
    local key = (i <= 208) and ((i == 1 and "Me" or ("Member" .. i)) .. "-Forever") or ("Former" .. i .. "-Forever")
    local joined = now - 86400 * (400 + i % 300)
    local stints = { { joinAt = joined, joinEst = true } }
    if i > 208 then stints[1].leftAt, stints[1].how = joined + 86400 * (i % 90 + 1), (i % 2 == 0) and "leave" or "kick" end
    local ranks = {}
    for r = 1, i % 4 do ranks[r] = { at = joined + r * 86400, from = "Rank" .. (r + 1), to = "Rank" .. r, by = "Member2" } end
    h[key] = { stints = stints, ranks = ranks, cls = CLASSES[i % 9 + 1] }
  end
  db.memberHistory, db.memberHistoryMigrated, db.memberHistoryOut = h, true, {}
  -- The Roster Log at both its caps.
  local ev = {}
  for i = 1, 1000 do
    ev[#ev + 1] = { action = (i % 3 == 0) and "promote" or "join", target = "Member" .. (i % 208 + 1),
      author = "Member2", detail = "Rank2", timestamp = now - i * 7000, id = "e" .. i }
  end
  for i = 1, 500 do
    ev[#ev + 1] = { action = "level", target = "Member" .. (i % 208 + 1), detail = "1 > 2", timestamp = now - i * 9000,
      id = "l" .. i, loc = true }
  end
  db.rosterLog = { events = ev, hidden = {} }
  -- 1000 profession lines (500 characters, two each) with their recipes.
  local lines = {}
  for line in pairs(GuildOS.ProfCatalog and GuildOS.ProfCatalog.professions or {}) do lines[#lines + 1] = line end
  table.sort(lines)
  local profs = {}
  if #lines > 0 then
    for i = 1, 500 do
      local p = {}
      for k = 0, 1 do
        local line = lines[(i + k * 5) % #lines + 1]
        local recipes = {}
        for r = 1, 120 do recipes[r] = 2000 + line * 10 + r * 3 end
        p[line] = { rank = 300, max = 300, h = 12345 + i, n = #recipes, recipes = recipes, extra = {} }
      end
      profs[(i <= 208) and ((i == 1 and "Me" or ("Member" .. i)) .. "-Forever") or ("Alt" .. i .. "-Forever")] =
        { src = "addon", ts = now - i, profs = p }
    end
  end
  db.professions = profs
  return db
end

function ALLOC_BEFORE_LOGIN()
  local now = GetServerTime()
  GuildOSDB = { _dbVersion = 2 }
  GuildOSDB["Big Guild-Forever"] = guildData(now)
  -- The older copy of #394: the same guild under the empty realm, last opened a month ago.
  local copy = guildData(now - 30 * 86400)
  copy._opened = nil   -- an older version never stamped it
  GuildOSDB[COPY_KEY] = copy
  copySnapshot = {}
  for k in pairs(copy) do copySnapshot[k] = true end
  local rawPrint = GuildOS.Print
  GuildOS.Print = function(self, msg) said[#said + 1] = tostring(msg); return rawPrint(self, msg) end
  -- The login's dispatches, apart from the play after it.
  C_Timer.After(BOOT_SECONDS, function() BOOT, ALLOC_TIME = ALLOC_TIME, {} end)
end

function ALLOC_HARNESS(H)
  local check = H.check
  check(GuildOS.db ~= nil and GuildOS.guildKey == "Big Guild-Forever", "the guild's db resolves: " .. tostring(GuildOS.guildKey))
  check(BOOT ~= nil, "the login's dispatches were kept")

  -- ── The largest synchronous chunk of the login ──
  local rows = {}
  for k, r in pairs(BOOT) do rows[#rows + 1] = { key = k, n = r.n, total = r.total * 1000, max = r.max * 1000 } end
  table.sort(rows, function(a, b) return a.max > b.max end)
  local worst = rows[1]
  if REPORT then
    print("slowest dispatches of the login (ms):")
    for i = 1, math.min(25, #rows) do
      local r = rows[i]
      print(string.format("  %-58s n=%-4d total=%7.1f max=%7.1f", r.key, r.n, r.total, r.max))
    end
  end
  check(worst ~= nil, "the login dispatched something")
  check(worst.max < FRAME_MS, string.format("no dispatch of the login over %d ms: %s took %.1f ms", FRAME_MS, worst.key, worst.max))

  -- ── The boot rows of /gos debug perf ──
  local Perf = GuildOS.Perf
  local boot = GuildOS.State.perf.boot or {}
  local function has(label) return boot[label] ~= nil end
  if REPORT then
    local b = {}
    for label, row in pairs(boot) do b[#b + 1] = { label = label, row = row } end
    table.sort(b, function(x, y) return x.row.ms > y.row.ms end)
    print("boot rows (ms):")
    for i = 1, math.min(30, #b) do print(string.format("  %-40s n=%-3d %7.1f max %6.1f", b[i].label, b[i].row.n, b[i].row.ms, b[i].row.max)) end
  end
  for _, label in ipairs({ "boot ADDON_LOADED", "boot PLAYER_LOGIN", "boot ResolveGuildDB", "boot Backup",
    "boot InitModules", "boot DataCollector", "boot RosterLog", "boot MemberHistory", "boot CommSystem" }) do
    check(has(label), "a perf row for " .. label)
  end
  local function perfText()
    local text = {}
    Perf:EachLine(function(s) text[#text + 1] = s end)
    return table.concat(text, "\n")
  end
  Perf:Reset()
  local out = perfText()
  check(out:find("boot PLAYER_LOGIN", 1, true) ~= nil and out:find("Since load", 1, true) ~= nil,
    "the boot rows are still listed, under Since load, after a reset:\n" .. out)

  -- ── The older copy, untouched ──
  local copy = GuildOSDB[COPY_KEY]
  check(type(copy) == "table", "the older copy is still there")
  for k in pairs(copy) do
    check(copySnapshot[k] or k == "_opened" or k == "_openedEst", "nothing added to the older copy at load: " .. tostring(k))
  end
  for k in pairs(copySnapshot) do check(copy[k] ~= nil, "nothing taken from the older copy at load: " .. k) end

  -- ── The older copy, said once ──
  local function told()
    local n = 0
    for _, line in ipairs(said) do
      if line:find("An older copy of this guild's data is on this account: Big Guild (?).", 1, true)
        and line:find("Settings › Data and support", 1, true) then n = n + 1 end
    end
    return n
  end
  check(told() == 1, "the older copy is said once after login: " .. told())
  check(type(GuildOSDB._copyTold) == "table" and GuildOSDB._copyTold[COPY_KEY] == true, "and remembered as told on the account")
  check(GuildOS:TellUnmergedCopies() == 0 and told() == 1, "asked again (the next login): not said again")
  GuildOSDB._copyTold = nil
  check(GuildOS:TellUnmergedCopies() == 1 and told() == 2, "an account that never heard of it is told")
  GuildOSDB._copyTold = nil
  copy._mergedInto = GuildOS.guildKey
  check(GuildOS:TellUnmergedCopies() == 0 and #GuildOS:UnmergedCopies() == 0, "a copy merged already is not said")
  copy._mergedInto = nil
  GuildOSDB._copyTold = { [COPY_KEY] = true }
  local rawClient = GuildOS.Client.isRetail
  GuildOS.Client.isRetail = true
  check(#GuildOS:UnmergedCopies() == 0, "on retail a guild of the same name on another realm is another guild, never a copy")
  GuildOS.Client.isRetail = rawClient

  -- ── The main windows make their frames once ──
  local UI = GuildOS.UI
  local tabs = { { "home" }, { "roster" }, { "guild", "calendar" }, { "guild", "chat" }, { "raids" }, { "recipes" },
    { "management" }, { "settings" }, { "loot", "history" }, { "groups" } }
  -- Each tab's first opening, alone (issue #493): the frames it makes, within a budget each, and the Lua memory it
  -- holds after a full collection (reported only: the timers that run meanwhile make it move a few hundred KB).
  -- The sub-tabs are built the first time they show, so a tab makes the frames of the screen it opens on, not of
  -- every screen it has.
  local FIRST_BUILD = {   -- frames: what the tab measured here, with room to grow
    -- Measured before issue #493: guild 171 frames, raids 116, management 421, recipes 70 (after: 26, 26, 87, 58).
    -- recipes: the Workshop is a side room since #599, so its first opening also makes the window's side bar (its
    -- rows and headings, ~20 frames made once and kept for every side room): 61 + 20 measured.
    -- settings: 80 on main once #608 landed, at its budget; 82 with the rooms of #599 (the window's pills).
    -- settings: 91 with Profile's Ask the officers (#700: its kind pills, subject and message boxes, Send).
    home = 260, roster = 100, guild = 50, raids = 50, recipes = 100, management = 120, settings = 100, loot = 100,
    groups = 140,
  }
  local firstBuild = {}
  for _, t in ipairs({ { "home" }, { "roster" }, { "guild" }, { "raids" }, { "recipes" }, { "management" },
    { "settings" }, { "loot" }, { "groups" } }) do
    collectgarbage("collect")
    local f0, k0 = GuildOS.framesMade, collectgarbage("count")
    local ok, e = pcall(UI.OpenWindow, UI, t[1], t[2])
    check(ok, "the window opens on " .. t[1] .. ": " .. tostring(e))
    collectgarbage("collect")
    local made, kb = GuildOS.framesMade - f0, collectgarbage("count") - k0
    firstBuild[#firstBuild + 1] = string.format("  %-11s %4d frames %7.0f KB", t[1], made, kb)
    local budget = FIRST_BUILD[t[1]]
    check(made <= budget, t[1] .. " opens with at most " .. budget .. " new frames: " .. made)
    for _ = 1, 2 do H.simSecond(H.SC.idle) end
  end
  if REPORT then print("first opening of each tab:\n" .. table.concat(firstBuild, "\n")) end

  -- ── The sub-tabs, built when first shown (issue #493) ──
  local win = GuildOS.RosterFrame
  local raids, mgmt, guild = win.tabPanels.raids, win.tabPanels.management, win.tabPanels.guild
  local function raidSub(key)
    for _, st in ipairs(raids.subTabs) do if st.key == key then return st end end
  end
  for _, key in ipairs({ "raiders", "cores", "audit", "raidtools" }) do
    check(not raidSub(key).built, "Raids › " .. key .. " is not built before it opens")
  end
  for key, info in pairs(mgmt.subPanels) do
    check((key == "ranks") == (info.built == true), "Officers' Room › " .. key .. (key == "ranks" and " is built with the room" or " waits until it opens"))
  end
  check(not guild.subPanels.chat.built and not guild.subPanels.cta.built, "Guild opens on its calendar alone")
  -- What the modules call meanwhile raises nothing.
  local okRefresh = pcall(function()
    GuildOS:RefreshRosterUI()
    if GuildOS.coresPanelRefresh then GuildOS.coresPanelRefresh() end
    if GuildOS.RosterLog and GuildOS.RosterLog.uiRefresh then GuildOS.RosterLog.uiRefresh() end
    if GuildOS.BanList and GuildOS.BanList.uiRefresh then GuildOS.BanList.uiRefresh() end
  end)
  check(okRefresh and #H.errors() == 0, "a refresh before a sub-tab is built raises nothing: " .. tostring(H.errors()[1]))
  -- An officer-only sub-tab stays shut, and unbuilt, for a member's deep link.
  local isOfficer = GuildOS.IsOfficer
  GuildOS.IsOfficer = function() return false end
  raids.SelectSub("cores")
  GuildOS.IsOfficer = isOfficer
  check(not raidSub("cores").built and not raidSub("cores").panel:IsShown(), "a member's link to Cores builds nothing")
  -- A deep link builds the screen it names.
  local f0 = GuildOS.framesMade
  check(UI:OpenWindow("raids", "raidtools") and raidSub("raidtools").built and raidSub("raidtools").panel:IsShown()
    and GuildOS.framesMade > f0, "/gos open raids raidtools builds Raid Tools and shows it")
  check(UI:OpenWindow("management", "ban") and mgmt.subPanels.ban.built and mgmt.activeSub == "ban"
    and mgmt.subPanels.ban.panel:IsShown(), "/gos banlist builds the ban list and shows it")
  check(UI:OpenWindow("guild", "chat") and guild.subPanels.chat.built and guild.activeSub == "chat", "Guild › Chat by its link")
  for _ = 1, 2 do H.simSecond(H.SC.idle) end
  local function openAll()
    for _, t in ipairs(tabs) do
      local ok, e = pcall(UI.OpenWindow, UI, t[1], t[2])
      check(ok, "the window opens on " .. t[1] .. ": " .. tostring(e))
      for _ = 1, 2 do H.simSecond(H.SC.idle) end
    end
  end
  openAll()
  local made = GuildOS.framesMade
  GuildOS.RosterFrame:Hide()
  for _ = 1, 2 do H.simSecond(H.SC.idle) end
  openAll()
  check(GuildOS.framesMade == made, "every main window opened again makes no frame: " .. (GuildOS.framesMade - made))
  for _ = 1, 5 do
    GuildOS:RefreshRosterUI()
    H.FIRE("GUILD_ROSTER_UPDATE", false)
    for _ = 1, 6 do H.simSecond(H.SC.idle) end
  end
  check(GuildOS.framesMade == made, "and refreshed while open, none either: " .. (GuildOS.framesMade - made))
  GuildOS.RosterFrame:Hide()

  -- ── The history at its ceiling while records arrive ──
  local MH, hist = GuildOS.MemberHistory, GuildOS.db.memberHistory
  local function nkeys() local n = 0 for _ in pairs(hist) do n = n + 1 end return n end
  check(nkeys() <= MH.MAX_KEYS, "the history is within its ceiling after the login's diff: " .. nkeys())
  for i = 1, 30 do
    MH:OnSync({ r = { k = "Arrival" .. i .. "-Forever", a = "j", t = GetServerTime() - i } })
  end
  check(nkeys() <= MH.MAX_KEYS, "thirty records of new members later, still: " .. nkeys())

  local errs = H.errors()
  if REPORT and #errs > 0 then for i = 1, math.min(10, #errs) do print("  error: " .. errs[i]) end end
  print(string.format("boot-perf: %d checks passed; the login's longest dispatch %.1f ms (%s)", H.checks(), worst.max, worst.key))
end

dofile(ADDON .. "/tools/alloc-budget.lua")
