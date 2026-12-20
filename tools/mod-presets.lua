-- The moderation presets as saved Bulk actions rule sets (audit B8), run against the real Modules/BulkActions.lua and
-- Modules/ModPresets.lua: unknown attendance is no low attendance, the safe list and the rank limits hold, the promote
-- threshold is the one Suggestions read (80), Apply queues in Bulk actions.
--
--   lua5.1 -e 'ADDON="."' tools/mod-presets.lua
ADDON = ADDON or "."
local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then io.stderr:write("FAIL: " .. what .. "\n"); os.exit(1) end
end
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), db = { settings = {} } }
GuildOS.Finite = function(v) v = tonumber(v); if v and v == v and v > -math.huge and v < math.huge then return v end end
function GuildOS:IsOfficer() return true end
function GuildOS:GetSetting(k) return self.db.settings[k] end
function GuildOS:KeyOfRosterName(n) return n end
function GuildOS:Print() end
GuildOS.Compat = { PlayerName = function() return "Me" end }
dofile(ADDON .. "/Modules/BulkActions.lua")
dofile(ADDON .. "/Modules/ModPresets.lua")
local MP, BA = GuildOS.ModPresets, GuildOS.BulkActions
GuildOS.db.modPresets = { { type = "promote_regulars", name = "x", thresholds = { minAttendance = 90 } } }
MP:Initialize()
check(MP:PromoteAttendance() == 80 and MP.TYPES.promote_regulars.defaults.minAttendance == 80,
  "the old 90% default becomes the 80% Suggestions use")
