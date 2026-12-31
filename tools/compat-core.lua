-- Version-sensitive calls go through Core/Compat.lua (issue #10), run against the real
-- Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Modules/DataCollector.lua, Modules/SpecChecker.lua,
-- Modules/CommSystem.lua, Modules/LootMaster.lua, Modules/ConsumableChecker.lua,
-- Modules/CompanionExport.lua and tools/compat-guard.lua, under a stubbed TBC Anniversary client.
--
-- The loop that matters on beta day one (the roster, your own character, sync with the other
-- officers) called these APIs directly. One missing talent or profession function stopped
-- collection, and with it the broadcast and the companion export; sends ignored their result,
-- so a chat lockdown dropped sync without a trace. This proves each wrapper with the namespaced
-- API, the old global and neither; that collection completes with those fields absent and the
-- other officers follow; that sends hold, retry or record by result; and that the guard CI runs
-- finds these APIs reached by name outside Compat.
--
-- Section 10 is the tooltip (issue #19), the other half of the same problem: the retail client
-- replaced the OnTooltipSet* scripts with one registration per data type, for every tooltip at
-- once, so it proves the hook on each client, the tooltip arriving as the callback's first
-- argument, the caller's own tooltips being the only ones answered, and a miss that is the client
-- being itself staying out of the start-up list while a real one does not.
--
--   luajit -e 'ADDON="."' tools/compat-core.lua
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

-- ── The client ──────────────────────────────────────────────────────────
local frames, timers = {}, {}
local HOOD = "|cffa335ee|Hitem:30107:2999:0:0:0:0:0:0:70|h[Hood]|h|r"
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
SlashCmdList = {}
function CreateFrame()
  local f = { scripts = {}, events = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:SetScript(k, fn) self.scripts[k] = fn end
  frames[#frames + 1] = f
  return f
end
function GetServerTime() return 1757800000 end
local clock = 1000
function GetTime() return clock end
function time() return 1757800000 end
function IsInGuild() return true end
function IsInRaid() return true end
function IsInGroup() return true end
function hooksecurefunc() end
function debugstack() return "" end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetBuildInfo() return "2.5.6", "1", "", 20506 end
function UnitName(unit)
  if unit == "player" then return "Ana" end
  if unit == "raid1" or unit == "NPC" then return "Bob" end
end
function GetUnitName() return nil end
function GetRealmName() return "Firemaw" end
function UnitClass() return "Priest", "PRIEST" end
function UnitLevel() return 70 end
function UnitRace() return "Human", "Human" end
function UnitSex() return 3 end
function GetNumGroupMembers() return 1 end
function UnitExists(unit) return unit == "raid1" end
function UnitIsConnected() return true end
function CanInspect() return true end
function NotifyInspect() end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function strsplit(sep, s)
  local out, from = {}, 1
  while true do
    local i = s:find(sep, from, true)
    if not i then out[#out + 1] = s:sub(from); break end
    out[#out + 1] = s:sub(from, i - 1)
    from = i + 1
  end
  return unpack(out)
end
tinsert, strlower = table.insert, string.lower
C_Timer = { After = function(d, fn) timers[#timers + 1] = { d, fn, GetTime() } end }
-- Read once when Compat.lua loads. Codes other than the fallbacks, so the names are proven to be read.
Enum = { SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 13, ChannelThrottle = 18, GeneralError = 9,
                                    AddOnMessageLockdown = 21 } }
local registry = {}
LibStub = setmetatable({
  NewLibrary = function(_, name) registry[name] = registry[name] or {}; return registry[name] end,
  GetLibrary = function(_, name) return registry[name] end,
}, { __call = function(_, name) registry[name] = registry[name] or {}; return registry[name] end })
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }

dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
-- Resistances: the resistance scan runs where its module is (issue #184).
for _, m in ipairs({ "DataCollector", "SpecChecker", "CommSystem", "LootMaster", "LootHandover", "ConsumableChecker", "CompanionExport",
                     "Resistances" }) do
  dofile(ADDON .. "/Modules/" .. m .. ".lua")
end
local Compat = GuildOS.Compat
local errors = {}
GuildOS.RecordError = function(_, msg) errors[#errors + 1] = msg end
GuildOS.PREFIX = GuildOS.PREFIX or "GuildOS"
GuildOS.db = { members = {}, settings = { companion = true }, raidTracker = { sessions = {} },
              consumableChecks = { lastResults = {} } }
GuildOS.SlotIDs = { { id = 1, name = "HeadSlot" }, { id = 5, name = "ChestSlot" } }

-- ── 1. Wrappers: namespaced API, old global, neither ────────────────────
C_Item = { GetItemInfo = function(i) return "ns:" .. i, "nslink", 4, 110 end }
GetItemInfo = function(i) return "g:" .. i, "glink", 3, 100 end
local n, l, q, lvl = Compat.GetItemInfo(7)
check(n == "ns:7" and l == "nslink" and q == 4 and lvl == 110, "GetItemInfo prefers C_Item and passes every return through")
C_Item = nil
n, l, q = Compat.GetItemInfo(7)
check(n == "g:7" and l == "glink" and q == 3, "without C_Item it uses the global")
GetItemInfo = nil
check(select("#", Compat.GetItemInfo(7)) == 0, "with neither it returns nothing and does not raise")

C_Spell = {
  GetSpellInfo = function(id) return { name = "Flask", iconID = 99, castTime = 0, minRange = 1, maxRange = 5, spellID = id } end,
  GetSpellTexture = function() return 1234 end,
}
GetSpellInfo = function() return "global", "Rank 1", 1 end
GetSpellTexture = function() return 5678 end
local sn, rank, icon, cast, minR, maxR, sid = Compat.GetSpellInfo(28521)
check(sn == "Flask" and rank == nil and icon == 99 and cast == 0 and minR == 1 and maxR == 5 and sid == 28521,
      "GetSpellInfo maps C_Spell's table to the global's order")
check(Compat.GetSpellTexture(1) == 1234, "GetSpellTexture prefers C_Spell")
C_Spell.GetSpellInfo = function() return nil end
check(Compat.GetSpellInfo(1) == nil, "an unknown spell from C_Spell gives nil")
C_Spell = nil
check(Compat.GetSpellInfo(1) == "global" and Compat.GetSpellTexture(1) == 5678, "without C_Spell both use the globals")
GetSpellInfo, GetSpellTexture = nil, nil
check(Compat.GetSpellInfo(1) == nil and Compat.GetSpellTexture(1) == nil, "with neither both give nil")

C_UnitAuras = { GetBuffDataByIndex = function(_, i)
  if i > 1 then return nil end
  return { name = "Well Fed", icon = 7, applications = 3, dispelName = "Magic", duration = 900, expirationTime = 1000,
           sourceUnit = "player", isStealable = false, nameplateShowPersonal = false, spellId = 33254 }
end }
UnitBuff = function() return "global buff" end
local aura = { Compat.UnitBuff("player", 1) }
check(aura[1] == "Well Fed" and aura[2] == 7 and aura[3] == 3 and aura[4] == "Magic" and aura[5] == 900
      and aura[6] == 1000 and aura[7] == "player" and aura[10] == 33254,
      "UnitBuff maps C_UnitAuras' aura data to UnitBuff's order, every position through spellId tenth")
check(Compat.UnitBuff("player", 2) == nil, "past the last aura it gives nil")
C_UnitAuras = nil
check(Compat.UnitBuff("player", 1) == "global buff", "without C_UnitAuras it uses the global")
UnitBuff = nil
check(Compat.UnitBuff("player", 1) == nil, "with neither it gives nil")

local used = {}
C_Container = {
  GetContainerNumSlots = function() return 16 end,
  GetContainerItemLink = function(b, s) return "nslink" .. b .. s end,
  GetContainerItemInfo = function() return { itemID = 30107, hyperlink = "x" } end,
  UseContainerItem = function(b, s) used[#used + 1] = "ns" .. b .. s end,
}
GetContainerNumSlots = function() return 12 end
GetContainerItemLink = function() return "glink" end
GetContainerItemInfo = function() return 111, 2, false, 4, false, false, "|Hitem:30107:|h" end
UseContainerItem = function(b, s) used[#used + 1] = "g" .. b .. s end
check(Compat.GetContainerNumSlots(0) == 16 and Compat.GetContainerItemLink(1, 2) == "nslink12"
      and Compat.GetContainerItemInfo(0, 1).itemID == 30107, "bag calls prefer C_Container")
Compat.UseContainerItem(0, 3)
check(used[1] == "ns03", "UseContainerItem prefers C_Container")
C_Container = nil
local info = Compat.GetContainerItemInfo(0, 1)
check(Compat.GetContainerNumSlots(0) == 12 and Compat.GetContainerItemLink(1, 2) == "glink"
      and info.itemID == 30107 and info.hyperlink == "|Hitem:30107:|h" and info.stackCount == 2 and info.quality == 4,
      "without C_Container they use the globals, and item info becomes the namespaced table")
Compat.UseContainerItem(0, 4)
check(used[2] == "g04", "UseContainerItem falls back to the global")
GetContainerItemInfo = function() return nil end
check(Compat.GetContainerItemInfo(0, 9) == nil, "an empty slot gives nil")
GetContainerNumSlots, GetContainerItemLink, GetContainerItemInfo, UseContainerItem = nil, nil, nil, nil
check(Compat.GetContainerNumSlots(0) == 0 and Compat.GetContainerItemLink(0, 1) == nil
      and Compat.GetContainerItemInfo(0, 1) == nil and Compat.UseContainerItem(0, 1) == nil,
      "with neither, a bag has no slots and nothing raises")

local tabArgs, talentInspect
GetNumTalentTabs = function(...) tabArgs = select("#", ...); return 3 end
GetNumTalents = function(tab, inspect) talentInspect = inspect; return tab * 10 end
GetTalentInfo = function(tab, i, inspect) return "t" .. tab .. i .. tostring(inspect), "icon", 1, 2, 5, 5 end
GetNumSkillLines = function() return 2 end
GetSkillLineInfo = function(i) return "Skill" .. i, false, nil, 300 end
check(Compat.GetNumTalentTabs() == 3 and tabArgs == 0, "own talent tabs call the global with no argument, as before")
check(Compat.GetNumTalentTabs(true) == 3 and tabArgs == 1, "inspect passes its flag")
check(Compat.GetNumTalents(2, true) == 20 and talentInspect == true and Compat.GetTalentInfo(1, 4, true) == "t14true",
      "GetNumTalents and GetTalentInfo pass the inspect flag through")
check(Compat.GetNumSkillLines() == 2 and select(4, Compat.GetSkillLineInfo(1)) == 300, "skill-line calls pass through")
GetNumTalentTabs, GetNumTalents, GetTalentInfo, GetNumSkillLines, GetSkillLineInfo = nil, nil, nil, nil, nil
local tabs, why = Compat.GetNumTalentTabs()
check(tabs == nil and why == "no-api", "no talent API: nil, no-api")
check(select(2, Compat.GetNumTalents(1)) == "no-api" and Compat.GetTalentInfo(1, 1) == nil, "the other talent calls too")
check(select(2, Compat.GetNumSkillLines()) == "no-api" and Compat.GetSkillLineInfo(1) == nil, "no skill-line API: nil, no-api")

local registered = {}
C_ChatInfo = { RegisterAddonMessagePrefix = function(p) registered[#registered + 1] = "ns:" .. p; return true end }
RegisterAddonMessagePrefix = function(p) registered[#registered + 1] = "g:" .. p; return true end
Compat.RegisterAddonPrefix("GuildOS")
C_ChatInfo = {}
Compat.RegisterAddonPrefix("GuildOSLM")
RegisterAddonMessagePrefix = nil
Compat.RegisterAddonPrefix("x")
check(registered[1] == "ns:GuildOS" and registered[2] == "g:GuildOSLM" and #registered == 2,
      "the addon prefix registers through C_ChatInfo, else the old global, else not at all")
local roster = {}
C_GuildInfo = { GuildRoster = function() roster[#roster + 1] = "ns" end }
GuildRoster = function() roster[#roster + 1] = "g" end
Compat.GuildRoster(); C_GuildInfo = nil; Compat.GuildRoster(); GuildRoster = nil; Compat.GuildRoster()
check(roster[1] == "ns" and roster[2] == "g" and #roster == 2, "the roster request prefers C_GuildInfo")
check(Compat.NewTimer == nil, "the NewTimer shim nobody called is gone")

-- ── 2. Sends: held, retried or recorded by result ───────────────────────
local sent, LOCK = {}, false
local ctl = { SendAddonMessage = function(_, prio, prefix, text, chattype, target, queue, cb)
  sent[#sent + 1] = { prio = prio, prefix = prefix, text = text, chattype = chattype, target = target, queue = queue, cb = cb }
end }
ChatThrottleLib = ctl
C_ChatInfo = { InChatMessagingLockdown = function() return LOCK end }
local function last() return sent[#sent] end
local function runPolls()
  for _, t in ipairs(timers) do if t[1] == Compat.HELD_POLL then t[2]() end end
end

Compat.SendAddonMessage("GuildOS", "a", "GUILD")
check(#sent == 1 and last().prio == "BULK" and last().prefix == "GuildOS" and last().chattype == "GUILD",
      "a send goes through ChatThrottleLib, BULK by default")
last().cb(nil, true, 0)
check(#Compat._held == 0 and #errors == 0 and #timers == 0, "success: nothing held, retried or recorded")

Compat.SendAddonMessage("GuildOS", "b", "GUILD")
last().cb(nil, false, 21)
check(#Compat._held == 1 and Compat._held[1].text == "b", "a lockdown result holds the message")
Compat.SendAddonMessage("GuildOS", "c", "GUILD")
check(#sent == 2 and #Compat._held == 2, "later sends wait behind a held one, so the order stays")

local flusher
for _, f in ipairs(frames) do if f.events.PLAYER_REGEN_ENABLED and f.events.ZONE_CHANGED_NEW_AREA then flusher = f end end
check(flusher and flusher.scripts.OnEvent, "the flush listens for combat ending and zone changes")
LOCK = true
flusher.scripts.OnEvent(flusher, "PLAYER_REGEN_ENABLED")
check(#sent == 2 and #Compat._held == 2, "nothing goes out while the lockdown lasts")
LOCK = false
flusher.scripts.OnEvent(flusher, "PLAYER_REGEN_ENABLED")
check(#sent == 4 and sent[3].text == "b" and sent[4].text == "c" and #Compat._held == 0,
      "once combat ends, held messages go out in order")
sent[3].cb(nil, true, 0); sent[4].cb(nil, true, 0)

LOCK = true
Compat.SendAddonMessage("GuildOS", "d", "GUILD")
check(#sent == 4 and #Compat._held == 1, "already in lockdown: held without trying")
LOCK = false
flusher.scripts.OnEvent(flusher, "ZONE_CHANGED_NEW_AREA")
check(#sent == 5 and last().text == "d", "and sent on a zone change (no loading screen before it: no settle window)")
last().cb(nil, true, 0)

runPolls()
timers = {}
LOCK = true
Compat.SendAddonMessage("GuildOS", "p", "GUILD")
check(#Compat._held == 1 and #timers == 1 and timers[1][1] == Compat.HELD_POLL and Compat.HELD_POLL == 2,
      "holding a message starts a 2-second poll")
timers[1][2]()
check(#Compat._held == 1 and #timers == 2, "still locked at the poll: held again, and polled again")
LOCK = false
local sentBefore = #sent
timers[2][2]()
check(#sent == sentBefore + 1 and last().text == "p" and #Compat._held == 0 and #timers == 2,
      "a lockdown that lifts with neither combat ending nor a zone change is caught by the poll, which then stops")
last().cb(nil, true, 0)

local function polls()
  local armed = 0
  for _, t in ipairs(timers) do if t[1] == Compat.HELD_POLL then armed = armed + 1 end end
  return armed
end
timers = {}
LOCK = true
for i = 1, 5 do Compat.SendAddonMessage("GuildOS", "s" .. i, "GUILD") end
check(#Compat._held == 5 and polls() == 1, "five held messages arm one poll, not five")
timers[1][2]()
check(#Compat._held == 5 and polls() == 2, "a poll that finds the lockdown still on arms exactly one more")
LOCK = false
timers[2][2]()
check(#Compat._held == 0 and polls() == 2 and last().text == "s5", "once it lifts, all five go out and the poll stops")
for i = #sent - 4, #sent do sent[i].cb(nil, true, 0) end

-- ── 2b. A loading screen's settle window (#478) ───────────────────────
-- WoW: Forever answered GUILD lines sent during and just after the Deeprun Tram -> Ironforge load with
-- GeneralError (9) and "You are doing that too fast": for ZONE_SETTLE seconds after one, nothing goes.
do
  check(Compat.ZONE_SETTLE == 8 and Compat.SETTLE_MAX == 15 and Compat.SETTLE_PEW == 3,
    "the settle window is 8 seconds, at most 15 in all, and a zone change counts within 3 s of a loading screen")
  local function fire()   -- the one armed timer, run and removed when it is due
    check(#timers == 1, "exactly one flush is armed (" .. #timers .. ")")
    local t = table.remove(timers, 1)
    clock = t[3] + t[1]
    t[2]()
  end
  local function ok(from) for i = from, #sent do if sent[i].cb then sent[i].cb(nil, true, 0) end end end
  local function pew(login, reload) flusher.scripts.OnEvent(flusher, "PLAYER_ENTERING_WORLD", login, reload) end
  local function zone() flusher.scripts.OnEvent(flusher, "ZONE_CHANGED_NEW_AREA") end
  timers, clock = {}, 2000
  local base = #sent

  -- The login order: a zone change before the first PLAYER_ENTERING_WORLD, then the login itself: no window.
  zone()
  Compat.SendAddonMessage("GuildOS", "early", "GUILD")
  pew(true, false)
  clock = clock + 1
  zone()
  Compat.SendAddonMessage("GuildOS", "login", "GUILD")
  check(#sent == base + 2 and last().text == "login" and #Compat._held == 0 and #timers == 0,
    "a zone change before the login's PLAYER_ENTERING_WORLD, the login, and a zone change 1 s after it: sent at once")
  ok(base + 1)

  -- Border crossings: zone changes with no loading screen before them open nothing.
  clock, base = 2100, #sent
  for i = 1, 5 do zone(); Compat.SendAddonMessage("GuildOS", "walk" .. i, "GUILD"); clock = clock + 2 end
  check(#sent == base + 5 and #Compat._held == 0 and #timers == 0 and not Compat.Settling(),
    "repeated zone changes without a loading screen: no window, every line goes")
  ok(base + 1)

  -- A loading screen (the tram), its zone change 2 s later: one window, held lines go after it.
  clock, base = 2200, #sent
  pew(false, false)
  clock = 2202
  zone()
  local kinds = { "GUILD", "PARTY", "RAID", "CHANNEL", "WHISPER" }
  for i = 1, 10 do Compat.SendAddonMessage("GuildOS", "z" .. i, kinds[(i - 1) % #kinds + 1], i % 5 == 0 and "Bob" or nil) end
  check(#sent == base and #Compat._held == 10, "after a loading screen: GUILD, PARTY, RAID, CHANNEL and WHISPER all held")
  check(#timers == 1 and timers[1][1] > Compat.ZONE_SETTLE and timers[1][1] < Compat.ZONE_SETTLE + 1,
    "and one flush armed for the end of the window (the zone change 2 s on extends it)")
  check(Compat.Settling(2209.9) and not Compat.Settling(2210), "the window runs ZONE_SETTLE from the zone change")
  clock = clock + 4
  flusher.scripts.OnEvent(flusher, "PLAYER_REGEN_ENABLED")
  check(#sent == base and #Compat._held == 10, "combat ending inside the window sends nothing either")
  fire()
  check(#sent == base + Compat.HELD_BATCH and sent[base + 1].text == "z1" and last().text == "z" .. Compat.HELD_BATCH,
    "after the window, the first HELD_BATCH go, in order")
  check(#timers == 1 and timers[1][1] == Compat.HELD_PACE, "the rest wait HELD_PACE")
  Compat.SendAddonMessage("GuildOS", "late", "GUILD")
  check(#sent == base + Compat.HELD_BATCH and Compat._held[#Compat._held].text == "late",
    "a line sent while the held ones drain waits behind them")
  sent[base + 1].cb(nil, false, 9)
  check(Compat._held[1].text == "z1" and #Compat._held == 8, "a result 9 just after the window: back at the front, nothing evicted")
  fire()
  check(#sent == base + 2 * Compat.HELD_BATCH and sent[base + 5].text == "z1" and last().text == "z7",
    "one second later the next batch, the retried line first")
  fire()
  check(#sent == base + 12 and last().text == "late" and #Compat._held == 0 and #timers == 0,
    "and the last, then the flush stops")
  ok(base + 1)

  -- Loading screens one after the other extend the window, never past SETTLE_MAX from its start.
  clock = 2300
  pew(false, false); clock = 2302; zone(); clock = 2306; pew(false, false); clock = 2308; zone()
  clock = 2312; pew(false, false); clock = 2314; zone()
  check(Compat.Settling(2314.9) and not Compat.Settling(2315), "the extended window ends SETTLE_MAX after it opened")
  check(not Compat.Settling(2316) and #timers == 0, "and nothing reopens it on its own")

  -- Time-sensitive lines (ALERT, sent now: loot, councils) jump the held sync.
  clock, base = 2400, #sent
  local direct = {}
  C_ChatInfo.SendAddonMessage = function(_, text) direct[#direct + 1] = text; return true end
  pew(false, false)
  for i = 1, 6 do Compat.SendAddonMessage("GuildOS", "b" .. i, "GUILD") end
  Compat.SendAddonMessage("GuildOS", "alert", "RAID", nil, "ALERT")
  Compat.SendAddonMessageNow("GuildOSLM", "award", "RAID")
  check(#sent == base and #direct == 0 and #Compat._held == 8 and Compat._held[1].text == "alert"
    and Compat._held[2].text == "award", "inside the window an ALERT and a sent-now line are held ahead of the BULK ones")
  fire()
  check(sent[base + 1].text == "alert" and direct[1] == "award" and #sent == base + 1 + Compat.HELD_BATCH,
    "after it they go first, outside the HELD_BATCH budget")
  local mark = #sent
  Compat.SendAddonMessage("GuildOS", "alert2", "RAID", nil, "ALERT")
  check(#sent == mark and #Compat._held == 3 and Compat._held[1].text == "alert2",
    "an ALERT sent while BULK lines drain waits at the front")
  fire()
  check(sent[mark + 1].text == "alert2" and #Compat._held == 0 and #timers == 0 and last().text == "b6",
    "and goes first at the next flush, then the BULK ones finish")
  C_ChatInfo.SendAddonMessage = nil
  ok(base + 1)

  -- A /reload closes the window.
  clock, base = 2500, #sent
  pew(false, false)
  Compat.SendAddonMessage("GuildOS", "pre", "GUILD")
  pew(false, true)
  check(not Compat.Settling() and #sent == base + 1 and last().text == "pre", "a reload clears the window and flushes")
  Compat.SendAddonMessage("GuildOS", "reload", "GUILD")
  check(#sent == base + 2 and last().text == "reload", "and lines after it go at once")
  check(#timers == 1, "the poll armed for the closed window")
  fire()
  check(#timers == 0 and #Compat._held == 0, "finds nothing left")
  ok(base + 1)

  -- Outside any window a GeneralError on GUILD is still recorded once and dropped.
  local errBase = #errors
  clock = clock + Compat.ZONE_SETTLE + Compat.SETTLE_GRACE + 1
  Compat.SendAddonMessage("GuildOS", "out", "GUILD")
  last().cb(nil, false, 9)
  check(#errors == errBase + 1 and errors[#errors]:find("result 9", 1, true) and #Compat._held == 0 and #timers == 0,
    "outside the window, result 9 is recorded once, not retried")
  Compat._reported = {}

  -- Inside it, a GeneralError (a line ChatThrottleLib still had queued from before the load) is tried once more after it.
  base = #sent
  Compat.SendAddonMessage("GuildOS", "q", "GUILD")
  clock = clock + 0.5
  pew(false, false)
  sent[base + 1].cb(nil, false, 9)
  check(#errors == errBase + 1 and #Compat._held == 1 and Compat._held[1].text == "q",
    "inside the window, result 9 on GUILD is held, not recorded")
  fire()
  check(#sent == base + 2 and last().text == "q", "and retried after the window")
  last().cb(nil, false, 9)
  check(#errors == errBase + 2 and errors[#errors]:find("result 9", 1, true) and #Compat._held == 0 and #timers == 0,
    "a second result 9 on the retry is recorded: retried once, not forever")

  for i = #errors, errBase + 1, -1 do errors[i] = nil end
  timers, clock, Compat._settleUntil, Compat._reported = {}, 1000, nil, {}
end

timers = {}
Compat.SendAddonMessage("GuildOS", "e", "GUILD")
for attempt, delay in ipairs({ 1, 2, 4, 8 }) do
  last().cb(nil, false, 18)
  check(#timers == attempt and timers[attempt][1] == delay, "channel throttle: retry " .. attempt .. " after " .. delay .. "s")
  timers[attempt][2]()
  check(last().text == "e", "the retry resends the same message")
end
last().cb(nil, false, 18)
check(#timers == 4 and #errors == 1 and errors[1]:find("result 18", 1, true), "after four retries it is recorded and dropped")
-- #466: a BULK message on a custom channel (the alliance map, the family's hello) is never retried: the next tick says
-- it again, and each retry is one more line the server holds against the player.
Compat.SendAddonMessage("GuildOSAM", "pos", "CHANNEL", 5, "BULK")
check(last().chattype == "CHANNEL" and last().prio == "BULK", "a BULK channel message goes through ChatThrottleLib")
last().cb(nil, false, 18)
check(#timers == 4 and #errors == 1, "a channel throttle on it: dropped, no retry (recorded once, as result 18 is)")
local nSent = #sent
Compat.SendAddonMessage("GuildOSAM", "pos", "CHANNEL", 5, "NORMAL")
last().cb(nil, false, 18)
check(#timers == 5 and timers[5][1] == 1, "a NORMAL one on a channel is still retried")
timers[5][2]()
check(#sent == nSent + 2 and last().text == "pos", "and resent")
last().cb(nil, true, 0)
table.remove(timers, 5)
-- The send's own trace (Compat.NoteChannelSend, #466) starts when the message really goes, at ChatThrottleLib's callback.
local wentAt = 0
Compat.SendAddonMessage("GuildOSAM", "pos", "CHANNEL", 5, "BULK", nil, function() wentAt = wentAt + 1 end)
check(wentAt == 0, "queued in ChatThrottleLib: not out yet")
last().cb(nil, true, 0)
check(wentAt == 1, "out: onSent runs once")
-- Whether a timer's addon message may go on a custom channel: on WoW: Forever only the probe's measured success.
do
  local c, keepA, keepR, keepDB = GuildOS.Client, GuildOS.Client.isAnniversary, GuildOS.Client.isRetail, GuildOSDB
  local function ok(anniv, retail, timer, heard, build)
    c.isAnniversary, c.isRetail = anniv, retail
    GuildOSDB = timer ~= "none" and { probeChannel = { timer = timer, heard = { timer = heard ~= false },
      build = build or c.build } } or nil
    return Compat.ChannelAddonOK()
  end
  check(ok(false, false, "none") == false and ok(false, false, nil) == false and ok(false, false, false) == false
    and ok(false, false, true) == true, "WoW: Forever: a channel addon message from a timer only once the probe measured one through")
  check(ok(false, false, true, false) == false,
    "WoW: Forever: the client took the probe's timer message but it never came back (the server refused it): still off")
  check(ok(false, false, true, true, "not-" .. tostring(c.build)) == false,
    "WoW: Forever: a probe measured on another build: still off")
  GuildOSDB = { probeChannel = { timer = true, heard = { timer = true } } }
  check(Compat.ChannelAddonOK() == false, "WoW: Forever: a probe from before builds were kept: still off")
  check(ok(true, false, "none") and ok(true, false, nil) and not ok(true, false, false) and ok(true, false, true)
    and ok(false, true, "none") and not ok(false, true, false), "Anniversary and retail: unless the probe measured one refused")
  c.isAnniversary, c.isRetail, GuildOSDB = keepA, keepR, keepDB
end

Compat.SendAddonMessage("GuildOS", "f", "GUILD"); last().cb(nil, false, 9)
Compat.SendAddonMessage("GuildOS", "g", "GUILD"); last().cb(nil, false, 9)
check(#errors == 2 and errors[2]:find("result 9", 1, true) and #timers == 4 and #Compat._held == 0,
      "any other failure is recorded once per result and never retried")

sentBefore = #sent
Compat.SendAddonMessage("GuildOS", string.rep("x", 256), "GUILD")
check(#sent == sentBefore and #Compat._held == 0 and #errors == 3 and errors[3]:find("result invalid", 1, true),
      "a message over 255 bytes is recorded and never queued or sent")
Compat.SendAddonMessage("GuildOS", "x", "GUILD", nil, "URGENT")
Compat.SendAddonMessage(string.rep("p", 17), "x", "GUILD")
Compat.SendAddonMessage("GuildOS", nil, "GUILD")
Compat.SendAddonMessage("GuildOS", "x", nil)
Compat.SendAddonMessage("", "x", "GUILD")
Compat.SendAddonMessage(42, "x", "GUILD")
check(#sent == sentBefore and #Compat._held == 0 and #errors == 3,
      "an unknown priority, a prefix over 16 bytes, empty or not a string, no text or no channel is refused the same way, recorded once")

LOCK = true
Compat.SendAddonMessage("GuildOS", "r1", "GUILD")
Compat.SendAddonMessage("GuildOS", "r2", "GUILD")
LOCK = false
ChatThrottleLib = { SendAddonMessage = function(self, prio, prefix, text, ...)
  if text == "r1" then error("refused", 0) end
  return ctl.SendAddonMessage(self, prio, prefix, text, ...)
end }
Compat.FlushHeldMessages()
ChatThrottleLib = ctl
check(last().text == "r2" and #Compat._held == 0 and #errors == 4 and errors[4]:find("result error", 1, true),
      "a held message that raises is recorded, and the ones behind it still go")
last().cb(nil, true, 0)

LOCK = true
for i = 1, Compat.HELD_MAX + 5 do Compat.SendAddonMessage("GuildOS", "h" .. i, "GUILD") end
check(#Compat._held == Compat.HELD_MAX and Compat._held[1].text == "h6", "the held queue keeps the newest 200")
LOCK, Compat._held = false, {}

ChatThrottleLib = nil
local direct = {}
C_ChatInfo.SendAddonMessage = function(_, text) direct[#direct + 1] = text; return 21 end
Compat.SendAddonMessage("GuildOS", "i", "GUILD")
check(#direct == 1 and #Compat._held == 1, "without ChatThrottleLib the client's own result still holds a lockdown")
Compat._held = {}
C_ChatInfo.SendAddonMessage = function() return true end
Compat.SendAddonMessage("GuildOS", "j", "GUILD")
check(#Compat._held == 0 and #errors == 4, "and a plain true counts as sent")
ChatThrottleLib, C_ChatInfo.SendAddonMessage = ctl, nil
local errorsBefore, timersBefore = #errors, #timers
Compat.SendAddonMessage("GuildOS", "u", "GUILD")
last().cb(nil, false, 13)
check(#timers == timersBefore and #errors == errorsBefore + 1 and errors[#errors]:find("result 13", 1, true),
      "an AddonMessageThrottle reaching ChatThrottleLib's callback is recorded, not retried: ChatThrottleLib re-queues its own")

-- Without the names in Enum, the retail codes: 11 is the lockdown, 8 the channel throttle.
local savedCompat, savedEnum = GuildOS.Compat, Enum
Enum = nil
dofile(ADDON .. "/Core/Compat.lua")
local Bare = GuildOS.Compat
GuildOS.Compat, Enum = savedCompat, savedEnum
Bare.SendAddonMessage("GuildOS", "k", "GUILD")
last().cb(nil, false, 11)
check(#Bare._held == 1, "without Enum's names, result 11 holds the message as a lockdown")
Bare._held = {}
timers = {}
Bare.SendAddonMessage("GuildOS", "t", "GUILD")
last().cb(nil, false, 8)
check(#timers == 1 and timers[1][1] == 1 and #Bare._held == 0, "and result 8 is retried as a channel throttle")
timers = {}
C_ChatInfo.SendAddonMessage = function() return 3 end
Bare.SendAddonMessageNow("GuildOS", "v", "RAID")
C_ChatInfo.SendAddonMessage = nil
check(#timers == 1 and timers[1][1] == 1, "and result 3 on a message sent now is retried, as ChatThrottleLib would")

-- ── 3. Every sender goes through it ─────────────────────────────────────
GuildOS.CommSystem:SendRaw("S:hello")
check(last().prefix == GuildOS.PREFIX and last().text == "S:hello" and last().chattype == "GUILD" and last().prio == "BULK",
      "guild sync sends through Compat, BULK by default")
GuildOS.CommSystem:SendRaw("S:urgent", nil, "ALERT")
check(last().prio == "ALERT", "a sync priority is kept")
GuildOS.CommSystem:SendRaw("S:psst", "Bob")
check(last().chattype == "WHISPER" and last().target == "Bob" and last().prio == "NORMAL", "a whisper to one officer keeps its target")
last().cb(nil, false, 21)
check(#Compat._held == 1 and Compat._held[1].text == "S:psst", "a sync message caught by a lockdown is held, not lost")
Compat._held = {}

local loot = {}
C_ChatInfo.SendAddonMessage = function(prefix, text, channel) loot[#loot + 1] = prefix .. "|" .. channel .. "|" .. text; return true end
local ctlSends = #sent
GuildOS.LootMaster.testMode = false
GuildOS.LootMaster:SafeSendAddon("GuildOSLM", "AWARD|Ana|1|4||link", "RAID")
check(#loot == 1 and loot[1] == "GuildOSLM|RAID|AWARD|Ana|1|4||link" and #sent == ctlSends,
      "loot messages go out at once, past ChatThrottleLib's queue, as before #10")
C_ChatInfo.SendAddonMessage = function() return 21 end
GuildOS.LootMaster:SafeSendAddon("GuildOSLM", "AWARD|Bob|1|4||link", "RAID")
check(#Compat._held == 1 and Compat._held[1].now and #sent == ctlSends, "a lockdown still holds a loot message, and it stays on the direct path")
Compat._held = {}
timers = {}
local tries = 0
C_ChatInfo.SendAddonMessage = function(_, text)
  tries = tries + 1
  if tries == 1 then return 13 end
  loot[#loot + 1] = text
  return true
end
GuildOS.LootMaster:SafeSendAddon("GuildOSLM", "AWARD|Cy|1|4||link", "RAID")
check(tries == 1 and #timers == 1 and timers[1][1] == 1 and #Compat._held == 0,
      "a loot message the client throttles is retried after a second, as ChatThrottleLib would have done")
timers[1][2]()
check(tries == 2 and loot[#loot] == "AWARD|Cy|1|4||link", "and delivered on the retry")
C_ChatInfo.SendAddonMessage = nil

-- ── 4. Own character: absent fields instead of a stopped collection ─────
local DC = GuildOS.DataCollector
DC.CollectStats = function() return { stamina = 1 } end   -- not touched by #10
function GetInventoryItemLink(_, slot) if slot == 1 then return HOOD end end
GetItemInfo = function(link) return "Hood", link, 4, 120, 70, "Armor", "Cloth", 1, "INVTYPE_BAG" end
local bagReads = {}
C_Container = { GetContainerNumSlots = function() return 2 end,
                GetContainerItemLink = function(b, s) bagReads[#bagReads + 1] = b .. ":" .. s; return nil end }
local function talents(on)
  if on then
    GetNumTalentTabs = function() return 3 end
    GetNumTalents = function() return 2 end
    GetTalentInfo = function(tab, i) return "T" .. i, "icon", 1, i, tab == 2 and 5 or 0, 5 end
  else
    GetNumTalentTabs, GetNumTalents, GetTalentInfo = nil, nil, nil
  end
end
local function skills(on)
  if on then
    GetNumSkillLines = function() return 1 end
    GetSkillLineInfo = function() return "Tailoring", false, nil, 375, nil, nil, 375 end
  else
    GetNumSkillLines, GetSkillLineInfo = nil, nil
  end
end

talents(true); skills(true)
local d = DC:CollectMyData()
check(d.spec and d.spec.treeIndex == 2 and d.professions and #d.professions == 1 and GuildOS:MemberGear(d)[1].name == "Hood",
      "with every API: spec, professions and gear are collected")
check(#bagReads == 10 and bagReads[10] == "4:2", "the resistance scan reads every slot of the five bags through Compat")
local b = DC:GetBroadcastData()
check(type(b.professions) == "table" and #b.professions == 1 and b.absent == nil and d.absent == nil,
      "and the broadcast carries the professions, with no absent marker, as in 0.53.0")

skills(false)
d = DC:CollectMyData()
check(d.professions == nil and d.spec and GuildOS:MemberGear(d)[1].name == "Hood", "no skill-line API: professions absent, the rest collected")
b = DC:GetBroadcastData()
check(b.professions == nil and b.gear ~= nil and b.absent and b.absent.professions and not b.absent.spec,
      "the broadcast leaves the professions field out and names it as absent")

talents(false)
d = DC:CollectMyData()
check(d.spec == nil and not DC._snapshotIncomplete and GuildOS:MemberGear(d)[1].name == "Hood" and d.absent.spec and d.absent.professions,
      "no talent API: the saved spec is removed, no re-collect is waited for, gear still collected, both named absent")

GetNumTalentTabs = function() return 0 end   -- the API is there; the talents have not loaded yet
GuildOS.db.members[GuildOS:GetPlayerKey("Ana")].spec = { tree = "Holy" }
skills(true)
d = DC:CollectMyData()
check(d.spec and d.spec.tree == "Holy" and DC._snapshotIncomplete and d.absent == nil,
      "talents not loaded yet: the old spec stays, a re-collect is flagged, and nothing is named absent")

-- WoW: Forever (issue #41): no tabs, one trait tree with the three classic trees side by side.
talents(false)
local bought = 0
C_ClassTalents = { GetActiveConfigID = function() return 1 end }
C_Traits = {
  GetConfigInfo = function() return { treeIDs = { 1 } } end,
  GetTreeNodes = function() return { 1, 2, 3 } end,
  GetNodeInfo = function(_, id) return { posX = id * 5000, ranksPurchased = id == 3 and bought or 0 } end,
}
d = DC:CollectMyData()
-- Nothing bought yet is nothing to wait for: holding the snapshot open for it blocked the
-- gear's corrective broadcast for every character below level 10.
check(not DC._snapshotIncomplete and not (d.absent and d.absent.spec),
      "Forever with no point bought: no re-collect held open, and the spec is not named absent")
bought = 5
d = DC:CollectMyData()
check(d.spec and d.spec.tree == "Shadow" and not DC._snapshotIncomplete and d.absent == nil,
      "Forever with points in the right-hand tree: the priest's third tree, read through the collector")
C_ClassTalents, C_Traits = nil, nil

local bobKey = GuildOS:GetPlayerKey("Bob")
GuildOS.db.members[bobKey] = { name = "Bob", class = "PRIEST", lastUpdate = 1, spec = { tree = "Holy" },
                              professions = { { name = "Tailoring", rank = 375 } } }
DC:StoreReceivedData(bobKey, { name = "Bob", class = "PRIEST", lastUpdate = 2, absent = { spec = true, professions = true } })
check(GuildOS.db.members[bobKey].spec == nil and GuildOS.db.members[bobKey].professions == nil,
      "another officer drops the spec and professions it still held for a member whose client cannot collect them")
DC:StoreReceivedData(bobKey, { name = "Bob", class = "PRIEST", lastUpdate = 3, spec = { tree = "Shadow" }, professions = {} })
check(GuildOS.db.members[bobKey].spec.tree == "Shadow" and type(GuildOS.db.members[bobKey].professions) == "table"
      and GuildOS.db.members[bobKey].absent == nil, "a later broadcast with both fields restores them and clears the marker")
-- Stats the sender's game hid this time (secret on WoW: Forever) keep the last values heard (#449).
DC:StoreReceivedData(bobKey, { name = "Bob", class = "PRIEST", lastUpdate = 4, stats = { health = 900, mana = 1000, strength = 40, spirit = 90 } })
DC:StoreReceivedData(bobKey, { name = "Bob", class = "PRIEST", lastUpdate = 5, stats = { health = 950, mana = 1100 } })
local bs = GuildOS.db.members[bobKey].stats
check(bs.health == 950 and bs.mana == 1100 and bs.strength == 40 and bs.spirit == 90,
      "a sync without the attributes keeps the ones heard before, and takes the new health and mana")

local SC = GuildOS.SpecChecker
local tabInspect
-- Only a guildmate's record takes an inspect (audit R2): Bob is on the roster.
function GetNumGuildMembers() return 1 end
function GetGuildRosterInfo(i) if i == 1 then return bobKey end end
GetNumTalentTabs = function(inspect) tabInspect = inspect; return 3 end
GetNumTalents = function() return 2 end
GetTalentInfo = function(tab, i, inspect)
  return "T" .. i, "icon", 1, i, ((inspect and tab == 3) or (not inspect and tab == 1)) and 5 or 0, 5
end
SC:ScanGroup()
SC:OnInspectReady()
check(tabInspect == true and GuildOS.db.members[bobKey].spec.treeIndex == 3,
      "an inspected raider's talents are read with the inspect flag: their tree 3, not the inspector's tree 1")
check(DC:CollectMyData().spec.treeIndex == 1, "and my own spec still reads my own talents")
-- An INSPECT_READY for somebody else's inspect (the inspect window, another addon) stores nothing.
GetTalentInfo = function(tab, i, inspect)
  return "T" .. i, "icon", 1, i, ((inspect and tab == 2) or (not inspect and tab == 1)) and 5 or 0, 5
end
UnitGUID = function(unit) return "Player-1-" .. tostring(unit) end
SC:ScanGroup()
SC:OnInspectReady("Player-1-somebody-else")
check(GuildOS.db.members[bobKey].spec.treeIndex == 3,
      "an inspect somebody else asked for is not stored on the pending member")
UnitGUID = nil
talents(true)

-- ── 5. The export: absent, not empty ────────────────────────────────────
local ROSTER = { "Ana-Firemaw", "Bob-Firemaw", "Cy-Firemaw", "Dee-Firemaw" }
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i) if ROSTER[i] then return ROSTER[i], "Raider", 4, 70, "", "", "", "", true, 0, "PRIEST" end end
function GetGuildInfo() return "Raid Guild" end
local members = GuildOS.db.members
GuildOS.RaidTracker, GuildOS.AttunementTracker, GuildOS.LootTracker, GuildOS.GearAudit = nil, nil, nil, nil
GuildOS.db.members = {
  ["Ana-Firemaw"] = { lastUpdate = 1, professions = { { name = "Tailoring", rank = 375 } } },
  ["Bob-Firemaw"] = { lastUpdate = 1 },                     -- published from a client with no skill-line API
  ["Dee-Firemaw"] = { lastUpdate = 1, professions = {} },   -- published, and has no profession
}
local p = GuildOS.Companion:BuildPayload()
local byKey = {}
for _, m in ipairs(p.members) do byKey[m.key] = m end
check(#byKey["Ana-Firemaw"].professions == 1, "a published professions list travels")
check(byKey["Bob-Firemaw"].professions == nil and not GuildOS.Companion.EncodeJson(byKey["Bob-Firemaw"]):find('"professions"', 1, true),
      "a record published without a skill-line API has no professions field in the export")
check(type(byKey["Dee-Firemaw"].professions) == "table" and #byKey["Dee-Firemaw"].professions == 0,
      "a published empty list stays an empty list")
check(type(byKey["Cy-Firemaw"].professions) == "table" and #byKey["Cy-Firemaw"].professions == 0
      and GuildOS.Companion.EncodeJson(byKey["Cy-Firemaw"]):find('"professions":[]', 1, true),
      "a member who never published keeps the empty list, as in 0.53.0")
GuildOS.db.members = members

-- ── 6. The loot master's bags and trades ────────────────────────────────
local LM = GuildOS.LootMaster
local placed, held = {}, nil
C_Container = {
  GetContainerNumSlots = function(bag) return bag == 2 and 3 or 1 end,
  GetContainerItemInfo = function(bag, slot) return { itemID = (bag == 2 and slot == 3) and 30107 or 1 } end,
  GetContainerItemLink = function(bag, slot) if bag == 2 and slot == 3 then return HOOD end end,
  PickupContainerItem = function(bag, slot) held = bag .. ":" .. slot end,
}
function GetTradePlayerItemLink() end
function ClickTradeButton(i) placed[i], held = held, nil end
function CursorHasItem() return held ~= nil end
local bag, slot = LM:FindItemInBags(30107)
check(bag == 2 and slot == 3 and LM:FindItemInBags(99) == nil,
      "the loot master finds an item in the last slot of a bag through Compat, and nothing it does not carry")
LM.pendingTrades = { { player = "Bob", itemId = 30107, link = HOOD } }
LM:OnTradeShow()
check(placed[1] == "2:3", "opening a trade with the winner places the item through Compat")
local announced
LM.AnnounceItem = function(_, link) announced = link end
LM.testMode, LM.activeLoot = true, nil
LM:RollFromBag(2, 3)
check(announced == HOOD, "a roll from the bags reads the item link through Compat and announces it")

-- WoW: Forever (issue #44): no IsMasterLooter, no GetLootMethod global, only
-- C_PartyInfo.GetLootMethod, which answers method, partyID, raidID. Reading the second as
-- the raid index never recognised the master looter there.
do
  -- Named, not pairs(): a global that was nil must go back to nil, or later sections run on a fake.
  local NAMES = { "IsMasterLooter", "GetLootMethod", "C_PartyInfo", "IsInRaid", "Enum", "ContainerFrameItemButton_OnModifiedClick",
                  "HandleModifiedItemClick", "hooksecurefunc", "IsAltKeyDown" }
  local saved = {}
  for _, k in ipairs(NAMES) do saved[k] = _G[k] end
  local loot = { 2, nil, nil }
  IsMasterLooter, GetLootMethod = nil, nil
  C_PartyInfo = { GetLootMethod = function() return loot[1], loot[2], loot[3] end }
  Enum = setmetatable({ LootMethod = { Masterlooter = 2 } }, { __index = saved.Enum })
  local inRaid = true
  IsInRaid = function() return inRaid end
  local testMode = LM.testMode
  LM.testMode = false   -- test mode makes everybody the master looter
  local isMe = GuildOS.Compat.IsPlayer
  GuildOS.Compat.IsPlayer = function(unit) return unit == "raid7" end
  loot = { 2, nil, 7 }
  check(LM:IsMasterLooter(), "Forever: master looter in a raid, by the raid index C_PartyInfo returns third")
  loot = { 2, nil, 3 }
  check(not LM:IsMasterLooter(), "and not when the raid's master looter is somebody else")
  inRaid, loot = false, { 2, 0, nil }
  check(LM:IsMasterLooter(), "in a party, party index 0 is the player")
  loot = { 2, 1, nil }
  check(not LM:IsMasterLooter(), "party index 1 is somebody else")
  loot = { 3, 0, nil }
  check(not LM:IsMasterLooter(), "group loot is not master loot")
  GuildOS.Compat.IsPlayer = isMe
  LM.testMode = testMode

  -- Forever's bags call HandleModifiedItemClick(link, itemLocation); Anniversary's call
  -- ContainerFrameItemButton_OnModifiedClick. One hook, never both.
  local hooks = {}
  hooksecurefunc = function(name, fn) hooks[#hooks + 1] = { name, fn } end
  ContainerFrameItemButton_OnModifiedClick, HandleModifiedItemClick = nil, function() end
  LM:HookBagClicks()
  check(#hooks == 1 and hooks[1][1] == "HandleModifiedItemClick", "on Forever the bag click is hooked through HandleModifiedItemClick")
  local rolled
  local roll = LM.RollFromBag
  LM.RollFromBag = function(_, b, s) rolled = b .. ":" .. s end
  local isML, enabled = LM.IsMasterLooter, LM.IsModuleEnabled
  LM.IsMasterLooter, LM.IsModuleEnabled = function() return true end, function() return true end
  IsAltKeyDown = function() return true end
  local bagLoc = { IsBagAndSlot = function() return true end, GetBagAndSlot = function() return 2, 3 end }
  hooks[1][2]("item:30107", bagLoc)
  check(rolled == "2:3", "Alt+clicking a bag item on Forever starts the roll from that bag and slot")
  rolled = nil
  hooks[1][2]("item:30107", nil)
  check(rolled == nil, "a chat link (no item location) starts nothing")
  hooks[1][2]("item:30107", { IsBagAndSlot = function() return true end, GetBagAndSlot = function() return 6, 1 end })
  check(rolled == nil, "a bank item starts nothing: the trade path cannot hand it over")
  IsAltKeyDown = function() return false end
  hooks[1][2]("item:30107", bagLoc)
  check(rolled == nil, "nor a click without Alt")
  hooks = {}
  ContainerFrameItemButton_OnModifiedClick = function() end
  LM:HookBagClicks()
  check(#hooks == 1 and hooks[1][1] == "ContainerFrameItemButton_OnModifiedClick",
        "on Anniversary the old bag function is hooked, and only it")
  IsAltKeyDown = function() return true end
  hooks[1][2]({ GetID = function() return 3 end, GetParent = function() return { GetID = function() return 2 end } end })
  check(rolled == "2:3", "and Alt+clicking an Anniversary bag button rolls from its bag and slot")
  LM.RollFromBag, LM.IsMasterLooter, LM.IsModuleEnabled = roll, isML, enabled
  for _, k in ipairs(NAMES) do _G[k] = saved[k] end
end

-- ── 7. The roster request and the consumable check ──────────────────────
local asked, opened = {}, false
C_GuildInfo = { GuildRoster = function() asked[#asked + 1] = "ns" end }
GuildOS.UI = { ToggleMain = function() opened = true end }
GuildOS:ToggleRoster()
check(asked[1] == "ns" and opened, "opening the window requests the guild roster through Compat")
local CC = GuildOS.ConsumableChecker
check(CC ~= nil, "the consumable check loads on Anniversary")
C_UnitAuras = { GetBuffDataByIndex = function(unit, i)
  if unit == "raid1" and i == 1 then return { name = "Flask of Blinding Light", spellId = 28521 } end
end }
C_Spell, GetSpellInfo = nil, function() return nil end
local found = CC:CheckRaid()[bobKey]
check(found and found.buffs.flask and found.buffs.flask.id == 28521, "the consumable check reads a raider's buffs through Compat")
C_UnitAuras = { GetBuffDataByIndex = function(unit, i)
  if unit == "raid1" and i == 1 then return { name = "Frasco da Luz Cegante" } end
end }
GetSpellInfo = function(id) return id == 28521 and "Frasco da Luz Cegante" or nil end
found = CC:CheckRaid()[bobKey]
check(found and found.buffs.flask and found.buffs.flask.id == 28521,
      "and matches a buff by the localized name Compat.GetSpellInfo gives")

-- ── 8. The guard CI runs ────────────────────────────────────────────────
COMPAT_GUARD_LIBRARY = true
local G = dofile(ADDON .. "/tools/compat-guard.lua")
COMPAT_GUARD_LIBRARY = nil
local hits = G.run(ADDON)
check(#hits == 0, "no version-sensitive call is left outside Core/Compat.lua: " .. table.concat(hits, "; "))
local exempt = 0
for _ in pairs(G.EXEMPT) do exempt = exempt + 1 end
check(exempt == 2 and G.EXEMPT["Core/Compat.lua"] and G.EXEMPT["Core/Probe.lua"],
      "exempt: Compat and Probe (API names as strings), nothing else")
local TREE = {
  ["root/GuildOS.toc"] = "## Title: x\nCore\\A.lua\nModules\\B.lua\nUI\\C.lua\nLibs\\D.lua\nCore\\Missing.lua\nCore\\Compat.lua\n",
  ["root/Core/A.lua"] = "GetItemInfo(1)\n",
  ["root/Modules/B.lua"] = "local x = 1\nC_Container.UseContainerItem(0, 1)\n",
  ["root/UI/C.lua"] = "UnitBuff('player', 1)\n",
  ["root/Libs/D.lua"] = "GetItemInfo(1)\n",
  ["root/Core/Compat.lua"] = "GetItemInfo(1)\n",
}
local planted = G.run("root", function(path) return TREE[path] end)
table.sort(planted)
check(table.concat(planted, ";") == "Core/A.lua:1: GetItemInfo;Core/Missing.lua:0: listed in the TOC but missing;"
      .. "Modules/B.lua:2: C_Container;UI/C.lua:1: UnitBuff",
      "the guard reads every TOC file in Core, Modules and UI, skips Libs and Compat, and fails on a missing one: "
      .. table.concat(planted, ";"))
check(#G.files(ADDON) > 80, "and the addon's own TOC lists its files (" .. #G.files(ADDON) .. ")")
local function flags(src) return #G.scan("x.lua", src) end
for _, call in ipairs({
  "GetItemInfo(1)", "GetSpellInfo(1)", "GetSpellTexture(1)", "UnitBuff('player', 1)", "GetNumTalentTabs()",
  "GetNumTalents(1)", "GetTalentInfo(1, 1)", "GetNumSkillLines()", "GetSkillLineInfo(1)", "GetContainerNumSlots(0)",
  "GetContainerItemLink(0, 1)", "GetContainerItemInfo(0, 1)", "UseContainerItem(0, 1)", "GuildRoster()",
  "RegisterAddonMessagePrefix('p')", "SendAddonMessage('p', 'x', 'GUILD')", "if GetItemInfo then end",
  "local a = x and GetSpellInfo(1)", [[local s = "Item: " .. GetItemInfo(id)]], "_G.GetItemInfo(1)",
  [[_G["GetItemInfo"](1)]], "local C = C_Container; C.UseContainerItem(0, 1)", [[C_Item["GetItemInfo"](1)]],
  "if C_Spell then end", "C_UnitAuras.GetBuffDataByIndex('player', 1)", "local CTL = ChatThrottleLib",
  "ChatThrottleLib.SendAddonMessage(ChatThrottleLib, 'BULK', 'p', 'x', 'GUILD')",
  "ChatThrottleLib:SendAddonMessage('BULK', 'p', 'x', 'GUILD')", "C_GuildInfo.GuildRoster()",
  "C_ChatInfo.RegisterAddonMessagePrefix('p')", "C_ChatInfo.SendAddonMessage('p', 'x', 'GUILD')",
  "local ci = C_ChatInfo; ci.SendAddonMessage('p', 'x', 'GUILD')",
  [[C_ChatInfo["SendAddonMessage"]('p', 'x', 'GUILD')]], [[C_ChatInfo["RegisterAddonMessagePrefix"]('p')]],
  [[C_GuildInfo["GuildRoster"]()]], "local G = _G; G.GetItemInfo(id)", "getfenv(0).UnitBuff('player', 1)",
  [[rawget(_G, "GetItemInfo")]], "local Compat = C_ChatInfo", "C_ChatInfo.SendAddonMessageLogged('p', 'x', 'GUILD')",
  [[local s = "x"..GetItemInfo(id)]], [[_G[ "GetItemInfo" ](1)]], [[_G["C_Item"].GetItemInfo(1)]],
}) do
  check(flags(call) >= 1, "the guard flags " .. call)
end
for _, src in ipairs({
  "-- GetItemInfo(1)", "--[[ UnitBuff('player', 1)\nGetSpellInfo(2) ]]", "--[==[ C_Item.GetItemInfo(1) ]==]",
  "local s = 'GetItemInfo(1)'", [[local s = "C_Container.UseContainerItem(0, 1)"]], [[local s = "a\"GetItemInfo(1)"]],
  "local s = [[GuildRoster()]]", "local s = [=[ C_Spell.GetSpellInfo(1) ]=]", [[local s = '_G["GetItemInfo"]']],
  [[-- _G["GetItemInfo"](1)]], "GuildOS.Compat.GetItemInfo(1)", "Compat.UnitBuff('player', 1)", "tip:GetSpellInfo(1)",
  "local MyGetItemInfo = 1", "GetItemInfoInstant(1)", "C_ChatInfo.InChatMessagingLockdown()",
  "GuildOS.Compat.SendAddonMessage('p', 'x', 'GUILD')", "self.Compat.GuildRoster()",
  "GuildOS.Compat.SendAddonMessageNow('p', 'x', 'RAID')", "local f = _G[name]",
  "GuildOS.Compat\n  .SendAddonMessage('p', 'x', 'GUILD')", "local Compat = GuildOS.Compat", "_G.SLASH_GUILDOS1 = '/guildos'",
  "local f = _G[frameName .. i]",
}) do
  check(flags(src) == 0, "the guard ignores " .. src:gsub("\n", " "))
end
local h = G.scan("x.lua", "--[[\nline two\n]]\nlocal s = 'a'\nGetItemInfo(1)")
check(#h == 1 and h[1] == "x.lua:5: GetItemInfo", "a hit names its file and line, past a block comment: " .. tostring(h[1]))
local release = assert(io.open(ADDON .. "/.github/workflows/release.yml", "rb")):read("*a"):gsub("\r\n", "\n")
local lint = release:match("\n  lint:\n(.-)\n  release:\n")
check(lint and lint:find("\n        run: lua5.1 tools/compat-guard.lua\n", 1, true), "CI's lint job runs the guard")

-- The command line CI runs: exit 1 on a planted tree on disk, 0 on the addon.
local sep = package.config:sub(1, 1)
local windows = sep == "\\"
local interp, argi = "luajit", -1
while arg and arg[argi] do interp, argi = arg[argi], argi - 1 end
local plantedRoot = (os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp") .. sep .. "compat-guard-cli-" .. os.time()
os.execute((windows and 'mkdir "%s"' or 'mkdir -p "%s"'):format(plantedRoot .. sep .. "Core"))
local function put(rel, text)
  local fh = assert(io.open(plantedRoot .. sep .. rel, "wb"))
  fh:write(text)
  fh:close()
end
put("GuildOS.toc", "Core\\Bad.lua\n")
put("Core" .. sep .. "Bad.lua", "GetItemInfo(1)\n")
local function exitCode(a, _, c)
  if type(a) == "number" then return a end
  return c or (a and 0 or 1)
end
local function cli(root)
  local cmd = string.format('"%s" -e "ROOT=[[%s]]" "%s" >%s 2>&1', interp, root, ADDON .. "/tools/compat-guard.lua",
                            windows and "NUL" or "/dev/null")
  if windows then cmd = '"' .. cmd .. '"' end
  return exitCode(os.execute(cmd))
end
local plantedExit, cleanExit = cli(plantedRoot), cli(ADDON)
os.execute((windows and 'rmdir /s /q "%s"' or 'rm -rf "%s"'):format(plantedRoot))
check(plantedExit ~= 0 and cleanExit == 0,
      "the guard's command line exits non-zero on a planted violation and 0 on the addon (" .. plantedExit .. ", " .. cleanExit .. ")")

-- ── 9. The shims nobody called are wired in ─────────────────────────────
local function source(rel) return assert(io.open(ADDON .. "/" .. rel, "rb")):read("*a") end
check(source("Core/Core.lua"):find("Compat.RegisterAddonPrefix(self.PREFIX)", 1, true)
      and not source("Core/Core.lua"):find("LEGACY_PREFIX", 1, true)
      and source("Modules/LootMaster.lua"):find("Compat.RegisterAddonPrefix(LootMaster.PREFIX)", 1, true),
      "RegisterAddonPrefix registers the sync prefix and the loot prefix, and no old one (#120)")
check(select(2, source("Modules/CommSystem.lua"):gsub("Compat%.SendAddonMessage%(", "")) == 2
      and source("Modules/LootMaster.lua"):find("Compat.SendAddonMessageNow(", 1, true),
      "SendAddonMessage carries sync, and SendAddonMessageNow carries loot")
check(source("Core/Commands.lua"):find("Compat.IsQuestComplete(", 1, true), "IsQuestComplete answers /gos attunement checks")

-- ── 10. The tooltip: the frame's script, or the retail processor ─────────
-- Four of the Forever beta's start-up problems: the three OnTooltipSet* scripts the retail tooltip
-- replaced with one call per data type, and CRAFT_SHOW, the old craft window's event on a client
-- built without a craft window.
local function classicTip()
  local tip = { hooks = {} }
  function tip:HasScript(name) return name:find("^OnTooltip") ~= nil end
  function tip:HookScript(name, fn) self.hooks[name] = fn end
  function tip:GetItem() return "Hood", HOOD end
  function tip:GetSpell() return "Enchant", 27967 end
  function tip:GetUnit() return "Bob", "raid1" end
  return tip
end

local classic = classicTip()
local function onItem() end
check(Compat.HookTooltip(classic, "OnTooltipSetItem", onItem) == true, "the script the tooltip has is hooked")
check(classic.hooks.OnTooltipSetItem == onItem, "on that very tooltip")
check(Compat.HookTooltip(nil, "OnTooltipSetItem", onItem) == false, "a tooltip that is not built yet is skipped")
check(select(2, Compat.TooltipItem(classic)) == HOOD, "and what is under the mouse comes from the frame")
check(select(2, Compat.TooltipSpell(classic)) == 27967, "the spell too")
check(select(2, Compat.TooltipUnit(classic)) == "raid1", "and the unit")
check(GuildOS.State.missing["tooltip script OnTooltipSetItem"] == nil, "nothing is missing on a client that has it")

-- The retail client: no such script, one call per data type, and Item is 0, so the branch has to
-- read it as a value and not as a truth.
local posted = {}
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) posted[#posted + 1] = { kind = kind, fn = fn } end }
TooltipUtil = {
  GetDisplayedItem = function(tip) return "Hood", tip.link, 30107 end,
  GetDisplayedSpell = function() return "Enchant", 27967 end,
  GetDisplayedUnit = function() return "Bob", "raid1", "Player-1" end,
}
Enum.TooltipDataType = { Item = 0, Spell = 1, Unit = 2 }
dofile(ADDON .. "/Core/Compat.lua")  -- what was handed to the processor is remembered per load
Compat = GuildOS.Compat

local retail, shopping = { link = HOOD }, { link = HOOD }
function retail:HasScript() return false end
local seen
local function onRetailItem(tip) seen = tip end
check(Compat.HookTooltip(retail, "OnTooltipSetItem", onRetailItem) == true, "the retail client takes the hook another way")
check(Compat.HookTooltip(shopping, "OnTooltipSetItem", onRetailItem) == true, "a second tooltip asks for the same function")
check(#posted == 1, "and it is registered once, not once per tooltip (" .. #posted .. ")")
check(posted[1].kind == Enum.TooltipDataType.Item, "under the data type that names it")

-- The whole change rests on this: the post-call hands the tooltip over the way the script did.
posted[1].fn(retail, { type = Enum.TooltipDataType.Item })
check(seen == retail, "the post-call calls the hook with the tooltip as its first argument")
seen = nil
posted[1].fn(shopping, {})
check(seen == shopping, "for every tooltip that asked")
seen = nil
posted[1].fn({ link = HOOD }, {})
check(seen == nil, "and for no other: one registration serves them all, this caller asked for two")
local forbidden = { link = HOOD, IsForbidden = function() return true end }
Compat.HookTooltip(forbidden, "OnTooltipSetItem", onRetailItem)
posted[1].fn(forbidden, {})
check(seen == nil, "a forbidden tooltip is left alone, where writing a line would raise")

local function other() end
Compat.HookTooltip(retail, "OnTooltipSetItem", other)
Compat.HookTooltip(retail, "OnTooltipSetSpell", onRetailItem)
Compat.HookTooltip(retail, "OnTooltipSetUnit", onRetailItem)
check(#posted == 4, "another function, and the other two data types, each register once")
check(posted[3].kind == Enum.TooltipDataType.Spell and posted[4].kind == Enum.TooltipDataType.Unit,
      "spell and unit in their own types")
check(select(2, Compat.TooltipItem(retail)) == HOOD, "the item is read the way this client answers")
check(select(2, Compat.TooltipSpell(retail)) == 27967, "the spell too")
check(select(2, Compat.TooltipUnit(retail)) == "raid1", "and the unit")
check(select("#", Compat.TooltipItem(retail)) == 3, "with the id this client adds after the link")

-- A client with both: the reading follows the hook, and the hook took the frame's own script.
local hybrid = classicTip()
check(Compat.HookTooltip(hybrid, "OnTooltipSetItem", onItem) == true and hybrid.hooks.OnTooltipSetItem == onItem,
      "with both paths the frame's own script wins")
check(select(2, Compat.TooltipItem(hybrid)) == HOOD, "and the reading follows it, not the global table")
local quiet = { link = HOOD, GetItem = function() return nil end }
check(select(2, Compat.TooltipItem(quiet)) == HOOD, "a frame with nothing to say falls through instead of going quiet")

-- An event only some clients ever had, against one the addon expects everywhere.
local craft = { events = {} }
function craft:RegisterEvent(e)
  if e:find("^CRAFT") then error("unknown event") end
  self.events[e] = true
end
local errorsBefore = #errors
check(Compat.RegisterEvent(craft, "CRAFT_SHOW", true) == false, "an event this client lacks does not register")
check(GuildOS.State.missing["event CRAFT_SHOW"] == "expected" and #errors == errorsBefore,
      "it is remembered, and it is not an error")
check(not table.concat(GuildOS:ListStartupProblems(), "\n"):find("CRAFT_SHOW", 1, true),
      "a client being itself is not a start-up problem")
check(Compat.RegisterEvent(craft, "TRADE_SKILL_SHOW", true) == true and craft.events.TRADE_SKILL_SHOW,
      "where the event exists, expected changes nothing")
local always = { RegisterEvent = function() error("unknown event") end }
check(Compat.RegisterEvent(always, "GUILD_ROSTER_UPDATE") == false, "an event the addon expects everywhere is missing")
check(#errors == errorsBefore + 1 and table.concat(GuildOS:ListStartupProblems(), "\n"):find("GUILD_ROSTER_UPDATE", 1, true),
      "and that one is an error and a start-up problem, which is the difference expected makes")

-- And the guard CI runs keeps all of it out of the modules, as it does the item and spell APIs.
check(flags("local _, link = TooltipUtil.GetDisplayedItem(tip)") == 1, "a retail tooltip read outside Compat is a hit")
check(flags("TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, f)") == 2,
      "so are the registration and the data type it needs")
check(flags("local _, link = tip:GetItem()") == 1 and flags("local _, u = tip:GetUnit()") == 1,
      "and the Classic readers, as a method of anything but Compat")
check(flags("local _, link = GuildOS.Compat.TooltipItem(tip)") == 0, "while the wrapper itself is not")

-- ── 11. What WoW: Forever dropped for a namespace (issue #43) ─────────────
-- The retail client moved these to C_PartyInfo and C_Item and dropped the globals; Forever
-- has only the namespaced ones, so a direct call raised on the click.
do
  -- Named, not pairs(): a global that was nil must go back to nil, or later sections run on a fake.
  local NAMES = { "C_PartyInfo", "InviteUnit", "InviteByName", "C_Item", "GetItemQualityColor", "GetItemCount" }
  local saved = {}
  for _, k in ipairs(NAMES) do saved[k] = _G[k] end
  local invited = {}
  C_PartyInfo = { InviteUnit = function(n) invited[#invited + 1] = "C:" .. n end }
  InviteUnit = function(n) invited[#invited + 1] = "G:" .. n end
  GuildOS.Compat.InviteUnit("Ana Costa")
  C_PartyInfo = nil
  GuildOS.Compat.InviteUnit("Bob")
  InviteUnit, InviteByName = nil, function(n) invited[#invited + 1] = "B:" .. n end
  GuildOS.Compat.InviteUnit("Cy")
  InviteByName = nil
  check(invited[1] == "C:Ana Costa" and invited[2] == "G:Bob" and invited[3] == "B:Cy" and #invited == 3,
        "an invite goes through C_PartyInfo, and an old global only where it is all there is")
  check(pcall(GuildOS.Compat.InviteUnit, "Dee"), "with no invite API at all, nothing raises")

  C_Item = { GetItemQualityColor = function(q) return q / 10, 0.5, 0.25, "ff" end, GetItemCount = function() return 3 end }
  GetItemQualityColor, GetItemCount = function() return 9, 9, 9 end, function() return 9 end
  local r, g, b = GuildOS.Compat.GetItemQualityColor(4)
  check(r == 0.4 and g == 0.5 and b == 0.25 and GuildOS.Compat.GetItemCount(24490) == 3,
        "item quality colour and count come from C_Item when it has them")
  C_Item = nil
  check(GuildOS.Compat.GetItemQualityColor(4) == 9 and GuildOS.Compat.GetItemCount(24490) == 9,
        "and from the old globals where they are all there is")
  GetItemQualityColor, GetItemCount = nil, nil
  r, g, b = GuildOS.Compat.GetItemQualityColor(4)
  check(r == 1 and g == 1 and b == 1 and GuildOS.Compat.GetItemCount(24490) == 0,
        "with neither: white and none, rather than a raise")
  for _, k in ipairs(NAMES) do _G[k] = saved[k] end
end

print("compat-core: " .. checks .. " checks passed")
