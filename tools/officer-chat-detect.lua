-- Officers from the game (#464): until somebody sets the guild's officer threshold by hand, it is
-- rank 0 and every rank after it, without a gap, whose flags let it read officer chat. Run against
-- the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Modules/CommSystem.lua and
-- Modules/SyncService.lua:
--   * only C_GuildInfo's per-rank call is read: the older global takes no rank (it reads the one
--     GuildControlSetRank selected), so with only that, nobody knows and nothing changes;
--   * only the Guild Master's client publishes the reading, once, on "offauto" with `top`: never on
--     "officers" nor with a `max` a 2.7 client would take, so whatever arrives on "officers" (also a
--     2.7 relay) is a hand-set threshold;
--   * hand-set beats the reading; hand-set against hand-set and reading against reading, newest wins;
--     the reset to the game's permission voids the hand-set thresholds stamped before it;
--   * other clients use their own reading only until the Guild Master's arrives, and never send it.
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
local ROSTER = { { "Gm", 0 }, { "Off", 1 }, { "Off2", 1 }, { "Two", 2 }, { "Mem", 4 } }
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
-- The older global takes no rank: it answers for the rank GuildControlSetRank selected, whatever it is
-- handed. Here that is rank 0's, every flag on: read rank by rank, every rank would look like an officer's.
function GuildControlGetRankFlags() return true, true, true, true, true end

local registry, store, n = {}, {}, 0
LibStub = setmetatable({ NewLibrary = function(_, k) registry[k] = registry[k] or {}; return registry[k] end,
  GetLibrary = function(_, k) return registry[k] end },
  { __call = function(_, k) registry[k] = registry[k] or {}; return registry[k] end })
LibStub("GuildOS-LibSerialize").Serialize = function(_, t) n = n + 1; store["s" .. n] = t; return "s" .. n end
LibStub("GuildOS-LibSerialize").Deserialize = function(_, s) if store[s] then return true, store[s] end return false end
LibStub("GuildOS-LibDeflate").DecodeForWoWAddonChannel = function(_, s) return s end
LibStub("GuildOS-LibDeflate").DecompressDeflate = function(_, s) return s end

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
local S = function() return GuildOS.db.settings end


