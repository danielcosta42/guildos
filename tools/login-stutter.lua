-- No stutter from an officer's login in a big guild on WoW: Forever (2.9.5, #481), run against the whole addon
-- under tools/alloc-budget.lua's stubbed client (a guild of 232, 48 online, the player an officer).
--
-- An officer back after a week reported a freeze about 45 s after login and a stutter whenever someone logged in.
-- Two things did it, both in one frame:
--   * the member history's roster diff (MemberHistory:Scan, at login + 45 s): some 700 lines for a guild of 232 (notes,
--     officer notes, ranks), each one a Roster Log insert that read the whole log and, for each rank change, an
--     envelope of its own to the officers: about 240 ms and 240 envelopes;
--   * the officers' backfill in the answer to a sync request (RosterLog:Backfill, with the history's and the
--     departures'): 50 or so envelopes serialized and compressed at once, about 25 ms.
-- Now the diff goes SLICE changes a frame and its records HIST_BATCH to an envelope, and the backfills go out paced,
-- one envelope every SyncService.PACE seconds. This holds, with the collector stopped so a frame is the work alone:
--   * no frame of the diff of every member's note, officer note and rank over SCAN_FRAME_MS, and the records reach
--     the officers in at most MAX_HIST_ENVELOPES envelopes, every one of them;
--   * a batch envelope and the single record of every version both apply on the receiving officer's client, and an
--     envelope carries at most HIST_BATCH_MAX records in;
--   * no frame of the backfill over BACKFILL_FRAME_MS, and it sends the same envelopes as before, a few a second.
-- The margins are wide: the stub runs about 4 ms for the diff's worst frame and under 1 ms for the backfill's.
--
--   luajit -e 'ADDON="."' tools/login-stutter.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local SCAN_FRAME_MS = 15
local BACKFILL_FRAME_MS = 6
local MAX_HIST_ENVELOPES = 25

