-- A core renamed on the site keeps its tag, and the game's core follows it (guildos-web #928, web PR
-- #975), run against the real Core, Compat, Utils, CoreManager, Points and RaidTracker under a stubbed
-- client:
--
--   * renamed on Discord, the core is renamed here with its history: nights, attendance, points, the
--     raid's tag, an attendance bucket another officer already sent under the new name merged in;
--   * a core named by its tag ("momdwacht4", what 2.9.14 gave a Discord name that did not reduce to the
--     tag) takes its Discord name on the next import;
--   * a new name another core here has: the core keeps its own, the two never merged, the officer told
--     once, and the next package follows once the name is free;
--   * the same package again changes nothing;
--   * another officer's list with the old name (an older addon, or one whose client kept it) never
--     renames the core back, and a newer one is followed;
--   * another officer's raid data under the old name lands on the renamed core.
--
--   luajit -e 'ADDON="."' tools/core-rename-follow.lua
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

local printed, sent, handlers = {}, {}, {}
local NOW = 1790000000
local function load()
  printed, sent, handlers = {}, {}, {}
  DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
  function CreateFrame()
    local f = {}
    function f:RegisterEvent() end
    function f:UnregisterEvent() end
    function f:SetScript() end
    function f:Hide() end
    function f:Show() end
    return f
  end
  function hooksecurefunc() end
  function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
  WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
  function UnitName() return "Leader" end
  function GetRealmName() return "Firemaw" end
  function GetTime() return 1 end
  function GetServerTime() return NOW end
  time = os.time
  function IsInGuild() return true end
  function GetGuildInfo() return "Nucleo BR", "Rank", 1 end
  function GetNumGuildMembers() return 0 end
  function GetGuildRosterInfo() end
  function UnitClass() return "Mage", "MAGE" end
  function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
  C_Timer = { After = function() end,
              NewTicker = function() return { Cancel = function() end } end,
              NewTimer = function() return { Cancel = function() end } end }
  Enum = { SendAddonMessageResult = {} }
  StaticPopupDialogs = {}
  local registry = {}
  LibStub = setmetatable({
    NewLibrary = function(_, name) registry[name] = registry[name] or {}; return registry[name] end,
    GetLibrary = function(_, name) return registry[name] end,
    minor = 1,
  }, { __call = function(_, name) return registry[name] end })
  -- Raid data arrives as the table itself: the wire format is LibSerialize's own business.
  registry["GuildOS-LibSerialize"] = { Deserialize = function(_, d) return true, d end, Serialize = function(_, d) return d end }
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  GuildOS.db = { settings = { companion = true, officerMaxRank = 1 }, members = {}, altLinks = {}, cores = {},
                 raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" } }
  dofile(ADDON .. "/Libs/LibDeflate.lua")
  dofile(ADDON .. "/Modules/CompanionExport.lua")
  dofile(ADDON .. "/Modules/CompanionImport.lua")
  dofile(ADDON .. "/Modules/CoreManager.lua")
  GuildOS.SyncService = {
    On = function(_, domain, fn) handlers[domain] = fn end,
    Publish = function(_, domain, act, data) sent[#sent + 1] = { domain = domain, act = act, data = data } end,
    ShouldApply = function() return true end,
    SetRevision = function() end,
  }
  GuildOS.IsOfficerByName = function() return true end
  GuildOS.IsOfficer = function() return true end
  GuildOSInbox, GuildOSInboxAck = nil, nil
  dofile(ADDON .. "/Modules/Points.lua")
  GuildOS.Points:Initialize()
  dofile(ADDON .. "/Modules/RaidTracker.lua")
  GuildOS.CoreManager:Initialize()
  return GuildOS.CoreManager
end
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function said(text)
  local n = 0
  for _, m in ipairs(printed) do if m:find(text, 1, true) then n = n + 1 end end
  return n
end
local function package(at, cores)
  return { guild = "Nucleo BR", realm = "Firemaw", unlinked = 0, at = at, cores = cores }
end
local function moon(name)
  return { tag = "momdwacht4", name = name, size = 10,
           members = { { key = "Ana-Firemaw", name = "Ana", class = "PRIEST", slot = "healer" } } }
end
local function list(coreName, discordName, at)
  return { act = "discordList", data = { coreName = coreName, list = {}, tag = "momdwacht4", size = 10, at = at,
    discordName = discordName, seenAt = at } }
end
local TAKEN = "on Discord now, but another core here has that name"

-- ── A rename carries the core's whole history ─────────────────────────
local CM = load()
CM:ImportFromSite(package(1000, { moon("Mondwacht") }), 1000)
local core = GuildOS.db.cores["Mondwacht"]
check(core and core.discordTag == "momdwacht4" and count(GuildOS.db.cores) == 1,
  "a core is made under its Discord name, not its tag, when the two differ")
local rt = GuildOS.db.raidTracker
rt.sessions[1] = { groupTag = "Mondwacht", startTime = NOW }
rt.attendance["Mondwacht"] = { ["Ana-Firemaw"] = { raids = 3, lastRaid = 500 }, ["Bia-Firemaw"] = { raids = 1, lastRaid = 400 } }
-- Another officer followed first and sent attendance under the new name: one more night of Bia's.
rt.attendance["Nachtwacht"] = { ["Bia-Firemaw"] = { raids = 2, lastRaid = 900 } }
rt.currentGroupTag = "Mondwacht"
rt.corePick = { tag = "Mondwacht" }
CM:GetPointsDB("Mondwacht").standings.Ana = { current = 42 }
CM:SetLootRule("Mondwacht", { model = "rolls" })
CM:ImportFromSite(package(2000, { moon("Nachtwacht") }), 2000)
check(GuildOS.db.cores["Mondwacht"] == nil and GuildOS.db.cores["Nachtwacht"] == core and count(GuildOS.db.cores) == 1,
  "renamed on Discord, the same core under the new name, and no second core")
check(rt.sessions[1].groupTag == "Nachtwacht" and rt.currentGroupTag == "Nachtwacht" and rt.corePick.tag == "Nachtwacht",
  "its nights, the active core and the pick go along")
check(rt.attendance["Mondwacht"] == nil and rt.attendance["Nachtwacht"]["Ana-Firemaw"].raids == 3
  and rt.attendance["Nachtwacht"]["Bia-Firemaw"].raids == 2,
  "its attendance goes along, merged with what was already there under the new name, nothing left behind")
check(CM:GetPointsDB("Nachtwacht").standings.Ana.current == 42 and CM:GetLootRule("Nachtwacht").model == "rolls",
  "and its points and loot rule")
check(core.discordName == "Nachtwacht" and core.discordNameAt == 2000, "the Discord's name is remembered, with when")
check(GuildOS.Points:CoreNamed("Mondwacht") == "Nachtwacht", "the old name leads to the core")

-- ── The same package again: nothing changes ───────────────────────────
local before = {}
for k, v in pairs(core) do before[k] = v end
CM:ImportFromSite(package(2000, { moon("Nachtwacht") }), 2000)
CM:ImportFromSite(package(2000, { moon("Nachtwacht") }), 2000)
check(GuildOS.db.cores["Nachtwacht"] == core and count(GuildOS.db.cores) == 1 and rt.sessions[1].groupTag == "Nachtwacht"
  and rt.attendance["Nachtwacht"]["Ana-Firemaw"].raids == 3 and count(rt.attendance) == 1,
  "a re-import changes nothing")
check(core.discordName == before.discordName and core.discordNameAt == before.discordNameAt and core.name == "Nachtwacht",
  "not even what the core remembers")
-- Another officer's list from the same package: nothing either.
handlers["core.roster"](list("Nachtwacht", "Nachtwacht", 2000), "Officer-Firemaw")
check(GuildOS.db.cores["Nachtwacht"] == core and count(GuildOS.db.cores) == 1, "nor another officer's list of it")

-- ── An older client's list does not rename it back ─────────────────────
-- Its client kept the old name (an older addon, the new one taken there) and sends it with the same
-- package's time, or an older one.
handlers["core.roster"](list("Mondwacht", "Mondwacht", 2000), "Officer-Firemaw")
check(GuildOS.db.cores["Nachtwacht"] == core and GuildOS.db.cores["Mondwacht"] == nil,
  "a list of the same time with the old name does not rename it back")
handlers["core.roster"](list("Mondwacht", "Mondwacht", 1500), "Officer-Firemaw")
check(GuildOS.db.cores["Nachtwacht"] == core and GuildOS.db.cores["Mondwacht"] == nil,
  "nor an older one")
-- An addon from before the Discord name was sent: no name, so nothing to follow; its tag-named core
-- name lands on this one.
handlers["core.roster"]({ act = "discordList", data = { coreName = "momdwacht4", list = {}, tag = "momdwacht4", size = 10,
  at = 2000 } }, "Officer-Firemaw")
check(GuildOS.db.cores["Nachtwacht"] == core and count(GuildOS.db.cores) == 1,
  "an addon from before the Discord name, naming the core by its tag, lands on it")
-- A newer list from an officer who saw the next rename first is followed.
handlers["core.roster"](list("Sternwacht", "Sternwacht", 3000), "Officer-Firemaw")
check(GuildOS.db.cores["Sternwacht"] == core and GuildOS.db.cores["Nachtwacht"] == nil and core.discordNameAt == 3000,
  "a newer list with a new name is followed")
CM:ImportFromSite(package(2000, { moon("Nachtwacht") }), 2000)
check(GuildOS.db.cores["Sternwacht"] == core, "and the older package after it does not take it back")

-- ── Another officer's raid data under the old name lands on the core ──
GuildOS.RaidTracker:HandleIncoming({
  attendance = { Mondwacht = { ["Cid-Firemaw"] = { raids = 1, lastRaid = 950 } } },
  sessions = { [NOW - 10] = { groupTag = "Nachtwacht", startTime = NOW - 10, players = {} } },
})
check(rt.attendance["Mondwacht"] == nil and rt.attendance["Sternwacht"]["Cid-Firemaw"]
  and rt.sessions[NOW - 10].groupTag == "Sternwacht",
  "an officer who has not followed sends attendance and nights under an old name: they land on the core")
GuildOS.RaidTracker:HandleIncoming({ attendance = { Fremd = { ["Cid-Firemaw"] = { raids = 1 } } } })
check(rt.attendance["Fremd"] and rt.attendance["Sternwacht"]["Cid-Firemaw"].raids == 1,
  "a name this client does not know stays as it came")

-- ── A core named by its tag takes its Discord name ─────────────────────
-- What 2.9.14 left: "momdwacht4", the Discord name remembered with no time.
CM = load()
GuildOS.db.cores["momdwacht4"] = { name = "momdwacht4", members = {}, discordTag = "momdwacht4", discordName = "Mondwacht",
  points = { mode = "dkp", config = {}, standings = { Ana = { current = 9 } }, log = {}, appliedOps = {}, appliedCount = 0 } }
GuildOS.db.raidTracker.sessions[7] = { groupTag = "momdwacht4", startTime = NOW }
GuildOS.db.raidTracker.attendance["momdwacht4"] = { ["Ana-Firemaw"] = { raids = 4 } }
CM:ImportFromSite(package(1000, { moon("Mondwacht") }), 1000)
check(GuildOS.db.cores["Mondwacht"] and GuildOS.db.cores["momdwacht4"] == nil and count(GuildOS.db.cores) == 1
  and GuildOS.db.cores["Mondwacht"].points.standings.Ana.current == 9,
  "a core named by its tag is renamed to its Discord name on the next import, points along")
check(GuildOS.db.raidTracker.sessions[7].groupTag == "Mondwacht" and GuildOS.db.raidTracker.attendance["Mondwacht"]
  and GuildOS.db.raidTracker.attendance["momdwacht4"] == nil, "and its nights and attendance")
-- On another officer's client the list does the same, for one with no time remembered.
CM = load()
GuildOS.db.cores["momdwacht4"] = { name = "momdwacht4", members = {}, discordTag = "momdwacht4", discordName = "Mondwacht" }
handlers["core.roster"](list("Mondwacht", "Mondwacht", 1000), "Officer-Firemaw")
check(GuildOS.db.cores["Mondwacht"] and GuildOS.db.cores["momdwacht4"] == nil, "and from another officer's list too")
-- Linked by hand under an officers' name: kept.
CM = load()
GuildOS.db.cores["Quinta"] = { name = "Quinta", members = {}, discordTag = "momdwacht4", discordName = "Mondwacht", linkAt = 500 }
CM:ImportFromSite(package(1000, { moon("Nachtwacht") }), 1000)
check(GuildOS.db.cores["Quinta"] and GuildOS.db.cores["Nachtwacht"] == nil, "a core linked by hand keeps the officers' name")

-- ── A name another core here has: never merged ────────────────────────
CM = load()
GuildOS.db.cores["Nachtwacht"] = { name = "Nachtwacht", members = {},
  points = { mode = "dkp", config = {}, standings = { Ana = { current = 1 } }, log = {}, appliedOps = {}, appliedCount = 0 } }
GuildOS.db.raidTracker.attendance["Nachtwacht"] = { ["Zed-Firemaw"] = { raids = 8 } }
CM:ImportFromSite(package(1000, { moon("Mondwacht") }), 1000)
CM:GetPointsDB("Mondwacht").standings.Ana = { current = 50 }
GuildOS.db.raidTracker.attendance["Mondwacht"] = { ["Ana-Firemaw"] = { raids = 2 } }
CM:ImportFromSite(package(2000, { moon("Nachtwacht") }), 2000)
local mine, other = GuildOS.db.cores["Mondwacht"], GuildOS.db.cores["Nachtwacht"]
check(mine and other and mine.discordTag == "momdwacht4" and other.discordTag == nil and count(GuildOS.db.cores) == 2,
  "a new name another core has: the core keeps its old name, the other core stays as it is")
check(mine.points.standings.Ana.current == 50 and other.points.standings.Ana.current == 1
  and GuildOS.db.raidTracker.attendance["Nachtwacht"]["Ana-Firemaw"] == nil
  and GuildOS.db.raidTracker.attendance["Mondwacht"]["Ana-Firemaw"].raids == 2,
  "and their points and attendance are never merged")
check(said(TAKEN) == 1, "the officer is told once")
CM:ImportFromSite(package(2000, { moon("Nachtwacht") }), 2000)
check(said(TAKEN) == 1 and GuildOS.db.cores["Mondwacht"], "not again on the same package, and nothing changes")
handlers["core.roster"](list("Nachtwacht", "Nachtwacht", 2500), "Officer-Firemaw")
check(GuildOS.db.cores["Mondwacht"] and GuildOS.db.cores["Nachtwacht"] == other, "nor through another officer's list")
-- A core made while its Discord name is another core's is named by its tag, and follows once it is free.
GuildOS.db.cores["Neu"] = { name = "Neu", members = {} }
CM:ImportFromSite(package(3000, { moon("Nachtwacht"), { tag = "neu-1", name = "Neu", size = 10, members = {} } }), 3000)
check(GuildOS.db.cores["neu-1"] and GuildOS.db.cores["neu-1"].discordTag == "neu-1" and GuildOS.db.cores["Neu"].discordTag == nil,
  "a new core whose Discord name another core has is made under its tag")
check(CM:Rename("Nachtwacht", "Alt") and CM:Rename("Neu", "Alt Neu"), "the other cores renamed by the officers")
CM:ImportFromSite(package(3000, { moon("Nachtwacht"), { tag = "neu-1", name = "Neu", size = 10, members = {} } }), 3000)
check(GuildOS.db.cores["Nachtwacht"] == mine and GuildOS.db.cores["Neu"] and GuildOS.db.cores["neu-1"] == nil
  and GuildOS.db.cores["Alt"] == other, "once the names are free, the next import follows them")

-- ── Two renames in one package: Alfa to Beta, Beta to Gama ────────────
CM = load()
CM:ImportFromSite(package(1000, { { tag = "a", name = "Alfa", size = 10, members = {} },
  { tag = "b", name = "Beta", size = 10, members = {} } }), 1000)
CM:ImportFromSite(package(2000, { { tag = "a", name = "Beta", size = 10, members = {} },
  { tag = "b", name = "Gama", size = 10, members = {} } }), 2000)
check(GuildOS.db.cores["Beta"] and GuildOS.db.cores["Beta"].discordTag == "a" and GuildOS.db.cores["Gama"].discordTag == "b"
  and count(GuildOS.db.cores) == 2 and said(TAKEN) == 0, "a chain of renames settles in one import, saying nothing")

-- ── A blocked officer's backfill does not rename the others' core back (review of 0d82875) ──
-- Officer A: the Discord renamed Alfa to Beta, but A has an officers' Beta, so A's core stays Alfa.
-- A newer package (same names) moves A's mark on; its backfill must not tell B the core is "Alfa".
CM = load()
GuildOS.db.cores["Beta"] = { name = "Beta", members = {} }
local function ab(at, name) return package(at, { { tag = "alfa", name = name, size = 10, members = {} } }) end
CM:ImportFromSite(ab(1000, "Alfa"), 1000)
CM:ImportFromSite(ab(2000, "Beta"), 2000)
CM:ImportFromSite(ab(3000, "Beta"), 3000)
check(GuildOS.db.cores["Alfa"] and GuildOS.db.cores["Alfa"].discordTag == "alfa" and GuildOS.db.cores["Beta"].discordTag == nil,
  "officer A: the follow is blocked, the core keeps its old name")
sent = {}
GuildOS.State.coreBackfillAt = nil
CM:BackfillDiscord()
local backfill
for _, s in ipairs(sent) do if s.act == "discordList" and s.data.tag == "alfa" then backfill = s end end
check(backfill and backfill.data.at == 3000 and backfill.data.discordName == "Beta",
  "A's backfill says the Discord's name for the core, not the old one it is stuck on: " .. tostring(backfill and backfill.data.discordName))
-- Officer B followed at 2000.
CM = load()
CM:ImportFromSite(ab(1000, "Alfa"), 1000)
CM:ImportFromSite(ab(2000, "Beta"), 2000)
local bCore = GuildOS.db.cores["Beta"]
check(bCore and bCore.discordTag == "alfa", "officer B followed the rename")
handlers["core.roster"]({ act = "discordList", data = backfill.data }, "OfficerA-Firemaw")
check(GuildOS.db.cores["Beta"] == bCore and GuildOS.db.cores["Alfa"] == nil,
  "A's newer backfill does not rename B's core back")
-- A core from before `discordSiteName`, blocked: its old Discord name never goes out with a newer time.
CM = load()
GuildOS.db.cores["Alfa"] = { name = "Alfa", members = {}, discordTag = "alfa", discordName = "Alfa", discordNameAt = 1000 }
GuildOS.db.discordAt = 3000
sent = {}
CM:BackfillDiscord()
check(sent[1] and sent[1].data.at == 3000 and sent[1].data.discordName == nil,
  "a name older than the list's time is not sent with it")

-- ── A swap settles in one import (review of 0d82875) ─────────────────
CM = load()
CM:ImportFromSite(package(1000, { { tag = "a", name = "Alfa", size = 10, members = {} },
  { tag = "b", name = "Beta", size = 10, members = {} } }), 1000)
local coreA, coreB = GuildOS.db.cores["Alfa"], GuildOS.db.cores["Beta"]
CM:GetPointsDB("Alfa").standings.Ana = { current = 11 }
CM:GetPointsDB("Beta").standings.Ana = { current = 22 }
GuildOS.db.raidTracker.attendance["Alfa"] = { ["Ana-Firemaw"] = { raids = 1 } }
GuildOS.db.raidTracker.attendance["Beta"] = { ["Ana-Firemaw"] = { raids = 2 } }
local swap = package(2000, { { tag = "a", name = "Beta", size = 10, members = {} },
  { tag = "b", name = "Alfa", size = 10, members = {} } })
CM:ImportFromSite(swap, 2000)
check(GuildOS.db.cores["Beta"] == coreA and GuildOS.db.cores["Alfa"] == coreB and count(GuildOS.db.cores) == 2,
  "Alfa and Beta swapped on Discord: the two cores swap names here, in one import")
check(coreA.points.standings.Ana.current == 11 and coreB.points.standings.Ana.current == 22
  and GuildOS.db.raidTracker.attendance["Beta"]["Ana-Firemaw"].raids == 1
  and GuildOS.db.raidTracker.attendance["Alfa"]["Ana-Firemaw"].raids == 2,
  "each with its own points and attendance, none merged")
check(said(TAKEN) == 0 and GuildOS.db.cores["a"] == nil and GuildOS.db.cores["b"] == nil,
  "no notice, and no core left under the tag it stepped aside to")
CM:ImportFromSite(swap, 2000)
check(GuildOS.db.cores["Beta"] == coreA and GuildOS.db.cores["Alfa"] == coreB and said(TAKEN) == 0,
  "the same package again changes nothing")
-- After the swap, another officer whose client has not followed yet still calls core a "Alfa". Sent
-- with a's tag (review of 284ca07), it goes to core a, never to the core now called Alfa.
local ph = handlers["points"]
ph({ act = "delta", data = { entries = { { op = "sw-1", key = "Guildguy", delta = 5, core = "Alfa", coreTag = "a",
  kind = "award" } } } }, "Officer-Firemaw")
check(coreA.points.appliedOps["sw-1"] and coreA.points.standings.Guildguy and coreA.points.standings.Guildguy.current == 5
  and not coreB.points.appliedOps["sw-1"] and coreB.points.standings.Guildguy == nil,
  "a points entry tagged with a's tag under the old name Alfa goes to core a")
ph({ act = "snapshot", data = { core = "Alfa", coreTag = "a", mode = "dkp", config = {}, standings = { Snap = { current = 3 } },
  ops = { "sw-1" }, kind = "send" } },   -- an officer's Send to guild holding the entry above (launch blocker 1)
  "Officer-Firemaw")
check(coreA.points.standings.Snap and coreB.points.standings.Snap == nil, "and so does a snapshot")
GuildOS.RaidTracker:HandleIncoming({
  attendance = { Alfa = { ["Dan-Firemaw"] = { raids = 9, lastRaid = 1 } } },
  coreTags = { Alfa = "a" },
  sessions = { [NOW - 20] = { groupTag = "Alfa", coreTag = "a", startTime = NOW - 20, players = {} } },
})
local att = GuildOS.db.raidTracker.attendance
check(att["Beta"]["Dan-Firemaw"] and att["Alfa"]["Dan-Firemaw"] == nil
  and GuildOS.db.raidTracker.sessions[NOW - 20].groupTag == "Beta" and GuildOS.db.raidTracker.sessions[NOW - 20].coreTag == nil,
  "attendance and a night tagged with a's tag under the old name go to core a")
-- A client from before sends no tag: by the name, as always.
ph({ act = "delta", data = { entries = { { op = "sw-2", key = "Guildguy", delta = 1, core = "Alfa", kind = "award" } } } },
  "Officer-Firemaw")
check(coreB.points.appliedOps["sw-2"] and not coreA.points.appliedOps["sw-2"], "with no tag, by the name")
-- What this client sends carries the tag.
sent = {}
GuildOS.Points.Publish("delta", { entries = { { op = "sw-3", core = "Beta", key = "X", delta = 1 } } })
check(sent[1] and sent[1].data.entries[1].coreTag == "a", "an entry this client sends carries the core's tag")
sent = {}
GuildOS.CommSystem = { MSG_TYPES = { RAID_DATA = "RD" }, SendMessage = function(_, _, data) sent[#sent + 1] = data end }
GuildOS.db.raidTracker.sessions[NOW - 5] = { groupTag = "Beta", startTime = NOW - 5, players = {} }
GuildOS.RaidTracker:BroadcastRaidData()
check(sent[1] and sent[1].coreTags and sent[1].coreTags.Beta == "a" and sent[1].sessions[NOW - 5].coreTag == "a",
  "and so does the raid data, per core and per night")
GuildOS.CommSystem = nil
-- A core that keeps its name (linked by hand) is never stepped aside for a swap.
CM = load()
GuildOS.db.cores["Quinta"] = { name = "Quinta", members = {}, discordTag = "q", discordName = "Q Discord", linkAt = 500 }
GuildOS.db.cores["Sexta"] = { name = "Sexta", members = {}, discordTag = "s", discordName = "Sexta", discordNameAt = 1000 }
CM:ImportFromSite(package(2000, { { tag = "q", name = "Sexta", size = 10, members = {} },
  { tag = "s", name = "Quinta", size = 10, members = {} } }), 2000)
check(GuildOS.db.cores["Quinta"].discordTag == "q" and GuildOS.db.cores["Sexta"].discordTag == "s" and count(GuildOS.db.cores) == 2,
  "a core linked by hand keeps its name, and the other is not moved aside for it")

-- ── A chain ending on an officers' core is no cycle (review of 284ca07) ──
-- a to Beta waits on b; b to Gama is blocked by an officers' Gama for good. Nothing steps aside: a stays
-- Alfa, b stays Beta, and neither is pushed to its tag.
CM = load()
GuildOS.db.cores["Gama"] = { name = "Gama", members = {} }
CM:ImportFromSite(package(1000, { { tag = "a", name = "Alfa", size = 10, members = {} },
  { tag = "b", name = "Beta", size = 10, members = {} } }), 1000)
local chA, chB = GuildOS.db.cores["Alfa"], GuildOS.db.cores["Beta"]
CM:ImportFromSite(package(2000, { { tag = "a", name = "Beta", size = 10, members = {} },
  { tag = "b", name = "Gama", size = 10, members = {} } }), 2000)
check(GuildOS.db.cores["Alfa"] == chA and GuildOS.db.cores["Beta"] == chB and GuildOS.db.cores["a"] == nil
  and GuildOS.db.cores["a-2"] == nil and count(GuildOS.db.cores) == 3,
  "a chain blocked by an officers' core moves nothing aside: " .. table.concat((function()
    local n = {} for k in pairs(GuildOS.db.cores) do n[#n + 1] = k end table.sort(n) return n end)(), ","))
-- Once the officers' Gama is renamed, the next import moves both.
check(CM:Rename("Gama", "Outra"), "the officers' core renamed")
CM:ImportFromSite(package(2000, { { tag = "a", name = "Beta", size = 10, members = {} },
  { tag = "b", name = "Gama", size = 10, members = {} } }), 2000)
check(GuildOS.db.cores["Beta"] == chA and GuildOS.db.cores["Gama"] == chB, "and both follow once the name is free")

-- ── A reversed chain of four settles in one import, with no notice ────
CM = load()
local function chain(at, names)
  local out = {}
  for i, tag in ipairs({ "a", "b", "c", "d" }) do out[i] = { tag = tag, name = names[i], size = 10, members = {} } end
  return package(at, out)
end
CM:ImportFromSite(chain(1000, { "A", "B", "C", "D" }), 1000)
local was = {}
for _, n in ipairs({ "A", "B", "C", "D" }) do was[n] = GuildOS.db.cores[n] end
-- Listed so each rename waits on the one after it: A to B, B to C, C to D, D to E.
CM:ImportFromSite(chain(2000, { "B", "C", "D", "E" }), 2000)
check(GuildOS.db.cores["B"] == was.A and GuildOS.db.cores["C"] == was.B and GuildOS.db.cores["D"] == was.C
  and GuildOS.db.cores["E"] == was.D and GuildOS.db.cores["A"] == nil and count(GuildOS.db.cores) == 4,
  "a reversed chain of four renames settles in one import")
check(said(TAKEN) == 0, "with no notice")

print(string.format("core-rename-follow: %d checks passed", checks))
