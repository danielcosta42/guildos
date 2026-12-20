-- The trials' sync sends what changed, and only that (2.9.5, #481), run against the whole addon under
-- tools/alloc-budget.lua's stubbed WoW: Forever client (a guild of 232, 48 online, the player an officer; every
-- addon message this client sends comes back as the same traffic from other Guild OS users, officers among them).
--
-- An officer's /gos debug perf on Forever showed 697 "trialg" sends in 11 minutes (63 a minute, 179 KB) with nothing
-- changing: every trial and every pruned trial's tombstone went out whole every 10 minutes from the regular sync, in
-- one frame. This holds:
--   * ten minutes of a stable roster with 40 trials and 300 tombstones, the others' copies coming back, the regular
--     sync and roster passes: at most a couple of trial sends (none expected);
--   * one real change (a trial denied) is one send, and a second change within SEND_GAP waits for the window's end:
--     one more send, the newest state;
--   * a change only to what Forever never sends (a note, kept on this client) sends nothing;
--   * the answer to a sync request sends every trial and tombstone, paced (never more than a couple in one frame); a
--     second officer asking two minutes later gets the whole set too, once, at the end of FULL_SEND_GAP, and a NOW
--     request (/gos sync) gets it at once;
--   * a trial received from another officer is never sent back, unless the merge kept something only this client had;
--   * more than the paced queue holds (300 trials, 500 tombstones): every one delivered, the queue never full, and
--     one Publish could not send is not counted as sent: the next pass sends it;
--   * a change still waiting for its window when the officer logs out goes at the next login.
--
--   luajit -e 'ADDON="."' tools/trial-sync-rate.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

