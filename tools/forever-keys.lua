-- One key per member on WoW: Forever, whatever realm the sender's client answers (issue #95),
-- run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Modules/CommSystem.lua,
-- Modules/DataCollector.lua and Modules/PugInspector.lua.
--
-- Forever has no realms that set players apart: a name is unique in its region, and the guild
-- roster gives none. Yet GetRealmName() answers a name, and not the same one for everybody in a
-- guild: on the beta, "Classic Beta PvE" for one member and "Classic Beta PvE 2" for another.
-- The roster keyed a member with this client's realm and a broadcast with the sender's, so a
-- guildmate's data never met their roster line: "Player does not have Guild OS installed".
--
--   luajit -e 'ADDON="."' tools/forever-keys.lua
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

local MY_REALM = "Classic Beta PvE 2"
local ROSTER = { "Chehul Costa", "Cherry Arrow" }      -- Forever's roster: names, no realm

local function load(game)
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  function CreateFrame()
    local f = {}
    function f:RegisterEvent() end
    function f:SetScript() end
    return f
  end
  function hooksecurefunc() end
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
    function UnitFullName() return "Chehul", "Costa" end
    C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
  else
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
    function UnitName() return "Chehul" end
  end
  function GetRealmName() return MY_REALM end
  function GetNormalizedRealmName() return (MY_REALM:gsub("%s", "")) end
  function GetServerTime() return 1791000000 end
  function GetTime() return 1 end
  time = os.time
  function IsInGuild() return true end
  function GetNumGuildMembers() return #ROSTER end
  function GetGuildRosterInfo(i) if ROSTER[i] then return ROSTER[i], "Member", 5, 30, "Hunter", "", "", "", true, 0, "HUNTER" end end
  C_Timer = { After = function() end, NewTicker = function() end }
  Enum = { SendAddonMessageResult = {} }
  local registry = {}
  LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
    GetLibrary = function(_, n) return registry[n] end },
    { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
  local store = {}
  LibStub("GuildOS-LibSerialize").Serialize = function(_, t) store[#store + 1] = t; return tostring(#store) end
  LibStub("GuildOS-LibSerialize").Deserialize = function(_, s) return store[tonumber(s)] ~= nil, store[tonumber(s)] end
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  dofile(ADDON .. "/Modules/CommSystem.lua")
  dofile(ADDON .. "/Modules/DataCollector.lua")
  dofile(ADDON .. "/Modules/PugInspector.lua")
  GuildOS.db = { members = {}, settings = {} }
  return function(t) return LibStub("GuildOS-LibSerialize"):Serialize(t) end
end

-- The roster frame's own key for a roster line (UI/RosterFrame.lua BuildMemberList).
local function rosterKey(name)
  local displayName = name:match("^([^-]+)") or name
  local realm = name:match("-(.+)$") or GetRealmName()
  return GuildOS:GetPlayerKey(displayName, realm)
end

-- ── 1. Forever: the sender's realm does not split a member ──────────────
local ser = load("forever")
local expected = "Cherry Arrow-" .. MY_REALM
check(rosterKey("Cherry Arrow") == expected, "forever: the roster line's key carries this client's realm")
check(GuildOS:GetPlayerKey("Cherry Arrow", "Classic Beta PvE") == expected,
  "forever: a realm from elsewhere does not change the key")
check(GuildOS:GetPlayerKey("Cherry Arrow", "ClassicBetaPvE") == expected, "forever: nor does a normalized one")

-- A broadcast from a guildmate whose client answers another realm, sent the way 0.59.3 sends it.
GuildOS.CommSystem:HandleBroadcast("Cherry Arrow-ClassicBetaPvE",
  ser({ name = "Cherry Arrow", realm = "Classic Beta PvE", class = "HUNTER", level = 21, avgIlvl = 18,
        lastUpdate = 1790991824, addonVersion = "0.59.3" }))
local got = GuildOS.db.members[rosterKey("Cherry Arrow")]
check(got and got.avgIlvl == 18 and got.addonVersion == "0.59.3",
  "forever: her data lands on her roster line, so the roster sees Guild OS and her item level")
check(GuildOS.db.members["Cherry Arrow-Classic Beta PvE"] == nil, "forever: and not under a key the roster never asks")
-- A version ahead of this client's is not an outdated one (issue #170).
function strsplit(_, s) return s:match("^(%d+)%.(%d+)%.(%d+)$") end
local function flagged(mine)
  local was = GuildOS.VERSION
  GuildOS.VERSION = mine
  local out
  for _, r in ipairs(GuildOS.CommSystem:GetSyncHealth()) do if r.name == "Cherry Arrow" then out = r.outdated end end
  GuildOS.VERSION = was
  return out
end
check(flagged("0.59.2") == false, "forever: a member on a newer version than mine is not outdated")
check(flagged("0.59.3") == false, "forever: nor one on mine")
check(flagged("0.60.0") == true, "forever: one behind mine is")
local rows = GuildOS.CommSystem:GetSyncHealth()
local cherry
for _, r in ipairs(rows) do if r.name == "Cherry Arrow" then cherry = r end end
check(cherry and cherry.hasAddon and cherry.version == "0.59.3", "forever: the guild's sync health shows her with Guild OS 0.59.3")

-- The same with no suffix on the sender and no realm in the payload.
GuildOS.CommSystem:HandleBroadcast("Chehul Druida",
  ser({ name = "Chehul Druida", class = "DRUID", level = 10, lastUpdate = 1790000000 }))
check(GuildOS.db.members["Chehul Druida-" .. MY_REALM], "forever: a bare sender keys the same way")

-- A group member, as the group APIs name them: the same key as their roster line.
local seen
GuildOS.PugInspector:Classify("Cherry Arrow-ClassicBetaPvE", { realm = GuildOS:GetClientRealm() or "", guildShort = {},
  altLinks = {}, noteFor = function(_, _, key) seen = key end })
check(seen == expected, "forever: the group inspector keys a guildmate like the roster does")
-- A raid line's hyphen is the surname's there, never a realm's: "Bia-Souza" is "Bia Souza".
local saved = { IsInRaid, GetNumGroupMembers, GetRaidRosterInfo, UnitIsUnit }
IsInRaid, GetNumGroupMembers = function() return true end, function() return 2 end
GetRaidRosterInfo = function(i) return ({ "Bia-Souza", "Caio Reis" })[i], 0, 1, 60, "Mage", "MAGE" end
UnitIsUnit = function() return false end
local gm = GuildOS.PugInspector:_GroupMembers()
check(gm[1] and gm[1].name == "Bia Souza" and gm[1].full == "Bia Souza" and gm[2].name == "Caio Reis",
  "forever: the group inspector reads a raid line's hyphen as the surname's space")
IsInRaid, GetNumGroupMembers, GetRaidRosterInfo, UnitIsUnit = saved[1], saved[2], saved[3], saved[4]

-- The in-game self-tests that key members still pass on Forever.
local selfTests = {}
GuildOS.SelfTest = { Register = function(_, name, fn) selfTests[name] = fn end }
GuildOS.PugInspector:_RegisterTests()
local okST, why = selfTests["pug.classify_keyform"]()
check(okST, "forever: the pug inspector's key-form self-test passes (" .. tostring(why) .. ")")
GuildOS.SelfTest = nil

-- ── 2. Forever: what an earlier version stored under the sender's realm ──
load("forever")
GuildOS.db.members = {
  ["Cherry Arrow-Classic Beta PvE"]  = { name = "Cherry Arrow", class = "HUNTER", lastUpdate = 300, avgIlvl = 18 },
  ["Cherry Arrow-" .. MY_REALM]      = { name = "Cherry Arrow", class = "HUNTER", lastUpdate = 100, avgIlvl = 9 },
  ["Allyah Fon-Classic Beta PvE"]    = { name = "Allyah Fon", class = "PRIEST", lastUpdate = 50 },
  ["Old One-" .. MY_REALM]           = { name = "Old One", class = "MAGE", lastUpdate = 999 },
  ["Stale Too-Classic Beta PvE"]     = { name = "Stale Too", class = "MAGE", lastUpdate = 10, look = "kept" },
  ["Stale Too-" .. MY_REALM]         = { name = "Stale Too", class = "MAGE", lastUpdate = 20 },
  ["Tie Here-Classic Beta PvE"]      = { name = "Tie Here", class = "MAGE", lastUpdate = 5, avgIlvl = 1 },
  ["Tie Here-" .. MY_REALM]          = { name = "Tie Here", class = "MAGE", lastUpdate = 5, avgIlvl = 2 },
  ["No Stamp-Classic Beta PvE"]      = { name = "No Stamp", spec = "Holy" },
  ["No Stamp-" .. MY_REALM]          = { name = "No Stamp" },
  ["Nameless-Classic Beta PvE"]      = {},
}
GuildOS.DataCollector:Initialize()                        -- the wiring: the migration runs at start-up
local m = GuildOS.db.members
check(m["Cherry Arrow-" .. MY_REALM].lastUpdate == 300 and m["Cherry Arrow-Classic Beta PvE"] == nil,
  "forever: a newer record under another realm takes the right key, the older one goes")
check(m["Allyah Fon-" .. MY_REALM] and m["Allyah Fon-Classic Beta PvE"] == nil, "forever: one alone simply moves")
check(m["Stale Too-" .. MY_REALM].lastUpdate == 20 and m["Stale Too-Classic Beta PvE"] == nil,
  "forever: an older one under another realm never overwrites a newer one")
check(m["Stale Too-" .. MY_REALM].look == "kept", "forever: but what only the older one knew is kept")
check(m["Tie Here-" .. MY_REALM].avgIlvl == 2, "forever: a tie keeps the record already on the right key")
check(m["No Stamp-" .. MY_REALM] and m["No Stamp-" .. MY_REALM].spec == "Holy" and m["No Stamp-Classic Beta PvE"] == nil,
  "forever: records with no timestamp move without raising")
check(m["Nameless-Classic Beta PvE"] ~= nil, "forever: a record with no name is left where it is")
GuildOS:RekeyMembersToThisRealm()
check(m["Stale Too-" .. MY_REALM].lastUpdate == 20, "forever: running again changes nothing")
check(m["Old One-" .. MY_REALM].lastUpdate == 999, "forever: a record already right is left alone")
local n = 0
for _ in pairs(m) do n = n + 1 end
check(n == 7, "forever: nobody is counted twice afterwards")

-- ── 3. Anniversary: realms are real, and keys keep their bytes ──────────
load("anniversary")
check(GuildOS:GetPlayerKey("Bob", "Spineshatter") == "Bob-Spineshatter", "anniversary: another realm still keys apart")
check(GuildOS:GetPlayerKey("Bob") == "Bob-" .. MY_REALM, "anniversary: no realm is this client's, as before")
GuildOS.db.members = { ["Bob-Spineshatter"] = { name = "Bob", class = "MAGE", lastUpdate = 1 } }
GuildOS:RekeyMembersToThisRealm()
check(GuildOS.db.members["Bob-Spineshatter"] ~= nil, "anniversary: the rekey leaves another realm's member where it is")

-- ── 4. Forever: the client answers no realm (issue #394) ────────────────
-- Since the client's patch of 2026-11-21, GetRealmName() answers "" all session. Every key saved
-- before carries the realm it answered then: the guild's db, each member, the guild the site knows.
local OLD = "CAMWOW US2 Realm 5 PvE"
local function noRealm(chars)
  load("forever")
  function GetRealmName() return "" end
  function GetNormalizedRealmName() return "" end
  function GetGuildInfo() return "Filhos da Horda" end
  function UnitClass() return "Shaman", "SHAMAN" end
  function UnitLevel() return 45 end
  GuildOSDB = { _dbVersion = 2, accountChars = chars, ["Filhos da Horda-" .. OLD] = { settings = { onboarded = true },
    mapPeers = { x = {} }, guildMapPrefs = { shareExact = true },
    alliance = { tag = "br-core", guilds = {}, blocked = { H = true } }, allianceData = { G = {} }, allianceBoard = { {} },
    allianceLinkBlocked = { G = true }, allianceLink = { line = "GOS=NUCLEO:Kx7Pq2Lm9Z", rev = 3 } } }
  GuildOS.db, GuildOS.guildKey = nil, nil
end

noRealm({
  ["Chehul Costa-" .. OLD]    = { name = "Chehul Costa", realm = OLD, ts = 100 },
  ["Chehul Costa-Beta Realm"] = { name = "Chehul Costa", realm = "Beta Realm", ts = 40 },  -- an older realm
  ["Chehul Costa"]            = { name = "Chehul Costa", realm = "", ts = 200 },   -- written after the patch
  ["Old Alt-Other Realm"]     = { name = "Old Alt", realm = "Other Realm", ts = 50 },
})
check(GuildOS:GetPlayerKey("Cherry Arrow") == "Cherry Arrow-" .. OLD, "no realm: a member keys on the realm this character had")
check(GuildOS:ResolveGuildDB() and GuildOS.guildKey == "Filhos da Horda-" .. OLD and GuildOS.db.settings.onboarded,
  "no realm: the guild's db is the one saved before, with what it held")
check(type(GuildOS.db.guildMapPrefs) == "table" and GuildOS.db.guildMapPrefs.shareExact == true,
  "#449: the guild map is back, and its saved preferences are no longer deleted at startup")
check(GuildOS.db.alliance == nil and GuildOS.db.allianceData == nil and GuildOS.db.allianceBoard == nil,
  "#448: the ambassador pact's saved data is deleted at startup")
check(GuildOS.db.allianceLinkBlocked and GuildOS.db.allianceLinkBlocked.G == true and GuildOS.db.allianceLinkBlocked.H == true,
  "review A: the guilds blocked here stay blocked, the old pact's own list joining them")
check(GuildOS.db.allianceLeaveChannel == "GOSBRCORE" and GuildOS.db.allianceLink.line == "GOS=NUCLEO:Kx7Pq2Lm9Z",
  "#448: the old pact's channel is kept to be left once, and the alliance code stays")
dofile(ADDON .. "/Modules/AltAutoDetect.lua")
GuildOS.AltAutoDetect:RecordSelf()
local chars = GuildOSDB.accountChars
check(chars["Chehul Costa-" .. OLD].realm == OLD and chars["Chehul Costa-" .. OLD].ts == 1791000000,
  "no realm: recording this character keeps the realm it had")
dofile(ADDON .. "/Modules/CraftOrders.lua")
check(GuildOS.CraftOrders.NameOf("Cherry Arrow-" .. OLD) == "Cherry Arrow", "no realm: a craft order whispers the name alone")

noRealm(chars)
check(GuildOS:GetPlayerKey("Cherry Arrow") == "Cherry Arrow-" .. OLD, "no realm: the next session still has the realm")

noRealm({ ["Alt One-" .. OLD] = { name = "Alt One", realm = OLD }, ["Alt Two-" .. OLD] = { name = "Alt Two", realm = OLD } })
check(GuildOS:GetPlayerKey("Cherry Arrow") == "Cherry Arrow-" .. OLD, "no realm: a character never recorded takes the account's realm")

noRealm({ ["Alt One-" .. OLD] = { name = "Alt One", realm = OLD }, ["Alt Two-Other"] = { name = "Alt Two", realm = "Other" } })
check(GuildOS:GetPlayerKey("Cherry Arrow") == "Cherry Arrow", "no realm: with the account on two realms, none is guessed")

noRealm(nil)
check(GuildOS:GetPlayerKey("Cherry Arrow") == "Cherry Arrow", "no realm: an account with no realm saved keys as the client does")
check(GuildOS:ResolveGuildDB() and GuildOS.guildKey == "Filhos da Horda-", "no realm: and keeps the db it has")

-- Realms are real on Anniversary (and retail): a remembered one never stands in there.
load("anniversary")
function GetRealmName() return "" end
function GetNormalizedRealmName() return "" end
GuildOSDB = { accountChars = { ["Alt One-" .. OLD] = { name = "Alt One", realm = OLD } } }
check(GuildOS:RealmName() == "" and GuildOS:GetPlayerKey("Bob") == "Bob", "anniversary: an empty realm is not filled from memory")

print(("forever-keys: %d checks passed"):format(checks))
