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
-- Saved presets: any Bulk actions rule set kept under a name. The real queue from here on.
do
  dofile(ADDON .. "/Modules/BulkActions.lua")
  BA = GuildOS.BulkActions
  local NOW = 1794000000
  local officer = true
  function GuildOS:IsOfficer() return officer end
  function GetServerTime() return NOW end
  GuildOS.GetPlayerKey = function(_, n) return n end
  GuildOS.CutBytes = function(_, s, n) return s:sub(1, n) end
  GuildOS.Compat.InCombat = function() return false end
  said = {}
  local ranks = { { index = 0, name = "Boss" }, { index = 1, name = "Officer" }, { index = 5, name = "Raider" }, { index = 6, name = "Member" } }
  GuildOS.GuildManager = { GetRanks = function() return ranks end,
    GetRankName = function(_, i) for _, r in ipairs(ranks) do if r.index == i then return r.name end end end }
  local roster = {}
  local RULES = { days = "31", ranks = { 5 }, target = 6, level = "junk", rankDaysMin = "" }
  BA.Collect = function() local o = {}; for i, m in ipairs(roster) do local c = {}; for k, v in pairs(m) do c[k] = v end; o[i] = c end; return o end
  BA.Context = function() return { myRank = 1, lowestRank = 6, meKey = "Me" } end
  BA.Allowed = function() return true end
  BA._BoxUI, BA.Refresh, BA.Typed, BA.OpenBox = function() end, function() end, function() return false end, function() end
  BA._Queue = function(self, q, list) q.items = list; self.q = q end
  BA.Queue = function(self) return self.q end
  BA.Busy = function(self) return self.q ~= nil end
  GuildOS.db.modPresets = {}
  -- Saving.
  local i = MP:SavePreset("  Back to Member ", "demote", RULES)
  local p = GuildOS.db.modPresets[1]
  check(i == 1 and p.type == "saved" and p.action == "demote" and MP:Name(p) == "Back to Member", "a rule set is saved under its name")
  check(p.rules.days == 31 and p.rules.ranks[1] == 5 and p.rules.target == 6 and p.rules.level == nil and p.rules.rankDaysMin == nil,
    "only the rules the Bulk screen knows are kept, as numbers")
  check(MP:GetAction(p) == "demote" and MP.When(p) == "hand", "it keeps its action and runs by hand until told otherwise")
  RULES.days = 45
  check(MP:SavePreset("back to member", "demote", RULES) == 1 and #GuildOS.db.modPresets == 1 and p.rules.days == 45
    and MP:SavePreset("Back to Member", "demote", RULES) == 1,
    "the same name replaces that preset")
  check(select(2, MP:SavePreset("Everyone", "remove", {})) == "rule", "no rule, no preset: never the whole guild")
  check(select(2, MP:SavePreset("  ", "demote", RULES)) == "name", "a preset has a name")
  officer = false
  check(MP:SavePreset("Mine", "demote", RULES) == false and #GuildOS.db.modPresets == 1, "officers only")
  officer = true
  -- The preset's name cannot take a ready preset over.
  MP:AddPreset("trial_cleanup")
  check(MP:SavePreset(MP.TYPES.trial_cleanup.name, "remove", { days = 90 }) == 3, "a ready preset is never replaced by a saved one")
  check(MP:MovePreset(3) and MP:Name(GuildOS.db.modPresets[2]) == MP.TYPES.trial_cleanup.name and GuildOS.db.modPresets[2].type == "saved"
    and not MP:MovePreset(1), "a preset moves up one place, the first not")
  MP:RemovePreset(3); MP:RemovePreset(2)
  -- Who it picks: the same Match as the Bulk screen's.
  roster = { { key = "A", name = "A", fullName = "A", rankIndex = 5, daysOffline = 50 }, { key = "B", name = "B", fullName = "B", rankIndex = 5, daysOffline = 40 },
    { key = "S", name = "S", fullName = "S", rankIndex = 5, daysOffline = 80, safe = true }, { key = "W", name = "W", fullName = "W", rankIndex = 5, daysOffline = 80, away = "2030-01-01" },
    { key = "N", name = "N", fullName = "N", rankIndex = 5 }, { key = "O", name = "O", fullName = "O", rankIndex = 5, online = true } }
  local rows, more = MP:GetMatches(p)
  check(#rows == 1 and rows[1].key == "A" and rows[1].member.rankIndex == 5, "45 days, that rank, not the safe list nor a declared absence")
  check(#more.unknown == 1 and more.unknown[1] == "N", "whose last visit nobody knows is told apart from who does not meet the rule")
  -- Leaving someone out for a while.
  check(MP:SkipMember(p, "A", 30) and #MP:GetMatches(p) == 0 and select(2, MP:GetMatches(p)).skipped == 1, "a member is left out of one preset")
  NOW = NOW + 31 * 86400
  check(#MP:GetMatches(p) == 1 and next(p.skips) == nil, "for its days only, and then forgotten")
  MP:SkipMember(p, "A", 30); MP:ClearSkips(p)
  check(#MP:GetMatches(p) == 1, "or until brought back")
  -- Apply: the Bulk screen's confirmed queue (ADR-0066): only with the exact list its question showed.
  local shown = MP:Members(MP:GetMatches(p))
  check(MP:StartSaved(p, shown) and BA.q.explicit and BA.q.target == 6 and BA.q.rules.days == 45 and BA.q.items[1].key == "A" and MP:Running() == p,
    "a confirmed saved preset is a Bulk actions queue: its rules checked again, on to its rank")
  check(not MP:StartSaved(p, shown), "never over a queue that is running")
  BA.q = nil
  check(not MP:StartSaved(p, nil) and BA.q == nil, "and never without the list that was shown")
  -- When it looks by itself.
  check(MP:SetWhen(p, "login") and MP.IsDue(p, NOW, true) and not MP.IsDue(p, NOW, false), "at login")
  check(MP:SetWhen(p, "hours", 6) and MP.IsDue(p, NOW, false), "every 6 hours: at once the first time")
  p.lastRun = NOW - 5 * 3600
  check(not MP.IsDue(p, NOW, true) and MP.IsDue(p, NOW + 3600, false), "and then 6 hours after the last look")
  check(MP:SetWhen(p, "hours", 0) and p.hours == 1 and not MP:SetWhen(p, "always"), "an hour at least; nothing it does not know")
  local asked = {}
  MP.askUI = function(preset, list) asked[#asked + 1] = { preset, list } end
  said = {}
  p.lastRun = nil
  MP:RunDue(false)
  check(#asked == 0 and BA.q == nil and #said == 1 and said[1]:find("Back to Member", 1, true) and p.lastRun == NOW, "told in the chat, nothing started")
  MP:RunDue(false)
  check(#said == 1, "not again before its time")
  MP:SetAsk(p, true)
  p.lastRun = nil
  MP:RunDue(false)
  check(#asked == 1 and asked[1][1] == p and asked[1][2][1].key == "A" and BA.q == nil, "or asked, with the list; the officer's yes starts it, never the clock")
  -- The first preset that picks a member keeps them.
  MP:SavePreset("Gone", "remove", { days = 40 })
  local gone = GuildOS.db.modPresets[2]
  MP:SetWhen(gone, "login"); MP:SetWhen(p, "login"); MP:SetAsk(p, false)
  said = {}
  MP:RunDue(true)
  check(#said == 2 and MP:Told(gone) == 1 and MP:Told(p) == 1, "A goes to the first preset only; the second tells of B alone")
  officer = false; said = {}
  MP:RunDue(true)
  check(#said == 0, "nothing for who is not an officer")
  officer = true
  BA.q = {}; MP:SetAsk(p, true); asked = {}; said = {}
  MP:RunDue(true)
  check(#asked == 0 and #said == 2, "no question over a queue that is running: told instead")
  BA.q = nil
  -- One question at a time: with one on screen or waiting for its turn, the next is told.
  asked = {}; said = {}
  MP.askOpen = function() return true end
  MP:RunDue(true)
  check(#asked == 0 and #said == 2, "a bulk question is already open: told, never drawn over it")
  MP.askOpen = nil
  -- A login's look that could not be done (combat, or the ranks not here yet) is done at the next tick.
  asked = {}; said = {}
  GuildOS.Compat.InCombat = function() return true end
  MP:RunDue(true)
  GuildOS.Compat.InCombat = function() return false end
  local all = ranks
  ranks = {}
  MP:RunDue(false)
  check(#said == 0 and #asked == 0, "in combat, or before the guild's ranks are known: not yet")
  ranks = all
  MP:RunDue(false)
  check(#asked == 1 and #said == 1, "then the login's look, late")
  MP:RunDue(false)
  check(#asked == 1 and #said == 1, "and once")
  -- The ranks are kept by name: the game numbers them again when one is added or taken away.
  ranks = { { index = 0, name = "Boss" }, { index = 1, name = "Officer" }, { index = 5, name = "New" }, { index = 6, name = "Raider" }, { index = 7, name = "Member" } }
  local r = MP.BulkRules(p)
  check(r.ranks[1] == 6 and r.target == 7 and p.rules.ranks[1] == 5, "a rank added above: the preset still means Raider, and moves to Member")
  rows = MP:GetMatches(p)
  check(#rows == 0, "never who has the old number now")
  check(MP:SavedSummary(p):find("Raider", 1, true) and MP:SavedSummary(p):find("> Member", 1, true) and not MP:SavedSummary(p):find("New", 1, true), "and says so")
  ranks[4].name = "Veteran"
  local none, lost = MP.BulkRules(p)
  check(none == nil and lost.ranks and not lost.target and lost.names == "Raider", "a rank that is gone: no rules at all, never any rank")
  rows, more = MP:GetMatches(p)
  check(#rows == 0 and more.lost == "Raider", "it picks nobody and says which")
  check(#MP.Match(p, { { key = "Z", rankIndex = 6, daysOffline = 99 } }, { myRank = 1, lowestRank = 7, meKey = "Me" }, 1) == 0, "in no way")
  check(not MP:StartSaved(p, shown) and BA.q == nil, "nor starts")
  said = {}; asked = {}
  MP:RunDue(true)
  check(#asked == 0 and #said == 2 and (said[1] .. said[2]):find("Raider", 1, true), "looking by itself it says so")
  local open = MP.Resolve(p)
  check(open.ranks == nil and open.target == 7 and open.days == 45, "what is still known opens in the screen, for the officer to pick the rest")
  ranks = all
  check(MP.BulkRules(p).ranks[1] == 5, "back again: as it was")
  -- Shared as text.
  local LS = { Serialize = function(_, t) MP._box = t; return "body" end, Deserialize = function() return true, MP._box end }
  local LD = { CompressDeflate = function(_, x) return x end, EncodeForPrint = function(_, x) return x end,
    DecodeForPrint = function(_, x) return x end, DecompressDeflate = function(_, x) return x end }
  LibStub = function(n) return n == "GuildOS-LibSerialize" and LS or LD end
  local text = MP:Export(p)
  check(text:find("^GOSPRE1:"), "a preset leaves as a line of text")
  GuildOS.db.modPresets = {}
  check(MP:Import("  " .. text .. "\n") == 1, "and comes in from one")
  local q = GuildOS.db.modPresets[1]
  MP:SetWhen(q, "login")
  check(MP:Import(text) == 2 and GuildOS.db.modPresets[2].name == "Back to Member 2" and MP:Import(text) == 3
    and GuildOS.db.modPresets[3].name == "Back to Member 3" and MP.When(q) == "login" and MP.When(GuildOS.db.modPresets[2]) == "hand",
    "one of a name taken comes in beside it, and runs by hand")
  MP:SetWhen(q, "hand")
  check(q.name == "Back to Member" and q.rules.days == 45 and q.rules.target == 6 and MP.When(q) == "hand" and not q.ask and q.skips == nil,
    "its rules and name; never when it runs, nor whom it leaves out")
  ranks[3].index, ranks[4].index = 4, 5
  GuildOS.db.modPresets = {}
  MP:Import(text)
  check(GuildOS.db.modPresets[1].rules.ranks[1] == 4 and GuildOS.db.modPresets[1].rules.target == 5, "a rank is found by its name in this guild")
  ranks[3].name = "Something else"
  check(select(2, MP:Import(text)) == "rank", "a rank this guild does not have: refused, never read as any rank")
  check(select(2, MP:Import("GOSPRE1:")) == "code" and select(2, MP:Import("hello")) == "code" and select(2, MP:Import(nil)) == "code", "other text is not a preset")
  MP._box = { v = 1, name = "x", action = "explode", rules = { days = 3 } }
  check(select(2, MP:Import(text)) == "code", "an action it does not know")
  MP._box = { v = 1, name = ("x"):rep(500), action = "remove", rules = { days = 3 } }
  check(MP:Import(text) and MP:Import(text), "twice")
  local n1, n2 = GuildOS.db.modPresets[#GuildOS.db.modPresets - 1].name, GuildOS.db.modPresets[#GuildOS.db.modPresets].name
  check(#n1 <= MP.NAME_MAX and #n2 <= MP.NAME_MAX and n1 ~= n2, "a long name is cut, and still told apart")
  local before = #GuildOS.db.modPresets
  for what, bad in pairs({ ["an unknown rule"] = { days = 3, evil = {} }, ["ranks as words"] = { days = 3, ranks = { "Member" } },
    ["ranks with a hole"] = { days = 3, ranks = { [2] = 5 } }, ["ranks with one bad"] = { days = 3, ranks = { 5, -1 } }, ["ranks of none"] = { days = 3, ranks = {} },
    ["a bad rank"] = { days = 3, rank = "x" }, ["a bad target"] = { days = 3, target = -1 }, ["bad days"] = { seenDays = 5, days = "many" } }) do
    MP._box = { v = 1, name = "bad", action = "demote", rules = bad, ranks = { [5] = "Member" } }
    check(select(2, MP:Import(text)) == "code" and #GuildOS.db.modPresets == before, what .. ": refused, never read as fewer rules")
  end
end
print(("mod-presets: %d checks passed"):format(checks))