ALLOC_GUILD_N, ALLOC_ONLINE = 232, 48
function ALLOC_HARNESS(H)
  local check = H.check
  local TT, SS = GuildOS.TrialTracker, GuildOS.SyncService
  check(GuildOS:IsOfficer(), "the player is an officer")
  local db = GuildOS.db
  local now = GetServerTime()
  -- The trials a guild with the newcomers' switch on has: 40 open ones of present members, 300 pruned ones' tombstones.
  db.trials = db.trials or {}
  local keys = {}
  for i = 10, 49 do
    local k = GuildOS:KeyOfRosterName(ROSTER_ROWS[i].name)
    keys[#keys + 1] = k
    db.trials[k] = { startDate = now - (i % 10) * 86400, endDate = now + 20 * 86400, status = TT.STATUS.TRIAL,
      sponsor = TT.AUTO_SPONSOR, notes = { { text = "ok", author = "Me", timestamp = now - 3600 } },
      snapshots = { { timestamp = now - 3600, ilvl = 50 } } }
  end
  db.trialTombs = db.trialTombs or {}
  for i = 1, 300 do db.trialTombs["Gone" .. i] = now - i * 3600 end
  TT:Initialize()   -- the next login, with these in the saved data

  local sends, perFrame, frameSends = {}, 0, 0
  local rawPublish = SS.Publish
  SS.Publish = function(self, dom, act, data, opts)
    if dom == "trial" or dom == "trialg" then
      sends[#sends + 1] = { dom = dom, act = act, data = data, t = GetTime() }
      frameSends = frameSends + 1
      if frameSends > perFrame then perFrame = frameSends end
    end
    return rawPublish(self, dom, act, data, opts)
  end
  local function frames(n) for _ = 1, n do frameSends = 0; H.stepFrame() end end
  local function seconds(n, sc) for _ = 1, n do frameSends = 0; H.simSecond(sc or H.SC.idle) end end

  local st = GuildOS.State.trials
  -- The login's own requests (played back as the others') leave a backfill due at the end of FULL_SEND_GAP: waited out.
  local function quiet() return not (st.fullDue or st.feeding) and SS:PacedPending() == 0 end
  for _ = 1, 900 do if quiet() then break end; seconds(1) end
  check(quiet(), "the login's backfills are over")

  -- ── A stable roster: ten minutes ──
  sends = {}
  seconds(600)
  check(#sends <= 2, "a stable roster with trials sends about nothing: " .. #sends .. " trial sends in 10 minutes")
  print(string.format("trial-sync-rate: stable roster: %d trial sends in 10 minutes (%.1f a minute)", #sends, #sends / 10))

  -- ── One real change ──
  sends = {}
  local k1 = keys[1]
  TT:UpdateStatus(k1, TT.STATUS.DENIED)
  frames(60)
  check(#sends == 1 and sends[1].dom == "trialg" and sends[1].act == "set" and sends[1].data.k == k1
    and sends[1].data.t.status == TT.STATUS.DENIED and sends[1].data.t.notes == nil,
    "one change is one send, over GUILD without the notes: " .. #sends)
  -- A second change inside the window waits for its end, and goes as it then is.
  TT:UpdateStatus(k1, TT.STATUS.TRIAL)
  TT:UpdateStatus(k1, TT.STATUS.DENIED)
  db.trials[k1].resolvedBy = "Someone Else"
  TT:BroadcastTrials(k1)
  frames(60 * 5)
  check(#sends == 1, "changes within SEND_GAP wait: " .. #sends)
  frames(60 * (TT.SEND_GAP + 2))
  check(#sends == 2 and sends[2].data.t.resolvedBy == "Someone Else", "then one send, the newest state: " .. #sends)
  -- A note only: Forever keeps the notes on this client, the payload is the same.
  TT:AddTrialNote(keys[2], "a word between officers")
  frames(60 * 2)
  check(#sends == 2, "a note alone sends nothing on Forever: " .. #sends)
  -- Unchanged through more passes and the regular sync.
  seconds(400)
  check(#sends == 2, "and nothing more while nothing changes: " .. #sends)

  -- ── The answer to a sync request ──
  local function items()
    local n = 0
    for _ in pairs(db.trials) do n = n + 1 end
    for k in pairs(db.trialTombs) do if db.trials[k] == nil then n = n + 1 end end
    return n
  end
  local function distinct()
    local seen, n = {}, 0
    for _, m in ipairs(sends) do if not seen[m.data.k] then seen[m.data.k], n = true, n + 1 end end
    return n
  end
  local CS = GuildOS.CommSystem
  local total = items()
  sends, perFrame = {}, 0
  CS:HandleRequest("Member2", "NOW")   -- somebody's /gos sync: answered whole, whatever the window
  seconds(6)                           -- the answer's own stagger
  for _ = 1, 300 do if quiet() then break end; seconds(1) end
  check(#sends == total and distinct() == total, "a NOW request gets every trial and tombstone: " .. #sends .. " of " .. total)
  check(perFrame <= math.ceil(1 / SS.PACE) + 1, "paced: a few a second (" .. perFrame .. " in the busiest second)")
  -- A second officer logs in two minutes later: nothing whole now, the whole set at the window's end.
  seconds(120)
  sends = {}
  CS:HandleRequest("Member3", "ALL")
  seconds(60)
  check(#sends == 0, "two minutes after a full answer, nothing whole yet: " .. #sends)
  check(st.fullDue, "one backfill is due at the end of FULL_SEND_GAP")
  CS:HandleRequest("Member4", "ALL")
  for _ = 1, TT.FULL_SEND_GAP + 200 do seconds(1); if quiet() and #sends > 0 then break end end
  check(#sends == total and distinct() == total, "the second officer gets the whole set, once: " .. #sends .. " of " .. total)

  -- ── A trial received is never sent back ──
  sends = {}
  local k3 = keys[3]
  local copy = {}
  for f, v in pairs(db.trials[k3]) do if f ~= "notes" then copy[f] = v end end
  copy.startDate = copy.startDate - 86400   -- the other officer's copy started earlier: it is the one kept
  copy.snapshots = { { timestamp = now - 7200, ilvl = 48 }, { timestamp = now - 3600, ilvl = 50 } }
  TT:OnTrialSync({ dom = "trialg", act = "set", data = { k = k3, t = copy } })
  check(db.trials[k3].startDate == copy.startDate, "the received copy is merged")
  TT:BroadcastTrials()
  TT:BroadcastTrials(k3)
  seconds(120)
  check(#sends == 0, "and never sent back: " .. #sends)
  TT:OnTrialSync({ dom = "trialg", act = "drop", data = { k = keys[4], at = GetServerTime() } })
  seconds(60)
  check(#sends == 0 and db.trials[keys[4]] == nil, "a tombstone received is not sent back either: " .. #sends)

  -- A merge that kept something only this client had goes out at the next pass.
  sends = {}
  local k5 = keys[5]
  local later = {}
  for f, v in pairs(db.trials[k5]) do if f ~= "notes" and f ~= "snapshots" then later[f] = v end end
  later.startDate, later.snapshots = later.startDate + 86400, {}   -- started later, fewer snapshots: ours is kept
  TT:OnTrialSync({ dom = "trialg", act = "set", data = { k = k5, t = later } })
  TT:BroadcastTrials()
  seconds(5)
  local k5n = 0
  for _, m in ipairs(sends) do if m.data.k == k5 then k5n = k5n + 1 end end
  check(k5n == 1, "a merge that kept ours: ours goes at the next pass, once: " .. k5n)

  -- ── More than the paced queue holds ──
  -- Every member on trial (on the roster, so no pass marks them left meanwhile) and 900 tombstones.
  for i = 2, #ROSTER_ROWS do
    local k = GuildOS:KeyOfRosterName(ROSTER_ROWS[i].name)
    if not db.trials[k] then db.trials[k] = { startDate = now - 3 * 86400, status = TT.STATUS.TRIAL, sponsor = "Me", notes = {}, snapshots = {} } end
  end
  for i = 301, 900 do db.trialTombs["Gone" .. i] = now - i * 60 end
  local big = items()
  check(big > 2 * SS.PACED_MAX, "more items than the paced queue holds: " .. big)
  local member = GuildOS:KeyOfRosterName(ROSTER_ROWS[200].name)
  local failK = { Gone7 = true, [member] = true }
  local maxPending = 0
  sends = {}
  local publishing = SS.Publish
  SS.Publish = function(self, dom, act, data, opts)
    if SS:PacedPending() > maxPending then maxPending = SS:PacedPending() end
    if type(data) == "table" and failK[data.k] then return nil end   -- not sent (not in guild a moment, say)
    return publishing(self, dom, act, data, opts)
  end
  TT:BackfillTrials(true)
  for _ = 1, 600 do seconds(1); if quiet() then break end end
  SS.Publish = publishing
  check(quiet(), "the big backfill is over")
  check(#sends == big - 2 and distinct() == big - 2, "every one delivered but the two that could not go: " .. #sends .. " of " .. big)
  check(maxPending < SS.PACED_MAX, "fed in chunks, the queue never full: " .. maxPending)
  check(db.trialDirty.Gone7 and db.trialDirty[member], "the two not sent are not counted as sent")
  sends = {}
  TT:BroadcastTrials()
  seconds(5)
  check(#sends == 2 and distinct() == 2 and not db.trialDirty.Gone7 and not db.trialDirty[member],
    "the next pass sends them: " .. #sends)
  -- The paced queue refuses past its cap instead of dropping what waits.
  local refused = 0
  for i = 1, SS.PACED_MAX + 10 do if not SS:PublishPaced("ack", "ok", { ref = "x" .. i }, { target = "Nobody" }) then refused = refused + 1 end end
  check(refused >= 9 and SS:PacedPending() <= SS.PACED_MAX, "the paced queue refuses past its cap: " .. refused)
  for _ = 1, 120 do seconds(1); if SS:PacedPending() == 0 then break end end

  -- ── A change waiting for its window when the officer logs out ──
  -- (No echo of this client's own envelopes here: an older one coming back reads as another officer's older copy.)
  local noEcho = setmetatable({ copies = 0 }, { __index = H.SC.idle })
  seconds(30, noEcho)
  sends = {}
  local k6 = keys[6]
  TT:UpdateStatus(k6, TT.STATUS.DENIED)
  TT:UpdateStatus(k6, TT.STATUS.TRIAL)   -- inside SEND_GAP: waits
  check(#sends == 1 and db.trialDirty[k6], "the second change waits, marked in the saved data")
  GuildOS.State.trials = nil             -- logout and login
  SS._paced = nil
  TT:Initialize()
  sends = {}
  TT:BroadcastTrials()
  seconds(5, noEcho)
  check(#sends == 1 and sends[1].data.k == k6 and sends[1].data.t.status == TT.STATUS.TRIAL and not db.trialDirty[k6],
    "the next login sends it: " .. #sends)

  SS.Publish = rawPublish
  check(#H.errors() == 0, "no handler raised: " .. tostring(H.errors()[1]))
  print(string.format("trial-sync-rate: %d checks passed", H.checks()))
  os.exit(0)
end
dofile(ADDON .. "/tools/alloc-budget.lua")