local function sentActs()
  local out = {}
  for _, m in ipairs(sent) do
    local env = m.t == "SV" and store[m.data]
    if env and env.dom == "guildcfg" then out[#out + 1] = env end
  end
  return out
end
local function count(act)
  local c = 0
  for _, env in ipairs(sentActs()) do if env.act == act then c = c + 1 end end
  return c
end
local function last(act)
  local acts = sentActs()
  for i = #acts, 1, -1 do if acts[i].act == act then return acts[i] end end
end
local function deliverEnv(env, sender)
  n = n + 1
  store["e" .. n] = env
  CS:OnMessageReceived("S:SV:" .. "e" .. n, "GUILD", sender)
end
-- A message as a 2.7 client sends it: only "officers", with `max`.
local function plain(max, rev)
  return { v = 2, id = "p" .. max .. "-" .. rev .. "-" .. math.random(1, 1e9), dom = "guildcfg", act = "officers",
           rev = rev, data = { max = max } }
end

-- ── 1. The flag: officer chat listen is the third, from C_GuildInfo only ─
check(Compat.RankCanListenOfficerChat(2) == true and Compat.RankCanListenOfficerChat(3) == false,
  "the table's third flag says whether a rank reads officer chat")
check(Compat.RankCanListenOfficerChat(nil) == nil and Compat.RankCanListenOfficerChat(-1) == nil, "no rank, no answer")
local cgi = C_GuildInfo
C_GuildInfo = nil
check(Compat.RankCanListenOfficerChat(3) == nil and Compat.RankCanListenOfficerChat(4) == nil,
  "only the global that ignores its rank: no answer, never its selected rank's flags for every rank")
client("Gm")
check(GuildOS:DetectOfficerMaxRank() == nil, "so no threshold either, never 'every rank is an officer'")
check(GuildOS:RunOfficerDetection() == false and S().officerMaxRank == 1 and S().officerMaxRankAt == nil
  and #sentActs() == 0, "and nothing changes, nothing is sent")
check(#printed == 1 and S().officerRanksHintShown, "the Guild Master is told once to choose the ranks")
GuildOS:RunOfficerDetection()
check(#printed == 1, "only once")
C_GuildInfo = cgi

-- ── 2. Detection: contiguous from 0, rank 0 always counts ───────────────
client("Gm")
check(GuildOS:DetectOfficerMaxRank() == 2, "ranks 0-2 read officer chat: the threshold is 2")
LISTEN[4] = true
check(GuildOS:DetectOfficerMaxRank() == 3, "a rank more that reads it, a rank more")
LISTEN[3] = false
check(GuildOS:DetectOfficerMaxRank() == 1, "a gap ends it: the rank after a gap is not an officer's")
LISTEN[1], LISTEN[2] = false, false
check(GuildOS:DetectOfficerMaxRank() == 0, "rank 0 always counts, whatever its flags")
LISTEN = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true }
check(GuildOS:DetectOfficerMaxRank() == 4, "every rank reading it: never past the number of ranks")
numRanks = 0
check(GuildOS:DetectOfficerMaxRank() == nil, "no ranks known yet: no answer")
numRanks = 5
LISTEN = { [1] = true, [2] = true, [3] = true, [4] = false, [5] = false }
C_GuildInfo.GuildControlGetRankFlags = function(order) if order == 1 then return { true, true, true, true } end end
check(GuildOS:DetectOfficerMaxRank() == nil, "WoW: Forever giving only rank 0's flags: no answer")
C_GuildInfo.GuildControlGetRankFlags = function(order) return { true, true, LISTEN[order], LISTEN[order] } end

-- ── 3. Only the Guild Master publishes, once, and never as `max` ─────────
client("Gm")
check(GuildOS:RunOfficerDetection() == true, "the GM's client publishes its reading")
check(S().officerMaxRank == 2 and S().officerMaxRankAuto and S().officerMaxRankAt == nil and not GuildOS:IsOfficerMaxRankManual(),
  "and takes it, as the game's, with no hand-set stamp")
check(count("offauto") == 1 and count("officers") == 0, "on its own action, never on 'officers'")
local auto = last("offauto")
check(auto.data.max == nil and auto.data.top == 2, "carrying `top`, never a `max`")
local before = GuildOS.db
GuildOS.db = { settings = { officerMaxRank = 1 } }
GuildOS:OnOfficerMaxRankSync(auto)          -- where a 2.7 client hands an action it does not know
check(GuildOS.db.settings.officerMaxRank == 1 and GuildOS.db.settings.officerMaxRankAt == nil,
  "the officer threshold's handler (2.7's check: a `max`) drops it")
GuildOS.db = before
check(GuildOS:RunOfficerDetection() == false and count("offauto") == 1, "a second read of the same flags sends nothing")
GuildOS:PublishOfficerMaxRank()
check(count("offauto") == 2 and count("officers") == 0, "the GM re-sends it on the 5-minute sync, still not on 'officers'")
LISTEN[4] = true
check(GuildOS:RunOfficerDetection() == true and S().officerMaxRank == 3 and count("offauto") == 3,
  "a rank given officer chat in the game goes out once more")
local auto3 = last("offauto")
LISTEN[4] = false

client("Off")
check(GuildOS:RunOfficerDetection() == false and #sentActs() == 0, "an officer who is not the GM never publishes")
check(S().officerMaxRank == 2 and S().officerMaxRankAuto, "but uses its own reading while nothing came")
GuildOS:PublishOfficerMaxRank()
check(#sentActs() == 0, "and has nothing to re-send")
deliverEnv(auto3, "Gm")
check(S().officerMaxRank == 3 and S().officerAutoMax == 3, "the GM's reading replaces its own")
LISTEN[4] = false   -- this officer's client reads it differently
for _ = 1, 5 do GuildOS:RunOfficerDetection() end
check(S().officerMaxRank == 3 and #sentActs() == 0, "and a different reading here neither applies nor ping-pongs")
local other = { v = 2, id = "fake1", dom = "guildcfg", act = "offauto", rev = auto3.rev + 50, data = { top = 4 } }
deliverEnv(other, "Off")
check(S().officerMaxRank == 3, "a reading from an officer who is not the GM is not taken")
deliverEnv({ v = 2, id = "old1", dom = "guildcfg", act = "offauto", rev = auto3.rev - 50, data = { top = 1 } }, "Gm")
check(S().officerMaxRank == 3, "an older reading of the GM's arriving late does not undo a newer one")

client("Mem")
deliverEnv(auto, "Gm")
check(S().officerMaxRank == 2 and GuildOS:IsOfficerByName("Two") and not GuildOS:IsOfficerByName("Mem"),
  "a member's client takes the GM's reading: rank 2 is an officer there")
check(GuildOS:RunOfficerDetection() == false and #sentActs() == 0, "and never publishes")

-- ── 4. Hand-set wins; everything on 'officers' is hand-set ──────────────
-- A 2.7 officer relays the guild's hand-set value on its 5-minute sync, with the stamp it holds.
client("Mem")
deliverEnv(plain(1, now - 5000), "Off")
deliverEnv(auto, "Gm")
check(S().officerMaxRank == 1 and GuildOS:IsOfficerMaxRankManual(), "a hand-set value holds against the GM's reading")
deliverEnv(plain(1, now - 5000), "Off")
check(S().officerMaxRank == 1 and S().officerAutoMax == 2, "the relay at the same stamp changes nothing; the reading waits")
client("Mem")
deliverEnv(auto, "Gm")
deliverEnv(plain(4, now + 10), "Off")
check(S().officerMaxRank == 4 and GuildOS:IsOfficerMaxRankManual(), "a 2.7 client's newer plain value is hand-set: it wins")
deliverEnv(plain(3, now + 5), "Off")
check(S().officerMaxRank == 4, "hand-set against hand-set: newest wins, as in 2.7")

-- A fresh 2.8 officer cannot override the guild's hand-set value, at any stamp.
client("Off")
GuildOS:RunOfficerDetection()
check(S().officerMaxRank == 2 and #sentActs() == 0, "a fresh officer's client reads 2 for itself, sends nothing")
deliverEnv(plain(1, now - 9000), "Off2")
check(S().officerMaxRank == 1 and GuildOS:IsOfficerMaxRankManual(), "and takes the guild's older hand-set value")
GuildOS:RunOfficerDetection()
GuildOS:PublishOfficerMaxRank()
check(S().officerMaxRank == 1 and count("offauto") == 0 and last("officers").data.max == 1,
  "it re-sends the hand-set value, never its reading")
client("Gm", { officerMaxRank = 1, officerMaxRankAt = now - 9000 })   -- the GM itself, fresh on 2.8
GuildOS:RunOfficerDetection()
check(S().officerMaxRank == 1 and count("officers") == 0 and count("offauto") == 1,
  "even the GM's reading leaves the hand-set value in force and goes out on its own action only")

-- ── 5. "Use the game's officer chat permission" voids the hand-set value ─
client("Gm", { officerMaxRank = 1, officerMaxRankAt = now - 5000 })
check(GuildOS:UseGameOfficerRanks() == true and S().officerMaxRank == 2 and S().officerMaxRankAuto
  and S().officerMaxRankAt == nil and not GuildOS:IsOfficerMaxRankManual(), "the reset puts the game's reading in force")
local reset = last("offreset")
check(reset and reset.data.max == nil and count("officers") == 0, "it goes out on its own action, with no `max`")
client("Mem")
deliverEnv(plain(1, now - 5000), "Off")
deliverEnv(auto, "Gm")
deliverEnv(reset, "Off")
check(S().officerMaxRank == 2 and not GuildOS:IsOfficerMaxRankManual(), "a member holding the old hand-set value follows the reset")
deliverEnv(plain(1, now - 5000), "Off")
check(S().officerMaxRank == 2, "and a 2.7 client's relay of the voided value, at its old stamp, does not bring it back")
now = now + 100
deliverEnv(plain(3, now), "Off")
check(S().officerMaxRank == 3 and GuildOS:IsOfficerMaxRankManual(), "a hand-set change made after the reset wins again")
client("Mem")
check(GuildOS:UseGameOfficerRanks() == false and #sentActs() == 0, "a member cannot reset it")
client("Mem", { officerMaxRank = 3 })        -- ticked on this account before #81
check(GuildOS:IsOfficerMaxRankManual(), "a local choice from before #81 counts as hand-set")
GuildOS:RunOfficerDetection()
check(S().officerMaxRank == 3, "and the reading leaves it alone")

-- ── 6. When it runs: after the roster or the ranks, on one timer, out of combat ──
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
check(count("offauto") == 0, "nothing read at the event itself")
clock = clock + GuildOS.OFFICER_DETECT_SETTLE - 1
runDue()
check(count("offauto") == 0, "not before the settle: the guild's own threshold may still be on its way")
clock = clock + 1
combat = true
runDue()
check(count("offauto") == 0 and #afters == 1, "not in combat: it waits for the next window")
combat = false
clock = clock + GuildOS.OFFICER_DETECT_GAP
runDue()
check(S().officerMaxRank == 2 and count("offauto") == 1 and #afters == 0, "out of combat, after the settle, once")
for _ = 1, 4 do
  GuildOS:ScheduleOfficerDetection()
  check(afters[1] and afters[1].at == clock + GuildOS.OFFICER_DETECT_GAP, "a later read waits the gap, not the settle")
  clock = clock + GuildOS.OFFICER_DETECT_GAP
  runDue()
end
check(count("offauto") == 1, "and the reads after it send nothing more")

print(("officer-chat-detect: %d checks passed"):format(checks))
