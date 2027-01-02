-- The declared absence (guildos-web#1400, the site's specs/154), run against the real Modules/Absences.lua,
-- Modules/BulkActions.lua and Modules/ModPresets.lua.
--
-- What this holds: the wire is checked as the site's door checks it (away-wire.ts cleanAbsence, the same examples);
-- two copies of one absence meet by the newer change, on a tie the ended one; an officer's end is undone only by an
-- officer's copy; an absence is active from its first day 00:00 UTC to the end of its last, or to its early end, and
-- over by itself; a member writes only for their own characters, an officer for anybody, and never a reason over the
-- guild; while away nobody is removed or demoted in Bulk actions or by the clean-up presets, and a promotion still
-- goes; the lockouts missed while away leave the attendance denominator by the site's rule; the export says only
-- what the site's door takes.
--
--   luajit -e 'ADDON="."' tools/absences.lua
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

local DAY = 86400
-- 2026-12-15 12:00 UTC
local NOW = 1765800000 + 86400 * 365
local published = {}
function GetServerTime() return NOW end
function GetLocale() return "ptBR" end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

local officer = false
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), db = { settings = {} } }
GuildOS.Finite = function(v) v = tonumber(v); if v and v == v and v > -math.huge and v < math.huge then return v end end
function GuildOS:IsOfficer() return officer end
function GuildOS:IsOfficerByName(n) return n == "Boss" end
function GuildOS:GetPlayerKey(n) return n end
function GuildOS:SenderKey(n) return n end
function GuildOS:LocalMemberKey(k) return k end
function GuildOS:IsOnGuildDB() return true end
function GuildOS:SafeCall(fn, ...) return pcall(fn, ...) end
function GuildOS:SanitizeUserText(t) return (tostring(t):gsub("%c", " ")) end
function GuildOS:GetLinkedChars(key)
  if key == "Mira" or key == "Miralt" then return { "Mira", "Miralt" } end
  return { key }
