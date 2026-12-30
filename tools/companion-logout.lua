-- The companion export at logout (the 2.9.17 reload spike, and 2.15.2's). The maintainer's profile of 2.9.17, 83 s
-- after a /reload: one GuildOS frame of 2,366 ms. On his SavedVariables (a guild of 996, 236 members' own data, 988
-- profession records, 852 journal entries, 725 founders) that frame was the PLAYER_LOGOUT of the /reload: the export's
-- JSON (1.1 MB) built and compressed in one go. 2.15.1 built it there faster and still took 2.6 s on his client; since
-- 2.15.2 the logout builds nothing. This runs the whole addon under tools/alloc-budget.lua's stubbed WoW: Forever
-- client, with a synthetic guild of the same shape and size (generated here, nothing of anybody's), and holds, in work
-- units (the same on every machine, not the clock):
--   * the warm-up builds the export over frames, no frame over 2 * Companion.WARM_UNITS units, and finishes;
--   * a warm-up under way stops when a fight ends within WARM_REST seconds, and goes on after them (#720);
--   * a logout compresses nothing and builds nothing: it writes the warm-up's string as it is ("reused"), its pieces
--     list and the guild's own copy with it; with no warm-up finished this session it leaves the last one ("kept");
--   * a change makes the next warm-up (WARM_EVERY later), which compresses at most a tenth of the JSON for one member;
--     with nothing changed none runs; so does the next session's (a /reload: the pieces read back from the
--     SavedVariables); a pieces list that does not add up, of another format or beside a string another version
--     wrote over, is not read;
--   * the string decodes (LibDeflate's inflater) to exactly the JSON of the warm-up's moment, the per-guild copy too,
--     and the same pieces made cold decode to the same JSON, within 5% of the size of the JSON compressed at once
--     (the warm-up's, by CompressDeflateFlat, within 20%);
--   * the warm-up of the whole export throws away at most GARBAGE_MB, and one with nothing changed GARBAGE_IDLE_MB
--     (#752: 122 MB made the game's garbage collector hold frames for 130 to 260 ms in a big heap);
--   * LOGOUT_STRICT=1: the logout under LOGOUT_MS (default 20) ms.
--
--   luajit -e 'ADDON="."' tools/companion-logout.lua
--   LOGOUT_REPORT=1 lua5.1 -e 'ADDON="."' tools/companion-logout.lua      (the client's Lua, for the ms)
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
local REPORT = os.getenv("LOGOUT_REPORT") == "1"
local N = 1000
local GARBAGE_MB, GARBAGE_IDLE_MB = 40, 16
ALLOC_GUILD_N, ALLOC_ONLINE = N, 160

-- ── The synthetic guild: the shape and size of a real big one ───────────
local seed = 12345
local function rnd(n)
  seed = (seed * 16807) % 2147483647   -- exact in a double: the same guild under luajit and lua5.1
  return seed % n
end
local CLASSES = { "WARRIOR", "MAGE", "PRIEST", "ROGUE", "DRUID", "HUNTER", "WARLOCK", "PALADIN", "SHAMAN" }
local WORDS = { "Vicious", "Ancient", "Gleaming", "Stormforged", "Embered", "Hollow", "Grim", "Sunlit", "Frayed",
  "Warden's", "Silent", "Cobalt" }
local THINGS = { "Helm", "Pauldrons", "Cloak", "Tunic", "Bracers", "Gloves", "Belt", "Leggings", "Boots", "Ring",
  "Trinket", "Blade", "Staff", "Shield", "Wand", "Necklace" }
local function itemName() return WORDS[rnd(#WORDS) + 1] .. " " .. THINGS[rnd(#THINGS) + 1] .. " of the " .. WORDS[rnd(#WORDS) + 1] end
local SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

local function fill(db, now)
  local G = GuildOS
  local key = function(i) return G:GetPlayerKey("Member" .. i) end
  -- 240 members' own data, as their clients publish it
  db.members = db.members or {}
  for i = 2, 241 do
    local gc = {}
    for s = 1, 16 do
      local id, name = 2000 + rnd(30000), itemName()
      local ench = rnd(3) == 0 and tostring(1000 + rnd(900)) or ""
      gc[SLOTS[s]] = string.format("%d:%s::%s:%d:%d\t%s\t|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", id, ench,
        rnd(4) == 0 and tostring(-(rnd(900) + 1)) or "", 30 + rnd(40), 2 + rnd(3), name, id, name)
    end
    local talents = {}
    for t = 1, 8 + rnd(9) do talents[t] = { 100000 + rnd(9000), 1 + rnd(5) } end
    local profs = {}
    for p = 1, 5 do profs[p] = { name = "Prof" .. p, rank = rnd(300), maxRank = 300, isPrimary = p <= 2 } end
    db.members[key(i)] = {
      name = "Member" .. i, realm = "", class = CLASSES[i % 9 + 1], level = 60, race = "Orc", raceToken = "Orc",
      sex = 2, avgIlvl = 40 + rnd(30), lastUpdate = now - rnd(86400 * 20), lastSync = now - rnd(86400),
      addonVersion = "2.9.17", feedOptOut = false, prefRoles = { DPS = true }, professions = profs,
      resistances = { arcane = rnd(50), fire = rnd(50), frost = rnd(50), nature = rnd(50), shadow = rnd(50) },
      stats = { agility = rnd(300), health = 3000 + rnd(3000), intellect = rnd(300), mana = rnd(5000),
        spirit = rnd(300), stamina = rnd(300), strength = rnd(300) },
      spec = { names = { "Tree One", "Tree Two", "Tree Three" }, points = { rnd(31), rnd(31), rnd(31) },
        tree = "Tree One", treeIndex = 1, scannedAt = now - rnd(86400) },
      talents = talents, gc = gc,
    }
  end
  -- 990 profession records: most from the roster only, a quarter with their recipes
  db.professions = db.professions or {}
  for i = 2, 991 do
    local rec = { ts = now - rnd(86400 * 30), profs = {} }
    if i % 4 == 0 then
      rec.src = "addon"
      for _, line in ipairs({ 164, 197 }) do
        local recipes = {}
        for r = 1, 30 + rnd(30) do recipes[r] = 1000 + r * 13 + rnd(10) end
        rec.profs[line] = { rank = 200 + rnd(100), max = 300, n = #recipes, h = rnd(100000), recipes = recipes, extra = {} }
      end
    else
      rec.src = "native"
      rec.profs[164 + rnd(200)] = {}
      rec.profs[333] = {}
    end
    db.professions[key(i)] = rec
  end
  -- 852 journal entries over the last weeks
  db.journal = { entries = {}, firsts = {}, seq = 852 }
  for j = 1, 852 do
    local at = now - (852 - j) * 2000 - rnd(1000)
    db.journal.entries[j] = { at = at, id = string.format("%08x-%04x-%04x-%04x-%012x", j, rnd(65536), rnd(65536), rnd(65536), j * 7919),
      subjectKey = key(2 + rnd(N - 2)), type = "dungeon.clear",
      data = { bosses = 1 + rnd(8), dungeonId = "dungeon-" .. (1000 + rnd(40)), dungeonName = "Dungeon " .. rnd(40),
        fullClear = rnd(2) == 0, runId = string.format("run-%010d", rnd(2000000000)) } }
  end
  -- the founding, with its founders
  db.founding = { foundedAt = now - 86400 * 90, source = "gm", declaredBy = key(1), recordedAt = now - 86400 * 80,
    windowDays = 30, manual = {}, revision = 3 }
  db.firstSeen = db.firstSeen or {}
  db.foundingJoins = db.foundingJoins or {}
  for i = 1, N do
    db.firstSeen[key(i)] = now - 86400 * 95 + rnd(86400 * 40)
    if i <= 226 then db.foundingJoins[key(i)] = { joinedAt = now - 86400 * 89 + rnd(86400 * 20), src = "claimed" } end
  end
end

function ALLOC_BEFORE_LOGIN()
  local init = GuildOS.InitModules
  GuildOS.InitModules = function(self, ...)
    if self.db then
      if self.db.settings then self.db.settings.companion = true end
      fill(self.db, GetServerTime())
    end
    return init(self, ...)
  end
end

function ALLOC_HARNESS(H)
  local check = H.check
  local C, LD = GuildOS.Companion, LibStub("GuildOS-LibDeflate")
  check(C:IsEnabled(), "the companion export is on")
  local function jsonNow() return C.EncodeJson(C:BuildPayload()) end
  local function decoded(text) return LD:DecompressDeflate(LD:DecodeForPrint(text:sub(#"GOSCOMP1:" + 1))) end
  -- The JSON without the moment it was made (exportedAt, the core receipt's `at`): a warm-up's string is of its own moment.
  local function timeless(j) return type(j) == "string" and (j:gsub('"at":%d+', '"at":0'):gsub('"exportedAt":%d+', '"exportedAt":0')) or j end

  -- The warm-up, over frames
  local frames = 0
  while C.stats.warmRuns < 1 and frames < C.WARM_DELAY + 120 do H.simSecond(H.SC.idle); frames = frames + 1 end
  check(C.stats.warmRuns >= 1, "the warm-up finished")
  check(C.stats.warmMaxUnits <= 2 * C.WARM_UNITS,
    string.format("no frame of the warm-up over %d units: %.2f", 2 * C.WARM_UNITS, C.stats.warmMaxUnits))
  local json = jsonNow()
  local members, journal = 0, #GuildOS.db.journal.entries
  for _ in pairs(GuildOS.db.members) do members = members + 1 end
  print(string.format("companion-logout: a guild of %d, %d members' own data, %d journal entries: JSON %d bytes in %d pieces; warm-up at most %.2f units a frame",
    N, members, journal, #json, C.stats.pieces, C.stats.warmMaxUnits))
  check(#json > 800 * 1024, "the export is the size of a big guild's: " .. #json)

  -- A warm-up from now on (its WARM_EVERY waited out by asking at once): how much it compressed, and whether it ran.
  local function warmNow()
    local runs, bytes = C.stats.warmRuns, C.stats.warmBytes
    C._StartWarm()
    if not C._Warming() then return false, 0 end   -- nothing changed: it did not start
    local n = 0
    -- frames only (no chat, no roster): the data stays as it was when the warm-up began
    while C.stats.warmRuns == runs and n < 60000 do H.stepFrame(); n = n + 1 end
    return C.stats.warmRuns > runs, C.stats.warmBytes - bytes
  end
  local function logout()
    local t0 = os.clock()
    H.FIRE("PLAYER_LOGOUT")
    return (os.clock() - t0) * 1000, GuildOSDB.__lastLogoutPath
  end
  local LIMIT = tonumber(os.getenv("LOGOUT_MS") or "") or 20
  -- Members' own data makes a warm-up only WARM_EVERY after the last one: none to wait here, but where it is checked.
  local EVERY = C.WARM_EVERY
  C.WARM_EVERY = 0
  local strict = os.getenv("LOGOUT_STRICT") == "1"

  -- The seconds after a fight are the player's: a warm-up under way does nothing in them, then goes on to its end.
  do
    C.MarkChanged(C)
    C._StartWarm()
    H.stepFrame(); H.stepFrame()
    check(C._Warming(), "a warm-up is under way")
    H.FIRE("PLAYER_REGEN_ENABLED")
    local at, steps, early, resume = GetTime(), 0, 0, coroutine.resume
    coroutine.resume = function(...)
      steps = steps + 1
      if GetTime() - at < C.WARM_REST then early = early + 1 end
      return resume(...)
    end
    local n = 0
    while GetTime() - at < C.WARM_REST and n < 60000 do H.stepFrame(); n = n + 1 end
    check(early == 0, "no step of the warm-up in the " .. C.WARM_REST .. " s after a fight: " .. early)
    while C._Warming() and n < 60000 do H.stepFrame(); n = n + 1 end
    coroutine.resume = resume
    check(steps > 0 and not C._Warming(), "the warm-up went on after the rest, to its end")
  end

  -- A logout after a change: the warm-up's string as it is, nothing built or compressed. A warm-up first with the
  -- data held still, so its JSON is known.
  GuildOS.db.members[GuildOS:GetPlayerKey("Member101")].lastUpdate = time()
  warmNow()
  local warmJson = jsonNow()
  local changed = GuildOS.db.members[GuildOS:GetPlayerKey("Member100")]
  changed.avgIlvl = changed.avgIlvl + 1
  changed.lastUpdate = time()
  local compressed0 = C.stats.compressedBytes
  local ms, path = logout()
  local text = GuildOSDB.__companion
  print(string.format("companion-logout: logout after a change: %s, %.1f ms", tostring(path), ms))
  check(path == "reused", "the logout wrote the warm-up's string: " .. tostring(path))
  check(C.stats.compressedBytes == compressed0, "the logout compressed nothing")
  check(type(text) == "string" and text:sub(1, 9) == "GOSCOMP1:", "the logout wrote the export")
  check(timeless(decoded(text)) == timeless(warmJson), "the export decodes to the JSON of the warm-up's moment")
  local entry
  for _, e in pairs(GuildOSDB.__companionByGuild or {}) do entry = e end
  check(entry and timeless(LD:DecompressDeflate(LD:DecodeForPrint(entry.body))) == timeless(warmJson), "the guild's own copy decodes to it too")
  check(type(GuildOSDB.__companionPieces) == "string", "the pieces list goes with it")
  check(not strict or ms < LIMIT, string.format("the logout took %.1f ms, over %d", ms, LIMIT))

  -- The change makes the next warm-up, which compresses little
  local before = #json
  local ran, bytes = warmNow()
  local now = jsonNow()
  print(string.format("companion-logout: warm-up after one change: %d JSON bytes compressed (of %d)", bytes, before))
  check(ran and bytes * 10 <= before, string.format("a warm-up after one change compresses at most a tenth: %d of %d", bytes, before))
  logout()
  check(timeless(decoded(GuildOSDB.__companion)) == timeless(now), "the next logout writes the new warm-up's string")
  -- Nothing changed: no warm-up runs
  ran = warmNow()
  check(not ran, "nothing changed, no warm-up")
  -- With WARM_EVERY back, a member's data alone waits; what the signature sees (a loot record) does not
  C.WARM_EVERY = EVERY
  changed.lastUpdate = time() + 1
  ran = warmNow()
  check(not ran, "a member's own data waits WARM_EVERY")
  table.insert(GuildOS.db.lootHistory, 1, { itemId = 19019, itemLink = "|cffff8000|Hitem:19019::::::::60|h[Thunderfury]|h|r",
    player = "Member5", playerKey = GuildOS:GetPlayerKey("Member5"), timestamp = time() + 5, raidName = "Molten Core" })
  ran = warmNow()
  check(ran, "a new loot record makes a warm-up")
  C.WARM_EVERY = 0
  logout()
  now = jsonNow()
  check(timeless(decoded(GuildOSDB.__companion)) == timeless(now), "and the logout writes it")

  -- The next session (a /reload): nothing in memory, the pieces read back from the SavedVariables
  local function session(what, change)
    C._ForgetPieces()
    if change then change() end
    local _, b = warmNow()
    local p
    _, p = logout()
    local j = jsonNow()
    check(p == "reused" and timeless(decoded(GuildOSDB.__companion)) == timeless(j), what .. ": the export decodes to the JSON of its moment")
    print(string.format("companion-logout: %s: %d JSON bytes compressed", what, b))
    return b, j
  end
  bytes = session("a /reload, nothing changed")
  check(bytes <= 4096, "a /reload with nothing changed compresses at most 4 KiB: " .. bytes)
  bytes = session("a /reload, one member changed", function() changed.level = (changed.level or 60) - 1; changed.avgIlvl = changed.avgIlvl + 1 end)
  check(bytes * 10 <= before, "a /reload after one change compresses at most a tenth: " .. bytes)
  -- A pieces list that does not add up is not read: the export is made whole, and right.
  GuildOSDB.__companionPieces = GuildOSDB.__companionPieces:gsub(",(%d+);", function(n) return "," .. (n + 3) .. ";" end, 1)
  bytes = session("a /reload, the pieces list damaged")
  check(bytes >= before * 0.9, "a damaged list is not read: " .. bytes)
  GuildOSDB.__companionPieces = "0|" .. GuildOSDB.__companionPieces:match("|(.*)$")
  bytes = session("a /reload, the pieces list of another format")
  check(bytes >= before * 0.9, "a list of another format is not read: " .. bytes)
  -- Another version wrote the string over and left the list: not read.
  local list = GuildOSDB.__companionPieces
  bytes = session("a /reload, the string written over by another version", function()
    GuildOSDB.__companion = "GOSCOMP1:" .. LD:EncodeForPrint(LD:CompressDeflate(jsonNow(), { level = 9 }))
    GuildOSDB.__companionPieces = list
  end)
  check(bytes >= before * 0.9, "a list beside another string is not read: " .. bytes)

  -- A /reload before any warm-up finished: the last session's string stays, nothing built
  local kept = GuildOSDB.__companion
  C._ForgetPieces()
  ms, path = logout()
  print(string.format("companion-logout: a logout before the warm-up: %s, %.1f ms", tostring(path), ms))
  check(path == "kept" and GuildOSDB.__companion == kept, "with no warm-up finished, the last string stays")
  check(not strict or ms < LIMIT, string.format("that logout took %.1f ms, over %d", ms, LIMIT))
  -- A pack written over it (switch off) takes the list away; switched on again with no warm-up, the pack goes.
  C:SetEnabled(false)
  H.FIRE("PLAYER_LOGOUT")
  check(GuildOSDB.__companionPieces == nil and GuildOSDB.__companionSelf, "a pack leaves no pieces list")
  C:SetEnabled(true)
  _, path = logout()
  check(path == "none" and GuildOSDB.__companion == nil, "a pack is never left as the guild's export")

  -- The same string made cold, and its size against the JSON compressed at once
  warmNow()
  logout()
  text = GuildOSDB.__companion
  C._ForgetPieces()
  GuildOSDB.__companionPieces = nil
  local payload = C:BuildPayload()
  now = C.EncodeJson(payload)
  local cold = C.Wire(payload)
  check(decoded(cold) == now and timeless(decoded(text)) == timeless(now), "pieces made cold decode to the same JSON")
  local once = "GOSCOMP1:" .. LD:EncodeForPrint(LD:CompressDeflate(now, { level = 9 }))
  print(string.format("companion-logout: %d characters, compressed at once %d (%+.1f%%)", #text, #once,
    100 * (#text - #once) / #once))
  check(#cold <= #once * 1.05, "made cold, within 5% of the size of the JSON compressed at once")
  -- The warm-up's pieces are CompressDeflateFlat's, about zlib's level 5: faster, some bytes more.
  check(#text <= #once * 1.2, "the warm-up's, within 20% of that size")

  -- What the warm-up throws away, its own steps only (#752): the whole export made again, then with nothing changed.
  local resume, made = coroutine.resume, 0
  coroutine.resume = function(co, ...)
    local kb = collectgarbage("count")
    local ok, a, b = resume(co, ...)
    made = made + collectgarbage("count") - kb
    return ok, a, b
  end
  local function garbage()
    collectgarbage("collect"); collectgarbage("stop")
    made = 0
    C:MarkChanged()
    check(warmNow(), "a warm-up ran")
    collectgarbage("restart")
    return made / 1024
  end
  C._ForgetPieces()
  GuildOSDB.__companionPieces = nil
  local whole, idle = garbage(), garbage()
  coroutine.resume = resume
  print(string.format("companion-logout: garbage of a warm-up: whole export %.1f MB, nothing changed %.1f MB", whole, idle))
  check(whole <= GARBAGE_MB, string.format("the whole export's warm-up makes at most %d MB of garbage: %.1f", GARBAGE_MB, whole))
  check(idle <= GARBAGE_IDLE_MB, string.format("and one with nothing changed %d MB: %.1f", GARBAGE_IDLE_MB, idle))

  local errs = H.errors()
  check(#errs == 0, "no handler error: " .. tostring(errs[1]))
  print("companion-logout: ok")
  os.exit(0)
end
dofile(ADDON .. "/tools/alloc-budget.lua")
