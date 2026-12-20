-- Raids › Tonight (specs/tonight, #604): UI/TonightPanel.lua's data half, with the real Modules/RaidPlan.lua, under
-- a stub client. Which raid is tonight's (the site's planned raid, else the calendar's, the calendar's when it comes
-- first and is not the site raid's own copy, never last night's roster); this player's answer, read from the site's
-- sign-ups or the calendar; this player's tasks per boss; the loot rule line; the empty state's sentence.
--
--   luajit -e 'ADDON="."' tools/tonight.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
local checks, fails = 0, {}
local function check(cond, what)
  checks = checks + 1
  if not cond then fails[#fails + 1] = what end
end

local NOW = 1765000000
function GetServerTime() return NOW end
local ME = "Chehul"

local roster, foreign, calEvent, calRsvp, webIds = nil, nil, nil, nil, {}
local lootStatus, lootRule = nil, { model = "rolls" }
GuildOS = {
  L = setmetatable({}, { __index = function(_, k) return k end }),
  UI = { GAP = 6, SP = { GAP = 12 } },
  Colors = {},
  Compat = {
    PlayerName = function() return ME end,
    IsSecret = function() return false end,
  },
}
function GuildOS:GetPlayerKey(name) return name .. "-Realm" end
function GuildOS:SanitizeUserText(t) return t end
GuildOS.CompanionImport = {
  ActiveRoster = function() return roster end,
  ForeignLine = function() return foreign end,
}
GuildOS.Calendar = {
  WebEventId = function(_, r) return webIds[r] end,
  IsWebEvent = function(_, e) return e.web == true end,
  MyRsvp = function() return calRsvp end,
}
GuildOS.UI.Agora = { NextRaid = function() return calEvent end }
GuildOS.LootRule = {
  NightStatus = function() return lootStatus, lootRule end,
  Active = function() return lootRule end,
  ModelName = function(_, rule) return rule.model == "rolls" and "Rolls (MS > OS)" or rule.model end,
  NightExternal = function() return false end,
}

dofile(ADDON .. "/Modules/RaidPlan.lua")
dofile(ADDON .. "/UI/TonightPanel.lua")
local T = GuildOS.UI.Tonight
check(T and type(GuildOS.CreateTonightPanel) == "function", "the screen and its data half load")

-- ── 1. Which raid ──────────────────────────────────────────────────────
check(T:Raid() == nil, "no roster and no calendar raid: no raid (the empty state)")
check(T:EmptyText() == "No raid planned yet. The calendar shows what is coming.", "the empty state's one sentence")
foreign = "The website's raids are for the guild Outra, not Chama."
check(T:EmptyText() == foreign, "the site's raids all another guild's: the empty state says whose")
foreign = nil

calEvent = { id = "c1", title = "Karazhan", when = NOW + 3600, kind = "RAID" }
local r = T:Raid()
check(r and r.source == "calendar" and r.title == "Karazhan" and r.when == NOW + 3600, "only the calendar's: the calendar raid")
check(r.rsvpText == "You haven't answered yet" and r.rsvpWarn, "not answered: said, in the warning ink")
calRsvp = { status = "yes" }
r = T:Raid()
check(r.rsvp == "yes" and r.rsvpText == "You're coming" and not r.rsvpWarn, "answered yes on the calendar")
calRsvp = { status = "no" }
check(T:Raid().rsvpText == "You said you're not coming", "answered no")
calRsvp = nil
calEvent.web = true
check(T:Raid().rsvpText == "You haven't signed up on the site yet", "a site raid on the calendar is answered on the site")
calEvent.web = nil

roster = { raidId = "r1", title = "Gruul", startsAt = NOW + 7200, size = 25,
           members = {}, signups = { { name = "Ana", invite = true } } }
r = T:Raid()
check(r.source == "calendar", "the calendar's raid comes first (an hour before the site's): the calendar's")
webIds[roster] = "c1"
r = T:Raid()
check(r.source == "site" and r.title == "Gruul" and r.roster == roster, "the calendar's raid is the site raid's own copy: the site's")
webIds[roster] = nil
calEvent.when = NOW + 9000
check(T:Raid().source == "site", "the site's raid comes first: the site's")
roster.startsAt = NOW - 7 * 3600
check(T:Raid().source == "calendar", "last night's roster (seven hours ago) gives way to the calendar")
calEvent = nil
check(T:Raid() == nil, "and alone it is no raid tonight")
roster.startsAt = nil
r = T:Raid()
check(r and r.source == "site" and r.when == nil, "a roster with no start (pasted) is tonight's")
roster.startsAt = NOW + 7200
roster.title = ""
roster.instance = "Gruul's Lair"
check(T:Raid().title == "Gruul's Lair", "no title: the instance")

-- ── 2. My answer on the site ───────────────────────────────────────────
local function answer(p)
  roster.signups = { { name = "Ana", invite = true }, p }
  return T:Raid()
end
check(answer({ name = "chehul", invite = true }).rsvp == "yes", "invited: coming (the name in any capitals)")
check(answer({ name = "Chehul", why = "wait", wait = 2 }).rsvpText == "You're on the standby", "on the standby")
check(answer({ name = "Chehul", status = "tentative" }).rsvpText == "You said maybe", "maybe")
check(answer({ name = "Chehul", why = "refused" }).rsvp == "no", "refused: not coming")
r = answer({ name = "Chehul", why = "pending" })
check(r.rsvp == "pending" and r.rsvpWarn, "waiting for approval, in the warning ink")
check(answer({ key = "Chehul-Realm", name = "Other" }).rsvp == "yes", "found by the site's key")
r = answer({ name = "Bia", invite = true })
check(r.rsvp == nil and r.rsvpText == "You haven't signed up on the site yet", "not in the sign-ups: not signed up")
roster.signups = nil
roster.members = { { name = "Chehul" } }
check(T:Raid().rsvp == "yes", "a v1 roster names who is in it")
roster.members = {}

-- ── 3. My tasks ────────────────────────────────────────────────────────
check(#T:MyTasks() == 0, "no plan: no task")
roster.plan = {
  notes = { { boss = "High King Maulgar", text = "Kill order" }, { boss = "Gruul", text = "Spread" } },
  assignments = {
    { boss = "High King Maulgar", name = "Chehul", kind = "tank", target = "Olm" },
    { boss = "High King Maulgar", name = "Ana", kind = "heal" },
    { boss = "Gruul", name = "Ana", kind = "kite" },
    { boss = "Gruul", key = "Chehul-Realm", name = "Chehul", kind = "interrupt", note = "kick" },
    { boss = "Gruul", name = "chehul", kind = "position", note = "north" },
  },
}
local tasks = T:MyTasks()
check(#tasks == 2 and tasks[1].boss == "High King Maulgar" and tasks[2].boss == "Gruul", "one line a boss of mine, in the plan's order")
check(tasks[1].text == "Tank · {Olm}", "the task's line: " .. tostring(tasks[1].text))
check(tasks[2].text == "Interrupt · kick; Position · north", "two tasks on one boss, one line: " .. tostring(tasks[2].text))

-- ── 4. The loot rule line ──────────────────────────────────────────────
local text, warn = T:LootLine()
check(text == "Loot rule: Rolls (MS > OS) (in force once the raid is on)" and not warn, "no rule from the site: the guild's rule in force")
lootStatus = "external"
text = T:LootLine()
check(text == "This raid's loot is handled outside GuildOS (set on guildos.me).", "the raid's own line first: " .. tostring(text))
lootStatus = nil

if #fails > 0 then
  for _, f in ipairs(fails) do io.stderr:write("FAIL: " .. f .. "\n") end
  os.exit(1)
end
print(string.format("tonight: %d checks passed", checks))