end
function GuildOS:GetSetting(k) return self.db.settings[k] end
function GuildOS:KeyOfRosterName(n) return n end
function GuildOS:Print() end
GuildOS.Compat = { PlayerName = function() return "Mira" end }
GuildOS.SyncService = { Publish = function(_, dom, act, data) published[#published + 1] = { dom = dom, act = act, data = data } end }

dofile(ADDON .. "/Modules/Absences.lua")
dofile(ADDON .. "/Modules/BulkActions.lua")
dofile(ADDON .. "/Modules/ModPresets.lua")
local A, BA, MP = GuildOS.Absences, GuildOS.BulkActions, GuildOS.ModPresets
local TODAY = A.IsoDay(NOW)
check(TODAY == "2026-12-15", "the test's today is 15 Dec 2026 (" .. TODAY .. ")")

-- ── Dates (pure) ─────────────────────────────────────────────────────────
check(A.DateSec("2026-12-15") == math.floor(NOW / DAY) * DAY, "a date is its UTC midnight")
check(A.DateSec("2026-02-29") == nil and A.DateSec("2028-02-29") ~= nil, "29 February only in a leap year")
check(A.DateSec("2019-12-31") == nil and A.DateSec("2100-01-01") == nil and A.DateSec("2026-13-01") == nil
  and A.DateSec("26-12-01") == nil, "2020 to 2099, a real month, four digits")
check(A.SpanDays("2026-12-15", "2026-12-15") == 1 and A.SpanDays("2026-12-15", "2027-02-12") == 60, "both days counted")
check(A.SpanOk("2026-12-15", "2027-02-12") and not A.SpanOk("2026-12-15", "2027-02-13"), "at most 60 days")
check(not A.SpanOk("2026-12-15", "2026-12-14"), "the end on or after the start")
check(A.ParseDate("20/12", false, TODAY) == "2026-12-20" and A.ParseDate("12/20", true, TODAY) == "2026-12-20",
  "a day and a month, in the language's order")
check(A.ParseDate("05/01", false, TODAY) == "2027-01-05", "a date with no year past last week is next year's")
check(A.ParseDate("10/12", false, TODAY) == "2026-12-10", "five days ago is this year's")
check(A.ParseDate("2027-01-05", false, TODAY) == "2027-01-05" and A.ParseDate("31/02", false, TODAY) == nil,
  "an ISO date as typed; a date that is none is nil")

-- ── The wire, as the site's door (away-wire.ts) ─────────────────────────
local ok = { id = "g:abc", key = "Mira", from = "2026-12-15", to = "2026-12-20", by = "Mira", changedAt = NOW }
check(A.Clean(ok, NOW) ~= nil, "a well-formed absence reads")
local function refused(patch, field)
  local raw = {}
  for k, v in pairs(ok) do raw[k] = v end
  for k, v in pairs(patch) do if v == false then raw[k] = nil else raw[k] = v end end
  local a, why = A.Clean(raw, NOW)
  check(a == nil and why == field, "refused on " .. field .. " (" .. tostring(why) .. ")")
end
refused({ id = "x:abc" }, "id")
refused({ id = "g:" .. string.rep("a", 39) }, "id")
refused({ id = "g:a b" }, "id")
refused({ key = "Mi|ra" }, "key")
refused({ from = "2026-02-30" }, "from")
refused({ to = "2027-02-13" }, "span")
refused({ by = "x\ny" }, "by")
refused({ reason = string.rep("a", 201) }, "reason")
refused({ changedAt = NOW + 601 }, "changedAt")
refused({ changedAt = 0 }, "changedAt")
refused({ endedAt = NOW + 700, changedAt = NOW }, "endedAt")
refused({ endedAt = NOW, changedAt = NOW - 1 }, "changedAt")
refused({ endedBy = "Boss" }, "endedBy")
check(A.Clean({ id = "s:abc_1", key = "Mira", from = "2026-12-15", to = "2026-12-15", changedAt = NOW }, NOW) ~= nil,
  "the site's own id comes back as it went; down there is no `by`")

-- ── Meeting (pure) ──────────────────────────────────────────────────────
local s = {}
local base = { id = "g:a", key = "Mira", from = "2026-12-15", to = "2026-12-20", by = "Mira", changedAt = 100 }
check(A.Merge(s, base, false), "a new absence is kept")
check(not A.Merge(s, { id = "g:a", key = "Mira", from = "2026-12-15", to = "2026-12-25", changedAt = 99 }, false),
  "an older copy changes nothing")
local ended = { id = "g:a", key = "Mira", from = "2026-12-15", to = "2026-12-20", changedAt = 100, endedAt = 100 }
check(A.Merge(s, ended, false) and s["g:a"].endedAt == 100, "on a tie the ended copy wins")
check(not A.Merge(s, { id = "g:a", key = "Mira", from = "2026-12-15", to = "2026-12-20", changedAt = 100 }, false),
  "and a standing copy of the same second does not undo it")
s = {}
A.Merge(s, { id = "g:b", key = "Bob", from = "2026-12-15", to = "2026-12-20", changedAt = 100, reason = "trip" }, false)
A.Merge(s, { id = "g:b", key = "Bob", from = "2026-12-15", to = "2026-12-20", changedAt = 200, endedAt = 200, officer = true }, true)
check(s["g:b"].officer and s["g:b"].reason == "trip", "an officer's end; the reason held here stays")
check(not A.Merge(s, { id = "g:b", key = "Bob", from = "2026-12-15", to = "2026-12-21", changedAt = 300 }, false),
  "a member's newer copy never undoes an officer's end")
check(A.Merge(s, { id = "g:b", key = "Bob", from = "2026-12-15", to = "2026-12-21", changedAt = 300 }, true),
  "an officer's does")
check(not A.Merge(s, { id = "g:b", key = "Eve", from = "2026-12-15", to = "2026-12-21", changedAt = 400 }, true),
  "an id never moves to somebody else")
s = {}
A.Merge(s, { id = "g:c", key = "Bob", from = "2026-12-15", to = "2026-12-20", changedAt = 100, endedAt = 100, officer = true }, false)
check(s["g:c"].officer == nil, "a copy that is not an officer's never says an officer ended it")

-- ── Active ──────────────────────────────────────────────────────────────
local a = { from = "2026-12-15", to = "2026-12-16" }
local d15 = A.DateSec("2026-12-15")
check(A.Active(a, d15) and A.Active(a, d15 + 2 * DAY - 1) and not A.Active(a, d15 + 2 * DAY) and not A.Active(a, d15 - 1),
  "from the first day 00:00 UTC to the end of the last")
check(not A.Active({ from = "2026-12-15", to = "2026-12-20", endedAt = d15 + 3600 }, d15 + 7200), "an early end ends it")
check(A.CurrentOrNext({ from = "2026-12-20", to = "2026-12-22" }, NOW), "one to come is current")

-- ── Writing, as a member ────────────────────────────────────────────────
GuildOS.db.absences = {}
published = {}
local mine, why = A:Declare("2026-12-16", "2026-12-30", "family trip")
check(mine and mine.key == "Mira" and mine.id:find("^g:") and mine.reason == "family trip", "I declare mine")
check(#published == 1 and published[1].dom == "absence" and published[1].data.list[1].reason == nil,
  "it goes to the guild without its reason")
check(A.Clean(published[1].data.list[1], NOW) ~= nil, "and as the site's door would read it")
check(select(2, A:Declare("2026-12-01", "2026-12-02")) == "past", "a start more than 7 days back is refused")
check(select(2, A:Declare("2027-03-01", "2027-03-02")) == "ahead", "and more than 60 days ahead")
check(select(2, A:Declare("2026-12-16", "2027-03-01")) == "span", "and longer than 60 days")
check(select(2, A:Declare("2026-12-20", "2026-12-22")) == "overlap", "two of mine never overlap")
local changedOne = A:Declare("2026-12-16", "2026-12-31", "family trip", mine.id)
check(changedOne.id == mine.id and changedOne.changedAt > mine.changedAt, "changing it keeps the id and moves the stamp")
check(A:IsAway("Mira", A.DateSec("2026-12-17")) and A:IsAway("Miralt", A.DateSec("2026-12-17")),
  "away on every character of the alt group")
local renewed = A:Renew(mine.id)
check(renewed and renewed.from == "2027-01-01" and renewed.to == "2027-01-16", "renewing starts the day after, as long")
check(A:EndMine(mine.id) and GuildOS.db.absences[mine.id].endedAt == NOW and not GuildOS.db.absences[mine.id].officer,
  "I'm back: mine ends now, not an officer's end")
check(not A:EndFor(renewed.id), "a member cannot end as an officer")

-- ── From the guild ──────────────────────────────────────────────────────
GuildOS.db.absences = {}
local function env(list) return { act = "set", data = { list = list } } end
A:OnSync(env({ { id = "g:x", key = "Bob", from = "2026-12-15", to = "2026-12-20", by = "Bob", changedAt = NOW, reason = "secret" } }), "Bob")
check(GuildOS.db.absences["g:x"] and GuildOS.db.absences["g:x"].reason == nil, "a member's own, never with a reason")
A:OnSync(env({ { id = "g:y", key = "Eve", from = "2026-12-15", to = "2026-12-20", by = "Bob", changedAt = NOW } }), "Bob")
check(GuildOS.db.absences["g:y"] == nil, "a member never writes for somebody else")
A:OnSync(env({ { id = "g:y", key = "Eve", from = "2026-12-15", to = "2026-12-20", by = "Boss", changedAt = NOW } }), "Boss")
check(GuildOS.db.absences["g:y"] ~= nil, "an officer writes for anybody")
A:OnSync(env({ { id = "g:x", key = "Bob", from = "2026-12-15", to = "2026-12-20", by = "Bob", changedAt = NOW + 1,
  endedAt = NOW + 1, endedBy = "Bob", officer = true } }), "Bob")
check(GuildOS.db.absences["g:x"].endedAt and not GuildOS.db.absences["g:x"].officer, "a member cannot dress an end as an officer's")

-- ── The site's copies ───────────────────────────────────────────────────
GuildOS.db.absences = {}
A:TakeSite({ A.Clean({ id = "s:aa_1", key = "Bob", from = "2026-12-15", to = "2026-12-20", changedAt = NOW - 10 }, NOW) })
check(A:IsAway("Bob"), "the site's absence keeps Bob out")
local siteEnd = A.Clean({ id = "s:aa_1", key = "Bob", from = "2026-12-15", to = "2026-12-20", changedAt = NOW - 5,
  endedAt = NOW - 5, endedBy = "Officer", officer = true }, NOW)
A:TakeSite({ siteEnd })
check(not A:IsAway("Bob") and GuildOS.db.absences["s:aa_1"].officer, "an officer's end on the site ends it here")
A:OnSync(env({ { id = "s:aa_1", key = "Bob", from = "2026-12-15", to = "2026-12-20", by = "Bob", changedAt = NOW } }), "Bob")
check(not A:IsAway("Bob"), "and Bob's own newer copy does not bring it back")

-- ── Officers ────────────────────────────────────────────────────────────
GuildOS.db.absences = {}
A:TakeSite({ A.Clean({ id = "s:bb_1", key = "Bob", from = "2026-12-15", to = "2026-12-20", changedAt = NOW - 10 }, NOW) })
officer = true
check(A:EndFor("s:bb_1") and GuildOS.db.absences["s:bb_1"].officer and GuildOS.db.absences["s:bb_1"].by == "Mira",
  "an officer ends it early; the site's copy goes up with who wrote it")
check(#A:Current() == 0, "an ended one is not current")
officer = false

-- ── Exclusions ──────────────────────────────────────────────────────────
local ctx = { myRank = 1, lowestRank = 9, meKey = "Me" }
check(not BA.Eligible({ key = "Bob", rankIndex = 5, away = "2026-12-20" }, "remove", ctx), "away: never removed")
check(not BA.Eligible({ key = "Bob", rankIndex = 5, away = "2026-12-20" }, "demote", ctx), "away: never demoted")
check(BA.Eligible({ key = "Bob", rankIndex = 5, away = "2026-12-20" }, "promote", ctx), "away: a promotion still goes")
local purge = { type = "purge_inactive", thresholds = { days = 30, minRankIndex = 4 } }
local out = MP.Match(purge, { { key = "A", rankIndex = 5, daysOffline = 40 }, { key = "W", rankIndex = 5, daysOffline = 40, away = "2026-12-20" } }, ctx, 1)
check(#out == 1 and out[1].key == "A", "Purge inactive leaves the away out")
local trials = { type = "trial_cleanup", thresholds = { minDays = 14, maxAttendance = 50 } }
out = MP.Match(trials, { { key = "T", rankIndex = 8, trial = true, trialDays = 20, attendance = 10, away = "2026-12-20" } }, ctx, 1)
check(#out == 0, "Trial cleanup leaves the away out")
local regulars = { type = "promote_regulars", thresholds = { minAttendance = 80 } }
out = MP.Match(regulars, { { key = "R", rankIndex = 5, attendance = 90, away = "2026-12-20" } }, ctx, 1)
check(#out == 1, "Promote regulars still promotes somebody away")

-- ── Attendance (the site's withAbsences) ────────────────────────────────
local spans = { { from = "2026-12-01", to = "2026-12-10" } }
local d1 = A.DateSec("2026-12-01")
check(A.Excused({ { start = d1 + 3600, present = false } }, spans) == 1, "a lockout missed while away is excused")
check(A.Excused({ { start = d1 + 3600, present = true } }, spans) == 0, "going while away counts as ever")
check(A.Excused({ { start = d1 - 3600, present = false } }, spans) == 0, "a lockout that started before is not")
check(A.Excused({ { start = A.DateSec("2026-12-11"), present = false } }, spans) == 0, "nor one after the last day")
check(A.Excused({ { start = d1 + 3600, present = false } }, {}) == 0, "with no absence the rule is the old one")
check(A.Excused({ { start = d1 + 5 * DAY, present = false } }, { { from = "2026-12-01", to = "2026-12-10", endedAt = d1 + 2 * DAY } }) == 0,
  "an absence ended early covers no later lockout")

-- ── Up to the site ──────────────────────────────────────────────────────
GuildOS.db.absences = {}
A:Declare("2026-12-16", "2026-12-20", "dentist")
A:OnSync(env({ { id = "g:o", key = "Bob", from = "2026-12-15", to = "2026-12-20", by = "Bob", changedAt = NOW } }), "Bob")
local up = A:ForExport()
check(#up == 2, "the export carries what this client holds")
for _, x in ipairs(up) do
  check(A.Clean(x, NOW) ~= nil, "each one as the site's door reads it")
  for k in pairs(x) do
    check(({ id = 1, key = 1, from = 1, to = 1, by = 1, reason = 1, changedAt = 1, endedAt = 1, endedBy = 1 })[k] ~= nil,
      "no field the site's door refuses: " .. k)
  end
end
local own = A:ForExport(true)
check(#own == 1 and own[1].key == "Mira" and own[1].reason == "dentist", "the own pack: mine alone, with my reason")
for _, x in ipairs(up) do
  if x.key == "Bob" then check(x.reason == nil, "nobody else's reason is ever here") end
end

-- ── An officer's OK (off by default) ────────────────────────────────────
do
  local function fresh() GuildOS.db.absences, GuildOS.db.absenceOk = {}, nil; A._byKey = nil; published = {} end
  local function bob(id, from, to, at)
    A:OnSync(env({ { id = id, key = "Bob", from = from or "2026-12-14", to = to or "2026-12-20", by = "Bob", changedAt = at or NOW - 5 } }), "Bob")
    return GuildOS.db.absences[id]
  end
  fresh()
  local x = bob("g:k1")
  check(not A:NeedsOk() and A:StateOf(x) == "ok" and A:IsAway("Bob"), "without the setting every absence counts, as before")
  check(not A:SetNeedsOk(true) and not A:NeedsOk(), "only an officer turns it on")
  officer = true
  check(A:SetNeedsOk(true) and A:NeedsOk() and published[1].act == "cfg" and published[1].dom == "absence", "an officer does, and the guild hears it")
  check(A:StateOf(x) == "ok" and A:IsAway("Bob") and A:ApprovedBy(x) == "Mira" and published[2].act == "ok" and published[2].data.list[1].id == "g:k1",
    "what was declared before is taken as approved: nobody away loses what they had, and every client hears that")
  -- One declared from then on waits.
  GuildOS.db.absences, GuildOS.db.absenceOk = {}, {}
  x = bob("g:k1")
  check(A:StateOf(x) == "waiting" and not A:IsAway("Bob") and #A:SpansOf("Bob") == 0 and A:Chip("Bob") == nil, "one nobody approved protects nobody and excuses no raid")
  check(#A:Current() == 1, "but the officers see it")
  officer = false
  check(not A:Approve("g:k1", true) and A:StateOf(x) == "waiting", "a member approves nothing")
  officer = true
  published = {}
  check(A:Approve("g:k1", true) and A:IsAway("Bob") and #A:SpansOf("Bob") == 1, "an officer's OK makes it count")
  local ok = published[1]
  check(ok.act == "ok" and ok.data.list[1].id == "g:k1" and GuildOS.db.absences["g:k1"].changedAt == NOW - 5,
    "the OK travels by itself: the absence, as older clients and the site read it, is untouched")
  -- What was approved is those days.
  bob("g:k1", "2026-12-14", "2026-12-18", NOW - 4)
  check(A:IsAway("Bob"), "coming back sooner needs no new OK")
  bob("g:k1", "2026-12-14", "2027-01-30", NOW - 3)
  check(A:StateOf(GuildOS.db.absences["g:k1"]) == "waiting" and not A:IsAway("Bob"), "staying longer does")
  check(A:Approve("g:k1", false) and A:StateOf(GuildOS.db.absences["g:k1"]) == "refused", "or a no")
  bob("g:k1", "2026-12-14", "2026-12-22", NOW - 2)
  check(A:StateOf(GuildOS.db.absences["g:k1"]) == "waiting", "other days are asked again")
  -- From the guild.
  officer = false
  A:OnSync({ act = "ok", data = { list = { { id = "g:k1", ok = true, from = "2026-12-14", to = "2026-12-22", by = "Bob", at = NOW + 3 } } } }, "Bob")
  check(not A:IsAway("Bob"), "a member's OK is none")
  A:OnSync({ act = "ok", data = { list = { { id = "g:k1", ok = true, from = "2026-12-14", to = "2026-12-22", by = "Boss", at = NOW + 3 } } } }, "Boss")
  check(A:IsAway("Bob") and GuildOS.db.absenceOk["g:k1"].by == "Boss", "an officer's is kept, with who gave it")
  A:OnSync({ act = "ok", data = { list = { { id = "g:k1", ok = false, from = "2026-12-14", to = "2026-12-22", by = "Boss", at = NOW - 60 } } } }, "Boss")
  check(A:IsAway("Bob"), "an older answer does not undo it")
  A:OnSync({ act = "ok", data = { list = { { id = "nope", ok = true }, 7, { id = "g:k1", ok = false, from = "x", to = "y", at = NOW + 4 } } } }, "Boss")
  check(A:IsAway("Bob") and GuildOS.db.absenceOk.nope == nil, "what is no answer is dropped")
  A:OnSync({ act = "ok", data = { list = { { id = "g:k1", ok = false, from = "2026-12-14", to = "2026-12-22", by = "Boss", at = NOW + 9999 } } } }, "Boss")
  check(A:IsAway("Bob"), "nor one from a clock far ahead")
  A:OnSync({ act = "cfg", rev = NOW + 5, data = { need = false } }, "Bob")
  check(A:NeedsOk(), "a member's setting is none")
  A:OnSync({ act = "cfg", rev = NOW + 5, data = { need = false } }, "Boss")
  check(not A:NeedsOk(), "an officer's is, the newest wins")
  A:OnSync({ act = "cfg", rev = NOW + 4, data = { need = true } }, "Boss")
  check(not A:NeedsOk(), "and an older one does not come back")
  -- Over before anybody answered: still asked for a while, since its days count.
  officer = true
  A:SetNeedsOk(true)
  fresh()
  bob("g:old", "2026-12-01", "2026-12-06"); bob("g:older", "2026-08-01", "2026-08-06")
  check(#A:Current() == 1 and A:Current()[1].id == "g:old", "one that ended waiting stays on the officers' list, a long past one does not")
  A:Approve("g:old", true)
  check(#A:Current() == 0 and #A:SpansOf("Bob") == 1, "and leaves it once answered, its raids excused")
  -- What an officer who was offline gets at login: the setting, the absences and the answers.
  published = {}
  A:Backfill()
  local acts = {}
  for _, p in ipairs(published) do acts[p.act] = (acts[p.act] or 0) + 1 end
  check(acts.set == 1 and acts.ok == 1 and acts.cfg == 1, "an officer's answer to a login carries all three")
  published = {}
  A:Backfill()
  check(#published == 0, "once in a while, however many log in")
  A:Backfill(true)
  check(#published == 3, "/gos sync always")
  local comm = assert(io.open(ADDON .. "/Modules/CommSystem.lua", "rb")):read("*a")
  local answer = comm:match("function CommSystem:_PublishOfficerConfig.-GuildOS%.AltSync:Backfill%(%).-GuildOS%.OfficerNotes:BackfillSheets") or ""
  check(answer:find("GuildOS.Absences:PublishConfig()", 1, true) and answer:find("GuildOS.Absences:Backfill()", 1, true),
    "asked for at every login, not only by /gos sync")
  officer = false
  -- An officer writes one down for somebody (told on Discord, in a whisper).
  check(select(2, A:DeclareFor("Bob", "2027-01-05", "2027-01-10")) == "officer", "a member writes for nobody else")
  officer = true
  fresh()
  local z, why2 = A:DeclareFor("Bob", "2026-12-14", "2026-12-25")
  check(z and z.key == "Bob" and z.by == "Mira" and A:StateOf(z) == "ok" and A:IsAway("Bob"), "an officer's own entry is approved as it is written: " .. tostring(why2))
  check(A.Clean(published[1].data.list[1], NOW) ~= nil and published[2].act == "ok", "the guild gets both")
  check(select(2, A:DeclareFor("Bob", "2026-12-20", "2026-12-28")) == "overlap" and select(2, A:DeclareFor("Bob", "2026-01-01", "2026-01-02")) == "past",
    "the same limits as a member's own")
  -- The days away are not days offline: who comes back late is counted from their return.
  local since = NOW - 30 * DAY
  fresh()
  GuildOS.db.absences = { ["g:p"] = { id = "g:p", key = "Bob", from = "2026-11-25", to = "2026-12-04", by = "Bob", changedAt = 1 },
    ["g:q"] = { id = "g:q", key = "Bob", from = "2026-12-01", to = "2026-12-09", by = "Bob", changedAt = 1 } }
  check(A:AwayDays("Bob", since, NOW) == 0, "with the OK on, days nobody approved are not taken off")
  A:Approve("g:p", true); A:Approve("g:q", true)
  check(A:AwayDays("Bob", since, NOW) == 15, "two that overlap count each day once: " .. A:AwayDays("Bob", since, NOW))
  check(A:AwayDays("Bob", A.DateSec("2026-12-08"), NOW) == 2 and A:AwayDays("Eve", since, NOW) == 0, "only the days since they were last seen, of their own")
  function GetGuildRosterInfo() return "Bob", "Member", 5, 60, nil, nil, "", "", false, nil, "MAGE" end
  function GetNumGuildMembers() return 1 end
  GuildOS.GuildManager = { GetDaysOffline = function() return 30 end }
  local line = BA:Collect(false)[1]
  check(line.daysOffline == 15 and line.awayDays == 15, "Bulk actions and the presets count 15 of the 30 days")
  A:SetNeedsOk(false)
  NOW = NOW + 100 * DAY
  check(A:Prune() == 0, "kept long enough to go on counting")
  NOW = NOW + 300 * DAY
  check(A:Prune() == 2 and next(GuildOS.db.absenceOk) == nil, "and in the end forgotten, their OK with them")
end

print(string.format("absences: %d checks passed", checks))
