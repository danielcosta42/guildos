-- The GuildOS Score on a player's tooltip (issue #756, specs/gear-score): the real Core/Compat.lua, Core/Data.lua,
-- Core/Utils.lua, Data/GearScoreForever.lua, Modules/GearScore.lua, Modules/SpecChecker.lua,
-- Modules/DataCollector.lua and UI/ScoreTip.lua under a stubbed WoW: Forever client.
--
-- A guildmate's comes from their own data and never asks the server; anybody else's from an inspect, asked only while
-- the mouse stays, out of combat, not while another inspect runs; a secret unit, a mob, somebody levelling: nothing.
--
--   luajit -e 'ADDON="."' tools/score-tip.lua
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
local now, timers, inspected, combat, scripts = 100, {}, {}, false, {}
local SECRET = {}
function issecretvalue(v) return v == SECRET end
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function hooksecurefunc() end
WOW_PROJECT_MAINLINE, WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 1, 5, 99
function GetBuildInfo() return "1.60.1", "71037", "", 16001 end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function GetServerTime() return 1791000000 end
time = GetServerTime
function GetTime() return now end
function GetRealmName() return "Forever" end
function InCombatLockdown() return combat end
tinsert, strlower = table.insert, string.lower
strsplit = function(sep, s)
  local out = {}
  for piece in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
  return unpack(out)