ALLOC_GUILD_N, ALLOC_ONLINE = 232, 48
function ALLOC_HARNESS(H)
  local check = H.check
  local MH, RL, SS = GuildOS.MemberHistory, GuildOS.RosterLog, GuildOS.SyncService
  local db = GuildOS.db
  check(GuildOS:IsOfficer(), "the player is an officer")
  check(type(db.memberHistoryBase) == "table" and next(db.memberHistoryBase.m), "the login's settled diff took the roster")

  -- The log at both its caps, as a guild's after months.
  local ev = db.rosterLog.events
  local real, loc = 0, 0
  for _, e in ipairs(ev) do if e.loc then loc = loc + 1 else real = real + 1 end end
  for i = real + 1, RL.CAP do
    ev[#ev + 1] = { action = "join", target = "Old" .. i, timestamp = GetServerTime() - 86400 - i, id = "old" .. i }
  end
  for i = loc + 1, RL.LOCAL_CAP do
    ev[#ev + 1] = { action = "level", target = "Old" .. i, detail = "1 > 2", timestamp = GetServerTime() - 86400 - i,
      id = "lold" .. i, loc = true }
  end

  -- ── A diff with no frame to carry it on, a stuck one, a look asked for during one (review of 2.9.5) ──
  local st0 = GuildOS.State.memberHistory
  local function notes(tag) for i = 2, #ROSTER_ROWS do ROSTER_ROWS[i].note = ROSTER_ROWS[i].note .. tag end end
  local rawCounted, rawCreate = rawget(GuildOS, "CountedCreateFrame"), CreateFrame
  local function noFrames() error("no frames left") end
  if rawCounted then GuildOS.CountedCreateFrame = noFrames end
  CreateFrame = noFrames
  notes(" (pre)")
  GuildOS.State.coalesce.at.memberHistory = nil
  MH:Scan()
  GuildOS.CountedCreateFrame, CreateFrame = rawCounted, rawCreate
  check(not st0.scanning, "no frame could be made: the diff finished at once, later looks are not stuck")
  check(ev[#ev].action == "note" and ev[#ev].detail and ev[#ev].detail:find("(pre)", 1, true), "and its lines are in the log")
  notes(" (pre2)")
  GuildOS.State.coalesce.at.memberHistory = nil
  MH:Scan()
  check(st0.scanning ~= nil, "a long diff goes on over the next frames")
  local schedules = 0
  local rawSchedule = MH.Schedule
  MH.Schedule = function(...) schedules = schedules + 1; return rawSchedule(...) end
  MH:Scan()
  check(st0.rescan and st0.scanning ~= nil, "a look asked for meanwhile waits for it")
  st0.scanning.at = GetTime() - MH.SLICE_STALE - 1   -- its frame stopped running
  MH:Scan()
  MH.Schedule = rawSchedule
  check(not st0.scanning, "a diff stuck for SLICE_STALE seconds is finished by the next look")
  check(schedules == 1 and not st0.rescan, "and the look asked for meanwhile runs once after it: " .. schedules)
  for _ = 1, 60 * 70 do H.stepFrame() end   -- that look, and the paced sends, done

  -- What changed while the officer was away: every member's note, officer note and rank.
  local ranks = 0
  for i = 2, #ROSTER_ROWS do
    local r = ROSTER_ROWS[i]
    r.note = r.note .. " (away)"
    r.onote = r.onote .. " (seen)"
    r.rankIndex = (r.rankIndex % 7) + 1
    r.rank = "Rank" .. r.rankIndex
    ranks = ranks + 1
  end

  -- Every envelope the officers get.
  local sent = {}
  local rawPublish = SS.Publish
  SS.Publish = function(self, dom, act, data, opts)
    sent[#sent + 1] = { dom = dom, act = act, data = data }
    return rawPublish(self, dom, act, data, opts)
  end
  local function count(dom, act)
    local n, recs = 0, 0
    for _, m in ipairs(sent) do
      if m.dom == dom and m.act == act then
        n = n + 1
        recs = recs + ((type(m.data) == "table" and type(m.data.rs) == "table") and #m.data.rs or 1)
      end
    end
    return n, recs
  end

  -- ── The diff ──
  local st = GuildOS.State.memberHistory
  GuildOS.State.coalesce.at.memberHistory = nil
  local function settle(limit)
    local worst, frames = 0, 0
    repeat
      local t = os.clock()
      H.stepFrame()
      local ms = (os.clock() - t) * 1000
      if ms > worst then worst = ms end
      frames = frames + 1
    until (not st.scanning and (not SS.PacedPending or SS:PacedPending() == 0)) or frames >= limit
    return worst, frames
  end
  collectgarbage("collect"); collectgarbage("stop")
  local logBefore = #ev
  local lines = 0
  local rawDiff = MH.Diff
  MH.Diff = function(...) local c, sh = rawDiff(...); lines = c and #c or 0; return c, sh end
  local ranked = 0
  local rawRank = MH.ApplyRank
  MH.ApplyRank = function(...) local r = rawRank(...); if r then ranked = ranked + 1 end; return r end
  local t0 = os.clock()
  MH:Scan()
  local first = (os.clock() - t0) * 1000
  local worst, frames = settle(60 * 120)
  collectgarbage("restart")
  MH.ApplyRank, MH.Diff = rawRank, rawDiff
  check(lines > 600, "a diff of every member: " .. lines .. " lines")
  check(not st.scanning, "the diff is over")
  local envs, recs = count("audit", "hist")
  print(string.format("login-stutter: the diff of %d lines: first frame %.1f ms, worst of %d frames after %.1f ms; %d records in %d envelopes",
    lines, first, frames, worst, recs, envs))
  check(first < SCAN_FRAME_MS, string.format("the diff's first frame %.1f ms is under %d ms", first, SCAN_FRAME_MS))
  check(worst < SCAN_FRAME_MS, string.format("and no frame after it over %d ms (%.1f)", SCAN_FRAME_MS, worst))
  -- Every rank change the history took is a record to the officers.
  check(ranked > ranks / 2, "the diff saw the rank changes: " .. ranked)
  check(recs == ranked, "every rank change reaches the officers: " .. recs .. " of " .. ranked)
  check(envs <= MAX_HIST_ENVELOPES, "in at most " .. MAX_HIST_ENVELOPES .. " envelopes: " .. envs)
  check(logBefore == #ev, "the log stays at its caps: " .. #ev)
  local notes = 0
  for _, e in ipairs(ev) do if e.loc and e.action == "onote" and e.detail and e.detail:find("(seen)", 1, true) then notes = notes + 1 end end
  check(notes > 0 and ev[#ev].loc and (ev[#ev].timestamp or 0) >= GetServerTime() - 60, "and its newest lines are the diff's")

  -- ── The receiving officer: a batch, and the single record of every version ──
  local batches = {}
  for _, m in ipairs(sent) do if m.dom == "audit" and m.act == "hist" then batches[#batches + 1] = m.data end end
  local keepH, keepSeen = db.memberHistory, st.seen
  db.memberHistory, st.seen = {}, {}
  for _, data in ipairs(batches) do MH:OnSync(data) end
  local got = 0
  for _, r in pairs(db.memberHistory) do if type(r.ranks) == "table" and #r.ranks > 0 then got = got + 1 end end
  check(got == ranked, "the batches apply on another officer's client: " .. got .. " of " .. ranked)
  db.memberHistory, st.seen = {}, {}
  MH:OnSync({ r = { k = "Single-Forever", a = "r", t = GetServerTime() - 60, e = true, f = "Rank3", to = "Rank2" } })
  check(db.memberHistory["Single-Forever"] and #db.memberHistory["Single-Forever"].ranks == 1, "the single record of a client before 2.9.5 applies")
  local many = {}
  for i = 1, 100 do many[i] = { k = "Many" .. i, a = "j", t = GetServerTime() - 60, e = true } end
  MH:OnSync({ rs = many })
  local taken = 0
  for k in pairs(db.memberHistory) do if k:find("^Many") then taken = taken + 1 end end
  check(taken == MH.HIST_BATCH_MAX, "an envelope carries at most HIST_BATCH_MAX records in: " .. taken)
  MH:OnSync({ rs = { { k = "Bad", a = "x", t = 1 }, "nope", { k = "Good", a = "j", t = GetServerTime() - 60 } } })
  check(db.memberHistory.Good and not db.memberHistory.Bad, "a bad record in a batch is skipped, the rest taken")
  db.memberHistory, st.seen = keepH, keepSeen

  -- ── The backfill of an answer to a sync request ──
  sent = {}
  for _ = 1, 60 do H.stepFrame() end
  collectgarbage("collect"); collectgarbage("stop")
  t0 = os.clock()
  RL:Backfill()
  local bfFirst = (os.clock() - t0) * 1000
  local bfWorst, bfFrames = settle(60 * 60)
  collectgarbage("restart")
  local adds = count("audit", "add")
  local hists = count("audit", "hist")
  print(string.format("login-stutter: the backfill: first frame %.1f ms, worst of %d frames after %.1f ms; %d log lines, %d history records",
    bfFirst, bfFrames, bfWorst, adds, hists))
  check(bfFirst < BACKFILL_FRAME_MS, string.format("the backfill's own frame %.1f ms is under %d ms", bfFirst, BACKFILL_FRAME_MS))
  check(bfWorst < BACKFILL_FRAME_MS, string.format("and no frame while it goes out over %d ms (%.1f)", BACKFILL_FRAME_MS, bfWorst))
  check(adds == RL.BACKFILL_N and hists == #db.memberHistoryOut, "the same envelopes as before: " .. adds .. " lines, " .. hists .. " records")
  check(bfFrames >= (adds + hists - 1) * SS.PACE * 60 * 0.9, "a few a second: over " .. bfFrames .. " frames")
  check(#H.errors() == 0, "no handler raised: " .. tostring(H.errors()[1]))
  print(string.format("login-stutter: %d checks passed", H.checks()))
  os.exit(0)
end
dofile(ADDON .. "/tools/alloc-budget.lua")
