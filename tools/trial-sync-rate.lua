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
--   * the answer to a sync request sends every trial and tombstone, paced (never more than a couple in one frame),
--     and a second request within FULL_SEND_GAP sends nothing again;
--   * a trial received from another officer is never sent back.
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

  -- ── A stable roster: ten minutes ──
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
  sends, perFrame = {}, 0
  TT:BackfillTrials()
  frames(60 * 90)
  local trialsN, tombsN = 0, 0
  for _ in pairs(db.trials) do trialsN = trialsN + 1 end
  for k in pairs(db.trialTombs) do if db.trials[k] == nil then tombsN = tombsN + 1 end end
  check(#sends == trialsN + tombsN, "the answer sends every trial and tombstone: " .. #sends .. " of " .. (trialsN + tombsN))
  check(perFrame <= 2, "paced: at most a couple in one frame (" .. perFrame .. ")")
  sends = {}
  TT:BackfillTrials()
  frames(60 * 5)
  check(#sends == 0, "a second request within FULL_SEND_GAP sends nothing again: " .. #sends)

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

  SS.Publish = rawPublish
  check(#H.errors() == 0, "no handler raised: " .. tostring(H.errors()[1]))
  print(string.format("trial-sync-rate: %d checks passed", H.checks()))
  os.exit(0)
end
dofile(ADDON .. "/tools/alloc-budget.lua")