check(MP:GetAction({ type = "trial_cleanup" }) == "remove", "a clean-up is a Bulk removal")
local ctx = { myRank = 1, lowestRank = 9, meKey = "Me" }
local trials = { type = "trial_cleanup", thresholds = { minDays = 14, maxAttendance = 50 } }
local out = MP.Match(trials, {
  { key = "A", rankIndex = 8, trial = true, trialDays = 20, attendance = 10 },
  { key = "B", rankIndex = 8, trial = true, trialDays = 20 },
  { key = "C", rankIndex = 8, trial = true, trialDays = 20, attendance = 50 },
  { key = "D", rankIndex = 8, trial = true, trialDays = 5, attendance = 0 },
  { key = "E", rankIndex = 8, attendance = 0 },
}, ctx, 1)
check(#out == 1 and out[1].key == "A", "a trial with no raids tracked is not a removal; only a known low one past its days")
local purge = { type = "purge_inactive", thresholds = { days = 30, minRankIndex = 4 } }
out = MP.Match(purge, {
  { key = "A", rankIndex = 5, daysOffline = 40 }, { key = "S", rankIndex = 5, daysOffline = 40, safe = true },
  { key = "O", rankIndex = 1, daysOffline = 99 }, { key = "R", rankIndex = 3, daysOffline = 99 },
  { key = "Me", rankIndex = 6, daysOffline = 99 }, { key = "N", rankIndex = 6, daysOffline = 10 },
}, ctx, 1)
check(#out == 1 and out[1].key == "A", "the safe list, my rank, the preset's rank floor and the days all hold")
local promo = { type = "promote_regulars", thresholds = { minAttendance = 80 } }
out = MP.Match(promo, {
  { key = "A", rankIndex = 5, attendance = 80 }, { key = "B", rankIndex = 5, attendance = 79 },
  { key = "T", rankIndex = 5, attendance = 95, trial = true }, { key = "U", rankIndex = 5 },
  { key = "S", rankIndex = 5, attendance = 99, safe = true }, { key = "X", rankIndex = 2, attendance = 99 },
}, ctx, 1)
local got = {}
for _, m in ipairs(out) do got[m.key] = true end
check(got.A and got.S and not got.B and not got.T and not got.U and not got.X,
  "promotion at 80%: not a trial, not unknown, not up to my rank; the safe list may still be promoted")
-- "Promote after days in rank" (specs/salao/manutencao-roster.md): the rank, the days in it, the days in the guild.
local rankTime = { type = "promote_rank_time", thresholds = { days = 30, rankIndex = 5, tenureDays = 0 } }
check(MP:GetAction(rankTime) == "promote", "the ready preset promotes")
out = MP.Match(rankTime, {
  { key = "A", rankIndex = 5, rankDays = 30 }, { key = "B", rankIndex = 5, rankDays = 29 },
  { key = "C", rankIndex = 5 }, { key = "D", rankIndex = 6, rankDays = 99 },
  { key = "T", rankIndex = 5, rankDays = 99, trial = true },
}, ctx, 1)
check(#out == 1 and out[1].key == "A", "who has been 30 days in that rank: not fewer, not unknown, not another rank, not a trial")
rankTime.thresholds.tenureDays = 100
out = MP.Match(rankTime, { { key = "A", rankIndex = 5, rankDays = 30, tenureDays = 99 },
  { key = "B", rankIndex = 5, rankDays = 30, tenureDays = 100 } }, ctx, 1)
check(#out == 1 and out[1].key == "B", "and the days in the guild when set")
local seededTypes = {}
for _, p in ipairs(GuildOS.db.modPresets) do seededTypes[p.type] = (seededTypes[p.type] or 0) + 1 end
check(seededTypes.promote_rank_time == 1, "an older guild gets the ready preset once")
-- The purge reads the player's alts as the Inactivity screen says (RosterMaint:CountAlts), when that module is here.
GuildOS.RosterMaint = { CountAlts = function() return true end }
check(MP.BulkRules(purge).countAlts == true, "the purge counts the player's alts with the setting on")
GuildOS.RosterMaint = nil
-- Apply: into Bulk actions' queue, run on the Presets screen itself (#1393): never the Bulk tab, never the Bulk
-- panel's confirmed queue (the one that packs several a press and binds a key, ADR-0066).
local started, opened, refreshed = nil, 0, 0
local queue
GuildOS.UI = { OpenWindow = function() opened = opened + 1 end }
GuildOS.SafeCall = function(_, f, ...) return f(...) end
BA.StartListAndSay = function() error("Apply must not go through StartListAndSay: it opens the Bulk tab") end
BA.Start = function() error("Apply must not start the Bulk panel's confirmed queue") end
BA.StartList = function(_, action, list) started = { action, list }; queue = { action = action, list = true, items = {} }; return true end
BA.Queue = function() return queue end
BA.ListFor = function(_, keys) return keys end
MP.uiRefresh = function() refreshed = refreshed + 1 end
check(MP:ApplyPreset(trials, { { name = "A", key = "A" } }) and started[1] == "remove" and started[2][1] == "A",
  "Apply queues the members in Bulk actions")
check(opened == 0, "Apply does not open the Bulk actions tab: the officer stays on Presets")
check(queue.list == true and not queue.explicit, "a preset's queue is a list queue: one member a press, no key")
check(MP:Running() == trials and refreshed == 1, "the Presets screen knows the preset whose queue runs, and redraws")
queue = nil
check(MP:Running() == nil, "the queue stopped (here or in Bulk actions): no preset runs")
-- A refusal (another queue still running) says why and starts nothing.
local said = {}
GuildOS.Print = function(_, m) said[#said + 1] = m end
BA.StartList = function() return false, "busy" end
check(not MP:ApplyPreset(trials, { { name = "A", key = "A" } }) and MP:Running() == nil and #said == 1,
  "another queue running: nothing starts, and the reason is said")
-- The Presets screen never presses the secure Next itself: it only docks it (BulkNext.Borrow).
local src = io.open(ADDON .. "/UI/ManagementPanel.lua"):read("*a")
check(src:find("BN.Borrow(slot)", 1, true) and not src:find(":Click(", 1, true) and not src:find("GuildOSBulkNext", 1, true),
  "the runner docks the one secure Next button and never clicks it")
print(("mod-presets: %d checks passed"):format(checks))
