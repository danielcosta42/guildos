-- Officers' tools on the notes (issue #429, epic #423 group F), run against the real Core/Core.lua,
-- Core/Compat.lua, Core/Utils.lua, Core/WhisperQueue.lua, Modules/GuildManager.lua, Modules/RosterLog.lua,
-- Modules/MemberHistory.lua, Modules/MemberMarks.lua, Modules/NoteDates.lua, Modules/BulkActions.lua and
-- Modules/ChatTweaks.lua under a stubbed TBC Anniversary client.
--
--   * The date parser: dd/mm/yy, dd.mm.yyyy, yyyy-mm-dd, "Joined: ...", day and month by the language or
--     the officer's choice, a number above 12 deciding, impossible days refused.
--   * Writing: never past 31 bytes, nothing taken away without a confirmation, a note that says it left
--     alone, a run spaced and slowed down by the throttle, a forbidden write turned into "copy the text".
--   * The import: a review first; only new and earlier dates taken, as "seen", and the game's exact line
--     still wins.
--   * The safe list: marked or tagged members never in a removal or demotion preview, nor at their click.
--   * Back after N days offline: one line to the officer, once a return, with the threshold.
--   * Nicknames: synced between officers (later wins, officers only), in the chat prefix.
--   * More formats read (yy-mm-dd, dd.mm.yyyy, mm/dd/yyyy only when the day says so, month names in English and the
--     client's language, the CJK marks); the written formats unchanged.
--   * A main's date for the whole alt group: one question, then only the silent notes written (31 bytes, the
--     confirmation rule); after one write, an import and at a run's end.
--   * Safe marks with an end: they stop counting, are pruned, and their end syncs (validated; older clients' copies
--     never take it away).
--
--   luajit -e 'ADDON="."' tools/note-dates.lua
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
local printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) printed[#printed + 1] = msg end }
local function said(text)
  for _, line in ipairs(printed) do
    if tostring(line):find(text, 1, true) then return true end
  end
  return false
end
local frames = {}
function CreateFrame()
  local f = { events = {} }
  function f:RegisterEvent(ev) self.events[ev] = true end
  function f:SetScript(_, fn) self.onEvent = fn end
  frames[#frames + 1] = f
  return f
end
local function fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.onEvent then f.onEvent(f, event, ...) end
  end
end
function hooksecurefunc() end
function debugstack() return "" end
WOW_PROJECT_ID, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 5, 5
function GetBuildInfo() return "2.5.5", "65000", "", 20505 end
function GetRealmName() return "Dreamscythe" end
local locale = "ptBR"
function GetLocale() return locale end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
date, time = os.date, os.time
local NOW = os.time({ year = 2026, month = 11, day = 23, hour = 12 })
function GetServerTime() return NOW end
local CLOCK = 1000
function GetTime() return CLOCK end
local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = { d = d, fn = fn } end,
            NewTicker = function() return { Cancel = function() end } end }
local function runTimers()
  local list = timers
  timers = {}
  for _, t in ipairs(list) do t.fn() end
  return list
end
function GuildRoster() end
function InCombatLockdown() return false end
Enum = { SendAddonMessageResult = {} }
ERR_GENERIC_THROTTLE = "You are doing that too fast"

local RANKS = { "Guild Master", "Officer", "Veteran", "Member", "Initiate" }
function GuildControlGetNumRanks() return #RANKS end
function GuildControlGetRankName(i) return RANKS[i] end
function IsInGuild() return true end
local myRank = 1
function GetGuildInfo() return "Os Guardioes", RANKS[myRank + 1], myRank end
function CanGuildPromote() return true end
function CanGuildDemote() return true end
function CanGuildRemove() return true end
local editPublic, editOfficer, viewOfficer = true, true, true
function CanEditPublicNote() return editPublic end
function CanEditOfficerNote() return editOfficer end
function CanViewOfficerNote() return viewOfficer end

-- { name, rankIndex, level, online, daysOffline, note, onote }
local roster = {}
local writes = {}
function GetNumGuildMembers() return #roster end
function GetGuildRosterInfo(i)
  local m = roster[i]
  if not m then return nil end
  return m[1], RANKS[m[2] + 1], m[2], m[3], "Warrior", "", m[6] or "", m[7] or "", m[4], 0, "WARRIOR"
end
function GetGuildRosterLastOnline(i)
  local m = roster[i]
  if not m or m[4] then return nil end
  return 0, 0, m[5] or 0, 0
end
local forbid = false
function GuildRosterSetPublicNote(i, note)
  writes[#writes + 1] = { i = i, note = note, public = true }
  if forbid then fire("ADDON_ACTION_FORBIDDEN", "GuildOS", "GuildRosterSetPublicNote()") return end
  roster[i][6] = note
end
function GuildRosterSetOfficerNote(i, note)
  writes[#writes + 1] = { i = i, note = note, public = false }
  if forbid then fire("ADDON_ACTION_FORBIDDEN", "GuildOS", "GuildRosterSetOfficerNote()") return end
  roster[i][7] = note
end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Core/WhisperQueue.lua")
dofile(ADDON .. "/Modules/GuildManager.lua")
dofile(ADDON .. "/Modules/RosterLog.lua")
dofile(ADDON .. "/Modules/MemberHistory.lua")
dofile(ADDON .. "/Modules/MemberMarks.lua")
dofile(ADDON .. "/Modules/NoteDates.lua")
dofile(ADDON .. "/Modules/BulkActions.lua")
dofile(ADDON .. "/Modules/ChatTweaks.lua")
function GuildOS:IsOnGuildDB() return true end
GuildOS.isGuilded = true
GuildOS.Compat.PlayerName = function() return "Arthas" end
local published = {}
GuildOS.SyncService = { Publish = function(_, dom, act, data) published[#published + 1] = { dom = dom, act = act, data = data } end,
                        On = function() end }
GuildOS.db = { settings = {}, members = {}, rosterLog = { events = {} }, memberHistory = {}, memberHistoryOut = {} }
local ND, MM, MH, BA, CT = GuildOS.NoteDates, GuildOS.MemberMarks, GuildOS.MemberHistory, GuildOS.BulkActions, GuildOS.ChatTweaks
ND:Initialize()
MM:Initialize()
BA:Initialize()
local K = function(n) return GuildOS:GetPlayerKey(n) end

-- ── 1. The parser ───────────────────────────────────────────────────────
local function ymd(text, order)
  local d = ND.Parse(text, order, 2026)
  return d and string.format("%04d-%02d-%02d", d.year, d.month, d.day) or nil
end
check(ymd("03/02/25", "dmy") == "2025-02-03", "dd/mm/yy, day first")
check(ymd("03/02/25", "mdy") == "2025-03-02", "the same date month first")
check(ymd("13/02/25", "mdy") == "2025-02-13", "a number above 12 is the day, whatever the order")
check(ymd("02/13/25", "dmy") == "2025-02-13", "and the other way round")
check(ymd("03.02.2025", "mdy") == "2025-02-03", "dd.mm.yyyy is day first everywhere")
check(ymd("03.02.25", "mdy") == "2025-02-03", "and dd.mm.yy")
check(ymd("2025-02-03", "mdy") == "2025-02-03", "yyyy-mm-dd")
check(ymd("2025/2/3", "dmy") == "2025-02-03", "yyyy/m/d")
check(ymd("Joined: 03/02/2025", "dmy") == "2025-02-03", "\"Joined: ...\" with a four-digit year")
check(ymd("tank main - Joined: 5/6/24", "mdy") == "2024-05-06", "a date after other text")
local _, s, e = ND.Parse("tank Joined: 03/02/25 ok", "dmy", 2026)
check(s == 6 and e == 21, "the span takes in the \"word:\" before the date")
check(ymd("31/02/25", "dmy") == nil and ymd("29/02/25", "dmy") == nil and ymd("29/02/24", "dmy") == "2024-02-29",
  "an impossible day is no date; a leap day is one")
check(ymd("12/31/99", "mdy") == nil, "a year after maxYear is no date (20yy)")
check(ymd("01/02/2003", "dmy") == nil, "before the game, no guild")
check(ymd("12025-01-02", "dmy") == nil and ymd("ilvl 115/120", "dmy") == nil and ymd("", "dmy") == nil,
  "a number cut in two, a fraction or nothing are no date")
check(ymd("1/2/25 and 2025-06-07", "dmy") == "2025-02-01", "the first date written wins")
check(ND.DefaultOrder("enUS") == "mdy" and ND.DefaultOrder("ptBR") == "dmy" and ND.DefaultOrder("deDE") == "dmy",
  "the order by the client's language")

-- ── 2. Writing a date into a note: 31 bytes, nothing taken without asking ─
local day = { year = 2025, month = 2, day = 3 }
check(ND.Format(day, "dd/mm/yy") == "03/02/25" and ND.Format(day, "mm/dd/yy") == "02/03/25"
  and ND.Format(day, "dd.mm.yyyy") == "03.02.2025" and ND.Format(day, "yyyy-mm-dd") == "2025-02-03",
  "every format")
check(ND.Format(day, "dd/mm/yy", true) == "Joined: 03/02/25", "with the label")
local piece = "03/02/25"
local t, how = ND.Compose("", piece, "dmy", 2026)
check(t == piece and how == "write", "an empty note gets the date")
t, how = ND.Compose("tank", piece, "dmy", 2026)
check(t == "tank 03/02/25" and how == "append", "a note with room keeps its text, the date after it")
t, how = ND.Compose("tank 03/02/25", piece, "dmy", 2026)
check(how == "same", "a note that already says it is left alone")
t, how = ND.Compose("tank Joined: 01/01/24", "Joined: 03/02/25", "dmy", 2026)
check(t == "tank Joined: 03/02/25" and how == "replace" and not ND.Silent(how), "another date is swapped only from a confirmation")
local long = string.rep("x", 28)
t, how = ND.Compose(long, piece, "dmy", 2026)
check(#t <= 31 and how == "full" and not ND.Silent(how) and t:sub(-8) == piece, "no room: the cut is asked about, and fits")
t = ND.Compose("caf\195\169 " .. string.rep("y", 20), "Joined: 03/02/25", "dmy", 2026)
check(#t <= 31, "never past 31 bytes")
for _, cur in ipairs({ "", "a", string.rep("z", 31), "1/1/24 " .. string.rep("w", 24) }) do
  for _, fmt in ipairs(ND.FORMATS) do
    local out = ND.Compose(cur, ND.Format(day, fmt, true), "dmy", 2026)
    check(#out <= 31, "31 bytes, note '" .. cur .. "', " .. fmt)
  end
end

-- ── 3. One member, then the whole guild ─────────────────────────────────
roster = {
  { "Arthas", 1, 70, true, 0, "", "" },
  { "Ana", 3, 70, true, 0, "", "" },
  { "Bob", 3, 70, true, 0, "tank", "main tank" },
  { "Cid", 3, 70, true, 0, "", "Joined: 01/01/24" },
  { "Dan", 4, 60, false, 40, "", string.rep("q", 28) },
  { "Eva", 4, 60, false, 5, "", "" },
}
local h = GuildOS.db.memberHistory
local joinT = os.time({ year = 2025, month = 2, day = 3, hour = 20 })
for _, n in ipairs({ "Ana", "Bob", "Cid", "Dan" }) do MH.ApplyJoin(h, K(n), joinT, false) end
MH.EnsureOpen(h, K("Eva"), NOW - 86400)   -- only seen by GuildOS
check(ND:Target() == "officer", "the officer note by default")
ND:WriteOne("Ana")
check(roster[2][7] == "03/02/25" and said("Set Ana's note"), "Ana's officer note gets the date, in the language's format")
writes = {}
ND:WriteOne("Ana")
check(#writes == 0 and said("already says"), "written again: nothing sent")
ND:WriteOne("Eva")
check(roster[6][7] == "" and said("only knows when it first saw"), "a date GuildOS only saw is not written by default")
local shown
GuildOS.ShowDialog = function(_, which, text, _, data) shown = { which = which, text = text, data = data } end
ND:WriteOne("Cid")
check(roster[4][7] == "Joined: 01/01/24" and shown and shown.which == "GUILDOS_NOTE_DATE_REPLACE",
  "another date in the note: asked first, nothing written")
roster[4][7] = "Joined: 01/01/24 x"
ND:ConfirmWrite(shown.data)
check(roster[4][7] == "Joined: 01/01/24 x" and said("changed meanwhile"), "a note that changed since the question is asked again")
roster[4][7] = "Joined: 01/01/24"
ND:ConfirmWrite(shown.data)
check(roster[4][7] == "Joined: 03/02/25", "confirmed: exactly what the question showed")

ND:SetTarget("public")
ND:SetLabel(true)
local plan, left = ND:Plan()
local names = {}
for _, it in ipairs(plan) do names[#names + 1] = it.name .. ":" .. it.how end
check(table.concat(names, ",") == "Ana:write,Bob:append,Cid:write,Dan:write", "the whole guild: " .. table.concat(names, ","))
check(left.seen == 1 and left.date == 1, "one only seen, one with no date (this character)")
writes = {}
check(ND:Start(plan), "a run starts")
check(#writes == 0 and #timers == 1 and timers[1].d == ND.GAP, "nothing at once: one write every GAP seconds")
runTimers()
check(#writes == 1 and roster[2][6] == "Joined: 03/02/25", "the first write")
fire("UI_ERROR_MESSAGE", 1, ERR_GENERIC_THROTTLE)
check(ND:Run().gap == ND.GAP * 2, "too fast: the gap doubles")
runTimers()
check(#writes == 1 and timers[1].d == ND.GAP * 2, "the write the throttle hit is re-read, already in: not sent again")
runTimers()
check(roster[3][6] == "tank Joined: 03/02/25", "Bob's text is kept")
runTimers() runTimers()
check(roster[4][6] == "Joined: 03/02/25" and roster[5][6] == "Joined: 03/02/25" and said("Join dates done"), "the run ends")
for _, w in ipairs(writes) do check(#w.note <= 31, "every write within 31 bytes") end

-- A forbidden write: copy the text from then on, one per click.
for _, m in ipairs(roster) do m[6] = "" end
forbid = true
plan = ND:Plan()
ND:Start(plan)
shown = nil
runTimers()
check(ND:Mode() == "copy" and said("does not let an addon write notes"), "forbidden: the run turns into copy the text")
check(ND:Current() and ND:Current().name == "Ana", "the member it was for is next again")
ND:Next()
check(shown and shown.which == "GUILDOS_NOTE_DATE_COPY" and shown.data.text == "Joined: 03/02/25", "a click shows the note to copy")
check(ND:Current().name == "Bob", "and moves on")
ND:Stop()
forbid = false
GuildOS.State.noteDates.forbidden = nil

-- Where the client does not let an addon write (WoW: Forever, retail): copy straight away.
GuildOS.Client.isAnniversary = false
check(ND:Mode() == "copy", "WoW: Forever: copy the text")
shown = nil
ND:WriteOne("Ana")
check(shown and shown.which == "GUILDOS_NOTE_DATE_COPY", "a one-member write shows the text to copy")
editPublic = false
check(ND:Mode() == nil, "a rank that may not edit the note gets nothing to copy")
editPublic = true
GuildOS.Client.isAnniversary = true

-- ── 4. Reading the dates already in the notes ───────────────────────────
GuildOS.db.memberHistory = {}
h = GuildOS.db.memberHistory
roster = {
  { "Arthas", 1, 70, true, 0, "", "" },
  { "Ana", 3, 70, true, 0, "Joined: 05/06/24", "" },       -- seen later by GuildOS: earlier, taken
  { "Bob", 3, 70, true, 0, "", "2024-01-10" },             -- officer note; exact join known: kept
  { "Cid", 3, 70, true, 0, "13/12/25", "" },               -- seen earlier: later, not taken
  { "Dan", 4, 60, true, 0, "02.03.2025", "" },             -- nothing known: new
}
MH.EnsureOpen(h, K("Ana"), NOW - 10 * 86400)
MH.ApplyJoin(h, K("Bob"), os.time({ year = 2024, month = 3, day = 1, hour = 9 }), false)
MH.EnsureOpen(h, K("Cid"), os.time({ year = 2025, month = 1, day = 1, hour = 9 }))
h[K("Dan")] = { stints = { { } }, ranks = {} }   -- a passage with no start
local imp = ND:ImportPlan("dmy")
local st = {}
for _, it in ipairs(imp) do st[it.name] = it end
check(st.Ana.status == "earlier" and st.Ana.pick, "an earlier date than GuildOS saw is ticked")
check(st.Bob.status == "kept" and not st.Bob.pick and st.Bob.source == "officer", "an exact day is kept; the officer note read too")
check(st.Cid.status == "later" and not st.Cid.pick, "a later date than GuildOS saw is not taken")
check(st.Dan.status == "new" and st.Dan.pick, "an unknown start is new")
st.Dan.pick = false
check(ND:ApplyImport(imp) == 1, "only what stayed ticked goes in")
local ja, est = MH:JoinedAt(K("Ana"))
check(os.date("%Y-%m-%d", ja) == "2024-06-05" and est and MH:JoinedFromNote(K("Ana")), "Ana's day, as seen, from the note")
check(MH:JoinedAt(K("Dan")) == nil, "Dan unticked: unchanged")
check(MH:StintLine(MH:Stints(K("Ana"))[1]):find("from a note", 1, true), "the history says where the day came from")
local exact = os.time({ year = 2024, month = 6, day = 5, hour = 14 })
check(MH.ApplyJoin(h, K("Ana"), exact + 30 * 86400, false) == "refined" and MH:JoinedAt(K("Ana")) == exact + 30 * 86400,
  "the game's exact line still replaces a day read from a note")
check(not MH.ApplyNoteJoin(h, K("Bob"), exact), "a note never replaces an exact join")
-- And the plan writes a date read from a note, though it is "seen".
check(ND:ItemFor("Dan", K("Dan"), "", "", "officer") == nil, "no date, nothing to write")

-- ── 5. The safe list in the bulk actions ────────────────────────────────
roster = {
  { "Arthas", 1, 70, true, 0, "", "" },
  { "Ana", 3, 70, false, 60, "", "" },
  { "Bob", 3, 70, false, 60, "alt [SAFE]", "" },
  { "Cid", 3, 70, false, 60, "", "long leave [safe]" },
  { "Dan", 3, 70, false, 60, "", "" },
}
MM:SetSafe(K("Dan"), true)
local function preview(action)
  local list = BA:Preview({ days = 30 }, action)
  local out = {}
  for _, m in ipairs(list) do out[#out + 1] = m.name end
  table.sort(out)
  return table.concat(out, ",")
end
check(preview("remove") == "Ana", "[safe] in either note, any case, or marked by hand: never in a removal preview")
check(preview("demote") == "Ana", "nor a demotion")
check(preview("promote") == "Ana,Bob,Cid,Dan", "a promotion still may")
MM:SetSafeTag("[keep]")
check(preview("remove") == "Ana,Bob,Cid", "the tag is the officers' choice; the hand mark stays")
MM:SetSafeTag("[safe]")
-- Marked between the preview and the click: skipped at the click.
check(BA:Start({ days = 30 }, "remove", true, { { fullName = "Ana", name = "Ana", key = K("Ana"), rankIndex = 3 } }), "a removal queue")
roster[2][6] = "[safe]"
check(BA:Current() == nil and BA:Queue().items[1].why == "rules", "tagged since: skipped when their click comes")
BA:Stop()

-- ── 6. Back after a long time offline ───────────────────────────────────
GuildOS.db.memberHistory, GuildOS.db.memberHistoryBase, GuildOS.db.memberHistoryMigrated = {}, nil, true
GuildOS.State.memberHistory = { seen = {}, settled = true }
roster = {
  { "Arthas", 1, 70, true, 0, "", "" },
  { "Ana", 3, 70, false, 45, "", "" },
  { "Bob", 3, 70, false, 10, "", "" },
}
MH:Scan()   -- the first look: only the roster is taken
printed = {}
roster[2][4], roster[3][4] = true, true
MH:Scan()
check(said("Back after a long time offline") and said("Ana (45)") and not said("Bob ("), "Ana back after 45 days: one line; Bob's 10 days are not")
printed = {}
MH:Scan()
check(not said("Back after"), "once a return: the next look says nothing")
roster[2][4], roster[2][5] = false, 12
MH:Scan()
roster[2][4] = true
MH:SetBackDays(10)
MH:Scan()
check(said("Ana (12)"), "the threshold is the officers' (10 days)")
MH:SetBackDays(0)
printed = {}
roster[2][4], roster[2][5] = false, 50
MH:Scan()
roster[2][4] = true
MH:Scan()
check(not said("Back after"), "0 turns the line off")
myRank = 3
MH:SetBackDays(5)
check(MH:BackDays() == 0, "a member cannot change it")
myRank = 1

-- ── 7. Nicknames and the marks' sync ────────────────────────────────────
published = {}
check(MM:SetNick(K("Bob"), "Big |cffff0000Bob|r") and MM:Nick(K("Bob")) == "Big cffff0000Bobr", "a nickname, UI escapes out")
check(#published == 1 and published[1].dom == "marks" and published[1].data.items[1].s == "nick", "sent to the officers")
local item = published[1].data.items[1]
check(MM:Apply({ { s = "nick", k = item.k, v = "Old", t = item.t - 10, b = "Jaina" } }, "Jaina") == 0, "an older entry loses")
check(MM:Apply({ { s = "nick", k = item.k, v = "Bobby", t = item.t + 10, b = "Jaina" } }, "Jaina") == 1 and MM:Nick(K("Bob")) == "Bobby",
  "a later one wins")
check(MM:Apply({ { s = "safe", k = K("Ana"), v = "yes", t = NOW }, { s = "x", k = "a", v = true, t = NOW },
  { s = "safe", k = "a|b", v = true, t = NOW }, { s = "safe", k = K("Ana"), v = true, t = NOW + 3600 } }, "Jaina") == 0,
  "bad entries and the future are refused")
check(MM:Apply({ { s = "safe", k = K("Ana"), v = true, t = NOW } }, "Jaina") == 1 and MM:IsMarkedSafe(K("Ana")), "a mark off the network")
check(MM:SetSafe(K("Ana"), false) and not MM:IsMarkedSafe(K("Ana")), "unmarked: a tombstone")
check(MM:Apply({ { s = "safe", k = K("Ana"), v = true, t = NOW - 5 } }, "Jaina") == 0, "an old copy does not bring it back")
myRank = 3
check(MM:Apply({ { s = "nick", k = K("Cid"), v = "C", t = NOW } }, "Jaina") == 0 and not MM:SetNick(K("Cid"), "C"),
  "a member's client keeps none, and writes none")
myRank = 1
published = {}
MM:Backfill()
check(#published == 1 and #published[1].data.items >= 3, "the backfill sends every entry, tombstones included")
-- The chat prefix.
GuildOS.db.chatTweaks = { enabled = true, nick = true, classIcon = false, level = false, altTag = false, whisper = false, group = true }
roster = { { "Bob", 3, 70, true, 0, "", "" } }
CT:_RefreshCache()
check(CT._cache[K("Bob")] and CT._cache.Bob == nil, "the chat cache is keyed by the whole name with its realm")
local filter = CT:_MakeFilter()
local _, msg = filter(nil, "CHAT_MSG_GUILD", "hi", "Bob")
check(msg and msg:find("Bobby", 1, true) and msg:find("hi$"), "the nickname before a guild line")
local keep = filter(nil, "CHAT_MSG_WHISPER", "hi", "Bob")
check(keep == false and select(2, filter(nil, "CHAT_MSG_WHISPER", "hi", "Bob")) == nil, "whispers off by default")
_, msg = filter(nil, "CHAT_MSG_RAID", "pull", "Bob")
check(msg and msg:find("Bobby", 1, true), "in raid chat when asked")
check(select(2, filter(nil, "CHAT_MSG_PARTY", "x", "Stranger")) == nil, "nobody outside the guild gets a prefix")
check(select(2, filter(nil, "CHAT_MSG_PARTY", "x", "Bob-Dreamscythe")) ~= nil, "the guild's Bob with his realm written out")
check(select(2, filter(nil, "CHAT_MSG_PARTY", "x", "Bob-Nightslayer")) == nil, "a Bob from another realm gets none of his")
GuildOS.db.chatTweaks.whisper = true
check(select(2, filter(nil, "CHAT_MSG_WHISPER", "x", "Bob-Nightslayer")) == nil, "nor in a whisper")
GuildOS.db.chatTweaks.whisper = false
-- Party and raid only when asked: off, a guild member's party line is left as it is.
GuildOS.db.chatTweaks.group = false
check(select(2, filter(nil, "CHAT_MSG_PARTY", "x", "Bob")) == nil and select(2, filter(nil, "CHAT_MSG_RAID", "x", "Bob")) == nil
  and select(2, filter(nil, "CHAT_MSG_RAID_LEADER", "x", "Bob")) == nil, "party and raid off: no prefix")
GuildOS.db.chatTweaks.group = true
GuildOS.db.chatTweaks.whisper = true
_, msg = filter(nil, "CHAT_MSG_WHISPER", "psst", "Bob")
check(msg and msg:find("Bobby", 1, true) and msg:find("psst$"), "whispers when asked")
GuildOS.db.chatTweaks.whisper = false
-- A sender's prefix is built once a roster refresh, not per line; a nickname changed is seen at the next line.
local builds, realBuild = 0, CT._BuildPrefix
CT._BuildPrefix = function(...) builds = builds + 1; return realBuild(...) end
CT:_RefreshCache()
for _ = 1, 20 do filter(nil, "CHAT_MSG_GUILD", "hi", "Bob") end
check(builds == 1, "twenty lines, one prefix built (" .. builds .. ")")
MM:SetNick(K("Bob"), "Bobster")
_, msg = filter(nil, "CHAT_MSG_GUILD", "hi", "Bob")
check(builds == 2 and msg:find("Bobster", 1, true), "a new nickname: built again at the next line")
GuildOS.db.chatTweaks.level = true
filter(nil, "CHAT_MSG_GUILD", "hi", "Bob")
check(builds == 3, "a setting changed: built again")
GuildOS.db.chatTweaks.level = false
CT._BuildPrefix = realBuild
-- A guild member's linked character outside the guild is known too (the alt tag), a stranger still is not.
GuildOS.db.chatTweaks.altTag = true
GuildOS.db.altLinks = { [K("Bobalt")] = K("Bob") }
local savedTag = GuildOS.GetAltTag
GuildOS.GetAltTag = function(_, key) return key == K("Bobalt") and "alt of Bob" or nil end
CT:_RefreshCache()
_, msg = filter(nil, "CHAT_MSG_WHISPER", "x", "Bobalt")
check(msg == nil, "an alt's whisper: whispers still off")
GuildOS.db.chatTweaks.whisper = true
_, msg = filter(nil, "CHAT_MSG_WHISPER", "hey", "Bobalt")
check(msg and msg:find("alt of Bob", 1, true), "a linked alt outside the guild gets its tag in a whisper")
check(select(2, filter(nil, "CHAT_MSG_WHISPER", "x", "Stranger")) == nil, "a stranger still gets none")
GuildOS.db.chatTweaks.whisper, GuildOS.db.chatTweaks.altTag, GuildOS.db.altLinks = false, false, {}
GuildOS.GetAltTag = savedTag
CT:_RefreshCache()
-- #538: an author the cache does not know, with the roster moved since, reads the roster at once at most every
-- MISS_GAP (most are strangers: trade, a pug); a new member's first line still gets their prefix.
do
  local refreshes, realRefresh = 0, CT._RefreshCache
  CT._RefreshCache = function(...) refreshes = refreshes + 1; return realRefresh(...) end
  local keepCoalesce = GuildOS.Coalesce
  GuildOS.Coalesce = function() end
  CT._missAt = nil
  for i = 1, 20 do CT._rosterDirty = true; filter(nil, "CHAT_MSG_PARTY", "x", "Stranger" .. i) end
  check(refreshes == 1, "twenty strangers' lines with the roster moving: one roster read (" .. refreshes .. ")")
  CLOCK = CLOCK + CT.MISS_GAP
  roster[#roster + 1] = { "Newbie", 3, 70, true, 0, "", "" }
  CT._rosterDirty = true
  filter(nil, "CHAT_MSG_PARTY", "x", "Newbie")
  check(refreshes == 2 and CT._cache[K("Newbie")] ~= nil, "past MISS_GAP a new member's first line reads it")
  table.remove(roster)
  CT._RefreshCache, GuildOS.Coalesce = realRefresh, keepCoalesce
  CT:_RefreshCache()
end
MM:SetNick(K("Bob"), "Bobby")
local tips = {}
MM:TooltipLines({ AddLine = function(_, l) tips[#tips + 1] = l end }, K("Bob"), "alt [safe]", "")
check(tips[1] == "Nickname: Bobby" and tips[2] == "On the safe list (tag in the note)", "the tooltip's lines")

-- The history log's tags have keys of their own: L["Back"] is the navigation's ("上一步", "Zurück").
do
  local f = assert(io.open(ADDON .. "/UI/ManagementPanel.lua", "rb"))
  local src = f:read("*a")
  f:close()
  check(src:find('back    = { txt = L["Back from inactivity"]', 1, true)
    and src:find('onote   = { txt = L["Officer note changed"]', 1, true), "the log's Back and Officer note tags")
end

-- ── 8. More date formats read from notes ────────────────────────────────
check(ymd("03/02/2025", "dmy") == "2025-02-03" and ymd("03/02/2025", "mdy") == "2025-03-02", "dd/mm/yyyy, and mm/dd/yyyy month first")
check(ymd("02/13/2025", "dmy") == "2025-02-13", "mm/dd/yyyy on a day-first client: read when the day is above 12")
check(ymd("02/03/2025", "dmy") == "2025-03-02", "and when it is not, the client's order decides (2 March, not 3 February)")
check(ymd("15.01.2025", "mdy") == "2025-01-15" and ymd("5.1.2025", "mdy") == "2025-01-05", "dd.mm.yyyy, day first everywhere")
check(ymd("15-01-25", "dmy") == "2025-01-15" and ymd("15-01-25", "mdy") == "2025-01-15",
  "dd-mm-yy first whenever it is a real day: 15-01-25 is 15 Jan 2025, never 2015-01-25")
check(ymd("03-02-25", "dmy") == "2025-02-03" and ymd("03-02-25", "mdy") == "2025-03-02", "a valid dd-mm-yy keeps the order rule")
check(ymd("24-01-29", "dmy") == "2024-01-29" and ymd("24-01-29", "mdy") == "2024-01-29",
  "yy-mm-dd only where dd-mm-yy is impossible (2029 is after maxYear): 29 Jan 2024")
check(ymd("25-12-31", "dmy") == "2025-12-31", "25-12-31: no year 2031, so 31 Dec 2025")
check(ymd("26-02-30", "dmy") == nil, "neither reading a real day (2030; 30 Feb): no date")
check(ymd("25/01/15", "dmy") == "2015-01-25", "yy-mm-dd only with dashes: slashes keep dd/mm/yy")
check(ymd("25-13-01", "dmy") == nil, "no month 13 either way")
check(ymd("15 Jan 2025", "mdy") == "2025-01-15" and ymd("15 January 2025", "dmy") == "2025-01-15", "15 Jan 2025, 15 January 2025")
check(ymd("Jan 15, 2025", "dmy") == "2025-01-15" and ymd("January 15 2025", "dmy") == "2025-01-15", "Jan 15, 2025")
check(ymd("15th of March 2025", "dmy") == "2025-03-15" and ymd("15-Mar-2025", "dmy") == "2025-03-15", "15th of March, 15-Mar-2025")
check(ymd("15 sept. 2025", "dmy") == "2025-09-15" and ymd("JAN 2 2025", "dmy") == "2025-01-02", "a short name with a dot, any case")
check(ymd("tank 15 Jan 25 ok", "dmy") == "2025-01-15", "a two-digit year after a month name")
check(ymd("Jan 15 25", "dmy") == nil, "month first takes a four-digit year only")
check(ymd("31 Feb 2025", "dmy") == nil and ymd("Feb 29, 2024", "dmy") == "2024-02-29", "an impossible day is still no date")
check(ymd("May 2025", "dmy") == nil and ymd("15 Foo 2025", "dmy") == nil, "no day, or no month: no date")
check(ymd("15 Jan 2031", "dmy") == nil, "a named month's year after maxYear is no date")
check(ymd("2025年1月15日", "mdy") == "2025-01-15" and ymd("2025년 1월 15일", "dmy") == "2025-01-15", "the CJK year, month and day marks")
local _, ns, ne = ND.Parse("main Joined: Jan 5, 2025 ok", "dmy", 2026)
check(ns == 6 and ne == 24, "a named date's span, its \"word:\" included (" .. tostring(ns) .. "," .. tostring(ne) .. ")")
check(ymd("Jan 5, 2025 and 03/02/24", "dmy") == "2025-01-05" and ymd("03/02/24 and Jan 5, 2025", "dmy") == "2024-02-03",
  "the first date written wins, named or not")
t, how = ND.Compose("tank 15 Jan 2024", "03/02/25", "dmy", 2026)
check(t == "tank 03/02/25" and how == "replace", "a named date in a note is a date Compose swaps, from a confirmation")
-- The client's language: its short and full names (as Locales give them), Russian in the genitive, any case.
local L = GuildOS.L
local function lang(t2)
  for k, v in pairs(t2) do rawset(L, k, v) end
  ND.ForgetMonthNames()
end
lang({ Jan = "jan", January = "janeiro", Feb = "fev", February = "fevereiro", Dec = "dez", December = "dezembro" })
check(ymd("15 de jan 2025", "dmy") == "2025-01-15" and ymd("15 de janeiro de 2025", "dmy") == "2025-01-15", "15 de jan 2025, ptBR")
check(ymd("3 fev 2025", "dmy") == "2025-02-03" and ymd("24 de dezembro de 2024", "dmy") == "2024-12-24", "fev, dezembro")
lang({ Jan = "янв", January = "январь", Feb = "фев", February = "февраль", Dec = "дек", December = "декабрь" })
check(ymd("15 января 2025", "dmy") == "2025-01-15" and ymd("15 ЯНВАРЯ 2025", "dmy") == "2025-01-15", "Russian, genitive, capitals")
check(ymd("3 фев 2025", "dmy") == "2025-02-03" and ymd("Jan 15, 2025", "dmy") == "2025-01-15", "a short name, and English still")
lang({ Jan = "janv.", January = "janvier", Feb = "févr.", February = "février", Dec = "déc.", December = "décembre" })
check(ymd("1er janvier 2025", "dmy") == "2025-01-01" and ymd("3 févr. 2025", "dmy") == "2025-02-03"
  and ymd("24 DÉCEMBRE 2024", "dmy") == "2024-12-24", "French: 1er janvier, févr., accented capitals")
lang({ Jan = "1월", January = "1월" })
check(ND.MonthNames()["1월"] == nil, "a name with a digit (koKR, zhCN) is left to the CJK marks")
for _, k in ipairs({ "Jan", "January", "Feb", "February", "Dec", "December" }) do rawset(L, k, nil) end
ND.ForgetMonthNames()
check(ND.Fold("ÉTÉ Январь.") == "été январь", "the fold: ASCII, accented capitals, Cyrillic, a trailing dot")
-- Writing is unchanged: the four formats only.
check(#ND.FORMATS == 4 and ND.Format(day, "dd/mm/yy") == "03/02/25", "the written formats are the same four")

-- ── 9. A main's date for the whole alt group ────────────────────────────
GuildOS.db.memberHistory, GuildOS.State.noteDates = {}, {}
ND:Initialize()
h = GuildOS.db.memberHistory
ND:SetTarget("officer")
ND:SetLabel(false)
ND:SetWithSeen(false)
roster = {
  { "Arthas", 1, 70, true, 0, "", "" },
  { "Mainy", 3, 70, true, 0, "", "" },
  { "Alta", 3, 70, true, 0, "", "" },                       -- seen by GuildOS later: takes it
  { "Altb", 3, 70, true, 0, "", "" },                       -- seen earlier than the main's day: not taken
  { "Altc", 3, 70, true, 0, "", "Joined: 01/01/24" },       -- a real day from a note: not taken
  { "Altd", 3, 70, true, 0, "", string.rep("n", 27) },      -- seen later, no room in the note: asked, not written
  { "Solo", 3, 70, true, 0, "", "" },
}
local mainT = os.time({ year = 2025, month = 2, day = 3, hour = 20 })
MH.ApplyJoin(h, K("Mainy"), mainT, false)
MH.EnsureOpen(h, K("Alta"), NOW - 5 * 86400)
MH.EnsureOpen(h, K("Altb"), os.time({ year = 2024, month = 6, day = 1, hour = 9 }))
MH.EnsureOpen(h, K("Altc"), NOW - 5 * 86400)
MH.ApplyNoteJoin(h, K("Altc"), os.time({ year = 2024, month = 1, day = 1, hour = 23 }))
MH.EnsureOpen(h, K("Altd"), NOW - 5 * 86400)
MH.EnsureOpen(h, K("Solo"), NOW - 5 * 86400)
GuildOS.db.altLinks = { [K("Alta")] = K("Mainy"), [K("Altb")] = K("Mainy"), [K("Altc")] = K("Mainy"), [K("Altd")] = K("Mainy"),
                        [K("Gonealt")] = K("Mainy") }   -- Gonealt is not on the roster
check(ND.AltTakes({ joinAt = NOW, joinEst = true }, NOW - 10) and not ND.AltTakes({ joinAt = NOW, joinEst = true }, NOW + 10)
  and not ND.AltTakes({ joinAt = NOW }, NOW - 10) and ND.AltTakes({}, NOW)
  and not ND.AltTakes({ joinAt = NOW, joinEst = true, joinSrc = "note" }, NOW - 10)
  and not ND.AltTakes({ joinAt = NOW - 99, leftAt = NOW }, NOW - 100), "which alt takes the main's day")
local offers = ND:AltOffers({ K("Mainy"), K("Solo") })
local altNames = {}
for _, a in ipairs(offers[1] and offers[1].alts or {}) do altNames[#altNames + 1] = a.name end
check(#offers == 1 and table.concat(altNames, ",") == "Alta,Altd", "the main's alts without a real date: " .. table.concat(altNames, ","))
check(#ND:AltOffers({ K("Solo") }) == 0 and #ND:AltOffers({ K("Alta") }) == 0, "no offer for a member only seen, nor for an alt")
shown = nil
printed = {}
ND:WriteOne("Mainy")
check(roster[2][7] == "03/02/25", "the main's note is written")
check(shown and shown.which == "GUILDOS_NOTE_DATE_ALTS" and shown.text:find("Alta, Altd", 1, true) and shown.text:find("2 alt", 1, true),
  "then one question for the group: " .. tostring(shown and shown.text))
local offerData = shown.data
writes = {}
check(ND:ApplyToAlts(offerData) == 2, "accepted: both alts' histories take the main's day")
local aT, aEst = MH:JoinedAt(K("Alta"))
check(os.date("%Y-%m-%d", aT) == "2025-02-03" and aEst and MH:JoinedFromNote(K("Alta")), "as a day read from a note (the game's line still wins)")
check(#writes == 0 and ND:Run() and #ND:Run().items == 1 and ND:Run().items[1].name == "Alta", "a run of the silent notes only")
runTimers()
check(roster[3][7] == "03/02/25" and roster[6][7] == string.rep("n", 27), "Alta's note written; Altd's, without room, untouched")
check(said("2 alt(s) took their main's date; 1 note(s) to write, 1 to confirm."), "the officer is told the rest waits for a confirmation")
for _, w in ipairs(writes) do check(#w.note <= 31, "within 31 bytes") end
check(roster[4][7] == "" and roster[5][7] == "Joined: 01/01/24", "the others' notes are left alone")
local planned = {}
for _, it in ipairs((ND:Plan())) do planned[it.name] = it.how end
check(planned.Altd == "full", "Altd waits in Whole guild, which asks before cutting its note")
ND:Stop()
-- The finished run asks no second time for the same group (its alts have a date now).
shown = nil
ND:WriteOne("Mainy")
check(shown == nil, "no alt left without a date: no question")
-- An import of a main's date from a note offers the same.
GuildOS.db.memberHistory = {}
h = GuildOS.db.memberHistory
roster[2][7], roster[3][7] = "Joined: 05/06/24", ""
MH.EnsureOpen(h, K("Mainy"), NOW - 3 * 86400)
MH.EnsureOpen(h, K("Alta"), NOW - 3 * 86400)
shown = nil
local imp2 = ND:ImportPlan("dmy")
check(ND:ApplyImport(imp2) >= 1 and shown and shown.which == "GUILDOS_NOTE_DATE_ALTS" and shown.data[1].alts[1].name == "Alta",
  "an import of the main's date offers it to the alts")
check(ND:ApplyToAlts(shown.data) == 1 and os.date("%Y-%m-%d", (MH:JoinedAt(K("Alta")))) == "2024-06-05", "Alta takes 05/06/24")
ND:Stop()
-- A whole-guild run asks once, at its end, for every main it wrote.
GuildOS.db.memberHistory = {}
h = GuildOS.db.memberHistory
for _, m in ipairs(roster) do m[7] = "" end
MH.ApplyJoin(h, K("Mainy"), mainT, false)
MH.EnsureOpen(h, K("Alta"), NOW - 3 * 86400)
local asked = 0
GuildOS.ShowDialog = function(_, which, text, _, data)
  if which == "GUILDOS_NOTE_DATE_ALTS" then asked = asked + 1 end
  shown = { which = which, text = text, data = data }
end
ND:Start((ND:Plan()))
for _ = 1, 5 do runTimers() end
ND:Next()
check(asked == 1 and roster[2][7] == "03/02/25", "the run's end: one question for the group, once (" .. asked .. ")")
ND:Stop()
myRank = 3
check(ND:ApplyToAlts(shown.data) == 0 and not ND:OfferAlts({ K("Mainy") }), "a member can neither apply nor be asked")
myRank = 1
GuildOS.db.altLinks = {}

-- ── 10. Safe marks with an end ──────────────────────────────────────────
GuildOS.db.memberMarks = nil
GuildOS.ShowDialog = function() end
roster = {
  { "Arthas", 1, 70, true, 0, "", "" },
  { "Ana", 3, 70, false, 60, "", "" },
  { "Bob", 3, 70, false, 60, "", "" },
  { "Cid", 3, 70, false, 60, "", "" },
}
local DAYS = 86400
local u7 = MM.UntilOf("7", nil, NOW)
local d7 = os.date("*t", u7)
check(d7.day == 30 and d7.month == 11 and d7.hour == 23 and d7.min == 59, "7 days: to the end of the seventh day from now")
check(MM.UntilOf("forever", nil, NOW) == nil and select(2, MM.UntilOf("forever", nil, NOW)) == "forever"
  and MM.UntilOf(nil, nil, NOW) == nil, "forever: no end")
local uDate = MM.UntilOf("date", "15/01/2027", NOW, "dmy")
check(uDate and os.date("%Y-%m-%d %H:%M", uDate) == "2027-01-15 23:59", "until a date the notes' parser reads")
check(os.date("%Y-%m-%d", (MM.UntilOf("date", "Jan 15, 2027", NOW, "dmy"))) == "2027-01-15", "a named month too")
check(select(2, MM.UntilOf("date", "15/01/2025", NOW, "dmy")) == "bad" and select(2, MM.UntilOf("date", "soon", NOW)) == "bad"
  and select(2, MM.UntilOf("0", nil, NOW)) == "bad" and select(2, MM.UntilOf("date", "15/01/2040", NOW, "dmy")) == "bad",
  "a past date, no date, 0 days or one too far ahead: refused")
published = {}
check(MM:SetSafe(K("Ana"), true, u7) and MM:IsMarkedSafe(K("Ana")) and MM:SafeUntil(K("Ana")) == u7, "safe for 7 days")
check(published[1].data.items[1].u == u7, "the end goes on the wire as u")
check(not MM:SetSafe(K("Ana"), true, u7), "the same mark again: nothing")
check(MM:SetSafe(K("Ana"), true, uDate) and MM:SafeUntil(K("Ana")) == uDate, "another end: the mark changes")
check(MM:SetSafe(K("Ana"), true, u7) and not MM:SetSafe(K("Bob"), true, NOW - 10) and not MM:IsMarkedSafe(K("Bob")),
  "an end in the past is refused")
check(MM:SetSafe(K("Bob"), true) and MM:SafeUntil(K("Bob")) == nil, "Bob for good")
check(MM:IsMarkedSafe(K("Ana"), u7 - 1) and not MM:IsMarkedSafe(K("Ana"), u7) and MM:IsMarkedSafe(K("Bob"), NOW + 400 * DAYS),
  "a mark counts until its end, and not from then on")
local tips2 = {}
MM:TooltipLines({ AddLine = function(_, l) tips2[#tips2 + 1] = l end }, K("Ana"), "", "")
check(tips2[1] == "On the safe list until 30/11", "the tooltip says until when: " .. tostring(tips2[1]))
check(MM:UntilText(u7) == "until 30/11" and MM:UntilText(uDate) == "until 15/01/2027", "until 30/11; another year has its year")
-- The bulk actions and the inactivity: protected until the end, not after it.
check(preview("remove") == "Cid", "before the end: Ana and Bob are out of a removal")
local savedNow = NOW
NOW = u7 + 60
check(preview("remove") == "Ana,Cid" and preview("demote") == "Ana,Cid", "after Ana's end: she is in a removal and a demotion again")
local inact = {}
for _, m in ipairs(GuildOS.GuildManager:GetInactiveMembers(30)) do inact[m.name] = m.safe or false end
check(inact.Ana == false and inact.Bob == true and inact.Cid == false, "the inactivity list marks who is safe now")
local review = {}
for _, m in ipairs(GuildOS.GuildManager:GetInactiveMembers(30, nil, true)) do review[#review + 1] = m.name end
table.sort(review)
check(table.concat(review, ",") == "Ana,Cid", "and leaves them out when asked (the digest's count)")
-- Lazily cleaned: the next look drops it, its time kept so no copy brings it back.
local held = GuildOS.db.memberMarks.safe[K("Ana")]
local heldAt = held.at
check(table.concat(MM:SafeKeys(), ",") == K("Bob") and GuildOS.db.memberMarks.safe[K("Ana")] == nil
  and GuildOS.db.memberMarks.rev.safe[K("Ana")] == heldAt, "the safe list drops the ended mark; its time stays in rev")
check(MM:Apply({ { s = "safe", k = K("Ana"), v = true, t = heldAt, b = "Arthas", u = u7 } }, "Jaina") == 0
  and MM:Apply({ { s = "safe", k = K("Ana"), v = true, t = heldAt, b = "Arthas" } }, "Jaina") == 0,
  "an officer's copy of it, with its end or (an older client's) without, does not come back")
check(MM:SetSafe(K("Ana"), true) and GuildOS.db.memberMarks.safe[K("Ana")].at > heldAt and MM:IsMarkedSafe(K("Ana")),
  "marked again: a later time")
NOW = savedNow
-- The sync: the end checked off the network; an older client's entry (no u) still taken.
local t0 = NOW - 100
check(MM:Apply({ { s = "safe", k = K("Cid"), v = true, t = t0, b = "Jaina" } }, "Jaina") == 1 and MM:SafeUntil(K("Cid")) == nil,
  "an older client's mark, without an end: for good")
local bad = {
  { s = "safe", k = K("Cid"), v = true, t = t0 + 1, u = "soon" },
  { s = "safe", k = K("Cid"), v = true, t = t0 + 1, u = 0 / 0 },
  { s = "safe", k = K("Cid"), v = true, t = t0 + 1, u = math.huge },
  { s = "safe", k = K("Cid"), v = true, t = t0 + 1, u = t0 },
  { s = "safe", k = K("Cid"), v = true, t = t0 + 1, u = t0 + 1 + MM.UNTIL_MAX + 1 },
  { s = "safe", k = K("Cid"), v = true, t = t0 + 1, u = { 1 } },
}
for i, it in ipairs(bad) do check(MM.Valid(it, NOW, "Jaina") == nil, "a bad end is refused (" .. i .. ")") end
check(MM:Apply(bad, "Jaina") == 0 and MM:SafeUntil(K("Cid")) == nil, "and none of them applies")
local _, _, e2 = MM.Valid({ s = "safe", k = K("Cid"), v = false, t = t0 + 2, u = NOW + 10 }, NOW, "Jaina")
check(e2 and e2.u == nil, "an end on a cleared mark means nothing: dropped")
_, _, e2 = MM.Valid({ s = "nick", k = K("Cid"), v = "C", t = t0 + 2, u = "x" }, NOW, "Jaina")
check(e2 and e2.u == nil, "a nickname never has one")
check(MM:Apply({ { s = "safe", k = K("Cid"), v = true, t = t0 + 3, b = "Jaina", u = NOW + 3 * DAYS + 0.5 } }, "Jaina") == 1
  and MM:SafeUntil(K("Cid")) == math.floor(NOW + 3 * DAYS + 0.5), "a good end is taken, whole seconds")
check(MM:Apply({ { s = "safe", k = K("Cid"), v = true, t = t0 + 3, b = "Jaina" } }, "Jaina") == 0
  and MM:SafeUntil(K("Cid")) ~= nil, "the same mark from an older client (no u) never takes the end away")
check(MM.Wins({ at = 5, v = true, by = "J", u = 9 }, { at = 5, v = true, by = "J" })
  and not MM.Wins({ at = 5, v = true, by = "J" }, { at = 5, v = true, by = "J", u = 9 }), "at the same time, the end wins")
check(MM:Apply({ { s = "safe", k = K("Bob"), v = true, t = NOW + 1, b = "Jaina", u = NOW + 2 } }, "Jaina") == 1, "a short mark arrives")
NOW = NOW + 10
check(not MM:IsMarkedSafe(K("Bob")), "and ends")
published = {}
MM:Backfill()
local sentBob = false
for _, it in ipairs(published[1] and published[1].data.items or {}) do if it.k == K("Bob") then sentBob = true end end
check(not sentBob and GuildOS.db.memberMarks.safe[K("Bob")] == nil, "an ended mark is not sent at the backfill: pruned")
NOW = savedNow
-- The command: "/gos safe Ana 14d" marks with an end; a plain name still toggles.
MM:SetSafe(K("Ana"), false)
printed = {}
MM:CommandSafe("Ana 14d")
check(MM:IsMarkedSafe(K("Ana")) and MM:SafeUntil(K("Ana")) == MM.UntilOf("14", nil, NOW) and said("until"), "safe for 14 days by command")
MM:CommandSafe("Ana 30d")
check(MM:SafeUntil(K("Ana")) == MM.UntilOf("30", nil, NOW), "a new end on a marked member")
MM:CommandSafe("Ana")
check(not MM:IsMarkedSafe(K("Ana")), "the name alone takes it off")
MM:CommandSafe("Ana", u7)
check(MM:SafeUntil(K("Ana")) == u7, "the screen's end comes with the name")
printed = {}
MM:CommandSafe("")
check(said("Ana (until 30/11)"), "the list says until when")

-- ── 11. The Inactivity list's notes and Keep (#682) ─────────────────────
GuildOS.db.memberMarks = nil
roster = {
  { "Arthas", 1, 70, true, 0, "", "" },
  { "Ana", 3, 70, false, 60, "healer alt", "trial, ask Bob" },
  { "Bob", 3, 70, false, 60, "[safe] tank", "" },
  { "Cid", 3, 70, false, 60, "", "" },
}
local function inactiveBy()
  local o = {}
  for _, m in ipairs(GuildOS.GuildManager:GetInactiveMembers(30, false)) do o[m.name] = m end
  return o
end
local im = inactiveBy()
-- The days away on a declared absence are not days offline (Modules/Absences.lua): 60 days gone, 35 of them away.
GuildOS.Absences = { AwayDays = function(_, k) return k == K("Ana") and 35 or 0 end, IsAway = function() return false end }
im = inactiveBy()
check(im.Ana == nil and im.Cid and im.Cid.daysOffline == 60, "back from an absence: counted from the return, not from the last visit")
GuildOS.Absences = nil
im = inactiveBy()
check(im.Ana.note == "healer alt" and im.Ana.onote == "trial, ask Bob", "the list carries both notes")
viewOfficer = false
check(inactiveBy().Ana.onote == "" and inactiveBy().Ana.note == "healer alt", "no officer note without the right to see it")
viewOfficer = true
check(im.Bob.safe and not im.Bob.marked and MM:SafeLabel(im.Bob) == "Safe (tag in the note)", "safe by the tag, said in words")
check(MM:SafeLabel(im.Cid) == "", "not safe: no label")
local entries = {}
MM:KeepMenu(function(e) entries[#entries + 1] = e end, K("Cid"), "Cid", function() entries.after = true end)
check(entries[1].title and entries[1].text == "Cid" and #entries == 1 + #MM.DURATIONS + 1, "Keep: the name, 7/14/30 days, for good")
entries[2].func()
im = inactiveBy()
check(entries.after and im.Cid.safe and im.Cid.marked and im.Cid.safeUntil == MM.UntilOf("7", nil, NOW)
  and MM:SafeLabel(im.Cid) == "Safe until 30/11", "Keep > 7 days: safe until the end of the 7th day")
local again = {}
MM:KeepMenu(function(e) again[#again + 1] = e end, K("Cid"), "Cid")
check(again[#again].text == "Off the safe list", "a marked member can be taken off")
again[#again - 1].func()
check(MM:IsMarkedSafe(K("Cid")) and MM:SafeUntil(K("Cid")) == nil and MM:SafeLabel(inactiveBy().Cid) == "Safe", "for good: no end")
again[#again].func()
check(not MM:IsMarkedSafe(K("Cid")), "off the safe list")
local bobMenu = {}
MM:KeepMenu(function(e) bobMenu[#bobMenu + 1] = e end, K("Bob"), "Bob")
check(bobMenu[#bobMenu].text == "Safe for good", "safe by the tag only: nothing to take off here (the note is the officers')")
myRank = 3
local none = {}
MM:KeepMenu(function(e) none[#none + 1] = e end, K("Cid"), "Cid")
check(#none == 0, "not an officer: no menu")
myRank = 1
check(GuildOS.GuildManager:InactiveHideSafe(), "the list hides the safe list by default")
GuildOS.GuildManager:SetInactiveHideSafe(false)
check(not GuildOS.GuildManager:InactiveHideSafe(), "and the officer can show it")
local panelSrc = io.open(ADDON .. "/UI/ManagementPanel.lua"):read("*a")
local inactSrc = panelSrc:match("local function BuildInactiveSub(.-)local function BuildSuggestSub")
check(inactSrc:find("MM:KeepMenu", 1, true) and inactSrc:find("MM:SafeLabel(m)", 1, true)
  and inactSrc:find('safeText == ""', 1, true) and inactSrc:find("InactiveHideSafe", 1, true)
  and inactSrc:find('row:SetScript("OnEnter"', 1, true) and inactSrc:find('L["Officer note: %s"], m.onote', 1, true),
  "the Inactivity screen draws Keep, the safe label (no Remove for them), the filter and the notes' tooltip")

print(("note-dates: %d checks passed"):format(checks))
