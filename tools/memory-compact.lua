-- The compact stores of the memory work (specs/salao/memoria.md), run against the real Core/Core.lua,
-- Core/Compat.lua, Core/Utils.lua, Core/Data.lua, Core/Commands.lua, Modules/DataCollector.lua,
-- Modules/CommSystem.lua, Modules/RecipeTracker.lua, Modules/GearAudit.lua, Modules/MemberHistory.lua and
-- Modules/Digest.lua under a stubbed TBC Anniversary client:
--   * recipes: db.recipes (the old shape) becomes db.recipeIds, every reader answers as before, a second run
--     changes nothing, a list in the old shape off the network is stored compact and hashes as its sender's;
--   * gear: row.gear becomes row.gc, the readers see the same items, the broadcast the same payload, a received
--     old payload is stored compact;
--   * the member history's ceiling of 1500, once, the present and noted members kept;
--   * the account's other guild databases: listed, never the one in use deleted, the digest's hint once.
--
--   luajit -e 'ADDON="."' tools/memory-compact.lua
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

-- A deep copy and a canonical dump, to compare stores before and after a run.
local function copy(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = copy(v) end
  return o
end
local function dump(v)
  if type(v) ~= "table" then return type(v) == "string" and string.format("%q", v) or tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    if type(a) == type(b) then return a < b end
    return type(a) == "number"
  end)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = "[" .. dump(k) .. "]=" .. dump(v[k]) end
  return "{" .. table.concat(parts, ",") .. "}"
end

-- ── A TBC Anniversary client ────────────────────────────────────────────
local clock = 1000
function GetTime() return clock end
function GetServerTime() return 1794500000 + clock end
function time() return 1794500000 + clock end
local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = { at = clock + d, fn = fn } end,
  NewTicker = function() return { Cancel = function() end } end }
local function advance(s)
  clock = clock + s
  local again = true
  while again do
    again = false
    for i, t in ipairs(timers) do
      if t.at <= clock then table.remove(timers, i); t.fn(); again = true; break end
    end
  end
end
strmatch, strlower, strsplit, tinsert, format = string.match, string.lower, nil, table.insert, string.format
function strsplit(sep, s)
  local out = {}
  for piece in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
  return unpack(out)
