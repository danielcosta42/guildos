-- Officers from the game (#464): until somebody sets the guild's officer threshold by hand, it is
-- rank 0 and every rank after it, without a gap, whose flags let it read officer chat. An officer's
-- client stamps and publishes what it reads, once, through the guildcfg "officers" sync, so every
-- client agrees; a hand-set threshold (also one stamped before 2.8) is never overwritten by a
-- detection; a client that cannot read the flags (WoW: Forever) keeps what it has and tells its
-- Guild Master once. Run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua,
-- Modules/CommSystem.lua and Modules/SyncService.lua.
--
--   luajit -e 'ADDON="."' tools/officer-chat-detect.lua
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

local printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
function CreateFrame()
  local f = {}
  function f:RegisterEvent() end
  function f:SetScript() end
  return f
end
function hooksecurefunc() end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetRealmName() return "Realm" end
local now, clock, combat = 1000000, 100, false
function GetServerTime() return now end
function GetTime() return clock end
function InCombatLockdown() return combat end
local afters = {}
C_Timer = { After = function(d, fn) afters[#afters + 1] = { at = clock + d, fn = fn } end,
            NewTicker = function() return { Cancel = function() end } end }
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}

-- The guild: five ranks, and the officer chat flag (the third) of each, which a test changes.
local ROSTER = { { "Gm", 0 }, { "Off", 1 }, { "Two", 2 }, { "Mem", 4 } }
local me = "Gm"
local LISTEN = { [1] = true, [2] = true, [3] = true, [4] = false, [5] = false }   -- by rankOrder (1-based)
local numRanks = 5
local tableApi = true
function UnitName() return me end
function IsInGuild() return true end
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i) local r = ROSTER[i]; if r then return r[1], "Rank", r[2] end end
function GetGuildInfo()
  for _, r in ipairs(ROSTER) do if r[1] == me then return "Guild", "Rank", r[2] end end
end
function GuildControlGetNumRanks() return numRanks end
C_GuildInfo = { GuildControlGetRankFlags = function(order)
  if not tableApi then return nil end
  return { true, true, LISTEN[order], LISTEN[order] }
end }
-- The older call, flags one by one: what a client without the table answers.
function GuildControlGetRankFlags(order) return true, true, LISTEN[order], LISTEN[order], false end

local registry, store, n = {}, {}, 0
LibStub = setmetatable({ NewLibrary = function(_, k) registry[k] = registry[k] or {}; return registry[k] end,
  GetLibrary = function(_, k) return registry[k] end },
  { __call = function(_, k) registry[k] = registry[k] or {}; return registry[k] end })
