-- The officers' raid data, run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua,
-- Modules/CoreManager.lua, Modules/RaidTracker.lua and the real LibSerialize and LibDeflate.
--
-- 1. With the Raid tracker switched off its db is never made: every RAID_DATA broadcast raised, and
--    so did the roster's and the export's questions. They answer nothing now.
-- 2. The five-minute rebroadcast sends only when the data changed, by its hash; a login, a manual
--    sync or a raid's end sends it whatever.
-- 3. A broadcast that changes no session runs no merge pass and no rebuild of attendance.
--
--   luajit tools/raid-data-sync.lua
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

local NOW = 1791000000
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function CreateFrame() return setmetatable({}, { __index = function() return function() end end }) end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
function UnitFullName(u) if u == "player" then return "Lead", "Er" end end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function UnitName() return "Lead", "Er" end
function GetRealmName() return "" end
function GetNormalizedRealmName() return "" end
function GetServerTime() return NOW end
function GetTime() return 1 end
time = os.time
function IsInGuild() return true end
function GetGuildInfo() return "Guild", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function GetGuildRosterInfo() end
local timers = 0
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end,
            NewTimer = function() timers = timers + 1; return { Cancel = function() end } end }
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}
local reg = {}
LibStub = setmetatable({ libs = reg, minors = {} }, { __call = function(_, n) return reg[n] end })
function LibStub:NewLibrary(n) if reg[n] then return nil end reg[n] = {}; return reg[n] end
function LibStub:GetLibrary(n) return reg[n] end
dofile(ADDON .. "/Libs/LibDeflate.lua")
dofile(ADDON .. "/Libs/LibSerialize.lua")
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/CoreManager.lua")
dofile(ADDON .. "/Modules/RaidTracker.lua")
GuildOS.IsOfficer = function() return true end
local RT = GuildOS.RaidTracker
local LS = LibStub("GuildOS-LibSerialize")

-- ── 1. The Raid tracker switched off ─────────────────────────────────────
GuildOS.db = { settings = {}, members = {}, altLinks = {}, cores = {} }
local data = LS:Serialize({ attendance = { [""] = { ["Ana Lima"] = { raids = 1, lastRaid = 1 } } },
  sessions = { [NOW - 100] = { startTime = NOW - 100, instanceID = 249, players = { ["Ana Lima"] = true } } },
  deletedSessions = {} })
for _, f in ipairs({
  { "HandleIncoming", function() RT:HandleIncoming(data) end },
  { "HandleDeleteIncoming", function() RT:HandleDeleteIncoming(LS:Serialize({ sessionID = 1 })) end },
  { "GetAttendance25ManPercent", function() return RT:GetAttendance25ManPercent("Ana Lima") end },
  { "GetAttendancePercent", function() return RT:GetAttendancePercent("Ana Lima") end },
  { "GetRecentSessions", function() return RT:GetRecentSessions(5) end },
  { "GetMissedStreak", function() return RT:GetMissedStreak("Ana Lima") end },
  { "ExportForTMB", function() return RT:ExportForTMB("") end },
  { "MergeDuplicateSessions", function() return RT:MergeDuplicateSessions() end },
  { "RebuildAttendanceFromSessions", function() return RT:RebuildAttendanceFromSessions() end },
}) do
  local ok, err = pcall(f[2])
  check(ok, "tracker off: " .. f[1] .. " raises nothing (" .. tostring(err) .. ")")
end
check(GuildOS.db.raidTracker == nil, "tracker off: a peer's broadcast makes no db")
check(timers == 0, "tracker off: and schedules no merge pass")

-- ── 2. The rebroadcast, only when it changed ─────────────────────────────
GuildOS.db.raidTracker = { sessions = {}, attendance = {}, deletedSessions = {}, currentGroupTag = "" }
local sent = {}
GuildOS.CommSystem = { MSG_TYPES = { RAID_DATA = "RD" }, SendMessage = function(_, _, d) sent[#sent + 1] = d end }
local S = GuildOS.db.raidTracker.sessions
S[NOW - 50] = { instanceID = 249, name = "Ony", size = 40, groupTag = "", startTime = NOW - 50, endTime = NOW,
  isGuildRaid = true, players = { ["Ana Lima"] = true, ["Bia Souza"] = true }, encounters = {} }
RT:BroadcastRaidData(true)
check(#sent == 1, "the first rebroadcast goes out")
local ok, payload = LS:Deserialize(sent[1])
check(ok and payload.sessions[NOW - 50] and payload.sessions[NOW - 50].peak == 2, "it carries each night's peak")
RT:BroadcastRaidData(true)
check(#sent == 1, "the same data is not sent again")
-- The same data in another table, filled in another order, hashes the same.
local players = {}
for _, k in ipairs({ "Bia Souza", "Ana Lima" }) do players[k] = true end
S[NOW - 50].players = players
RT:BroadcastRaidData(true)
check(#sent == 1, "nor when only the order its tables were filled in differs")
S[NOW - 50].players["Caio Reis"] = true
RT:BroadcastRaidData(true)
check(#sent == 2, "a change goes out")
RT:BroadcastRaidData()
check(#sent == 3, "a login or manual sync sends it whatever")

-- Over frames (#764): a job still being written gives way to a newer one, which keeps "send it whatever".
do
  local jobs, CS = {}, GuildOS.CommSystem
  CS.SerializeOver = function(_, v, stable, done)
    local job = { v = v, stable = stable, done = done }
    jobs[#jobs + 1] = job
    return job
  end
  local n = #sent
  RT:BroadcastRaidData()
  RT:BroadcastRaidData(true)
  check(#jobs == 2 and jobs[1].dropped and not jobs[2].dropped and jobs[2].stable, "a newer broadcast takes the older one's place")
  jobs[2].done(LS:SerializeEx({ stable = true }, jobs[2].v))
  check(#sent == n + 1, "and goes out unchanged, since somebody asked")
  RT:BroadcastRaidData(true)
  jobs[3].done(LS:SerializeEx({ stable = true }, jobs[3].v))
  check(#sent == n + 1 and sent[n + 1] == sent[n], "the same string as in one go, and unchanged it stays home")
  CS.SerializeOver = nil
end

-- ── 3. A broadcast that changes no session ──────────────────────────────
timers = 0
RT:HandleIncoming(sent[3])
check(timers == 0, "a peer's copy of what this client has runs no merge pass")
local peer = { attendance = {}, deletedSessions = {}, sessions = {
  [NOW - 30] = { instanceID = 249, size = 40, startTime = NOW - 30, players = { ["Duda Melo"] = true }, encounters = {} } } }
RT:HandleIncoming(LS:Serialize(peer))
check(timers == 1 and S[NOW - 30], "a night this client lacks is taken, and a merge pass scheduled")
timers = 0
RT:HandleIncoming(LS:Serialize({ deletedSessions = { [NOW - 30] = true } }))
check(timers == 1 and S[NOW - 30] == nil, "a deletion of a night this client has schedules one")
timers = 0
RT:HandleIncoming(LS:Serialize({ deletedSessions = { [NOW - 30] = true } }))
check(timers == 0, "the same deletion again does not")

print(("raid-data-sync: %d checks passed"):format(checks))