end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
dofile(ADDON .. "/Libs/LibStub.lua")
dofile(ADDON .. "/Libs/LibSerialize.lua")
dofile(ADDON .. "/Libs/LibDeflate.lua")
local printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = tostring(m) end }
local frames = {}
function CreateFrame()
  local f = { events = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(_, fn) self.onEvent = fn end
  function f:Hide() end
  function f:Show() end
  frames[#frames + 1] = f
  return f
end
function hooksecurefunc() end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetLocale() return "enUS" end
function GetRealmName() return "Realm" end
function UnitName() return "Me" end
function UnitClass() return "Warrior", "WARRIOR" end
function UnitLevel() return 70 end
function UnitRace() return "Orc", "Orc" end
function UnitSex() return 2 end
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Member", 5 end
local ROSTER = { { "Me-Realm", 5 }, { "Bob-Realm", 5 }, { "Cid-Realm", 5 } }
function GetNumGuildMembers() return #ROSTER, #ROSTER end
function GetGuildRosterInfo(i)
  local r = ROSTER[i]
  if r then return r[1], "Rank", r[2], 70, "Warrior", "", "", "", i ~= 3, nil, "WARRIOR" end
end
function GuildControlGetNumRanks() return 6 end
function ReloadUI() end
local sent = {}
C_ChatInfo = { SendAddonMessage = function(prefix, msg, chan, target) sent[#sent + 1] = { prefix = prefix, msg = msg,
  chan = chan, target = target } return true end, RegisterAddonMessagePrefix = function() return true end }
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}
-- The client's names: spells always (game data), items only once cached.
local SPELLS = { [2149] = "Handstitched Leather Boots", [7418] = "Enchant Bracer - Minor Health",
  [3275] = "Linen Bandage", [2963] = "Bolt of Linen Cloth", [2330] = "Minor Healing Potion" }
local ITEMS = { [2302] = "Handstitched Leather Boots", [1251] = "Linen Bandage", [2996] = "Bolt of Linen Cloth" }
function GetSpellInfo(id) return SPELLS[id] end
function GetItemInfo(id)
  id = tonumber(tostring(id):match("item:(%d+)") or id)
  return ITEMS[id], nil, 4, 100
end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Data.lua")
dofile(ADDON .. "/Core/Utils.lua")
SlashCmdList = SlashCmdList or {}
dofile(ADDON .. "/Core/Commands.lua")
GuildOS.Compat.SendAddonMessage = function(prefix, msg, chan, target)
  sent[#sent + 1] = { prefix = prefix, msg = msg, chan = chan, target = target }
end
GuildOS.Dialogs = GuildOS.Dialogs or {}
local shown
GuildOS.ShowDialog = function(_, which, a1, _, data) shown = { which = which, text = a1, data = data } end

-- ── 1. Recipes: the old shape, as a version before memoria.md saved it ──
local ME, BOB, CID = "Me-Realm", "Bob-Realm", "Cid-Realm"
local LEGACY = {
  [ME] = {
    Leatherworking = { { name = "Handstitched Leather Boots", spellId = 2149, itemId = 2302 } },
    Enchanting = { { name = "Enchant Bracer - Minor Health", spellId = 7418 } },
  },
  [BOB] = {
    Leatherworking = { { name = "Handstitched Leather Boots", spellId = 2149, itemId = 2302 },
                       { name = "Mystery Item", itemId = 9999 } },   -- no spell ID, an item the cache lacks
    ["First Aid"] = { { name = "Linen Bandage", spellId = 3275, itemId = 1251 } },
  },
  [CID] = {
    Tailoring = { { name = "Bolt of Linen Cloth", spellId = 2963, itemId = 2996 }, { name = "Nothing Known" } },
    Leatherworking = { { name = "Handstitched Leather Boots" } },     -- a name only: enriched by name
  },
}
GuildOS.db = { settings = {}, members = {}, myData = {}, recipes = copy(LEGACY) }
GuildOS.guildKey, GuildOS.isGuilded = "Guild-Realm", true
GuildOSDB = { ["Guild-Realm"] = GuildOS.db, accountChars = { ["Alt-Realm"] = { name = "Alt" } } }
dofile(ADDON .. "/Modules/CommSystem.lua")
dofile(ADDON .. "/Modules/DataCollector.lua")
dofile(ADDON .. "/Modules/RecipeTracker.lua")
local CS, DC, RT = GuildOS.CommSystem, GuildOS.DataCollector, GuildOS.RecipeTracker
local LibSerialize = LibStub("GuildOS-LibSerialize")
check(RT.Hash(LEGACY[ME].Leatherworking) ~= nil, "the wire's hash of a list in the old shape")
local oldHash = {}
for key, profs in pairs(LEGACY) do
  for prof, list in pairs(profs) do oldHash[key .. "|" .. prof] = RT.Hash(list) end
end

-- The codec, pure.
local packed = RT.Pack(LEGACY[BOB].Leatherworking, false)
check(packed[1] == 2149 and packed[2] == 2302 and packed[3] == 0 and packed[4] == 9999 and #packed == 4,
  "two numbers a recipe, 0 where the scan had none")
check(packed.nm and packed.nm[1] == nil and packed.nm[2] == "Mystery Item",
  "a name only where no spell ID gives it back")
check(packed.h == RT.Hash(LEGACY[BOB].Leatherworking) and RT.ListHash(packed) == packed.h, "the hash the wire computes, kept")
check(RT.Count(packed) == 2 and RT.Count(LEGACY[BOB].Leatherworking) == 2 and RT.Count(nil) == 0, "Count, either shape")
local wire = RT.Wire(packed)
check(#wire == 2 and wire[1].name == "Handstitched Leather Boots" and wire[1].spellId == 2149 and wire[1].itemId == 2302
  and wire[2].name == "Mystery Item" and wire[2].spellId == nil and wire[2].itemId == 9999,
  "back to the old shape, the spell's name from the client")
local mine = RT.Pack(LEGACY[ME].Leatherworking, true)
check(mine.nm[1] == "Handstitched Leather Boots" and RT.Hash(RT.Wire(mine)) == RT.Hash(LEGACY[ME].Leatherworking),
  "an own list keeps every name: what goes out hashes as before")
check(dump(RT.Pack(packed, false)) == dump(packed), "packing a compact list again changes nothing")
local n = 0
for _, s, it, name in RT.Each(LEGACY[BOB].Leatherworking) do
  n = n + 1
  if n == 2 then check(s == nil and it == 9999 and name == "Mystery Item", "Each reads the old shape too") end
end
check(n == 2, "Each walks every recipe")

-- The migration, at the module's start.
printed = {}
RT:Initialize()
local db = GuildOS.db
check(db.recipes == nil and type(db.recipeIds) == "table" and db.schema.recipes == RT.SCHEMA,
  "db.recipes is gone, db.recipeIds holds the lists, the schema says so")
check(db.recipeIds[ME].Leatherworking.nm[1] == "Handstitched Leather Boots" and db.recipeIds[BOB]["First Aid"].nm == nil,
  "the own character's names stay, a guildmate's spell names go")
local after = dump(db.recipeIds)
RT.MigrateDB(db, RT:OwnKeys())
RT:EnrichStoredRecipes()
check(dump(db.recipeIds) == after, "a second run changes nothing")
local said = table.concat(printed, "\n")
check(said:find("enriched 1 entries", 1, true) and said:find("purged 1 old entries", 1, true),
  "the name-only recipe is enriched from the guild's names, the unknown one purged, as before")
check(db.recipeIds[CID].Leatherworking[1] == 2149 and db.recipeIds[CID].Leatherworking.h == oldHash[CID .. "|Leatherworking"],
  "enriched in place, the hash the sender announced kept")

-- What every reader answers: the same as the version before. EXPECTED is what Modules/RecipeTracker.lua before
-- memoria.md answered over this same db.recipes (run once against it, same harness, same summary()).
local function summary()
  local parts = {}
  local idx = RT:BuildRecipeIndex()
  local rows = {}
  for _, e in ipairs(idx) do
    local who = {}
    for _, c in ipairs(e.crafters) do who[#who + 1] = c.playerKey end
    table.sort(who)
    rows[#rows + 1] = string.format("%s|%s|%s|%s|%s", e.profName, e.name, tostring(e.spellId), tostring(e.itemId),
      table.concat(who, ","))
  end
  table.sort(rows)
  parts[#parts + 1] = table.concat(rows, ";")
  parts[#parts + 1] = table.concat(RT:GetAllProfessions(), ",")
  for _, item in ipairs({ 2302, 1251, 2996, 9999, 1 }) do
    RT._itemCrafterIndex = nil
    local c = RT:GetCraftersForItem(item)
    local who = {}
    for _, x in ipairs(c or {}) do who[#who + 1] = x.playerKey .. ":" .. x.profName end
    table.sort(who)
    parts[#parts + 1] = item .. "=" .. table.concat(who, ",")
  end
  for _, spell in ipairs({ 2149, 7418, 3275 }) do
    local c = RT:GetCraftersForSpell(spell)
    local who = {}
    for _, x in ipairs(c or {}) do who[#who + 1] = x.playerKey end
    table.sort(who)
    parts[#parts + 1] = "s" .. spell .. "=" .. table.concat(who, ",")
  end
  parts[#parts + 1] = "local=" .. tostring(RT:LocalCrafts(2302)) .. "," .. tostring(RT:LocalCrafts(1251))
  local hs = RT:OwnHashes() or {}
  parts[#parts + 1] = "own=" .. tostring(hs.Leatherworking == oldHash[ME .. "|Leatherworking"]) .. ","
    .. tostring(hs.Enchanting == oldHash[ME .. "|Enchanting"])
  return table.concat(parts, "\n")
end
local EXPECTED = table.concat({
  "Enchanting|Enchant Bracer - Minor Health|7418|nil|Me-Realm;First Aid|Linen Bandage|3275|1251|Bob-Realm;"
    .. "Leatherworking|Handstitched Leather Boots|2149|2302|Bob-Realm,Cid-Realm,Me-Realm;"
    .. "Leatherworking|Mystery Item|nil|9999|Bob-Realm;Tailoring|Bolt of Linen Cloth|2963|2996|Cid-Realm",
  "Enchanting,First Aid,Leatherworking,Tailoring",
  "2302=Bob-Realm:Leatherworking,Me-Realm:Leatherworking",   -- Cid's enriched recipe has no item: as before
  "1251=Bob-Realm:First Aid", "2996=Cid-Realm:Tailoring", "9999=Bob-Realm:Leatherworking", "1=",
  "s2149=Bob-Realm,Cid-Realm,Me-Realm", "s7418=Me-Realm", "s3275=Bob-Realm",
  "local=Leatherworking,nil", "own=true,true",
}, "\n")
local got = summary()
check(got == EXPECTED, "every reader answers as the old store did:\n" .. got)
local counted = 0
for key, prof in RT:EachList() do counted = counted + RT:CountOf(key, prof) end
check(counted == 7, "the recipes panel's count: 7 recipes indexed, as before (" .. counted .. ")")

-- A list in the old shape off the network (any version sends it): stored compact, hashing as its sender's.
local incoming = { { name = "Heavy Linen Bandage", spellId = 3276, itemId = 2581 }, { name = "Linen Bandage", spellId = 3275, itemId = 1251 } }
RT:HandleIncoming(BOB, LibSerialize:Serialize({ prof = "First Aid", recipes = incoming }))
local held = db.recipeIds[BOB]["First Aid"]
check(held[1] == 3276 and held[3] == 3275 and held.nm == nil and held.h == RT.Hash(incoming),
  "a received list in the old shape is kept compact, with its sender's hash")
sent = {}
GuildOS.CommSystem.SendMessage = function(_, t) sent[#sent + 1] = { t = t } end
RT:OnHashes(BOB, BOB, { ["First Aid"] = RT.Hash(incoming) })
check(#sent == 0, "the sender's announced hash matches: nothing is asked")
RT:OnHashes(BOB, BOB, { ["First Aid"] = 12345 })
check(#sent == 1 and sent[1].t == "RA", "a different hash is asked for")
-- A member broadcast of a version before audit D3, its lists inside.
DC:StoreReceivedData(CID, { name = "Cid", class = "MAGE", lastUpdate = time(),
  recipes = { Alchemy = { { name = "Minor Healing Potion", spellId = 2330, itemId = 118 } } } })
check(db.recipeIds[CID].Alchemy[1] == 2330 and db.recipeIds[CID].Alchemy[2] == 118 and db.members[CID].recipes == nil,
  "an old member broadcast's lists go to the compact store, not the member row")
-- A name only, from a client that read no IDs: the member's own earlier list gives the spell ID.
RT:Put(CID, "Alchemy", { { name = "Minor Healing Potion" } }, false)
check(db.recipeIds[CID].Alchemy[1] == 2330, "a name-only recipe takes the spell ID the member had for it")
-- My answer to an ask: the old shape, every name, hashing as my broadcast says.
local answered
RT.BroadcastRecipes = function(_, prof, list) answered = { prof = prof, list = list } end
RT:OnAsk(BOB, "Leatherworking")
advance(RT.ASK_GATHER + 1)
check(answered and answered.list[1].name == "Handstitched Leather Boots" and answered.list[1].itemId == 2302
  and RT.Hash(answered.list) == RT:OwnHashes().Leatherworking, "an answer goes in the old shape, as announced")
-- An older version ran meanwhile (a downgrade, then this one again): its db.recipes is taken in on the next read.
db.recipes = { [BOB] = { Tailoring = { { name = "Bolt of Linen Cloth", spellId = 2963, itemId = 2996 } } } }
check(RT:CountOf(BOB, "Tailoring") == 1 and db.recipes == nil and db.recipeIds[BOB]["First Aid"],
  "what an older version wrote is converted on the next read, the compact lists kept")

-- ── 2. Gear ─────────────────────────────────────────────────────────────
local G = GuildOS.Gear
local LINK = "|cffa335ee|Hitem:28830:2564:24027:24030:0:0:-12:0:70|h[Dragonspine Trophy]|h|r"
local OLDGEAR = {
  [1] = { link = LINK, id = 28830, name = "Dragonspine Trophy", quality = 4, ilvl = 125, enchantId = 2564,
          gems = { { id = 24027 }, { id = 24030 } }, suffix = -12 },
  [5] = { id = 30101, name = "Chestguard: of the Eagle", quality = 3, ilvl = 115, gems = {} },
  [16] = { id = 28438, name = "Dragonmaw", quality = 4, ilvl = 123, enchantId = 2673, gems = {} },
  [17] = { id = 28825, name = "Aldori Legacy Defender", quality = 4, ilvl = 123, gems = {} },
  [8] = { id = 1, name = "", quality = 0, ilvl = 0, gems = {} },
}
local s1 = G.Pack(OLDGEAR[1])
check(s1 == "28830:2564:24027.24030:-12:125:4\tDragonspine Trophy\t" .. LINK, "one string a slot: " .. s1)
for slot, item in pairs(OLDGEAR) do
  local back = G.Unpack(G.Pack(item))
  check(back.id == item.id and back.name == item.name and back.quality == item.quality and back.ilvl == item.ilvl
    and back.enchantId == item.enchantId and back.suffix == item.suffix and back.link == item.link
    and #back.gems == #item.gems and (item.gems[1] == nil or back.gems[1].id == item.gems[1].id),
    "slot " .. slot .. " comes back as it was")
end
check(G.Unpack("junk") == nil and G.Pack(42) == nil and G.Pack("x") == "x", "malformed input is refused")
db.members[BOB] = { name = "Bob", class = "MAGE", lastUpdate = 1, avgIlvl = 120, gear = copy(OLDGEAR) }
db.members[CID].gear = { [1] = copy(OLDGEAR[16]) }
dofile(ADDON .. "/Modules/GearAudit.lua")
local GA = GuildOS.GearAudit
local before = { missing = table.concat(GA:MissingEnchants(db.members[BOB].gear), ","),
                 avg = DC:CalculateAvgIlvl(db.members[BOB].gear) }
check(G.MigrateDB(db) == 2 and db.schema.gear == G.SCHEMA and db.members[BOB].gear == nil
  and type(db.members[BOB].gc[1]) == "string", "the rows' gear becomes one string a slot")
local gAfter = dump(db.members)
check(G.MigrateDB(db) == 0 and dump(db.members) == gAfter, "a second run changes nothing")
local view = GuildOS:MemberGear(db.members[BOB])
check(view[1].link == LINK and view[1].gems[2].id == 24030 and view[5].enchantId == nil and view[3] == nil,
  "the readers' fields, decoded on read")
check(table.concat(GA:MissingEnchants(view), ",") == before.missing and DC:CalculateAvgIlvl(view) == before.avg,
  "the enchant audit and the average item level read the same")
check(table.concat(G.Slots(view), ",") == "1,5,8,16,17", "the slots held")
local rec = GuildOS:GetMemberRecord("Bob")
check(rec and rec.gear and rec.gear[16].name == "Dragonmaw", "the member record carries the decoded gear")
-- A received payload in the old shape (the wire keeps it) is stored compact.
DC:StoreReceivedData(BOB, { name = "Bob", class = "MAGE", lastUpdate = 2,
  gear = { [1] = { id = 28830, name = "Dragonspine Trophy", quality = 4, ilvl = 125, gems = { { id = 24027 } } } } })
check(db.members[BOB].gear == nil and db.members[BOB].gc[1] == "28830::24027::125:4\tDragonspine Trophy"
  and db.members[BOB].gc[5] == nil, "a received old payload replaces the row's gear, compact")
-- My own broadcast: the same payload as before, from the compact row.
db.members[ME] = { name = "Me", class = "WARRIOR", lastUpdate = 3, gear = copy(OLDGEAR) }
db.myData = db.members[ME]
local function wireOf(gear)
  local out = {}
  for slot, item in pairs(gear) do
    local e = { id = item.id, name = item.name, quality = item.quality, ilvl = item.ilvl, enchantId = item.enchantId,
      suffix = item.suffix }
    if item.gems and #item.gems > 0 then
      e.gems = {}
      for _, gem in ipairs(item.gems) do e.gems[#e.gems + 1] = { id = gem.id } end
    end
    out[slot] = e
  end
  return out
end
local oldWire = dump(wireOf(OLDGEAR))
check(dump(DC:GetBroadcastData().gear) == oldWire, "an old-shape row broadcasts as before")
G.Normalize(db.members[ME])
check(dump(DC:GetBroadcastData().gear) == oldWire, "and the compact row broadcasts the same payload")

-- ── 3. The member history's ceiling ────────────────────────────────────
dofile(ADDON .. "/Modules/MemberHistory.lua")
local MH = GuildOS.MemberHistory
check(MH.MAX_KEYS == 1500, "MAX_KEYS is 1500")
-- A history grown to 4000 keys under the old ceiling: 1000 present members, 3000 who left (K<i> left at time i).
local h = {}
for i = 1, 4000 do
  local left = (i % 4 ~= 0) and (1000000 + i) or nil
  h["K" .. i] = { stints = { { joinAt = 1, leftAt = left } }, ranks = { { at = 1, to = "Member" } } }
end
h.K1.note = { text = "kept", ts = 1 }   -- the member who left first, with a permanent note
local hdb = { memberHistory = h }
local gone = MH.MigrateDB(hdb)
local present, keys = 0, 0
for _, r in pairs(h) do
  keys = keys + 1
  if r.stints[1].leftAt == nil then present = present + 1 end
end
check(gone == 2500 and keys == 1500, "the history is cut to 1500 keys: " .. gone .. " went, " .. keys .. " stay")
check(present == 1000 and h.K1 ~= nil and h.K2 == nil and h.K3998 ~= nil and h.K3999 ~= nil,
  "every present member stays, the noted one too, the oldest departures go first")
check(hdb.schema.history == MH.SCHEMA and MH.MigrateDB(hdb) == 0, "once: the schema says it ran")

-- ── 4. The account's guild databases ───────────────────────────────────
local NOW = time()
GuildOSDB["Old Guild-Realm"] = { members = { a = { name = "A" } }, _opened = NOW - 100 * 86400 }
GuildOSDB["_noguild-Realm"] = { settings = {} }
GuildOSDB["Recent-Other-Realm"] = { members = {}, _opened = NOW - 5 * 86400 }
GuildOS:StampGuildDBs(NOW)
check(db._opened == NOW and GuildOSDB["_noguild-Realm"]._opened == NOW and GuildOSDB["_noguild-Realm"]._openedEst,
  "the one in use is stamped now; one never stamped, first seen now")
local list = GuildOS:GuildDatabases()
check(#list == 4 and list[1].current and list[1].key == "Guild-Realm" and list[1].bytes > 0, "the one in use first, with a size")
local byKey = {}
for _, e in ipairs(list) do byKey[e.key] = e end
check(byKey["Recent-Other-Realm"].name == "Recent" and byKey["Recent-Other-Realm"].realm == "Other-Realm"
  and byKey["_noguild-Realm"].noGuild and GuildOS:GuildDBLabel(byKey["_noguild-Realm"]) == "No guild (Realm)",
  "the guild's name, its realm (dashes and all), and the guildless one")
check(GuildOS:DeleteGuildDB("Guild-Realm") == false and GuildOSDB["Guild-Realm"] == db, "the one in use is never deleted")
check(GuildOS:DeleteGuildDB("accountChars") == false and GuildOSDB.accountChars, "an account table is no guild database")
local stale = GuildOS:StaleGuildDBs(NOW)
check(#stale == 1 and stale[1] == "Old Guild-Realm", "not opened in 90 days: the old one only")
local line = GuildOS:StaleGuildDBLine(NOW)
check(line and line:find("1 guild database", 1, true), "the digest's hint")
GuildOS:MarkStaleGuildDBsTold(stale)
check(GuildOS:StaleGuildDBLine(NOW) == nil, "said once")
check(GuildOS:AskDeleteGuildDB("Guild-Realm") == false and shown == nil, "no Delete for the one in use")
local refreshed = false
check(GuildOS:AskDeleteGuildDB("Old Guild-Realm", function() refreshed = true end) and shown
  and shown.which == "GUILDOS_DELETE_GUILD_DB" and shown.text == "Old Guild (Realm)" and GuildOSDB["Old Guild-Realm"],
  "Delete asks first, naming the guild; nothing gone yet")
GuildOS.Dialogs.GUILDOS_DELETE_GUILD_DB.OnAccept({ data = shown.data })
check(GuildOSDB["Old Guild-Realm"] == nil and refreshed and GuildOSDB._staleDbTold["Old Guild-Realm"] == nil,
  "confirmed, it goes, and the page is refreshed")
check(GuildOSDB["Recent-Other-Realm"] and GuildOSDB["_noguild-Realm"], "nothing else goes")
-- Release safety S1: never this guild's data under another key. WoW: Forever's client answered no realm for a day
-- (#394): the guild's "Guild-" database was made then, and the 1.34.1 recovery went back to "Guild-Realm"; either may
-- hold the guild's data. Neither is offered for deletion, nor named by the digest, nor deleted when asked; and while
-- the database in use is not settled (the guild's name not arrived) nothing is.
GuildOSDB["Guild-"] = { members = { b = { name = "B" } }, _opened = NOW - 200 * 86400 }
GuildOSDB["Guild-Unknown"] = { members = {}, _opened = NOW - 200 * 86400 }
GuildOSDB["Gone-Realm"] = { members = {}, _opened = NOW - 200 * 86400 }
GuildOSDB._staleDbTold = nil
byKey = {}
for _, e in ipairs(GuildOS:GuildDatabases()) do byKey[e.key] = e end
check(byKey["Guild-"] and byKey["Guild-"].protected and byKey["Guild-Unknown"].protected and not byKey["Gone-Realm"].protected
  and not byKey["Guild-Realm"].protected and byKey["Guild-Realm"].current, "this guild under another realm's key is marked kept")
check(GuildOS:GuildDBLabel(byKey["Guild-"]) == "Guild (?)", "an empty realm reads as unknown, not as nothing")
check(not GuildOS:DeleteGuildDB("Guild-") and GuildOSDB["Guild-"] and not GuildOS:AskDeleteGuildDB("Guild-Unknown"),
  "and is never deleted, nor asked about")
stale = GuildOS:StaleGuildDBs(NOW)
check(#stale == 1 and stale[1] == "Gone-Realm", "the digest names only another guild's: " .. table.concat(stale, ","))
line = GuildOS:StaleGuildDBLine(NOW)
check(line and line:find("1 guild database", 1, true), "its hint counts only that one")
local keepKey, keepDb = GuildOS.guildKey, GuildOS.db
GuildOS.guildKey, GuildOS.db = nil, nil
check(GuildOS:IsProtectedGuildDB("Gone-Realm") and not GuildOS:DeleteGuildDB("Gone-Realm") and #GuildOS:StaleGuildDBs(NOW) == 0,
  "the database in use not settled yet: nothing is deleted, nothing named")
GuildOS.guildKey, GuildOS.db = keepKey, keepDb
-- A guildless character: its own realm's guildless database under another spelling is kept too, another realm's not.
GuildOSDB["_noguild-"] = { settings = {} }
GuildOSDB["_noguild-Far"] = { settings = {} }
GuildOS.guildKey = "_noguild-Realm"
GuildOSDB["_noguild-Realm"] = GuildOSDB["_noguild-Realm"] or { settings = {} }
GuildOS.db = GuildOSDB["_noguild-Realm"]
local keepIn = IsInGuild
IsInGuild = function() return false end
check(GuildOS:IsProtectedGuildDB("_noguild-") and not GuildOS:IsProtectedGuildDB("_noguild-Far")
  and not GuildOS:IsProtectedGuildDB("Guild-"), "guildless: this realm's under any spelling kept, the rest deletable")
IsInGuild = keepIn
GuildOS.guildKey, GuildOS.db = keepKey, keepDb

-- #460: the older copy of this guild ("Guild-", WoW: Forever's empty-realm day) is merged into the one in use, never
-- the other way round, and only then offered for deletion. Narrow: only what the live one lacks comes over. The pure
-- merge first.
local live = {
  members = { ["Ann-Realm"] = { name = "Ann", lastSeen = 500, rank = 2 }, ["Bob-Realm"] = { name = "Bob", lastSeen = 100, gc = "packed" } },
  firstSeen = { ["Ann-Realm"] = 400 },
  recipeIds = { ["Ann-Realm"] = { Tailoring = "packed" } },
  trials = { ["Ann-Realm"] = { start = 1 } }, trialTombs = { ["Eve-Realm"] = 900 },
  memberHistory = { ["Ann-Realm"] = { stints = { { joinAt = 100, leftAt = 300, how = "leave" } }, ranks = {} } },
  memberHistoryBase = { at = 900, m = { ["Ann-Realm"] = { r = 1 }, ["Fay-Realm"] = { r = 4 } } }, memberHistoryOut = { { k = "Ann", a = "j", t = 800 } },
  raidTracker = { sessions = { s1 = { start = 1 } }, deletedSessions = { s9 = true }, mergedSessions = { s8 = "s1" },
                  currentGroupTag = "" },
  log = { { t = 10, msg = "a" } }, settings = { welcome = "live", channels = { "General" } },
  cores = { Main = { members = {} } }, altLinks = { AltA = "Ann" }, lfgBoard = {}, guildWishlists = {}, officerNotes = {},
  banList = {}, schema = { gear = 1, recipes = 2, history = 1 }, version = "2.5.0", _opened = 900,
}
local older = {
  members = { Ann = { name = "Ann", lastSeen = 900, note = "older note" },
              Bob = { name = "Bob", lastSeen = 300, gear = { [1] = "item:1" } },
              Cid = { name = "Cid", lastSeen = 50, gear = { [1] = "item:2" } } },
  firstSeen = { Ann = 100, Cid = 40 },
  recipeIds = { Cid = { Mining = "packed" } }, recipes = { Ann = { Cooking = { "y" } } },
  trials = { Cid = { start = 2 }, Eve = { start = 3 } },
  memberHistory = { Ann = { stints = { { joinAt = 100, joinEst = true } }, ranks = {} },
                    Dan = { stints = { { joinAt = 40, joinEst = true } }, ranks = {} },
                    Fay = { stints = { { joinAt = 60 } }, ranks = {} },
                    Gus = { stints = { { joinAt = 10, leftAt = 20, how = "leave" } }, ranks = {} } },
  memberHistoryBase = { at = 700, m = { Ghost = { r = 5 } } }, memberHistoryOut = { { k = "Ghost", a = "j", t = 50 } },
  modSeen = { x = 1 }, discordTold = { y = true }, sync = { rev = { a = 9 } },
  raidTracker = { sessions = { s2 = { start = 2 }, s9 = { start = 9 }, s8 = { start = 8 } } },
  log = { { t = 20, msg = "b" } }, settings = { welcome = "copy", onlyInCopy = true },
  cores = { Old = { members = {} } }, altLinks = { AltB = "Bob" }, lfgBoard = { L1 = {} }, guildWishlists = { w = {} },
  officerNotes = { Ann = { { text = "deleted note" } } }, banList = { Evil = { reason = "old ban" } },
  schema = { gear = 0 }, version = "1.30.0", _opened = 650, _openedEst = true, bank = { gold = 12 },
}
local liveDump, olderDump = dump(live), dump(older)
GuildOS.MergeGuildDBPlan(live, older)
check(dump(live) == liveDump and dump(older) == olderDump, "merge: the plan is built apart, neither side touched")
local stats = GuildOS.MergeGuildDBTables(live, older)
check(live.members["Cid-Realm"] and live.members["Cid-Realm"].lastSeen == 50 and live.members["Cid-Realm"].gear == nil
  and live.firstSeen["Cid-Realm"] == 40 and live.recipeIds["Cid-Realm"], "merge: a member live lacks comes over, without the old-shape gear")
check(live.members["Ann-Realm"].note == nil and live.members["Ann-Realm"].lastSeen == 500 and live.members["Bob-Realm"].gc == "packed"
  and live.members["Bob-Realm"].gear == nil and live.firstSeen["Ann-Realm"] == 400, "merge: a record live has is never rewritten nor gains a field")
check(live.trials["Cid-Realm"] and live.trials["Eve-Realm"] == nil, "merge: a trial live tombstoned is not brought back")
check(live.raidTracker.sessions.s2 and live.raidTracker.sessions.s9 == nil and live.raidTracker.sessions.s8 == nil
  and live.raidTracker.sessions.s1, "merge: raid nights live lacks come over; deleted or folded ones never")
check(#live.memberHistory["Ann-Realm"].stints == 1 and live.memberHistory["Ann-Realm"].stints[1].leftAt == 300,
  "merge: the history takes only the members live lacks, never mixes stints")
check(live.memberHistory["Dan-Realm"] and live.memberHistory["Dan-Realm"].stints[1].leftAt == 700 and live.memberHistory["Dan-Realm"].stints[1].leftEst
  and live.memberHistory["Dan-Realm"].stints[1].how == "gone", "merge: a member open in the copy and not on live's roster is closed where the copy last saw them")
check(live.memberHistory["Fay-Realm"].stints[1].leftAt == nil, "merge: one on live's roster stays in the guild")
check(live.memberHistory["Gus-Realm"].stints[1].leftAt == 20, "merge: a closed passage comes as it is")
check(live.bank == nil and #live.log == 1 and live.settings.onlyInCopy == nil and live.cores.Old == nil
  and live.altLinks.AltB == nil and next(live.lfgBoard) == nil and next(live.guildWishlists) == nil
  and next(live.officerNotes) == nil and next(live.banList) == nil, "merge: stores where a missing key may be a deletion or a rename stay as live has them")
check(live.memberHistoryBase.m.Ghost == nil and #live.memberHistoryOut == 1 and live.modSeen == nil and live.discordTold == nil
  and live.sync == nil, "merge: what each client keeps for itself stays out")
check(live.recipes == nil and live.schema.gear == 1 and live.schema.recipes == 2 and live.schema.history == 1
  and live.version == "2.5.0" and live._opened == 900 and live._openedEst == nil,
  "merge: no old-shape recipes, schema never lowered, bookkeeping skipped")
check(GuildOS.Backup == nil or GuildOS.Backup.Replaced == nil or GuildOS.Backup.Replaced(live) == nil,
  "merge: the live one is not in an old shape afterwards (its backup slot is not taken again)")
check(dump(older) == olderDump, "merge: the copy itself is left as it was")
check(stats.keys > 0 and stats.entries == 1, "merge: counted")
local again = dump(live)
GuildOS.MergeGuildDBTables(live, older)
check(dump(live) == again, "merge: a second run adds nothing")
-- WoW: Forever's copy was written the day the realm was empty: its "Ana" is live's "Ana-Realm". Rekeyed first, so a
-- member live has is never added again (not as a former member, not a second trial or sighting), and a key of the
-- copy that is two of live's spellings adds nothing either.
do
  local keepAnni = GuildOS.Client.isAnniversary
  GuildOS.Client.isAnniversary = false
  local lv = { memberHistory = { ["Ana-Realm"] = { stints = { { joinAt = 100 } }, ranks = {} } },
    memberHistoryBase = { at = 900, m = { ["Ana-Realm"] = { r = 3 } } }, firstSeen = { ["Ana-Realm"] = 100 },
    trials = { ["Ana-Realm"] = { status = "trial", startDate = 100 } }, members = { ["Ana-Realm"] = { name = "Ana" } },
    recipeIds = { ["Ana-Realm"] = { x = "p" } }, trialTombs = { ["Zed-Realm"] = 1 } }
  local cp = { _opened = 500, memberHistory = { Ana = { stints = { { joinAt = 100, joinEst = true } }, ranks = {} },
                                                ["Bea-"] = { stints = { { joinAt = 50 } }, ranks = {} } },
    memberHistoryBase = { at = 500, m = { Ana = { r = 3 } } }, firstSeen = { Ana = 90, Bea = 40 },
    trials = { Ana = { status = "trial", startDate = 100 }, Zed = { status = "trial" } }, members = { Ana = { name = "Ana" } },
    recipeIds = { Ana = { y = "q" } } }
  local before = dump(lv)
  GuildOS.MergeGuildDBTables(lv, cp)
  check(lv.memberHistory.Ana == nil and lv.trials.Ana == nil and lv.firstSeen.Ana == nil and lv.members.Ana == nil
    and lv.recipeIds.Ana == nil and lv.memberHistory["Ana-Realm"].stints[1].leftAt == nil and lv.firstSeen["Ana-Realm"] == 100,
    "live's Ana-Realm and the copy's Ana: nothing added for Ana, live wins")
  check(lv.trials.Zed == nil and lv.trials["Zed-Realm"] == nil, "a trial live tombstoned under its full key stays out")
  check(lv.firstSeen["Bea-Realm"] == 40 and lv.memberHistory["Bea-Realm"] and lv.memberHistory.Bea == nil,
    "a member live lacks comes over under live's own key")
  GuildOS.Client.isAnniversary = keepAnni
end

-- On the account (as WoW: Forever, where the copies are): the copy is an older copy with Merge, the Erase dialog
-- names what it erases and points to Merge; merged, the copy says so and may be deleted; opened again as the one in
-- use, it is not "merged" anymore.
local keepAnni = GuildOS.Client.isAnniversary
GuildOS.Client.isAnniversary = false
local scratch = { members = { Me = { name = "Me", lastSeen = 10 } }, schema = { gear = 1 }, _opened = NOW }
GuildOSDB["Guild-Realm"], GuildOS.db = scratch, scratch
GuildOSDB["Guild-"] = { members = { B = { name = "B", lastSeen = 5 } }, _opened = NOW - 200 * 86400 }
GuildOSDB["Guild-FarRealm"] = { members = { X = { name = "X" } }, _opened = NOW - 2 * 86400 }
byKey = {}
for _, e in ipairs(GuildOS:GuildDatabases()) do byKey[e.key] = e end
check(byKey["Guild-"].copy and not byKey["Guild-"].merged and not byKey["Guild-Realm"].copy and byKey["Guild-Unknown"].copy,
  "the empty-realm and Unknown keys are older copies")
check(not byKey["Guild-FarRealm"].copy and byKey["Guild-FarRealm"].protected and GuildOS:MergeGuildDB("Guild-FarRealm") == nil,
  "another realm's key of the same name: never a copy, never merged, still protected")
local eraseText = GuildOS:EraseGuildDataText()
check(eraseText:find("Guild (Realm), the Guild OS data in use", 1, true) and eraseText:find("Guild (?)", 1, true)
  and eraseText:find("Merge", 1, true), "Erase names the database in use and its size, and points to Merge: " .. eraseText)
shown = nil
GuildOS:AskEraseGuildData()
check(shown and shown.which == "GUILDOS_ERASE_GUILD" and shown.text == eraseText, "the Erase dialog shows that text")
shown = nil
check(not GuildOS:AskMergeGuildDB("Guild-Realm") and shown == nil, "no Merge of the one in use into itself")
check(not GuildOS:AskMergeGuildDB("Recent-Other-Realm") and GuildOS:MergeGuildDB("Recent-Other-Realm") == nil,
  "no Merge of another guild's")
local reloads = 0
local keepReload = ReloadUI
ReloadUI = function() reloads = reloads + 1 end
check(GuildOS:AskMergeGuildDB("Guild-") and shown and shown.which == "GUILDOS_MERGE_GUILD_DB"
  and shown.text == "Guild (?)" and scratch.members["B-Realm"] == nil, "Merge asks first; nothing merged yet")
check(GuildOS.Dialogs.GUILDOS_MERGE_GUILD_DB.text:find("Nothing is removed", 1, true)
  and GuildOS.Dialogs.GUILDOS_MERGE_GUILD_DB.text:find("this copy has and the data in use lacks", 1, true),
  "the dialog says only what the copy has and live lacks is added, and nothing is removed")
GuildOS.Dialogs.GUILDOS_MERGE_GUILD_DB.OnAccept({ data = shown.data })
check(scratch.members["B-Realm"] and scratch.members.B == nil and scratch.members.Me and reloads == 1, "confirmed, merged into the one in use, and reloaded")
check(GuildOSDB["Guild-"]._mergedInto == "Guild-Realm" and GuildOSDB["Guild-"]._mergedAt and GuildOSDB["Guild-Realm"] == scratch,
  "the copy is stamped as merged; the one in use stays")
-- An error while merging changes nothing and is said.
local keepPlan = GuildOS.MergeGuildDBPlan
GuildOS.MergeGuildDBPlan = function() error("boom") end
local beforeFail = dump(scratch)
printed = {}
check(GuildOS:MergeGuildDB("Guild-Unknown") == nil and dump(scratch) == beforeFail and GuildOSDB["Guild-Unknown"]._mergedInto == nil
  and table.concat(printed, "\n"):find("nothing was changed", 1, true), "a merge that fails changes nothing, and says so")
GuildOS.MergeGuildDBPlan = keepPlan
GuildOSDB["Guild-Unknown"] = { members = {}, _opened = NOW - 200 * 86400 }
ReloadUI = keepReload
byKey = {}
for _, e in ipairs(GuildOS:GuildDatabases()) do byKey[e.key] = e end
check(byKey["Guild-"].merged and not byKey["Guild-"].protected and not byKey["Guild-"].copy
  and byKey["Guild-Unknown"].protected, "merged: safe to delete; another unmerged copy still kept")
check(not GuildOS:EraseGuildDataText():find("Guild (?)", 1, true), "Erase no longer points to a merged copy")
GuildOSDB["Guild-FarRealm"]._mergedInto = "Guild-Realm"   -- stamped by an earlier version
check(GuildOS:IsProtectedGuildDB("Guild-FarRealm"), "a stamp on another realm's key never unprotects it")
check(GuildOS:DeleteGuildDB("Guild-") and GuildOSDB["Guild-"] == nil and GuildOSDB["Guild-Realm"] == scratch,
  "the merged copy can be deleted; the one in use stays")
scratch._mergedInto, scratch._mergedAt = "Other-Realm", 1
GuildOS:StampGuildDBs(NOW)
check(scratch._mergedInto == nil and scratch._mergedAt == nil, "opened as the one in use, it is no longer marked merged")
-- TBC Anniversary and retail: the same name on another key is another guild, never a copy.
GuildOS.Client.isAnniversary = true
GuildOSDB["Guild-"] = { members = {}, _opened = NOW }
check(not GuildOS:IsMergeableCopy("Guild-") and not GuildOS:AskMergeGuildDB("Guild-") and GuildOS:IsProtectedGuildDB("Guild-"),
  "Anniversary: no copy, no Merge, still protected")
GuildOS.Client.isAnniversary = keepAnni
GuildOSDB["Guild-FarRealm"] = nil
GuildOSDB["Guild-Realm"], GuildOS.db = keepDb, keepDb
for _, k in ipairs({ "Guild-", "Guild-Unknown", "Gone-Realm", "_noguild-", "_noguild-Far" }) do GuildOSDB[k] = nil end
GuildOSDB._staleDbTold = nil

check(GuildOS.EstimateBytes({ a = "xy", [1] = 5, t = { b = true } }) == 4 + (1 + 7 + 2 + 4) + (10 + 10) + (1 + 7) + 4 + (1 + 7 + 6),
  "the size estimate counts keys, values and their punctuation")

-- ── 5. /gos debug mem ───────────────────────────────────────────────────
printed = {}
GuildOS:PrintCompactSizes(db)
local out = table.concat(printed, "\n")
check(out:find("Recipes (compact):", 1, true) and out:find("gear compact on", 1, true) and out:find("Member history:", 1, true),
  "/gos debug mem prints the compact stores")

-- ── 6. The previous version's data, kept at the upgrade (release safety S2) ──
-- A database an older version saved (the recipes in db.recipes, gear tables, a history over the ceiling): right
-- before the first conversion what it replaces is kept, by reference, in one slot per guild at the account's root;
-- one line says so; the conversion then runs as before and the slot keeps the old shapes; a database already
-- compact keeps nothing; the slot goes after 7 days, or at /gos backup forget; /gos backup previous hands it over as
-- a backup string an older version restores, in the old shape.
dofile(ADDON .. "/Modules/Backup.lua")
local BK = GuildOS.Backup
date = date or os.date
local oldGear = { [1] = { id = 28770, name = "Crown", quality = 4, ilvl = 120, gems = {} } }
local hist = {}
for i = 1, MH.MAX_KEYS + 20 do hist["P" .. i .. "-Realm"] = { left = { { at = 1 } } } end
local old = { members = { [ME] = { gear = oldGear, lastUpdate = 1 }, [BOB] = { gc = { [1] = "1:::::4\tRing" } } },
  recipes = copy(LEGACY), memberHistory = hist, settings = {} }
GuildOSDB["Old-Realm"] = old
local said = {}
local keepPrint = GuildOS.Print
GuildOS.Print = function(_, m) said[#said + 1] = tostring(m) end
local T0 = 1800000000
check(BK:KeepBeforeUpgrade(old, "Old-Realm", T0), "an older version's database: its old shapes are kept before converting")
check(said[1] == "Guild OS updated its saved data format. A backup was kept: /gos backup to manage it.", "and one line says so")
local slot = GuildOSDB._prevVersion["Old-Realm"]
check(slot.recipes == old.recipes and slot.gear[ME] == oldGear and slot.gear[BOB] == nil and slot.at == T0,
  "by reference: the old recipe lists and each old gear table, nothing copied")
local n = 0
for _ in pairs(slot.history) do n = n + 1 end
check(n == MH.MAX_KEYS + 20 and slot.history ~= old.memberHistory, "the whole history the conversion trims")
-- The conversions, as the modules run them at load.
RT.MigrateDB(old, {})
GuildOS.Gear.MigrateDB(old)
MH.MigrateDB(old)
check(old.recipes == nil and old.members[ME].gear == nil and type(old.members[ME].gc) == "table",
  "the conversion runs as before")
check(slot.recipes[ME] and slot.recipes[ME].Leatherworking and slot.gear[ME][1].id == 28770, "and the slot keeps the old shapes")
said = {}
check(not BK:KeepBeforeUpgrade(old, "Old-Realm", T0 + 60) and #said == 0 and GuildOSDB._prevVersion["Old-Realm"] == slot,
  "converted already: nothing kept again, nothing said, the slot as it was")
check(not BK:KeepBeforeUpgrade({ recipes = { y = {} }, members = {} }, "Old-Realm", T0 + 120)
  and GuildOSDB._prevVersion["Old-Realm"] == slot and #said == 0,
  "an old shape again within the slot's days (a merge, a downgrade): the slot is never overwritten (#460)")
check(not BK:KeepBeforeUpgrade({ members = {}, settings = {} }, "New-Realm", T0) and GuildOSDB._prevVersion["New-Realm"] == nil,
  "a new, empty database keeps nothing")
-- The string an older version's /gos restore takes: today's data with the old shapes back, the live rows untouched.
local keepKey2 = GuildOS.guildKey
GuildOS.guildKey = "Old-Realm"
local back = BK:PreviousDB()
check(back.recipes == slot.recipes and back.members[ME].gear == oldGear and back.members[ME].gc == nil
  and old.members[ME].gc ~= nil and old.members[ME].gear == nil, "the previous version's database, the live one unchanged")
local str = BK:PreviousString()
local decoded = str and BK:Decode(str)
check(decoded and decoded.recipes and decoded.members[ME].gear and decoded.members[ME].gear[1].id == 28770,
  "/gos backup previous: a backup string with the old shapes")
-- /gos backup says where it is and until when; forget deletes it.
said = {}
local exported
local keepExport = GuildOS.ShowExportPopup
GuildOS.ShowExportPopup = function(_, title, text) exported = { title, text } end
BK:Command("")
check(exported and said[#said] and said[#said]:find("/gos backup previous", 1, true), "/gos backup: the backup, and the kept one said")
BK:Command("previous")
check(exported[1] == "Guild OS Backup (previous version)" and exported[2] == str, "/gos backup previous shows its string")
-- Seven days on, it goes by itself; never cumulative: one slot per guild.
check(BK:PrunePrevious(T0 + 6 * 86400) == 0 and BK:Previous(), "six days on: still kept")
check(BK:PrunePrevious(T0 + 7 * 86400) == 1 and BK:Previous() == nil and GuildOSDB._prevVersion == nil, "seven days on: gone")
check(BK:KeepBeforeUpgrade({ recipes = { x = {} }, members = {} }, "Old-Realm", T0) and BK:ForgetPrevious()
  and GuildOSDB._prevVersion == nil, "/gos backup forget deletes it")
local cmd = assert(io.open(ADDON .. "/Core/Core.lua", "rb")):read("*a")
local at1, at2 = cmd:find("Backup.KeepBeforeUpgrade", 1, true), cmd:find("self.db = guildDB", 1, true)
check(at1 and at2 and at1 < at2, "ResolveGuildDB keeps it before the database is handed to the modules")
GuildOS.guildKey, GuildOS.Print, GuildOS.ShowExportPopup = keepKey2, keepPrint, keepExport
GuildOSDB["Old-Realm"] = nil

print("memory-compact: " .. checks .. " checks passed")
