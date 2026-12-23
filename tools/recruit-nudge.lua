-- The recruiting reminder (issue #714), run against the real Modules/RecruitNudge.lua and UI/Agora.lua: what the
-- site's GOSGILD1.recruitNudge shows, to whom, for how long "Not now" holds, and the address it hands over.
--
--   luajit -e 'ADDON="."' tools/recruit-nudge.lua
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

local NOW, DAY = 1790000000, 86400
local OFFICER, ALLOWED, BLOCK = true, true, nil
function GetServerTime() return NOW end
time = function() return NOW end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function IsInGuild() return true end
function GetGuildInfo() return "Ashen Vow", "GM", 0 end
function CreateFrame()
  return setmetatable({}, { __index = function() return function() end end })
end
GuildOS = {
  L = setmetatable({}, { __index = function(_, k) return k end }), db = {},
  Client = {}, Compat = { PlayerName = function() return "Ana" end },
  Colors = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1 } end }),
  PaperInk = function() return { r = 1, g = 1, b = 1 } end, PaperShade = function() return { r = 1, g = 1, b = 1 } end,
  CompanionImport = { GuildBlock = function() return BLOCK end },
  UI = { IsFeatureAllowed = function() return ALLOWED end, GetFeature = function(_, id) return id end },
}
function GuildOS:IsOfficer() return OFFICER end
dofile(ADDON .. "/Modules/RecruitNudge.lua")
dofile(ADDON .. "/UI/Agora.lua")
local N, A = GuildOS.RecruitNudge, GuildOS.UI.Agora

local LINE = "Not on the guildos.me recruiting list"
local function line()
  for _, item in ipairs(A:NeedsMe()) do if item.text == LINE then return item end end
end

check(not N:Due(NOW) and not line(), "no block from the site: nothing is said")
BLOCK = { fmt = "GOSGILD1" }
check(not N:Due(NOW) and not line(), "a block that says nothing of it (an older site, a guild recruiting): nothing")

BLOCK = { recruitNudge = { key = "us:normal:Ashen Vow" } }
check(N:Due(NOW), "the site says the guild is off the list")
local item = line()
check(item and item.id == "recruitment" and item.sub == "recruiting" and not item.urgent, "For you has the line, and it opens the Recruiting sheet")
check(item.count == nil and select(1, A:OfficerCounts()) == 0, "and it is on no red count")
check(N:Url() == "https://guildos.me/guild/us%3Anormal%3AAshen%20Vow/recruiting?from=addon&utm_source=addon", "the address of the short screen, the key encoded")

-- People wait on a bank request; Home keeps only the first lines, so the reminder is the last one.
GuildOS.GuildBank = { OpenRequestCount = function() return 2 end }
local all = A:NeedsMe()
check(#all == 2 and all[1].id == "bank" and all[2].text == LINE, "with a bank request open, the reminder comes after it")
GuildOS.GuildBank = nil

OFFICER = false
check(not N:Due(NOW) and not line(), "a member never sees it")
OFFICER = true
ALLOWED = false
check(not line(), "nor an officer whose Recruitment room is off")
ALLOWED = true

N:Hide(NOW)
check(not N:Due(NOW) and not line(), "Not now puts it away")
NOW = NOW + 14 * DAY - 1
check(not N:Due(NOW), "for 14 days")
NOW = NOW + 1
check(N:Due(NOW) and line(), "and then it is back")

BLOCK = { recruitNudge = { key = "us:Ashen Vow" }, recruitAd = { n = "Ashen Vow" } }
check(not N:Due(NOW), "beside the guild's own ad, the ad wins")
for _, bad in ipairs({ "a|cffff0000b", "a\nb", "", ("x"):rep(97), 7 }) do
  BLOCK = { recruitNudge = { key = bad } }
  check(not N:Due(NOW) and N:Url() == nil, "a key the game would not show is not one: " .. tostring(bad):sub(1, 12))
end
BLOCK = { recruitNudge = "yes" }
check(not N:Due(NOW), "and a field of another shape is nothing")

print(("recruit-nudge: %d checks passed"):format(checks))