end
C_Timer = { After = function(s, fn) timers[#timers + 1] = { at = now + s, fn = fn } end }
local function pass(seconds)
  now = now + seconds
  local due = timers
  timers = {}
  for _, t in ipairs(due) do if t.at <= now then t.fn() else timers[#timers + 1] = t end end
end
function CreateFrame()
  local f = {}
  function f:SetScript(name, fn) scripts[name] = scripts[name] or {}; table.insert(scripts[name], fn) end
  return setmetatable(f, { __index = function() return function() end end })
end
Enum = { SendAddonMessageResult = {}, TooltipDataType = { Item = 0, Unit = 2 } }
local post
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) if kind == Enum.TooltipDataType.Item then postItem = fn else post = fn end end }
ItemRefTooltip = {}

-- Who is under the mouse: { guid, name, surname, class, level, player, links, points, role, can }.
local mouse
local group = {}   -- [unit] = the same, for who is in the raid
local function who(unit) return unit == "mouseover" and mouse or group[unit] end
function UnitExists(u) return who(u) ~= nil end
function UnitGUID(u) return who(u) and who(u).guid end
function UnitIsPlayer(u) return who(u) and who(u).player ~= false end
function UnitLevel(u) if u == "player" then return 60 end return who(u) and who(u).level or 60 end
function UnitName(u) if u == "player" then return "Chehul", "Costa" end return who(u) and who(u).name, who(u) and who(u).surname end
UnitFullName = UnitName
function UnitClass(u) if u == "player" then return "Warrior", "WARRIOR" end return who(u) and who(u).class, who(u) and who(u).class end
function UnitGroupRolesAssigned(u) return who(u) and who(u).role or "NONE" end
function CanInspect(u) return who(u) and who(u).can ~= false end
function NotifyInspect(u) inspected[#inspected + 1] = who(u).guid end
function GetInventoryItemLink(u, slot) return who(u) and who(u).links and who(u).links[slot] end

-- The trait tree of whoever was inspected: three trees side by side.
Constants = { TraitConsts = { INSPECT_TRAIT_CONFIG_ID = -1 } }
C_ClassTalents = { GetActiveConfigID = function() return 7 end }
C_Traits = {
  GetConfigInfo = function(id) return (id == -1 or id == 7) and { treeIDs = { 1 } } or nil end,
  GetTreeNodes = function() return { 1, 2, 3, 4, 5, 6 } end,
  GetNodeInfo = function(config, node)
    local tree = math.ceil(node / 2)
    local pts = config == -1 and mouse and mouse.points and mouse.points[tree] or 0
    return { posX = tree * 3000 + node, currentRank = node % 2 == 1 and pts or 0 }
  end,
}

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test",
            SelfTest = { Register = function() end } }
for _, f in ipairs({ "Core/Compat.lua", "Core/Data.lua", "Core/Utils.lua", "Data/GearScoreForever.lua", "Modules/GearScore.lua",
                     "Modules/SpecChecker.lua", "Modules/DataCollector.lua", "UI/ScoreTip.lua" }) do dofile(ADDON .. "/" .. f) end
local settings, guild = {}, {}
GuildOS.db = { members = {} }
function GuildOS:GetSetting(k) return settings[k] end
function GuildOS:IsGuildmate(key) return guild[key] == true end

GameTooltip = { lines = {}, IsShown = function() return true end, Show = function() end }
function GameTooltip:AddLine(t) self.lines[#self.lines + 1] = t end
function GameTooltip:AddDoubleLine(a, b) self.lines[#self.lines + 1] = a .. "=" .. b end
TooltipUtil = { GetDisplayedUnit = function() if mouse then return mouse.name, mouse.token or "mouseover" end end }

local Tip = GuildOS.ScoreTip
Tip:Initialize()
check(type(post) == "function", "the unit tooltip is hooked through the client's processor")
local function hover(m)
  mouse = m
  GameTooltip.lines = {}
  post(GameTooltip, {})
  return table.concat(GameTooltip.lines, "|")
end
local function ready(guid) for _, fn in ipairs(scripts.OnEvent) do fn(nil, "INSPECT_READY", guid) end end

-- ── A fury warrior from the site's own fixture ──────────────────────────
local links, gear, score, fit
for line in io.lines(ADDON .. "/tools/gear-score-fixture.txt") do
  local cls, points, role, worn, s, ft = line:match("^(%u+);([^;]*);([^;]*);([^;]*);([^;]*);([^;]*)")
  local a, b = points:match("^(%d+)/(%d+)")
  if cls == "WARRIOR" and tonumber(b) > tonumber(a) and role ~= "TANK" and not worn:find(":0,") and not worn:find(":0$") and not worn:find(":90%d%d%d%d:") then
    links, gear, score, fit = {}, {}, s, ft
    for slot, id, ench, ilvl in worn:gmatch("(%d+):(%d+):(%d+):(%d+)") do
      links[tonumber(slot)] = ("|cffa335ee|Hitem:%s:%s:0:0:0:0:0:0:0:60|h[x]|h|r"):format(id, ench)
      gear[tonumber(slot)] = { id = tonumber(id), enchantId = tonumber(ench) > 0 and tonumber(ench) or nil, ilvl = tonumber(ilvl), name = "x", gems = {} }
    end
    break
  end
end
check(links ~= nil, "the fixture has a fury warrior whose every item has a level")
local LINES = "GuildOS Score=" .. score .. "|" .. fit .. "% of the right stats for Fury"

-- ── A guildmate: their own data, no inspect ─────────────────────────────
local key = GuildOS:GetPlayerKey("Fulano Silva", nil)
GuildOS.db.members[key] = { class = "WARRIOR", level = 60, spec = { points = { 20, 31, 0 } }, gc = GuildOS.Gear.PackSet(gear) }
guild[key] = true
local mate = { guid = "P-1", name = "Fulano", surname = "Silva", class = "WARRIOR" }
check(hover(mate) == LINES, "a guildmate's score is their row's: " .. table.concat(GameTooltip.lines, "|"))
pass(1)
check(#inspected == 0, "and nobody was inspected")
settings.scoreTooltip = false
check(hover(mate) == "", "the setting turns it off")
settings.scoreTooltip = nil

-- ── Somebody else: an inspect, once the mouse stays ─────────────────────
local other = { guid = "P-2", name = "Beltrano", surname = "Souza", class = "WARRIOR", links = links, points = { 20, 31, 0 } }
check(hover(other) == "", "nothing is known yet")
hover(mate)
pass(1)
check(#inspected == 0, "the mouse left before the wait: nobody is inspected")
hover(other)
pass(0.4)
check(#inspected == 1 and inspected[1] == "P-2", "the mouse stayed: they are inspected")
ready("P-9")
check(#GameTooltip.lines == 0, "somebody else's inspect says nothing")
ready("P-2")
check(table.concat(GameTooltip.lines, "|") == LINES, "the tooltip that is up gets the lines: " .. table.concat(GameTooltip.lines, "|"))
check(hover(other) == LINES, "and the next one has them at once")
pass(5)
check(#inspected == 1, "without asking again")
check(next(GuildOS.db.members) == key and next(GuildOS.db.members, key) == nil, "an inspected player is never saved")
now = now + Tip.KEEP
check(hover(other) == "", "after a while the answer is old")
pass(0.4)
check(#inspected == 2, "and is asked again")

-- ── When nobody is asked ────────────────────────────────────────────────
local n = #inspected
local function quiet(m, what)
  now = now + 10
  check(hover(m) == "", what .. ": no lines")
  pass(0.4)
  check(#inspected == n, what .. ": no inspect")
end
combat = true
quiet({ guid = "P-3", name = "A", class = "MAGE" }, "in combat")
combat = false
InspectFrame = { IsShown = function() return true end }
quiet({ guid = "P-3", name = "A", class = "MAGE" }, "with the inspect window open")
InspectFrame = nil
quiet({ guid = "P-4", name = "A", class = "MAGE", can = false }, "too far away")
quiet({ guid = "P-5", name = "A", class = "MAGE", level = 42 }, "somebody levelling")
quiet({ guid = "C-6", name = "Wolf", class = "WARRIOR", player = false }, "a mob")
quiet({ guid = "P-7", name = "A", class = "MAGE", token = SECRET }, "a secret unit")
quiet({ guid = SECRET, name = "A", class = "MAGE" }, "a secret guid")
quiet({ guid = "P-8", name = SECRET, class = SECRET }, "a secret name")

-- ── An inspect that does not say enough ─────────────────────────────────
now = now + 10
hover({ guid = "P-10", name = "B", class = "WARRIOR", links = links })
pass(0.4)
check(#inspected == n + 1, "asked")
ready("P-10")
check(#GameTooltip.lines == 0, "no talents came: no score, never a guess")
now = now + 10
hover({ guid = "P-11", name = "B", class = "WARRIOR", links = links, points = { 20, 31, 0 }, role = "TANK" })
pass(0.4)
ready("P-11")
check((GameTooltip.lines[2] or ""):find("Protection", 1, true), "the group's tank is weighed as a tank")

-- ── An item's tooltip: what it would do to my score (part 2) ────────────
do
  local me = GuildOS.GearScore:MyKey()
  GuildOS.db.members[me] = { class = "WARRIOR", level = 60, spec = { points = { 20, 31, 0 } }, gc = GuildOS.Gear.PackSet(gear) }
  function UnitClass() return "Warrior", "WARRIOR" end
  function UnitLevel() return 60 end
  local link
  GuildOS.Compat.TooltipItem = function() return "x", link end
  local function item(id)
    link = "|cffa335ee|Hitem:" .. id .. "::::|h[x]|h|r"
    GameTooltip.lines = {}
    GuildOS.ScoreTip:OnItem(GameTooltip)
    return table.concat(GameTooltip.lines, "|")
  end
  check(postItem ~= nil, "the item tooltip is hooked too")
  local up, down, note = 0, 0, 0
  for _, text in ipairs(GuildOS.GearScoreData.items) do
    local id = tonumber(text:match(";(%d+),"))
    local g = GuildOS.GearScore:MyGain(id)
    local said = item(id)
    if g.gain and g.gain ~= 0 then
      check(said:find("GuildOS Score=" .. (g.gain > 0 and "+" or "") .. g.gain .. " (" .. score .. " to " .. g.to .. ")", 1, true) == 1, "item " .. id .. ": " .. said)
      check((#GameTooltip.lines == 2) == (g.effect == true), "an effect is said")
      if g.gain > 0 then up = up + 1 else down = down + 1 end
      if g.effect then note = note + 1 end
    elseif g.why == "class" or g.why == "worn" or g.why == "unknown" then
      check(said == "", "nothing to say of " .. id .. ": " .. said)
      check(GuildOS.ScoreTip.GainLine(g, true) == ({ class = "not for your class", worn = "you already wear it", unknown = "this item is not measured yet" })[g.why],
        "but the roll window says why: " .. id)
    end
  end
  check(up > 0 and down > 0 and note > 0, "items that help, that do not, and one with an effect")
  check(item(900001) == "", "an item nobody knows")
  settings.scoreItemTooltip = false
  check(item(17182) == "", "the setting turns it off")
end

-- ── The group, one at a time, while the window is open (part 3) ─────────
do
  function UnitLevel(u) if u == "player" then return 60 end return who(u) and who(u).level or 60 end
  local said, known = Tip:OfUnit("raid1")
  check(said == nil and not known, "nobody there: not known")
  now, timers = now + 5000, {}
  mouse = nil
  local function member(guid, more)
    local m = { guid = guid, name = "N" .. guid, class = "WARRIOR", links = links }
    for k, v in pairs(more or {}) do m[k] = v end
    return m
  end
  group = { raid1 = mate, raid2 = member("R-2"), raid3 = member("R-3", { level = 30 }), raid4 = member("R-4"), raid5 = member("R-5", { can = false }) }
  local open, changed, from = true, 0, #inspected
  Tip:Survey(function() return { "raid1", "raid2", "raid3", "raid4", "raid5" } end, function() return open end, function() changed = changed + 1 end)
  check(#inspected == from + 1 and inspected[from + 1] == "R-2", "a guildmate is known by their row: the first one asked is the next")
  check(Tip:Waiting("raid2") and Tip:Waiting("raid4") and not Tip:Waiting("raid1") and not Tip:Waiting("raid3"),
    "who is still to be asked, and who is not")
  mouse = { points = { 20, 31, 0 } }   -- whose tree the inspect gives
  ready("R-2")
  check(changed == 1 and tostring((Tip:OfUnit("raid2") or {}).score) == score, "their answer is shown")
  pass(1)
  check(#inspected == from + 1, "nobody else before the server allows it")
  pass(1)
  check(#inspected == from + 2 and inspected[from + 2] == "R-4", "then the one after, skipping who is levelling")
  ready("R-4")
  for _ = 1, 60 do pass(2) end
  check(#inspected == from + 2 and #timers == 0, "who stays out of range is given up on, and nothing keeps running")
  check(not Tip:Waiting("raid5") and changed == 3, "and the window is told that nobody else will answer")
  now = now + 5000
  Tip:Survey(function() return { "raid2" } end, function() return open end, function() end)
  open = false
  for _ = 1, 5 do pass(2) end
  check(#timers == 0 and #inspected == from + 3, "the window closed: nobody else is asked")
  combat, open = true, true
  now = now + 5000
  Tip:Survey(function() return { "raid4" } end, function() return open end, function() end)
  for _ = 1, 5 do pass(2) end
  check(#inspected == from + 3, "nobody in combat")
  combat = false
  pass(2)
  check(#inspected == from + 4, "and the round goes on after it")
  open = false
  pass(2)
end

-- ── /gos score ──────────────────────────────────────────────────────────
do
  local out = {}
  GuildOS.Print = function(_, t) out[#out + 1] = t end
  Tip:Tell(nil)
  check(out[1] == "Chehul Costa: GuildOS Score " .. score .. ". " .. fit .. "% of the right stats for Fury", "mine: " .. tostring(out[1]))
  local n = select(2, (out[2] or ""):gsub("%d+/%d+", ""))
  check((out[2] or ""):find("^What would add the most: ") and n >= 1 and n <= 3, "and what would raise it: " .. tostring(out[2]))
  out = {}
  Tip:Tell("fulano silva")
  check((out[1] or ""):find("^Fulano Silva: GuildOS Score " .. score), "a guildmate, in any case: " .. tostring(out[1]))
  out = {}
  Tip:Tell("nobody")
  check(out[1] == "Nobody called nobody has sent their gear." and #out == 1, "a name nobody has")
  GuildOS.db.members[key].level = 30
  out = {}
  Tip:Tell("Fulano Silva")
  check((out[1] or ""):find("No score", 1, true) and #out == 1, "somebody with no score, and why")
end

print("ok: " .. checks .. " checks")
