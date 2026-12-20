-- The level cap (issue #53), run against the real Core/Core.lua, Core/Compat.lua and the
-- modules that read it, once as TBC Anniversary and once as WoW: Forever.
--
-- Forever stops at 60. Every "top level" check said 70, so a Forever guild of 60s had no
-- raid-ready members on the dashboard, no ding, and a top level bracket nobody reached.
--
--   luajit -e 'ADDON="."' tools/level-cap.lua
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

-- ── The client the files need while they load ───────────────────────────
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function CreateFrame()
  local f = {}
  function f:RegisterEvent() end
  function f:SetScript() end
  return f
end
function hooksecurefunc() end
function GetRealmName() return "Realm" end
function GetServerTime() return 1790000000 end
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}

local function load(game)
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "70124", "", 16001 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
  else
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
  end
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Modules/GuildAnalytics.lua")
  dofile(ADDON .. "/Modules/Milestones.lua")
  dofile(ADDON .. "/Modules/RecruitScanner.lua")
  GuildOS.db = { milestones = { events = {} } }
  return GuildOS
end

for game, cap in pairs({ anniversary = 70, forever = 60 }) do
  local B = load(game)
  check(B.Client.maxLevel == cap, game .. ": the cap is " .. cap)

  -- The top bracket is the cap; one below it is the decade it sits in.
  check(B.GuildAnalytics:_LevelBracket(cap) == tostring(cap), game .. ": the cap is its own bracket")
  local below = cap - 5
  local lo = math.floor(below / 10) * 10
  check(B.GuildAnalytics:_LevelBracket(below) == lo .. "-" .. (lo + 9), game .. ": below the cap is a decade")

  -- A ding at the cap is a milestone; a level under it is not.
  B.Milestones:Check("A-Realm", { name = "A", level = cap }, cap - 1, nil, true)
  local ev = B.db.milestones.events[1]
  check(ev and ev.type == "ding" and ev.detail == tostring(cap), game .. ": reaching the cap is a ding")
  B.Milestones:Check("B-Realm", { name = "B", level = cap - 1 }, cap - 2, nil, true)
  check(#B.db.milestones.events == 1, game .. ": a level under the cap is not")

  -- The recruit scan stops at the cap.
  check(B.RecruitScanner.DEFAULTS.maxLevel == cap, game .. ": the scan's default top level is the cap")
  -- The sweep's slices stop at the cap too (#467): its seeds start there, and a filter never asks above it.
  local seeds = B.RecruitScanner:_SeedSlices(1, cap + 10, cap)
  check(seeds[1].lmin == cap and seeds[1].lmax == cap and seeds[2].lmax == cap - 1, game .. ": the sweep asks the cap first")
  check(B.Compat.WhoFilter({ lmin = 1, lmax = 70 }) == "1-" .. cap, game .. ": a /who slice stops at the cap")
end

-- A scan whose /who came back with nobody says, on WoW: Forever, that the client may block it (audit B13, #45).
-- Driven through the sweep (#467): the click, then the answer's WHO_LIST_UPDATE or the 6 s timeout.
for game, said in pairs({ anniversary = false, forever = true }) do
  local B = load(game)
  dofile(ADDON .. "/Core/Utils.lua")
  local R = B.RecruitScanner
  B.db.recruitScanner = { classes = {} }
  B.IsOfficer = function() return true end
  local now, timers, onEvent = 0, {}, nil
  function GetTime() return now end
  C_Timer = { After = function(d, fn) timers[#timers + 1] = { at = now + d, fn = fn } end }
  local function wait(sec)
    now = now + sec
    for i = #timers, 1, -1 do
      local t = timers[i]
      if t.at <= now then table.remove(timers, i); t.fn() end
    end
  end
  R._whoFrame = { RegisterEvent = function() end, UnregisterEvent = function() end,
                  SetScript = function(_, _, fn) onEvent = fn end }
  onEvent = function() R:_OnWhoEvent() end
  local whoN = 0
  C_FriendList = { GetNumWhoResults = function() return whoN end, SendWho = function() end,
                   GetWhoInfo = function() return { fullName = "Guilded", level = 10, filename = "MAGE", fullGuildName = "G" } end }
  check(not R:WhoMaybeBlocked(), game .. ": before any scan, nothing is said")
  check(R:Scan() == true, game .. ": the click sends the /who")
  onEvent(nil, "WHO_LIST_UPDATE")
  check(R:WhoMaybeBlocked() == said, game .. ": an empty /who " .. (said and "says it may be blocked" or "says nothing more"))
  R._sweep, R._whoRaw, R._scanDone = nil, nil, nil
  wait(7)
  check(R:Scan() == true, game .. ": another")
  wait(7)   -- the 6 s timeout, no WHO_LIST_UPDATE at all
  check(R:WhoMaybeBlocked() == said, game .. ": so does a /who that never answered")
  R._sweep, R._whoRaw, R._scanDone = nil, nil, nil
  whoN = 3
  R._CandidateOK = function() return false end   -- every one filtered out: the /who did answer
  wait(7)
  R:Scan()
  onEvent(nil, "WHO_LIST_UPDATE")
  check(not R:WhoMaybeBlocked(), game .. ": a /who that answered, every one filtered out, is not blocked")
  C_FriendList, C_Timer, GetTime = nil, nil, nil
end
local scannerSrc = assert(io.open(ADDON .. "/Modules/RecruitScanner.lua", "rb")):read("*a")
check(scannerSrc:find("RecruitScanner:WhoMaybeBlocked()\n", 1, true), "the results list asks before it says \"No candidates.\"")

print(("level-cap: %d checks passed"):format(checks))
