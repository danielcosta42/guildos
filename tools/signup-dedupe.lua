-- One person on a web raid's two lists, the site's signups and an allied seat approved in game, is one
-- answer: shown once under "Who's going" and counted once in the role tally. Run against the real
-- Calendar under stubbed WoW APIs.
--
--   luajit -e 'ADDON="."' tools/signup-dedupe.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
package.path = ADDON .. "/?.lua;" .. package.path

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

-- ── WoW API surface ───────────────────────────────────────────────────
local NOW = 1760000000
function GetServerTime() return NOW end
function IsInGuild() return true end
function GetRealmName() return "Firemaw" end
function UnitName() return "Tester" end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function CreateFrame()
  return { RegisterEvent = function() end, SetScript = function() end }
end

GuildOS = {
  VERSION = "0.0.0",
  L = setmetatable({}, { __index = function(_, k) return k end }),
  db = { settings = {}, calendar = { events = {}, deleted = {} } },
  Client = { isAnniversary = true, defaultRaidSize = 25 },
  Compat = { PlayerName = function() return "Tester" end },
}
function GuildOS:GetSetting(k) return self.db.settings[k] end
function GuildOS:SetSetting(k, v) self.db.settings[k] = v end
function GuildOS:SafeCall(fn, ...) return pcall(fn, ...) end
function GuildOS:Print() end
function GuildOS:IsOfficer() return true end
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/Calendar.lua")
local Cal = GuildOS.Calendar

-- ── 1. The key: name-realm, any case, a missing realm is this client's ──
check(Cal.SignupKey("Alpha") == Cal.SignupKey("alpha"), "case does not make two people")
check(Cal.SignupKey("Alpha") == Cal.SignupKey("Alpha-Firemaw"), "no realm is this client's realm")
check(Cal.SignupKey("Alpha") ~= Cal.SignupKey("Bravo"), "two names are two people")
check(Cal.SignupKey(nil) == nil and Cal.SignupKey("") == nil, "no name, no key")

-- ── 2. A web raid with somebody on both lists ─────────────────────────
local e = {
  id = "web:r-dupe", when = NOW + 3600,
  signups = {
    { name = "Alpha", class = "WARRIOR", role = "TANK", status = "yes" },
    { name = "Bravo", class = "PRIEST", role = "HEALER", status = "yes" },
  },
  rsvps = {
    -- Alpha again, as an allied seat, in another case and with the realm: the site's entry wins.
    ["alpha-firemaw"] = { name = "ALPHA-Firemaw", class = "WARRIOR", role = "DPS", status = "yes", ally = true },
    -- Charlie only on the allied list: counted.
    ["Charlie-Firemaw"] = { name = "Charlie", class = "MAGE", role = "DPS", status = "yes", ally = true },
    -- An allied seat with no name: filed under its key, and that key is Bravo's.
    ["Bravo-Firemaw"] = { class = "PRIEST", role = "HEALER", status = "yes", ally = true },
    -- A game RSVP that is not an allied seat never counts on a web raid.
    ["Delta-Firemaw"] = { name = "Delta", role = "TANK", status = "yes" },
  },
}

local answers = Cal:WebAnswers(e)
check(#answers == 3, "Alpha, Bravo and Charlie: three answers, not five")
local byName = {}
for _, a in ipairs(answers) do byName[a.name:lower()] = (byName[a.name:lower()] or 0) + 1 end
check(byName.alpha == 1 and byName.bravo == 1 and byName.charlie == 1, "each person once")
local alpha
for _, a in ipairs(answers) do if a.name == "Alpha" then alpha = a end end
check(alpha and alpha.role == "TANK" and not alpha.ally, "both lists: the site's entry is the one kept")

local comp = Cal:GetComposition(e)
check(comp.yes == 3, "counted once each")
check(comp.roles.TANK == 1 and comp.roles.HEALER == 1 and comp.roles.DPS == 1, "and each role once")

-- "Who's going" asks only for the allied seats coming.
e.rsvps["Echo-Firemaw"] = { name = "Echo", status = "tentative", ally = true }
local going = Cal:WebAnswers(e, true)
check(#going == 3, "a tentative allied seat is left out of the ones going")
check(#Cal:WebAnswers(e) == 4, "and is in the full list")

-- ── 3. An allied seat twice under two spellings is one seat ──────────
e.rsvps = {
  a = { name = "Foxtrot", status = "yes", role = "DPS", ally = true },
  b = { name = "foxtrot-Firemaw", status = "yes", role = "DPS", ally = true },
}
check(Cal:GetComposition(e).yes == 3, "the site's two and one allied seat")

-- ── 4. Not a web raid: the game's own answers, untouched ──────────────
check(#Cal:WebAnswers({ id = "abc", rsvps = { x = { name = "X", status = "yes", ally = true } } }) == 0,
  "an event made in game has no web answers")
local own = Cal:GetComposition({ id = "abc", rsvps = { x = { status = "yes", role = "TANK" } } })
check(own.yes == 1 and own.roles.TANK == 1, "an event made in game still counts its RSVPs")

-- ── 5. An event made in game only: one player under two realm spellings and cases ──
local g = { id = "abc2", when = NOW + 3600, rsvps = {
  ["Golf-RealmA"] = { name = "Golf", class = "ROGUE", role = "DPS", status = "yes", ts = 100 },
  ["golf-realmb"] = { name = "GOLF", class = "ROGUE", role = "DPS", status = "tentative", ts = 200 },
  ["Hotel-Firemaw"] = { name = "Hotel", class = "PRIEST", role = "HEALER", status = "yes", ts = 50 },
} }
local ga = Cal:Answers(g)
check(#ga == 2, "Golf stored twice is one answer")
local golf
for _, a in ipairs(ga) do if a.name:lower() == "golf" then golf = a end end
check(golf and golf.status == "tentative", "the newest stamp wins")
local gc = Cal:GetComposition(g)
check(gc.yes == 1 and gc.tentative == 1 and gc.roles.DPS == 0 and gc.roles.HEALER == 1, "counted and tallied once")

-- The catch-up path files a row under this client's key, so a second spelling replaces the first.
local h = { id = "abc3", when = NOW + 3600, rsvps = {} }
GuildOS.db.calendar.events[h.id] = h
Cal:OnRsvpList({ id = h.id, list = {
  { k = "India-RealmA", n = "India", s = "yes", r = "TANK", c = "WARRIOR", t = 100 },
  { k = "india-RealmB", n = "India", s = "yes", r = "TANK", c = "WARRIOR", t = 200 },
} })
local nkeys = 0
for _ in pairs(h.rsvps) do nkeys = nkeys + 1 end
check(nkeys == 1, "two senders' spellings are filed under one key")
check(Cal:GetComposition(h).roles.TANK == 1, "one tank")

print(string.format("signup-dedupe: %d checks passed", checks))
