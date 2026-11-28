-- Which ranks count as raiders (Modules/RaiderRoster.lua, UI/RaiderPanel.lua; Discord, thanks Yazrakh): the
-- Raiders tab listed everybody at the level cap, social ranks included. An officer turns ranks off; a rank not
-- turned off counts (a new rank too); a member cannot change it; the panel reads the pool through InPool.
--
--   luajit -e 'ADDON="."' tools/raider-ranks.lua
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

local RANKS = { "Guild Master", "Officer", "Raider", "Social", "Alt" }
function GuildControlGetNumRanks() return #RANKS end
function GuildControlGetRankName(i) return RANKS[i] end
LibStub = function() return { Serialize = function() return "" end, Deserialize = function() return false end } end
local officer = true
local refreshed = 0
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), Client = { maxLevel = 60 }, db = {},
  IsOfficer = function() return officer end, SafeCall = function(_, fn, ...) return fn(...) end }
dofile(ADDON .. "/Modules/RaiderRoster.lua")
local RR = GuildOS.RaiderRoster
RR.uiRefresh = function() refreshed = refreshed + 1 end

check(RR:RankFilterText() == "Ranks: all", "every rank counts at first")
check(RR:InPool(60, "Social") and RR:InPool(60, "Raider") and not RR:InPool(59, "Raider"), "by the level cap alone, as before")
check(RR:SetRankCounts("Social", false) and refreshed == 1, "an officer turns Social off; the tab refreshes")
check(not RR:InPool(60, "Social") and RR:InPool(60, "Raider") and GuildOS.db.raiderRanksOff.Social == true,
  "a Social at the cap is no longer a raider")
RR:SetRankCounts("Alt", false)
check(RR:RankFilterText() == "Ranks: 3 of 5", "the button says how many ranks count: " .. RR:RankFilterText())
local ranks = RR:Ranks()
check(#ranks == 5 and ranks[1].name == "Guild Master" and ranks[1].on and not ranks[4].on and not ranks[5].on,
  "the menu lists the ranks in order, ticked or not")
RANKS[6] = "Trial"
check(RR:InPool(60, "Trial"), "a rank added since counts until it is turned off")
RANKS[6] = nil
check(RR:SetRankCounts("Social", true) and RR:InPool(60, "Social") and GuildOS.db.raiderRanksOff.Social == nil,
  "turned back on")
officer = false
check(not RR:SetRankCounts("Raider", false) and RR:InPool(60, "Raider"), "a member cannot change it")
check(RR:InPool(60, nil) and RR:InPool(60, ""), "a line with no rank name yet is not dropped")

local panel = io.open(ADDON .. "/UI/RaiderPanel.lua"):read("*a")
check(panel:find("RR():InPool(level, rankName)", 1, true) and not panel:find(">= GuildOS.Client.maxLevel then", 1, true),
  "the Raiders tab gathers its pool through the filter")
check(panel:find("RR():SetRankCounts(rn, not RR():RankCounts(rn))", 1, true) and panel:find("isOfficer and true or false", 1, true),
  "the menu toggles a rank, and only officers see its button")

-- "20 · 0 of 20" on a second core: the count is the titulars only; a Discord core's guests and the reserves are
-- said beside it in the cores list and the core's header, so a core of guests does not read as empty.
local cores = io.open(ADDON .. "/UI/CorePanel.lua"):read("*a")
local _, uses = cores:gsub("guestsAndBench%(CM, ", "")
check(cores:find('L["%d guests"]', 1, true) and uses == 3, "the cores list and the header say the guests and reserves")

io.write(string.format("raider-ranks: %d checks passed\n", checks))
