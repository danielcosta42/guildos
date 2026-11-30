-- Two officers' clients settle on one copy of a trial, and stop (2.9.5 review): a member on trial leaves while
-- officers A and B are online, and each client's roster pass writes its own `leftAt` (its own GetServerTime()) on
-- the same trial, the same start. Before, Merge kept the copy it held on a tie, so each kept its own, and _Heard
-- marked the trial changed whenever what it heard differed from what it held: A sent a, B kept b and sent it, A kept
-- a and sent it, ... every roster pass and every regular sync until the trial was pruned. This holds:
--   * both pass before either hears the other (each sends its own), then twenty minutes of roster passes and regular
--     syncs on both clients: three sends of that trial at most (the two, and one answer);
--   * both clients end with the same trial (the earlier `leftAt`), nothing left to send, and stay so;
--   * the same with copies the merge could never settle (one differing in a field nobody reads): each answers the
--     other's with its own once (the other may have missed it), then neither answers again: four sends at most.
--
-- One addon runs under tools/alloc-budget.lua's stubbed WoW: Forever client (the player an officer). Client B is
-- the same code over its own trials, tombstones, unsent marks and session state, swapped in for its turns; what
-- one client publishes on the trials' domains is delivered to the other, never played back to itself.
--
--   luajit -e 'ADDON="."' tools/trial-pingpong.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

