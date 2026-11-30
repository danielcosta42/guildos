-- What /gos says when something goes wrong (2.9.5, #481), run against the whole addon under tools/alloc-budget.lua's
-- stubbed WoW: Forever client.
--
-- An officer typed /gos debug perf and /gos debug mem to report a stutter, and got nothing: the client's error frame
-- was off, one line of the report raised and took the others with it, and the memory report froze the game for its
-- full collection before it printed anything. This holds:
--   * a command that raises prints the error and a few lines of where it came from to the chat, and keeps it in the
--     session's errors; the slash command itself does not raise;
--   * /gos debug perf says its header first and every line it can: one that raises is skipped, not the rest;
--   * the game profiler's numbers are read and tested inside the pcall: a secret value (it raises at tonumber, as
--     the client's do) is no number, and the report goes on;
--   * /gos debug mem says it is collecting, and may stall a moment, before the collection.
--
--   luajit -e 'ADDON="."' tools/command-errors.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

ALLOC_GUILD_N, ALLOC_ONLINE = 60, 12
function ALLOC_HARNESS(H)
  local check = H.check
  local lines = {}
  DEFAULT_CHAT_FRAME.AddMessage = function(_, m) lines[#lines + 1] = tostring(m) end
  local function said(text)
    for i, l in ipairs(lines) do if l:find(text, 1, true) then return i end end
    return nil
  end
  local function slash(cmd)
    lines = {}
    local ok, err = pcall(SlashCmdList.GUILDOS, cmd)
    check(ok, "/gos " .. cmd .. " does not raise: " .. tostring(err))
    return lines
  end

  -- ── A command that raises ──
  local Perf = GuildOS.Perf
  local rawPrint = Perf.Print
  local function boom() error("the perf report blew up") end
  Perf.Print = function() boom() end
  local errorsBefore = #GuildOS.State.errors
  local handled
  local rawHandler = geterrorhandler
  geterrorhandler = function() return function(e) handled = tostring(e) end end
  slash("debug perf")
  geterrorhandler = rawHandler
  Perf.Print = rawPrint
  check(handled and handled:find("the perf report blew up", 1, true), "the client's error handler gets it too (BugSack, Swatter)")
  local at = said("[error]")
  check(at and lines[at]:find("/gos debug perf", 1, true) and lines[at]:find("the perf report blew up", 1, true),
    "the error is said in the chat, with the command: " .. tostring(lines[1]))
  check(#lines >= 2 and #lines <= 6, "with a few lines of where it came from: " .. #lines)
  check(said("command-errors.lua"), "the stack names the function that raised")
  local rec = GuildOS.State.errors[#GuildOS.State.errors]
  check(#GuildOS.State.errors == errorsBefore + 1 and rec.msg:find("the perf report blew up", 1, true),
    "and the session's errors keep it (/gos debug errors)")

  -- ── /gos debug perf: the header first, a line that raises skipped ──
  Perf:Reset()
  Perf:Count("a fine label")
  Perf:Count("another fine label")
  GuildOS.State.perf.rows["a broken label"] = { n = "not a number", ms = 0, max = 0, bytes = 0 }
  slash("debug perf")
  check(lines[1] and lines[1]:find("GuildOS performance", 1, true), "the header is said first: " .. tostring(lines[1]))
  check(said("a fine label") and said("another fine label"), "the other lines are said")
  check(not said("a broken label") and not said("[error]"), "the one that raised is skipped, no error")
  GuildOS.State.perf.rows["a broken label"] = nil

  -- ── The game profiler's secret values ──
  local SECRET = setmetatable({}, { __lt = function() error("secret compare") end, __le = function() error("secret compare") end })
  local rawTonumber = tonumber
  tonumber = function(v, ...) if v == SECRET then error("attempt to read a secret value") end return rawTonumber(v, ...) end
  C_AddOnProfiler = { GetAddOnMetric = function() return SECRET end, GetOverallMetric = function() return SECRET end }
  Enum.AddOnProfilerMetric = { RecentAverageTime = 1, SessionAverageTime = 2, PeakTime = 3 }
  local okCPU, cpu = pcall(GuildOS.Compat.AddOnCPU, "GuildOS")
  check(okCPU and cpu == nil, "a secret value is no number, and nothing raises: " .. tostring(cpu))
  slash("debug perf")
  check(lines[1] and lines[1]:find("GuildOS performance", 1, true) and said("no addon profiler"),
    "the report goes on without the profiler")
  -- A metric that answers a number is read as before.
  C_AddOnProfiler = { GetAddOnMetric = function() return 0.5 end, GetOverallMetric = function() return 1.5 end }
  cpu = GuildOS.Compat.AddOnCPU("GuildOS")
  check(cpu and cpu.recent == 0.5 and cpu.all == 1.5, "a number is read as before")
  tonumber = rawTonumber
  C_AddOnProfiler = nil

  -- ── /gos debug mem: said before the collection ──
  local rawGC = collectgarbage
  local saidAtCollect
  collectgarbage = function(opt, ...)
    if opt == "collect" and saidAtCollect == nil then saidAtCollect = #lines end
    return rawGC(opt, ...)
  end
  slash("debug mem")
  collectgarbage = rawGC
  check(saidAtCollect and saidAtCollect >= 1 and lines[1]:find("garbage collection", 1, true) and lines[1]:find("stall", 1, true),
    "the memory report says it may stall before the collection: " .. tostring(lines[1]))
  check(said("GuildOS memory:"), "and then the numbers")

  -- A command that works prints no error.
  slash("debug errors")
  check(not said("[error]"), "a command that works says no error")
  print(string.format("command-errors: %d checks passed", H.checks()))
  os.exit(0)
end
dofile(ADDON .. "/tools/alloc-budget.lua")
