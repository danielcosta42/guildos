-- The Raiders tab's level range and role groups (issue #684, Discord max_morgan and ley.zer): raid leads see the members
-- close to the cap (55-60), grouped by role with a count each, a member who plays two roles under both. Run against the
-- real Modules/RaiderRoster.lua; the panel's wiring read from UI/RaiderPanel.lua.
--
--   luajit -e 'ADDON="."' tools/raider-groups.lua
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

LibStub = function() return { Serialize = function() return "" end, Deserialize = function() return false end } end
local refreshed = 0
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), Client = { maxLevel = 60 },
  db = { settings = {} }, IsOfficer = function() return false end, SafeCall = function(_, fn, ...) return fn(...) end }
function GuildOS:GetSetting(k) return self.db.settings[k] end
function GuildOS:SetSetting(k, v) self.db.settings[k] = v end
dofile(ADDON .. "/Modules/RaiderRoster.lua")
local RR = GuildOS.RaiderRoster
RR.uiRefresh = function() refreshed = refreshed + 1 end

-- ── The level range ─────────────────────────────────────────────────────
check(RR:Span() == 0 and RR:MinLevel() == 60, "the cap only, as before")
check(RR:InPool(60, "Raider") and not RR:InPool(59, "Raider"), "59 is out at first")
check(RR:SetSpan(5) and refreshed == 1 and GuildOS.db.settings.raiderSpan == 5, "the last 5 levels: the tab refreshes")
check(RR:InPool(55, "Raider") and not RR:InPool(54, "Raider"), "55 to 60 are in")
check(not RR:SetSpan(7) and RR:Span() == 5, "only the offered spans")
GuildOS.db.settings.raiderSpan = "junk"
check(RR:Span() == 0, "a value out of shape reads as the cap only")
check(RR.SpanText(60, 0) == "60" and RR.SpanText(60, 5) == "55-60" and RR.SpanText(3, 10) == "1-3", "the button's text")
GuildOS.db.raiderRanksOff = { Social = true }
RR:SetSpan(10)
check(not RR:InPool(58, "Social"), "the ranks filter still applies inside the range")

-- ── The groups ─────────────────────────────────────────────────────────
check(RR:GroupByRole(), "grouped by role by default")
RR:SetGroupByRole(false)
check(not RR:GroupByRole() and GuildOS.db.settings.raiderGroup == false, "turned off, kept")
RR:SetGroupByRole(true)
local roles = {
  Ana = { TANK = true }, Bo = { HEALER = true, DPS = true }, Cy = { DPS = true }, Di = {},
}
local list = { { name = "Ana" }, { name = "Bo" }, { name = "Cy" }, { name = "Di" } }
local out = RR.Grouped(list, function(m) return roles[m.name] end)
local seq = {}
for _, e in ipairs(out) do seq[#seq + 1] = e.role and (e.role .. ":" .. e.count) or e.name end
local got = table.concat(seq, " ")
check(got == "TANK:1 Ana HEALER:1 Bo DPS:2 Bo Cy NONE:1 Di", "tanks, healers, DPS, then no role; dual role under both: " .. got)
out = RR.Grouped({ { name = "Cy" } }, function(m) return roles[m.name] end)
seq = {}
for _, e in ipairs(out) do seq[#seq + 1] = e.role and (e.role .. ":" .. e.count) or e.name end
check(table.concat(seq, " ") == "TANK:0 HEALER:0 DPS:1 Cy", "an empty role keeps its title at 0, no-role only when someone has none")
check(#RR.Grouped({}, function() return {} end) == 3, "an empty pool: the three titles")

-- ── The panel ──────────────────────────────────────────────────────────
local panel = io.open(ADDON .. "/UI/RaiderPanel.lua"):read("*a")
check(panel:find("RR().Grouped(list,", 1, true) and panel:find("RR():SetGroupByRole(not RR():GroupByRole())", 1, true),
  "the panel lays the pool out by role, with a button to turn it off")
check(panel:find("RR():SetSpan(sp)", 1, true) and panel:find('L["Level: %s"]', 1, true), "and a menu of level ranges")
check(panel:find("if not counted[m.key] then", 1, true), "the tiles count a member once, even under two roles")
check(panel:find("m.level < cap", 1, true), "a member under the cap shows their level")

print("raider-groups: " .. checks .. " checks passed")