ALLOC_GUILD_N, ALLOC_ONLINE = 120, 30
function ALLOC_HARNESS(H)
  local check = H.check
  local TT, SS = GuildOS.TrialTracker, GuildOS.SyncService
  check(GuildOS:IsOfficer(), "the player is an officer")
  local db = GuildOS.db
  local noEcho = setmetatable({ copies = 0 }, { __index = H.SC.idle })
  local function seconds(n) for _ = 1, n do H.simSecond(noEcho) end end

  -- Settle the login first (its backfills, the paced queue).
  local function quiet()
    local st = GuildOS.State.trials or {}
    return not (st.fullDue or st.feeding) and SS:PacedPending() == 0
  end
  for _ = 1, 900 do if quiet() then break end; seconds(1) end
  check(quiet(), "the login's backfills are over")
  check(GuildOS.State.trials and GuildOS.State.trials.settled, "the trials' settle window is over")

  local function deepcopy(v)
    if type(v) ~= "table" then return v end
    local o = {}
    for k, x in pairs(v) do o[k] = deepcopy(x) end
    return o
  end

  -- ── The two clients ──
  local ctx = {}
  local function newCtx(name)
    return { name = name, trials = {}, tombs = {}, dirty = {}, state = { settled = true } }
  end
  local A, B = newCtx("A"), newCtx("B")
  local cur
  local function enter(c)
    if cur then
      cur.trials, cur.tombs, cur.dirty, cur.state = db.trials, db.trialTombs, db.trialDirty, GuildOS.State.trials
    end
    db.trials, db.trialTombs, db.trialDirty, GuildOS.State.trials = c.trials, c.tombs, c.dirty, c.state
    cur = c
  end
  enter(A)
  ctx.A, ctx.B = A, B

  -- A timer runs in the client that set it.
  local rawAfter = GuildOS.Compat.After
  GuildOS.Compat.After = function(d, fn)
    local owner = cur
    return rawAfter(d, function(...)
      local was = cur
      enter(owner)
      fn(...)
      enter(was)
    end)
  end
  -- The paced queue, the client's own: a send through it goes at once (the pacing is tools/trial-sync-rate.lua's).
  local rawPaced = SS.PublishPaced
  SS.PublishPaced = function(self, dom, act, data, opts, cb)
    if dom ~= "trial" and dom ~= "trialg" then return rawPaced(self, dom, act, data, opts, cb) end
    local id = self:Publish(dom, act, data, opts)
    if cb then cb(id) end
    return true
  end
  -- What one client publishes on the trials' domains reaches the other, a moment later.
  local inbox, sends, seq = {}, {}, 0
  local rawPublish = SS.Publish
  SS.Publish = function(self, dom, act, data, opts)
    if dom ~= "trial" and dom ~= "trialg" then return rawPublish(self, dom, act, data, opts) end
    seq = seq + 1
    sends[#sends + 1] = { from = cur.name, dom = dom, act = act, k = data.k, t = GetTime() }
    inbox[#inbox + 1] = { to = cur == A and B or A, dom = dom, act = act, data = deepcopy(data) }
    return "id" .. seq
  end
  local function deliver()
    while #inbox > 0 do
      local m = table.remove(inbox, 1)
      local was = cur
      enter(m.to)
      TT:OnTrialSync({ dom = m.dom, act = m.act, data = m.data })
      enter(was)
    end
  end
  -- Each client's roster pass and regular sync, at its own second: B's runs in its context.
  local function pass(c)
    local was = cur
    enter(c)
    TT:ScanRoster()
    TT:BroadcastTrials()
    enter(was)
  end

  -- ── A member on trial leaves while both are online ──
  local key = GuildOS:KeyOfRosterName("Wanderer")   -- nobody on the roster: every pass reads them as gone
  local now = GetServerTime()
  local function trial()
    return { startDate = now - 5 * 86400, endDate = now + 9 * 86400, status = TT.STATUS.TRIAL, sponsor = "Me",
      notes = {}, snapshots = { { timestamp = now - 3600, ilvl = 50 } } }
  end
  A.trials[key] = trial()
  enter(B); db.trials[key] = trial(); enter(A)
  for _, c in ipairs({ A, B }) do c.state.sent = nil end
  local function count(k)
    local n = 0
    for _, s in ipairs(sends) do if s.k == k then n = n + 1 end end
    return n
  end
  local function copyOf(c, k)
    local was = cur
    enter(c)
    local t = db.trials[k]
    local d = db.trialDirty[k]
    enter(was)
    return t, d
  end

  local function run(minutes)
    for s = 1, minutes * 60 do
      seconds(1)
      if s % 60 == 7 then pass(A) end
      if s % 60 == 23 then pass(B) end
      if s % 300 == 41 then pass(A) end   -- the regular sync's 5-minute tick, once more on each
      if s % 300 == 53 then pass(B) end
      deliver()
    end
  end

  -- Both passes before either hears the other: each writes its own leftAt, 16 seconds apart.
  pass(A)
  seconds(16)
  pass(B)
  local a0, b0 = copyOf(A, key), copyOf(B, key)
  check(a0.leftAt and b0.leftAt and a0.leftAt ~= b0.leftAt, "each client wrote its own leftAt: "
    .. tostring(a0.leftAt) .. " / " .. tostring(b0.leftAt))
  local firstLeft = math.min(a0.leftAt, b0.leftAt)
  deliver()
  run(20)
  local a, ad = copyOf(A, key)
  local b, bd = copyOf(B, key)
  check(a and b and a.leftAt and b.leftAt, "both clients marked the member left")
  print(string.format("trial-pingpong: a member left: %d sends of that trial in 20 minutes (A %s, B %s)",
    count(key), tostring(a.leftAt), tostring(b.leftAt)))
  -- Each sent its own before hearing the other's (two), and the one whose copy the merge kept answers the other's
  -- once (it cannot tell the other heard its own): three at most.
  check(count(key) <= 3, "two officers do not send a trial back and forth: " .. count(key) .. " sends in 20 minutes")
  check(a.leftAt == b.leftAt and a.leftAt == firstLeft, "both end with the same, earlier leftAt: "
    .. tostring(a.leftAt) .. " / " .. tostring(b.leftAt))
  check(not ad and not bd, "nothing left to send on either client")
  local before = count(key)
  run(10)
  check(count(key) == before, "and it stays so: " .. (count(key) - before) .. " more sends in 10 minutes")

  -- ── Copies the merge can never settle ──
  -- A field nobody reads, different on each client and the same everywhere else: each keeps its own whatever it
  -- hears, so only what each already sent keeps them quiet.
  local key2 = GuildOS:KeyOfRosterName(ROSTER_ROWS[5].name)   -- on the roster: no pass changes it
  local base = trial()
  base.resolvedBy = nil
  local ta, tb = deepcopy(base), deepcopy(base)
  ta.extra, tb.extra = "a", "b"
  A.trials[key2] = ta
  enter(B); db.trials[key2] = tb; enter(A)
  local rawMerge = TT.Merge
  TT.Merge = function(self, existing, incoming)   -- this client's own `extra`, always: a merge with no tie-break
    local mine = existing.extra
    local keep = rawMerge(self, existing, incoming)
    keep.extra = mine
    return keep
  end
  local was = #sends
  pass(A)
  deliver()
  run(20)
  TT.Merge = rawMerge
  local n2 = count(key2)
  print(string.format("trial-pingpong: copies that never settle: %d sends in 20 minutes", n2))
  check(n2 <= 4, "copies the merge cannot settle are traded once, not every pass: " .. n2 .. " sends")
  local _, ad2 = copyOf(A, key2)
  local _, bd2 = copyOf(B, key2)
  check(not ad2 and not bd2, "and neither has anything left to send")
  check(#sends - was == n2 + 0, "no other trial went meanwhile: " .. (#sends - was - n2))

  -- ── Merge on a tie, either way round ──
  local function leftCopy(at, by)
    local t = trial(); t.leftAt = at; t.sponsor = by; return t
  end
  local m1 = TT:Merge(leftCopy(now - 10, "X"), leftCopy(now - 20, "Y"))
  local m2 = TT:Merge(leftCopy(now - 20, "Y"), leftCopy(now - 10, "X"))
  check(m1.leftAt == now - 20 and m2.leftAt == now - 20, "the earlier leftAt, whichever copy was held")
  check(m1.sponsor == m2.sponsor, "the same copy kept either way round: " .. m1.sponsor .. " / " .. m2.sponsor)
  local d1 = { startDate = now - 9, status = TT.STATUS.APPROVED, resolvedDate = now, resolvedBy = "P", notes = {}, snapshots = {} }
  local d2 = { startDate = now - 9, status = TT.STATUS.APPROVED, resolvedDate = now, resolvedBy = "Q", notes = {}, snapshots = {} }
  check(TT:Merge(deepcopy(d1), deepcopy(d2)).resolvedBy == TT:Merge(deepcopy(d2), deepcopy(d1)).resolvedBy,
    "two decisions at the same second: the same one kept either way round")

  SS.Publish, SS.PublishPaced, GuildOS.Compat.After = rawPublish, rawPaced, rawAfter
  check(#H.errors() == 0, "no handler raised: " .. tostring(H.errors()[1]))
  print(string.format("trial-pingpong: %d checks passed", H.checks()))
  os.exit(0)
end
dofile(ADDON .. "/tools/alloc-budget.lua")
