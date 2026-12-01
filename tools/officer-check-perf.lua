-- The officer check in a big guild (issue #473): receiving one officer's answer to a login's request no longer reads
-- the whole roster once a message. In a guild of 1000 every officer-domain envelope of that answer asked
-- IsOfficerByName, which read every roster line until it found the sender (GetGuildRosterInfo, a call into the
-- client each), and SyncService checked the officer before it dropped a copy it had already taken.
--
-- This runs the whole addon under tools/alloc-budget.lua's stubbed WoW: Forever client, a guild of 1000 (250 online),
-- takes what this officer client sends in answer to a request (its staggered answer and backfills, 30 s of them),
-- and plays it back as received from an officer at the end of the roster, the worst case of the old scan. Then:
--   * the GetGuildRosterInfo calls for that one answer, with the roster's map made fresh by a roster event, are at
--     most a tenth of what the old scan (kept below as it was) made for the same messages;
--   * the answers to every message are the old scan's: as many handled;
--   * the same answer heard a second time validates no envelope it already took, and reads the roster at most once
--     (for the messages outside SyncService, which ask the officer check too).
--
--   luajit -e 'ADDON="."' tools/officer-check-perf.lua
--   lua5.1 -e 'ADDON="."' tools/officer-check-perf.lua      (the client's Lua, for the ms)
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

ALLOC_GUILD_N, ALLOC_ONLINE = 1000, 250

function ALLOC_HARNESS(H)
  local check = H.check
  local CS, SS = GuildOS.CommSystem, GuildOS.SyncService
  local N = ALLOC_GUILD_N

  -- What one answer to a request sends: an officer's (the stubbed client is rank 1).
  local outbox = {}
  local rawSend = C_ChatInfo.SendAddonMessage
  C_ChatInfo.SendAddonMessage = function(p, m, c, t) outbox[#outbox + 1] = { p, m, c, t }; return rawSend(p, m, c, t) end
  C_ChatInfo.SendAddonMessageLogged = C_ChatInfo.SendAddonMessage
  for _ = 1, 60 * 200 do H.stepFrame() end
  outbox = {}
  GuildOS.State.comm.answeredAt = nil
  GuildOS.State.auditBackfillSig = nil   -- a whole answer, as if this were its first (the #499 gate would hold the audit back)
  CS:HandleRequest("Member3", "ALL")
  for _ = 1, 60 * 30 do H.stepFrame() end      -- 30 s: the staggered answer and its backfills go out
  local msgs = {}
  for _, m in ipairs(outbox) do if m[1] == GuildOS.PREFIX then msgs[#msgs + 1] = m end end
  C_ChatInfo.SendAddonMessage, C_ChatInfo.SendAddonMessageLogged = rawSend, rawSend
  check(#msgs >= 10, "an officer's answer is a few dozen messages: " .. #msgs)

  -- The sender: an officer at the end of the roster.
  local late = N - 1
  ROSTER_ROWS[late].rankIndex = 1
  local sender = ROSTER_ROWS[late].name
  GuildOS:OnGuildRosterUpdate()

  local rawInfo, calls = GetGuildRosterInfo, 0
  local handled
  local rawHandle = {}
  for dom, fn in pairs(SS.handlers) do
    rawHandle[dom] = fn
    SS.handlers[dom] = function(...) handled = handled + 1; return fn(...) end
  end
  -- One pass over the answer: the roster calls it made, its Lua time, and the envelopes handled.
  local function receive(fresh)
    if fresh then SS.seenIds, SS.seenCount = {}, 0 end
    GuildOS:ForgetRosterRanks()                 -- the worst case: the map made again on this answer's first ask
    calls, handled = 0, 0
    GetGuildRosterInfo = function(i) calls = calls + 1; return rawInfo(i) end
    local t = os.clock()
    for _, m in ipairs(msgs) do CS:OnMessageReceived(m[2], m[3], sender) end
    local ms = (os.clock() - t) * 1000
    GetGuildRosterInfo = rawInfo
    return calls, ms, handled
  end

  local newCalls, newMs, newHandled = receive(true)
  local validates, rawValidate = 0, SS.Validate
  SS.Validate = function(...) validates = validates + 1; return rawValidate(...) end
  local dupCalls, _, dupHandled = receive(false)
  SS.Validate = rawValidate

  -- The check as it was before #473: a read of the whole roster per call.
  local cached = GuildOS.HasRankUpToByName
  GuildOS.HasRankUpToByName = function(self, fullName, maxRank)
    if not IsInGuild() or not fullName then return false end
    if GuildOS.Client and GuildOS.Client.isRetail then
      local key = self:KeyOfRosterName(fullName)
      for i = 1, GetNumGuildMembers() or 0 do
        local name, _, rankIndex = GetGuildRosterInfo(i)
        if name and self:KeyOfRosterName(name) == key then return rankIndex ~= nil and rankIndex <= maxRank end
      end
      return false
    end
    local shortName = self:ShortName(fullName)
    for i = 1, GetNumGuildMembers() or 0 do
      local name, _, rankIndex = GetGuildRosterInfo(i)
      if name and self:ShortName(name) == shortName and rankIndex and rankIndex <= maxRank then return true end
    end
    return false
  end
  local oldCalls, oldMs, oldHandled = receive(true)
  GuildOS.HasRankUpToByName = cached
  for dom, fn in pairs(rawHandle) do SS.handlers[dom] = fn end
  ROSTER_ROWS[late].rankIndex = late % 8

  print(string.format("officer-check-perf: one officer's answer (%d messages) from roster line %d of %d", #msgs, late, N))
  print(string.format("  GetGuildRosterInfo calls: %d with the old scan, %d with the map (%.1f%%); %d for the answer heard again",
    oldCalls, newCalls, newCalls * 100 / math.max(1, oldCalls), dupCalls))
  print(string.format("  heard again: %d envelopes validated, %d handled", validates, dupHandled))
  print(string.format("  Lua time: %.1f ms with the old scan, %.1f ms with the map", oldMs, newMs))
  check(oldCalls >= 10 * N, "the old scan read the roster many times over for one answer: " .. oldCalls)
  check(newCalls <= oldCalls / 10, "the map reads at most a tenth of it: " .. newCalls .. " of " .. oldCalls)
  check(newHandled == oldHandled and newHandled > 0, "and every envelope handled is the same: " .. newHandled .. " / " .. oldHandled)
  -- Heard again, only the messages outside SyncService ask (RR and the like, off the map made once).
  check(validates == 0 and dupHandled == 0, "the same answer heard again validates and handles no envelope: " .. validates)
  check(dupCalls <= N, "and reads the roster at most once: " .. dupCalls)
  print(string.format("officer-check-perf: %d checks passed", H.checks()))
  os.exit(0)
end

dofile(ADDON .. "/tools/alloc-budget.lua")
