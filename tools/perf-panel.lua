-- Settings › Performance (issue #753), the real UI/PerfPanel.lua on the harness of tools/settings-panel.lua:
--   * a bar a second, the slowest frame of it, a minute at most, and nothing created while it runs;
--   * the figures from the game's meter, and from the recorder on a client without one;
--   * the switch is the command's: on now and armed for the next loads, off for both;
--   * the spikes with their ms and their age, Clear the list clearing them and the bars;
--   * a page closed and opened again starts its minute over;
--   * the report holds the numbers, has no colour code, and survives a client that raises.
--
--   luajit -e 'ADDON="."' tools/perf-panel.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
local T = 0
function debugprofilestop() return T end
Enum = { AddOnProfilerMetric = { SessionAverageTime = 0, RecentAverageTime = 1, LastTime = 3, PeakTime = 4,
  CountTimeOver5Ms = 6, CountTimeOver10Ms = 7, CountTimeOver50Ms = 8, CountTimeOver100Ms = 9, CountTimeOver500Ms = 10 } }
local values = { [0] = 0.338, [1] = 0.18, [3] = 0.3, [4] = 262.6, [6] = 171, [7] = 105, [8] = 16, [9] = 5, [10] = 0 }
local METER = { GetAddOnMetric = function(_, m) return values[m] end, GetOverallMetric = function() return 2 end }
C_AddOnProfiler = METER
dofile(ADDON .. "/tools/settings-panel.lua")

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. tostring(what) .. "\n")
    os.exit(1)
  end
end
local now = 1000
function GetTime() return now end
C_AddOns = { GetAddOnMemoryUsage = function() return 43315 end }
dofile(ADDON .. "/Core/Spikes.lua")
local S, UI = GuildOS.Spikes, GuildOS.UI
local made = 0
local realCreate = CreateFrame
function CreateFrame(...) made = made + 1 return realCreate(...) end
GuildOSDB = {}
S.Watch = function() end

local function page()
  local content = realCreate("Frame", nil, UIParent)
  content:SetSize(1000, 1)
  local F = GuildOS:RefreshSettingsPanel(content, "performance")
  F:Layout(1000)
  return F, UI.PerfPanel.parts, content
end
local function second(p, ...)   -- a second of frames, each taking one of these ms
  local n = select("#", ...)
  for i = 1, n do
    values[3] = select(i, ...)
    p.clock.scripts.OnUpdate(p.clock, 1 / n + 0.0001)
  end
end
local P = UI.PerfPanel
local F, p = page()

-- The figures and the bars.
check(p.tiles[1].value.text == "0.18 ms" and p.tiles[2].value.text == "0.34 ms" and p.tiles[3].value.text == "263 ms",
  "now, average and slowest come from the game's meter")
check(p.tiles[4].value.text == "42.3 MB", "the memory in MB")
check(p.graph.title.text == "Measuring...", "before the first second it says it is measuring")
made = 0
second(p, 0.2, 7, 0.4)
second(p, 0.2, 0.3)
check(#P:Minute() == 2 and P:Minute()[1] == 7 and P:Minute()[2] == 0.3, "each second keeps its slowest frame")
check(p.graph.bars[60].shown and p.graph.bars[59].shown and not p.graph.bars[58].shown, "the newest bar is the last one")
check(p.graph.title.text == "Last minute: slowest frame 7.0 ms" and p.graph.scale.text == "10 ms", "the words and the scale say it too")
check(p.graph.bars[59].h > p.graph.bars[60].h and p.graph.bars[59].h <= 72, "a slower second is a taller bar, inside the graph")
for _ = 1, 70 do second(p, 0.1) end
second(p, 4000)
check(#P:Minute() == 60 and p.graph.bars[60].h == 72, "a minute at most, and a freeze stays inside the graph")
check(made == 0, "running creates no frame")

-- The switch, the list, Clear the list.
check(not S.active and p.spikes.empty.text == "Nothing recorded yet.", "the recorder is off until it is turned on")
S:SetOn(true)
F:Refresh()
check(S.active and GuildOSDB.__spikesArm == true, "on: now, and armed for the next loads")
check(p.spikes.empty.text == "Nothing over 1 ms yet.", "on with nothing slow says so")
S:Note("timer Modules/CompanionExport", 262.4)
now = now + 5
S:Note("Core/Core GUILD_ROSTER_UPDATE", 4.2)
now = now + 125
F:Refresh()
local r = p.spikes.rows
check(r[1].ms.text == "262 ms" and r[1].what.text == "timer Modules/CompanionExport" and r[1].ago.text == "2 min ago",
  "the slowest first, with its ms and its age")
check(r[2].shown and not r[3].shown and p.spikes.empty.text == "", "as many lines as spikes")

-- The report.
values[3] = 0.3
local rep = P:Report()
for _, want in ipairs({ "GuildOS v", "Memory: 42.3 MB", "over 50 ms: 16", "Recorder: on", "262.4  timer Modules/CompanionExport", "group of 0" }) do
  check(rep:find(want, 1, true), "the report has \"" .. want .. "\"")
end
check(not rep:find("|c", 1, true), "and no colour code")
local keep = GetNumGroupMembers
GetNumGroupMembers = function() error("refused") end
check(P:Report():find("Recorder: on", 1, true), "a client that raises on one line still gives the others")
GetNumGroupMembers = keep

p.reset.scripts.OnClick(p.reset)
check(#S:Top() == 0 and #P:Minute() == 0 and not p.reset:IsEnabled(), "Clear the list clears the spikes and the bars, then rests")
S:SetOn(false)
check(not S.active and GuildOSDB.__spikesArm == nil, "off: now and for the next loads")
second(p, 1)
p.clock.scripts.OnHide(p.clock)
check(#P:Minute() == 0, "a page closed starts its minute over")

-- A client without the meter: the recorder's own time, the outermost call only.
C_AddOnProfiler = nil
F, p = page()
second(p, 9)
check(#P:Minute() == 0 and p.tiles[1].value.text == "-", "no meter and no recorder: no bar and no invented number")
check(not p.tiles[1]:IsShown() and p.tiles[4]:IsShown(), "without the meter only the memory shows a figure")
check(p.graph.title.text == "Nothing recorded yet.", "and it does not claim to be measuring")
S:SetOn(true)
second(p, 0)
local inner = S.Timed("inner", function() T = T + 8 end)
S.Timed("outer", function() T = T + 2 inner() end)()
second(p, 0)
check(P:Minute()[#P:Minute()] == 10, "with the recorder on, what it timed, an inner call not counted twice")
pcall(S.Timed("broken", function() error("x") end))
second(p, 0)
S.Timed("after", function() T = T + 6 end)()
second(p, 0)
check(P:Minute()[#P:Minute()] == 6, "a call that raised does not stop the count")
check(P:Report():find("Recorder: on", 1, true), "and the report still goes")

print(("perf-panel: %d checks passed"):format(checks))