LibStub("GuildOS-LibSerialize").Serialize = function(_, t) n = n + 1; store["s" .. n] = t; return "s" .. n end
LibStub("GuildOS-LibSerialize").Deserialize = function(_, s) if store[s] then return true, store[s] end return false end
LibStub("LibDeflate").DecodeForWoWAddonChannel = function(_, s) return s end
LibStub("LibDeflate").DecompressDeflate = function(_, s) return s end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/CommSystem.lua")
dofile(ADDON .. "/Modules/SyncService.lua")
local CS, SS, Compat = GuildOS.CommSystem, GuildOS.SyncService, GuildOS.Compat
CS.pendingMessages = CS.pendingMessages or {}
local sent = {}
CS.SendMessage = function(_, msgType, data, target) sent[#sent + 1] = { t = msgType, data = data, target = target } end

local function client(who, settings)
  me = who
  GuildOS.db = { settings = settings or { officerMaxRank = 1 } }
  SS:Initialize()
  sent, printed = {}, {}
end
local function deliver(msg, sender)
  CS:OnMessageReceived("S:" .. msg.t .. ":" .. msg.data, "GUILD", sender)
end
local function officersSent()
  local out = {}
  for _, m in ipairs(sent) do
    local env = m.t == "SV" and store[m.data]
    if env and env.dom == "guildcfg" and env.act == "officers" then out[#out + 1] = m end
  end
  return out
end
local S = function() return GuildOS.db.settings end

-- ── 1. The flag: officer chat listen is the third, read both ways ────────
check(Compat.RankCanListenOfficerChat(2) == true and Compat.RankCanListenOfficerChat(3) == false,
  "the table's third flag says whether a rank reads officer chat")
tableApi = false
check(Compat.RankCanListenOfficerChat(2) == true and Compat.RankCanListenOfficerChat(3) == false,
  "and so does the older call's third value")
tableApi = true
check(Compat.RankCanListenOfficerChat(nil) == nil and Compat.RankCanListenOfficerChat(-1) == nil,
  "no rank, no answer")

-- ── 2. Detection: contiguous from 0, rank 0 always counts ───────────────
client("Gm")
check(GuildOS:DetectOfficerMaxRank() == 2, "ranks 0-2 read officer chat: the threshold is 2")
LISTEN[4] = true   -- rank 3 reads it, rank 4 does not
check(GuildOS:DetectOfficerMaxRank() == 3, "a rank more that reads it, a rank more")
LISTEN[3] = false  -- 0, 1 read it; 2 does not; 3 does again
check(GuildOS:DetectOfficerMaxRank() == 1, "a gap ends it: the rank after a gap is not an officer's")
LISTEN[1], LISTEN[2] = false, false
check(GuildOS:DetectOfficerMaxRank() == 0, "rank 0 always counts, whatever its flags")
LISTEN = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true }
check(GuildOS:DetectOfficerMaxRank() == 4, "every rank reading it: never past the number of ranks")
numRanks = 0
check(GuildOS:DetectOfficerMaxRank() == nil, "no ranks known yet: no answer")
numRanks = 5
LISTEN = { [1] = true, [2] = true, [3] = true, [4] = false, [5] = false }

-- ── 3. An officer's client stamps and publishes it, once ─────────────────
client("Gm")
check(not GuildOS:IsOfficerMaxRankManual(), "a threshold nobody set is not manual")
check(GuildOS:RunOfficerDetection() == true, "the GM's client takes what the game says")
check(S().officerMaxRank == 2 and S().officerMaxRankAt == now and S().officerMaxRankAuto == true,
  "stamped, and marked as the game's")
check(#officersSent() == 1, "and publishes it")
local detected = officersSent()[1]
check(store[detected.data].data.max == 2 and store[detected.data].data.auto == true,
  "the change says it follows the game")
check(GuildOS:RunOfficerDetection() == false and #officersSent() == 1, "a second read of the same flags sends nothing")
now = now + 10
check(GuildOS:RunOfficerDetection() == false and #officersSent() == 1, "nor later, while nothing changed")
LISTEN[4] = true
check(GuildOS:RunOfficerDetection() == true and S().officerMaxRank == 3 and #officersSent() == 2,
  "a rank given officer chat in the game goes out once more")
LISTEN[4] = false

-- A member's client takes it, and does not publish its own read.
client("Mem")
deliver(detected, "Gm")
check(S().officerMaxRank == 2 and S().officerMaxRankAuto == true, "a member's client takes the GM's read")
check(GuildOS:IsOfficerByName("Two") and not GuildOS:IsOfficerByName("Mem"), "and rank 2 is an officer there")
client("Mem")
check(GuildOS:RunOfficerDetection() == false and #officersSent() == 0, "a member's client never publishes")
check(GuildOS.State.officerDetected == 2, "but keeps what the game says, for the panels")

-- The default already matches: nothing to send.
LISTEN[3] = false
client("Gm")
check(GuildOS:RunOfficerDetection() == false and #officersSent() == 0 and S().officerMaxRankAt == nil,
  "the game saying what the default says sends nothing")
LISTEN[3] = true

-- ── 4. A threshold set by hand wins ────────────────────────────────────
client("Gm")
GuildOS:SetOfficerMaxRank(1)
local manual = officersSent()[1]
check(GuildOS:IsOfficerMaxRankManual() and store[manual.data].data.auto == nil, "an officer's click is manual")
sent = {}
check(GuildOS:RunOfficerDetection() == false and S().officerMaxRank == 1 and #officersSent() == 0,
  "the game's read does not fight it")

client("Off", { officerMaxRank = 1, officerMaxRankAt = now - 5000 })   -- stamped by a 2.7 client
check(GuildOS:IsOfficerMaxRankManual(), "a threshold stamped before 2.8 counts as set by hand")
check(GuildOS:RunOfficerDetection() == false and #officersSent() == 0, "so the read leaves it alone")
client("Off", { officerMaxRank = 3 })                                  -- ticked before #81, never shared
check(GuildOS:IsOfficerMaxRankManual() and GuildOS:RunOfficerDetection() == false, "as does one ticked on this account")

-- Over the wire: an officer's read arriving after a hand-set threshold, even newer, is not taken...
client("Off", { officerMaxRank = 1, officerMaxRankAt = now - 5000 })
now = now + 100
SS:Publish("guildcfg", "officers", { max = 2, auto = true }, { rev = now })
local lateRead = sent[1]
client("Mem", { officerMaxRank = 1, officerMaxRankAt = now - 5000 })
deliver(lateRead, "Off")
check(S().officerMaxRank == 1 and not S().officerMaxRankAuto, "a newer read never replaces a hand-set threshold")
-- ...and a hand-set one replaces a read, even an older one: a human said so.
client("Mem")
deliver(detected, "Gm")
check(S().officerMaxRankAuto == true, "a member holding the game's read")
deliver(manual, "Gm")
check(S().officerMaxRank == 1 and not S().officerMaxRankAuto, "takes the hand-set threshold over it")
client("Mem", { officerMaxRank = 2, officerMaxRankAt = now + 50, officerMaxRankAuto = true })
SS:Publish("guildcfg", "officers", { max = 3 }, { rev = now })
local olderManual = sent[1]
deliver(olderManual, "Gm")
check(S().officerMaxRank == 3 and not S().officerMaxRankAuto, "even one stamped before the read it replaces")

-- ── 5. "Use the game's officer chat permission" puts it back ─────────────
client("Gm", { officerMaxRank = 1, officerMaxRankAt = now - 5000 })
check(GuildOS:UseGameOfficerRanks() == true and S().officerMaxRank == 2 and S().officerMaxRankAuto == true,
  "the reset takes the game's read")
check(not GuildOS:IsOfficerMaxRankManual() and S().officerMaxRankHumanAt == S().officerMaxRankAt,
  "and is no longer manual, stamped as somebody's choice")
local reset = officersSent()[1]
check(store[reset.data].data.h == store[reset.data].rev, "the change carries that choice's stamp")
client("Mem", { officerMaxRank = 1, officerMaxRankAt = now - 5000 })
deliver(reset, "Gm")
check(S().officerMaxRank == 2 and S().officerMaxRankAuto == true, "a member holding the hand-set threshold takes the reset")
deliver(manual, "Gm")
check(S().officerMaxRank == 2, "and an older hand-set one arriving late does not undo it")
client("Mem")
check(GuildOS:UseGameOfficerRanks() == false and #officersSent() == 0, "a member cannot reset it")

-- ── 6. A client that cannot read the flags keeps what it has ────────────
tableApi = false
local oldCall = GuildControlGetRankFlags
GuildControlGetRankFlags = nil
check(Compat.RankCanListenOfficerChat(1) == nil, "no flags readable: no answer")
client("Gm")
check(GuildOS:DetectOfficerMaxRank() == nil, "nor a threshold")
check(GuildOS:RunOfficerDetection() == false and S().officerMaxRank == 1 and S().officerMaxRankAt == nil
  and #officersSent() == 0, "and nothing changes: rank 1 stays the officers'")
check(#printed == 1 and S().officerRanksHintShown == true, "the Guild Master is told once to set the ranks")
GuildOS:RunOfficerDetection()
check(#printed == 1, "only once")
check(GuildOS:UseGameOfficerRanks() == false, "and there is no game's permission to go back to")
client("Off")
GuildOS:RunOfficerDetection()
check(#printed == 0, "an officer who is not the Guild Master is not told")
client("Gm", { officerMaxRank = 2, officerMaxRankAt = now })
GuildOS:RunOfficerDetection()
check(#printed == 0, "nor a Guild Master whose ranks are already set")
-- WoW: Forever giving this rank's flags only: still no answer for the others.
C_GuildInfo.GuildControlGetRankFlags = function(order) if order == 1 then return { true, true, true, true } end end
tableApi = true
client("Gm")
check(GuildOS:DetectOfficerMaxRank() == nil, "only the player's own rank readable: no threshold")
C_GuildInfo.GuildControlGetRankFlags = function(order) return { true, true, LISTEN[order], LISTEN[order] } end
GuildControlGetRankFlags = oldCall

-- ── 7. When it runs: after the roster or the ranks, on one timer, out of combat ──
local function runDue()
  local due = afters
  afters = {}
  for _, t in ipairs(due) do if t.at <= clock then t.fn() else afters[#afters + 1] = t end end
end
client("Gm")
GuildOS.State.officerDetectHeld, GuildOS.State.officerDetectSettled = nil, nil
afters = {}
for _ = 1, 20 do GuildOS:ScheduleOfficerDetection() end
check(#afters == 1, "a burst of roster and rank events holds one timer, never one each")
check(S().officerMaxRankAt == nil, "nothing read at the event itself")
clock = clock + GuildOS.OFFICER_DETECT_SETTLE - 1
runDue()
check(S().officerMaxRankAt == nil, "not before the settle: the guild's own threshold may still be on its way")
clock = clock + 1
combat = true
runDue()
check(S().officerMaxRankAt == nil and #afters == 1, "not in combat: it waits for the next window")
combat = false
clock = clock + GuildOS.OFFICER_DETECT_GAP
runDue()
check(S().officerMaxRank == 2 and #officersSent() == 1 and #afters == 0, "out of combat, after the settle, once")
for _ = 1, 4 do
  GuildOS:ScheduleOfficerDetection()
  check(afters[1] and afters[1].at == clock + GuildOS.OFFICER_DETECT_GAP, "a later read waits the gap, not the settle")
  clock = clock + GuildOS.OFFICER_DETECT_GAP
  runDue()
end
check(#officersSent() == 1, "and the reads after it send nothing more")

print(("officer-chat-detect: %d checks passed"):format(checks))
